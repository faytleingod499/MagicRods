# MagicRods

Magic rods for WEBFISHING (GDWeave mod, pure GDScript): a Lightning Rod (animated lightning rod and line, a glowing spinning reel, a thunder crack on casting) and an Ice Rod (a see-through ice-blue rod that pours icy fog), with a menu to get them and pick their colors. Built on [LureRefreshed](https://thunderstore.io/c/webfishing/p/TeamLure/LureRefreshed/) and [ItemForge](https://github.com/faytleingod499/ItemForge). It doubles as a worked example of rod effects with ItemForge.

The Thunderstore page text is in `thunderstore/README.md`.

## Layout
- `source/mods/MagicRods/`: `main.gd` (menu, shop, colors, scan), `lightning_fx.gd` and `ice_fx.gd` (the two effects), `lightning_rod.tres` / `ice_rod.tres` (the items), their `.png` icons, `crack.ogg`
- `package/MagicRods/manifest.json`: the GDWeave manifest (the build adds `MagicRods.pck` next to it)
- `thunderstore/`: manifest, README, CHANGELOG, icon of the Thunderstore package
- `build.sh`: builds `package/MagicRods/MagicRods.pck` and `out/MagicRods-<version>.zip`. Needs Godot 3.5.3 headless (`tools/env.sh`), python3, zip.
- Bump the version in three places: `thunderstore/manifest.json`, `package/MagicRods/manifest.json` (the build copies the first into it) and `VERSION` in `main.gd`.

## Notes
- Needs ItemForge 0.6.1 or newer (0.4.3 for the reel and the no-flash fixes).
- The automated tests that existed before (a stubbed Lure and a real player scene inside the decompiled game) were lost with an earlier working copy; this repository was rebuilt from the released 2.4.5 package plus the 2.4.6 change.

This mod was coded with AI.
