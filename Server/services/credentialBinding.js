const { createHmac, timingSafeEqual } = require("node:crypto");

// The binding changes on every password replacement. It is scoped to the
// signing key and token purpose, and never exposes the stored password hash.
function binding(userId, passwordHash, key, kind) {
  return createHmac("sha256", key)
    .update(JSON.stringify([kind, userId, passwordHash]))
    .digest("hex");
}

function validBinding(token, passwordHash, key, kind) {
  if (typeof passwordHash !== "string" || !passwordHash ||
      token.kind !== kind || typeof token.binding !== "string" ||
      !/^[a-f0-9]{64}$/.test(token.binding)) return false;
  return timingSafeEqual(
    Buffer.from(token.binding, "hex"),
    Buffer.from(binding(token.user_id, passwordHash, key, kind), "hex"),
  );
}

module.exports = { binding, validBinding };
