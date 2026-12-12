extends Spatial

# Lightning Rod: the effect itself (one instance per rod that is shown).
#
# TEACHING NOTES (this file is meant to be read and copied)
#  1. The game's rod is an ItemMesh scene (Scenes/ItemMeshes/Rods/*.tscn, all based on basic_fishing_rod.tscn). It holds a
#     Skeleton with one skinned mesh ("Cylinder"). We hide that mesh and draw our own thing along the skeleton's bones.
#     The game's AnimationTree bends those bones while casting and reeling, so reading the bone positions every frame
#     makes the effect bend with the rod for free.
#  2. The visible rod ends at the hotspot (the Position3D the line is tied to). The skeleton has more bones than the
#     visible rod, so the "spine" is the first four bones plus the hotspot, not all eight bones.
#  3. Nothing is imported: bolts are camera-facing triangle strips built with ImmediateGeometry every frame, shaded by two
#     tiny shaders (soft additive glow, and a normal-blend one for the dark outline that keeps it readable in daylight).
#  3b. The reel: hiding the rod mesh hides the game's reel too. ItemForge (0.4.0) builds a spinning reel from parts on the
#     side of the rod (the rod's "reel" key, see main.gd); this script only tints it with the lightning color every
#     frame (so it follows the slider, and other players' colors) and draws a little crackling ring of lightning on it.
#  4. The fishing line is a separate node (Player/bobber/line) made of eight little rope meshes that the game positions in
#     its own _physics_process. We hide them while we draw a lightning line through the same points.
#
# Use: var fx = load("res://mods/MagicRods/lightning_fx.gd").new(); rod.add_child(fx); fx.attach(rod, player.bobber_line)

const GLOW_SHADER = "shader_type spatial;\nrender_mode unshaded, blend_add, depth_draw_never, cull_disabled;\nvoid fragment() {\n\tfloat e = clamp(1.0 - abs(UV.x * 2.0 - 1.0), 0.0, 1.0);\n\tfloat core = pow(e, 2.2);\n\tALBEDO = COLOR.rgb * (core + 0.3 * e);\n\tALPHA = clamp(COLOR.a * e, 0.0, 1.0);\n}\n"
const MIX_SHADER = "shader_type spatial;\nrender_mode unshaded, depth_draw_never, cull_disabled;\nvoid fragment() {\n\tfloat e = clamp(1.0 - abs(UV.x * 2.0 - 1.0), 0.0, 1.0);\n\tALBEDO = COLOR.rgb;\n\tALPHA = smoothstep(0.0, 0.3, e) * COLOR.a;\n}\n"
# The tip flare: a billboard (always faces the camera) with a soft halo and a four-point star, drawn in code.
const FLARE_SHADER = "shader_type spatial;\nrender_mode unshaded, blend_add, depth_draw_never, cull_disabled;\nuniform vec4 tint : hint_color = vec4(0.4, 0.9, 1.0, 1.0);\nuniform float power = 1.0;\nvoid vertex() {\n\tMODELVIEW_MATRIX = INV_CAMERA_MATRIX * mat4(CAMERA_MATRIX[0], CAMERA_MATRIX[1], CAMERA_MATRIX[2], WORLD_MATRIX[3]);\n\tMODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(WORLD_MATRIX[0].x, 0.0, 0.0, 0.0), vec4(0.0, WORLD_MATRIX[1].y, 0.0, 0.0), vec4(0.0, 0.0, WORLD_MATRIX[2].z, 0.0), vec4(0.0, 0.0, 0.0, 1.0));\n}\nvoid fragment() {\n\tvec2 p = UV * 2.0 - 1.0;\n\tfloat d = length(p);\n\tfloat halo = pow(clamp(1.0 - d, 0.0, 1.0), 2.5);\n\tfloat star = pow(clamp(1.0 - abs(p.x) * 6.0, 0.0, 1.0), 2.0) * clamp(1.0 - abs(p.y), 0.0, 1.0) + pow(clamp(1.0 - abs(p.y) * 6.0, 0.0, 1.0), 2.0) * clamp(1.0 - abs(p.x), 0.0, 1.0);\n\tfloat v = halo + star * 0.8;\n\tALBEDO = mix(tint.rgb, vec3(1.0), clamp(halo * 1.2, 0.0, 1.0)) * v * power;\n\tALPHA = clamp(v, 0.0, 1.0);\n}\n"

