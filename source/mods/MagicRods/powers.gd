extends Node

# MagicRods powers: what each rod does for you while you hold it.
#  Lightning Rod: 3x reel speed, 3x catch rate, +25% experience, 10x walk/run speed, 4x jump height.
#  Ice Rod: rain fish anywhere, 3x chance of rare fish, +25% experience, 2x jump height, an ice platform appears under you
#           at the top of every jump and whenever you step onto water (so you can walk across it). A platform melts 15
#           seconds after you leave it; the one you stand on, and the newest one until you have stood on it and left, wait.
#           Landing on a platform starts its 15 seconds over.
#  Caster's Rod: 2x reel speed, 2x catch rate, +50 rod power, you float half a meter above the ground and the water, a jump
#                in the air blinks you forward (3x a belly slide) instead of the belly slide, and a double right-click
#                shows a reticle: keep holding to aim, let go to open a portal there. The first is the rod's color, the
#                second its inverse; walking into one brings you out of the other. A third portal moves the first, and so on.
#  Fire Rod: jump and keep holding jump: fiery dragon wings sprout and you fly up (fast), upright. Let go and you glide
#             slowly down lying flat (the game's belly-slide pose), steering as you like; hold jump again to climb. A quick
#             double jump folds the wings and you fall. Also +25% experience and extra money worth half of each fish
#             you catch (paid when you catch it).
#
# How it hooks into the game without changing its scripts:
#  - Speeds, jump height and the fishing multipliers are the player's own variables (walk_speed, jump_height,
#    catch_drink_boost, catch_drink_reel, catch_drink_xp; the last three are what the game's catch drinks use). _scale
#    multiplies them while a rod is held and divides them back afterwards. If the game itself changes one (a drink starts or
#    ends) we take the new value as the base, so drinks and rods stack.
#  - Rod power: the game sets rod_damage from your upgrade level when you cast; we add 50 on top before the fish fight.
#  - Rain and rare fish: the Ice Rod swaps in modified loot tables (rain fish mixed into the lake and ocean tables at the
#    game's own rain share, rare fish weighted 3x) and puts the originals back when you put the rod away.
#  - No belly flop: with any of our rods held, the game's belly flop after a high fall is cancelled on landing.
#  - Movement: this node runs right after the player's own movement every physics frame (process_priority 50).
#  - Player size: the game scales the player node (player_scale, size mods); feet(p) and the hover lift scale with it.
#  - Hover: the player's collision capsule is moved down HOVER_HEIGHT while the Caster's Rod is held, so the body floats
#    above whatever you stand on (other players see it too, they get your position).
#  - Water: the game's drowning box (an Area in group "water") is not level with the water you see, and the water you see
#    is not the mesh either: its shader lifts every vertex (lakes: a noise texture x wave_amp, 0.35-1.0 m; ocean: Gerstner
#    waves, about +-0.3 m) and the waves move. Following the waves made the hover bounce and still let ice end up under
#    water in the game, so floors over water sit at water_top(): the highest the waves of that water ever reach (lakes:
#    the brightest texel of the noise x wave_amp; ocean: the sum of the Gerstner amplitudes). Fixed height: never under
#    water, never bouncing; at the low point of a wave there is a small gap under the ice.
#    The drowning check is switched off while we hold you up over water.
#  - Ice platforms and the hover floor are StaticBodies on collision layer 2: the player collides with it, but the game's
#    raycasts (casting, the "safe ground" check that sets where you respawn) do not see it.
#  - Other players: ice platforms, portals and blinks are sent as actor actions on your own player with names the game
#    does not know (_mr_ice, _mr_portal, _mr_blink). The game drops those; the listener below reads them first on every
#    player's game that has MagicRods. Players without the mod see nothing.

const WINGS = preload("res://mods/MagicRods/wings.gd")
const FLOE = preload("res://mods/MagicRods/ice_floe.gd")
const POWERS = {
	"lightning_rod": {"speed": 10.0, "jump": 4.0, "reel": 3.0, "catch": 3.0, "xp": 1.25},
	"ice_rod": {"jump": 2.0, "xp": 1.25, "rain": true, "rare": 3.0, "platform": true},
	"casters_rod": {"reel": 2.0, "catch": 2.0, "power": 50, "hover": true, "blink": true, "portals": true},
	"fire_rod": {"wings": true, "xp": 1.25, "money": 0.5},
}
const POWER_TABLE = [1, 3, 10, 20, 35, 50, 70, 90, 125]   # the game's rod_damage per rod power level (player.gd)
const FISH_TABLES = ["lake", "ocean", "deep", "prehistoric", "rain", "alien", "void"]
const RAIN_INTO = ["lake", "ocean"]
const RAIN_SHARE = 0.08            # in the rain the game turns 8% of catches into rain fish; the Ice Rod does the same anywhere
const FEET = 0.994                 # the player's origin is this far above its feet (capsule 0.1 radius, 1.788 height)
const FLOOR_LAYER = 2              # collision layer the player hits but the game's raycasts don't
const PLATFORM_LIFE = 15.0
const PLATFORM_FADE = 3.0          # the last seconds it melts away
const PLATFORM_SIZE = Vector3(1.6, 0.14, 1.6)
const WATER_PLATFORM_SIZE = Vector3(2.2, 0.14, 2.2)
const WATER_ICE_LIFT = 0.5        # ice on water goes this far above water_top: in the game the Caster's float (feet = crest + 0.5)
                                   # lands the feet right at the water in the big lake, so the visible water is about here
const WATER_REACH = 2.0           # meters above the water your feet may be for a water platform to appear
const PLATFORM_MIN_RISE = 0.6      # meters you must have risen for a platform (no platform from tiny hops)
const MAX_PLATFORMS = 40           # per player; the oldest melts first
const HOVER_HEIGHT = 0.5           # meters the Caster's Rod lifts you off the ground and the water
const TOUCH_EVERY = 2.0            # seconds between telling the others a platform of yours is still being held
const BLINK_DISTANCE = 17.0        # 3x a belly slide from a jump (5.7 m measured with the real player in the sandbox)
const PORTAL_RANGE = 60.0
const PORTAL_SIZE = Vector2(1.5, 2.1)
const PORTAL_REACH = 0.9           # how close to the middle of a portal you must be to go through
const PORTAL_LIFE = 30.0           # seconds a portal stays open when "Portals close after 30 s" is ticked (main.gd)
const PORTAL_REFRESH = 10.0        # seconds between re-sending your portals (for players who join later)
const AIM_MASK = 0x7FFFFFFF & ~FLOOR_LAYER & ~8     # everything but our floors and players (layer 8)
const BLOCK_MASK = 1 | 268435456                     # what stops a player (the player's own mask without our layer)
const MAX_MESSAGES = 60            # per player per 10 seconds; more is ignored
const DOUBLE_CLICK_MS = 350
const SPROUT_HOLD = 0.18           # seconds of holding jump in the air before the wings come out
const FLY_UP = 13.5                # m/s climbing while you hold jump
const FLY_SPEED = 3.0              # x your walk / run speed while flying
const GLIDE_SPEED = 4.4            # x your walk / run speed while gliding
const GLIDE_FALL = 2.0             # m/s sinking while gliding
const DOUBLE_TAP_MS = 320          # two jumps this close together fold the wings
const WINGS_REFRESH = 3.0          # seconds between re-sending your wing state while they are out

