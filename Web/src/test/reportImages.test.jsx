import { render, screen } from "@testing-library/react";
import { axiosInstance } from "../api/login";
import Report from "../components/report";
import { SERVER_ADDR } from "../constant";

jest.mock("../api/login", () => ({
  axiosInstance: { get: jest.fn() },
}));

test("loads diagnosis photos with authentication and skips external URLs", async () => {
  const localImage = "/uploads/images/crop.jpg";
  const report = {
    plant_name: "Coffee",
    disease_name: "Leaf rust",
    confidence: 0.9,
    created_at: "2026-12-10T00:00:00Z",
  };
  const { createObjectURL, revokeObjectURL } = URL;
  URL.createObjectURL = jest.fn(() => "blob:report-photo");
  URL.revokeObjectURL = jest.fn();
  localStorage.setItem("access_token", "report-fixture");
  axiosInstance.get
    .mockResolvedValueOnce({
      data: [
        { ...report, id: "local", image_url: localImage },
        {
          ...report,
          id: "external",
          image_url: "https://other.example/uploads/images/crop.jpg",
        },
      ],
    })
    .mockResolvedValueOnce({ data: new Blob([], { type: "image/jpeg" }) });

  const { unmount } = render(<Report />);
  try {
    const image = await screen.findByAltText("Crop under analysis");
    expect(image.getAttribute("src")).toBe("blob:report-photo");
    expect(screen.getByText("Photo unavailable")).toBeTruthy();
    expect(axiosInstance.get).toHaveBeenNthCalledWith(
      2,
      `${SERVER_ADDR}/api/diseaseRemedies/report-images/crop.jpg`,
      expect.objectContaining({
        headers: { Authorization: "Bearer report-fixture" },
        responseType: "blob",
      }),
    );
    expect(axiosInstance.get).toHaveBeenCalledTimes(2);
  } finally {
    unmount();
    const revoked = URL.revokeObjectURL.mock.calls;
    URL.createObjectURL = createObjectURL;
    URL.revokeObjectURL = revokeObjectURL;
    localStorage.removeItem("access_token");
    axiosInstance.get.mockReset();
    expect(revoked).toContainEqual(["blob:report-photo"]);
  }
});
