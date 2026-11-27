const { basePool } = require("../db/database");

const policyId = "ugc_terms";
const inactive = { policy: null, accepted: false };

function failure(status, code, message) {
  return Object.assign(new Error(message), { status, code, isTermsError: true });
}

async function status(userId = null, db = basePool) {
  const version = process.env.AGRHI_UGC_TERMS_VERSION;
  if (!version) return inactive;
  const { rows: [row] } = await db.query(
    `SELECT p.policy_id, p.version, p.terms_url, p.guidelines_url, a.accepted_at
     FROM public.ugc_terms_versions p
     LEFT JOIN public.user_terms_acceptances a
       ON a.policy_id=p.policy_id AND a.version=p.version AND a.user_id=$3
     WHERE p.policy_id=$1 AND p.version=$2 AND p.approved_at <= now()`,
    [policyId, version, userId],
  );
  if (!row) {
    throw failure(503, "TERMS_UNAVAILABLE", "Publishing terms are temporarily unavailable");
  }
  return {
    policy: {
      policyId: row.policy_id, version: row.version,
      termsUrl: row.terms_url, guidelinesUrl: row.guidelines_url,
    },
    accepted: Boolean(row.accepted_at),
    acceptedAt: row.accepted_at,
  };
}

async function accept(userId, input, db = basePool) {
  const { policy } = await status(userId, db);
  if (!policy || input?.accepted !== true || input.policyId !== policy.policyId ||
      input.version !== policy.version) {
    throw failure(409, "TERMS_VERSION_INVALID", "Review and accept the current publishing terms");
  }
  try {
    await db.query(
      `INSERT INTO public.user_terms_acceptances (user_id, policy_id, version)
       VALUES ($1, $2, $3) ON CONFLICT (user_id, policy_id, version) DO NOTHING`,
      [userId, policy.policyId, policy.version],
    );
  } catch (error) {
    if (error.code === "P4410" || error.code === "23503") {
      throw failure(410, "ACCOUNT_REMOVAL", "Account access has ended");
    }
    throw error;
  }
  return { policy, accepted: true };
}

function sendError(res, error) {
  if (error.isTermsError) {
    return res.status(error.status).json({ code: error.code, message: error.message });
  }
  return res.status(503).json({
    code: "TERMS_UNAVAILABLE", message: "Publishing terms are temporarily unavailable",
  });
}

function sendRequired(res, policy) {
  return res.status(428).json({
    code: "TERMS_ACCEPTANCE_REQUIRED", policy,
    message: "Accept the current Terms of Use before publishing",
  });
}

async function requireTerms(req, res, next) {
  try {
    const { policy, accepted } = await status(req.user_id);
    if (policy && !accepted) return sendRequired(res, policy);
    return next();
  } catch (error) {
    return sendError(res, error);
  }
}

// Deactivation remains available. Include the flag in the UPDATE predicate so
// concurrent toggles cannot turn an allowed deactivation into publication.
async function listingActivation(userId) {
  try {
    const { policy, accepted } = await status(userId);
    return { allowed: !policy || accepted, reject: policy && !accepted
      ? (res) => sendRequired(res, policy) : null };
  } catch (error) {
    return { allowed: false, reject: (res) => sendError(res, error) };
  }
}

module.exports = { status, accept, requireTerms, listingActivation, sendError };
