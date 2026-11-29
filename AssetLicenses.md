# Asset Licenses — AURORA VALE (M2)

One row per downloaded asset. No asset enters `assets/` without a row here.
Status: PLANNED unless marked DOWNLOADED. See the parent folder's
`Asset_License_Register.md` for the full register and binding rules.

| Asset / pack | Source | Licence | Used for | Status | Date | Verification note |
|---|---|---|---|---|---|---|
| Terrain3D v1.0.2-stable | TokisanGames/Terrain3D (GitHub releases) | MIT | Terrain system (GDExtension) | DOWNLOADED | 2026-11-29 | Release page states Godot 4.4–4.6+, Windows/Linux/macOS/mobile. ZIP verified (41 MB, contains Android arm64 .so). LICENSE.txt in addons/terrain_3d/. Plugin enabled in project.godot; headless load test in M2 report. Slice terrain itself uses the proven built-in heightmap fallback (tests/fallback_terrain.gd) — see M2 report for the Terrain3D verdict. |
| Godot 4.4.1-stable | godotengine.org | MIT | Engine | DOWNLOADED | 2026-11-28 | Verified running headless on dev VM. |
| Kenney Car Kit 3.1 / Nature Kit (CC0) | kenney.nl | CC0 | Vehicle + tree models | NOT DOWNLOADED — BLOCKED | 2026-11-29 | kenney.nl media downloads return HTTP 403 through this VM's proxy (verified 29 Nov 2026, exact official URLs incl. nature-kit 37ac38a37b-1677698939). No Kenney files in the project. Vehicle, character, houses, trees and rocks are ORIGINAL procedural geometry built in code (scripts/world/world_builder.gd, scripts/vehicles/mule.gd, scripts/player/player.gd) — no third-party model used, no licence needed. Retry Kenney on an unproxied network before M3 if real kit models are wanted. |
| Audio — all synthesized | (generated in code) | Original | UI/SFX/music/engine | GENERATED | 2026-11-29 | No downloaded audio. All streams are generated at boot in scripts/autoload/audio_manager.gd (sine-based tones, engine loop, pad loop). No copyrighted material. |
