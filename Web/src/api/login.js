import axios from "axios";
import { API_ORIGIN, SERVER_ADDR } from "../constant";

const apiOptions = { adapter: "fetch", fetchOptions: { redirect: "error" } };
const axiosInstance = axios.create({ baseURL: SERVER_ADDR, ...apiOptions });
let generation = 0;
let pendingRefresh;
let lastSession;
const recentAccess = new Set();

function currentSession() {
  const refresh = localStorage.getItem("refresh_token");
  const access = localStorage.getItem("access_token");
  if (lastSession?.refresh !== refresh || lastSession?.generation !== generation) {
    recentAccess.clear();
  }
  if (access) {
    recentAccess.add(access);
    if (recentAccess.size > 8) recentAccess.delete(recentAccess.values().next().value);
  }
  lastSession = { refresh, access, generation };
  return lastSession;
}

function sessionMatches(session, callback) {
  return session.generation === generation &&
    session.refresh === localStorage.getItem("refresh_token") &&
    (!callback || callback());
}

export function storeSession({ access_token, refresh_token }) {
  if (!access_token || !refresh_token) return false;
  generation++;
  localStorage.setItem("access_token", access_token);
  localStorage.setItem("refresh_token", refresh_token);
  return true;
}

export function clearSession() {
  generation++;
  localStorage.removeItem("access_token");
  localStorage.removeItem("refresh_token");
}

function refreshSession(session) {
  if (pendingRefresh?.session.refresh === session.refresh &&
      pendingRefresh?.session.generation === session.generation) {
    return pendingRefresh.result;
  }
  const entry = {
    session,
    result: refreshAccessToken(session.refresh).then(result => {
      if (sessionMatches(session) && result.success) {
        localStorage.setItem("access_token", result.access_token);
      }
      return result;
    }).finally(() => {
      if (pendingRefresh === entry) pendingRefresh = undefined;
    }),
  };
  pendingRefresh = entry;
  return entry.result;
}

const staleRequest = () => new axios.CanceledError("Account session changed");

axiosInstance.interceptors.request.use(config => {
  const authorization = config.headers.get("Authorization");
  const origin = SERVER_ADDR && new URL(axiosInstance.getUri(config), SERVER_ADDR).origin;
  if (!API_ORIGIN || origin !== API_ORIGIN) throw staleRequest();
  if (!authorization) return config;

  const session = currentSession();
  if (!session.access || !session.refresh ||
      !recentAccess.has(/^Bearer (.+)$/i.exec(authorization)?.[1]) ||
      (config.agrhiSession && !sessionMatches(config.agrhiSession, config.sessionIsCurrent)) ||
      (config.sessionIsCurrent && !config.sessionIsCurrent())) throw staleRequest();

  config.agrhiSession = session;
  config.headers.set("Authorization", `Bearer ${session.access}`);
  return config;
});

axiosInstance.interceptors.response.use(
  response => {
    const { agrhiSession, sessionIsCurrent } = response.config;
    if (agrhiSession && !sessionMatches(agrhiSession, sessionIsCurrent)) throw staleRequest();
    return response;
  },
  async error => {
    const config = error.config;
    const session = config?.agrhiSession;
    if (!session) throw error;
    if (!sessionMatches(session, config.sessionIsCurrent)) throw staleRequest();
    if (error.response?.status !== 401 || config._retry) throw error;

    const latest = currentSession();
    const result = latest.access !== session.access
      ? { success: true }
      : await refreshSession(session);
    if (!sessionMatches(session, config.sessionIsCurrent)) throw staleRequest();
    if (result.success) {
      config._retry = true;
      return axiosInstance(config);
    }
    if (result.rejected) {
      clearSession();
      window.location.replace("/login");
    }
    throw error;
  },
);

// Login API function
export async function login(phone_number, password, platform) {
  try {
    const response = await axios.post(
      `${SERVER_ADDR}/api/login`,
      {
        phone_number,
        password,
        platform,
      },
      apiOptions,
    );
    return {
      success: true,
      access_token: response.data.access_token,
      refresh_token: response.data.refresh_token,
      message: response.data.message,
    };
  } catch (error) {
    if (error.response) {
      // Backend error response
      return { success: false, message: error.response.data.message };
    } else {
      // Network/server error
      return { success: false, message: "Login failed, server error." };
    }
  }
}

// Reactivate only the session that started the request.
async function refreshAccessToken(refreshToken) {
  try {
    const response = await axios.post(
      `${SERVER_ADDR}/api/refreshtoken`,
      { refresh_token: refreshToken },
      apiOptions,
    );
    const accessToken = response.data?.access_token;
    return typeof accessToken === "string" && accessToken
      ? { success: true, access_token: accessToken }
      : { success: false };
  } catch (error) {
    const status = error.response?.status;
    return { success: false, rejected: [401, 403, 410].includes(status) };
  }
}

export { axiosInstance };
