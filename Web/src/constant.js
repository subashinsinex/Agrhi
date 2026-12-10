// production: https://www.farmlead.in/v1
// local: http://10.21.79.141:5000

export function resolveApiBase(value, production) {
  if (!value) return production ? null : "https://www.farmlead.in/v1";
  try {
    const url = new URL(value);
    if ((url.protocol !== "https:" && (production || url.protocol !== "http:")) ||
        url.username || url.password || url.href.includes("?") || url.href.includes("#") ||
        !["/", "/v1", "/v1/"].includes(url.pathname)) return null;
    return url.pathname === "/" ? url.origin : `${url.origin}/v1`;
  } catch {
    return null;
  }
}

const SERVER_ADDR = resolveApiBase(
  process.env.REACT_APP_API_ORIGIN,
  process.env.NODE_ENV === "production",
);
const API_ORIGIN = SERVER_ADDR && new URL(SERVER_ADDR).origin;

export function resolveServerUrl(path) {
  if (SERVER_ADDR && /^\/(?![/\\]|v1\/)/.test(path)) {
    return new URL(`${SERVER_ADDR}${path}`);
  }
  return new URL(path, SERVER_ADDR ? `${SERVER_ADDR}/` : undefined);
}

const DESKTOP_BREAKPOINT = 1024;
export { SERVER_ADDR, API_ORIGIN, DESKTOP_BREAKPOINT };
