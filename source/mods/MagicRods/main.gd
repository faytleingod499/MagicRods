extends Node

# MagicRods
# A small shop for magic fishing rods: the Lightning Rod (animated lightning), the Caster's Rod (a black rod with runes and magic circles) and the Ice Rod (a see-through ice-blue rod that
# pours icy fog). A draggable fishing-rod button
# (same look as the pet and plushie buttons) opens a menu with one row per rod. Buy puts the rod in your inventory and you
# equip it from the inventory like any other rod. Once you own it, click its name in the menu to open a color slider
# (it runs from black through the rainbow to white); the name in the menu and your rod change color as you drag. A small
# speaker button next to the Lightning Rod mutes its thunder, the one next to the Ice Rod its cracking loop. Under the slider, an RGB button makes that rod's color cycle slowly around
# the rainbow (click it again, drag the slider or press Default color to stop). While the rod is held it and its line are drawn as lightning (see
# lightning_fx.gd), and casting the line gives a lightning crack (a flash of bolts and a sound).
#
# How it fits into the game (built on Lure and ItemForge):
#  - The rod is a real item. Its item file (lightning_rod.tres) is added with Lure.add_content, so it is a proper tool with
#    its own id ("MagicRods.lightning_rod"), a name, an icon and a description. There is no FREE_UNLOCK flag, so nothing is
#    handed out: the shop's Buy button puts the item in your inventory (PlayerData._add_item).
#  - ItemForge.register_rod tells ItemForge about the rod. That is what makes other players safe: ItemForge swaps the item
#    for a vanilla rod (with a small hidden tag) in the message the game sends to the other players. Players with ItemForge
#    see the real rod, players without it see a normal rod, and nobody gets an error. The same call also hooks on_cast.
#  - ItemForge.register_sound adds the crack sound as a normal game sound; ctx.sound plays it. The Ice Rod's cracking is a
#    looping ItemForge sound (0.7.0): every game starts it in the on_equip hook and ItemForge stops it on put-away.
#  - We ask ItemForge which rod a player is holding (forge_key_of, it reads the hidden tag for other players), so this script
#    never has to look at item names.
#  - This script looks at all players a few times a second. For every held rod of ours within RANGE of the camera it adds a
#    lightning_fx.gd node under the rod scene. When the rod is put away the game frees the rod scene and our node goes with
#    it (it puts the vanilla line back on its way out).
#  - The color is shared: ItemForge's "wire_data" carries it (six hex digits) in the hidden tag, so other players with the
#    mod see the color you picked (default blue when no valid color arrives). The mute switch is only on your own screen.
#  - The game rebuilds other players' rods every few seconds, so _keep_fresh puts the lightning back every frame.
#  - Price: price (1,000,000 each), taken from PlayerData.money.
#  - Powers (speed, jump, fishing boosts, ice platforms, hover, blink, portals): powers.gd, a child node of this one.

const VERSION = "3.3.0"
const ID = "MagicRods"                       # our mod id, also the first half of every item id ("MagicRods.storm_rod")
const PREFIX = "[MagicRods] "
const FX_NAME = "MagicRodFx"
# The rods in the shop. "default_color" null = the rod starts on the slider (at DEFAULT_POSITION); a Color = the rod has its
# own default color that is not on the slider (the slider only takes over once you move it). "wire" is the method ItemForge
# asks for the color string that travels with the rod.
const RODS = [
	{"id": "lightning_rod", "name": "Lightning Rod", "fx": "res://mods/MagicRods/lightning_fx.gd", "default_color": null, "wire": "_wire_lightning"},
	{"id": "ice_rod", "name": "Ice Rod", "fx": "res://mods/MagicRods/ice_fx.gd", "default_color": Color(0.62, 0.88, 1.0), "wire": "_wire_ice"},
	{"id": "casters_rod", "name": "Caster's Rod", "fx": "res://mods/MagicRods/caster_fx.gd", "default_color": Color(0.25, 0.6, 1.0), "wire": "_wire_caster"},
	{"id": "fire_rod", "name": "Fire Rod", "fx": "res://mods/MagicRods/fire_fx.gd", "default_color": Color(1.0, 0.42, 0.06), "wire": "_wire_fire"},
]
# What each rod does while you hold it (shown when you point at its name in the menu; the powers are in powers.gd).
const POWER_TEXT = {
	"lightning_rod": "While held: 3x reel speed and catch rate, +25% experience, 10x running speed, 4x jump height.",
	"ice_rod": "While held: rain fish without rain, 3x rare fish, +25% experience, 2x jump height, ice platforms at the top of each jump and over water (they melt 15 s after you leave them).",
	"casters_rod": "While held: 2x reel speed and catch rate, +50 rod power, float half a meter up (also over water), jump in the air to blink forward, double right-click and hold to aim, let go to open a portal (two link up).",
	"fire_rod": "While held: +25% experience, extra money worth half of each fish you catch. Jump and keep holding jump to sprout fiery dragon wings and fly up fast. Let go to glide down slowly lying flat, hold again to climb, double jump to fold the wings and fall.",
}
const CONFIG_PATH = "user://magic_rods.json"
const POPUP_ID = "MAGICRODS"
const DEFAULT_POS = Vector2(16, 190)            # under the EtherPets paw (16, 140)
const SCAN_EVERY = 0.25            # seconds between looking at the players
const RANGE = 45.0                 # meters from the camera; farther rods stay normal (saves work)
const MAX_RODS = 12                # most lightning rods drawn at once (the nearest ones win)
const DEFAULT_POSITION = 0.62      # where the slider starts (blue)
const RGB_PERIOD = 30.0            # seconds for the RGB button to go once around the rainbow
const RGB_SHARE_EVERY = 2.0        # seconds between sending the cycling color to the other players

var price = 1000000                # in game money, taken from PlayerData.money on Buy
var powers = null                  # powers.gd: what each rod does while you hold it

var owned = null                   # owned.gd: remembers the rods you bought and gives back missing ones

var fx_scripts = {}                # rod id -> the effect script
var ui = {}                        # rod id -> that rod's menu parts and slider state (see _build_row)
var Lure = null
var Forge = null
var enabled = false              # true once Lure and ItemForge are found and the rods are registered
var scan = 0.0
var all_players = []             # every player at the last scan
var fresh_players = []           # the players that had lightning at the last scan (checked every frame, see _keep_fresh)
var layer
var button
var menu
var speaker
var muted = false                  # the Lightning Rod's thunder
var ice_muted = false              # the Ice Rod's cracking (you then hear it from nobody's Ice Rod)
var fire_muted = false             # the Fire Rod's crackling fire
var portal_expire = false          # Caster's Rod: your portals close 30 s after you open them (powers.gd PORTAL_LIFE)
var portal_immune = false          # Caster's Rod: other players' portals don't take you anywhere (yours still do)
const CHECKS = {
	"portal_expire": ["Portals close after 30 s", "Portals close after 30 seconds", "Each of your portals closes 30 seconds after you open it, for everyone."],
	"portal_immune": ["Ignore other players' portals", "Ignore other players' portals", "Other players' portals don't take you anywhere. Your own portals still work."],
}
var speakers = {}                  # rod id -> its speaker button (Lightning and Ice rows)
var speaker_hovers = {}
var crack_sound = ""             # the sound id ItemForge gives us for the crack
var ice_sound = ""               # the Ice Rod's looping cracking sound
var fire_sound = ""              # the Fire Rod's looping fireplace crackle
var portal_sound = ""            # the Caster's Rod portal opening (deep bass burst)
var flap_sounds = []             # the Fire Rod's fiery wing beats (three takes, picked at random)
var note
var menu_open = false
var btn_hover = false
var btn_pressed = false
var btn_dragging = false
var press_pos = Vector2()
var drag_offset = Vector2()
var locked_hud = null
var theme_applied = false
var note_until = 0.0
var clock = 0.0
var rgb_phase = 0.0                # where the rainbow is (0..1), shared by every rod that has RGB on
var rgb_ui = 0.0                   # seconds since the menu colors were last repainted for RGB
var rgb_share = 0.0                # seconds since the cycling color was last sent to the other players

