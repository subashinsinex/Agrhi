import { useLayoutEffect, useRef } from "react";
import "./modalDialog.css";

// A native modal that fills the viewport, so `className` styles the backdrop and
// centres the panel passed as children. Mount it to open, unmount it to close.
export default function ModalDialog({ onClose, busy = false, dismissOnBackdrop = false, children, ...props }) {
  const ref = useRef(null);
  const closing = useRef(false);
  const pressedBackdrop = useRef(false);

  useLayoutEffect(() => {
    const dialog = ref.current;
    closing.current = false;
    dialog.showModal();
    // Lets a delete confirmation start on its safe button.
    dialog.querySelector("[data-autofocus]")?.focus();
    return () => {
      closing.current = true;
      dialog.close();
    };
  }, []);

  function requestClose() {
    if (!busy) onClose();
  }

  return (
    <dialog
      {...props}
      ref={ref}
      data-modal-dialog=""
      onCancel={(event) => {
        // File inputs inside the dialog also send a bubbling cancel event.
        if (event.target !== event.currentTarget) return;
        event.preventDefault();
        requestClose();
      }}
      onClose={(event) => {
        // Browsers may close on a repeated Esc without a cancelable event.
        if (event.target !== event.currentTarget || closing.current || event.currentTarget.open) return;
        if (busy) event.currentTarget.showModal();
        else onClose();
      }}
      onPointerDown={(event) => { pressedBackdrop.current = event.target === event.currentTarget; }}
      onClick={(event) => {
        // Both ends must be on the backdrop, so dragging a text selection out does not close it.
        if (dismissOnBackdrop && pressedBackdrop.current && event.target === event.currentTarget) requestClose();
      }}
    >
      {children}
    </dialog>
  );
}
