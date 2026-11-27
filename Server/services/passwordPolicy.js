const message = "Use at least 8 characters with upper and lowercase letters and a number, up to 72 bytes.";

function validNewPassword(value) {
  return typeof value === "string" && [...value].length >= 8 &&
    Buffer.byteLength(value, "utf8") <= 72 && /[a-z]/.test(value) &&
    /[A-Z]/.test(value) && /[0-9]/.test(value);
}

module.exports = { message, validNewPassword };