# The shared shaders and textures live in Engine metadata for the whole session. Left there, they are only freed after the
# graphics system is already shut down, which crashed the game every time it was closed. Let go of them while the game is
# still shutting down in the right order.
# The game starts closing half a second before it really exits (it tells the network, removes the players, then quits).
# Take our effects off every rod right away, so nothing of ours is still being drawn or updated while that happens.
func _stop_effects():
	enabled = false
	for p in all_players:
		if not is_instance_valid(p):
			continue
		var rod = _rod_of(p)
		if rod == null or not is_instance_valid(rod):
			continue
		var fx = rod.get_node_or_null(FX_NAME)
		if fx != null and is_instance_valid(fx):
			_remove(fx)
	fresh_players = []

func _release_shared():
	_stop_effects()
	if VisualServer.is_connected("frame_pre_draw", self, "_keep_fresh"):
		VisualServer.disconnect("frame_pre_draw", self, "_keep_fresh")
	for k in Engine.get_meta_list():
		if str(k).begins_with("magicrods_"):
			Engine.remove_meta(k)

func _exit_tree():
	_release_shared()

func _notification(what):
	if what == MainLoop.NOTIFICATION_WM_QUIT_REQUEST:
		_release_shared()

func _ready():
	for d in RODS:
		fx_scripts[d["id"]] = load(d["fx"])
	# Also run _keep_fresh right before every frame is drawn, after all game code has run: when the game rebuilds a rod during
	# a frame, the plain rod (and its light gray reel) must never reach the screen even once. (_process alone can run before
	# the game's own update in the same frame.)
	VisualServer.connect("frame_pre_draw", self, "_keep_fresh")
	_build_ui()
	_load_config()
	if PlayerData.has_signal("_inventory_refresh"):
		PlayerData.connect("_inventory_refresh", self, "_refresh_rows")
	# Lure and ItemForge are loaded by the same mod loader; wait until their nodes exist
	var waited = 0
	while (Lure == null or Forge == null) and waited < 600:
		Lure = get_node_or_null("/root/SulayreLure")
		Forge = get_node_or_null("/root/ItemForge")
		if Lure == null or Forge == null:
			yield(get_tree(), "idle_frame")
			waited += 1
	if Lure == null or Forge == null:
		print(PREFIX + "Lure or ItemForge was not found, so the rods were not added.")
		return
	_register_rods()
	powers = load("res://mods/MagicRods/powers.gd").new()
	powers.name = "Powers"
	powers.main = self
	add_child(powers)
	owned = load("res://mods/MagicRods/owned.gd").new()
	owned.name = "Owned"
	owned.main = self
	add_child(owned)
	enabled = true
	print(PREFIX, VERSION, " loaded")

func _register_rods():
	# the crack: a short, loud-ish thunder snap (registered as a game sound so every player's sound manager has it)
	crack_sound = Forge.register_sound(ID, "crack", "mod://crack.ogg", {"volume_db": -4.0, "unit_size": 4.0, "max_distance": 45.0})
	# the Caster's Rod portal opening: a deep bass burst with a short dark reverb (tools/make_portal_sound.py), heard from the portal
	portal_sound = Forge.register_sound(ID, "portal_open", "mod://portal_open.ogg", {"volume_db": -2.0, "unit_size": 6.0, "max_distance": 50.0})
	# the Fire Rod's wing beats while flying up (tools/make_flap_sound.py), one per downstroke
	for n in [1, 2, 3]:
		flap_sounds.append(Forge.register_sound(ID, "fire_flap_%d" % n, "mod://fire_flap_%d.ogg" % n, {"volume_db": -6.0, "unit_size": 4.0, "max_distance": 35.0}))
	# the Ice Rod's constant cracking: quiet, close, repeats while the rod is out (ItemForge >= 0.7.0)
	ice_sound = Forge.register_sound(ID, "ice_ambience", "mod://ice_ambience.ogg", {"volume_db": -8.0, "unit_size": 2.5, "max_distance": 22.0, "loop": true})
	# the Fire Rod's low, crackling fireplace (tools/make_fire_sound.py): quiet and close, repeats while the rod is out
	fire_sound = Forge.register_sound(ID, "fire_crackle", "mod://fire_crackle.ogg", {"volume_db": -13.0, "unit_size": 2.5, "max_distance": 20.0, "loop": true})
	for d in RODS:
		Lure.add_content(ID, d["id"], "mod://" + d["id"] + ".tres", [])
		# no look is given here: the effects are ours (lightning_fx.gd, ice_fx.gd). ItemForge needs to know the rod exists
		# (network safety) and calls _on_cast on every client with the mod when a player holding the rod casts.
		# "wire_data" (ItemForge 0.2.0 and newer): our color travels with the rod so other players see the color you picked
		# "reel" (ItemForge 0.4.0 and newer): a reel built from parts (plates, knob and a small light that the effect scripts
		# tint every frame to the rod's color) and a crank that spins while a fish is reeled in
		Forge.register_rod(ID, d["id"], {"on_cast": [self, "_on_cast"], "on_equip": [self, "_on_equip"], "wire_data": [self, d["wire"]], "reel": _reel_for(d["id"])})
	if not Forge.has_method("register_reel"):
		print(PREFIX + "ItemForge is older than 0.4.0: the rods have no reel. Update ItemForge.")
	if not Forge.has_method("forge_data_of"):
		print(PREFIX + "ItemForge is older than 0.2.0: colors are not shared with other players. Update ItemForge.")

func _reel_for(rid):
	if rid == "casters_rod":
		# black metal with glowing rune-colored plates and knob
		return {"parts": {"side": "under", "size": 1.0, "body": Color(0.02, 0.02, 0.03), "plates": Color(0.25, 0.6, 1.0), "plates_glow": true,
			"handle": Color(0.02, 0.02, 0.03), "knob": Color(0.25, 0.6, 1.0), "glow": 1.4, "thread": Color(0.7, 0.85, 1.0),
			"light": {"color": Color(0.25, 0.6, 1.0), "energy": 0.3, "range": 0.5}}}
	if rid == "fire_rod":
		# dark charred metal with glowing ember plates and knob
		return {"parts": {"side": "under", "size": 1.0, "body": Color(0.1, 0.04, 0.03), "plates": Color(1.0, 0.42, 0.06), "plates_glow": true,
			"handle": Color(0.12, 0.05, 0.03), "knob": Color(1.0, 0.42, 0.06), "glow": 1.8, "thread": Color(1.0, 0.7, 0.3),
			"light": {"color": Color(1.0, 0.42, 0.06), "energy": 0.4, "range": 0.5}}}
	if rid == "ice_rod":
		# pale frosted metal with glowing ice plates and a glowing knob
		return {"parts": {"side": "under", "size": 1.0, "body": Color(0.62, 0.78, 0.9), "plates": Color(0.62, 0.88, 1.0), "plates_glow": true,
			"handle": Color(0.5, 0.68, 0.82), "knob": Color(0.62, 0.88, 1.0), "glow": 1.2, "thread": Color(0.85, 0.95, 1.0),
			"light": {"color": Color(0.62, 0.88, 1.0), "energy": 0.3, "range": 0.5}}}
	return {"parts": {"side": "under", "size": 1.0, "body": Color(0.16, 0.17, 0.2), "plates": Color(0.3, 0.75, 1.0), "plates_glow": true,
		"handle": Color(0.1, 0.1, 0.12), "knob": Color(0.3, 0.75, 1.0), "glow": 1.5, "thread": Color(0.85, 0.9, 1.0),
		"light": {"color": Color(0.3, 0.75, 1.0), "energy": 0.4, "range": 0.5}}}

