const router = require("express").Router();
const jwtChecker = require("../middleware/jwtChecker");
const terms = require("../services/termsServices");

router.use((req, res, next) => {
  res.set("Cache-Control", "no-store");
  next();
});

router.get("/current", async (req, res) => {
  try {
    const { policy } = await terms.status();
    res.json({ policy });
  } catch (error) {
    terms.sendError(res, error);
  }
});

router.get("/status", jwtChecker, async (req, res) => {
  try {
    res.json(await terms.status(req.user_id));
  } catch (error) {
    terms.sendError(res, error);
  }
});

router.post("/accept", jwtChecker, async (req, res) => {
  try {
    res.json(await terms.accept(req.user_id, req.body));
  } catch (error) {
    terms.sendError(res, error);
  }
});

module.exports = router;
