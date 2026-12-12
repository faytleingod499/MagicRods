extends Spatial

# Fire Rod: the effect itself (one instance per rod that is shown). Same job as ice_fx.gd, a different look.
#
# TEACHING NOTES
#  1. The rod keeps its own shape and bones. Its mesh gets a "molten" shader (material_override on the skinned "Cylinder"
#     mesh): bands of deep red, the rod's color and hot yellow that flow up the rod and keep shifting (moving noise along
#     the rod's length, UV.y). It glows strongly (EMISSION), so the game's bloom gives it a halo.
#  2. The flames are a burning strip along the top of the rod (and of the line): an ImmediateGeometry ribbon rebuilt every
#     frame through points along the bent rod, standing up from it, with a fire shader that draws licking tongues of
#     different heights (moving noise, cut off higher or lower along the length), hot yellow-white at the roots and the
#     rod's color at the tips. Fire rises, so the strip stands straight up from the rod; looking along the rod (from
#     behind you) that strip is seen edge-on, so a second strip turns around the rod to face the camera, and each strip
#     fades by how much it faces you, so you always see one burning sheet.
#  3. The fishing line gets the same molten material while it is out, and a second flame emitter jumps along its pieces.
#  4. A big, flickering OmniLight (range 7 m) lights up everything around you.
#  5. The reel is ItemForge's (see main.gd); this script gives its glowing parts the fire color every frame it changes.
#  6. Casting (crack()) blows a burst of fire out of the tip.
#
# Use: var fx = load("res://mods/MagicRods/fire_fx.gd").new(); rod.add_child(fx); fx.attach(rod, player.bobber_line)

const DEFAULT_COLOR = Color(1.0, 0.42, 0.06)       # a vibrant orange; the shader mixes in deep red and hot yellow
const SPINE_BONES = 4          # Bone.001 .. Bone.004; the hotspot is added as the last point
const LIGHT_RANGE = 7.0
const LIGHT_ENERGY = 1.3
const POINTS = 24              # strip points along the rod
const ROD_FLAME = 0.3          # meters tall at player size 1 (the line's are a little lower)
const LINE_FLAME = 0.18
const TONGUE = 0.08            # meters of rod per unit of the flame pattern (how wide one tongue is)
const ROD_SCALE = 0.042        # the game's rod scene scale at player size 1

const STRIP_SHADER = "shader_type spatial;\nrender_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;\nuniform vec4 tint : hint_color = vec4(1.0, 0.42, 0.06, 1.0);\nuniform float speed = 1.0;\nuniform float seed = 0.0;\nfloat hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }\nfloat noise(vec2 p) {\n\tvec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);\n\treturn mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);\n}\nfloat fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.07; a *= 0.5; } return v; }\nvoid fragment() {\n\tfloat t = TIME * speed;\n\tfloat y = UV.y;\n\tfloat x = UV.x + seed;\n\t// licking: sideways wobble that grows with height\n\tfloat wob = (fbm(vec2(x * 1.7, y * 2.5 - t * 3.0)) - 0.5) * 0.9 * y;\n\tfloat xd = x + wob;\n\t// tongue heights along the line: big slow swells and many narrow, quick tongues\n\tfloat big = noise(vec2(xd * 0.8 + t * 0.15, t * 0.35));\n\tfloat small = noise(vec2(xd * 4.2, t * 1.6));\n\tfloat h = 0.1 + 0.9 * clamp(big * 0.45 + pow(small, 2.2) * 1.0, 0.0, 1.0);\n\t// ragged detail flowing up\n\tfloat d = fbm(vec2(xd * 5.0, y * 4.0 - t * 4.5)) - 0.5;\n\tfloat f = h - y + d * 0.35 * (0.3 + y);\n\tfloat a = smoothstep(0.0, 0.05, f) * smoothstep(0.0, 0.07, y) * COLOR.a;\n\tfloat heat = clamp(f / max(h * 0.7, 0.05), 0.0, 1.0) * (1.0 - y * 0.5);\n\tvec3 deep = mix(tint.rgb, vec3(0.8, 0.08, 0.0), 0.55);\n\tvec3 hot = mix(tint.rgb, vec3(1.0, 0.97, 0.8), 0.85);\n\tvec3 col = mix(deep, tint.rgb, smoothstep(0.0, 0.25, heat));\n\tcol = mix(col, hot, smoothstep(0.55, 1.0, heat));\n\tALBEDO = col * 1.2;\n\tALPHA = clamp(a * (0.75 + 0.25 * heat), 0.0, 1.0);\n}\n"

