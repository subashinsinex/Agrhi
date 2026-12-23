const express = require("express");
const { createHash, randomUUID } = require("node:crypto");
const { basePool } = require("../db/database");
const jwtChecker = require("../middleware/jwtChecker");
const adminChecker = require("../middleware/adminChecker");
const logger = require("../utils/logger");

const router = express.Router();
const today = "(CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Kolkata')::date";
const sessionTimeout = "interval '30 minutes'";
const uuidV4 = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

router.post("/visit", async (req, res) => {
  res.set("Cache-Control", "no-store");
  const { source, visitorId } = req.body || {};
  if ((source !== "web" && source !== "app") ||
      typeof visitorId !== "string" || visitorId.length !== 36 || !uuidV4.test(visitorId)) {
    return res.status(400).json({ message: "Invalid visitor activity." });
  }
  if (source === "web" && (req.get("Sec-GPC") === "1" || req.get("DNT") === "1")) {
    return res.sendStatus(204);
  }

  const digest = createHash("sha256").update(`${source}:${visitorId.toLowerCase()}`).digest();
  if (source === "web") {
    // The session update and its daily counts commit together, including for simultaneous tabs.
    await basePool.query(
      `WITH browser_session AS (
         INSERT INTO public.website_visitor_sessions AS active (visitor_digest, session_id, last_seen_at)
         VALUES ($1, $2, statement_timestamp())
         ON CONFLICT (visitor_digest) DO UPDATE SET
           session_id = CASE
             WHEN active.last_seen_at <= EXCLUDED.last_seen_at - ${sessionTimeout} THEN EXCLUDED.session_id
             ELSE active.session_id
           END,
           last_seen_at = GREATEST(active.last_seen_at, EXCLUDED.last_seen_at)
         RETURNING (session_id = $2)::integer AS new_visit
       )
       INSERT INTO public.visitor_activity AS activity (activity_date, source, visitor_digest, visit_count)
       SELECT ${today}, 'web', $1, new_visit FROM browser_session
       ON CONFLICT (activity_date, source, visitor_digest) DO UPDATE SET
         activity_count = activity.activity_count + 1,
         visit_count = activity.visit_count + EXCLUDED.visit_count`,
      [digest, randomUUID()],
    );
  } else {
    await basePool.query(
      `INSERT INTO public.visitor_activity AS activity (activity_date, source, visitor_digest)
       VALUES (${today}, 'app', $1)
       ON CONFLICT (activity_date, source, visitor_digest)
       DO UPDATE SET activity_count = activity.activity_count + 1`,
      [digest],
    );
  }
  return res.sendStatus(204);
});

router.get("/summary", jwtChecker, adminChecker, async (req, res) => {
  res.set("Cache-Control", "private, no-store");
  const days = req.query.days ?? "30";
  if (days !== "7" && days !== "30") {
    return res.status(400).json({ message: "Choose a 7-day or 30-day period." });
  }

  const { rows } = await basePool.query(
    `SELECT source, activity_date::text AS date,
            COUNT(DISTINCT visitor_digest) AS visitors, SUM(activity_count) AS events,
            SUM(visit_count) AS visits
     FROM public.visitor_activity
     WHERE activity_date BETWEEN ${today} - ($1::integer - 1) AND ${today}
     GROUP BY GROUPING SETS ((source), (activity_date, source))
     ORDER BY activity_date DESC NULLS FIRST, source`,
    [days],
  );
  const totals = { web: { visitors: 0, events: 0, visits: 0 }, app: { visitors: 0, events: 0 } };
  const daily = [];
  for (const { source, date, visitors, events, visits } of rows) {
    const counts = { visitors: Number(visitors), events: Number(events) };
    if (source === "web") counts.visits = Number(visits);
    if (date === null) totals[source] = counts;
    else daily.push({ date, source, ...counts });
  }
  return res.json({ totals, daily });
});

function startRetention() {
  const prune = async () => {
    try {
      await basePool.query(`DELETE FROM public.visitor_activity WHERE activity_date < ${today} - 89`);
      await basePool.query(
        `DELETE FROM public.website_visitor_sessions WHERE last_seen_at <= CURRENT_TIMESTAMP - ${sessionTimeout}`,
      );
    } catch (error) {
      if (error.code !== "42P01") logger.error("Visitor analytics retention failed");
    }
  };
  void prune();
  setInterval(prune, 24 * 60 * 60 * 1000).unref();
}

module.exports = { router, startRetention };
