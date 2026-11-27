const { replaceListingImage } = require("./listingImageServices");

exports.saveShopImageForRetailer = async (file, retailerId, actorId) => {
  const { image_id, image_url } = await replaceListingImage("shop", file, retailerId, actorId);
  return { image_id, image_url, retailer: { retailer_id: retailerId, image_id, image_url } };
};