func _wire_lightning():
	return _my_color("lightning_rod").to_html(false)

func _wire_ice():
	return _my_color("ice_rod").to_html(false)

func _wire_fire():
	return _my_color("fire_rod").to_html(false)

func _wire_caster():
	return _my_color("casters_rod").to_html(false)

func _color_for(player, rid):
	if player.is_in_group("controlled_player"):
		return _my_color(rid)
	if Forge != null and Forge.has_method("forge_data_of"):
		var text = str(Forge.forge_data_of(player.get("held_item")))
		if text.length() == 6 and text.is_valid_hex_number():
			return Color(text)
	return fx_scripts[rid].DEFAULT_COLOR

func _on_cast(ctx):
	var rid = _rod_id_of(ctx.player.get("held_item"))
	var rod = _rod_of(ctx.player)
	if rod != null:
		var fx = rod.get_node_or_null(FX_NAME)
		if fx != null:
			fx.crack()
	if rid == "lightning_rod" and not muted and crack_sound != "":
		ctx.sound(crack_sound)

# ---------------------------------------------------------------------------------------------------------------
# The lightning on held rods
# ---------------------------------------------------------------------------------------------------------------

func _process(delta):
	clock += delta
	_tick_rgb(delta)
	_update_button()
	if note.visible and clock > note_until:
		note.visible = false
		_place_menu()
	_keep_fresh()
	scan += delta
	if scan < SCAN_EVERY:
		return
	scan = 0.0
	_scan()

# The RGB buttons: turn the rainbow, keep your own rod on the current color every frame (the scan only runs four times a second),
# repaint the menu a few times a second, and tell the other players now and then (their copy of the rod only learns the color
# when ItemForge sends it).
func _tick_rgb(delta):
	var any = false
	for d in RODS:
		if ui[d["id"]]["rgb"]:
			any = true
	if not any:
		return
	rgb_phase = fmod(rgb_phase + delta / RGB_PERIOD, 1.0)
	rgb_ui += delta
	if rgb_ui >= 0.1:
		rgb_ui = 0.0
		for d in RODS:
			if ui[d["id"]]["rgb"]:
				_paint_row(d["id"])
				ui[d["id"]]["rgb_button"].update()
	if enabled:
		var me = null
		for p in get_tree().get_nodes_in_group("controlled_player"):
			me = p
		if me != null and is_instance_valid(me):
			var rod = _rod_of(me)
			var rid = _rod_id_of(me.get("held_item"))
			if rod != null and rid != "" and ui[rid]["rgb"]:
				var fx = rod.get_node_or_null(FX_NAME)
				if fx != null:
					fx.set_color(_my_color(rid))
				rgb_share += delta
				if rgb_share >= RGB_SHARE_EVERY:
					rgb_share = 0.0
					_share_color()

# The game rebuilds another player's rod every few seconds (it re-sends the held item and the new copy is a new scene), and
# our lightning dies with the old scene. So every frame, for the players that had lightning at the last scan, put it back at
# once if their new rod scene has none; the plain rod then shows for at most one frame instead of a quarter of a second.
func _keep_fresh():
	if not enabled:
		return
	# ItemForge puts its reel on a new rod scene in its own pre-draw step; run it first so the reel exists when we dress it
	if Forge != null and Forge.has_method("_pre_draw"):
		Forge._pre_draw()
	var cam = null
	for p in all_players:
		if not is_instance_valid(p) or p.is_queued_for_deletion():
			continue
		var rod = _rod_of(p)
		if rod == null or rod.get_node_or_null(FX_NAME) != null:
			continue
		var rid = _rod_id_of(p.get("held_item"))
		if rid == "":
			continue
		if not (p in fresh_players):
			# a rod just taken out (or a player who just arrived): dress it now instead of at the next scan, within the limits
			if fresh_players.size() >= MAX_RODS:
				continue
			if cam == null:
				cam = get_viewport().get_camera() if get_viewport() else null
			if cam != null and p.global_transform.origin.distance_to(cam.global_transform.origin) > RANGE:
				continue
			fresh_players.append(p)
		_attach(p, rod, rid)

func _attach(p, rod, rid):
	var fx = fx_scripts[rid].new()
	fx.name = FX_NAME
	fx.rod_id = rid
	rod.add_child(fx)
	fx.attach(rod, p.get("bobber_line"))
	fx.set_color(_color_for(p, rid))
	fx.call("_process", 0.0)       # build this frame's picture now (bolts, reel tint), so no plain frame is ever drawn
	return fx

# The rod scene a player holds right now, or null when they hold something else.
func _rod_of(player):
	var rod = player.get("item_scene")
	if rod == null or not is_instance_valid(rod) or rod.is_queued_for_deletion():
		return null
	if rod.get("hotspot_node") == null or not rod.has_node("fishing_rod_main/Armature/Skeleton"):
		return null
	return rod

func _rod_id_of(item):
	if typeof(item) != TYPE_DICTIONARY:
		return ""
	# your own rod carries the item id itself; other players' rods carry ItemForge's hidden tag
	var id = str(item.get("id", ""))
	for d in RODS:
		if id == _key(d["id"]):
			return d["id"]
	if Forge != null and Forge.has_method("forge_key_of"):
		var k = str(Forge.forge_key_of(item))
		for d in RODS:
			if k == _key(d["id"]):
				return d["id"]
	return ""

func _is_ours(item):
	return _rod_id_of(item) != ""

func _scan():
	if not enabled:
		return
	var cam = get_viewport().get_camera() if get_viewport() else null
	var cam_pos = cam.global_transform.origin if cam else Vector3.ZERO
	_clean_old_rods()
	all_players = get_tree().get_nodes_in_group("player")
	var wanted = []            # [distance, player, rod, existing fx] for rods that should have lightning
	for p in get_tree().get_nodes_in_group("player"):
		if not is_instance_valid(p) or p.is_queued_for_deletion():
			continue
		var rod = _rod_of(p)
		if p.is_in_group("controlled_player"):
			_report(p, rod)
		if rod == null:
			continue
		var existing = rod.get_node_or_null(FX_NAME)
		var d = p.global_transform.origin.distance_to(cam_pos) if cam else 0.0
		var rid = _rod_id_of(p.get("held_item"))
		if rid == "" or d > RANGE:
			if existing: _remove(existing)
			continue
		if existing and existing.rod_id != rid:
			_remove(existing)
			existing = null
		wanted.append([d, p, rod, existing, rid])
	wanted.sort_custom(self, "_by_distance")
	var fresh = []
	for i in range(wanted.size()):
		var w = wanted[i]
		if i >= MAX_RODS:
			if w[3]: _remove(w[3])
			continue
		var fx = w[3]
		if fx == null:
			fx = _attach(w[1], w[2], w[4])
		# your own rod wears the color you picked; other players' rods wear the color they sent (default if none)
		fx.set_color(_color_for(w[1], w[4]))
		fresh.append(w[1])
	fresh_players = fresh

# One log line each time your held item changes, so a rod that shows no lightning can be diagnosed from the game log.
var last_report = ""
func _report(p, rod):
	var held = p.get("held_item")
	if typeof(held) != TYPE_DICTIONARY:
		return
	var line = "held id='" + str(held.get("id", "")) + "' name='" + str(held.get("custom_name", "")) + "' ours=" + str(_is_ours(held)) + " rod_scene=" + str(rod != null) + " has_fx=" + str(rod != null and rod.get_node_or_null(FX_NAME) != null)
	if line != last_report:
		last_report = line
		print(PREFIX, line)

