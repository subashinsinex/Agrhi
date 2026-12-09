const { randomUUID } = require("node:crypto");
const pool = require("../db/database");
const { readSubsidyDescription, writeSubsidyDescription } = require("../utils/subsidyDescription");

const indiaDateFormat = new Intl.DateTimeFormat("en", {
  timeZone: "Asia/Kolkata", year: "numeric", month: "2-digit", day: "2-digit",
});
const dateFormat = new Intl.DateTimeFormat("en-IN", {
  day: "numeric",
  month: "long",
  year: "numeric",
  timeZone: "UTC",
});

function catalogError(status, message) {
  return Object.assign(new Error(message), { status });
}

function normalizeDate(value) {
  if (value == null || value === "") return null;
  if (typeof value !== "string" || !/^(?!0000)\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw catalogError(400, "Application dates must use YYYY-MM-DD.");
  }
  const parsed = new Date(value);
  if (Number.isNaN(parsed.valueOf()) || parsed.toISOString().slice(0, 10) !== value) {
    throw catalogError(400, "Enter a valid application date.");
  }
  return value;
}

function formatTiming(row) {
  const date = value => dateFormat.format(new Date(value));
  const timing = [];
  if (row.application_opens_on && row.application_closes_on) {
    timing.push(`Applications: ${date(row.application_opens_on)} to ${date(row.application_closes_on)} (India time).`);
  } else if (row.application_opens_on) {
    timing.push(`Applications open ${date(row.application_opens_on)} (India time).`);
  } else if (row.application_closes_on) {
    timing.push(`Apply by ${date(row.application_closes_on)} (India time).`);
  }
  if (row.availability_note) timing.push(row.availability_note);
  return [...timing, row.description].filter(Boolean).join("\n\n");
}

async function fetchCatalog() {
  const { rows } = await pool.query(`
    SELECT s.id, s.title, s.description, s.link, st.state_name, s.state_id
    FROM subsidies s
    LEFT JOIN state st ON s.state_id = st.state_id
    ORDER BY s.title, s.id
  `);
  const parts = Object.fromEntries(indiaDateFormat.formatToParts(new Date()).map(({ type, value }) => [type, value]));
  const today = `${parts.year}-${parts.month}-${parts.day}`;
  return rows.map(row => {
    const details = readSubsidyDescription(row.description);
    let status = "published";
    if (details.archive_reason) status = "archived";
    else if (details.application_closes_on && details.application_closes_on < today) status = "expired";
    else if (details.application_opens_on && details.application_opens_on > today) status = "upcoming";
    return { ...row, ...details, catalog_status: status };
  });
}

async function getSubsidies() {
  const rows = await fetchCatalog();
  return rows
    .filter(row => row.catalog_status === "published" || row.catalog_status === "upcoming")
    .map(({ archive_reason, ...row }) => ({ ...row, description: formatTiming(row) }));
}

function getAdminSubsidies() {
  return fetchCatalog();
}

async function getStateId(client, stateName) {
  const { rows } = await client.query("SELECT state_id FROM state WHERE state_name = $1", [stateName]);
  if (rows.length !== 1) throw catalogError(400, "Choose a valid state or Central.");
  return rows[0].state_id;
}

function normalizeSubsidy(subsidy) {
  const title = typeof subsidy.title === "string" ? subsidy.title.trim() : "";
  const description = typeof subsidy.description === "string" ? subsidy.description.trim() : "";
  if (!title || title.length > 250 || !description) {
    throw catalogError(400, "Enter a title of up to 250 characters and a description.");
  }

  let url;
  try { url = new URL(subsidy.link); } catch {}
  if (!url || url.protocol !== "https:" || url.username || url.password) {
    throw catalogError(400, "Enter an official HTTPS link.");
  }

  const opensOn = normalizeDate(subsidy.application_opens_on);
  const closesOn = normalizeDate(subsidy.application_closes_on);
  if (opensOn && closesOn && opensOn > closesOn) {
    throw catalogError(400, "The application deadline must be on or after the opening date.");
  }
  const availabilityNote = typeof subsidy.availability_note === "string" ? subsidy.availability_note.trim() : "";
  return {
    title, description, link: url.href, application_opens_on: opensOn,
    application_closes_on: closesOn, availability_note: availabilityNote || null,
  };
}

function postSubsidy(subsidy) {
  return pool.accountTransaction(async client => {
    const details = normalizeSubsidy(subsidy);
    const stateId = await getStateId(client, subsidy.state_name);
    const id = randomUUID();
    await client.query(
      `INSERT INTO subsidies (title, description, link, state_id, id, created_at)
       VALUES ($1,$2,$3,$4,$5,CURRENT_TIMESTAMP)`,
      [details.title, writeSubsidyDescription(details.description, details), details.link, stateId, id],
    );
    return { message: "Subsidy created successfully", id };
  });
}

function putSubsidy(id, subsidy) {
  return pool.accountTransaction(async client => {
    const { rows: [existing] } = await client.query(
      "SELECT description FROM subsidies WHERE id=$1 FOR UPDATE", [id],
    );
    if (!existing) throw catalogError(404, "Subsidy not found.");
    const previous = readSubsidyDescription(existing.description);
    const details = normalizeSubsidy({ ...previous, ...subsidy });
    const stateId = await getStateId(client, subsidy.state_name);
    await client.query(
      "UPDATE subsidies SET title=$1, description=$2, link=$3, state_id=$4 WHERE id=$5",
      [details.title, writeSubsidyDescription(details.description, {
        ...details, archive_reason: previous.archive_reason,
      }), details.link, stateId, id],
    );
    return { message: "Subsidy updated successfully", id };
  });
}

function setArchiveReason(id, reason) {
  return pool.accountTransaction(async client => {
    const { rows: [row] } = await client.query("SELECT description FROM subsidies WHERE id=$1 FOR UPDATE", [id]);
    if (!row) throw catalogError(404, "Subsidy not found.");
    const details = readSubsidyDescription(row.description);
    await client.query("UPDATE subsidies SET description=$2 WHERE id=$1", [
      id, writeSubsidyDescription(details.description, { ...details, archive_reason: reason }),
    ]);
    return { message: reason ? "Subsidy archived successfully" : "Subsidy restored successfully" };
  });
}

function deleteSubsidy(id) {
  return setArchiveReason(id, "Archived by an administrator.");
}

function restoreSubsidy(id) {
  return setArchiveReason(id, null);
}

async function getStateNames() {
  return (await pool.query("SELECT state_name FROM state ORDER BY state_name")).rows;
}

module.exports = { getSubsidies, getAdminSubsidies, postSubsidy, putSubsidy, deleteSubsidy, restoreSubsidy, getStateNames };
