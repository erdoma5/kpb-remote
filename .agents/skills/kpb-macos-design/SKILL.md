---
name: kpb-macos-design
description: Refine or review KPB Remote's native macOS settings and 3D key mapper. Use for SwiftUI layout and accessibility, KPB shell or keycap modeling and finishes, GLB export, and physical-key feedback in the 3D view.
---

# KPB macOS Design

Read `AGENTS.md` and the affected SwiftUI views. Review `mac/Sources/KPBRemote/RemoteTheme.swift` before changing common styles. For Blender assets, the finish picker, or 3D hardware feedback, also read [the KPB 3D workflow](references/key-model.md).

## Settings

- Use native navigation, grouped forms, SF Symbols, semantic text and status colors, and `Color.accentColor` for system-accent actions. Keep the 3D model prominent in key settings.
- Use the existing 8-point spacing rhythm with 4-point optical adjustments. Keep labels visibly associated with their controls.
- Keep connection status, current voice key, sharing source, and action for the selected key easy to scan. Preserve accessibility identifiers, keyboard navigation, confirmation sheets, and persisted settings.
- Keep the KPB application icon and monochrome menu bar status icons. Respect Reduce Motion and increased contrast.

## Verify

Run `./scripts/test-mac.sh` and `./scripts/build-mac.sh` after macOS UI changes. Open the affected settings at 900×640 in light and dark appearances, check focus and labels, and report whether the check used the live app or a simulated view.
