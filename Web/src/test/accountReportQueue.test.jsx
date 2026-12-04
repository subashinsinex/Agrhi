import { fireEvent, render, screen, within } from "@testing-library/react";
import "@testing-library/jest-dom";
import AccountReportQueue from "../components/accountReportQueue";
import { axiosInstance } from "../api/login";

jest.mock("../api/login", () => ({
  axiosInstance: { get: jest.fn() },
}));

beforeEach(() => {
  axiosInstance.get.mockReset();
  HTMLDialogElement.prototype.showModal = function () { this.setAttribute("open", ""); };
  HTMLDialogElement.prototype.close = function () { this.removeAttribute("open"); };
});

test("loads only queue summaries until an account is opened, then pages individual reports", async () => {
  const api = "/moderation/admin";
  axiosInstance.get.mockResolvedValueOnce({
    data: {
      items: [{ id: "case-1", subject_id: "00000000-0000-4000-8000-000000000001", display_name: "Fixture account", category: "Farmer", report_count: 11, review_state: "pending" }],
      report_limit: 10,
      next_cursor: null,
    },
  }).mockResolvedValueOnce({
    data: {
      items: [{ id: "report-1", reason: "spam", description: "First report details", created_at: "2026-12-03T00:00:00Z" }],
      next_cursor: "older",
    },
  }).mockResolvedValueOnce({
    data: {
      items: [{ id: "report-2", reason: "fraud", created_at: "2026-12-02T00:00:00Z" }],
      next_cursor: null,
    },
  });

  render(<AccountReportQueue api={api} authConfig={() => ({})} />);
  const row = await screen.findByRole("button", { name: /fixture account farmer 11 reports needs review/i });
  expect(screen.getByText("Accounts with more than 10 unique reports.")).toBeInTheDocument();
  expect(screen.queryByText("First report details")).not.toBeInTheDocument();
  expect(axiosInstance.get).toHaveBeenCalledTimes(1);
  expect(axiosInstance.get).toHaveBeenCalledWith(`${api}/reports`, expect.objectContaining({
    params: expect.objectContaining({ content_type: "user", summary: true }),
  }));

  fireEvent.click(row);
  const list = await screen.findByRole("list", { name: "Individual reports" });
  expect(within(screen.getByRole("dialog")).getByText("Farmer")).toBeInTheDocument();
  expect(screen.getByText("00000000-0000-4000-8000-000000000001")).toBeInTheDocument();
  expect(screen.getByRole("link", { name: "Open in User Management" })).toHaveAttribute(
    "href", "/userManage?userId=00000000-0000-4000-8000-000000000001",
  );
  expect(screen.getByRole("button", { name: "Moderate account" })).toBeInTheDocument();
  expect(within(list).getByText("First report details")).toBeInTheDocument();
  fireEvent.click(screen.getByRole("button", { name: "Earlier reports" }));
  expect(await within(list).findByText("Suspected fraud")).toBeInTheDocument();
  expect(within(list).getAllByRole("listitem")).toHaveLength(2);
  expect(axiosInstance.get).toHaveBeenLastCalledWith(`${api}/user-cases/case-1/reports`, expect.objectContaining({ params: { cursor: "older" } }));
});

test.each([
  ["self", "You cannot moderate your own account."],
  ["administrator", "Moderation actions are unavailable for administrator accounts."],
])("keeps reports readable and explains the %s action restriction", async (reason, message) => {
  axiosInstance.get.mockResolvedValueOnce({
    data: {
      items: [{
        id: "protected-case", display_name: "Reported account", report_count: 11,
        review_state: "pending", moderation_block_reason: reason,
      }],
      report_limit: 10,
    },
  }).mockResolvedValueOnce({
    data: { items: [{ id: "detail", reason: "spam", created_at: "2026-12-04T00:00:00Z" }] },
  });
  render(<AccountReportQueue api="/moderation/admin" authConfig={() => ({})} />);
  fireEvent.click(await screen.findByRole("button", { name: /reported account 11 reports/i }));
  expect(await screen.findByRole("list", { name: "Individual reports" })).toBeInTheDocument();
  expect(screen.getByText(message)).toBeInTheDocument();
  expect(screen.queryByRole("button", { name: "Moderate account" })).not.toBeInTheDocument();
});

test("applies a queue cutoff, keeps it on later pages, and returns to the default", async () => {
  axiosInstance.get.mockClear();
  axiosInstance.get
    .mockResolvedValueOnce({ data: { items: [], report_limit: 10, next_cursor: null } })
    .mockResolvedValueOnce({ data: {
      items: [{ id: "single", display_name: "First account", report_count: 1, review_state: "pending" }],
      report_limit: 0,
      next_cursor: "next-page",
    } })
    .mockResolvedValueOnce({ data: { items: [], report_limit: 0, next_cursor: null } })
    .mockResolvedValueOnce({ data: { items: [], report_limit: 10, next_cursor: null } });

  render(<AccountReportQueue api="/moderation/admin" authConfig={() => ({})} />);
  expect(await screen.findByText("Accounts with more than 10 unique reports.")).toBeInTheDocument();
  fireEvent.change(screen.getByRole("spinbutton", { name: "Report cutoff" }), { target: { value: "0" } });
  fireEvent.click(screen.getByRole("button", { name: "Apply" }));
  expect(await screen.findByRole("button", { name: /first account 1 report needs review/i })).toBeInTheDocument();

  fireEvent.click(screen.getByRole("button", { name: "Load more" }));
  expect(axiosInstance.get).toHaveBeenLastCalledWith("/moderation/admin/reports", expect.objectContaining({
    params: expect.objectContaining({ cursor: "next-page", report_limit: 0 }),
  }));

  fireEvent.click(screen.getByRole("button", { name: "Use default" }));
  expect(await screen.findByText("Accounts with more than 10 unique reports.")).toBeInTheDocument();
  expect(screen.queryByText("First account")).not.toBeInTheDocument();
  expect(axiosInstance.get).toHaveBeenLastCalledWith("/moderation/admin/reports", expect.objectContaining({
    params: expect.objectContaining({ cursor: null, report_limit: null }),
  }));
});
