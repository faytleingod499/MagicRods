extends Spatial

# The Fire Rod's dragon wings: two fiery wings on a player's back (any player: yours, or another player whose wing state
# arrived as a message). Made from code, no model files.
#
#  - Each wing is a bat-like membrane: an arm (shoulder, elbow, wrist) along the front edge and four long fingers spreading
#    from the wrist, with the skin between the fingers pulled in (scalloped). The outline is a 2D polygon (u = out along the
#    span, v = forward), cut into triangles by Geometry.triangulate_polygon and laid flat in the bone's x-z plane.
#  - The skin wears the Fire Rod's own molten shader (fire_fx.gd FIRE_SHADER, drawn on both sides): shifting bands of deep
#    red, the rod's color and hot yellow flowing out along the span. The finger bones are thin dark struts with ember edges.
#  - The wing roots ride on the player's "torso" bone (a BoneAttachment), so they stay on the back in any pose, and scale
#    with the player's size. Their angle comes from the player's facing instead (this node is top-level): the wings stay
#    level whether the body is upright (flying up) or lying flat like a belly slide (gliding).
#  - mode 0 = folded away (shrinks to nothing), 1 = flying (strong flaps), 2 = gliding (spread, a gentle sway).
#  - While gliding, each wing tip leaves a line of fire behind it (not while flying up: the flapping makes it zigzag): the last TRAIL_TIME seconds of the tip's path, drawn as the same
#    burning strip as the rod's flames (fire_fx.gd draw_strip). A burst of fire comes out when the wings sprout.

const FIRE = preload("res://mods/MagicRods/fire_fx.gd")
const ROOT = Vector3(0.07, 0.30, -0.17)     # torso bone space: a little up the back, behind the body (the body faces +z)
const FLAP_HZ = 1.0                         # one slow, big stroke a second, like a large dragon (3.1.11; was 3)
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

const TRAIL_TIME = 0.4                      # seconds of flight path the tip fire trails behind
const TRAIL_MAX = 3.0                       # meters at most (at player size 1)
const TRAIL_FLAME = 0.22                    # meters tall at player size 1
const TRAIL_STEP = 0.03                     # meters the tip must move before a new trail point

var mode = 0
var color = FIRE.DEFAULT_COLOR
var open = 0.0                 # 0 folded .. 1 spread
var phase = 0.0
var time = 0.0
var flap = 0.0
var pivots = []                # [right, left] Spatials at the wing roots
var skin_mat = null
var strut_mat = null
var trails = []                # one burning strip (ImmediateGeometry) per wing tip
var paths = []                 # per tip: [[position, time], ...] oldest first
var bursts = []
var holder = null              # the BoneAttachment we made (freed with us)
var player = null
var flap_sounds = []           # sound ids (main.gd); one is played at random on every downstroke while flying up
var beats = 0                  # downstrokes so far in this flight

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
	# both sides drawn, almost no lit color, no shine and no bright rim: on a big flat wing seen at a slant those washed the
	# fire out to pale yellow
	skin_mat.shader = FIRE.shared_shader(FIRE.FIRE_SHADER.replace("cull_back", "cull_disabled").replace("ALBEDO = col * 0.35;", "ALBEDO = col * 0.06;\n\tSPECULAR = 0.0;").replace(" + hot * fres * 0.8;", ";"))
	skin_mat.set_shader_param("glow", 1.1)            # a big surface: less glow than the thin rod, or it washes out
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
		var ig = ImmediateGeometry.new()
		ig.material_override = FIRE.strip_material(31.0 if sgn > 0 else 47.0)
		ig.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
		ig.set_as_toplevel(true)
		add_child(ig)
		ig.global_transform = Transform()
		trails.append(ig)
		paths.append([])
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
	for ig in trails:
		ig.material_override.set_shader_param("tint", c)
	if strut_mat: strut_mat.emission = c.linear_interpolate(Color(0.5, 0.02, 0.0), 0.5) * 0.6
	var ramp = FIRE.fire_ramp(c)
	for e in bursts:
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
		beats = 0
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
		st.add_uv(Vector2((v.y + 0.6) / 1.1, v.x / span))       # the molten bands flow along UV.y: out along the span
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
		# a fiery wing beat at the top of each stroke, as the wings start to come down
		var b = int(floor((phase - PI * 0.5) / TAU)) + 1
		if b > beats:
			beats = b
			_beat_sound()
	else:
		flap = lerp(flap, 0.07 * sin(time * 1.6), min(1.0, delta * 6.0))
	_pose()
	# a line of fire trailing from each wing tip
	var cam = get_viewport().get_camera() if get_viewport() != null else null
	var size = global_transform.basis.y.length()
	for i in range(pivots.size()):
		var path = paths[i]
		var tip = pivots[i].global_transform.xform(_flat(FINGERS[0], 1.0 if i == 0 else -1.0))
		if mode == 2 and open > 0.6:
			if path.empty() or path[path.size() - 1][0].distance_to(tip) > TRAIL_STEP * size:
				path.append([tip, time])
			else:
				path[path.size() - 1] = [tip, path[path.size() - 1][1]]
		while not path.empty() and (time - path[0][1] > TRAIL_TIME or open <= 0.6 or mode != 2):
			path.pop_front()
		var length = 0.0
		for k in range(path.size() - 1, 0, -1):
			length += path[k][0].distance_to(path[k - 1][0])
			if length > TRAIL_MAX * size:
				for _j in range(k - 1):
					path.pop_front()
				break
		# the trail lies level with the tip, straight behind it (as you sink, the real path behind you is higher up)
		var pts = []
		for e in path:
			pts.append(Vector3(e[0].x, tip.y, e[0].z))
		var cam_pos = cam.global_transform.origin if cam != null else global_transform.origin + Vector3(0, 2, 4)
		FIRE.draw_strip(trails[i], pts, TRAIL_FLAME * size, cam_pos, 0.08 * size)
		bursts[i].global_transform = Transform(Basis(), pivots[i].global_transform.xform(Vector3(0.5 * SIZE * (1 if i == 0 else -1), 0, 0)))

func _beat_sound():
	if flap_sounds.empty() or player == null or not is_instance_valid(player) or not player.has_method("_play_sfx"):
		return
	if player.get_node_or_null("sound_manager") == null:
		return
	player._play_sfx(flap_sounds[randi() % flap_sounds.size()], global_transform.origin)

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
