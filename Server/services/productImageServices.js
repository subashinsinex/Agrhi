const { replaceListingImage } = require("./listingImageServices");

async function replace(kind, file, productId, actorId) {
  const { image_id, image_url, previous } = await replaceListingImage(kind, file, productId, actorId);
  return { image_id, image_url, product: previous };
}

exports.saveProductImage = (file, id, actor) => replace("retail", file, id, actor);
exports.saveFarmProductImage = (file, id, actor) => replace("farm", file, id, actor);
