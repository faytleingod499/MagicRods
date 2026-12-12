extends Spatial
# The Caster's Rod: a jet-black rod that cannot be recolored, with glowing runes that scrawl themselves over it, and small
# magic circles (inner circle, outer circle, "Ethers Wolf Park" in an Ancient Hylian style script between them) turning around
# it where the usual fittings would be. Each circle turns the opposite way to the one before. The color slider only colors the
# runes, the circles and the reel's glow.
#
# TEACHING NOTES
#  1. The rod's mesh has three parts (surfaces): the shaft, three little block fittings and a thin strip. We give each its own
#     material with set_surface_material: the shaft gets a black "rune" shader, the fittings get a shader that draws nothing
#     (so they disappear), the strip gets plain black. Removing the three materials gives the plain rod back.
#  2. The runes are drawn in the shaft's shader. The shader cuts the rod into a grid of cells (around it and along it, the
#     cells get shorter as the rod gets thinner so the runes keep their shape). Every cell has its own clock: it picks a rune
#     from caster_runes.png, "writes" it from top to bottom, holds it, fades it, and then picks another one.
#  3. The circles are flat quads (caster_circle.png on each) placed on the rod's bones, standing across the rod and turning
#     around it. We set their transform every frame from the bent rod, so they follow it exactly.
#  4. The fishing line is a line of runes: its 8 rope pieces get a rune shader that repeats the rune cells along each piece.
#     The reel is ItemForge's (see main.gd); this script gives its glowing parts the rune color every frame it changes.
#  5. Casting (crack()) makes the circles spin fast for a moment.

const DEFAULT_COLOR = Color(0.25, 0.6, 1.0)        # a bright blue (the circles and runes are a little see-through)
const CIRCLE_BONES = [2, 3, 4]                     # the bones the three fittings sit on
const CIRCLE_RADIUS = [0.13, 0.11, 0.09]           # meters, big end of the rod first
const SPIN = 0.55                                  # radians per second (slow)
const TILT = 0.0                                   # tilts the circles a little away from "straight across" (radians)
const CIRCLE_ALPHA = 0.8

