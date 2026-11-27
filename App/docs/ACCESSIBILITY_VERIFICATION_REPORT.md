# AGRHI Phase R5 accessibility verification

Local verification on 27 November 2026. The UI direction and branding remain in place. The result distinguishes widget and browser automation from assistive technology testing.

## Confirmed Web keyboard defect

The administrator password visibility button had `tabIndex=-1`. The before-change DOM check observed −1 where the button needs 0 to participate in sequential keyboard navigation. The existing icon had an accessible action name. The patch restores keyboard focus, adds a visible focus outline, explicitly names the two inputs and announces sign-in errors as alerts. It preserves the form layout and authenticated request handling. The new regression verifies the tab order eligibility and show/hide state. [Login form](../../Web/src/components/LoginForm.jsx) · Regression test · [Keyboard criterion](https://www.w3.org/WAI/WCAG22/Understanding/keyboard.html)

## Browser and Flutter evidence

- Chromium exercised the configured HTTPS build and the safe startup message on the build without an API origin. Privacy and deletion entry pages rendered without authenticating. At a 360 × 780 viewport the deletion page's document width was 360 CSS pixels. The suite used a 1,280 × 800 desktop viewport for administrator login and protected routes. It used no production site or accounts.
- On the corrected production bundle, Chromium Tab advanced from Phone Number to Password to Show password to Login. The reveal button had a solid visible outline and Space toggled its state. The checked browser flows emitted no page or unexpected script console errors.
- Flutter widget tests exercise dashboard features and settings at 2× text, a 320 × 680 login viewport with keyboard insets, the password toggle, six-digit email code behavior, reporting drafts, Marketplace filters and a Terms dialog. Tests verify hit testing and lack of overflow exceptions in those paths. The results are scoped to those fixtures. Phase 4 UI tests · Publishing tests
- The exact release presented Sign In, language, password visibility and password recovery semantics at 320 × 640 on the 16 KB guest. Emulator activity and settings restarts prevented a repeatable native font-scale sweep. 2× coverage in this report is primarily the Flutter widget result.
- White on primary green `#246332` measures **7.23:1** with sRGB relative luminance. This sample exceeds the 4.5:1 WCAG AA threshold for normal text. No exhaustive color-pair or full screen-reader audit was performed. [Color token](../lib/core/utils/colors.dart) · [Contrast criterion](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html)

## Remaining coverage

Verify TalkBack and VoiceOver announcements and focus order, larger-screen and landscape views, translated Tamil labels and layouts, all touch target sizes, non-default keyboards, loading and error announcements, notification previews and dialog focus across the full app. Use the current signed builds and synthetic accounts. Add a targeted fix only when a problem reproduces in the affected path. [Device evidence](DEVICE_COMPATIBILITY_REPORT.md)
