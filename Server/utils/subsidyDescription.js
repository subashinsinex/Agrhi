// Preserve availability metadata in the existing text column. Legacy descriptions
// have no header and continue to be returned as plain text by the API.
const header = "AGRHI subsidy availability: ";

function writeSubsidyDescription(description, {
  application_opens_on = null,
  application_closes_on = null,
  availability_note = null,
  archive_reason = null,
} = {}) {
  const fields = { application_opens_on, application_closes_on, availability_note, archive_reason };
  if (Object.values(fields).every(value => value === null) && !description.startsWith(header)) {
    return description;
  }
  return `${header}${JSON.stringify(fields)}\n${description}`;
}

function readSubsidyDescription(value) {
  const stored = value ?? "";
  const content = {
    description: stored,
    application_opens_on: null,
    application_closes_on: null,
    availability_note: null,
    archive_reason: null,
  };
  if (!stored.startsWith(header)) return content;

  const end = stored.indexOf("\n");
  try {
    if (end === -1) throw new Error("Missing availability header");
    const fields = JSON.parse(stored.slice(header.length, end));
    for (const key of Object.keys(content)) {
      if (key !== "description" && typeof fields[key] === "string") content[key] = fields[key];
    }
    content.description = stored.slice(end + 1);
  } catch {
    content.archive_reason = "The saved availability information needs review.";
  }
  return content;
}

module.exports = { readSubsidyDescription, writeSubsidyDescription };
