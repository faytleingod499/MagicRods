# MagicRods

Magic rods for WEBFISHING (GDWeave mod, pure GDScript): a Lightning Rod (animated lightning rod and line, a glowing spinning reel, a thunder crack on casting), a Caster's Rod (a black rod with writing runes and turning magic circles), an Ice Rod (a see-through ice-blue rod that pours icy fog) and a Fire Rod (shifting red and orange fire with flames and a big glow), with a menu to buy them and pick their colors. They are endgame items: $1,000,000 each in game money. Each rod gives powers while held (speed, jump, fishing boosts, ice platforms, hover, blink, portals, dragon wings). Built on [LureRefreshed](https://thunderstore.io/c/webfishing/p/TeamLure/LureRefreshed/) and [ItemForge](https://github.com/faytleingod499/ItemForge). It doubles as a worked example of rod effects with ItemForge.

The Thunderstore page text is in `thunderstore/README.md`.

## Layout
- `source/mods/MagicRods/`: `main.gd` (menu, shop, colors, scan), `tools/make_ice_sound.py` (makes `ice_ambience.ogg`, the Ice Rod's cracking loop), `tools/make_portal_sound.py` (makes `portal_open.ogg`), `tools/make_flap_sound.py` (makes `fire_flap_1/2/3.ogg`, the Fire Rod's wing beats, matched to numbers measured from a reference recording: `tools/flap_ref_ltas.npy`, no audio), `tools/make_fire_sound.py` (makes `fire_crackle.ogg`, the Fire Rod's crackling loop, matched to numbers measured from a reference recording: `tools/fire_ref_ltas.npy` is its 1/3-octave spectrum, no audio), `powers.gd` (what each rod does while held: boosts, loot tables, ice platforms, hover, blink, portals, and the `_mr_*` network messages), `lightning_fx.gd`, `caster_fx.gd`, `ice_fx.gd` and `fire_fx.gd` (the effects), `wings.gd` (the Fire Rod's dragon wings), `reel_side.gd` (puts the reel's crank on the other side), `lightning_rod.tres` / `casters_rod.tres` / `ice_rod.tres` / `fire_rod.tres` (the items), `caster_circle.png` and `caster_runes.png` (the Caster's Rod art, drawn by `tools/make_caster_art.py`), the rod icons (`.png`; `fire_rod.png` drawn by `tools/make_fire_icon.py`), `crack.ogg`
- `package/MagicRods/manifest.json`: the GDWeave manifest (the build adds `MagicRods.pck` next to it)
- `thunderstore/`: manifest, README, CHANGELOG, icon of the Thunderstore package
- `build.sh`: builds `package/MagicRods/MagicRods.pck` and `out/MagicRods-<version>.zip`. Needs Godot 3.5.3 headless (`tools/env.sh`), python3, zip.
- Bump the version in three places: `thunderstore/manifest.json`, `package/MagicRods/manifest.json` (the build copies the first into it) and `VERSION` in `main.gd`.

## Notes
- Needs ItemForge 0.7.0 or newer (0.4.3 for the reel and the no-flash fixes, 0.6.2 for the crash-on-quit fix, 0.7.0 for the Ice Rod's looping sound).
- The automated tests that existed before (a stubbed Lure and a real player scene inside the decompiled game) were lost with an earlier working copy; this repository was rebuilt from the released 2.4.5 package plus the 2.4.6 change.

This mod was coded with AI.
