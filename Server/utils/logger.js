const fs = require("fs");
const path = require("path");

// Paths + config
const logDir = path.join(__dirname, "../logs");
if (!fs.existsSync(logDir)) fs.mkdirSync(logDir, { recursive: true });

// Time helpers (IST)
function getISTTime() {
  return new Date(Date.now() + 5.5 * 60 * 60 * 1000)
    .toISOString()
    .slice(11, 19);
}

function getISTDate() {
  return new Date(Date.now() + 5.5 * 60 * 60 * 1000)
    .toISOString()
    .split("T")[0];
}

// Daily log file paths
function getLogPaths() {
  const today = getISTDate();
  return {
    appLog: path.join(logDir, `app-${today}.log`),
    errorLog: path.join(logDir, `errors-${today}.log`),
  };
}

// Format message for text logs
function formatMessage(args) {
  return args
    .map((arg) =>
      typeof arg === "object" ? JSON.stringify(arg, null, 2) : String(arg),
    )
    .join(" ");
}

// Write INFO/WARN/ERROR only to text
function writeTextLog(level, consoleFn, args, writeError = false) {
  const istTime = getISTTime();
  const message = formatMessage(args);
  const line = `[${istTime}] ${level}: ${message}\n`;
  consoleFn(line.trim());

  const { appLog, errorLog } = getLogPaths();
  fs.appendFileSync(appLog, line);
  if (writeError) fs.appendFileSync(errorLog, line);
}

// Public logger
const logger = {
  info: (...args) => writeTextLog("INFO", console.log, args),
  warn: (...args) => writeTextLog("WARN", console.warn, args),
  error: (...args) => writeTextLog("ERROR", console.error, args, true),

  server: (event) => {
    const istTime = getISTTime();
    const line = `[${istTime}] SERVER: ${event}\n`;
    console.log(line.trim());
    fs.appendFileSync(getLogPaths().appLog, line);
  },

  // HTTP requests
  http: (data) => {
    const istTime = getISTTime();
    const user = data.authenticated ? "authenticated" : "unauthenticated";
    const ip = data.hasIp ? "redacted" : "unknown";

    const format = (userLabel, ipLabel) =>
      `[${istTime}] HTTP: ${data.method} ${data.endpoint} | user=${userLabel} | ip=${ipLabel} | status=${data.status_code} | duration=${data.duration_ms}ms\n`;
    console.log(format(data.user_id || user, data.ip || ip).trim());
    fs.appendFileSync(getLogPaths().appLog, format(user, ip));
  },
};

module.exports = logger;