# Brightness: 1.0 would be the original full-strength look; the default is half of that (version 2.1).
const BRIGHTNESS = 0.5
const DEFAULT_COLOR = Color(0.3, 0.75, 1.0)

const SPINE_BONES = 4          # Bone.001 .. Bone.004; the hotspot is added as the last point
const SUBDIVIDE = 8            # extra points between two spine points (more = more jagged detail)
const LINE_SUBDIVIDE = 3
const MAX_FORKS = 4

var rod_id = ""                # set by main.gd
var rod = null                 # the ItemMesh scene we dress up
var skel = null                # its Skeleton
var tip = null                 # its hotspot (Position3D at the rod tip)
var line = null                # the player's bobber/line node (optional)
var pal = {}
var pal_color = null           # the color the palette was built from
var crack_t = 0.0              # > 0 right after crack(): the big flash when the line is cast
var time = 0.0
var rod_bolts = []
var line_bolts = []
var forks = []
var surge = 0.0                # 1.0 right after a surge, falls to 0
var next_surge = 1.0
var hidden = []                # nodes we hid, to show again on detach
var reel_mount = null          # ItemForge's reel on the rod (node "ItemForgeReel"), found once it exists
var reel_tint = null           # the color the reel was last tinted with
var reel_pts = []              # the crackling ring: jittered offsets, re-rolled a few times per second
var reel_t = 0.0
var r_glow
var r_core

var g_outline
var g_glow
var g_arc
var g_arc2
var g_core
var g_fork
var l_outline
var l_glow
var l_core
var flare
var light
var sparks

# ---------------------------------------------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------------------------------------------

func attach(the_rod, the_line = null):
	rod = the_rod
	line = the_line
	skel = rod.get_node_or_null("fishing_rod_main/Armature/Skeleton")
	tip = rod.get_node_or_null(rod.hotspot_node)
	if skel:
		var cyl = skel.get_node_or_null("Cylinder")
		if cyl and cyl.visible:
			cyl.visible = false
			hidden.append(cyl)
	# some of the fancy rods add Particles children (sparkles); the lightning replaces them
	for c in rod.get_children():
		if c is Particles and c.visible:
			c.visible = false
			hidden.append(c)

# Builds the color set from one color:
#   outline = dark edge (so it reads on a bright sky), glow = wide soft halo, arc = the jittery side bolts,
#   core = the white-hot center, light = color of the small light at the tip.
# The glow and arcs are added to the picture (blend_add), so they are scaled down by BRIGHTNESS; a very dark color such
# as black would add nothing, so for those the center bolt and a pale outline carry the look instead.
func set_color(c):
	if pal_color != null and pal_color == c:
		return
	pal_color = c
	var k = sqrt(BRIGHTNESS)             # alpha and color both scale, so the added light scales by k * k
	var strongest = max(c.r, max(c.g, c.b))
	if strongest < 0.3:
		pal = {"outline": Color(0.85, 0.9, 1.0, 0.55), "glow": Color(c.r, c.g, c.b, 0.0), "arc": Color(c.r, c.g, c.b, 0.0),
			"core": Color(c.r, c.g, c.b, 1.0), "light": Color(0.45, 0.45, 0.5)}
	else:
		pal = {"outline": Color(c.r * 0.2, c.g * 0.2, c.b * 0.2, 0.8),
			"glow": Color(c.r * 0.8 * k, c.g * 0.8 * k, c.b * 0.8 * k, 0.55 * k),
			"arc": Color(c.r * k, c.g * k, c.b * k, 0.95 * k),
			"core": Color(c.r + (1.0 - c.r) * 0.85, c.g + (1.0 - c.g) * 0.85, c.b + (1.0 - c.b) * 0.85, 0.5 + 0.5 * BRIGHTNESS),
			"light": c}
	if light: light.light_color = pal["light"]
	if flare: flare.material_override.set_shader_param("tint", c if strongest >= 0.3 else Color(0.5, 0.5, 0.55))

