# Phase 9 — NEBULA design language (pre-implementation)

This document locks the visual direction for the Backup & Sync module before
Phase 9 UI code is written. It is a companion to
`10_IMPLEMENTATION_ROADMAP.md` and `16_MASTER_IMPLEMENTATION_CHECKLIST.md`.

The token seed in `D:/FLUTTER/PARSONAL/ai_studio_code.txt` is the source of truth
for colors and the adaptive performance profile. It is adapted here to the
project's Flutter version: `Color.withValues(alpha:)` is used instead of the
older `withAlpha()` helper, and no extra package is introduced.

## 1. Scope

| Decision | Detail |
|---|---|
| Name | **NEBULA — Liquid Cyber Glass** |
| Applies to | Every Backup & Sync screen in `lib/core/sync/ui/` — settings, first backup, history, recovery-key handoff, conflict center placeholder, error states. |
| Does **not** apply to | The rest of LifeOS. `AppColors.nebula` in `lib/theme/app_theme.dart` remains untouched; this is a scoped module language, not a global theme migration. |
| Native stack | Flutter widgets only. No web view, no custom icon-font package, no animation package, no blur-heavy dependency. |
| Layering | UI consumes a `SyncUiController` contract. It never imports transport, crypto, Hive, or `dart:io`. |

## 2. Visual tokens

From `ai_studio_code.txt`, preserved exactly as hex values:

- Background: `midnight #050712`, `deepSpace #0B1024`, `glassDark #10162F`.
- Primary glow: `electricBlue #2F6BFF`, `violet #7C3AED`.
- Accents: `neonMagenta #EC4899`, `cyan #00E5FF`, `emerald #10B981`, `amber #F59E0B`.
- Text: `textPrimary #F8FAFC`, `textSecondary #94A3B8`, `textMuted #64748B`.
- Gradients: `primaryGlowGradient`, `ctaGradient`, `cardBorderGradient`.

"Custom neon line icons" are implemented by tinting the existing Material icon
set with neon colors and a thin glow ring. A custom icon font would add weight
without changing the experience.

## 3. Adaptive performance

`NebulaPerfConfig` keeps the four fields from the supplied code
(`enableBlur`, `blurSigma`, `particleCount`, `enableAmbientAnimation`) and adds
`enableHaptics`. Profiles:

| Profile | Blur | Particles | Ambient animation | Use |
|---|---:|---:|---|---|
| Default | on, sigma 14 | 28 | on | Capable devices, user has not requested reduced motion |
| `lowEnd()` | off, sigma 0 | 0 | off | Low-end Android / Battery Saver / explicit override |
| Reduced motion | off | 0 | off | Derived from `MediaQuery.disableAnimations`, always wins over override |

There is no RAM probing or device benchmark. Callers may inject a profile from
a settings flag; accessibility `disableAnimations` is honored automatically.
This is honest adaptive behavior without a platform-channel dependency.

## 4. Component budget

| Component | Implementation | Cost control |
|---|---|---|
| `NebulaBackground` | Static cosmic gradient + optional slow glow drift | One `AnimationController`; drift disabled in low-end; wrapped in `RepaintBoundary` |
| `NebulaGlassCard` | Gradient border + translucent fill | `BackdropFilter` only when config enables blur; otherwise plain fill |
| `NebulaOrb` | `CustomPaint` arcs, inner radial glow, optional particles | One controller; no blur; particles only when ambient animation is on |
| `NebulaLiquidProgress` | Wave clipped inside a rounded track | One controller; static wave when motion disabled |
| `NebulaMagneticButton` | Scale + shadow glow on press | No continuous animation; haptic only on explicit press |
| `NebulaPage` | Scoped dark scaffold with fluid page route | No global `ThemeData` edits |

Target: 60 FPS on low-end, 90/120 FPS where the display supports it. Each
visible component owns at most one ticker; no per-frame `setState`, no full-screen
repaint, no `ImageFilter` in the low-end profile.

## 5. Interaction rules

- Backup in progress: orb rotates, liquid progress advances, module rows update.
- Success: particles converge into the orb and the orb settles to a steady glow.
- Failure: orb turns to a static amber/red arc; error code is shown as text, never a raw exception or path.
- Connect/backup/cancel actions use `NebulaMagneticButton` with light haptic feedback.
- Screen changes use `NebulaPage.route()` (fade + slight upward scale), only inside the sync module.

## 6. UI/backend boundary

`lib/core/sync/ui/sync_ui_contract.dart` defines:

- `SyncUiPhase` — `idle`, `connecting`, `preparing`, `encrypting`, `uploading`, `verifying`, `synced`, `blocked`, `error`.
- `SyncUiState` — phase, normalized `progress`, module label, generation, last sync time, safe message, error code.
- `SyncUiController` — `states`, `current`, `connect()`, `startBackup()`, `cancel()`, `dispose()`.

The Phase 9 writer/coordinator will implement this contract later. The UI must
render from state only; it must not know about GitHub, passphrases, shas,
manifest bytes or retry internals.

## 7. Rollback

All NEBULA code lives under `lib/core/sync/ui/` and is referenced only by the
sync screen shell. Removing that folder and the new screen restores the prior
app appearance; no existing widget, theme preset, or background is modified.
