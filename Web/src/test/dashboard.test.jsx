import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { axiosInstance } from "../api/login";
import Dashboard from "../components/dashboard";

jest.mock("../api/login", () => ({ axiosInstance: { get: jest.fn() } }));
jest.mock("react-router-dom", () => ({ Link: ({ to, children, ...props }) => <a href={to} {...props}>{children}</a> }), { virtual: true });

const replies = {
  "/users/getUser": [{}, {}, {}],
  "/farmcrop/farms": [{ is_delete: false }, { is_delete: true }, { is_delete: null }],
  "/marketplace/admin/products": { products: [{ is_available: true }, { is_available: false }] },
  "/feedback/getfeedback": [{ status: "solved", message: "Old" }, { status: "not_viewed", message: "App is slow" }],
  "/analytics/summary": { totals: { web: { visitors: 9 }, app: { visitors: 4 } }, daily: [] },
};
const page = Array.from({ length: 200 }, () => ({ reviewed_at: "2026-01-01" }));

function mockServer(failing) {
  axiosInstance.get.mockImplementation((url, { params }) => {
    const path = url.split("/api").pop();
    if (path === failing) return Promise.reject(new Error("down"));
    if (path !== "/moderation/admin/reports") return Promise.resolve({ data: replies[path] });
    if (params.content_type === "user") return Promise.resolve({ data: { items: [{ display_name: "Ravi" }], next_cursor: null } });
    return Promise.resolve({ data: { reports: params.offset ? [{ priority: "high", content: { title: "Fake seeds" } }] : page } });
  });
}
const figure = (name) => within(screen.getByRole("list", { name: "Key figures" })).getByRole("link", { name });

test("shows live figures and what is waiting", async () => {
  mockServer();
  render(<Dashboard />);
  await screen.findByText("Fake seeds");
  await screen.findByRole("button", { name: "Refresh" });
  expect(figure(/^Members\s*3/)).toHaveAttribute("href", "/userManage");
  expect(figure(/^Farms\s*2/)).toBeInTheDocument();
  expect(figure(/^Available listings\s*1\s*Of 2/)).toBeInTheDocument();
  expect(figure(/^Reports to review\s*2\s*1 high priority/)).toBeInTheDocument();
  expect(screen.getByText("App is slow")).toBeInTheDocument();
  expect(screen.getByRole("link", { name: /Reported accounts/ })).toHaveAttribute("href", "/content-moderation?queue=accounts");
});

test("one failed source leaves the others visible and can be refreshed", async () => {
  mockServer("/users/getUser");
  render(<Dashboard />);
  const refresh = await screen.findByRole("button", { name: "Refresh" });
  expect(figure(/Members.*Could not load/)).toBeInTheDocument();
  expect(figure(/^Farms\s*2/)).toBeInTheDocument();
  mockServer();
  fireEvent.click(refresh);
  await waitFor(() => expect(figure(/^Members\s*3/)).toBeInTheDocument());
});