var main                           # main.gd, for colors and which rod a player holds
var me = null                      # the player we last adjusted
var scaled = {}                    # property -> [factor, value we wrote]
var loot_saved = {}                # loot table name -> the original (while the Ice Rod is held)
var water_detect_off = false
var hover_body = null
var was_rising = false
var rise_from = 0.0
var platform_done = false
var was_diving = false
var floe_shader = null              # one compiled shader for every cracked-ice slab
var platforms = {}                 # sender steam id -> [platform nodes], oldest first
var portals = {}                   # sender steam id -> [portal A or null, portal B or null]
var next_slot = 0                  # which of your two portals the next one replaces
var aiming = false
var reticle = null
var preview = null
var portal_shader = null
var exit_lock = null               # the portal you just came out of: no going back in until you have left it
var portal_cool = 0.0
var refresh = 0.0
var tidy = 0.0
var message_log = {}               # sender -> [times]
var listener = null
var shape_shifted = false          # the collision capsule is moved down (hover)
var shape_home = Vector3.ZERO
var next_id = 0                    # id of your next platform (other players get it, for "still held" messages)
var newest = null                  # your newest platform
var newest_touched = false         # you have stood on it
var standing_on = null             # your own platform under your feet right now
var touch_timer = 0.0
var last_rclick = 0
var aim_armed = false              # a double right-click happened; aiming until the button is let go
var noise_images = {}              # water noise texture -> its Image (locked), for water_height
var msg_player = null              # the player whose message is being handled (for sounds at their portals)
var color_dirty = false            # your portals changed color since you last told the others
var color_send = 0.0
var fly_mode = 0                   # 0 no wings, 1 flying up, 2 gliding
var air_hold = 0.0                 # seconds jump has been held while in the air
var need_release = false           # after the wings fold on a double jump: let go of jump before they can come out again
var last_tap = 0
var my_wings = null                # the wings on your own player
var wings = {}                     # sender steam id -> [wings, player]
var wings_send = 0.0
var test_jump = null               # tests: true/false stands in for "jump is held"
var test_tap = false               # tests: a jump press while gliding
var fish_seen = -1                 # PlayerData.fish_caught when we last looked (the Fire Rod's money bonus)
var known_refs = {}                # inventory refs we have seen (a new ref after a catch = the fish just caught)
var known_size = -1
var last_rod = ""                  # the rod held at the previous physics frame
var glide_vec = Vector3.ZERO       # your speed over the ground while gliding (carried by the game's dive_vec)

# Reads our actions out of the game's queue before the players' own code throws them away (it runs before the actors).
class MessageReader extends Node:
	var powers
	func _ready():
		process_priority = -45
	func _physics_process(_delta):
		powers._read_messages()

func _ready():
	process_priority = 50
	listener = MessageReader.new()
	listener.name = "MagicRodsListener"
	listener.powers = self
	add_child(listener)
	_build_reticle()

func _exit_tree():
	_restore_loot()
	if me != null and is_instance_valid(me):
		for prop in scaled.keys():
			_scale(me, prop, 1.0)
		if water_detect_off and me.has_node("water_detect"):
			me.get_node("water_detect").set_deferred("monitoring", true)
		_shift_shape(me, false)
	for list in platforms.values():
		for n in list:
			if is_instance_valid(n): n.queue_free()
	for pair in portals.values():
		for n in pair:
			if n != null and is_instance_valid(n): n.queue_free()
	for pair in wings.values():
		if is_instance_valid(pair[0]): pair[0].remove()
	if my_wings != null and is_instance_valid(my_wings): my_wings.remove()
	if hover_body != null and is_instance_valid(hover_body): hover_body.queue_free()
	if preview != null and is_instance_valid(preview): preview.queue_free()
	portal_shader = null
	noise_images = {}
	top_cache = {}

func _my_id():
	var id = Network.get("STEAM_ID")
	return id if typeof(id) == TYPE_INT else 0

func _local_player():
	for p in get_tree().get_nodes_in_group("controlled_player"):
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			return p
	return null

func held_rod(p):
	if p == null or main == null:
		return ""
	return main._rod_id_of(p.get("held_item"))

func powers_of(rid):
	return POWERS.get(rid, {})

func _physics_process(delta):
	var p = _local_player()
	if p == null:
		return
	step(p, delta)

# Everything for your own player, once per physics frame right after the game moved it. (Tests call this directly.)
func step(p, delta):
	if p != me:
		scaled = {}
		water_detect_off = false
		shape_shifted = false
		me = p
	var pw = powers_of(held_rod(p))
	_fly(p, delta, pw.get("wings", false))
	# the catch: the game puts the rod away (to show the fish in your hand) in the same frame it adds the fish, so the
	# money bonus goes by the rod you held a frame ago as well
	var rod_now = held_rod(p)
	_fish_money(max(pw.get("money", 0.0), powers_of(last_rod).get("money", 0.0)))
	last_rod = rod_now
	var speed = pw.get("speed", 1.0) * fly_speed()
	_scale(p, "walk_speed", speed)
	_scale(p, "sprint_speed", speed)
	_scale(p, "accel", speed)
	_fly_physics(p)
	_scale(p, "jump_height", pw.get("jump", 1.0))
	_scale(p, "catch_drink_boost", pw.get("catch", 1.0))
	_scale(p, "catch_drink_reel", pw.get("reel", 1.0))
	_scale(p, "catch_drink_xp", pw.get("xp", 1.0))
	if pw.has("power"):
		var lvl = int(clamp(PlayerData.rod_power_level, 0, POWER_TABLE.size() - 1))
		if p.rod_damage == POWER_TABLE[lvl]:
			p.rod_damage = POWER_TABLE[lvl] + pw["power"]
	if pw.has("rain") or pw.has("rare"):
		_patch_loot(pw.get("rain", false), pw.get("rare", 1.0))
	else:
		_restore_loot()
	var ice = pw.get("platform", false)
	var hover = pw.get("hover", false)
	_shift_shape(p, hover)
	var water = _water_below(p) if (ice or hover) else null
	_water_guard(p, water != null)
	if water != null:
		_lift_out(p, water)
	_platform_check(p, ice)
	if ice and water != null:
		_water_platforms(p, water)
	_hover_floor(p, hover, water)
	if not pw.empty():
		_no_belly_flop(p)
	_blink(p, pw.get("blink", false))
	_portal_expiry(p)
	_portal_touch(p, delta)
	_portal_colors(p, delta)
	standing_on = _own_platform_under(p)
	if standing_on != null and standing_on == newest:
		newest_touched = true
	_tick_platforms(delta, ice)
	touch_timer += delta
	if touch_timer >= TOUCH_EVERY:
		touch_timer = 0.0
		if ice:
			for b in platforms.get(_my_id(), []):
				if is_instance_valid(b) and _held(b, true):
					_send(p, "_mr_ice_touch", [b.get_meta("id")])
	refresh += delta
	if refresh >= PORTAL_REFRESH:
		refresh = 0.0
		_resend_portals(p)
	tidy += delta
	if tidy >= 1.0:
		tidy = 0.0
		_tidy_owners()

# Multiply a player variable by f (1.0 = put it back). If the game changed it since we last wrote it, its new value is the base.
func _scale(p, prop, f):
	var cur = p.get(prop)
	if cur == null:
		return
	var st = scaled.get(prop)
	if st == null and f == 1.0:
		return
	var base = float(cur)
	if st != null and abs(float(cur) - st[1]) < 0.0001:
		base = st[1] / st[0]
	var v = base * f
	p.set(prop, v)
	if f == 1.0:
		scaled.erase(prop)
	else:
		scaled[prop] = [f, v]

# ---------------------------------------------------------------------------------------------------------------
# Ice Rod: loot tables
# ---------------------------------------------------------------------------------------------------------------

