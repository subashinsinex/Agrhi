import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import "@testing-library/jest-dom";
import { axiosInstance } from "../api/login";
import UserManage from "../components/userManage";

jest.mock("react-router-dom", () => ({
  useSearchParams: () => require("react").useState(() => new URLSearchParams(global.window.location.search)),
}), { virtual: true });

jest.mock("../api/login", () => ({
  axiosInstance: { get: jest.fn(), put: jest.fn() },
}));

test("opens a linked account in User Management without opening the edit form", async () => {
  const id = "00000000-0000-4000-8000-000000000001";
  window.history.replaceState(null, "", `/userManage?userId=${id}`);
  localStorage.setItem("access_token", "test");
  axiosInstance.get.mockResolvedValue({ data: [
    { user_id: id, name: "Selected member", email: "selected@example.test", category_id: "582d0c0c-8bf2-4753-8c6c-1a398930b0e7" },
    { user_id: "other-id", name: "Another member", email: "another@example.test", category_id: "582d0c0c-8bf2-4753-8c6c-1a398930b0e7" },
  ] });

  render(<UserManage />);
  const member = await screen.findByRole("heading", { name: "Selected member" });
  expect(member.closest("[aria-current]")).toHaveAttribute("aria-current", "true");
  expect(screen.getByRole("status")).toHaveTextContent(id);
  expect(screen.queryByRole("heading", { name: "Another member" })).not.toBeInTheDocument();
  expect(screen.queryByRole("button", { name: /save changes/i })).not.toBeInTheDocument();

  fireEvent.click(screen.getByRole("button", { name: "Show all users" }));
  expect(await screen.findByRole("heading", { name: "Another member" })).toBeInTheDocument();
  expect(member.closest("[aria-current]")).toBeNull();
  localStorage.removeItem("access_token");
  window.history.replaceState(null, "", "/");
});

test("keeps the edit dialog open on failure and saves the selected user on retry", async () => {
  HTMLDialogElement.prototype.showModal = function () { this.setAttribute("open", ""); };
  HTMLDialogElement.prototype.close = function () { this.removeAttribute("open"); };
  localStorage.setItem("access_token", "test");
  const id = "00000000-0000-4000-8000-000000000001";
  axiosInstance.get.mockResolvedValue({ data: [{
    user_id: id, name: "Selected member", email: "selected@example.test",
    category_id: "582d0c0c-8bf2-4753-8c6c-1a398930b0e7",
    phone_number: "9876543210", address: "12 Farm Road", pincode: "600001", dob: "1996-07-12",
  }] });
  axiosInstance.put.mockRejectedValueOnce({ response: { data: { message: "Could not save. Try again." } } })
    .mockResolvedValueOnce({ data: {} });

  render(<UserManage />);
  fireEvent.click(await screen.findByRole("button", { name: "Edit" }));
  const dialog = screen.getByRole("dialog", { name: "Edit user" });
  const form = within(dialog);
  expect(form.getByLabelText("Full name")).toHaveValue("Selected member");
  fireEvent.change(form.getByLabelText("Full name"), { target: { value: "Updated member" } });
  fireEvent.click(form.getByRole("button", { name: "Save changes" }));
  expect(await form.findByRole("alert")).toHaveTextContent("Could not save. Try again.");
  expect(form.getByLabelText("Full name")).toHaveValue("Updated member");

  fireEvent.click(form.getByRole("button", { name: "Save changes" }));
  await waitFor(() => expect(screen.queryByRole("dialog", { name: "Edit user" })).not.toBeInTheDocument());
  expect(axiosInstance.put).toHaveBeenLastCalledWith(expect.stringContaining(`/putUser/${id}`),
    expect.objectContaining({ name: "Updated member" }), expect.any(Object));
  localStorage.removeItem("access_token");
});