const FIRE_SHADER = "shader_type spatial;\nrender_mode blend_mix, cull_back;\nuniform vec4 tint : hint_color = vec4(1.0, 0.42, 0.06, 1.0);\nuniform float glow = 2.4;\nuniform float speed = 1.6;\nfloat hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }\nfloat noise(vec2 p) {\n\tvec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);\n\treturn mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);\n}\nfloat fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; } return v; }\nvoid fragment() {\n\tvec2 q = vec2(UV.x * 5.0, UV.y * 34.0 - TIME * speed * 3.0);\n\tfloat warp = fbm(q * 0.7 + vec2(TIME * 0.4, 0.0));\n\tfloat n = fbm(q + vec2(warp * 2.2, -TIME * speed));\n\tvec3 deep = mix(tint.rgb, vec3(0.75, 0.03, 0.0), 0.65);\n\tvec3 hot = mix(tint.rgb, vec3(1.0, 0.93, 0.45), 0.7);\n\tvec3 col = mix(deep, tint.rgb, smoothstep(0.32, 0.58, n));\n\tcol = mix(col, hot, smoothstep(0.58, 0.8, n));\n\tfloat fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);\n\tALBEDO = col * 0.35;\n\tROUGHNESS = 0.6;\n\tEMISSION = col * glow * (0.55 + 0.8 * n) + hot * fres * 0.8;\n}\n"

var rod_id = ""                # set by main.gd
var rod = null                 # the ItemMesh scene we dress up
var skel = null                # its Skeleton
var tip = null                 # its hotspot (Position3D at the rod tip)
var line = null                # the player's bobber/line node (optional)
var cyl = null                 # the rod's mesh
var color = DEFAULT_COLOR
var hidden = []                # nodes we hid, shown again on detach
var rod_mat = null
var line_mat = null
var rod_fire = null            # the burning strips (ImmediateGeometry)
var line_fire = null
var strip_mat = null
var line_strip_mat = null
var burst = null
var light = null
var reel_mount = null
var reel_tint = null
var time = 0.0
var flicker = 0.0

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
	for c in rod.get_children():
		if c is Particles and c.visible:
			c.visible = false
			hidden.append(c)

func _ready():
	rod_mat = _fire_material(2.4)
	line_mat = _fire_material(3.0)
	strip_mat = strip_material(0.0)
	line_strip_mat = strip_material(17.0)
	rod_fire = _strip(strip_mat)
	line_fire = _strip(line_strip_mat)
	_make_burst()
	light = OmniLight.new()
	light.omni_range = LIGHT_RANGE
	light.omni_attenuation = 1.6
	light.light_energy = LIGHT_ENERGY
	light.shadow_enabled = false
	add_child(light)
	set_color(color)
	if cyl != null and is_instance_valid(cyl):
		cyl.material_override = rod_mat

func set_color(c):
	color = c
	if rod_mat: rod_mat.set_shader_param("tint", c)
	if line_mat: line_mat.set_shader_param("tint", c)
	for m in [strip_mat, line_strip_mat]:
		if m: m.set_shader_param("tint", c)
	if light: light.light_color = c.linear_interpolate(Color(1.0, 0.8, 0.5), 0.25)
	var ramp = fire_ramp(c)
	if burst: burst.color_ramp = ramp

# The cast: a burst of fire from the tip.
func crack():
	if burst != null:
		burst.restart()
		burst.emitting = true

# white-hot core, then the rod's color, then deep red smoke-glow, then nothing
static func fire_ramp(c):
	var grad = Gradient.new()
	var hot = c.linear_interpolate(Color(1.0, 0.95, 0.6), 0.75)
	var deep = c.linear_interpolate(Color(0.6, 0.02, 0.0), 0.7)
	grad.colors = PoolColorArray([Color(hot.r, hot.g, hot.b, 0.0), Color(hot.r, hot.g, hot.b, 0.75), Color(c.r, c.g, c.b, 0.7), Color(deep.r, deep.g, deep.b, 0.4), Color(deep.r, deep.g, deep.b, 0.0)])
	grad.offsets = PoolRealArray([0.0, 0.08, 0.35, 0.7, 1.0])
	return grad

static func shared_shader(code):
	var key = "magicrods_shader_" + str(code.hash())
	if Engine.has_meta(key):
		var cached = Engine.get_meta(key)
		if cached != null and is_instance_valid(cached):
			return cached
	var s = Shader.new()
	s.code = code
	Engine.set_meta(key, s)
	return s