func _weights(table):
	var w = {}
	var prev = 0.0
	for k in table["entries"].keys():
		w[k] = float(table["entries"][k]) - prev
		prev = float(table["entries"][k])
	return w

func _is_rare(item):
	return Globals.item_data.has(item) and bool(Globals.item_data[item]["file"].get("rare"))

func _patch_loot(rain, rare):
	if not loot_saved.empty():
		return
	var tables = Globals.loot_tables
	var rain_w = {}
	if rain and tables.has("rain"):
		rain_w = _weights(tables["rain"])
		for k in rain_w.keys():
			if _is_rare(k): rain_w[k] *= rare
	for name in FISH_TABLES:
		if not tables.has(name):
			continue
		loot_saved[name] = tables[name].duplicate(true)
		var w = _weights(tables[name])
		for k in w.keys():
			if _is_rare(k): w[k] *= rare
		if rain and RAIN_INTO.has(name) and not rain_w.empty():
			var total = 0.0
			for v in w.values(): total += v
			var rt = 0.0
			for v in rain_w.values(): rt += v
			if total > 0.0 and rt > 0.0:
				var s = total * RAIN_SHARE / (1.0 - RAIN_SHARE) / rt
				for k in rain_w.keys():
					w[k] = w.get(k, 0.0) + rain_w[k] * s
		var entries = {}
		var sum = 0.0
		for k in w.keys():
			sum += w[k]
			entries[k] = sum
		tables[name] = {"entries": entries, "total": sum}

func _restore_loot():
	for name in loot_saved.keys():
		Globals.loot_tables[name] = loot_saved[name]
	loot_saved = {}

# ---------------------------------------------------------------------------------------------------------------
# Ice Rod: platforms at the top of a jump
# ---------------------------------------------------------------------------------------------------------------

func _platform_check(p, on):
	var y = p.global_transform.origin.y
	var vy = p.gravity_vec.y
	if p.is_on_floor():
		platform_done = false
		rise_from = y
		was_rising = false
		return
	if vy > 0.3:
		was_rising = true          # stays set until the top of the jump
	elif on and was_rising and vy <= 0.0 and not platform_done and y - rise_from >= PLATFORM_MIN_RISE:
		platform_done = true
		_own_platform(p, p.global_transform.origin - Vector3(0, feet(p), 0), PLATFORM_SIZE)
	if vy <= 0.0:
		was_rising = false

func feet(p):
	# the game scales the whole player node with its size (player_scale), so the feet are nearer for small players
	return (FEET + (HOVER_HEIGHT if shape_shifted else 0.0)) * size_of(p)

func size_of(p):
	var s = p.global_transform.basis.y.length() if p != null and is_instance_valid(p) else 1.0
	return s if s > 0.01 else 1.0

# A platform of yours: made here and sent to the others.
func _own_platform(p, at, size):
	var c = main._my_color("ice_rod")
	next_id += 1
	var b = spawn_platform(_my_id(), at, c, size, next_id)
	newest = b
	newest_touched = false
	_send(p, "_mr_ice", [at, c.to_html(false), size.x, next_id])
	return b

# Walking onto water with the Ice Rod: a platform at the surface under you, and one just ahead when you near its edge.
func _water_platforms(p, water):
	var o = p.global_transform.origin
	var h = water_top(water[0], water[1])
	if o.y - feet(p) - (h + WATER_ICE_LIFT) > WATER_REACH:
		return
	var v = Vector3(p.velocity.x, 0, p.velocity.z)
	for at in [o, o + v * 0.25 + v.normalized() * 0.5]:
		if not _supported(p, at, h):
			_own_platform(p, Vector3(at.x, h + WATER_ICE_LIFT + 0.05, at.z), WATER_PLATFORM_SIZE)

# Is there one of our floors (platform or hover floor) under this spot?
func _supported(p, at, surface):
	var from = Vector3(at.x, max(p.global_transform.origin.y, surface + 0.5), at.z)
	var hit = p.get_world().direct_space_state.intersect_ray(from, Vector3(at.x, surface - 1.0, at.z), [p], FLOOR_LAYER)
	return not hit.empty()

# Your own platform right under your feet (you are standing on it), or null.
func _own_platform_under(p):
	if not p.is_on_floor():
		return null
	var o = p.global_transform.origin
	var hit = p.get_world().direct_space_state.intersect_ray(o, o - Vector3(0, feet(p) + 0.2, 0), [p], FLOOR_LAYER)
	if hit.empty():
		return null
	var c = hit["collider"]
	return c if platforms.get(_my_id(), []).has(c) else null

# A platform of yours that is not counting down: the one you stand on, and the newest until you have stood on it and left.
func _held(b, ice):
	if not ice:
		return false
	return b == standing_on or (b == newest and not newest_touched)

func spawn_platform(owner, feet, color, size = PLATFORM_SIZE, id = 0):
	var body = StaticBody.new()
	body.collision_layer = FLOOR_LAYER
	body.collision_mask = 0
	var shape = CollisionShape.new()
	var box = BoxShape.new()
	box.extents = size * 0.5
	shape.shape = box
	body.add_child(shape)
	var mesh = MeshInstance.new()
	var floe = size.x >= WATER_PLATFORM_SIZE.x - 0.05       # over water: a slab of natural cracked ice (ice_floe.gd)
	var mat
	if floe:
		mesh.mesh = FLOE.mesh(size, feet)
		if floe_shader == null:
			floe_shader = Shader.new()
			floe_shader.code = FLOE.SHADER
		mat = FLOE.material(color, feet, floe_shader)
	else:
		mat = _cube_ice(mesh, size, color)
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	body.add_child(mesh)
	body.set_meta("age", 0.0)
	body.set_meta("mat", mat)
	body.set_meta("id", id)
	body.set_meta("thick", size.y)
	_world_root().add_child(body)
	body.global_transform.origin = feet - Vector3(0, size.y * 0.5 + 0.01, 0)
	var list = platforms.get(owner, [])
	list.append(body)
	while list.size() > MAX_PLATFORMS:
		var old = list.pop_front()
		if is_instance_valid(old): old.queue_free()
	platforms[owner] = list
	return body

# The platform at the top of a jump: a clear, glassy block of ice.
func _cube_ice(mesh, size, color):
	var cube = CubeMesh.new()
	cube.size = size
	mesh.mesh = cube
	var mat = SpatialMaterial.new()
	mat.flags_transparent = true
	mat.albedo_color = Color(lerp(color.r, 1.0, 0.35), lerp(color.g, 1.0, 0.35), lerp(color.b, 1.0, 0.35), 0.6)
	mat.metallic = 0.1
	mat.roughness = 0.08
	mat.rim_enabled = true
	mat.rim = 0.8
	mat.emission_enabled = true
	mat.emission = color * 0.25
	return mat

func _tick_platforms(delta, ice = false):
	var mine = _my_id()
	for owner in platforms.keys():
		var keep = []
		for b in platforms[owner]:
			if not is_instance_valid(b):
				continue
			var age = b.get_meta("age") + delta
			if owner == mine and _held(b, ice):
				age = 0.0
			b.set_meta("age", age)
			if age >= PLATFORM_LIFE:
				b.queue_free()
				continue
			var left = PLATFORM_LIFE - age
			var k = clamp(left / PLATFORM_FADE, 0.0, 1.0)
			var m = b.get_meta("mat")
			if m is ShaderMaterial:
				m.set_shader_param("fade", k)
			else:
				m.albedo_color.a = 0.6 * k
			b.scale = Vector3(0.4 + 0.6 * k, 1.0, 0.4 + 0.6 * k)
			keep.append(b)
		platforms[owner] = keep

