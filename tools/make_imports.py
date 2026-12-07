#!/usr/bin/env python3
"""Write .import files (texture flags like the game's own: sharp, no mipmaps) next to every png in a staging copy
of the mod, so Godot's editor import produces the same kind of StreamTexture the game's patterns use."""
import os, sys
# .import files carrying the same texture flags the game's own pattern/icon textures use (sharp, no mipmaps)
TEX_IMPORT = '''[remap]

importer="texture"
type="StreamTexture"

[deps]

source_file="res://mods/{mod}/{rel}"

[params]

compress/mode=0
compress/lossy_quality=0.7
compress/hdr_mode=0
compress/bptc_ldr=0
compress/normal_map=0
flags/repeat=1
flags/filter=false
flags/mipmaps=false
flags/anisotropic=false
flags/srgb=2
process/fix_alpha_border=true
process/premult_alpha=false
process/HDR_as_SRGB=false
process/invert_color=false
process/normal_map_invert_y=false
stream=false
size_limit=0
detect_3d=false
svg/scale=1.0
'''
OGG_IMPORT = '''[remap]

importer="ogg_vorbis"
type="AudioStreamOGGVorbis"

[deps]

source_file="res://mods/{mod}/{rel}"

[params]

loop=false
loop_offset=0
'''
# art that is drawn big and at angles (the Caster's Rod circles and runes) needs smooth filtering and mipmaps
SMOOTH = TEX_IMPORT.replace("flags/filter=false", "flags/filter=true").replace("flags/mipmaps=false", "flags/mipmaps=true")
STAGE = sys.argv[1]  # staging copy of source/mods/<Mod>
MOD = os.path.basename(STAGE.rstrip('/'))
for root, _, files in os.walk(STAGE):
    for f in files:
        if f.endswith(".png"):
            rel = os.path.relpath(os.path.join(root, f), STAGE).replace(os.sep, "/")
            tpl = SMOOTH if f.startswith("caster_") else TEX_IMPORT
            open(os.path.join(root, f + ".import"), "w").write(tpl.format(mod=MOD, rel=rel))
        elif f.endswith(".ogg"):
            rel = os.path.relpath(os.path.join(root, f), STAGE).replace(os.sep, "/")
            open(os.path.join(root, f + ".import"), "w").write(OGG_IMPORT.format(mod=MOD, rel=rel))
