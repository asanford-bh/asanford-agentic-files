---
name: ada
description: Use when editing or reading files in any frontend or UI repository, or any file with a frontend extension (.css, .scss, .sass, .less, .js, .ts, .jsx, .tsx, .vue, .html, .svg). Do not invoke this skill more than once per session.
---

# Accessibility Guide — WCAG 2.1 Level A + AA (ADA-aligned)

This guide serves two purposes:

1. **Code generation standard** — When writing or modifying frontend code, produce markup that conforms to WCAG 2.1 Level A + AA from the start.
2. **PR review standard** — When reviewing UI changes, flag violations against these criteria.

Target conformance: **WCAG 2.1 Level A + AA**.

Authoritative source (for criterion numbers/levels/titles):

- https://github.com/w3c/wai-wcag-quickref/blob/gh-pages/_data/wcag21.json

## How to apply when generating code

When writing or modifying frontend UI code, treat the criteria below as requirements — not just review checks. Apply the "Fix" guidance proactively so generated code is conformant from the start rather than relying on review to catch violations after the fact.

## How reviewers should comment

When you find a likely violation:

- Cite the **Success Criterion number + name**
- Mark **Level (A/AA)**
- Explain **user impact**
- Point to **specific diff lines**
- Suggest a **concrete fix**

If a PR introduces a new A/AA violation, recommend **Request changes**.

______________________________________________________________________

# Level A (Required)

## 1 Perceivable

### 1.1 Text Alternatives

- **1.1.1 Non-text Content (A)**
  - Check: Images/icons/charts have meaningful text alternatives; decorative images are ignored.
  - Fix: `alt=""` for decorative; descriptive `alt` for informative; label icon-only buttons.

### 1.2 Time-based Media

- **1.2.1 Audio-only and Video-only (Prerecorded) (A)**
  - Check: Provide transcript (audio-only) or alternative (video-only).
- **1.2.2 Captions (Prerecorded) (A)**
  - Check: Prerecorded video with audio has captions.
- **1.2.3 Audio Description or Media Alternative (Prerecorded) (A)**
  - Check: Provide audio description or a full text alternative.

### 1.3 Adaptable

- **1.3.1 Info and Relationships (A)**
  - Check: Use semantic structure (headings, lists, table markup); labels linked to inputs.
  - Fix: Proper heading levels; `<label for>` / `aria-labelledby`; `<th scope>` in tables.
- **1.3.2 Meaningful Sequence (A)**
  - Check: DOM order matches visual/reading order.
  - Fix: Avoid reordering only via CSS that breaks reading/tab order.
- **1.3.3 Sensory Characteristics (A)**
  - Check: Instructions don’t rely only on shape/color/location (“click the red button on the right”).
  - Fix: Refer to text labels or programmatic names.

### 1.4 Distinguishable

- **1.4.1 Use of Color (A)**
  - Check: Color is not the only way to convey meaning (errors, status, required).
  - Fix: Add icons, text, patterns, `aria-live` messages.

## 2 Operable

### 2.1 Keyboard Accessible

- **2.1.1 Keyboard (A)**
  - Check: Everything works with keyboard only; no mouse-only interactions.
  - Fix: Use native elements; add key handlers only when necessary.
- **2.1.2 No Keyboard Trap (A)**
  - Check: Focus can move away from components (modals, menus).
  - Fix: Proper focus management and escape routes.

### 2.2 Enough Time

- **2.2.1 Timing Adjustable (A)**
  - Check: Time limits can be turned off/extended unless essential.
  - Fix: Provide “extend session” and warn before timeout.

### 2.3 Seizures and Physical Reactions

- **2.3.1 Three Flashes or Below Threshold (A)**
  - Check: No flashing content above thresholds.
  - Fix: Avoid rapid flashes; provide safe alternatives.

### 2.4 Navigable

- **2.4.1 Bypass Blocks (A)**
  - Check: Provide skip link / landmark navigation.
  - Fix: “Skip to content” link; `<main>` landmark.
- **2.4.2 Page Titled (A)**
  - Check: Each page/screen has a descriptive title.
- **2.4.3 Focus Order (A)**
  - Check: Tab order is logical and matches intent.
  - Fix: Don’t use positive tabindex; ensure modals trap focus appropriately.
- **2.4.4 Link Purpose (In Context) (A)**
  - Check: Link text is meaningful (“View details” needs context).
  - Fix: Use descriptive link text; `aria-label` for icon links.

### 2.5 Input Modalities (WCAG 2.1 additions included)

- **2.5.1 Pointer Gestures (A)**
  - Check: Multi-point/path gestures have single-pointer alternatives.
- **2.5.2 Pointer Cancellation (A)**
  - Check: Actions aren’t triggered on down-event only; can cancel before completion.
- **2.5.3 Label in Name (A)**
  - Check: Visible label text is included in the accessible name.
  - Fix: Match `aria-label` to visible text; don’t override with mismatched names.
- **2.5.4 Motion Actuation (A)**
  - Check: Motion-based actions have alternatives and can be disabled.

## 3 Understandable

### 3.1 Readable

- **3.1.1 Language of Page (A)**
  - Check: Page sets default language (e.g., `<html lang="en">`).

### 3.2 Predictable

- **3.2.1 On Focus (A)**
  - Check: Focus doesn’t trigger unexpected navigation/changes.