# The crack when the line is cast: a short, bright burst (long forks, a flash of light) on top of the usual surges.
func crack():
	crack_t = 0.4
	surge = 1.0

# One Shader resource per shader text for the whole game session. The graphics driver compiles every new Shader resource
# the first time it is drawn, and on some machines (the Steam Deck, for one) that takes about 60 ms each, so making ten new
# ones every time the rod was taken out froze the game for over half a second. Sharing them means it happens once.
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

func _new_geo(shader_code, priority):
	# priority orders the see-through layers (higher is drawn later, on top)
	var g = ImmediateGeometry.new()
	var m = ShaderMaterial.new()
	var s = _shared_shader(shader_code)
	m.shader = s
	m.render_priority = priority
	g.material_override = m
	g.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	g.set_as_toplevel(true)          # vertices are written in world space, so the node must not move with the rod
	add_child(g)
	g.global_transform = Transform.IDENTITY
	return g

func _bolt(amp, speed):
	# amp = how far the bolt wanders from the spine (meters); speed = how often its shape is re-rolled per second
	return {"amp": amp, "speed": speed, "off": [], "tgt": [], "t": 0.0}

func _ready():
	g_outline = _new_geo(MIX_SHADER, 1)
	g_glow = _new_geo(GLOW_SHADER, 2)
	g_arc = _new_geo(GLOW_SHADER, 3)
	g_arc2 = _new_geo(GLOW_SHADER, 3)
	g_fork = _new_geo(GLOW_SHADER, 3)
	g_core = _new_geo(MIX_SHADER, 4)
	l_outline = _new_geo(MIX_SHADER, 1)
	l_glow = _new_geo(GLOW_SHADER, 2)
	l_core = _new_geo(MIX_SHADER, 4)
	r_glow = _new_geo(GLOW_SHADER, 2)
	r_core = _new_geo(MIX_SHADER, 4)
	_make_flare()
	_make_sparks()
	light = OmniLight.new()
	light.omni_range = 4.0
	light.light_energy = 0.8
	light.shadow_enabled = false
	add_child(light)
	set_color(DEFAULT_COLOR)
	rod_bolts = [_bolt(0.020, 26.0), _bolt(0.075, 18.0), _bolt(0.11, 14.0)]
	line_bolts = [_bolt(0.05, 20.0)]

func _make_flare():
	flare = MeshInstance.new()
	var q = QuadMesh.new()
	q.size = Vector2(1, 1)
	flare.mesh = q
	var m = ShaderMaterial.new()
	var s = _shared_shader(FLARE_SHADER)
	m.shader = s
	m.render_priority = 5
	flare.material_override = m
	flare.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	flare.set_as_toplevel(true)
	add_child(flare)

func _make_sparks():
	sparks = CPUParticles.new()
	sparks.amount = 16
	sparks.lifetime = 0.55
	sparks.local_coords = false
	sparks.emission_shape = CPUParticles.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.06
	sparks.direction = Vector3(0, 1, 0)
	sparks.spread = 180.0
	sparks.initial_velocity = 1.1
	sparks.initial_velocity_random = 0.7
	sparks.gravity = Vector3(0, -2.5, 0)
	sparks.scale_amount = 0.05
	sparks.scale_amount_random = 0.6
	var q = QuadMesh.new()
	var m = SpatialMaterial.new()
	m.flags_unshaded = true
	m.flags_transparent = true
	m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	sparks.mesh = q
	var grad = Gradient.new()
	grad.colors = PoolColorArray([Color(1, 1, 1, 1), Color(0.3, 0.8, 1.0, 0.9), Color(0.1, 0.3, 1.0, 0.0)])
	grad.offsets = PoolRealArray([0.0, 0.4, 1.0])
	sparks.color_ramp = grad
	sparks.set_as_toplevel(true)
	add_child(sparks)

