import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import "@testing-library/jest-dom";
import { axiosInstance } from "../api/login";
import MarketPlaceManagement from "../components/marketPlaceManagement";
import { SERVER_ADDR } from "../constant";

jest.mock("../api/login", () => ({
  axiosInstance: { get: jest.fn() },
}));

test("loads the full admin catalog without location and filters it locally", async () => {
  const getCurrentPosition = jest.fn();
  const previousGeolocation = Object.getOwnPropertyDescriptor(navigator, "geolocation");
  Object.defineProperty(navigator, "geolocation", {
    configurable: true,
    value: { getCurrentPosition },
  });
  localStorage.setItem("access_token", "admin-fixture");
  axiosInstance.get.mockResolvedValueOnce({
    data: {
      products: [
        ...Array.from({ length: 10 }, (_, index) => ({
          product_id: `farm-${index}`,
          product_type: "farm",
          product_name: `Crop ${index}`,
          seller_id: "farmer-1",
          is_available: true,
          quantity_available: 5,
        })),
        {
          product_id: "retail-1",
          product_type: "retail",
          product_name: "Sprayer",
          seller_id: "shop-1",
          is_available: false,
          quantity_available: 3,
        },
      ],
    },
  });

  try {
    render(<MarketPlaceManagement />);
    expect(await screen.findByText("Crop 0")).toBeInTheDocument();
    expect(getCurrentPosition).not.toHaveBeenCalled();
    expect(axiosInstance.get).toHaveBeenCalledWith(
      expect.stringMatching(/\/api\/marketplace\/admin\/products$/),
      { headers: { Authorization: "Bearer admin-fixture" } },
    );

    fireEvent.click(screen.getByRole("button", { name: "Next products page" }));
    expect(screen.getByText("Sprayer")).toBeInTheDocument();
    expect(screen.getByText("Unavailable")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Filters" }));
    fireEvent.change(screen.getByLabelText("Product Type"), { target: { value: "farm" } });
    fireEvent.change(screen.getByRole("textbox", { name: "Search marketplace products" }), {
      target: { value: "crop 2" },
    });
    expect(screen.getByText("Crop 2")).toBeInTheDocument();
    expect(screen.queryByText("Crop 0")).not.toBeInTheDocument();
    expect(screen.queryByText("Sprayer")).not.toBeInTheDocument();
    expect(axiosInstance.get).toHaveBeenCalledTimes(1);
  } finally {
    localStorage.removeItem("access_token");
    if (previousGeolocation) {
      Object.defineProperty(navigator, "geolocation", previousGeolocation);
    } else {
      delete navigator.geolocation;
    }
  }
});

test("resolves product photos against the API and recovers protected photos for admins", async () => {
  const product = {
    product_id: "photo-fixture",
    product_type: "retail",
    product_name: "Sprayer with photo",
    image_url: "/uploads/product_image/photo-fixture.jpg",
    is_available: true,
  };
  const createObjectURL = URL.createObjectURL;
  const revokeObjectURL = URL.revokeObjectURL;
  const showModal = HTMLDialogElement.prototype.showModal;
  URL.createObjectURL = jest.fn(() => "blob:admin-photo");
  URL.revokeObjectURL = jest.fn();
  HTMLDialogElement.prototype.showModal = function () { this.setAttribute("open", ""); };
  localStorage.setItem("access_token", "admin-fixture");
  axiosInstance.get.mockReset()
    .mockResolvedValueOnce({ data: { products: [product, {
      ...product,
      product_id: "missing-photo-fixture",
      product_name: "Spade without photo",
      image_url: "no-image",
    }] } })
    .mockResolvedValueOnce({ data: new Blob([], { type: "image/jpeg" }) })
    .mockResolvedValueOnce({ data: { product } });

  const { unmount } = render(<MarketPlaceManagement />);
  try {
    const row = await screen.findByRole("row", { name: /Sprayer with photo/i });
    const noPhotoRow = screen.getByRole("row", { name: /Spade without photo/i });
    expect(within(noPhotoRow).queryByAltText("")).not.toBeInTheDocument();
    expect(within(row).getByAltText("")).toHaveAttribute("src", `${SERVER_ADDR}${product.image_url}`);
    fireEvent.error(within(row).getByAltText(""));
    await waitFor(() => expect(within(row).getByAltText("")).toHaveAttribute("src", "blob:admin-photo"));
    expect(axiosInstance.get).toHaveBeenNthCalledWith(2,
      `${SERVER_ADDR}/api/marketplace/admin/product-images/photo-fixture.jpg`,
      expect.objectContaining({ responseType: "blob", headers: { Authorization: "Bearer admin-fixture" } }),
    );

    fireEvent.click(within(row).getByRole("button", { name: "View" }));
    expect(await screen.findByAltText(product.product_name)).toHaveAttribute("src", `${SERVER_ADDR}${product.image_url}`);
    fireEvent.click(screen.getByRole("button", { name: "Grid" }));
    const card = screen.getByRole("heading", { name: product.product_name, level: 3 }).closest("article");
    expect(within(card).getByAltText("")).toHaveAttribute("src", `${SERVER_ADDR}${product.image_url}`);
  } finally {
    unmount();
    const revoked = URL.revokeObjectURL.mock.calls;
    URL.createObjectURL = createObjectURL;
    URL.revokeObjectURL = revokeObjectURL;
    HTMLDialogElement.prototype.showModal = showModal;
    localStorage.removeItem("access_token");
    localStorage.removeItem("agrhi.admin.view.marketplace");
    axiosInstance.get.mockReset();
    expect(revoked).toContainEqual(["blob:admin-photo"]);
  }
});