const BODY_SHADER = "shader_type spatial;\nrender_mode blend_mix, cull_back;\nuniform sampler2D atlas : hint_albedo;\nuniform vec4 tint : hint_color = vec4(0.25, 0.6, 1.0, 1.0);\nvarying vec3 mv;\nfloat hh(vec2 p) {\n\treturn fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);\n}\nvoid vertex() {\n\tmv = VERTEX;\n}\nvoid fragment() {\n\tfloat r = max(1.1 - 0.0196 * (mv.y + 3.4), 0.12);\n\tfloat s = -log(r) / 0.0196;\n\tfloat ang = atan(mv.x, mv.z + 0.28) / 6.2831853 + 0.5;\n\tvec2 g = vec2(ang * 5.0, s / 2.51);\n\tvec2 cell = floor(g);\n\tvec2 f = fract(g);\n\tfloat rnd = hh(cell);\n\tfloat t = TIME / (7.0 + rnd * 6.0) + rnd * 10.0;\n\tfloat ph = fract(t);\n\tfloat gl = floor(hh(cell + floor(t) * 17.0) * 52.0);\n\tvec2 ai = vec2(mod(gl, 8.0), floor(gl / 8.0));\n\tvec2 q = (f - 0.06) / 0.88;\n\tfloat inbox = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);\n\tfloat down = 1.0 - clamp(q.y, 0.0, 1.0);\n\tfloat pen = clamp(ph / 0.4, 0.0, 1.0) * 1.15;\n\tfloat wipe = 1.0 - smoothstep(pen - 0.1, pen, down + 0.12 * hh(floor(q * 14.0) + cell));\n\tfloat lead = smoothstep(pen - 0.22, pen - 0.02, down) * (1.0 - step(pen, down));\n\tfloat a = texture(atlas, (ai + vec2(clamp(q.x, 0.0, 1.0), 1.0 - clamp(q.y, 0.0, 1.0))) / 8.0).a;\n\ta *= inbox * wipe * (1.0 - smoothstep(0.78, 1.0, ph)) * (1.0 - smoothstep(38.0, 45.0, mv.y));\n\tALBEDO = vec3(0.012, 0.012, 0.016);\n\tROUGHNESS = 0.3;\n\tSPECULAR = 0.55;\n\tEMISSION = tint.rgb * a * (2.0 + 1.6 * lead);\n}\n"
const LINE_SHADER = "shader_type spatial;\nrender_mode blend_mix, cull_back;\nuniform sampler2D atlas : hint_albedo;\nuniform vec4 tint : hint_color = vec4(0.25, 0.6, 1.0, 1.0);\nuniform float seed = 0.0;\nvarying vec3 mv;\nvarying float ylen;\nfloat hh(vec2 p) {\n\treturn fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);\n}\nvoid vertex() {\n\tmv = VERTEX;\n\tylen = length(WORLD_MATRIX[1].xyz);\n\tVERTEX.xz *= 1.6;\n}\nvoid fragment() {\n\tfloat n = max(1.0, floor(ylen / 0.06 + 0.5));\n\tfloat ang = atan(mv.x, mv.z) / 6.2831853 + 0.5;\n\tvec2 g = vec2(ang * 2.0, clamp(mv.y / 1.009, 0.0, 0.9999) * n);\n\tvec2 cell = floor(g) + vec2(seed * 7.0, seed * 3.0);\n\tvec2 f = fract(g);\n\tfloat rnd = hh(cell);\n\tfloat t = TIME / (4.0 + rnd * 4.0) + rnd * 10.0;\n\tfloat ph = fract(t);\n\tfloat gl = floor(hh(cell + floor(t) * 17.0) * 52.0);\n\tvec2 ai = vec2(mod(gl, 8.0), floor(gl / 8.0));\n\tvec2 q = (f - 0.06) / 0.88;\n\tfloat inbox = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);\n\tfloat down = 1.0 - clamp(q.y, 0.0, 1.0);\n\tfloat pen = clamp(ph / 0.3, 0.0, 1.0) * 1.15;\n\tfloat wipe = 1.0 - smoothstep(pen - 0.1, pen, down + 0.1 * hh(floor(q * 10.0) + cell));\n\tfloat a = texture(atlas, (ai + vec2(clamp(q.x, 0.0, 1.0), 1.0 - clamp(q.y, 0.0, 1.0))) / 8.0).a;\n\ta *= inbox * wipe * (1.0 - smoothstep(0.85, 1.0, ph));\n\tALBEDO = vec3(0.012, 0.012, 0.016);\n\tROUGHNESS = 0.3;\n\tEMISSION = tint.rgb * (0.12 + a * 2.6);\n}\n"
const HIDE_SHADER = "shader_type spatial;\nvoid fragment() {\n\tdiscard;\n}\n"

var rod_id = ""                # set by main.gd
var rod = null                 # the ItemMesh scene we dress up
var skel = null                # its Skeleton
var tip = null                 # its hotspot (Position3D at the rod tip)
var line = null                # the player's bobber/line node (its rope pieces become the line of runes)
var cyl = null                 # the rod's mesh
var color = DEFAULT_COLOR
var applied = null             # the color the materials were last given
var hidden = []                # nodes we hid, shown again on detach
var body_mat = null
var hide_mat = null
var strip_mat = null
var circle_mats = []
var line_mats = []
var circles = []
var angles = [0.0, 1.3, 2.6]
var light = null
var reel_mount = null
var reel_tint = null
var boost = 0.0
var time = 0.0

# ---------------------------------------------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------------------------------------------

func attach(the_rod, the_line = null):
	rod = the_rod
	line = the_line
	skel = rod.get_node_or_null("fishing_rod_main/Armature/Skeleton")
	tip = rod.get_node_or_null(rod.hotspot_node)
	if skel:
		cyl = skel.get_node_or_null("Cylinder")
	# the vanilla rod's own sparkle particles (some rods have them) would fight our look
	for c in rod.get_children():
		if c is Particles and c.visible:
			c.visible = false
			hidden.append(c)