static func strip_material(offset):
	var m = ShaderMaterial.new()
	m.shader = shared_shader(STRIP_SHADER)
	m.set_shader_param("seed", offset)
	return m

func _strip(mat):
	var ig = ImmediateGeometry.new()
	ig.material_override = mat
	ig.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	ig.set_as_toplevel(true)
	add_child(ig)
	ig.global_transform = Transform()
	return ig

# Rebuilds a burning strip through pts (world space, in order): sheet A stands straight up from each point, sheet B turns
# around the line to face the camera; each one's alpha (vertex COLOR.a) is how much it faces the camera, and both fade
# out over the last bit at either end. UV.x counts tongues along the line (so the pattern does not stretch), UV.y 0..1 up.
static func draw_strip(ig, pts, height, cam_pos, tongue):
	ig.clear()
	if pts.size() < 2 or height <= 0.0:
		return
	var total = 0.0
	var dist = [0.0]
	for i in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
		dist.append(total)
	if total < 0.01:
		return
	var fade = min(total * 0.12, height * 0.8)
	for sheet in [0, 1]:
		ig.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in range(pts.size()):
			var p = pts[i]
			var d = (pts[min(i + 1, pts.size() - 1)] - pts[max(i - 1, 0)]).normalized()
			var view = (cam_pos - p).normalized()
			var up = Vector3.UP
			var face = abs(d.cross(up).normalized().dot(view))      # how much the standing sheet faces you
			var w = smoothstep(0.15, 0.55, face)
			if sheet == 1:
				var cu = view.cross(d).cross(d) * -1.0                # around the line, toward the camera's "up"
				up = (cu - d * cu.dot(d)).normalized()
				if up.dot(Vector3.UP) < 0.0: up = -up
				w = 1.0 - w
			var end = clamp(min(dist[i], total - dist[i]) / max(fade, 0.001), 0.0, 1.0)
			var a = w * end
			var u = dist[i] / tongue
			ig.set_color(Color(1, 1, 1, a))
			ig.set_uv(Vector2(u, 0.0))
			ig.add_vertex(p - up * height * 0.06)
			ig.set_color(Color(1, 1, 1, a))
			ig.set_uv(Vector2(u, 1.0))
			ig.add_vertex(p + up * height)
		ig.end()

func _fire_material(glow):
	var m = ShaderMaterial.new()
	m.shader = shared_shader(FIRE_SHADER)
	m.set_shader_param("glow", glow)
	m.set_meta("magicrods_fire", true)
	return m

