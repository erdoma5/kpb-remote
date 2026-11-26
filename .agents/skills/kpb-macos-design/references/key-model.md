# KPB 3D key mapper

## Edit and export

- Edit `assets/kpb/KPB_Pocket_Block.blend`. Use `assets/images/` when the user has placed reference photos there. Check all affected angles against the references, including the side power key, connector surrounds, shoulder slopes, rear vents, and front legends. The reference photos are local inputs.
- Keep the three glTF material variant names `Atoms White`, `Original Grey`, and `Cube Purple`. They share the same geometry. Inspect edge opacity and front legend contrast on Atom White, plus the front, bottom and side materials of each finish.
- Preserve `wire_id` values shared with `mac/Sources/KPBRemote/RemoteKey.swift`. Keep `selection_surface` on pickable geometry. Moving caps use `press_axis_gltf` and `press_travel_mm`. The D-pad uses its rocker axes and rotation. The binding and animation entry points are `mac/Sources/KPBRemote/KeyModelView.swift` and `mac/Resources/KeyModel/viewer.js`.
- Re-export from the repository root with the project script. It applies modifiers before glTF export so Blender retains the material variant mappings. The Mac build packages the same-name GLB as `KeyModel/model.glb`. Check the exported asset with `KeyModelAssetTests`.

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b assets/kpb/KPB_Pocket_Block.blend \
  --python-exit-code 1 --python scripts/export-kpb-model.py
```

## Check the mapper

1. Open 键位 → 3D 模型. In fresh preferences, the finish menu should visibly show 原子白 before the first click. Change the finish, reopen settings or relaunch, and verify that the selection and rendered finish agree.
2. Rotate through affected angles and verify the native list still selects and edits the same keys. Use 「演示 R1」 for visual feedback. Follow the voice test instructions in `AGENTS.md` for audio tests.
3. Run `./scripts/smoke-key-preview.sh` for the encrypted loopback and WebKit check. It exercises L2/R2 holds, source invalidation, release, page exit and re-entry, and disconnect without a KPB or macOS input injection.
4. On a connected KPB, verify the same path with physical L2/R2 presses and an actual switch between supported sources. Key preview follows the visible, loaded 3D page and is independent of desktop input permissions. Report loopback and physical-device results separately.
