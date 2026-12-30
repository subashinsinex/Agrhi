import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { axiosInstance } from "../api/login";
import Master from "../components/master";

jest.mock("../api/login", () => ({ axiosInstance: { get: jest.fn(), post: jest.fn() } }));

test("every control is named, empty lists say so, and Enter adds a record", async () => {
  localStorage.setItem("access_token", "test");
  axiosInstance.get.mockImplementation((url) => Promise.resolve({
    data: url.endsWith("soiltypes") ? [{ soil_type_id: 1, name: "Clay" }] : [],
  }));
  axiosInstance.post.mockResolvedValue({ data: {} });
  render(<Master />);
  expect(await screen.findByRole("button", { name: "Delete Clay" })).toBeInTheDocument();
  expect(screen.getByText(/No water sources yet/)).toBeInTheDocument();
  for (const button of screen.getAllByRole("button")) expect(button).toHaveAccessibleName();

  const soil = screen.getByRole("textbox", { name: "New soil type" });
  fireEvent.change(soil, { target: { name: "soilType", value: "Loam" } });
  fireEvent.submit(soil.closest("form"));
  await waitFor(() => expect(axiosInstance.post).toHaveBeenCalledWith(
    expect.stringContaining("addsoiltypes"), { name: "Loam" }, expect.anything(),
  ));
  localStorage.clear();
});