# 1.x sold plain simple rods renamed "Storm Lightning Rod" and so on. They stay in the save for ever and get no lightning
# any more, so they are removed from the inventory once (only items with exactly these names; the mod sells none of them now).
const OLD_NAMES = ["Storm Lightning Rod", "Violet Lightning Rod", "Golden Lightning Rod", "Toxic Lightning Rod"]
var cleaned = 0
func _clean_old_rods():
	var found = []
	for item in PlayerData.inventory:
		if typeof(item) == TYPE_DICTIONARY and str(item.get("custom_name", "")) in OLD_NAMES and str(item.get("id", "")).begins_with("fishing_rod"):
			found.append(item.get("ref", 0))
	if found.empty():
		return
	for ref in found:
		PlayerData._remove_item(ref, true, false, true)
	cleaned += found.size()
	PlayerData.emit_signal("_inventory_refresh")
	PlayerData.emit_signal("_hotbar_refresh")
	print(PREFIX, "removed ", found.size(), " old renamed rod(s) from the inventory")

func _by_distance(a, b):
	return a[0] < b[0]

func _remove(fx):
	fx.detach()
	fx.get_parent().remove_child(fx)
	fx.queue_free()

# ---------------------------------------------------------------------------------------------------------------
# Buying
# ---------------------------------------------------------------------------------------------------------------

func _key(rid):
	return ID + "." + rid

func _def(rid):
	for d in RODS:
		if d["id"] == rid:
			return d
	return RODS[0]

func _owned(rid):
	for item in PlayerData.inventory:
		if str(item.get("id", "")) == _key(rid):
			return true
	return false

# 1000000 -> "$1,000,000"
func _money(n):
	var t = str(int(n))
	var out = ""
	while t.length() > 3:
		out = "," + t.right(t.length() - 3) + out
		t = t.left(t.length() - 3)
	return "$" + t + out

func _buy(rid):
	if not enabled or _owned(rid):
		return
	if price > 0 and PlayerData.money < price:
		_note("Not enough money")
		return
	var ref = PlayerData._add_item(_key(rid), -1, 1.0, 0, [], false)
	if not (ref is int) or ref == -1:
		_note("Could not add the rod")
		return
	if price > 0:
		PlayerData.money -= price
	owned.remember()
	_note("Added! Click the name to pick a color")
	_refresh_rows()

# ---------------------------------------------------------------------------------------------------------------
# The color slider: black on the left, the rainbow in the middle, white on the right
# ---------------------------------------------------------------------------------------------------------------

func _bar_color(v):
	if v <= 0.04:
		return Color(0, 0, 0)
	if v < 0.10:
		return Color(0, 0, 0).linear_interpolate(Color.from_hsv(0.0, 1.0, 1.0), (v - 0.04) / 0.06)
	if v <= 0.90:
		return Color.from_hsv((v - 0.10) / 0.80 * 0.83, 1.0, 1.0)
	if v < 0.96:
		return Color.from_hsv(0.83, 1.0, 1.0).linear_interpolate(Color(1, 1, 1), (v - 0.90) / 0.06)
	return Color(1, 1, 1)

func _my_color(rid):
	var s = ui[rid]
	var d = _def(rid)
	if s["rgb"]:
		return Color.from_hsv(rgb_phase, 1.0, 1.0)
	if d["default_color"] != null and not s["custom"]:
		return d["default_color"]
	return _bar_color(s["value"])

func _draw_bar(rid):
	var s = ui[rid]
	var bar = s["bar"]
	var size = bar.rect_size
	var step = 2.0
	var x = 0.0
	while x < size.x:
		bar.draw_rect(Rect2(x, 3, step + 0.5, size.y - 6), _bar_color((x + step * 0.5) / size.x))
		x += step
	bar.draw_rect(Rect2(0, 3, size.x, size.y - 6), Color(1, 1, 1, 0.55), false)
	if s["rgb"] or (_def(rid)["default_color"] != null and not s["custom"]):
		return                                  # cycling, or on the rod's own default color: no handle until you move the slider
	var mx = clamp(s["value"], 0.0, 1.0) * size.x
	bar.draw_rect(Rect2(mx - 3, 0, 6, size.y), Color(1, 1, 1, 0.95))
	bar.draw_rect(Rect2(mx - 3, 0, 6, size.y), Color(0, 0, 0, 0.7), false)

func _on_bar_input(event, rid):
	var s = ui[rid]
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT:
		s["drag"] = event.pressed
		if event.pressed:
			_set_bar(event.position.x, rid)
		else:
			_save_config()
			_share_color()
		s["bar"].accept_event()
	elif event is InputEventMouseMotion and s["drag"]:
		_set_bar(event.position.x, rid)
		s["bar"].accept_event()

func _set_bar(x, rid):
	var s = ui[rid]
	s["value"] = clamp(x / max(1.0, s["bar"].rect_size.x), 0.0, 1.0)
	s["custom"] = true
	s["rgb"] = false                  # moving the slider stops the cycling
	s["rgb_button"].update()
	_apply_color(rid)

func _apply_color(rid):
	_paint_row(rid)
	ui[rid]["bar"].update()
	scan = SCAN_EVERY               # let the held rod pick the color up on the next frame

# The menu's own colors (the little square and the name) for one rod.
func _paint_row(rid):
	var s = ui[rid]
	var c = _my_color(rid)
	s["swatch"].color = c
	var dark = max(c.r, max(c.g, c.b)) < 0.3          # black on the dark glass could not be read: give the name a light backing
	for k in ["font_color", "font_color_hover", "font_color_pressed", "font_color_disabled"]:
		s["name_button"].add_color_override(k, c)
	var back = _glass(Color(0.85, 0.9, 1.0, 0.8), Color(1, 1, 1, 0.6), 6, 0) if dark else StyleBoxEmpty.new()
	for k in ["normal", "hover", "pressed", "disabled"]:
		s["name_button"].add_stylebox_override(k, back)

func _reset_color(rid):
	var s = ui[rid]
	s["value"] = DEFAULT_POSITION
	s["custom"] = false
	s["rgb"] = false
	s["rgb_button"].update()
	_apply_color(rid)
	s["bar"].update()
	_save_config()
	_share_color()

# Tell the other players the color right away (otherwise they get it with the game's next resend, a few seconds later).
func _share_color():
	if Forge != null and Forge.has_method("refresh_held"):
		Forge.refresh_held()

func _toggle_rgb(rid):
	var s = ui[rid]
	s["rgb"] = not s["rgb"]
	s["rgb_button"].update()
	_apply_color(rid)
	_save_config()
	_share_color()

func _on_rgb_hover(on, rid):
	ui[rid]["rgb_hover"] = on
	ui[rid]["rgb_button"].update()

func _on_rgb_input(event, rid):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
		ui[rid]["rgb_button"].accept_event()
		_toggle_rgb(rid)

# "RGB" with each letter in a different rainbow color; the border and fill glow while the cycling is on.
func _draw_rgb(rid):
	var s = ui[rid]
	var b = s["rgb_button"]
	var r = Rect2(Vector2(), b.rect_size)
	var on = s["rgb"]
	var hot = s["rgb_hover"]
	var fill = Color(1, 1, 1, 0.30) if on else (Color(0.3, 1.0, 1.0, 0.30) if hot else Color(0.2, 0.9, 0.95, 0.16))
	var edge = Color(1, 1, 1, 0.95) if on else (Color(0.8, 1.0, 1.0, 0.8) if hot else Color(0.55, 1.0, 1.0, 0.5))
	b.draw_style_box(_glass(fill, edge, 8, 0), r)
	var font = b.get_font("font", "Label")
	var k = (r.size.y - 4.0) / font.get_height()
	_fit_width(b, font.get_string_size("RGB").x * k + 20.0)
	var x = (r.size.x - font.get_string_size("RGB").x * k) * 0.5
	var base_y = (r.size.y - font.get_height() * k) * 0.5 + font.get_ascent() * k
	b.draw_set_transform(Vector2(x, base_y), 0.0, Vector2(k, k))
	var letters = ["R", "G", "B"]
	var hues = [0.0, 0.33, 0.62]
	var pen = 0.0
	for i in range(3):
		var h = hues[i]
		if on:
			h = fmod(rgb_phase + i * 0.12, 1.0)
		var lc = Color.from_hsv(h, 0.85, 1.0)
		b.draw_string(font, Vector2(pen, 0), letters[i], lc)
		b.draw_string(font, Vector2(pen + 0.9, 0), letters[i], lc)      # drawn twice, slightly apart: a bolder, easier to read letter
		pen += font.get_string_size(letters[i]).x
	b.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# --- Caster's Rod checkboxes ---
