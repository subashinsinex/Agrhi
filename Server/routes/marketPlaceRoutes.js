const express = require("express");
const router = express.Router();
const marketplaceService = require("../services/marketPlaceServices");
const jwtChecker = require("../middleware/jwtChecker");
const adminChecker = require("../middleware/adminChecker");

router.use((req, res, next) => {
  res.set('Cache-Control', 'private, no-store');
  next();
});

router.get("/admin/products", jwtChecker, adminChecker, marketplaceService.getAdminProducts);
router.get("/admin/products/:productId", jwtChecker, adminChecker, marketplaceService.getAdminProductDetails);
router.get("/admin/product-images/:filename", jwtChecker, adminChecker, marketplaceService.getAdminProductImage);

// Get all marketplace products (farm + retail) by location
router.get("/products", jwtChecker, (req, res, next) => {
  
  marketplaceService.getMarketplaceProducts(req, res, next);
});

// Get single product details by ID
router.get("/products/:productId", jwtChecker, (req, res, next) => {
  
  marketplaceService.getProductDetails(req, res, next);
});

// Get marketplace stats by location
router.get("/stats", jwtChecker, (req, res, next) => {
  
  marketplaceService.getMarketplaceStats(req, res, next);
});

// Search nearby sellers (farmers and retailers)
router.get("/sellers", jwtChecker, (req, res, next) => {
  
  marketplaceService.searchSellers(req, res, next);
});

module.exports = router;
