const logger = require("./logger");
const sharp = require("sharp");
const fs = require("node:fs/promises");

async function writeImage(fullPath, image, keepIfSmaller = 0) {
  const tempPath = fullPath + ".tmp";
  try {
    const output = await image.toFile(tempPath);
    if (keepIfSmaller && output.size >= keepIfSmaller) {
      await fs.unlink(tempPath);
      return false;
    }
    await fs.rename(tempPath, fullPath);
    return true;
  } catch (error) {
    await fs.unlink(tempPath).catch(cleanupError => {
      if (cleanupError.code !== "ENOENT") logger.warn("Image temporary file cleanup failed");
    });
    throw error;
  }
}

async function compressImageInPlace(fullPath, options = {}) {
  const { width = 1024, quality = 70 } = options;
  await writeImage(fullPath, (options.image ?? sharp(fullPath))
    .resize({ width, withoutEnlargement: true })
    .jpeg({ quality }));
}

const maxImageBytes = 20 * 1024 * 1024;
const maxEdge = 1920;
const waiting = [];
let active = 0;
const invalid = () => Object.assign(new Error("Use a valid JPEG, PNG or WebP image"), { status: 400 });

// Limit the loaders Sharp will invoke on untrusted input. Metadata and full
// decoding below still have to validate the image.
function matchesSignature(input, format) {
  if (input.length < 12) return false;
  switch (format) {
    case "jpeg": return input.readUIntBE(0, 3) === 0xffd8ff;
    case "png": return input.readUInt32BE(0) === 0x89504e47 && input.readUInt32BE(4) === 0x0d0a1a0a;
    case "webp": return input.toString("latin1", 0, 4) === "RIFF" && input.toString("latin1", 8, 12) === "WEBP";
    default: return false;
  }
}

// Queue paths, not buffers. Only two Community decodes run per server process.
async function optimizeCommunityImage(file) {
  if (file.size > maxImageBytes) {
    throw Object.assign(new Error("Image exceeds 20 MiB"), { status: 413 });
  }
  if (active >= 2) {
    if (waiting.length >= 8) {
      throw Object.assign(new Error("Image processing busy. Please retry."), { status: 503 });
    }
    await new Promise(resolve => waiting.push(resolve));
  } else {
    active++;
  }
  try {
    const input = await fs.readFile(file.path);
    if (input.length !== file.size || !matchesSignature(input, file.format)) throw invalid();
    const image = sharp(input, { limitInputPixels: 50_000_000, failOn: "warning" });
    const meta = await image.metadata().catch(() => null);
    if (!meta || meta.format !== file.format ||
        !meta.width || !meta.height || Math.max(meta.width, meta.height) > 12000 ||
        (meta.pages ?? 1) !== 1) throw invalid();

    const clean = Math.max(meta.width, meta.height) <= maxEdge &&
      !meta.orientation && !meta.exif && !meta.iptc && !meta.icc && !meta.xmp &&
      !meta.comments?.length && !meta.hasProfile;
    const extension = meta.format === "jpeg" ? "jpg" : meta.format;
    if (clean && input.length <= 512 * 1024) {
      // Metadata alone can succeed for a truncated image. Decode without encoding.
      await image.raw().toBuffer().catch(() => { throw invalid(); });
      return extension;
    }

    // Auto-orient before Sharp drops EXIF. Never enlarge, crop or flatten alpha.
    const output = image.rotate()
      .resize({ width: maxEdge, height: maxEdge, fit: "inside", withoutEnlargement: true })
      .webp({ quality: 85, alphaQuality: 100, effort: 4 });
    const replaced = await writeImage(file.path, output, clean ? input.length : 0)
      .catch(error => { if (error.code) throw error; throw invalid(); });
    return replaced ? "webp" : extension;
  } finally {
    const next = waiting.shift();
    if (next) next();
    else active--;
  }
}

module.exports = { compressImageInPlace, optimizeCommunityImage, maxImageBytes };