# Puts everything back the way the game made it. Called when the lightning is switched off or the node leaves the tree.
func detach():
	for n in hidden:
		if is_instance_valid(n): n.visible = true
	hidden = []
	_show_vanilla_line(true)

func _exit_tree():
	detach()

func _show_vanilla_line(on):
	if line != null and is_instance_valid(line):
		var pts = line.get_node_or_null("points")
		if pts: pts.visible = on

# ---------------------------------------------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------------------------------------------

# The rod's center line in world space, read from the (bent) bones every frame.
func _spine():
	var p = []
	for i in range(SPINE_BONES):
		p.append(skel.global_transform.xform(skel.get_bone_global_pose(i).origin))
	p.append(tip.global_transform.origin)
	return p

# Adds n points between each pair of points so the bolts have something to wiggle.
func _dense(pts, n):
	var out = []
	for k in range(pts.size() - 1):
		for j in range(n):
			out.append(pts[k].linear_interpolate(pts[k + 1], float(j) / n))
	out.append(pts[pts.size() - 1])
	return out

# Keeps a random sideways offset (two numbers) per point; every 1/speed seconds new random targets are picked and the
# offsets glide to them, which gives fast crackling that still looks continuous.
func _wobble(b, count, delta):
	while b["off"].size() < count:
		b["off"].append(Vector2.ZERO)
		b["tgt"].append(Vector2.ZERO)
	b["t"] -= delta
	if b["t"] <= 0.0:
		b["t"] = 1.0 / b["speed"] * rand_range(0.6, 1.4)
		for i in range(count):
			b["tgt"][i] = Vector2(rand_range(-1, 1), rand_range(-1, 1))
	var k = min(1.0, delta * b["speed"] * 2.5)
	for i in range(count):
		b["off"][i] = b["off"][i].linear_interpolate(b["tgt"][i], k)

# Moves each point sideways by the bolt's offsets, in the two directions perpendicular to the rod there. The wander is
# smallest at the handle and grows toward the tip.
func _shape(dense, b, boost):
	var out = []
	var n = dense.size()
	for i in range(n):
		var a = dense[max(i - 1, 0)]
		var c = dense[min(i + 1, n - 1)]
		var t = (c - a).normalized()
		var n1 = t.cross(Vector3.UP)
		if n1.length() < 0.05: n1 = t.cross(Vector3.RIGHT)
		n1 = n1.normalized()
		var n2 = t.cross(n1).normalized()
		var s = float(i) / (n - 1)
		var env = clamp(s * 5.0, 0.0, 1.0) * (0.55 + 0.45 * s)
		var o = b["off"][i] * (b["amp"] * env * boost)
		out.append(dense[i] + n1 * o.x + n2 * o.y)
	return out

# Draws one camera-facing ribbon through pts. The UV x goes 0..1 across the ribbon so the shaders can fade the edges;
# the vertex color carries the color, and its alpha carries the traveling brightness pulse.
func _ribbon(g, pts, width, col, pulse, clear = true):
	var cam = get_viewport().get_camera()
	var cp = cam.global_transform.origin if cam else Vector3(0, 0, 10)
	if clear: g.clear()
	g.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var n = pts.size()
	for i in range(n):
		var a = pts[max(i - 1, 0)]
		var c = pts[min(i + 1, n - 1)]
		var t = (c - a).normalized()
		var side = t.cross((cp - pts[i]).normalized())
		if side.length() < 0.001: side = Vector3.RIGHT
		var s = float(i) / (n - 1)
		var taper = 0.75 + 0.25 * sin(s * 3.14159)
		side = side.normalized() * width * 0.5 * taper
		var cc = col
		cc.a = clamp(col.a * (0.7 + 0.3 * sin(s * 16.0 - time * 22.0)) * pulse, 0.0, 1.0)
		g.set_color(cc)
		g.set_uv(Vector2(0, 0))
		g.add_vertex(pts[i] - side)
		g.set_color(cc)
		g.set_uv(Vector2(1, 0))
		g.add_vertex(pts[i] + side)
	g.end()

