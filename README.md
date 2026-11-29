# AURORA VALE
**The valley went dark. You drive the light back.**

Original premium stylized cinematic 3D open-world offline game for Android and Windows PC.
Godot 4.4.1-stable, GDScript only, zero budget, free legally licensed assets only.

## Status — M2 Vertical Slice (in progress)
- [x] Stage 1 design documents (in `~/workspace/openworld-game/`, parent folder)
- [ ] GitHub Actions export proof: Windows .exe + Android .apk
- [ ] Terrain3D v1.0.2 (Godot 4.4–4.6) verified in the slice
- [ ] Playable slice: 1 vehicle (Mule pickup), 1 character, camera, terrain, road, lighting, day/night, save/load, premium UI
- [ ] Headless tests green; device test on Redmi 13C 5G + Windows PC (by the user)

## Build
Exports run on GitHub Actions (`.github/workflows/export.yml`) — the dev VM proxy
blocks export-template downloads above ~100 MB, so no local export is possible.
Every push runs a headless smoke test; `main` runs the full Windows + Android export.

## Licence
Game code: original work by soul7tunes. Third-party assets: see `AssetLicenses.md`
— CC0 preferred; every asset logged on download. No copyrighted rips.
