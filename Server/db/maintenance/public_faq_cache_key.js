// Print a key for reviewed catalog content. This command does not connect to a database.
const { classifyPublicQuestion, faqCacheKey } = require("../../services/publicFaqCache");
const { responseConfig, promptVersion } = require("../../services/aiChatConfig");

const [catalogVersion, canonicalQuestion] = process.argv.slice(2);
const entry = classifyPublicQuestion(canonicalQuestion);
if (!catalogVersion || !entry) {
  console.error("Provide an approved catalog version and an allowlisted FAQ question.");
  process.exitCode = 1;
} else {
  console.log(faqCacheKey(entry, { ...responseConfig, promptVersion, catalogVersion }));
}
