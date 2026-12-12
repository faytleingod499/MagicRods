extends Spatial

# Ice Rod: the effect itself (one instance per rod that is shown). Same job as lightning_fx.gd, a different look.
#
# TEACHING NOTES
#  1. The rod keeps its own shape and bones (so it bends and moves exactly like the game's rod). We only give its mesh a
#     see-through "ice" material (material_override on the skinned "Cylinder" mesh): pale blue, clear in the middle, bright
#     and frosty at the edges (a fresnel rim) with a few glints. Removing the override gives the plain rod back.
#  2. The fog is a CPUParticles node. Its particles live in world space (local_coords = false), so the cloud stays where
#     it was made while the rod moves on, and falls down because cold air sinks. Every frame we move the emitter to a
#     random spot along the bent rod, so the fog pours off the whole rod, a little more at the tip. The puff sprite is a
#     soft round blob drawn in code (no image files).
#  3. The fishing line gets the same ice material while it is out (the game's rope pieces, one material_override each).
#  4. The reel is ItemForge's (see main.gd); this script gives its glowing parts the ice color every frame it changes.
#  5. Casting (crack()) blows out one big puff of fog from the tip.
#
# Use: var fx = load("res://mods/MagicRods/ice_fx.gd").new(); rod.add_child(fx); fx.attach(rod, player.bobber_line)

const DEFAULT_COLOR = Color(0.62, 0.88, 1.0)       # a transparent ice blue
const SPINE_BONES = 4          # Bone.001 .. Bone.004; the hotspot is added as the last point
const FOG_PER_SECOND = 26.0

const ICE_SHADER = "shader_type spatial;\nrender_mode blend_mix, depth_draw_alpha_prepass, cull_back;\nuniform vec4 tint : hint_color = vec4(0.62, 0.88, 1.0, 1.0);\nuniform float clarity = 0.42;\nvoid fragment() {\n\tfloat fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.2);\n\tfloat g = fract(sin(dot(floor(vec2(UV.x * 24.0, UV.y * 160.0 + TIME * 0.6)), vec2(12.9898, 78.233))) * 43758.5453);\n\tfloat glint = step(0.985, g);\n\tALBEDO = mix(tint.rgb, vec3(1.0), 0.25 + 0.5 * fres);\n\tALPHA = clamp(clarity + 0.5 * fres + 0.5 * glint, 0.0, 0.95);\n\tROUGHNESS = 0.08;\n\tSPECULAR = 0.9;\n\tEMISSION = tint.rgb * (0.10 + 0.35 * fres) + vec3(glint) * 0.9;\n}\n"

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
var fog = null
var puff = null
var light = null
var reel_mount = null
var reel_tint = null
var emit_left = 0.0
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
	# the vanilla rod's own sparkle particles (some rods have them) would fight the fog
	for c in rod.get_children():
		if c is Particles and c.visible:
			c.visible = false
			hidden.append(c)

func _ready():
	rod_mat = _ice_material(0.42, 0)
	line_mat = _ice_material(0.7, 0)
	_make_fog()
	light = OmniLight.new()
	light.omni_range = 3.0
	light.light_energy = 0.35
	light.shadow_enabled = false
	add_child(light)
	set_color(color)
	if cyl != null and is_instance_valid(cyl):
		cyl.material_override = rod_mat

func set_color(c):
	color = c
	if rod_mat: rod_mat.set_shader_param("tint", c)
	if line_mat: line_mat.set_shader_param("tint", c)
	if light: light.light_color = c
	if fog: fog.color = Color(c.r * 0.5 + 0.5, c.g * 0.5 + 0.5, c.b * 0.5 + 0.5, 1.0)
	if puff: puff.color = fog.color if fog else Color(1, 1, 1, 1)

# The cast: one big puff of fog from the tip.
func crack():
	if puff != null:
		puff.restart()
		puff.emitting = true

# One Shader resource for the whole session (every new Shader resource is compiled by the graphics driver the first time it
# is drawn, which can stall the game for a moment; see lightning_fx.gd).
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

func _ice_material(clarity, priority):
	var m = ShaderMaterial.new()
	m.shader = _shared_shader(ICE_SHADER)
	m.set_shader_param("clarity", clarity)
	m.render_priority = priority
	m.set_meta("magicrods_ice", true)
	return m

# A soft round blob (white, alpha falling off from the middle), made once per session and shared.
func _blob_texture():
	var key = "magicrods_fog_blob"
	if Engine.has_meta(key):
		var t = Engine.get_meta(key)
		if t != null and is_instance_valid(t):
			return t
	var size = 48
	var img = Image.new()
	img.create(size, size, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in range(size):
		for x in range(size):
			var d = Vector2(x + 0.5 - size * 0.5, y + 0.5 - size * 0.5).length() / (size * 0.5)
			var a = clamp(1.0 - d, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)                  # smoothstep: no hard edge
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.unlock()
	var tex = ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER)
	Engine.set_meta(key, tex)
	return tex

