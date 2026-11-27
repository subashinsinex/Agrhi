import { render, screen } from "@testing-library/react";
import "@testing-library/jest-dom";
import Feedback from "../components/feedback.jsx";
import { axiosInstance } from "../api/login";

jest.mock("../api/login", () => ({
  axiosInstance: { get: jest.fn() },
}));

test("renders the feedback heading after the inbox loads", async () => {
  axiosInstance.get.mockResolvedValue({ data: [] });
  render(<Feedback />);
  expect(await screen.findByText("Your inbox is clear")).toBeInTheDocument();
  expect(screen.getByRole("heading", { name: "Feedback & requests" })).toBeInTheDocument();
});