- **3.2.2 On Input (A)**
  - Check: Changing a control doesn’t auto-submit or navigate unexpectedly without warning.

### 3.3 Input Assistance

- **3.3.1 Error Identification (A)**
  - Check: Errors are clearly identified with text (not only color).
  - Fix: Inline error text; `aria-invalid`; link error summary to fields.
- **3.3.2 Labels or Instructions (A)**
  - Check: Inputs have labels and clear instructions.
  - Fix: Use `<label>`; avoid placeholder-only labeling.

## 4 Robust

- **4.1.1 Parsing (A)** *(legacy; still relevant for markup quality)*
  - Check: No major markup errors that break assistive tech.
- **4.1.2 Name, Role, Value (A)**
  - Check: Custom components expose correct role/state/value and update properly.
  - Fix: Prefer native controls; otherwise ensure ARIA is correct and kept in sync.

______________________________________________________________________

# Level AA (Required)

## 1 Perceivable

### 1.2 Time-based Media

- **1.2.4 Captions (Live) (AA)**
  - Check: Live video audio has live captions (if applicable).
- **1.2.5 Audio Description (Prerecorded) (AA)**
  - Check: Audio descriptions for prerecorded video where needed.

### 1.3 Adaptable

- **1.3.4 Orientation (AA)** *(WCAG 2.1)*
  - Check: Works in both portrait and landscape unless essential.
- **1.3.5 Identify Input Purpose (AA)** *(WCAG 2.1)*
  - Check: Common inputs expose purpose for autofill (where applicable).
  - Fix: Use correct `autocomplete` tokens.

### 1.4 Distinguishable

- **1.4.3 Contrast (Minimum) (AA)**
  - Check: Text contrast meets minimum ratios.
  - Fix: Adjust colors; increase font weight/size; don’t rely on low-contrast grays.
- **1.4.4 Resize Text (AA)**
  - Check: Text can be resized to 200% without loss of content/function.
  - Fix: Responsive layouts; avoid fixed-height containers for text.
- **1.4.5 Images of Text (AA)**
  - Check: Avoid images of text unless essential.
- **1.4.10 Reflow (AA)** *(WCAG 2.1)*
  - Check: Content reflows at 320 CSS px width without horizontal scroll (except essential).
  - Fix: Responsive layout; avoid fixed widths; ensure tables can scroll.
- **1.4.11 Non-text Contrast (AA)** *(WCAG 2.1)*
  - Check: UI components and focus indicators have sufficient contrast.
  - Fix: Increase border/outline contrast; ensure icons meet contrast.
- **1.4.12 Text Spacing (AA)** *(WCAG 2.1)*
  - Check: No breakage when users increase line/letter/word spacing.
  - Fix: Avoid clipping; use flexible containers.
- **1.4.13 Content on Hover or Focus (AA)** *(WCAG 2.1)*
  - Check: Tooltips/popovers are dismissible, hoverable, and persistent as needed.
  - Fix: Escape to dismiss; keep open when hovered; don’t vanish on minor pointer move.

## 2 Operable

### 2.4 Navigable

- **2.4.5 Multiple Ways (AA)**
  - Check: More than one way to find pages/features (nav, search, sitemap) where applicable.
- **2.4.6 Headings and Labels (AA)**
  - Check: Headings/labels describe topic or purpose.
- **2.4.7 Focus Visible (AA)**
  - Check: Keyboard focus indicator is clearly visible.
  - Fix: Don’t remove outlines; provide strong custom focus styles.

### 2.5 Input Modalities

- **2.5.5 Target Size (AA)** *(WCAG 2.1)*
  - Check: Touch targets are large enough or have spacing/alternatives.
  - Fix: Increase padding; avoid tiny icon-only hit areas; allow zoom without overlap.

## 3 Understandable

### 3.1 Readable

- **3.1.2 Language of Parts (AA)**
  - Check: Language changes are marked for mixed-language passages.

### 3.2 Predictable

- **3.2.3 Consistent Navigation (AA)**
  - Check: Navigation order/placement is consistent across screens.
- **3.2.4 Consistent Identification (AA)**
  - Check: Same components/actions use consistent labels/icons.

### 3.3 Input Assistance

- **3.3.3 Error Suggestion (AA)**
  - Check: Provide suggestions to fix errors (format, required fields).
- **3.3.4 Error Prevention (Legal, Financial, Data) (AA)**
  - Check: For critical submissions: confirm/review/undo available.
  - Fix: Review screen; confirmation dialog; undo window.

______________________________________________________________________

# Practical PR Checklist (fast scan)

## Keyboard & Focus

- All controls reachable and usable with Tab/Shift+Tab/Enter/Space.
- Focus order matches UI; no traps; focus visible and high contrast.

## Forms

- Every input has a visible label + programmatic label.
- Errors: text + linked to field; announced to screen readers if dynamic.

## Semantics & ARIA

- Prefer native elements.
- If custom: correct role/name/state/value and updates.

## Responsive / Reflow

- Works at 320px width; no horizontal scroll for typical layouts.
- Supports text zoom to 200% and text spacing changes.

## Contrast

- Text meets minimum contrast; focus rings and controls are visible.

## Tooltips/Popovers

- Accessible via keyboard; dismissible; doesn’t disappear on hover-to-content.