func _world_root():
	var p = me if me != null and is_instance_valid(me) else null
	if p != null and p.get_parent() != null:
		return p.get_parent()
	return get_tree().current_scene if get_tree().current_scene != null else get_tree().root

# ---------------------------------------------------------------------------------------------------------------
# Caster's Rod: hover over water, blink, portals
# ---------------------------------------------------------------------------------------------------------------

# The Caster's Rod hover: the capsule goes down HOVER_HEIGHT (and you up by as much, so nothing sinks into the ground).
func _shift_shape(p, on):
	var cs = p.get_node_or_null("CollisionShape")
	if cs == null or on == shape_shifted:
		return
	if on:
		shape_home = cs.translation
		cs.translation = shape_home - Vector3(0, HOVER_HEIGHT, 0)
		p.global_transform.origin += Vector3(0, HOVER_HEIGHT * size_of(p), 0)
	else:
		cs.translation = shape_home
	shape_shifted = on

# The game's drowning check is off while we hold you up over water.
func _water_guard(p, off):
	var wd = p.get_node_or_null("water_detect")
	if wd == null:
		return
	if off and not water_detect_off:
		wd.set_deferred("monitoring", false)     # not allowed to change during the physics step itself
		water_detect_off = true
	elif not off and water_detect_off:
		wd.set_deferred("monitoring", true)
		water_detect_off = false

# Over water with the Caster's Rod: an invisible floor at the visible surface (the lowered capsule keeps you above it).
func _hover_floor(p, on, water):
	if not on or water == null:
		_park_hover()
		return
	if hover_body == null or not is_instance_valid(hover_body):
		hover_body = StaticBody.new()
		hover_body.name = "MagicRodsHover"
		hover_body.collision_layer = FLOOR_LAYER
		hover_body.collision_mask = 0
		var cs = CollisionShape.new()
		var box = BoxShape.new()
		box.extents = Vector3(1.6, 0.05, 1.6)
		cs.shape = box
		hover_body.add_child(cs)
		_world_root().add_child(hover_body)
	var o = p.global_transform.origin
	hover_body.global_transform.origin = Vector3(o.x, _hover_top(p, water) + 0.02 - 0.05, o.z)

# Where the lowered capsule rests over water. The visible water sits about HOVER_HEIGHT (0.5 m, a world height) above
# water_top, so the shown feet stay on the visible surface for every size: a small player's capsule rests higher.
func _hover_top(p, water):
	return water_top(water[0], water[1]) + HOVER_HEIGHT * (1.0 - size_of(p))

func _park_hover():
	if hover_body != null and is_instance_valid(hover_body):
		hover_body.global_transform.origin = Vector3(0, -10000, 0)

# Below the visible surface (a big fall, a wave)? Put the player back on top of it.
func _lift_out(p, water):
	var o = p.global_transform.origin
	var h = _hover_top(p, water) if shape_shifted else water_top(water[0], water[1])
	var bottom = o.y - feet(p)
	if bottom < h - 0.3 and bottom > h - 4.0:
		o.y = h + 0.06 + feet(p)
		p.global_transform.origin = o
		p.gravity_vec.y = max(p.gravity_vec.y, 0.0)

# The height of the visible water right under the player, or null when there is ground (or nothing) first. A downward ray
# does not see an Area it starts inside, so first look whether the player (feet or middle) is already inside the water.
func _water_below(p):
	var space = p.get_world().direct_space_state
	for point in [p.global_transform.origin - Vector3(0, feet(p) - 0.1, 0), p.global_transform.origin]:
		for r in space.intersect_point(point, 16, [p], 0x7FFFFFFF & ~FLOOR_LAYER, false, true):
			if r["collider"] is Area and r["collider"].is_in_group("water"):
				return [r["collider"], point.y]
	var from = p.global_transform.origin
	var to = from - Vector3(0, feet(p) + 3.0, 0)
	var skip = [p]
	if hover_body != null: skip.append(hover_body)
	for owner in platforms.keys():
		for b in platforms[owner]:
			if is_instance_valid(b): skip.append(b)
	for _i in 8:
		var hit = space.intersect_ray(from, to, skip, 0x7FFFFFFF & ~FLOOR_LAYER, true, true)
		if hit.empty():
			return null
		var c = hit["collider"]
		if c is Area:
			if c.is_in_group("water"):
				return [c, hit["position"].y]
			skip.append(c)
			continue
		if c.is_in_group("valid_water"):
			skip.append(c)          # the invisible floor the game casts the bobber onto (layer 256); the player falls through it
			continue
		return null
	return null

# The highest the visible water of this water scene ever gets (crest of the waves): the "main" mesh height plus the largest
# lift its shader can give. See water_height for the shaders. Cached per material.
var top_cache = {}
func water_top(area, fallback):
	var par = area.get_parent() if area != null and is_instance_valid(area) else null
	var m = par.get_node_or_null("main") if par != null else null
	if not (m is MeshInstance):
		return fallback
	var base = m.global_transform.origin.y
	var mat = m.material_override
	if mat == null:
		mat = m.get_surface_material(0)
	if mat == null and m.mesh != null:
		mat = m.mesh.surface_get_material(0)
	if not (mat is ShaderMaterial):
		return base
	if not top_cache.has(mat):
		var lift = 0.0
		var amp = mat.get_shader_param("wave_amp")
		var oi = mat.get_shader_param("ocean_intensity")
		if amp != null:
			var tex = mat.get_shader_param("wave_noise")
			lift = (_max_red(tex) if tex != null else 1.0) * amp
		elif oi != null:
			for key in ["gersner_wave_a", "gersner_wave_b", "gersner_wave_c", "gersner_wave_d", "gersner_wave_e"]:
				var w = mat.get_shader_param(key)
				if w is Plane and w.d != 0.0:
					lift += abs(w.z * oi) / (2.0 * PI / w.d)
			lift += 0.02      # the small noise term
		top_cache[mat] = lift
	return base + top_cache[mat] * m.global_transform.basis.y.length()

func _max_red(tex):
	var img = noise_images.get(tex)
	if img == null:
		img = tex.get_data()
		if img == null:
			return 1.0
		img.lock()
		noise_images[tex] = img
	var mx = 0.0
	for y in range(0, img.get_height(), 2):          # every other texel: fast enough to do once, a hair of margin added
		for x in range(0, img.get_width(), 2):
			mx = max(mx, img.get_pixel(x, y).r)
	return mx + 0.01

