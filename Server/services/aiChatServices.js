// services/aiChatServices.js
const Groq = require("groq-sdk");
const { v4: uuidv4 } = require("uuid");
const { query } = require("../db/database");
const { getPublicAnswer } = require("./publicFaqCache");
const { responseConfig, SYSTEM_PROMPT } = require("./aiChatConfig");

const groq = new Groq({ apiKey: process.env.GROQ_API_KEY });
// ─── Token Utilities ──────────────────────────────────────────────────────────

const estimateTokens = (text) => Math.ceil(text.length / 4);

const MAX_HISTORY_TOKENS = 3000;
const WINDOW_LIMIT = 6;

const trimHistoryToTokenBudget = (messages) => {
  let total = 0;
  const trimmed = [];
  for (let i = messages.length - 1; i >= 0; i--) {
    const tokens = estimateTokens(messages[i].content);
    if (total + tokens > MAX_HISTORY_TOKENS) break;
    trimmed.unshift(messages[i]);
    total += tokens;
  }
  return trimmed;
};

// ─── Session Management ───────────────────────────────────────────────────────

const createSession = async (user_Id, title = "New Chat") => {
  const sessionId = uuidv4();
  const result = await query(
    `INSERT INTO chat_sessions (session_id, user_id, title)
     VALUES ($1, $2, $3)
     RETURNING session_id, user_id, title, created_at, updated_at`,
    [sessionId, user_Id, title],
  );
  return result.rows[0];
};

const getUserSessions = async (user_Id) => {
  const result = await query(
    `SELECT s.session_id, s.title, s.created_at, s.updated_at,
            COUNT(m.message_id) AS message_count
     FROM chat_sessions s
     LEFT JOIN chat_messages m ON s.session_id = m.session_id
     WHERE s.user_id = $1 AND s.is_active = TRUE
     GROUP BY s.session_id
     ORDER BY s.updated_at DESC`,
    [user_Id],
  );
  return result.rows;
};

const deleteSession = async (sessionId, user_Id) => {
  const result = await query(
    `UPDATE chat_sessions
     SET is_active = FALSE, updated_at = CURRENT_TIMESTAMP
     WHERE session_id = $1 AND user_id = $2
     RETURNING session_id`,
    [sessionId, user_Id],
  );
  return result.rows[0];
};

// ─── Message Management ───────────────────────────────────────────────────────

const getSessionMessages = async (sessionId, user_Id) => {
  const result = await query(
    `SELECT m.message_id, m.role, m.content, m.created_at
     FROM chat_messages m JOIN chat_sessions s USING (session_id)
     WHERE s.session_id = $1 AND s.user_id = $2 AND s.is_active = TRUE
     ORDER BY m.created_at ASC, m.role DESC, m.message_id ASC`,
    [sessionId, user_Id],
  );
  return result.rows;
};

function sessionUnavailable() {
  return Object.assign(new Error("Session not found or unauthorized"), {
    code: "CHAT_SESSION_UNAVAILABLE",
  });
}

// Gate both messages on the same session UPDATE. Migration 004's account
// trigger serializes that write with deletion claim, without holding a lock
// during the provider request. Closing a session also prevents the update.
async function saveExchange(userId, sessionId, message, reply) {
  const userMessageId = uuidv4();
  const assistantMessageId = uuidv4();
  try {
    const { rowCount } = await query(
      `WITH active_session AS (
         UPDATE chat_sessions SET updated_at=clock_timestamp()
         WHERE session_id=$1 AND user_id=$2 AND is_active=TRUE
         RETURNING session_id, updated_at
       ), user_message AS (
         INSERT INTO chat_messages (message_id, session_id, role, content, created_at)
         SELECT $3, session_id, 'user', $4, updated_at FROM active_session
       )
       INSERT INTO chat_messages (message_id, session_id, role, content, created_at)
       SELECT $5, session_id, 'assistant', $6, updated_at + interval '1 microsecond' FROM active_session`,
      [sessionId, userId, userMessageId, message, assistantMessageId, reply],
    );
    if (!rowCount) throw sessionUnavailable();
    return { userMessageId, assistantMessageId };
  } catch (error) {
    if (error.code === "P4410") throw sessionUnavailable();
    throw error;
  }
}

const chat = async (userId, sessionId, userMessage) => {
  const { rows } = await query(
    `SELECT h.role, h.content
     FROM chat_sessions s LEFT JOIN LATERAL (
       SELECT role, content FROM chat_messages
       WHERE session_id=s.session_id
       ORDER BY created_at DESC, role ASC, message_id DESC LIMIT $3
     ) h ON TRUE
     WHERE s.session_id=$1 AND s.user_id=$2 AND s.is_active=TRUE`,
    [sessionId, userId, WINDOW_LIMIT],
  );
  if (!rows.length) throw sessionUnavailable();
  const history = rows[0].role == null ? [] : rows.reverse();
  const cached = await getPublicAnswer(userMessage, history.length !== 0);
  let reply = cached;
  let usage = null;
  if (cached === null) {
    // The pinned SDK logs request options and responses verbatim in this mode.
    if (process.env.DEBUG === "true") {
      console.warn("Chat inference disabled while SDK debug logging is enabled");
      throw new Error("Chat inference unavailable");
    }
    const result = await groq.chat.completions.create({
      ...responseConfig,
      messages: [
        { role: "system", content: SYSTEM_PROMPT },
        ...trimHistoryToTokenBudget(history),
        { role: "user", content: userMessage },
      ],
    });
    reply = result.choices[0]?.message?.content;
    if (typeof reply !== "string" || !reply.trim()) throw new Error("No chat response available");
    usage = result.usage;
  }

  const ids = await saveExchange(userId, sessionId, userMessage, reply);
  return { sessionId, ...ids, reply, source: cached === null ? "llm" : "cache", usage };
};

module.exports = {
  createSession,
  getUserSessions,
  deleteSession,
  getSessionMessages,
  chat,
};