# A short jagged branch that jumps off the rod for a moment. Stored as offsets from a spine point so it follows the rod.
func _new_fork(spine):
	var i = int(rand_range(spine.size() * 0.25, spine.size() - 2))
	var d = Vector3(rand_range(-1, 1), rand_range(-0.3, 1), rand_range(-1, 1)).normalized()
	var rel = [Vector3.ZERO]
	var cur = Vector3.ZERO
	for k in range(int(rand_range(4, 7))):
		d = (d + Vector3(rand_range(-0.7, 0.7), rand_range(-0.7, 0.7), rand_range(-0.7, 0.7))).normalized()
		cur += d * rand_range(0.06, 0.13)
		rel.append(cur)
	forks.append({"i": i, "rel": rel, "life": rand_range(0.06, 0.16)})

func _fork_points(f, spine):
	var base = spine[min(f["i"], spine.size() - 1)]
	var pts = []
	for r in f["rel"]:
		pts.append(base + r)
	return pts

# ---------------------------------------------------------------------------------------------------------------
# Every frame
# ---------------------------------------------------------------------------------------------------------------

func _process(delta):
	if skel == null or tip == null or not is_instance_valid(skel) or not is_instance_valid(tip):
		return
	time += delta
	next_surge -= delta
	if next_surge <= 0.0:
		next_surge = rand_range(1.0, 2.8)
		surge = 1.0
	surge = max(0.0, surge - delta * 7.0)
	crack_t = max(0.0, crack_t - delta)
	surge = max(surge, crack_t / 0.4)
	var boost = 1.0 + surge * 0.8 + crack_t * 2.5                   # arcs reach further during a surge, much further in a crack
	var flick = 0.85 + 0.15 * sin(time * 47.0) * sin(time * 13.0) + surge * 0.5

	var dense = _dense(_spine(), SUBDIVIDE)
	for b in rod_bolts: _wobble(b, dense.size(), delta)
	var core_pts = _shape(dense, rod_bolts[0], boost)
	_ribbon(g_outline, core_pts, 0.115, pal["outline"], 1.0)
	_ribbon(g_glow, core_pts, 0.34, pal["glow"], flick)
	_ribbon(g_arc, _shape(dense, rod_bolts[1], boost), 0.05, pal["arc"], flick)
	_ribbon(g_arc2, _shape(dense, rod_bolts[2], boost), 0.04, pal["arc"], flick * 0.9)
	_ribbon(g_core, core_pts, 0.055, pal["core"], 1.0)

	if surge > 0.6 and forks.size() < (MAX_FORKS if crack_t <= 0.0 else MAX_FORKS * 3) and randf() < (0.6 if crack_t <= 0.0 else 0.95):
		_new_fork(dense)
	var keep = []
	for f in forks:
		f["life"] -= delta
		if f["life"] > 0.0: keep.append(f)
	forks = keep
	g_fork.clear()
	for f in forks:
		_ribbon(g_fork, _fork_points(f, dense), 0.035, pal["core"], 1.0, false)

	var tip_pos = dense[dense.size() - 1]
	flare.global_transform = Transform(Basis().scaled(Vector3.ONE * (0.55 + 0.35 * flick + surge * 0.5)), tip_pos)
	flare.material_override.set_shader_param("power", (0.9 + surge) * BRIGHTNESS + crack_t * 2.0)
	light.global_transform.origin = tip_pos
	light.light_energy = (0.6 * flick + surge * 0.8) * BRIGHTNESS + crack_t * 2.5
	sparks.global_transform.origin = tip_pos
	sparks.emitting = true
	sparks.amount = 16 if surge < 0.3 else 28

	_reel_effect(delta, flick)
	_draw_line(delta, boost, flick)

