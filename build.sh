#!/bin/bash
# Builds MagicRods.pck and the Thunderstore zip (out/MagicRods-<version>.zip). Pure GDScript, no C#.
# Needs Godot 3.5.3 headless (GODOT_HEADLESS, see tools/env.sh), python3, zip.
set -e
REPO="$(cd "$(dirname "$0")" && pwd)"
source "$REPO/tools/env.sh"
MOD=MagicRods
STAGE="$WORK/stage_$MOD"; rm -rf "$STAGE"; mkdir -p "$STAGE/mods"
cp -r "$REPO/source/mods/$MOD" "$STAGE/mods/$MOD"
printf 'config_version=4\n[application]\nconfig/name="stage"\n' > "$STAGE/project.godot"
python3 -I "$REPO/tools/make_imports.py" "$STAGE/mods/$MOD"
( cd "$STAGE" && timeout 120 "$GODOT_HEADLESS" --path . --editor --quit >/dev/null 2>&1 ) || true
# the quick pass sometimes quits before the import scan finishes ("Scan thread aborted"): then let the editor run
# for a while (it imports, then idles until the timeout stops it)
if grep -L dest_files "$STAGE/mods/$MOD"/*.import 2>/dev/null | grep -q .; then
	( cd "$STAGE" && timeout 60 "$GODOT_HEADLESS" --path . --editor >/dev/null 2>&1 ) || true
fi
mkdir -p "$REPO/package/$MOD"
PCK="$REPO/package/$MOD/$MOD.pck"; rm -f "$PCK"
( cd "$STAGE" && PCK_OUT="$PCK" PCK_SRC_DIR="$STAGE/mods/$MOD" PCK_PROJECT="$STAGE" PCK_MOD="$MOD" "$GODOT_HEADLESS" --path . -s "$REPO/pack.gd" 2>&1 | grep "PACK\|ERROR" )
SIZE=$(stat -c %s "$PCK"); echo "$MOD pck size $SIZE"
[ "$SIZE" -gt 2000 ] || { echo "pck too small, something is wrong"; exit 1; }
VERSION=$(python3 -c "import json;print(json.load(open('$REPO/thunderstore/manifest.json'))['version_number'])")
python3 - <<EOP
import json
p="$REPO/package/$MOD/manifest.json"; m=json.load(open(p)); m["Metadata"]["Version"]="$VERSION"; json.dump(m,open(p,"w"),indent=4)
EOP
OUT="$REPO/out"; rm -rf "$OUT/zip_$MOD"; mkdir -p "$OUT/zip_$MOD/GDWeave/mods/$MOD"
cp "$REPO/package/$MOD/manifest.json" "$REPO/package/$MOD/$MOD.pck" "$OUT/zip_$MOD/GDWeave/mods/$MOD/"
cp "$REPO/thunderstore/"* "$REPO/LICENSE" "$OUT/zip_$MOD/"
( cd "$OUT/zip_$MOD" && rm -f "../$MOD-$VERSION.zip" && zip -qr "../$MOD-$VERSION.zip" . )
echo "built $OUT/$MOD-$VERSION.zip"