func _on_check_hover(on, key):
	var ck = ui["casters_rod"]["checks"][key]
	ck.set_meta("hover", on)
	ck.update()

func _on_check_input(event, key):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
		ui["casters_rod"]["checks"][key].accept_event()
		_toggle_check(key)

func _toggle_check(key):
	set(key, not get(key))
	if key == "portal_expire" and portal_expire and powers != null:
		powers.restart_portal_timers()        # portals already open get their 30 seconds from now
	ui["casters_rod"]["checks"][key].update()
	_save_config()

# A glass box (ticked while on) and the setting's name beside it.
func _draw_check(key):
	var ck = ui["casters_rod"]["checks"][key]
	var on = get(key)
	var hot = ck.get_meta("hover")
	var font = ck.get_font("font", "Label")
	var text = CHECKS[key][0]
	var box = 18.0
	var tw = font.get_string_size(text).x
	_fit_width(ck, box + 8.0 + tw + 4.0)
	var by = (ck.rect_size.y - box) * 0.5
	var r = Rect2(Vector2(0, by), Vector2(box, box))
	var fill = Color(0.3, 1.0, 1.0, 0.30) if hot else Color(0.2, 0.9, 0.95, 0.16)
	var edge = Color(1, 1, 1, 0.95) if on else (Color(0.8, 1.0, 1.0, 0.8) if hot else Color(0.55, 1.0, 1.0, 0.5))
	ck.draw_style_box(_glass(fill, edge, 5, 0), r)
	if on:
		var a = Vector2(4.0, by + box * 0.52)
		var b = Vector2(7.5, by + box - 4.5)
		var c = Vector2(box - 3.5, by + 4.0)
		ck.draw_line(a, b, Color(1, 1, 1), 2.5, true)
		ck.draw_line(b, c, Color(1, 1, 1), 2.5, true)
	var base_y = (ck.rect_size.y - font.get_height()) * 0.5 + font.get_ascent()
	ck.draw_string(font, Vector2(box + 8.0, base_y), text, Color(1, 1, 1) if on or hot else Color(0.75, 0.95, 1.0))

func _on_clear_hover(on):
	var b = ui["casters_rod"]["clear_button"]
	b.set_meta("hover", on)
	b.update()

func _on_clear_input(event):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
		ui["casters_rod"]["clear_button"].accept_event()
		var n = powers.clear_my_portals() if powers != null else 0
		_note("Your portals are closed" if n > 0 else "You have no open portals")

# Like the Default color button.
func _draw_clear():
	var b = ui["casters_rod"]["clear_button"]
	var r = Rect2(Vector2(), b.rect_size)
	if b.get_meta("hover"):
		b.draw_style_box(_glass(Color(0.3, 1.0, 1.0, 0.30), Color(0.8, 1.0, 1.0, 0.8), 8, 0), r)
	else:
		b.draw_style_box(_glass(Color(0.2, 0.9, 0.95, 0.16), Color(0.55, 1.0, 1.0, 0.5), 8, 0), r)
	var font = b.get_font("font", "Label")
	var txt = "Clear my portals"
	var k = (r.size.y - 4.0) / font.get_height()
	var w = font.get_string_size(txt).x * k
	_fit_width(b, w + 20.0)
	var base_y = (r.size.y - font.get_height() * k) * 0.5 + font.get_ascent() * k
	b.draw_set_transform(Vector2((r.size.x - w) * 0.5, base_y), 0.0, Vector2(k, k))
	b.draw_string(font, Vector2.ZERO, txt, Color(1, 1, 1))
	b.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _toggle_slider(rid):
	if not _owned(rid):
		_note("Buy the rod first, then click its name to pick a color")
		return
	var row = ui[rid]["slider_row"]
	row.visible = not row.visible
	_place_menu()
	call_deferred("_place_menu")

func _toggle_sound(rid = "lightning_rod"):
	if rid == "ice_rod":
		ice_muted = not ice_muted
		_apply_sound()
	elif rid == "fire_rod":
		fire_muted = not fire_muted
		_apply_sound()
	else:
		muted = not muted
	speakers[rid].update()
	_save_config()

func _is_muted(rid):
	if rid == "ice_rod": return ice_muted
	if rid == "fire_rod": return fire_muted
	return muted

# The looping sounds: rod id -> [sound id, muted]
func _loops():
	return {"ice_rod": [ice_sound, ice_muted], "fire_rod": [fire_sound, fire_muted]}

# The Ice Rod's cracking and the Fire Rod's crackle (ItemForge looping sounds, in each player's sound manager): your mute
# switch stops it on every such rod you can hear, and starts it again for everyone holding one when you unmute. Only on
# your own game.
func _apply_sound():
	var loops = _loops()
	for rid in loops.keys():
		var id = loops[rid][0]
		if id == "":
			continue
		for p in get_tree().get_nodes_in_group("player"):
			if not is_instance_valid(p):
				continue
			var sm = p.get_node_or_null("sound_manager")
			var a = sm.get_node_or_null(id) if sm != null else null
			if a == null:
				continue
			if loops[rid][1]:
				a.stop()
			elif _rod_id_of(p.get("held_item")) == rid and not a.playing:
				a.play()

# ItemForge hook (runs on every player's game, for every player who takes out one of our rods; effects stay local).
func _on_equip(ctx):
	var loop = _loops().get(_rod_id_of(ctx.player.get("held_item")))
	if loop != null and loop[0] != "" and not loop[1]:
		ctx.sound(loop[0])        # a looping sound: ItemForge stops it when the rod is put away

func _on_reset_hover(on, rid):
	ui[rid]["reset_hover"] = on
	ui[rid]["reset_button"].update()

func _on_reset_input(event, rid):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
		ui[rid]["reset_button"].accept_event()
		_reset_color(rid)

# Make a drawn button exactly as wide as its text needs (the first draw measures the text and the menu then re-fits).
func _fit_width(b, want):
	if abs(b.rect_min_size.x - want) > 0.5:
		b.rect_min_size = Vector2(want, b.rect_min_size.y)
		b.rect_size = Vector2(want, b.rect_size.y)
		call_deferred("_place_menu")

func _draw_reset(rid):
	var reset_button = ui[rid]["reset_button"]
	var r = Rect2(Vector2(), reset_button.rect_size)
	if ui[rid]["reset_hover"]:
		reset_button.draw_style_box(_glass(Color(0.3, 1.0, 1.0, 0.30), Color(0.8, 1.0, 1.0, 0.8), 8, 0), r)
	else:
		reset_button.draw_style_box(_glass(Color(0.2, 0.9, 0.95, 0.16), Color(0.55, 1.0, 1.0, 0.5), 8, 0), r)
	# draw the text scaled to the button's height (works for any font); the button itself is only as wide as the text
	var font = reset_button.get_font("font", "Label")
	var txt = "Default color"
	var k = (r.size.y - 4.0) / font.get_height()
	var w = font.get_string_size(txt).x * k
	_fit_width(reset_button, w + 20.0)
	var base_y = (r.size.y - font.get_height() * k) * 0.5 + font.get_ascent() * k
	reset_button.draw_set_transform(Vector2((r.size.x - w) * 0.5, base_y), 0.0, Vector2(k, k))
	reset_button.draw_string(font, Vector2.ZERO, txt, Color(1, 1, 1))
	reset_button.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _on_speaker_hover(on, rid = "lightning_rod"):
	speaker_hovers[rid] = on
	speakers[rid].update()

