extends Spatial

# The Fire Rod's dragon wings: two fiery wings on a player's back (any player: yours, or another player whose wing state
# arrived as a message). Made from code, no model files.
#
#  - Each wing is a bat-like membrane: an arm (shoulder, elbow, wrist) along the front edge and four long fingers spreading
#    from the wrist, with the skin between the fingers pulled in (scalloped). The outline is a 2D polygon (u = out along the
#    span, v = forward), cut into triangles by Geometry.triangulate_polygon and laid flat in the bone's x-z plane.
#  - The skin has a fire shader: dark crimson at the body, the rod's color farther out, hot yellow streaks that flow out
#    toward the tips, partly see-through. The finger bones are thin dark struts with glowing ember edges.
#  - The wing roots ride on the player's "torso" bone (a BoneAttachment), so they stay on the back in any pose, and scale
#    with the player's size. Their angle comes from the player's facing instead (this node is top-level): the wings stay
#    level whether the body is upright (flying up) or lying flat like a belly slide (gliding).
#  - mode 0 = folded away (shrinks to nothing), 1 = flying (strong flaps), 2 = gliding (spread, a gentle sway).
#  - Flames pour off the trailing edges (CPUParticles in world space, born on points laid along the edge every frame, so they
#    stream behind you as you fly), and a burst of
#    fire comes out when the wings sprout.

const FIRE = preload("res://mods/MagicRods/fire_fx.gd")
const ROOT = Vector3(0.07, 0.30, -0.17)     # torso bone space: a little up the back, behind the body (the body faces +z)
const FLAP_HZ = 3.0
const FLAP_ANGLE = 0.8                      # radians up and down from the middle while flying
const GROW = 4.5                            # sprouting speed (1 / seconds)
const FOLD = 3.5

# the outline of a right wing (u out, v forward), meters at player size 1
const SHOULDER = Vector2(0.0, 0.0)
const ELBOW = Vector2(0.34, 0.16)
const WRIST = Vector2(0.62, 0.26)
const FINGERS = [Vector2(1.18, 0.42), Vector2(1.12, -0.02), Vector2(0.92, -0.38), Vector2(0.55, -0.55)]
const TAIL = Vector2(0.06, -0.36)           # where the skin meets the body at the back
const SCALLOP = 0.28                        # how far the skin between two fingers is pulled in toward the wrist
const SIZE = 1.7                            # the outline above is multiplied by this (big wings: the head is big too)

const MEMBRANE_SHADER = "shader_type spatial;\nrender_mode blend_mix, cull_disabled, depth_draw_alpha_prepass;\nuniform vec4 tint : hint_color = vec4(1.0, 0.42, 0.06, 1.0);\nuniform float heat = 1.0;\nfloat hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }\nfloat noise(vec2 p) {\n\tvec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);\n\treturn mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);\n}\nfloat fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.07; a *= 0.5; } return v; }\nvoid fragment() {\n\tfloat u = UV.x;\n\tvec2 q = vec2(UV.x * 6.0 - TIME * 1.4, UV.y * 6.0);\n\tfloat n = fbm(q + vec2(fbm(q * 0.6 + TIME * 0.3) * 1.8, 0.0));\n\tvec3 deep = mix(tint.rgb, vec3(0.35, 0.0, 0.02), 0.75);\n\tvec3 hot = mix(tint.rgb, vec3(1.0, 0.92, 0.45), 0.7);\n\tvec3 col = mix(deep, tint.rgb, smoothstep(0.25, 0.95, u * 0.9 + n * 0.45));\n\tcol = mix(col, hot, smoothstep(0.62, 0.85, n) * (0.3 + 0.7 * u));\n\tALBEDO = col * 0.4;\n\tROUGHNESS = 0.7;\n\tEMISSION = col * heat * (0.25 + 1.3 * n) * (0.35 + 0.65 * u);\n\tALPHA = clamp(0.78 + 0.2 * n, 0.0, 0.97);\n}\n"

var mode = 0
var color = FIRE.DEFAULT_COLOR
var open = 0.0                 # 0 folded .. 1 spread
var phase = 0.0
var time = 0.0
var flap = 0.0
var pivots = []                # [right, left] Spatials at the wing roots
var skin_mat = null
var strut_mat = null
var trails = []                # one flame emitter per wing
var bursts = []
var edges = []                 # per wing: the trailing edge points (local to the pivot), for the flames
var holder = null              # the BoneAttachment we made (freed with us)
var player = null

