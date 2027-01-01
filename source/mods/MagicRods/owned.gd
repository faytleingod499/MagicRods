extends Node
# Remembers which rods you own, for each save slot, and gives back any that went missing.
#
# Why: every mod manager profile shares one save folder, and Lure drops a modded item from the save when the game is loaded
# and saved in a profile without that item's mod. One evening in a profile without MagicRods deleted every rod for good.
#
# A rod can't be sold or thrown away, so a rod you owned once in a slot should always be there. The list is its own file (not
# magic_rods.json, which older versions of this mod rewrite without it). Clearing a save slot clears its list too.

const PATH = "user://magic_rods_owned.json"
const WAIT = 3.0             # seconds in the world before looking: Lure adds its items a moment after the game's own save
const TICK = 0.5

var main = null              # main.gd
var slots = {}               # "0" -> ["fire_rod", ...]
var clock = 0.0
var in_world = 0.0           # how long you have been playing in this slot
var slot = -1
var checked = false          # missing rods are given back once each time you enter a world

func _ready():
	_read()
	if PlayerData.has_signal("_save_reset"):
		PlayerData.connect("_save_reset", self, "_on_save_reset")

func _process(delta):
	clock += delta
	if clock < TICK:
		return
	_tick(clock)
	clock = 0.0

func _tick(delta):
	var now = UserSave.current_loaded_slot
	if now != slot or now < 0 or not main.enabled or get_tree().get_nodes_in_group("controlled_player").empty():
		slot = now
		in_world = 0.0
		checked = false
		return
	in_world += delta
	if in_world < WAIT:
		return
	if not checked:
		checked = true
		_give_back()
	remember()

# Adds the rods in your inventory to this slot's list (it never takes one off).
func remember():
	var now = UserSave.current_loaded_slot
	if now < 0:
		return
	var fresh = []
	for d in main.RODS:
		if main._owned(d["id"]) and not _known(now).has(d["id"]):
			fresh.append(d["id"])
	if fresh.empty():
		return
	_read() # a second copy of the game may have written since
	var list = _known(now).duplicate()
	for rid in fresh:
		if not list.has(rid):
			list.append(rid)
	slots[str(now)] = list
	_write()

func _known(n):
	return slots.get(str(n), [])

func _give_back():
	var names = []
	for d in main.RODS:
		if not _known(slot).has(d["id"]) or main._owned(d["id"]):
			continue
		var ref = PlayerData._add_item(main._key(d["id"]), -1, 1.0, 0, [], false)
		if ref is int and ref != -1:
			names.append(d["name"])
	if names.empty():
		return
	print(main.PREFIX, "gave back missing rods: ", names)
	var text = names[0]
	for i in range(1, names.size()):
		text += (" and " if i == names.size() - 1 else ", ") + names[i]
	PlayerData._send_notification("Your " + text + (" was" if names.size() == 1 else " were") + " missing, so you got " + ("it" if names.size() == 1 else "them") + " back!")

# A cleared (or brand new) save slot starts without rods.
func _on_save_reset():
	_read()
	if slots.erase(str(UserSave.current_loaded_slot)):
		_write()

func _read():
	var file = File.new()
	if not file.file_exists(PATH) or file.open(PATH, File.READ) != OK:
		return
	var data = parse_json(file.get_as_text())
	file.close()
	if typeof(data) != TYPE_DICTIONARY:
		return
	var fresh = {}
	for k in data.keys():
		if typeof(data[k]) == TYPE_ARRAY:
			fresh[str(k)] = data[k]
	slots = fresh

func _write():
	var file = File.new()
	if file.open(PATH, File.WRITE) == OK:
		file.store_string(to_json(slots))
		file.close()