# The height of the water you see at (x, z): the water scene's "main" mesh plus what its shader adds. Lakes (water.tres):
# VERTEX.y += texture(wave_noise, UV + TIME * wave_speed).r * wave_amp. Ocean (extreme_water.tres): five Gerstner waves
# (the extra noise term there is about 1 cm and is left out). Water effects off in the options (plain material): the mesh.
# Without a "main" mesh: the top of the drowning box.
func water_height(area, x, z, fallback):
	var par = area.get_parent() if area != null and is_instance_valid(area) else null
	var m = par.get_node_or_null("main") if par != null else null
	if not (m is MeshInstance):
		return fallback
	var base = m.global_transform.origin.y
	var mat = m.material_override
	if mat == null:
		mat = m.get_surface_material(0)
	if mat == null and m.mesh != null:
		mat = m.mesh.surface_get_material(0)
	if not (mat is ShaderMaterial):
		return base
	var t = fmod(OS.get_ticks_msec() / 1000.0, 3600.0)      # the shaders' TIME (rolls over every hour)
	var amp = mat.get_shader_param("wave_amp")
	if amp != null:
		var tex = mat.get_shader_param("wave_noise")
		var spd = mat.get_shader_param("wave_speed")
		if tex == null or spd == null or m.mesh == null or m.mesh.get("size") == null:
			return base
		var size = m.mesh.get("size")
		var local = m.global_transform.affine_inverse().xform(Vector3(x, base, z))
		var uv = Vector2(local.x / size.x + 0.5, local.z / size.y + 0.5) + Vector2(t, t) * spd    # PlaneMesh UVs
		return base + _sample(tex, uv) * amp * m.global_transform.basis.y.length()
	var oi = mat.get_shader_param("ocean_intensity")
	if oi != null:
		var wt = mat.get_shader_param("wave_time")
		if wt == null: wt = 1.0
		var y = 0.0
		for key in ["gersner_wave_a", "gersner_wave_b", "gersner_wave_c", "gersner_wave_d", "gersner_wave_e"]:
			var w = mat.get_shader_param(key)
			if not (w is Plane) or w.d == 0.0:
				continue
			var k = 2.0 * PI / w.d
			var c = sqrt(9.8 / k)
			var d = Vector2(w.x, w.y).normalized()
			var f = k * (d.dot(Vector2(x, z)) - c * (t * wt))
			y += (w.z * oi / k) * sin(f)
		return base + y
	return base

# Bilinear, repeating lookup of a texture's red channel (what the shader's texture() gives in the vertex stage).
func _sample(tex, uv):
	var img = noise_images.get(tex)
	if img == null:
		img = tex.get_data()
		if img == null:
			return 0.5
		img.lock()
		noise_images[tex] = img
	var w = img.get_width()
	var h = img.get_height()
	var fx = fposmod(uv.x, 1.0) * w - 0.5
	var fy = fposmod(uv.y, 1.0) * h - 0.5
	var x0 = int(floor(fx))
	var y0 = int(floor(fy))
	var ax = fx - x0
	var ay = fy - y0
	var c00 = img.get_pixel(posmod(x0, w), posmod(y0, h)).r
	var c10 = img.get_pixel(posmod(x0 + 1, w), posmod(y0, h)).r
	var c01 = img.get_pixel(posmod(x0, w), posmod(y0 + 1, h)).r
	var c11 = img.get_pixel(posmod(x0 + 1, w), posmod(y0 + 1, h)).r
	return lerp(lerp(c00, c10, ax), lerp(c01, c11, ax), ay)

# Landing from a high fall makes the game drop you on your belly (diving), and you only get up by jumping again. With the
# boosted jumps that happens every time, so with a MagicRods rod held the flop is taken back the moment you land. A belly
# slide you start yourself in the air is not touched (diving was already on before you landed).
# --- Fire Rod: money for each fish ---

# The game counts every fish you catch (PlayerData.fish_caught, raised right after the fish goes into your inventory).
# When the count goes up while the Fire Rod is held, you get share x the new fish's worth on top. The new fish are found
# by their refs (the inventory entries that were not there a moment ago), not by their place in the list: inventory
# mods such as Inventory Tweaks sort the inventory, so the newest fish is not always the last entry (3.1.7 fix).
# 3.1.8: by the time we see the catch the game has already swapped the rod for the caught fish in your hand (the real
# reason no money came in the game), so step() passes the share of the rod held a frame earlier too.
func _fish_money(share):
	var count = PlayerData.get("fish_caught")
	if typeof(count) != TYPE_INT and typeof(count) != TYPE_REAL:
		return
	count = int(count)                    # a save can hold it as a float
	var inv = PlayerData.inventory
	if fish_seen < 0 or count < fish_seen:
		fish_seen = count
		_remember_refs(inv)
		return
	if count == fish_seen:
		if inv.size() != known_size:
			_remember_refs(inv)
		return
	fish_seen = count
	var total = 0
	if share > 0.0:
		for it in inv:
			if typeof(it) != TYPE_DICTIONARY or known_refs.has(it.get("ref")):
				continue
			var id = str(it.get("id", ""))
			if id == "luck_moneybag" or not Globals.item_data.has(id):
				continue                      # the Lucky Lure's bonus coin bag is not a catch
			var worth = PlayerData._get_item_worth(it["ref"])
			if typeof(worth) == TYPE_INT or typeof(worth) == TYPE_REAL:
				total += int(ceil(float(worth) * share))
	_remember_refs(inv)
	if total > 0:
		PlayerData.money += total
		PlayerData._send_notification("Your Fire Rod got you $" + str(total) + "!")

func _remember_refs(inv):
	known_refs = {}
	for it in inv:
		if typeof(it) == TYPE_DICTIONARY:
			known_refs[it.get("ref")] = true
	known_size = inv.size()

# --- Fire Rod: dragon wings ---

func fly_speed():
	return FLY_SPEED if fly_mode == 1 else 1.0

# A jump press while gliding. Gliding uses the game's belly-slide state (diving), and the game ignores jumps while diving,
# so we read the key ourselves.
func _glide_tap(p):
	if test_tap:
		test_tap = false
		return true
	if test_jump != null:
		return false
	return Input.is_action_just_pressed("move_jump") and not bool(p.get("busy"))

func _jump_held(p):
	if test_jump != null:
		return bool(test_jump)
	if bool(p.get("busy")) or bool(p.get("sitting")) or bool(p.get("emote_locked")):
		return false
	return Input.is_action_pressed("move_jump")

# Which wing state you are in. Runs right after the game moved you (so a jump in the air has just become a belly slide).
func _fly(p, delta, on):
	var mode = fly_mode
	var tapped = false
	if fly_mode == 2:
		tapped = _glide_tap(p)
	elif on and bool(p.diving) and not was_diving and not p.is_on_floor():
		# the game turned a jump in the air into a belly slide: take it back (with its little hop), it was a wing beat
		p.diving = false
		p.dive_vec = Vector3.ZERO
		p.gravity_vec.y -= float(p.jump_height) * 0.5 * float(p.get("dive_bonus") if p.get("dive_bonus") != null else 1.0)
		tapped = true
	var held = _jump_held(p)
	if not on or p.is_on_floor():
		mode = 0
		air_hold = 0.0
		need_release = false
	else:
		if tapped:
			var now = OS.get_ticks_msec()
			if mode > 0 and now - last_tap < DOUBLE_TAP_MS:
				mode = 0                         # double jump: fold the wings and fall
				need_release = true
				last_tap = 0
			else:
				last_tap = now
		if not held:
			need_release = false
		air_hold = air_hold + delta if held else 0.0
		if mode == 0 and held and not need_release and air_hold >= SPROUT_HOLD:
			mode = 1
		elif mode == 1 and not held:
			mode = 2
		elif mode == 2 and held and not need_release and tapped:
			mode = 1
	_set_fly_mode(p, mode)
	wings_send += delta
	if fly_mode > 0 and wings_send >= WINGS_REFRESH:
		_send_wings(p)

# Vertical speed while flying or gliding (the game adds gravity each frame; we set it after it moved you).
func _fly_physics(p):
	if fly_mode == 1:
		p.gravity_vec.y = move_toward(float(p.gravity_vec.y), FLY_UP, 1.2)
		p.snapped = false
	elif fly_mode == 2:
		if p.gravity_vec.y < -GLIDE_FALL:
			p.gravity_vec.y = move_toward(float(p.gravity_vec.y), -GLIDE_FALL, 1.5)
		p.snapped = false
		# lying flat: the game's belly-slide pose (diving). Diving stops the game's own steering, so the speed over the
		# ground is ours, carried in dive_vec (the game moves you by it and turns you to face it)
		var dir = Vector3(p.direction.x, 0, p.direction.z)
		var top = GLIDE_SPEED * float(p.sprint_speed if p.sprinting else p.walk_speed)
		var target = dir.normalized() * top if dir.length() > 0.01 else glide_vec
		glide_vec = glide_vec.move_toward(target, 0.5)          # 30 m/s² at 60 physics frames a second
		p.diving = true
		p.dive_vec = glide_vec
		p.velocity = Vector3.ZERO

