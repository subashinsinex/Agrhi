const { basePool } = require("../db/database");
const { v4: uuidv4 } = require("uuid");
const logger = require("../utils/logger");

const exclusiveDiagnosisImage = `
  EXISTS (SELECT 1 FROM disease_analysis_results d WHERE d.image_id=i.image_id AND d.user_id=$2)
  AND NOT EXISTS (SELECT 1 FROM disease_analysis_results d WHERE d.image_id=i.image_id AND d.user_id IS DISTINCT FROM $2)
  AND NOT EXISTS (SELECT 1 FROM farmer_products WHERE image_id=i.image_id)
  AND NOT EXISTS (SELECT 1 FROM retailer_products WHERE image_id=i.image_id)
  AND NOT EXISTS (SELECT 1 FROM retailers WHERE image_id=i.image_id)`;

const unavailableImage = () =>
  Object.assign(new Error("Analysis image unavailable"), { status: 404 });

// Generate unique UUID for any table
async function generateUniqueId(client, tableName, idColumn) {
  logger.info("Generating unique ID", { tableName, idColumn });

  let id, exists;

  do {
    id = uuidv4();

    const check = await client.query(
      `SELECT 1 FROM ${tableName} WHERE ${idColumn} = $1`,
      [id],
    );

    exists = check.rowCount > 0;
  } while (exists);

  logger.info("Generated unique ID", id);

  return id;
}

// Batch upload disease analyses from mobile app
async function batchUploadAnalyses(userId, analyses) {
  const uploadedIds = [];
  let client = null;

  logger.info("Starting batch upload analyses", {
    userId,
    analysesCount: analyses.length,
  });

  try {
    client = await basePool.connect();

    await client.query("BEGIN");

    for (const analysis of analyses) {
      // Validate required fields
      if (
        !analysis.id ||
        analysis.user_id !== userId ||
        !analysis.plant_id ||
        !analysis.disease_id ||
        analysis.confidence === undefined
      ) {
        throw Object.assign(new Error("Invalid analysis data"), {
          status: 400,
        });
      }

      // Create image placeholder if image_id is provided
      if (analysis.image_id) {
        logger.info("Creating image placeholder", {
          imageId: analysis.image_id,
        });

        const inserted = await client.query(
          `INSERT INTO images (image_id, image_url) VALUES ($1, '/uploads/images/pending')
           ON CONFLICT (image_id) DO NOTHING`,
          [analysis.image_id],
        );
        if (!inserted.rowCount) {
          const existing = await client.query(
            `SELECT 1 FROM images i WHERE i.image_id=$1 AND ${exclusiveDiagnosisImage} FOR UPDATE OF i`,
            [analysis.image_id, userId],
          );
          if (!existing.rowCount) throw unavailableImage();
        }
      }

      // Insert/update analysis
      const saved = await client.query(
        `INSERT INTO disease_analysis_results
        (
          id,
          user_id,
          plant_id,
          image_id,
          disease_id,
          confidence,
          created_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        ON CONFLICT (id) DO UPDATE SET
          confidence = EXCLUDED.confidence,
          disease_id = EXCLUDED.disease_id
        WHERE disease_analysis_results.user_id = EXCLUDED.user_id`,
        [
          analysis.id,
          analysis.user_id,
          analysis.plant_id,
          analysis.image_id || null,
          analysis.disease_id,
          analysis.confidence,
          analysis.created_at || new Date().toISOString(),
        ],
      );
      if (!saved.rowCount) throw unavailableImage();

      uploadedIds.push(analysis.id);
    }

    await client.query("COMMIT");

    logger.info("Batch upload completed", {
      userId,
      uploadedCount: uploadedIds.length,
      uploadedIds,
    });

    return {
      success: true,
      uploaded_ids: uploadedIds,
      count: uploadedIds.length,
    };
  } catch (error) {
    if (client) {
      try {
        await client.query("ROLLBACK");
      } catch (rollbackError) {
        logger.error("Rollback failed", {
          userId,
          rollbackError: rollbackError.message,
        });
      }
    }

    logger.error("Batch upload transaction error", {
      userId,
      error: error.message,
      stack: error.stack,
    });

    throw error;
  } finally {
    if (client) {
      client.release();
    }
  }
}

// Get analysis changes since timestamp
async function getAnalysisChanges(userId, since = null) {
  logger.info("Fetching analysis changes", { userId, since });

  let query;
  let params;

  if (since) {
    query = `
      SELECT 
        dar.id,
        dar.user_id,
        dar.plant_id,
        dar.image_id,
        dar.disease_id,
        dar.confidence,
        dar.created_at,
        i.image_url as server_image_url
      FROM disease_analysis_results dar
      LEFT JOIN images i ON dar.image_id = i.image_id
      WHERE dar.user_id = $1 AND dar.created_at > $2
      ORDER BY dar.created_at DESC
    `;

    params = [userId, since];
  } else {
    query = `
      SELECT 
        dar.id,
        dar.user_id,
        dar.plant_id,
        dar.image_id,
        dar.disease_id,
        dar.confidence,
        dar.created_at,
        i.image_url as server_image_url
      FROM disease_analysis_results dar
      LEFT JOIN images i ON dar.image_id = i.image_id
      WHERE dar.user_id = $1
      ORDER BY dar.created_at DESC
    `;

    params = [userId];
  }

  const result = await basePool.query(query, params);

  logger.info("Fetched analysis changes", {
    userId,
    count: result.rows.length,
  });

  return {
    analyses: result.rows,
    server_timestamp: new Date().toISOString(),
  };
}

async function ownsDiagnosisMedia(actorId, url) {
  const { rowCount } = await basePool.query(
    `SELECT 1 FROM images i WHERE i.image_url=$1 AND ${exclusiveDiagnosisImage}
     AND NOT EXISTS (
       SELECT 1 FROM images other WHERE lower(other.image_url)=lower(i.image_url) AND other.image_id<>i.image_id
     )`,
    [url, actorId],
  );
  return rowCount === 1;
}

async function hasActiveDiagnosisReportMedia(url) {
  const { rowCount } = await basePool.query(
    `SELECT 1 FROM images i WHERE i.image_url=$1
     AND EXISTS (
       SELECT 1 FROM disease_analysis_results d
       JOIN users_auth u ON u.user_id=d.user_id
       WHERE d.image_id=i.image_id AND u.deletion_started_at IS NULL
     )
     AND NOT EXISTS (
       SELECT 1 FROM images other WHERE lower(other.image_url)=lower(i.image_url) AND other.image_id<>i.image_id
     )`,
    [url],
  );
  return rowCount === 1;
}

// Preserve the existing image URL for a retried upload after a lost response.
async function saveImageMetadata(imageId, imageUrl, userId) {
  const {
    rows: [image],
  } = await basePool.query(
    `UPDATE images i SET image_url=COALESCE(NULLIF(i.image_url, '/uploads/images/pending'), $3)
     WHERE i.image_id=$1 AND ${exclusiveDiagnosisImage} RETURNING image_url`,
    [imageId, userId, imageUrl],
  );
  if (!image) throw unavailableImage();
  return image.image_url;
}

module.exports = {
  generateUniqueId,
  batchUploadAnalyses,
  getAnalysisChanges,
  saveImageMetadata,
  ownsDiagnosisMedia,
  hasActiveDiagnosisReportMedia,
};
