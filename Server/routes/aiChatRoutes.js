const express = require("express");
const router = express.Router();
const aiChatServices = require("../services/aiChatServices");
const jwtChecker = require("../middleware/jwtChecker");
const { createRateLimit } = require("../utils/rateLimit");

const MAX_MESSAGE_LENGTH = 8000;
const chatMessages = createRateLimit({ limit: 30, windowMs: 10 * 60 * 1000 });

router.use((req, res, next) => {
  res.set("Cache-Control", "private, no-store");
  next();
});

// Create new chat session
router.post("/createSession", jwtChecker, async (req, res) => {
  try {
    const title = req.body?.title;
    if (title != null && typeof title !== "string") {
      return res.status(400).json({ message: "Chat title must be text" });
    }
    const session = await aiChatServices.createSession(req.user_id, title?.trim() || undefined);
    res.status(201).json(session);
  } catch (error) {
    if (error?.code === "P4410") {
      return res.status(410).json({ success: false, code: "ACCOUNT_REMOVAL", message: "Account access has ended" });
    }
    const code = typeof error?.code === "string" && /^[A-Z0-9]{5}$/.test(error.code)
      ? error.code
      : "unknown";
    console.warn("Chat createSession failed", { code });
    res.status(500).json({ message: "Error creating session" });
  }
});

// Get all sessions for logged-in user
router.get("/getSessions", jwtChecker, async (req, res) => {
  try {
    const sessions = await aiChatServices.getUserSessions(req.user_id);
    res.json(sessions);
  } catch (error) {
    console.warn("Chat getSessions failed");
    res.status(500).json({ message: "Error fetching sessions" });
  }
});

// Soft delete a session
router.delete("/deleteSession/:sessionId", jwtChecker, async (req, res) => {
  try {
    const sessionId = req.params.sessionId;
    const result = await aiChatServices.deleteSession(sessionId, req.user_id);
    res.json(result);
  } catch (error) {
    console.warn("Chat deleteSession failed");
    res.status(500).json({ message: "Error deleting session" });
  }
});

// Get all messages for a session (chat history)
router.get("/getMessages/:sessionId", jwtChecker, async (req, res) => {
  try {
    const sessionId = req.params.sessionId;
    const messages = await aiChatServices.getSessionMessages(
      sessionId,
      req.user_id,
    );
    res.json(messages);
  } catch (error) {
    console.warn("Chat getMessages failed");
    res.status(500).json({ message: "Error fetching messages" });
  }
});

// Send a message and get AI reply
router.post("/chat/:sessionId", jwtChecker, async (req, res) => {
  try {
    const sessionId = req.params.sessionId;
    const { message } = req.body || {};
    if (typeof message !== "string" || message.trim() === "") {
      return res.status(400).json({ message: "Message cannot be empty" });
    }
    if (message.length > MAX_MESSAGE_LENGTH) {
      return res.status(400).json({ message: "Message is too long" });
    }
    const retryAfter = chatMessages.take(req.user_id);
    if (retryAfter) {
      res.set("Retry-After", String(retryAfter));
      return res.status(429).json({ message: "Chat limit reached. Try again later." });
    }
    const result = await aiChatServices.chat(
      req.user_id,
      sessionId,
      message.trim(),
    );
    res.json(result);
  } catch (error) {
    if (error?.code === "CHAT_SESSION_UNAVAILABLE") {
      return res.status(403).json({ message: "Session not found or unauthorized" });
    }
    const providerStatus = Number.isInteger(error?.status) ? error.status : undefined;
    const sqlState = typeof error?.code === "string" && /^[A-Z0-9]{5}$/.test(error.code)
      ? error.code
      : undefined;
    console.warn("Chat chat failed", { providerStatus, sqlState });
    res.status(500).json({ message: "Error processing chat" });
  }
});

module.exports = router;