func _set_fly_mode(p, mode):
	if my_wings == null or not is_instance_valid(my_wings) or my_wings.get_parent() == null or not is_instance_valid(my_wings.holder) or my_wings.holder.get_parent() == null:
		my_wings = null
		if mode > 0 or held_rod(p) == "fire_rod":
			my_wings = WINGS.grow_on(p)
			if my_wings != null and main != null:
				my_wings.flap_sounds = main.flap_sounds
	if my_wings != null:
		my_wings.set_color(main._my_color("fire_rod") if main != null and main.has_method("_my_color") else WINGS.FIRE.DEFAULT_COLOR)
		my_wings.set_mode(mode)
	if mode != fly_mode:
		if mode == 2:
			glide_vec = Vector3(p.velocity.x, 0, p.velocity.z)          # keep your speed going into the glide
		elif fly_mode == 2:
			# out of the glide: stand up again, keep the speed (no belly slide on the ground)
			p.diving = false
			p.dive_vec = Vector3.ZERO
			if not p.is_on_floor():
				p.velocity = glide_vec
			glide_vec = Vector3.ZERO
		fly_mode = mode
		_send_wings(p)

func _send_wings(p):
	wings_send = 0.0
	var c = main._my_color("fire_rod") if main != null and main.has_method("_my_color") else WINGS.FIRE.DEFAULT_COLOR
	_send(p, "_mr_wings", [fly_mode, c.to_html(false)])

func _no_belly_flop(p):
	if p.diving and not was_diving and p.is_on_floor():
		p.diving = false
		p.dive_vec = Vector3.ZERO
		was_diving = false

# The game starts a belly slide when you jump in the air. With the Caster's Rod we take it back and blink forward instead.
func _blink(p, on):
	var diving = bool(p.diving)
	if on and diving and not was_diving and not p.is_on_floor():
		p.diving = false
		p.dive_vec = Vector3.ZERO
		p.gravity_vec = Vector3.ZERO
		var dir = -p.transform.basis.z
		dir.y = 0
		dir = dir.normalized()
		var from = p.global_transform.origin
		var dist = BLINK_DISTANCE
		var space = p.get_world().direct_space_state
		var skip = [p]
		if hover_body != null: skip.append(hover_body)
		var hit = space.intersect_ray(from, from + dir * dist, skip, BLOCK_MASK)
		if not hit.empty():
			dist = max(0.0, from.distance_to(hit["position"]) - 0.5)
		var to = from + dir * dist
		p.global_transform.origin = to
		var c = main._my_color("casters_rod")
		blink_fx(from, to, c)
		_send(p, "_mr_blink", [from, to, c.to_html(false)])
	was_diving = bool(p.diving)

func blink_fx(from, to, color):
	for at in [from, to]:
		var burst = CPUParticles.new()
		burst.one_shot = true
		burst.explosiveness = 0.9
		burst.amount = 40
		burst.lifetime = 0.7
		burst.emission_shape = CPUParticles.EMISSION_SHAPE_SPHERE
		burst.emission_sphere_radius = 0.5
		burst.direction = Vector3.UP
		burst.spread = 180
		burst.initial_velocity = 2.5
		burst.gravity = Vector3.ZERO
		burst.damping = 3.0
		burst.scale_amount = 0.08
		var m = QuadMesh.new()
		m.size = Vector2(1, 1)
		var mat = SpatialMaterial.new()
		mat.flags_unshaded = true
		mat.flags_transparent = true
		mat.params_billboard_mode = SpatialMaterial.BILLBOARD_PARTICLES
		mat.vertex_color_use_as_albedo = true
		mat.albedo_color = Color(color.r, color.g, color.b, 0.9)
		m.material = mat
		burst.mesh = m
		_world_root().add_child(burst)
		burst.global_transform.origin = at
		burst.emitting = true
		get_tree().create_timer(1.5).connect("timeout", burst, "queue_free")

# --- portals ---

# A double right-click arms the portal reticle (a single right-click still just turns the camera).
func _input(event):
	if not event.is_action_pressed("secondary_action") or event.is_echo():
		return
	var p = _local_player()
	if p == null or held_rod(p) != "casters_rod" or bool(p.busy):
		return
	var now = OS.get_ticks_msec()
	if now - last_rclick < DOUBLE_CLICK_MS:
		aim_armed = true
		last_rclick = 0
	else:
		last_rclick = now

func _process(_delta):
	var p = _local_player()
	var can_aim = p != null and held_rod(p) == "casters_rod" and not bool(p.busy)
	if aim_armed and can_aim and Input.is_action_pressed("secondary_action"):
		aiming = true
		var hit = aim_target(p)
		reticle.visible = true
		reticle.rect_position = Vector2.ZERO
		reticle.rect_size = reticle.get_viewport_rect().size
		reticle.color = _next_portal_color()
		reticle.has_target = not hit.empty()
		reticle.update()
		if not hit.empty():
			if preview.get_parent() != _world_root():
				if preview.get_parent() != null: preview.get_parent().remove_child(preview)
				_world_root().add_child(preview)
			preview.visible = true
			_orient(preview, _portal_spot(p, hit))
			preview.material_override.set_shader_param("tint", reticle.color)
		else:
			preview.visible = false
	elif aiming or aim_armed:
		var was = aiming
		aiming = false
		aim_armed = false
		reticle.visible = false
		preview.visible = false
		if was and can_aim:
			var hit = aim_target(p)
			if not hit.empty():
				place_portal(p, hit)

func _next_portal_color():
	var c = main._my_color("casters_rod")
	return c if next_slot == 0 else _inverse(c)

func _inverse(c):
	return Color(1.0 - c.r, 1.0 - c.g, 1.0 - c.b)

# Where the middle of the screen points (the reticle), up to PORTAL_RANGE away: {"position", "normal"} or empty.
# The camera the world is drawn with (the game draws the world in its own viewport, not the window's).
func _camera(p = null):
	var pl = p if p != null else me
	if pl != null and is_instance_valid(pl) and pl.get_viewport() != null and pl.get_viewport().get_camera() != null:
		return pl.get_viewport().get_camera()
	return get_viewport().get_camera()

func aim_target(p):
	var cam = _camera(p)
	if cam == null:
		return {}
	var from = cam.global_transform.origin
	var to = from - cam.global_transform.basis.z * PORTAL_RANGE
	var skip = [p]
	if hover_body != null: skip.append(hover_body)
	var hit = p.get_world().direct_space_state.intersect_ray(from, to, skip, AIM_MASK)
	if hit.empty():
		return {}
	return {"position": hit["position"], "normal": hit["normal"]}

# A portal on a wall sits with its bottom near the ground (so you can walk into it); on a floor it lies flat.
func _portal_spot(p, hit):
	var pos = hit["position"]
	var n = hit["normal"].normalized()
	if abs(n.y) < 0.6:
		var down = p.get_world().direct_space_state.intersect_ray(pos + n * 0.4, pos + n * 0.4 - Vector3(0, 4.0, 0), [p], BLOCK_MASK)
		if not down.empty():
			pos.y = down["position"].y + PORTAL_SIZE.y * 0.5 + 0.05
	return {"position": pos + n * 0.03, "normal": n}

