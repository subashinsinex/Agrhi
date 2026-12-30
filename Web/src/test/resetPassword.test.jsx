import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { axiosInstance } from "../api/login";
import ResetPasswordPage from "../components/resetPassword";

jest.mock("../api/login", () => ({ axiosInstance: { post: jest.fn() } }));

beforeEach(() => {
  axiosInstance.post.mockReset();
  window.history.replaceState(null, "", "/reset-password#token=abc");
});

const verified = { data: { success: true } };

test("explains what is wrong instead of leaving the button disabled", async () => {
  axiosInstance.post.mockResolvedValueOnce(verified);
  render(<ResetPasswordPage />);
  const save = await screen.findByRole("button", { name: "Save new password" });
  await waitFor(() => expect(save).toBeEnabled());
  fireEvent.change(screen.getByLabelText("New password"), { target: { value: "short" } });
  fireEvent.click(save);
  expect(screen.getByText("Use at least 8 characters.")).toBeInTheDocument();
  expect(screen.getByText("The passwords do not match.")).toBeInTheDocument();
  expect(screen.getByLabelText("New password")).toHaveFocus();
  expect(axiosInstance.post).toHaveBeenCalledTimes(1);
});

test("keeps a confirmation on screen after the password is changed", async () => {
  axiosInstance.post.mockResolvedValue(verified);
  render(<ResetPasswordPage />);
  const save = await screen.findByRole("button", { name: "Save new password" });
  await waitFor(() => expect(save).toBeEnabled());
  jest.useFakeTimers();
  try {
    for (const label of ["New password", "Confirm password"]) {
      fireEvent.change(screen.getByLabelText(label), { target: { value: "long enough" } });
    }
    fireEvent.click(save);
    await waitFor(() => expect(screen.getByRole("heading", { name: "Password updated" })).toBeInTheDocument());
    expect(axiosInstance.post.mock.calls[1][1]).toEqual({ token: "abc", newPassword: "long enough" });
    jest.advanceTimersByTime(6000);
    expect(screen.getByRole("heading", { name: "Password updated" })).toBeInTheDocument();
  } finally {
    jest.clearAllTimers();
    jest.useRealTimers();
  }
});

test("offers a retry when the server cannot be reached, but not for a bad link", async () => {
  axiosInstance.post.mockRejectedValueOnce(new Error("offline")).mockRejectedValueOnce({ response: { status: 400 } });
  render(<ResetPasswordPage />);
  fireEvent.click(await screen.findByRole("button", { name: "Try again" }));
  expect(await screen.findByRole("heading", { name: "This link cannot be used" })).toBeInTheDocument();
  expect(screen.queryByRole("button", { name: "Try again" })).not.toBeInTheDocument();
});
