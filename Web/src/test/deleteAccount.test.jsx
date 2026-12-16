import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import "@testing-library/jest-dom";
import DeleteAccount from "../components/deleteAccount";

jest.mock("../constant", () => ({ SERVER_ADDR: "https://api.example.test" }));
jest.mock("../components/public/AccountPage", () => ({
  AccountIntro: () => null,
  AccountNavigation: () => null,
  AccountSupport: () => null,
}));

const receipt = "a".repeat(64);
const grant = "b".repeat(64);
const cancelUntil = "2026-12-17T12:30:00.000Z";
const originalFetch = global.fetch;

function respond(body, ok = true) {
  global.fetch.mockResolvedValueOnce({ ok, json: async () => body });
}

function click(name) {
  fireEvent.click(screen.getByRole("button", { name }));
}

function fill(label, value) {
  fireEvent.change(screen.getByLabelText(label), { target: { value } });
}

function expectPost(path, body) {
  expect(global.fetch).toHaveBeenLastCalledWith(`https://api.example.test${path}`, expect.objectContaining({
    credentials: "omit",
    cache: "no-store",
    body: JSON.stringify(body),
  }));
}

beforeEach(() => {
  global.fetch = jest.fn();
  window.sessionStorage.clear();
});

afterEach(() => {
  global.fetch = originalFetch;
});

test("verifies ownership, confirms explicitly, and restores the receipt after a reload", async () => {
  const view = render(<DeleteAccount />);
  const email = "fixture@example.test";
  respond({ success: true, message: "Check your registered inbox.", cooldownSeconds: 60 });
  fill("Registered email address", email);
  click("Send verification code");
  await screen.findByText("Check your registered inbox.");
  expectPost("/api/users/delete-account-request", { email });
  expect(screen.getByRole("button", { name: /resend code in/i })).toBeDisabled();

  respond({ success: true, verificationToken: grant });
  fill("Verification code", "012345");
  click("Verify account");
  const consent = await screen.findByRole("checkbox", { name: /confirm permanent deletion/i });
  expect(consent).not.toBeChecked();
  expectPost("/api/account-deletion/public/verify", { email, otp: "012345" });

  respond({ success: true, receipt, state: "queued", canCancel: true, cancelUntil });
  fireEvent.click(consent);
  click("Confirm permanent deletion");
  const deadline = await screen.findByText(new Date(cancelUntil).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" }));
  expect(deadline).toHaveAttribute("datetime", cancelUntil);
  expectPost("/api/account-deletion/public/confirm", { verificationToken: grant, confirmed: true });
  view.unmount();

  render(<DeleteAccount />);
  expect(screen.getByLabelText("Private request receipt")).toHaveValue(receipt);
  respond({ success: true, state: "queued", canCancel: true });
  click("Check request status");
  await screen.findByRole("button", { name: "Cancel deletion" });
  expectPost("/api/account-deletion/status", { receipt });

  respond({ success: true, state: "canceled", canCancel: false });
  click("Cancel deletion");
  await screen.findByText("Your request was canceled.");
  expectPost("/api/account-deletion/cancel", { receipt });
  expect(screen.queryByRole("button", { name: "Cancel deletion" })).not.toBeInTheDocument();
});

test.each([
  ["the cancellation window expires", "queued", "The cancellation window has ended"],
  ["processing starts", "processing", "Deletion has started and cannot be canceled"],
])("refreshes the request when %s before cancellation", async (_scenario, state, message) => {
  render(<DeleteAccount />);
  click("Check an existing request");
  fill("Private request receipt", receipt);
  respond({ success: true, state: "queued", canCancel: true });
  click("Check request status");
  await screen.findByRole("button", { name: "Cancel deletion" });

  respond({ success: false, message }, false);
  respond({ success: true, state, canCancel: false, cancelUntil });
  click("Cancel deletion");
  expect(await screen.findByRole("alert")).toHaveTextContent(message);
  if (state === "queued") await screen.findByText("The cancellation window has ended.");
  await waitFor(() => expect(screen.queryByRole("button", { name: "Cancel deletion" })).not.toBeInTheDocument());
  expectPost("/api/account-deletion/status", { receipt });
});
