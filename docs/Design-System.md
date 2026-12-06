# Sahayak — Design System (`docs/Design-System.md`)

Implemented in `lib/app/theme/app_spacing.dart`, `lib/app/theme/app_theme.dart`, and `lib/app/adaptive_shell.dart`.

---

## 1. Material Design 3 & 60-30-10 Color Governance

- **Seed Color:** Deep Teal-Slate (`#0F766E`), chosen for calm legibility and strong contrast across both light and dark surfaces.
- **60-30-10 Hierarchy:**
  - **60% Base Surface:** `colorScheme.surface` (`#000000` in AMOLED True-Black mode).
  - **30% Structural Chrome & Cards:** `colorScheme.surfaceContainerLow` / `surfaceContainer` with crisp `outlineVariant` borders and zero heavy drop shadows.
  - **10% Focused Accent:** `colorScheme.primary` / `secondaryContainer` for primary filled buttons, active navigation indicators, pinned icons, and FAB.
- **Semantic Error Reservation:** `colorScheme.error` is strictly reserved for destructive confirmations (delete/replace), validation/lockout alerts, and the final `< 5s` TOTP countdown window (`OtpCountdownRing` + code tint).
- **Supported Theme Modes:** System, Light, Dark, AMOLED True-Black (`surface = #000000`, `surfaceContainerLow = #0E1212`, `surfaceContainerHigh = #161C1C`), and Android 12+ Material You Dynamic Color via `dynamic_color ^1.7.0`.
- **Governance Rule:** Zero hardcoded hex colors or ad-hoc `TextStyle` definitions inside feature widget trees—every component binds strictly to `Theme.of(context).colorScheme` and `Theme.of(context).textTheme` (or `AppTheme.otpCodeStyle`).

---

## 2. Spatial Geometry (Strict 4px Grid)

Defined as constants in `AppSpacing` (`lib/app/theme/app_spacing.dart`):

| Token | Value | Usage |
| --- | --- | --- |
| `s4` | `4dp` | Tight inline icon-label gap, chip run spacing |
| `s8` | `8dp` | Related metadata gaps, compact card vertical rhythm |
| `s12` | `12dp` | Standard inner card/list element spacing |
| `s16` | `16dp` | Screen horizontal gutter, standard card padding |
| `s24` | `24dp` | Major section separation, modal padding |
| `s32` / `s48` / `s64` | `32dp`–`64dp` | Empty-state breathing room, lock/setup focal layout |
| `radiusInput` / `radiusCard` | `12dp` | Soft card and outlined input corner radii |
| `radiusPill` | `9999dp` | Primary buttons, chips, and FAB pill silhouette |
| `minTouchTarget` | `48dp` | Enforced minimum width & height on all interactive buttons |

---

## 3. Typography & OTP Readability

- **Weight Hierarchy:**
  - `400` (`bodyLarge` / `bodyMedium`): Form descriptions, helper copy, account sub-labels.
  - `500` (`labelMedium` / `labelSmall`): Navigation items, metadata chips, HOTP counters.
  - `600` (`titleMedium` / `titleSmall` / `labelLarge`): Card issuer titles, buttons, section headers.
  - `700` (`headlineMedium` / `headlineSmall` / `titleLarge` / OTP codes): Screen titles and live verification codes.
- **OTP Code Rendering (`AppTheme.otpCodeStyle`):**
  - `fontFamily: 'monospace'` with fallback `['Roboto Mono', 'JetBrains Mono', 'monospace']`.
  - `fontFeatures: [FontFeature.tabularFigures()]` prevents horizontal digit jitter on every tick.
  - Visual digit grouping: 6-digit codes render as `482 910`; 8-digit codes render as `4829 1034`.
  - Wrapped in `FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown)` so cards remain overflow-free up to `200%` system font scale (verified in `test/widget/vault_flows_widget_test.dart`).

---

## 4. Adaptive Breakpoints & Accessibility

- **Compact (`< 600dp`, phones):** Single-column scrollable layout, bottom `NavigationBar`, modal bottom sheets for account editor and long-press actions.
- **Medium (`600dp`–`839dp`, foldables/small tablets):** Compact side `NavigationRail` + responsive content max-width (`widthIn` / grid layout).
- **Expanded (`>= 840dp`, tablets & future Windows/Linux desktop):** Extended `NavigationRail` with labeled destinations and multi-column responsive layout.
- **Localization:** 100% of user-facing labels, tooltips, accessibility semantics, and error strings live in `lib/l10n/app_en.arb` accessed via `AppLocalizations.of(context)`.