func place_portal(p, hit):
	var spot = _portal_spot(p, hit)
	var c = main._my_color("casters_rod")
	if next_slot == 1:
		c = _inverse(c)
	set_portal(_my_id(), next_slot, spot["position"], spot["normal"], c)
	_send(p, "_mr_portal", [next_slot, spot["position"], spot["normal"], c.to_html(false)])
	portal_sound(p, spot["position"])
	next_slot = 1 - next_slot

# The deep bass burst of a portal opening, heard from the portal (main.gd registers it with ItemForge; it plays from the
# shooter's sound manager, moved to the portal). Each game plays it itself: yours when you shoot, the others' when your
# new portal arrives (not for re-sends or color updates of a portal that is already there).
func portal_sound(pl, pos):
	if main == null or main.get("portal_sound") == null or main.portal_sound == "":
		return
	if pl == null or not is_instance_valid(pl) or not pl.has_method("_play_sfx") or pl.get_node_or_null("sound_manager") == null:
		return
	pl._play_sfx(main.portal_sound, pos)

# Your portals follow the rod's color as it changes (the first the color, the second its inverse); the others get it
# about once a second.
func _portal_colors(p, delta):
	var pair = portals.get(_my_id(), [null, null])
	var c = main._my_color("casters_rod")
	for slot in 2:
		var n = pair[slot]
		if n == null or not is_instance_valid(n):
			continue
		var want = c if slot == 0 else _inverse(c)
		var had = n.get_meta("color")
		if abs(had.r - want.r) + abs(had.g - want.g) + abs(had.b - want.b) > 0.004:
			_recolor(n, want)
			color_dirty = true
	color_send += delta
	if color_dirty and color_send >= 1.0:
		color_send = 0.0
		color_dirty = false
		_resend_portals(p)

func _recolor(n, color):
	n.get_node("Disc").material_override.set_shader_param("tint", color)
	for c in n.get_children():
		if c is OmniLight:
			c.light_color = color
	n.set_meta("color", color)

func set_portal(owner, slot, pos, normal, color):
	var pair = portals.get(owner, [null, null])
	var old = pair[slot]
	if old != null and is_instance_valid(old):
		if old.global_transform.origin.distance_to(pos) < 0.01 and old.get_meta("normal").distance_to(normal.normalized()) < 0.01:
			_recolor(old, color)       # same place: only the color changed (or a periodic re-send)
			return old
		old.queue_free()
	var n = _make_portal(color)
	_world_root().add_child(n)
	_orient(n, {"position": pos, "normal": normal})
	n.set_meta("normal", normal.normalized())
	n.set_meta("born", OS.get_ticks_msec())
	pair[slot] = n
	portals[owner] = pair
	return n

# Close one portal (yours when it runs out, or another player's when they say theirs closed).
func remove_portal(owner, slot):
	var pair = portals.get(owner, [null, null])
	var n = pair[slot]
	if n != null and is_instance_valid(n):
		n.queue_free()
		if n == exit_lock:
			exit_lock = null
	pair[slot] = null
	portals[owner] = pair

# "Portals close after 30 s": your portals close PORTAL_LIFE seconds after they open, and the others are told.
func _portal_expiry(p):
	if main == null or not bool(main.get("portal_expire")):
		return
	var pair = portals.get(_my_id(), [null, null])
	var now = OS.get_ticks_msec()
	for slot in 2:
		var n = pair[slot]
		if n != null and is_instance_valid(n) and now - int(n.get_meta("born")) >= int(PORTAL_LIFE * 1000.0):
			remove_portal(_my_id(), slot)
			_send(p, "_mr_portal_gone", [slot])

# The "Clear my portals" button: close both of yours now and tell the others. Returns how many were open.
func clear_my_portals():
	var pair = portals.get(_my_id(), [null, null])
	var closed = 0
	for slot in 2:
		if pair[slot] != null and is_instance_valid(pair[slot]):
			closed += 1
			remove_portal(_my_id(), slot)
			if me != null and is_instance_valid(me):
				_send(me, "_mr_portal_gone", [slot])
	next_slot = 0
	return closed

# Ticking the box while portals are open gives them their 30 seconds from now.
func restart_portal_timers():
	for n in portals.get(_my_id(), [null, null]):
		if n != null and is_instance_valid(n):
			n.set_meta("born", OS.get_ticks_msec())