func _on_speaker_input(event, rid = "lightning_rod"):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
		_toggle_sound(rid)
		speakers[rid].accept_event()

# A small speaker, drawn around the middle of its button; crossed out with a red slash while the sound is muted.
func _draw_speaker(rid = "lightning_rod"):
	var speaker = speakers[rid]
	var muted = _is_muted(rid)
	var c = Color(1, 1, 1, 0.95) if not muted else Color(1, 1, 1, 0.6)
	if speaker_hovers.get(rid, false):
		speaker.draw_style_box(_glass(Color(0.3, 1.0, 1.0, 0.30), Color(0.8, 1.0, 1.0, 0.8), 8, 0), Rect2(Vector2(), speaker.rect_size))
	else:
		speaker.draw_style_box(_glass(Color(0.2, 0.9, 0.95, 0.16), Color(0.55, 1.0, 1.0, 0.5), 8, 0), Rect2(Vector2(), speaker.rect_size))
	var m = speaker.rect_size * 0.5 + Vector2(0.5, 0)       # the middle of the button (the icon is 16 wide, 14 tall)
	var body = PoolVector2Array([Vector2(-8, -3), Vector2(-4, -3), Vector2(0, -7), Vector2(0, 7), Vector2(-4, 3), Vector2(-8, 3)])
	for k in range(body.size()):
		body[k] += m
	speaker.draw_colored_polygon(body, c)
	if not muted:
		speaker.draw_arc(m, 4.0, -0.9, 0.9, 8, c, 1.5, true)
		speaker.draw_arc(m, 7.5, -0.9, 0.9, 10, c, 1.5, true)
	else:
		speaker.draw_line(m + Vector2(-7, 7), m + Vector2(7, -7), Color(1.0, 0.35, 0.35, 0.95), 2.2, true)

# ---------------------------------------------------------------------------------------------------------------
# The button and the menu (same glass look as the EtherPets paw and the Plushie bear)
# ---------------------------------------------------------------------------------------------------------------

func _build_ui():
	layer = CanvasLayer.new()
	layer.layer = 3
	add_child(layer)

	button = Control.new()
	button.rect_size = Vector2(34, 34)
	button.rect_min_size = Vector2(34, 34)
	button.rect_position = DEFAULT_POS
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.visible = false
	button.connect("draw", self, "_draw_button")
	button.connect("gui_input", self, "_on_button_input")
	button.connect("mouse_entered", self, "_on_button_hover", [true])
	button.connect("mouse_exited", self, "_on_button_hover", [false])
	layer.add_child(button)
	_add_tooltip(button, "Magic Rods", "Click to open the rod shop. Drag to move this button")

	menu = PanelContainer.new()
	menu.visible = false
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	menu.add_stylebox_override("panel", _glass(Color(0.06, 0.12, 0.18, 0.75), Color(0.55, 1.0, 1.0, 0.45), 10, 6))
	layer.add_child(menu)

	var margin = MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_constant_override("margin_" + side, 8)
	menu.add_child(margin)
	var column = VBoxContainer.new()
	column.add_constant_override("separation", 6)
	column.rect_min_size = Vector2(270, 0)
	margin.add_child(column)

	var head = HBoxContainer.new()
	column.add_child(head)
	var title = Label.new()
	title.text = "Magic Rods"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_color_override("font_color", Color(0.75, 0.95, 1.0))
	head.add_child(title)
	var close = Button.new()
	close.text = "x"
	close.focus_mode = Control.FOCUS_NONE
	close.connect("pressed", self, "_set_menu", [false])
	_glass_button(close)
	head.add_child(close)

	column.add_child(_small_label("Buy a rod, then equip it from your inventory"))

	for d in RODS:
		_build_row(column, d)
	for d in RODS:
		_apply_color(d["id"])

	note = _small_label("")
	note.visible = false
	column.add_child(note)

func _small_label(text):
	var l = Label.new()
	l.autowrap = true
	l.rect_min_size = Vector2(270, 0)
	l.text = text
	l.add_color_override("font_color", Color(0.75, 0.95, 1.0))
	return l

func _note(text):
	note.text = text
	note.visible = true
	note_until = clock + 3.0
	_place_menu()

func _refresh_rows():
	for d in RODS:
		var s = ui[d["id"]]
		var owned = _owned(d["id"])
		s["buy_button"].text = "Owned" if owned else "Buy"
		s["buy_button"].disabled = owned
		if not owned:
			s["slider_row"].visible = false
		_add_tooltip(s["name_button"], d["name"], (POWER_TEXT.get(d["id"], "") + "\n\n" + ("Click to change the color." if owned else "Buy the rod to change its color.")).strip_edges())

# The fishing rod icon, white like the paw and the bear: a bent rod, a reel, and a line with a hook and a bobber.
func _draw_button():
	var box = button.rect_size
	var fill = Color(0.3, 1.0, 1.0, 0.30 if btn_hover else 0.16)
	if menu_open:
		fill = Color(0.3, 1.0, 1.0, 0.45)
	button.draw_style_box(_glass(fill, Color(0.55, 1.0, 1.0, 0.8 if btn_hover else 0.5), 8, 0), Rect2(Vector2(), box))
	var c = Color(1, 1, 1, 0.95)
	var dark = Color(0.06, 0.12, 0.18, 0.95)
	var soft = Color(0.75, 0.95, 1.0, 0.95)
	# the rod: handle at the bottom left, a gentle bend up to the tip at the top right
	var rod = [Vector2(7.5, 27.5), Vector2(13, 21.5), Vector2(19, 14.5), Vector2(24, 9.5), Vector2(27.5, 8.0)]
	button.draw_polyline(rod, c, 2.4, true)
	button.draw_line(Vector2(6.0, 29.0), Vector2(10.5, 24.2), c, 4.2, true)       # the grip
	button.draw_circle(Vector2(14.2, 25.0), 3.6, c)                               # the reel
	button.draw_circle(Vector2(14.2, 25.0), 1.4, dark)
	# the line from the tip, a hook, and a bobber
	button.draw_line(Vector2(27.5, 8.0), Vector2(27.5, 19.0), soft, 1.2, true)
	button.draw_circle(Vector2(27.5, 21.2), 2.6, c)
	button.draw_circle(Vector2(27.5, 21.9), 1.0, dark)

func _on_button_hover(inside):
	btn_hover = inside
	button.update()

func _on_button_input(event):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and event.pressed:
		btn_pressed = true
		btn_dragging = false
		press_pos = event.global_position
		drag_offset = button.rect_position - press_pos
		button.accept_event()

func _input(event):
	if btn_pressed:
		if event is InputEventMouseMotion:
			if not btn_dragging and event.position.distance_to(press_pos) > 4.0:
				btn_dragging = true
			if btn_dragging:
				var area = get_viewport().get_visible_rect().size
				var pos = event.position + drag_offset
				pos.x = clamp(pos.x, 0, max(0, area.x - button.rect_size.x))
				pos.y = clamp(pos.y, 0, max(0, area.y - button.rect_size.y))
				button.rect_position = pos
				_place_menu()
		elif event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
			btn_pressed = false
			if btn_dragging:
				btn_dragging = false
				_save_config()
			else:
				_set_menu(not menu_open)
		return
	if event is InputEventKey and event.pressed and not event.echo and event.scancode == KEY_ESCAPE and menu_open:
		_set_menu(false)
		get_tree().set_input_as_handled()

