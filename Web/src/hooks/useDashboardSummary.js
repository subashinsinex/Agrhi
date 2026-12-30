import { useCallback, useEffect, useState } from "react";
import { axiosInstance } from "../api/login";
import { SERVER_ADDR } from "../constant";

const PAGE = 200;

async function getContentReports(get) {
  const waiting = [];
  let offset = 0;
  let page;
  do {
    ({ reports: page = [] } = await get("/moderation/admin/reports", { limit: PAGE, offset }));
    waiting.push(...page.filter((item) => !item.reviewed_at));
    offset += page.length;
  } while (page.length === PAGE);
  const urgent = waiting.filter(({ priority }) => priority === "critical" || priority === "high").length;
  return { count: waiting.length, urgent, latest: waiting[0]?.content?.title };
}

// Each source loads and fails on its own, so one error never hides the other figures.
const SOURCES = {
  members: async (get) => ({ count: (await get("/users/getUser")).length }),
  farms: async (get) => ({ count: (await get("/farmcrop/farms")).filter((farm) => !farm.is_delete).length }),
  listings: async (get) => {
    const { products } = await get("/marketplace/admin/products");
    return { count: products.filter((product) => product.is_available).length, total: products.length };
  },
  content: getContentReports,
  accounts: async (get) => {
    const { items, next_cursor: more } = await get("/moderation/admin/reports", {
      content_type: "user", summary: true, status: "pending", limit: 100,
    });
    return { count: items.length, more: Boolean(more), latest: items[0]?.display_name };
  },
  feedback: async (get) => {
    const waiting = (await get("/feedback/getfeedback"))
      .filter(({ status }) => status === "not viewed" || status === "not_viewed");
    return { count: waiting.length, latest: waiting[0]?.message };
  },
  visitors: (get) => get("/analytics/summary", { days: "7" }),
};

export function useDashboardSummary() {
  const [attempt, setAttempt] = useState(0);
  const [summary, setSummary] = useState({});

  useEffect(() => {
    const controller = new AbortController();
    const get = async (path, params) => {
      const { data } = await axiosInstance.get(`${SERVER_ADDR}/api${path}`, {
        params,
        headers: { Authorization: `Bearer ${localStorage.getItem("access_token")}` },
        signal: controller.signal,
      });
      return data;
    };
    for (const [name, load] of Object.entries(SOURCES)) {
      load(get).catch(() => ({ error: true })).then((result) => {
        if (!controller.signal.aborted) setSummary((current) => ({ ...current, [name]: result }));
      });
    }
    return () => controller.abort();
  }, [attempt]);

  const refresh = useCallback(() => {
    setSummary({});
    setAttempt((current) => current + 1);
  }, []);

  const loading = Object.keys(SOURCES).some((name) => !summary[name]);
  return { summary, loading, refresh };
}
