# Tests (headless)

Run from `aurora-vale/` with the pinned binary
`/home/hatch/workspace/godot-audit/Godot_v4.4.1-stable_linux.x86_64`.

- `fallback_terrain.gd` — PROVEN 2026-11-29: built-in terrain fallback
  (heightmap function -> ArrayMesh + HeightMapShape3D, no plugin).
  Ran headless on Godot 4.4.1: `FALLBACK_TERRAIN_OK verts=4096 tris=7938`,
  exit 0, zero errors. The M2 slice uses this approach (see
  `scripts/world/world_builder.gd`, 129x129 grid, 512 m).
- `test_save_load.gd` — standalone save/load + terrain sanity (no scene):
  `godot --headless --path . --script res://tests/test_save_load.gd`
  Result 2026-11-29: `SAVELOAD_TEST_PASS` (round-trip, fields, tamper ->
  backup fallback). Save format: `[u32 FNV-1a][var_to_bytes(dict)]`,
  checksum verified BEFORE decode, so tampered files fail cleanly.
- In-game self-test (in `scripts/main.gd`, `--selftest` flag):
  `godot --headless --path . -- --selftest`
  Result 2026-11-29: `SELFTEST_PASS all checks green` (~4.5 s):
  state playing, mission pickup -> deliver -> done, reward coins 350,
  terrain raycast vs analytic height within 0.2 m at 4 points,
  vehicle drove 3.3 m / 18.4 km/h under throttle, save/load round-trip
  in-game, tampered save falls back to backup.
- Sustained runs (2026-11-29, zero `SCRIPT ERROR` / `ERROR` lines):
  `--headless --import` (0), menu scene 600 iterations (0),
  `--autostart` 600 iterations (0).
- Bug found by the self-test (fixed): the toast cap loop used
  `queue_free()` alone inside `while get_child_count() > 3` — the count
  never drops until end of frame, so the 4th toast spun forever and the
  process OOM'd. Fixed with `remove_child()` before `queue_free()`
  (`scripts/ui/ui_manager.gd`).

Not verifiable headless (needs a real device/GPU): rendered visuals,
screenshots (headless uses the dummy driver), real frame rate, touch feel,
gamepad on hardware, Windows/Android exports (CI only).