func _fog_mesh():
	var q = QuadMesh.new()
	var m = SpatialMaterial.new()
	m.flags_unshaded = true
	m.flags_transparent = true
	m.flags_do_not_receive_shadows = true
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_PARTICLES
	m.params_use_alpha_scissor = false
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _blob_texture()
	q.material = m
	return q

func _grow_curve(a, b):
	var c = Curve.new()
	c.add_point(Vector2(0.0, a))
	c.add_point(Vector2(1.0, b))
	return c

func _fade_ramp(peak, rise = 0.18):
	var grad = Gradient.new()
	grad.colors = PoolColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, peak), Color(1, 1, 1, peak * 0.5), Color(1, 1, 1, 0)])
	grad.offsets = PoolRealArray([0.0, rise, 0.65, 1.0])
	return grad

func _make_fog():
	# the steady fog: small, slow, sinking soft clouds that grow and fade
	fog = CPUParticles.new()
	fog.amount = 60
	fog.lifetime = 1.9
	fog.local_coords = false
	fog.emitting = true
	fog.emission_shape = CPUParticles.EMISSION_SHAPE_SPHERE
	fog.emission_sphere_radius = 0.015
	fog.direction = Vector3(0, -1, 0)
	fog.spread = 12.0
	fog.initial_velocity = 0.05
	fog.initial_velocity_random = 0.5
	fog.gravity = Vector3(0, -0.9, 0)
	fog.damping = 0.0
	fog.angle = 360.0
	fog.angle_random = 1.0
	fog.scale_amount = 0.05
	fog.scale_amount_random = 0.4
	fog.scale_amount_curve = _grow_curve(0.6, 1.5)
	# faint while it is still next to the rod, thickest once it has fallen clear of it
	fog.color_ramp = _fade_ramp(0.3, 0.35)
	fog.mesh = _fog_mesh()
	fog.set_as_toplevel(true)
	add_child(fog)
	# the cast: a bigger one-shot puff
	puff = CPUParticles.new()
	puff.amount = 28
	puff.lifetime = 1.6
	puff.one_shot = true
	puff.emitting = false
	puff.explosiveness = 0.9
	puff.local_coords = false
	puff.emission_shape = CPUParticles.EMISSION_SHAPE_SPHERE
	puff.emission_sphere_radius = 0.06
	puff.direction = Vector3(0, 0.3, 0)
	puff.spread = 180.0
	puff.initial_velocity = 0.9
	puff.initial_velocity_random = 0.6
	puff.gravity = Vector3(0, -0.5, 0)
	puff.damping = 1.6
	puff.angle = 360.0
	puff.angle_random = 1.0
	puff.scale_amount = 0.1
	puff.scale_amount_random = 0.5
	puff.scale_amount_curve = _grow_curve(0.5, 2.4)
	puff.color_ramp = _fade_ramp(0.35)
	puff.mesh = _fog_mesh()
	puff.set_as_toplevel(true)
	add_child(puff)

# Puts everything back the way the game made it. Called when the effect is switched off or the node leaves the tree.
func detach():
	for n in hidden:
		if is_instance_valid(n): n.visible = true
	hidden = []
	if cyl != null and is_instance_valid(cyl) and cyl.material_override != null and cyl.material_override.has_meta("magicrods_ice"):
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

# A point a fraction f (0..1) of the way along the bent rod.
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
	# the fog: carry the emitter to a new spot on the rod each frame (more often near the tip), so the fog pours off all of it and falls straight down (not around it)
	var f = pow(randf(), 0.7)
	fog.global_transform = Transform(Basis(), _along(spine, f) + Vector3(0, -0.03, 0))
	puff.global_transform = Transform(Basis(), spine[spine.size() - 1])
	light.global_transform = Transform(Basis(), _along(spine, 0.7))
	_style_line(true)
	_reel_effect()

# The rope pieces of the fishing line wear the ice material while the line is out.
func _style_line(on):
	if line == null or not is_instance_valid(line):
		return
	var pts = line.get_node_or_null("points")
	if pts == null:
		return
	var want = on and line.active
	for seg in pts.get_children():
		if not (seg is GeometryInstance):
			continue
		if want:
			if seg.material_override != line_mat:
				seg.material_override = line_mat
		elif seg.material_override != null and seg.material_override.has_meta("magicrods_ice"):
			seg.material_override = null

# Finds ItemForge's reel (it is made a moment after the rod appears) and gives its glowing parts the ice color.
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