func _get_hud():
	var list = get_tree().get_nodes_in_group("controlled_player")
	if list.empty():
		return null
	var hud = list[0].get("hud")
	if hud == null or not is_instance_valid(hud):
		return null
	return hud

# The button only shows while you are playing and nothing else (a game window, the options, another mod's menu) is open.
func _update_button():
	var hud = _get_hud()
	var show = enabled and hud != null
	if show:
		if hud.get("menu") != 0 or hud.get("hud_hidden") == true:
			show = false
		var popups = hud.get("popups")
		if typeof(popups) == TYPE_ARRAY:
			for entry in popups:
				if entry != POPUP_ID:
					show = false
		var options = get_node_or_null("/root/OptionsMenu")
		if options != null and options.get("open") == true:
			show = false
	if show and not theme_applied:
		theme_applied = true
		var main = hud.get_node_or_null("main")
		if main != null and main.theme != null:
			button.theme = main.theme
			menu.theme = main.theme
	if not show and menu_open:
		_set_menu(false)
	if not show:
		btn_pressed = false
		btn_dragging = false
	button.visible = show

func _set_menu(open):
	if menu_open == open:
		return
	menu_open = open
	menu.visible = open
	button.update()
	if open:
		note.visible = false
		_refresh_rows()
		_place_menu()
		call_deferred("_place_menu")
		_lock_hud()
	else:
		_unlock_hud()
		_save_config()

func _place_menu():
	if not menu.visible:
		return
	var area = get_viewport().get_visible_rect().size
	menu.rect_size = Vector2()
	var size = menu.get_combined_minimum_size()
	menu.rect_size = size
	var gap = 6.0
	var pos = button.rect_position + Vector2(button.rect_size.x + gap, 0)
	if pos.x + size.x > area.x:
		pos.x = button.rect_position.x - size.x - gap       # no room on the right: open on the button's left
	pos.x = clamp(pos.x, 0, max(0, area.x - size.x))
	pos.y = clamp(pos.y, 0, max(0, area.y - size.y))
	menu.rect_position = pos

# While the menu is open the game treats it like one of its own windows: the mouse is free and the keys don't move you.
func _lock_hud():
	var hud = _get_hud()
	if hud == null:
		return
	var popups = hud.get("popups")
	if typeof(popups) == TYPE_ARRAY and not popups.has(POPUP_ID):
		popups.append(POPUP_ID)
	locked_hud = hud

func _unlock_hud():
	if locked_hud != null and is_instance_valid(locked_hud):
		var popups = locked_hud.get("popups")
		if typeof(popups) == TYPE_ARRAY:
			popups.erase(POPUP_ID)
	locked_hud = null

# ---------------------------------------------------------------------------------------------------------------
# Look and feel helpers (copied from the other mods so everything matches)
# ---------------------------------------------------------------------------------------------------------------

# The game's own hover box (a title and a wrapped text), the same as in our other mods. Calling it again on the same
# control updates the text instead of adding a second box.
func _add_tooltip(control, header, body):
	var old = control.get_meta("magicrods_tip") if control.has_meta("magicrods_tip") else null
	if old != null and is_instance_valid(old):
		old.header = "[color=#6a4420]" + header + "[/color]"
		old.body = body
		return old
	var path = "res://Scenes/Singletons/Tooltips/tooltip_node.tscn"
	var scene = load(path) if ResourceLoader.exists(path) else null
	if scene == null or get_node_or_null("/root/Tooltip") == null:
		control.hint_tooltip = header
		return null
	var tip = scene.instance()
	tip.header = "[color=#6a4420]" + header + "[/color]"
	tip.body = body
	tip.mouse_filter = Control.MOUSE_FILTER_PASS
	control.add_child(tip)
	control.set_meta("magicrods_tip", tip)
	return tip

func _glass(fill, edge, radius, shadow):
	var box = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.shadow_color = Color(0, 0, 0, 0.3)
	box.shadow_size = shadow
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 3
	box.content_margin_bottom = 3
	return box

func _glass_button(b):
	var edge = Color(0.55, 1.0, 1.0, 0.5)
	b.add_stylebox_override("normal", _glass(Color(0.2, 0.9, 0.95, 0.16), edge, 8, 0))
	b.add_stylebox_override("hover", _glass(Color(0.3, 1.0, 1.0, 0.30), Color(0.8, 1.0, 1.0, 0.8), 8, 0))
	b.add_stylebox_override("pressed", _glass(Color(0.3, 1.0, 1.0, 0.45), Color(0.8, 1.0, 1.0, 0.9), 8, 0))
	b.add_stylebox_override("disabled", _glass(Color(0.5, 0.5, 0.5, 0.12), Color(0.7, 0.7, 0.7, 0.25), 8, 0))
	b.add_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_color_override("font_color", Color(1, 1, 1))
	b.add_color_override("font_color_hover", Color(1, 1, 1))
	b.add_color_override("font_color_pressed", Color(1, 1, 1))
	b.add_color_override("font_color_disabled", Color(1, 1, 1, 0.4))

# ---------------------------------------------------------------------------------------------------------------
# Saving (only where the button sits)
# ---------------------------------------------------------------------------------------------------------------

func _save_config():
	var file = File.new()
	if file.open(CONFIG_PATH, File.WRITE) == OK:
		var colors = {}
		var customs = {}
		var rgbs = {}
		for d in RODS:
			rgbs[d["id"]] = ui[d["id"]]["rgb"]
			colors[d["id"]] = ui[d["id"]]["value"]
			customs[d["id"]] = ui[d["id"]]["custom"]
		# "color" is the Lightning Rod's slider, as in versions before 2.5 (so an older copy still reads it)
		file.store_string(to_json({"x": button.rect_position.x, "y": button.rect_position.y, "color": ui["lightning_rod"]["value"], "colors": colors, "custom": customs, "rgb": rgbs, "muted": muted, "ice_muted": ice_muted, "fire_muted": fire_muted, "portal_expire": portal_expire, "portal_immune": portal_immune}))
		file.close()

func _load_config():
	var file = File.new()
	if not file.file_exists(CONFIG_PATH) or file.open(CONFIG_PATH, File.READ) != OK:
		return
	var data = parse_json(file.get_as_text())
	file.close()
	if typeof(data) != TYPE_DICTIONARY:
		return
	if data.has("x") and data.has("y"):
		button.rect_position = Vector2(float(data["x"]), float(data["y"]))
	if data.has("color"):
		ui["lightning_rod"]["value"] = clamp(float(data["color"]), 0.0, 1.0)
	var colors = data.get("colors", {})
	var customs = data.get("custom", {})
	var rgbs = data.get("rgb", {})
	for d in RODS:
		var rid = d["id"]
		if typeof(colors) == TYPE_DICTIONARY and colors.has(rid):
			ui[rid]["value"] = clamp(float(colors[rid]), 0.0, 1.0)
		if typeof(customs) == TYPE_DICTIONARY and customs.has(rid):
			ui[rid]["custom"] = bool(customs[rid])
		if typeof(rgbs) == TYPE_DICTIONARY and rgbs.has(rid):
			ui[rid]["rgb"] = bool(rgbs[rid])
		_apply_color(rid)
	muted = bool(data.get("muted", false))
	ice_muted = bool(data.get("ice_muted", false))
	fire_muted = bool(data.get("fire_muted", false))
	portal_expire = bool(data.get("portal_expire", false))
	portal_immune = bool(data.get("portal_immune", false))
	if ui.has("casters_rod") and ui["casters_rod"].has("checks"):
		for k in ui["casters_rod"]["checks"].keys():
			ui["casters_rod"]["checks"][k].update()
	for k in speakers.keys():
		speakers[k].update()
	_apply_sound()


