extends Reference

# Puts the crank of ItemForge's built reel on the other side of the reel (3.1.12, user: "the reel handle on the rods is
# on the wrong side of the reel, can we just move it to the other side"). ItemForge builds the crank (node "Crank": an
# arm at x = 0 and a knob a little further out on +x) on the reel's +x side; this mirrors it to -x. Done once per reel
# (a meta flag marks it), from each rod effect as soon as the reel appears.
static func flip(mount):
	if mount == null or not is_instance_valid(mount) or mount.has_meta("magicrods_crank_flipped"):
		return
	var crank = mount.find_node("Crank", true, false)
	if crank == null:
		return
	mount.set_meta("magicrods_crank_flipped", true)
	crank.translation.x = -abs(crank.translation.x)
	for part in crank.get_children():
		if part is Spatial:
			part.translation.x = -part.translation.x