func _ready():
	body_mat = ShaderMaterial.new()
	body_mat.shader = _shared_shader(BODY_SHADER)
	body_mat.set_shader_param("atlas", load("res://mods/MagicRods/caster_runes.png"))
	body_mat.set_meta("magicrods_caster", true)
	hide_mat = ShaderMaterial.new()
	hide_mat.shader = _shared_shader(HIDE_SHADER)
	hide_mat.set_meta("magicrods_caster", true)
	strip_mat = SpatialMaterial.new()
	strip_mat.albedo_color = Color(0.012, 0.012, 0.016)
	strip_mat.roughness = 0.3
	strip_mat.set_meta("magicrods_caster", true)
	for i in range(8):                                  # one material for each of the line's 8 pieces (each starts its own pattern)
		var lm = ShaderMaterial.new()
		lm.shader = _shared_shader(LINE_SHADER)
		lm.set_shader_param("atlas", load("res://mods/MagicRods/caster_runes.png"))
		lm.set_shader_param("seed", float(i))
		lm.set_meta("magicrods_caster", true)
		line_mats.append(lm)
	for i in range(CIRCLE_BONES.size()):
		# A plain see-through, unshaded material with the circle picture (not a custom shader: the engine's own material
		# path is the sturdiest way to get a texture with transparency drawn the same on every graphics card).
		var m = SpatialMaterial.new()
		m.flags_unshaded = true
		m.flags_transparent = true
		m.flags_do_not_receive_shadows = true
		m.params_cull_mode = SpatialMaterial.CULL_DISABLED
		m.params_depth_draw_mode = SpatialMaterial.DEPTH_DRAW_DISABLED
		m.albedo_texture = _circle_art()
		circle_mats.append(m)
		var q = QuadMesh.new()
		q.size = Vector2(CIRCLE_RADIUS[i] * 2.0, CIRCLE_RADIUS[i] * 2.0)
		var mi = MeshInstance.new()
		mi.mesh = q
		mi.material_override = m
		mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
		mi.set_as_toplevel(true)
		add_child(mi)
		circles.append(mi)
	light = OmniLight.new()
	light.omni_range = 1.6
	light.light_energy = 0.25
	light.shadow_enabled = false
	add_child(light)
	set_color(color)

func set_color(c):
	color = c
	if applied != null and applied == c:
		return                           # main.gd calls this every scan; only touch the materials when the color changed
	applied = c
	if body_mat: body_mat.set_shader_param("tint", c)
	var ring = Color(lerp(c.r, 1.0, 0.2), lerp(c.g, 1.0, 0.2), lerp(c.b, 1.0, 0.2), CIRCLE_ALPHA)
	for m in circle_mats:
		if m.albedo_color != ring:
			m.albedo_color = ring
		if m.albedo_texture == null:
			m.albedo_texture = _circle_art()
	for m in line_mats:
		m.set_shader_param("tint", c)
	if light: light.light_color = c

# The cast: the circles spin up for a moment.
func crack():
	boost = 1.0

# One Shader resource for the whole session (every new Shader resource is compiled by the graphics driver the first time it
# is drawn, which can stall the game for a moment; see lightning_fx.gd).
func _circle_art():
	var art = load("res://mods/MagicRods/caster_circle.png")
	if art == null:
		art = ResourceLoader.load("res://mods/MagicRods/caster_circle.png", "", true)
	return art

func _shared_shader(code):
	var key = "magicrods_shader_" + str(code.hash())
	if Engine.has_meta(key):
		var cached = Engine.get_meta(key)
		if cached != null and is_instance_valid(cached):
			return cached
	var s = Shader.new()
	s.code = code
	Engine.set_meta(key, s)
	return s

func _dress():
	if cyl == null or not is_instance_valid(cyl):
		return
	if cyl.get_surface_material(0) != body_mat:
		cyl.set_surface_material(0, body_mat)
		cyl.set_surface_material(1, hide_mat)
		cyl.set_surface_material(2, strip_mat)

