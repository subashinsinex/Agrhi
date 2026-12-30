import { act, fireEvent, render, screen } from "@testing-library/react";
import ModalDialog from "../components/ModalDialog";

const { showModal, close } = HTMLDialogElement.prototype;

beforeEach(() => {
  HTMLDialogElement.prototype.showModal = function () { this.setAttribute("open", ""); };
  HTMLDialogElement.prototype.close = function () {
    this.removeAttribute("open");
    fireEvent(this, new Event("close"));
  };
});

afterEach(() => Object.assign(HTMLDialogElement.prototype, { showModal, close }));

function open(props) {
  const onClose = jest.fn();
  const view = render(
    <ModalDialog aria-label="Example" onClose={onClose} {...props}>
      <button>Delete</button>
      <button data-autofocus="">Cancel</button>
    </ModalDialog>
  );
  return { onClose, dialog: screen.getByRole("dialog"), ...view };
}

const cancel = (target) => {
  const event = new Event("cancel", { bubbles: true, cancelable: true });
  act(() => { target.dispatchEvent(event); });
  return event;
};

test("opens as a modal and starts on the safe button", () => {
  const { dialog } = open();
  expect(dialog).toHaveAttribute("open");
  expect(screen.getByText("Cancel")).toHaveFocus();
});

test("Esc asks the screen to close, and unmounting does not report a second close", () => {
  const { dialog, onClose, unmount } = open();
  expect(cancel(dialog).defaultPrevented).toBe(true);
  expect(onClose).toHaveBeenCalledTimes(1);
  unmount();
  expect(onClose).toHaveBeenCalledTimes(1);
});

test("a cancelled file picker inside the dialog does not close it", () => {
  const { onClose } = open();
  cancel(screen.getByText("Delete"));
  expect(onClose).not.toHaveBeenCalled();
});

test("only a press and release on the backdrop dismisses", () => {
  const { dialog, onClose } = open({ dismissOnBackdrop: true });
  fireEvent.pointerDown(screen.getByText("Delete"));
  fireEvent.click(dialog);
  expect(onClose).not.toHaveBeenCalled();
  fireEvent.pointerDown(dialog);
  fireEvent.click(dialog);
  expect(onClose).toHaveBeenCalledTimes(1);
});

test("ignores the backdrop unless asked to", () => {
  const { dialog, onClose } = open();
  fireEvent.pointerDown(dialog);
  fireEvent.click(dialog);
  expect(onClose).not.toHaveBeenCalled();
});

test("stays open while busy, even if the browser forces it closed", () => {
  const { dialog, onClose } = open({ busy: true, dismissOnBackdrop: true });
  cancel(dialog);
  fireEvent.pointerDown(dialog);
  fireEvent.click(dialog);
  act(() => dialog.close());
  expect(onClose).not.toHaveBeenCalled();
  expect(dialog).toHaveAttribute("open");
});
