---
name: kpb-macos-design
description: Design, refine, or review KPB Remote's macOS SwiftUI interface. Use for visual polish, layout, typography, SF Symbols, animation, design systems, dark mode, accessibility, and native macOS interaction while preserving existing product behavior.
---

# KPB macOS Design

Make KPB Remote feel like a carefully designed native Mac utility. Improve visual hierarchy and interaction clarity without changing product behavior.

## Required context

1. Read `AGENTS.md`, especially UI quality, brand, key mapping, and verification requirements.
2. Read the affected SwiftUI views and `mac/Sources/KPBRemote/RemoteTheme.swift` before editing.
3. Treat existing accessibility identifiers, state transitions, alerts, and configuration behavior as compatibility contracts.

## Design direction

- Use native macOS navigation, grouped forms, toolbars, segmented controls, semantic colors, and SF Symbols.
- Keep the interface calm, compact, and functional. The 3D KPB model is the visual anchor; surrounding UI should support it rather than compete with it.
- Establish three clear levels: page purpose, current task or selection, and supporting explanation.
- Prefer system materials and controls over custom cards, decorative gradients, heavy shadows, and oversized marketing-style headers.
- Use `Color.accentColor` for selection and key actions. Use `.primary` and `.secondary` for text, and system semantic colors for status.
- Preserve the existing KPB application icon and monochrome menu bar icons. Do not introduce a separate app theme.
- Use an 8-point spacing rhythm with 4-point optical adjustments. Keep related controls closer than unrelated groups.
- Use standard text styles where possible. Reserve semibold for selected or important state; avoid large bold text in settings forms.
- Animate only state changes that benefit from feedback. Keep motion short, interruptible, and consistent with Reduce Motion.
- Support light and dark appearances, increased contrast, VoiceOver labels, keyboard navigation, and the minimum window size.

## Workflow

1. Identify the primary user task and the noisiest competing elements in the affected view.
2. Reuse or extend shared tokens and components before adding local styling.
3. Explore alternatives when the design direction is unclear; otherwise make the smallest coherent improvement directly.
4. Keep status visible without adding duplicate indicators or permanent explanatory copy.
5. Sweep related views for inconsistent spacing, typography, icons, or status treatment introduced by the change.
6. Update comments and project guidance if behavior or documented UI expectations change.

## Review checklist

- The current connection, selected key, voice key, and sharing source are easy to identify.
- Every control communicates a clear state or action; decoration does not reduce scanability.
- Text does not truncate at 900×640, and forms remain usable when resized.
- Light and dark modes retain contrast and legibility.
- Destructive actions remain explicit and require the existing confirmations.
- Model selection, hardware-key feedback, recording state, and sheet interactions still work.
- No unrelated product behavior or configuration format changes.

## Verification

- Run `./scripts/test-mac.sh` and `./scripts/build-mac.sh` after UI changes.
- Inspect the actual app entry points affected by the change, including small-window and dark/light appearances where available.
- Report whether visual verification used a live app, a preview, or only source inspection. Never present an unopened UI as visually verified.
