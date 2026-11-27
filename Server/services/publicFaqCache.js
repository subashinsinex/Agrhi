const { createHash } = require("node:crypto");
const { basePool } = require("../db/database");
const { responseConfig, promptVersion } = require("./aiChatConfig");

// Only complete, locale-specific phrases can select a public entry. Free text
// and any chat with existing context use the normal model path.
const publicQuestions = new Map([
  ["what is crop rotation", { id: "crop-rotation-definition", language: "en" }],
  ["what is drip irrigation", { id: "drip-irrigation-definition", language: "en" }],
]);

function classifyPublicQuestion(message) {
  if (typeof message !== "string" || message.length > 120) return null;
  const canonical = message.trim().replace(/ +/g, " ").replace(/\?$/, "").toLowerCase();
  return publicQuestions.get(canonical) || null;
}

function faqCacheKey(entry, config) {
  return createHash("sha256").update(JSON.stringify([
    "agrhi-public-faq-v1", entry.id, entry.language, config.catalogVersion,
    config.model, config.promptVersion, config.temperature, config.max_tokens,
  ])).digest("hex");
}

async function getPublicAnswer(message, hasHistory) {
  const catalogVersion = process.env.AGRHI_AI_PUBLIC_FAQ_VERSION;
  if (hasHistory || !catalogVersion) return null;
  const entry = classifyPublicQuestion(message);
  if (!entry) return null;
  try {
    const { rows: [match] } = await basePool.query(
      "SELECT answer FROM public.ai_public_faq_cache WHERE cache_key=$1 AND created_at <= now() AND expires_at > now()",
      [faqCacheKey(entry, { ...responseConfig, promptVersion, catalogVersion })],
    );
    return match?.answer || null;
  } catch {
    console.warn("Public FAQ cache unavailable");
    return null;
  }
}

module.exports = { classifyPublicQuestion, faqCacheKey, getPublicAnswer };