# The fishing line: the game keeps its eight rope pieces in place; we read where they are and draw lightning through
# the same points instead (the last point is the rod tip, where the game ties the line).
func _draw_line(delta, boost, flick):
	var on = line != null and is_instance_valid(line) and line.active
	var pts_node = line.get_node_or_null("points") if on else null
	if not on or pts_node == null or pts_node.get_child_count() < 2:
		l_outline.clear()
		l_glow.clear()
		l_core.clear()
		_show_vanilla_line(true)
		return
	var pts = []
	for seg in pts_node.get_children():
		pts.append(seg.global_transform.origin)
	pts.append(line.end_anchor)
	_show_vanilla_line(false)
	var dense = _dense(pts, LINE_SUBDIVIDE)
	for b in line_bolts: _wobble(b, dense.size(), delta)
	var a = _shape(dense, line_bolts[0], boost)
	_ribbon(l_outline, a, 0.075, pal["outline"], 1.0)
	_ribbon(l_glow, a, 0.2, pal["glow"], flick)
	_ribbon(l_core, a, 0.035, pal["core"], 1.0)

# ---------------------------------------------------------------------------------------------------------------
# The reel
# ---------------------------------------------------------------------------------------------------------------

const RING_POINTS = 14
const RING_RADIUS = 1.5         # rod mesh units around the reel axle (the reel itself has a radius of about 1.15); 1 unit = 0.042 m

# Finds ItemForge's reel (it is made a moment after the rod appears) and gives its glowing parts the lightning color,
# then draws a thin crackling ring of lightning around the reel's axle.
func _reel_effect(delta, flick):
	if reel_mount != null and is_instance_valid(reel_mount) and not reel_mount.has_meta("magicrods_crank_flipped"):
		load("res://mods/MagicRods/reel_side.gd").flip(reel_mount)      # the crank on the other side of the reel
	if reel_mount == null or not is_instance_valid(reel_mount):
		reel_mount = null
		var main = rod.get_node_or_null("fishing_rod_main")
		if main != null:
			reel_mount = main.get_node_or_null("ItemForgeReel")
		reel_tint = null
		if reel_mount == null:
			r_glow.clear()
			r_core.clear()
			return
	var col = pal["light"]
	if reel_tint == null or reel_tint != col:
		reel_tint = col
		_tint(reel_mount, col)
	# the ring lies in the plane across the axle (mount x), centered on the reel (mount z = -2.1)
	reel_t -= delta
	if reel_pts.size() != RING_POINTS or reel_t <= 0.0:
		reel_t = rand_range(0.03, 0.09)
		reel_pts = []
		for i in range(RING_POINTS):
			reel_pts.append(Vector2(rand_range(-1, 1), rand_range(-1, 1)))
	var pts = []
	for i in range(RING_POINTS + 1):
		var a = TAU * float(i % RING_POINTS) / RING_POINTS
		var j = reel_pts[i % RING_POINTS]
		var r = RING_RADIUS * (1.0 + 0.22 * j.x)
		var local = Vector3(0.0 + 0.5 * j.y, sin(a) * r, -2.1 + cos(a) * r)
		pts.append(reel_mount.global_transform.xform(local))
	_ribbon(r_glow, pts, 0.07, pal["glow"], flick)
	_ribbon(r_core, pts, 0.014, pal["core"], 1.0)

# Every glowing material under the reel (the knob, the plates) and its light take the color.
func _tint(n, col):
	if n is MeshInstance and n.material_override is SpatialMaterial and n.material_override.emission_enabled:
		n.material_override.albedo_color = col
		n.material_override.emission = col
	if n is OmniLight:
		n.light_color = col
	for c in n.get_children():
		_tint(c, col)
