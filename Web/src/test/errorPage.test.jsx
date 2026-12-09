import { lazy, Suspense } from "react";
import { render, screen } from "@testing-library/react";
import AppErrorBoundary from "../components/public/AppErrorBoundary";
import ErrorPage from "../components/public/ErrorPage";

test("an unexpected rendering failure shows focused recovery without exposing the error", () => {
  function BrokenPage() {
    throw new Error("private render diagnostic");
  }

  render(<AppErrorBoundary><BrokenPage /></AppErrorBoundary>, {
    onCaughtError: jest.fn(),
  });

  expect(screen.getByRole("heading", { name: "This page couldn’t load" })).toHaveFocus();
  expect(screen.queryByText("private render diagnostic")).not.toBeInTheDocument();
  expect(screen.getByRole("button", { name: "Reload page" })).toBeEnabled();
  expect(screen.getByRole("link", { name: "Back to home" })).toHaveAttribute("href", "/");
});

test("a rejected route bundle switches from loading to the recovery screen", async () => {
  const BrokenRoute = lazy(async () => {
    throw new Error("private bundle URL");
  });

  render(
    <AppErrorBoundary>
      <Suspense fallback={<div role="status">Loading AGRHI</div>}>
        <BrokenRoute />
      </Suspense>
    </AppErrorBoundary>,
    { onCaughtError: jest.fn() },
  );

  expect(screen.getByRole("status")).toBeInTheDocument();
  expect(await screen.findByRole("heading", { name: "This page couldn’t load" })).toBeInTheDocument();
  expect(screen.queryByText("private bundle URL")).not.toBeInTheDocument();
});

test("the unavailable state offers a reload", () => {
  render(<ErrorPage unavailable />);
  expect(screen.getByRole("heading", { name: "AGRHI is temporarily unavailable" })).toHaveFocus();
  expect(screen.getByRole("button", { name: "Reload page" })).toBeEnabled();
  expect(screen.queryByRole("link", { name: "Back to home" })).not.toBeInTheDocument();
});
