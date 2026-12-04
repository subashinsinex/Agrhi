require("dotenv").config();

const express = require("express");
const cors = require("cors");
const requestIp = require("request-ip");
const path = require("path");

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
app.use("/api/account-deletion", require("./routes/accountDeletionRoutes").router);
app.use("/api/terms", require("./routes/termsRoutes"));

// Static files
app.use("/uploads/community", jwtChecker, async (req, res, next) => {
  res.set("Cache-Control", "private, no-store");
  try {
    const mediaUrl = `/uploads/community${req.path}`;
    if (!await communityServices.isMediaVisible(req.user_id, mediaUrl)) return res.sendStatus(404);
    next();
  } catch (error) {
    logger.error("Community media visibility check failed", error);
    res.sendStatus(404);
  }
}, express.static(path.join(__dirname, "uploads/community"), { cacheControl: false }));
app.use("/uploads/product_image", async (req, res, next) => {
  try {
    const imageUrl = `/uploads/product_image${req.path}`;
    if (!await moderationServices.isProductImageVisible(imageUrl)) return res.sendStatus(404);
    next();
  } catch (error) {
    logger.error("Product image visibility check failed", error);
    res.sendStatus(404);
  }
}, express.static(path.join(__dirname, "uploads/product_image")));
app.use("/uploads/profile_images", express.static(path.join(__dirname, "uploads/profile_images")));
app.use("/uploads/shop_images", express.static(path.join(__dirname, "uploads/shop_images")));
const { diagnosisMediaRoutes } = require("./routes/diagnosisMediaRoutes");
app.use("/uploads/images", diagnosisMediaRoutes(path.join(__dirname, "uploads/images")));
app.use("/models", express.static(path.join(__dirname, "models")));

const PORT = process.env.PORT || 5000;

app.listen(PORT, async () => {
  logger.server(`Server started on port ${PORT}`);
  await emailService.testConnection();
  require("./services/accountDeletionWorker").startWorker(
    to => emailService.sendAccountDeletionEmail(to),
    () => logger.error('Account deletion worker could not process a step'),
  );
  logger.server("All services initialized — ready to handle requests");
});