# A soft flame tongue: round at the bottom, pointed at the top, made once per session and shared.
static func flame_texture():
	var key = "magicrods_flame_tex"
	if Engine.has_meta(key):
		var t = Engine.get_meta(key)
		if t != null and is_instance_valid(t):
			return t
	var w = 32
	var h = 48
	var img = Image.new()
	img.create(w, h, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in range(h):
		var v = 1.0 - (y + 0.5) / h                       # 0 at the bottom, 1 at the top
		var half = 0.5 * sin(PI * clamp(pow(v, 0.75), 0.0, 1.0)) * (1.0 - v * 0.55)
		for x in range(w):
			var u = abs((x + 0.5) / w - 0.5)
			var a = 0.0
			if half > 0.0:
				a = clamp(1.0 - u / half, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a) * clamp(v * 4.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.unlock()
	var tex = ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER)
	Engine.set_meta(key, tex)
	return tex

static func flame_mesh(size = Vector2(1.0, 1.5)):
	var q = QuadMesh.new()
	q.size = size
	var m = SpatialMaterial.new()
	m.flags_unshaded = true
	m.flags_transparent = true
	m.flags_do_not_receive_shadows = true
	m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_PARTICLES     # the particle's own scale (FIXED_Y ignores it)
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = flame_texture()
	q.material = m
	return q

static func shrink_curve():
	var c = Curve.new()
	c.add_point(Vector2(0.0, 0.7))
	c.add_point(Vector2(0.25, 1.0))
	c.add_point(Vector2(1.0, 0.15))
	return c

func _make_burst():
	burst = CPUParticles.new()
	burst.amount = 40
	burst.lifetime = 0.8
	burst.one_shot = true
	burst.emitting = false
	burst.explosiveness = 0.9
	burst.local_coords = false
	burst.emission_shape = CPUParticles.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 0.05
	burst.direction = Vector3(0, 1, 0)
	burst.spread = 180.0
	burst.initial_velocity = 1.6
	burst.initial_velocity_random = 0.6
	burst.gravity = Vector3(0, 2.0, 0)
	burst.damping = 2.0
	burst.scale_amount = 0.14
	burst.scale_amount_random = 0.5
	burst.scale_amount_curve = shrink_curve()
	burst.mesh = flame_mesh()
	burst.set_as_toplevel(true)
	add_child(burst)

# Puts everything back the way the game made it. Called when the effect is switched off or the node leaves the tree.
func detach():
	for n in hidden:
		if is_instance_valid(n): n.visible = true
	hidden = []
	if cyl != null and is_instance_valid(cyl) and cyl.material_override != null and cyl.material_override.has_meta("magicrods_fire"):
		cyl.material_override = null
	_style_line(false)

func _exit_tree():
	detach()

# ---------------------------------------------------------------------------------------------------------------
# Every frame
# ---------------------------------------------------------------------------------------------------------------

func _spine():
	var p = []
	for i in range(SPINE_BONES):
		p.append(skel.global_transform.xform(skel.get_bone_global_pose(i).origin))
	p.append(tip.global_transform.origin)
	return p

func _along(spine, f):
	var x = clamp(f, 0.0, 1.0) * (spine.size() - 1)
	var i = int(min(floor(x), spine.size() - 2))
	return spine[i].linear_interpolate(spine[i + 1], x - i)

func _process(delta):
	time += delta
	if skel == null or tip == null or not is_instance_valid(skel) or not is_instance_valid(tip):
		return
	if cyl != null and is_instance_valid(cyl) and cyl.material_override != rod_mat:
		cyl.material_override = rod_mat
	var spine = _spine()
	# the burning strip along the top of the rod (not over the handle), and embers rising off it
	var size = skel.global_transform.basis.y.length() / ROD_SCALE
	var cam = get_viewport().get_camera() if get_viewport() != null else null
	var cam_pos = cam.global_transform.origin if cam != null else spine[0] + Vector3(0, 1, 3)
	var line_pts = []
	for i in range(POINTS + 1):
		line_pts.append(_along(spine, 0.24 + 0.76 * float(i) / POINTS))
	draw_strip(rod_fire, line_pts, ROD_FLAME * size, cam_pos, TONGUE * size)
	burst.global_transform = Transform(Basis(), spine[spine.size() - 1])
	# a big warm light that flickers like a fire
	flicker = lerp(flicker, rand_range(-1.0, 1.0), 0.25)
	light.global_transform = Transform(Basis(), _along(spine, 0.65))
	light.light_energy = LIGHT_ENERGY * (1.0 + 0.18 * flicker + 0.08 * sin(time * 11.0))
	_style_line(true)
	_reel_effect()

# The rope pieces of the fishing line wear the fire material while the line is out, and burn.
func _style_line(on):
	var want = false
	var pts = null
	if line != null and is_instance_valid(line):
		pts = line.get_node_or_null("points")
		want = on and pts != null and line.active
	if line_fire != null and not want:
		line_fire.clear()
	if pts == null:
		return
	var segs = []
	for seg in pts.get_children():
		if not (seg is GeometryInstance):
			continue
		segs.append(seg)
		if want:
			if seg.material_override != line_mat:
				seg.material_override = line_mat
		elif seg.material_override != null and seg.material_override.has_meta("magicrods_fire"):
			seg.material_override = null
	if want and segs.size() > 0 and line_fire != null:
		var start = segs[0].global_transform.origin
		# the burning strip: the rope's points, four per piece
		var path = []
		for i in range(segs.size()):
			var a = segs[i].global_transform.origin
			var b = segs[i + 1].global_transform.origin if i + 1 < segs.size() else line.end_anchor
			for k in range(4):
				path.append(a.linear_interpolate(b, k / 4.0))
		path.append(line.end_anchor)
		var size = skel.global_transform.basis.y.length() / ROD_SCALE if skel != null and is_instance_valid(skel) else 1.0
		var cam = get_viewport().get_camera() if get_viewport() != null else null
		var cam_pos = cam.global_transform.origin if cam != null else start + Vector3(0, 1, 3)
		draw_strip(line_fire, path, LINE_FLAME * size, cam_pos, TONGUE * size)

# Finds ItemForge's reel (it is made a moment after the rod appears) and gives its glowing parts the fire color.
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
