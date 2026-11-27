const ADMIN_CATEGORY_ID = "4bf987aa-5067-4f07-a827-9c685e1fd1c1";
const PUBLIC_ROLES = new Map([
  ["Farmer", "agrhi_farmer"],
  ["Consumer", "agrhi_consumer"],
  ["Retailer", "agrhi_retailer"],
  ["Expert", "agrhi_expert"],
]);

function roleFor(categoryId, category) {
  return categoryId === ADMIN_CATEGORY_ID ? "agrhi_admin" : PUBLIC_ROLES.get(category);
}

async function isAdministrator(db, userId, lock = false) {
  const { rowCount } = await db.query(
    `SELECT 1 FROM user_details WHERE user_id=$1 AND category_id=$2 ${lock ? "FOR SHARE" : ""}`,
    [userId, ADMIN_CATEGORY_ID],
  );
  return rowCount === 1;
}

module.exports = { ADMIN_CATEGORY_ID, PUBLIC_ROLES, roleFor, isAdministrator };