# One row of the shop: [speaker (first rod only)] [swatch] [name] [price] [Buy], and under it the color slider with its
# Default color button (hidden until you click the name of a rod you own).
func _build_row(column, d):
	var rid = d["id"]
	var s = {"value": DEFAULT_POSITION, "custom": false, "rgb": false, "drag": false, "reset_hover": false, "rgb_hover": false}
	ui[rid] = s
	var row = HBoxContainer.new()
	row.add_constant_override("separation", 8)
	column.add_child(row)
	if rid == "lightning_rod" or rid == "ice_rod" or rid == "fire_rod":
		# a plain Control, not a Button: a Button is never smaller than one line of text, which made it tall and narrow
		var speaker = Control.new()
		speaker.rect_min_size = Vector2(28, 28)
		speaker.mouse_filter = Control.MOUSE_FILTER_STOP
		speaker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		speaker.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var tip = _add_tooltip(speaker, {"lightning_rod": "Thunder", "ice_rod": "Ice cracking", "fire_rod": "Fire crackling"}[rid], "Click to turn this sound on or off. Only for you: other players still hear it.")
		if tip != null:
			# the hover box covers the speaker, so its enter/exit light the speaker up instead
			tip.connect("_entered", self, "_on_speaker_hover", [true, rid])
			tip.connect("_exit", self, "_on_speaker_hover", [false, rid])
		speaker.connect("gui_input", self, "_on_speaker_input", [rid])
		speaker.connect("mouse_entered", self, "_on_speaker_hover", [true, rid])
		speaker.connect("mouse_exited", self, "_on_speaker_hover", [false, rid])
		speaker.connect("draw", self, "_draw_speaker", [rid])
		row.add_child(speaker)
		speakers[rid] = speaker
		if rid == "lightning_rod":
			self.speaker = speaker
	else:
		var gap = Control.new()                       # keeps the swatches in line (this rod has no sound button)
		gap.rect_min_size = Vector2(28, 28)
		row.add_child(gap)
	var swatch = ColorRect.new()
	swatch.rect_min_size = Vector2(12, 12)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(swatch)
	var name_button = Button.new()
	name_button.text = d["name"]
	name_button.align = Button.ALIGN_LEFT
	name_button.focus_mode = Control.FOCUS_NONE
	name_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_tooltip(name_button, d["name"], "Click to change the color.")
	name_button.connect("pressed", self, "_toggle_slider", [rid])
	row.add_child(name_button)
	var price_label = Label.new()
	price_label.text = "free" if price <= 0 else _money(price)
	price_label.rect_min_size = Vector2(40, 0)
	price_label.align = Label.ALIGN_RIGHT
	price_label.add_color_override("font_color", Color(0.75, 0.95, 1.0))
	row.add_child(price_label)
	var buy_button = Button.new()
	buy_button.text = "Buy"
	buy_button.rect_min_size = Vector2(76, 0)
	buy_button.focus_mode = Control.FOCUS_NONE
	buy_button.connect("pressed", self, "_buy", [rid])
	_glass_button(buy_button)
	row.add_child(buy_button)

	# the color slider, shown when you click the rod's name (only once you own the rod)
	var slider_row = VBoxContainer.new()
	slider_row.add_constant_override("separation", 4)
	slider_row.visible = false
	column.add_child(slider_row)
	var bar = Control.new()
	bar.rect_min_size = Vector2(250, 20)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.connect("draw", self, "_draw_bar", [rid])
	bar.connect("gui_input", self, "_on_bar_input", [rid])
	slider_row.add_child(bar)
	var reset_button = Control.new()                   # a plain Control: a Button is never thinner than one text line
	reset_button.rect_min_size = Vector2(90, 24)       # fitted to the text on the first draw (_fit_width)
	reset_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER     # centered under the slider
	reset_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_add_tooltip(reset_button, "Default color", "Put the rod back to its normal color.")
	reset_button.connect("gui_input", self, "_on_reset_input", [rid])
	reset_button.connect("mouse_entered", self, "_on_reset_hover", [true, rid])
	reset_button.connect("mouse_exited", self, "_on_reset_hover", [false, rid])
	reset_button.connect("draw", self, "_draw_reset", [rid])
	var buttons = HBoxContainer.new()                  # Default color and RGB side by side, centered under the slider
	buttons.add_constant_override("separation", 8)
	buttons.alignment = BoxContainer.ALIGN_CENTER
	slider_row.add_child(buttons)
	buttons.add_child(reset_button)
	var rgb_button = Control.new()
	rgb_button.rect_min_size = Vector2(44, 24)         # fitted to the text on the first draw (_fit_width)
	rgb_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rgb_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_add_tooltip(rgb_button, "RGB", "Cycle slowly through the rainbow. Click again to stop.")
	rgb_button.connect("gui_input", self, "_on_rgb_input", [rid])
	rgb_button.connect("mouse_entered", self, "_on_rgb_hover", [true, rid])
	rgb_button.connect("mouse_exited", self, "_on_rgb_hover", [false, rid])
	rgb_button.connect("draw", self, "_draw_rgb", [rid])
	buttons.add_child(rgb_button)
	if rid == "casters_rod":
		var clear_button = Control.new()
		clear_button.rect_min_size = Vector2(110, 24)  # fitted to the text on the first draw (_fit_width)
		clear_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		clear_button.mouse_filter = Control.MOUSE_FILTER_STOP
		clear_button.set_meta("hover", false)
		var ctip = _add_tooltip(clear_button, "Clear my portals", "Close both of your open portals now, for everyone.")
		clear_button.connect("gui_input", self, "_on_clear_input")
		clear_button.connect("mouse_entered", self, "_on_clear_hover", [true])
		clear_button.connect("mouse_exited", self, "_on_clear_hover", [false])
		if ctip != null:
			ctip.connect("_entered", self, "_on_clear_hover", [true])
			ctip.connect("_exit", self, "_on_clear_hover", [false])
		clear_button.connect("draw", self, "_draw_clear")
		buttons.add_child(clear_button)        # beside Default color and RGB, to save space
		s["clear_button"] = clear_button
	if rid == "casters_rod":
		# Caster's Rod settings, under the color buttons
		s["checks"] = {}
		var check_box = VBoxContainer.new()            # the two boxes lined up on the left, the pair centered
		check_box.add_constant_override("separation", 2)
		check_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		slider_row.add_child(check_box)
		for key in ["portal_expire", "portal_immune"]:
			var ck = Control.new()
			ck.rect_min_size = Vector2(200, 24)        # fitted to the text on the first draw (_fit_width)
			ck.size_flags_horizontal = 0           # left-aligned in the pair (Godot 3 has no SHRINK_BEGIN)
			ck.mouse_filter = Control.MOUSE_FILTER_STOP
			ck.set_meta("hover", false)
			var tip = _add_tooltip(ck, CHECKS[key][1], CHECKS[key][2])
			ck.connect("gui_input", self, "_on_check_input", [key])
			ck.connect("mouse_entered", self, "_on_check_hover", [true, key])
			ck.connect("mouse_exited", self, "_on_check_hover", [false, key])
			if tip != null:
				tip.connect("_entered", self, "_on_check_hover", [true, key])
				tip.connect("_exit", self, "_on_check_hover", [false, key])
			ck.connect("draw", self, "_draw_check", [key])
			check_box.add_child(ck)
			s["checks"][key] = ck
	s["rgb_button"] = rgb_button
	s["swatch"] = swatch
	s["name_button"] = name_button
	s["price_label"] = price_label
	s["buy_button"] = buy_button
	s["slider_row"] = slider_row
	s["bar"] = bar
	s["reset_button"] = reset_button