# Hangs a new pair of wings on a player's torso bone. Returns the wings (or null without a body skeleton).
static func grow_on(player):
	var skel = player.get_node_or_null("body/player_body/Armature/Skeleton")
	if skel == null or skel.find_bone("torso") < 0:
		return null
	var att = BoneAttachment.new()
	att.name = "MagicRodsWings"
	att.bone_name = "torso"
	skel.add_child(att)
	var w = load("res://mods/MagicRods/wings.gd").new()
	w.holder = att
	w.player = player
	att.add_child(w)
	return w

func remove():
	if holder != null and is_instance_valid(holder):
		holder.queue_free()
	elif is_instance_valid(self):
		queue_free()

func _ready():
	set_as_toplevel(true)
	skin_mat = ShaderMaterial.new()
	skin_mat.shader = FIRE.shared_shader(MEMBRANE_SHADER)
	strut_mat = SpatialMaterial.new()
	strut_mat.albedo_color = Color(0.08, 0.03, 0.02)
	strut_mat.roughness = 0.8
	strut_mat.emission_enabled = true
	for sgn in [1.0, -1.0]:
		var pivot = Spatial.new()
		pivot.name = "WingR" if sgn > 0 else "WingL"
		pivot.translation = Vector3(ROOT.x * sgn, ROOT.y, ROOT.z)
		add_child(pivot)
		var skin = MeshInstance.new()
		skin.mesh = _skin_mesh(sgn)
		skin.material_override = skin_mat
		skin.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(skin)
		var struts = MeshInstance.new()
		struts.mesh = _strut_mesh(sgn)
		struts.material_override = strut_mat
		struts.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(struts)
		pivots.append(pivot)
		edges.append(_trailing_edge(sgn))
		trails.append(_flames(110, 0.5, 0.06, false))
		bursts.append(_flames(30, 0.7, 0.16, true))
	set_color(color)
	_pose()

var painted = false
func set_color(c):
	if painted and c == color:
		return
	painted = skin_mat != null
	color = c
	if skin_mat: skin_mat.set_shader_param("tint", c)
	if strut_mat: strut_mat.emission = c.linear_interpolate(Color(0.5, 0.02, 0.0), 0.5) * 0.6
	var ramp = FIRE.fire_ramp(c)
	for e in trails + bursts:
		e.color_ramp = ramp

func set_mode(m):
	m = int(clamp(m, 0, 2))
	if m == mode:
		return
	if mode == 0 and m > 0:
		for b in bursts:
			b.restart()
			b.emitting = true
	if m == 1 and mode != 1:
		phase = 0.0
	mode = m

# ------------------------------------------------------------------------------------------------------------------
# Building the wings
# ------------------------------------------------------------------------------------------------------------------

func _outline():
	var pts = [SHOULDER, ELBOW, WRIST]
	for i in range(FINGERS.size()):
		pts.append(FINGERS[i])
		var nxt = FINGERS[i + 1] if i + 1 < FINGERS.size() else TAIL
		var mid = (FINGERS[i] + nxt) * 0.5
		pts.append(mid.linear_interpolate(WRIST, SCALLOP))
	pts.append(TAIL)
	return pts

func _flat(v, sgn, y = 0.0):
	return Vector3(v.x * sgn, y, v.y) * SIZE

func _skin_mesh(sgn):
	var pts = _outline()
	var poly = PoolVector2Array(pts)
	var tris = Geometry.triangulate_polygon(poly)
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var span = FINGERS[0].x
	for idx in tris:
		var v = pts[idx]
		st.add_normal(Vector3.UP)
		st.add_uv(Vector2(v.x / span, (v.y + 0.6) / 1.1))
		st.add_vertex(_flat(v, sgn))
	return st.commit()

# Thin crossed ribbons along the arm and the fingers (seen from any side).
func _strut_mesh(sgn):
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lines = [[SHOULDER, ELBOW, 0.045], [ELBOW, WRIST, 0.04]]
	for f in FINGERS:
		lines.append([WRIST, f, 0.022])
	lines.append([WRIST, FINGERS[0] + (FINGERS[0] - WRIST) * 0.12, 0.012])    # a claw past the first finger
	for l in lines:
		var a = _flat(l[0], sgn)
		var b = _flat(l[1], sgn)
		var w = l[2] * SIZE
		var d = (b - a).normalized()
		var side = d.cross(Vector3.UP).normalized() * w * 0.5
		var up = Vector3.UP * w * 0.5
		for off in [side, up]:
			_quad(st, a - off, a + off, b + off * 0.4, b - off * 0.4)
	return st.commit()

func _quad(st, a, b, c, d):
	for v in [a, b, c, a, c, d]:
		st.add_normal(Vector3.UP)
		st.add_vertex(v)