# Puts everything back the way the game made it. Called when the effect is switched off or the node leaves the tree.
func detach():
	for n in hidden:
		if is_instance_valid(n): n.visible = true
	hidden = []
	if cyl != null and is_instance_valid(cyl):
		for i in range(3):
			var m = cyl.get_surface_material(i)
			if m != null and m.has_meta("magicrods_caster"):
				cyl.set_surface_material(i, null)
	for mi in circles:
		if is_instance_valid(mi): mi.visible = false
	_style_line(false)

func _exit_tree():
	detach()

# ---------------------------------------------------------------------------------------------------------------
# Every frame
# ---------------------------------------------------------------------------------------------------------------

func _bone_pos(i):
	return skel.global_transform.xform(skel.get_bone_global_pose(i).origin)

func _process(delta):
	time += delta
	if skel == null or tip == null or not is_instance_valid(skel) or not is_instance_valid(tip):
		return
	_dress()
	boost = max(0.0, boost - delta * 0.8)
	var side = skel.global_transform.basis.x.normalized()
	var mid = Vector3.ZERO
	for i in range(CIRCLE_BONES.size()):
		var here = _bone_pos(CIRCLE_BONES[i])
		var next = _bone_pos(CIRCLE_BONES[i] + 1) if CIRCLE_BONES[i] + 1 < skel.get_bone_count() - 1 and i + 1 < CIRCLE_BONES.size() else tip.global_transform.origin
		var axis = (next - here).normalized()
		if axis.length() < 0.5:
			continue
		var s = side - axis * side.dot(axis)
		if s.length() < 0.01:
			s = Vector3.UP.cross(axis)
		s = s.normalized()
		# the circles turn one way, the next one the other way, and so on
		var dir = 1.0 if i % 2 == 0 else -1.0
		angles[i] += dir * SPIN * (1.0 + 7.0 * boost) * delta
		var n = axis.rotated(s, TILT)
		var x = s.rotated(axis, angles[i])
		var y = n.cross(x).normalized()
		x = y.cross(n).normalized()
		var mi = circles[i]
		mi.visible = true
		mi.global_transform = Transform(Basis(x, y, n), here)
		if i == 1:
			mid = here
	light.global_transform = Transform(Basis(), mid)
	_style_line(true)
	_reel_effect()

# The fishing line is a line of runes while it is out: each of its 8 rope pieces wears one of our materials.
func _style_line(on):
	if line == null or not is_instance_valid(line):
		return
	var pts = line.get_node_or_null("points")
	if pts == null:
		return
	var want = on and line.active
	var i = 0
	for seg in pts.get_children():
		if not (seg is GeometryInstance):
			continue
		if want:
			var m = line_mats[i % line_mats.size()]
			if seg.material_override != m:
				seg.material_override = m
		elif seg.material_override != null and seg.material_override.has_meta("magicrods_caster"):
			seg.material_override = null
		i += 1

func _reel_effect():
	if reel_mount != null and is_instance_valid(reel_mount) and not reel_mount.has_meta("magicrods_crank_flipped"):
		load("res://mods/MagicRods/reel_side.gd").flip(reel_mount)      # the crank on the other side of the reel
	if reel_mount == null or not is_instance_valid(reel_mount):
		reel_mount = null
		var main = rod.get_node_or_null("fishing_rod_main")
		if main != null:
			reel_mount = main.get_node_or_null("ItemForgeReel")
		reel_tint = null
		if reel_mount == null:
			return
	if reel_tint == null or reel_tint != color:
		reel_tint = color
		_tint(reel_mount, color)

func _tint(n, col):
	if n is MeshInstance and n.material_override is SpatialMaterial and n.material_override.emission_enabled:
		n.material_override.albedo_color = col
		n.material_override.emission = col
	if n is OmniLight:
		n.light_color = col
	for c in n.get_children():
		_tint(c, col)
