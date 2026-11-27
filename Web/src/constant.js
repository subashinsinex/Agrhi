export function resolveApiOrigin(value, production) {
  if (!value) return production ? null : "http://10.21.79.141:5000";
  try {
    const url = new URL(value);
    if ((url.protocol !== "https:" && (production || url.protocol !== "http:")) ||
        url.username || url.password || url.href.includes("?") || url.href.includes("#") ||
        url.pathname !== "/") return null;
    return url.origin;
  } catch {
    return null;
  }
}

const SERVER_ADDR = resolveApiOrigin(
  process.env.REACT_APP_API_ORIGIN,
  process.env.NODE_ENV === "production",
);

const DESKTOP_BREAKPOINT = 1024;
export { SERVER_ADDR, DESKTOP_BREAKPOINT };
