require("dotenv").config();

const express = require("express");
const cors = require("cors");
const requestIp = require("request-ip");
const path = require("path");
const { STATUS_CODES } = require("node:http");

const { asyncLocalStorage } = require("./db/database");
const logger = require("./utils/logger");
const httpLogger = require("./middleware/httpLogger");
const emailService = require("./utils/emailSender");
const moderationServices = require("./services/moderationServices");
const jwtChecker = require("./middleware/jwtChecker");
const communityServices = require("./services/communityServices");

const app = express();

app.set("trust proxy", true);

app.use((req, res, next) => asyncLocalStorage.run({ userId: null }, next));

app.use(cors());
app.use(express.json());
app.use("/api/chatbot", (error, req, res, next) => {
  if (error.type === "entity.parse.failed") {
    return res.status(400).json({ message: "Invalid chat request" });
  }
  return next(error);
});
app.use(requestIp.mw());
app.use(httpLogger);

// Routes
const loginRoutes = require("./routes/loginRoutes");
const userRoutes = require("./routes/userManageRoutes");
const subsidiesRoutes = require("./routes/subsidiesRoutes");
const farmCropRoutes = require("./routes/farmCropRoutes");
const diseaseRemediesRoutes = require("./routes/diseaseRemediesRoutes");
const profileRoutes = require("./routes/profileRoutes");
const feedbackRoutes = require("./routes/feedbackRoutes");
const syncRoutes = require("./routes/syncRoutes");
const forgotPasswordRoutes = require("./routes/forgotPasswordRoutes");
const emailVerificationRoutes = require("./routes/emailVerificationRoutes");
const developerRoutes = require("./routes/developerRoutes");
const farmStoreRoutes = require("./routes/farmStoreRoutes");
const retailManagementRoutes = require("./routes/retailManagementRoutes");
const marketPlaceRoutes = require("./routes/marketPlaceRoutes");
const shopImageRoutes = require("./routes/shopImageRoutes");
const productImageRoutes = require("./routes/productImageRoutes");
const aiChatRoutes = require("./routes/aiChatRoutes");
const communityRoutes = require("./routes/communityRoutes");
const moderationRoutes = require("./routes/moderationRoutes");
const visitorAnalytics = require("./routes/visitorAnalyticsRoutes");

// AI Chatbot route
app.use("/api/chatbot", aiChatRoutes);

app.use("/api/shop-images", shopImageRoutes);
app.use("/api/product-images", productImageRoutes);
app.use("/api", loginRoutes);
app.use("/api/users", userRoutes);
app.use("/api/subsidies", subsidiesRoutes);
app.use("/api/farmcrop", farmCropRoutes);
app.use("/api/diseaseRemedies", diseaseRemediesRoutes);
app.use("/api/profile", profileRoutes);
app.use("/api/feedback", feedbackRoutes);
app.use("/api/sync", syncRoutes);
app.use("/api/forgot-password", forgotPasswordRoutes);
app.use("/api/email-verification", emailVerificationRoutes);
app.use("/api/developer", developerRoutes);
app.use("/api/farmstore", farmStoreRoutes);
app.use("/api/retail", retailManagementRoutes);
app.use("/api/marketplace", marketPlaceRoutes);
app.use("/api/community", communityRoutes);
app.use("/api/moderation", moderationRoutes);
app.use("/api/analytics", visitorAnalytics.router);
app.use(
  "/api/account-deletion",
  require("./routes/accountDeletionRoutes").router,
);
app.use("/api/terms", require("./routes/termsRoutes"));

// Static files
app.use(
  "/uploads/community",
  jwtChecker,
  async (req, res, next) => {
    res.set("Cache-Control", "private, no-store");
    try {
      const mediaUrl = `/uploads/community${req.path}`;
      if (!(await communityServices.isMediaVisible(req.user_id, mediaUrl)))
        return res.sendStatus(404);
      next();
    } catch (error) {
      logger.error("Community media visibility check failed", error);
      res.sendStatus(404);
    }
  },
  express.static(path.join(__dirname, "uploads/community"), {
    cacheControl: false,
  }),
);
app.use(
  "/uploads/product_image",
  async (req, res, next) => {
    try {
      const imageUrl = `/uploads/product_image${req.path}`;
      if (!(await moderationServices.isProductImageVisible(imageUrl)))
        return res.sendStatus(404);
      next();
    } catch (error) {
      logger.error("Product image visibility check failed", error);
      res.sendStatus(404);
    }
  },
  express.static(path.join(__dirname, "uploads/product_image")),
);
app.use(
  "/uploads/profile_images",
  express.static(path.join(__dirname, "uploads/profile_images")),
);
app.use(
  "/uploads/shop_images",
  express.static(path.join(__dirname, "uploads/shop_images")),
);
const { diagnosisMediaRoutes } = require("./routes/diagnosisMediaRoutes");
app.use(
  "/uploads/images",
  diagnosisMediaRoutes(path.join(__dirname, "uploads/images")),
);
app.use("/models", express.static(path.join(__dirname, "models")));

app.use("/api", (_req, res) => {
  res.set("Cache-Control", "no-store");
  res.status(404).json({ success: false, message: "API endpoint not found." });
});

app.use("/api", (error, _req, res, next) => {
  if (res.headersSent) return next(error);

  const candidate = error.status ?? error.statusCode;
  const status =
    Number.isInteger(candidate) && candidate >= 400 && candidate <= 599
      ? candidate
      : 500;
  if (status >= 500) {
    console.error("Unhandled API error", {
      status,
      name: error.name,
      code: error.code,
    });
  }
  const message =
    status >= 500
      ? "AGRHI could not complete this request. Please try again."
      : STATUS_CODES[status] || "Invalid request.";
  res.set("Cache-Control", "no-store");
  return res.status(status).json({ success: false, message });
});

const PORT = process.env.PORT || 5000;

app.listen(PORT, () => {
  logger.server(`Server started on port ${PORT}`);
  visitorAnalytics.startRetention();
  require("./services/accountDeletionWorker").startWorker({
    sendRequestNotice: (details) => emailService.sendAccountDeletionRequestedEmail(details),
    sendCompletion: (to) => emailService.sendAccountDeletedEmail(to),
    reportFailure: (operation, failure) => {
      const code = failure?.code;
      const suffix =
        typeof code === "string" && /^[A-Z0-9_]{1,40}$/.test(code)
          ? ` (${code})`
          : "";
      logger.error(
        `Account deletion worker failed during ${operation}${suffix}`,
      );
    },
  });
  logger.server("All services initialized — ready to handle requests");
  void emailService.testConnection();
});