func _shader():
	if portal_shader == null:
		portal_shader = Shader.new()
		portal_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : hint_color = vec4(0.3, 0.6, 1.0, 1.0);
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float a = atan(q.y, q.x);
	float ring = smoothstep(1.0, 0.88, r) * smoothstep(0.62, 0.86, r);
	float swirl = 0.5 + 0.5 * sin(a * 6.0 - TIME * 3.0 + r * 10.0);
	float inner = smoothstep(0.9, 0.0, r) * (0.35 + 0.25 * sin(a * 3.0 + TIME * 2.0 - r * 9.0));
	vec3 hot = mix(tint.rgb, vec3(1.0), 0.35 * ring * swirl);
	ALBEDO = hot * (ring * (1.1 + 0.8 * swirl) + inner);
	ALPHA = clamp(ring * (0.75 + 0.25 * swirl) + inner * 0.85, 0.0, 1.0);
}
"""
	return portal_shader

func _make_portal(color):
	var root = Spatial.new()
	root.name = "MagicRodsPortal"
	var mesh = MeshInstance.new()
	mesh.name = "Disc"
	var q = QuadMesh.new()
	q.size = PORTAL_SIZE
	mesh.mesh = q
	var mat = ShaderMaterial.new()
	mat.shader = _shader()
	mat.set_shader_param("tint", color)
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	var light = OmniLight.new()
	light.light_color = color
	light.light_energy = 0.8
	light.omni_range = 3.5
	light.translation = Vector3(0, 0, 0.4)
	root.add_child(light)
	root.set_meta("color", color)
	return root

func _build_reticle():
	var layer = CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	reticle = Reticle.new()
	reticle.visible = false
	layer.add_child(reticle)
	preview = MeshInstance.new()
	var q = QuadMesh.new()
	q.size = PORTAL_SIZE * 0.5
	preview.mesh = q
	var mat = ShaderMaterial.new()
	mat.shader = _shader()
	preview.material_override = mat
	preview.visible = false          # goes into the world (next to the player) the first time it is shown

class Reticle extends Control:
	var color = Color(0.3, 0.6, 1.0)
	var has_target = false
	func _ready():
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_WIDE)
	func _draw():
		var c = rect_size * 0.5
		var col = color if has_target else Color(color.r, color.g, color.b, 0.35)
		draw_arc(c, 14.0, 0.0, TAU, 40, Color(0, 0, 0, 0.5), 4.0, true)
		draw_arc(c, 14.0, 0.0, TAU, 40, col, 2.0, true)
		for i in 4:
			var d = Vector2(cos(i * PI * 0.5), sin(i * PI * 0.5))
			draw_line(c + d * 18.0, c + d * 26.0, col, 2.0, true)
		draw_circle(c, 2.0, col)

# Turn a portal (or the preview) to face out of the surface. On a floor the top of the oval points the way you face.
func _orient(n, spot):
	var normal = spot["normal"].normalized()
	var up = Vector3.UP
	if abs(normal.y) > 0.6:
		var cam = _camera()
		up = -cam.global_transform.basis.z if cam != null else Vector3.FORWARD
		up.y = 0
		if up.length() < 0.01: up = Vector3.FORWARD
		up = up.normalized()
	var x = up.cross(normal).normalized()
	var y = normal.cross(x).normalized()
	n.global_transform = Transform(Basis(x, y, normal), spot["position"])

# Walk into a portal, come out of its partner (any player's pair).
func _portal_touch(p, delta):
	if portal_cool > 0.0:
		portal_cool -= delta
	var body = p.global_transform.origin - Vector3(0, feet(p) - 0.55, 0)      # 0.55 m above the bottom of the capsule
	if exit_lock != null and (not is_instance_valid(exit_lock) or not _inside(exit_lock, body)):
		exit_lock = null
	if portal_cool > 0.0:
		return
	var immune = main != null and bool(main.get("portal_immune"))
	for owner in portals.keys():
		if immune and owner != _my_id():
			continue               # "Ignore other players' portals"
		var pair = portals[owner]
		if pair[0] == null or pair[1] == null or not is_instance_valid(pair[0]) or not is_instance_valid(pair[1]):
			continue
		for i in 2:
			var a = pair[i]
			if a == exit_lock or not _inside(a, body):
				continue
			var b = pair[1 - i]
			var bn = b.get_meta("normal")
			var out = b.global_transform.origin + bn * 0.9
			if abs(bn.y) > 0.6:
				out = b.global_transform.origin + bn * (feet(p) + 0.25)
			else:
				out.y = b.global_transform.origin.y - PORTAL_SIZE.y * 0.5 + feet(p) + 0.1
			p.global_transform.origin = out
			p.gravity_vec = bn * 3.0 if bn.y > -0.6 else Vector3.ZERO
			p.dive_vec = Vector3.ZERO
			exit_lock = b
			portal_cool = 0.4
			return

func _inside(portal, body):
	var n = portal.get_meta("normal")
	var d = body - portal.global_transform.origin
	var along = d.dot(n)
	var side = (d - n * along).length()
	return along > -0.6 and along < 1.0 and side < PORTAL_REACH

func _resend_portals(p):
	var pair = portals.get(_my_id(), [null, null])
	for slot in 2:
		var n = pair[slot]
		if n != null and is_instance_valid(n):
			_send(p, "_mr_portal", [slot, n.global_transform.origin, n.get_meta("normal"), n.get_meta("color").to_html(false)])

# Portals and platforms of players who left go with them.
func _tidy_owners():
	var here = {_my_id(): true}
	for pl in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(pl):
			here[pl.get("owner_id")] = true
	for owner in portals.keys():
		if not here.has(owner):
			for n in portals[owner]:
				if n != null and is_instance_valid(n): n.queue_free()
			portals.erase(owner)
	# other players' wings: gone with the player, folded when they put the Fire Rod away
	for owner in wings.keys():
		var pair = wings[owner]
		if not is_instance_valid(pair[0]) or not is_instance_valid(pair[1]) or not here.has(owner):
			if is_instance_valid(pair[0]): pair[0].remove()
			wings.erase(owner)
		elif held_rod(pair[1]) != "fire_rod":
			pair[0].set_mode(0)

# ---------------------------------------------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------------------------------------------

func _send(p, action, params):
	if Network.PLAYING_OFFLINE or Network.STEAM_LOBBY_ID <= 0:
		return
	Network._send_actor_action(p.actor_id, action, params, true)

func _read_messages():
	var queue = Network.get("ACTOR_ACTIONS")
	if typeof(queue) != TYPE_DICTIONARY or queue.empty():
		return
	var players = {}
	for pl in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(pl):
			players[pl.get("actor_id")] = pl
	for actor_id in queue.keys():
		var list = queue[actor_id]
		var rest = []
		var found = false
		for action in list:
			if typeof(action) != TYPE_ARRAY or action.size() < 3 or typeof(action[0]) != TYPE_STRING or not action[0].begins_with("_mr_"):
				rest.append(action)
				continue
			found = true
			var pl = players.get(actor_id)
			if pl == null or pl.get("owner_id") != action[2] or action[2] == _my_id():
				continue
			if typeof(action[1]) == TYPE_ARRAY and _allow(action[2]):
				msg_player = pl
				handle(action[2], action[0], action[1])
				msg_player = null
		if found:
			queue[actor_id] = rest

func _allow(sender):
	var now = OS.get_ticks_msec()
	var times = message_log.get(sender, [])
	var keep = []
	for t in times:
		if now - t < 10000: keep.append(t)
	if keep.size() >= MAX_MESSAGES:
		message_log[sender] = keep
		return false
	keep.append(now)
	message_log[sender] = keep
	return true

func _vec_ok(v):
	return typeof(v) == TYPE_VECTOR3 and not is_nan(v.x + v.y + v.z) and not is_inf(v.x + v.y + v.z) and v.length() < 5000.0

func _color_of(s):
	if typeof(s) == TYPE_STRING and s.length() == 6 and s.is_valid_hex_number():
		return Color(s)
	return Color(0.4, 0.7, 1.0)

# A message from another player (sender = their Steam id). Bad values are ignored.
func handle(sender, action, params):
	match action:
		"_mr_ice":
			if params.size() >= 2 and _vec_ok(params[0]):
				var size = PLATFORM_SIZE
				if params.size() >= 3 and (typeof(params[2]) == TYPE_REAL or typeof(params[2]) == TYPE_INT) and params[2] >= 0.5 and params[2] <= 4.0:
					size = Vector3(params[2], PLATFORM_SIZE.y, params[2])
				var id = params[3] if params.size() >= 4 and typeof(params[3]) == TYPE_INT else 0
				spawn_platform(sender, params[0], _color_of(params[1]), size, id)
		"_mr_ice_touch":
			if params.size() >= 1 and typeof(params[0]) == TYPE_INT and params[0] != 0:
				for b in platforms.get(sender, []):
					if is_instance_valid(b) and b.get_meta("id") == params[0]:
						b.set_meta("age", 0.0)
		"_mr_portal":
			if params.size() >= 4 and typeof(params[0]) == TYPE_INT and (params[0] == 0 or params[0] == 1) and _vec_ok(params[1]) and _vec_ok(params[2]) and params[2].length() > 0.1:
				var before = portals.get(sender, [null, null])[params[0]]
				var n = set_portal(sender, params[0], params[1], params[2], _color_of(params[3]))
				if n != before:
					portal_sound(msg_player, params[1])          # a new portal, not a re-send or a color update
		"_mr_portal_gone":
			if params.size() >= 1 and typeof(params[0]) == TYPE_INT and (params[0] == 0 or params[0] == 1):
				remove_portal(sender, params[0])
		"_mr_wings":
			if params.size() >= 2 and typeof(params[0]) == TYPE_INT and params[0] >= 0 and params[0] <= 2 and msg_player != null:
				var pair = wings.get(sender)
				if pair == null or not is_instance_valid(pair[0]) or pair[1] != msg_player:
					if pair != null and is_instance_valid(pair[0]): pair[0].remove()
					var w = WINGS.grow_on(msg_player)
					if w == null:
						return
					w.flap_sounds = main.flap_sounds if main != null else []
					pair = [w, msg_player]
					wings[sender] = pair
				pair[0].set_color(_color_of(params[1]))
				pair[0].set_mode(params[0] if held_rod(msg_player) == "fire_rod" else 0)
		"_mr_blink":
			if params.size() >= 3 and _vec_ok(params[0]) and _vec_ok(params[1]) and params[0].distance_to(params[1]) < 40.0:
				blink_fx(params[0], params[1], _color_of(params[2]))