func _trailing_edge(sgn):
	var pts = _outline()
	var out = []
	for i in range(3, pts.size()):                 # from the first finger tip round to the body: the trailing edge
		out.append(_flat(pts[i], sgn))
	return out

func _flames(amount, life, size, one_shot):
	var e = CPUParticles.new()
	e.amount = amount
	e.lifetime = life
	e.lifetime_randomness = 0.4
	e.local_coords = false
	e.one_shot = one_shot
	e.explosiveness = 0.85 if one_shot else 0.0
	e.emitting = false
	if one_shot:
		e.emission_shape = CPUParticles.EMISSION_SHAPE_SPHERE
		e.emission_sphere_radius = 0.25
	else:
		e.emission_shape = CPUParticles.EMISSION_SHAPE_POINTS          # laid along the trailing edge every frame
		e.emission_points = PoolVector3Array([Vector3.ZERO])
	e.direction = Vector3(0, 1, 0)
	e.spread = 180.0 if one_shot else 25.0
	e.initial_velocity = 1.4 if one_shot else 0.3
	e.initial_velocity_random = 0.6
	e.gravity = Vector3(0, 1.8, 0)
	e.damping = 1.5 if one_shot else 0.3
	e.scale_amount = size
	e.scale_amount_random = 0.5
	e.scale_amount_curve = FIRE.shrink_curve()
	e.mesh = FIRE.flame_mesh()
	e.set_as_toplevel(true)
	add_child(e)
	return e

# ------------------------------------------------------------------------------------------------------------------
# Every frame
# ------------------------------------------------------------------------------------------------------------------

func _process(delta):
	time += delta
	_follow()
	if mode > 0:
		open = min(1.0, open + delta * GROW)
	else:
		open = max(0.0, open - delta * FOLD)
	if mode == 1:
		phase += delta * TAU * FLAP_HZ
		flap = FLAP_ANGLE * sin(phase)
	else:
		flap = lerp(flap, 0.07 * sin(time * 1.6), min(1.0, delta * 6.0))
	_pose()
	# flames off the trailing edges while the wings are out (a new spot each frame)
	for i in range(pivots.size()):
		var e = trails[i]
		e.emitting = open > 0.6
		if e.emitting:
			var edge = edges[i]
			var gt = pivots[i].global_transform
			var start = gt.origin
			e.global_transform = Transform(Basis(), start)
			var pts = PoolVector3Array()
			for k in range(edge.size() - 1):
				for j in range(2):
					pts.append(gt.xform(edge[k].linear_interpolate(edge[k + 1], (j + randf()) / 2.0)) - start)
			e.emission_points = pts
		bursts[i].global_transform = Transform(Basis(), pivots[i].global_transform.xform(Vector3(0.5 * SIZE * (1 if i == 0 else -1), 0, 0)))

# Position from the torso bone, angle from the player's facing (+z = forward, like the bone; level with the ground).
func _follow():
	if holder == null or not is_instance_valid(holder) or not holder.is_inside_tree():
		return
	var bone = holder.global_transform
	var ref = Basis(Vector3.UP, PI)
	var s = 1.0
	if player != null and is_instance_valid(player):
		ref = Basis(Vector3.UP, player.global_transform.basis.get_euler().y + PI)
		s = player.global_transform.basis.y.length()
	global_transform = Transform(ref.scaled(Vector3.ONE * s), bone.origin)
	var inv = global_transform.affine_inverse()
	for i in range(pivots.size()):
		var sgn = 1.0 if i == 0 else -1.0
		pivots[i].translation = inv.xform(bone.xform(Vector3(ROOT.x * sgn, ROOT.y, ROOT.z)))

func _pose():
	var s = open * open * (3.0 - 2.0 * open)          # smoothstep
	var shown = s > 0.01
	for i in range(pivots.size()):
		var sgn = 1.0 if i == 0 else -1.0
		var pivot = pivots[i]
		pivot.visible = shown
		if not shown:
			continue
		var fold = 1.0 - s
		var raise = 0.22 + flap + fold * 0.9            # dihedral, the flap, and swept up while folding away
		var sweep = 0.18 + fold * 1.1                     # swept back (more while folding)
		var pitch = -0.12                                 # front edge a little higher than the back
		var b = Basis(Vector3(0, 0, 1), sgn * raise) * Basis(Vector3(0, 1, 0), sgn * sweep) * Basis(Vector3(1, 0, 0), pitch)
		pivot.transform.basis = b.scaled(Vector3.ONE * max(s, 0.02))
