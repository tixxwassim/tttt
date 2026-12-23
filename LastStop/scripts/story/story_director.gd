class_name StoryDirector
extends Node
## Runs the whole story: conversations, cinematics, the hotel night, the escape and the ending.
## Everything is driven by flags (GameState) so a saved game resumes where it left off.

var world: WorldBuilder
var player: Player
var vehicle: Vehicle
var atmosphere: Atmosphere
var postfx: PostFX

var npcs: Dictionary = {}
var guests: Array = []
var hunters: Array = []
var _light_on: bool = true
var _off_count: int = 0
var _on_count: int = 0
var _busy: bool = false
var _in_room7: bool = false


func setup(w: WorldBuilder, p: Player, v: Vehicle, a: Atmosphere, fx: PostFX) -> void:
	world = w
	player = p
	vehicle = v
	atmosphere = a
	postfx = fx
	_spawn_npcs()
	for tname in ["sign", "shop_near", "hotel_zone", "room7", "exit"]:
		var ar: Area3D = world.triggers[tname]
		ar.body_entered.connect(_on_enter.bind(tname))
		ar.body_exited.connect(_on_exit.bind(tname))
	GameState.npc_talked.connect(_on_talk)
	GameState.prop_used.connect(_on_prop)
	GameState.flag_changed.connect(_on_flag)
	GameState.creature_caught.connect(_on_caught)
	GameState.language_changed.connect(_on_language)
	GameState.vehicle_gate = _vehicle_gate
	_restore_state()
	if GameState.flags.is_empty() and GameState.mission_index == 0:
		_opening()


# ------------------------------------------------------------------ helpers
func _npc(id: String, pos: Vector3, yaw: float, spec: Dictionary) -> Npc:
	var n := Npc.new()
	spec["id"] = id
	n.setup(spec)
	world.add_child(n)
	n.global_position = pos
	n.rotation.y = yaw
	npcs[id] = n
	return n


func _est(lines: Array) -> float:
	var t := 0.6
	for l in lines:
		t += 1.6 + Loc.t(str(l[1])).length() * 0.065
	return t


func _beat(lines: Array, a: Vector3, b: Vector3, la: Vector3, lb: Vector3, fov: float = 55.0) -> void:
	for l in lines:
		Dialogue.say_async(l[0], l[1])
	await Dialogue.shot(a, b, la, lb, maxf(_est(lines), 2.5), fov)
	await Dialogue.wait_idle()


## Camera in front of an NPC's face (close-up).
func _face_beat(n: Npc, dist: float, lines: Array, fov: float = 45.0) -> void:
	var head := n.global_position + Vector3(0, 1.58, 0)
	var fwd := Vector3(-sin(n.rotation.y), 0.0, -cos(n.rotation.y))
	var side := fwd.cross(Vector3.UP)
	await _beat(lines, head + fwd * dist + side * 0.25, head + fwd * (dist - 0.35) + side * 0.15, head, head, fov)


func _hot(v: Vector3) -> Vector3:
	return (world.refs["hotel"] as Node3D).transform * v


func _teleport_player(pos: Vector3, yaw: float) -> void:
	player.global_position = pos
	player.velocity = Vector3.ZERO
	player.rotation.y = yaw


func _hotel_ref() -> Node3D:
	return world.refs["hotel"] as Node3D


# ------------------------------------------------------------------- npcs
func _spawn_npcs() -> void:
	var S := world.spots
	_npc("baker", S["baker"], PI, {"cloth": Color(0.92, 0.92, 0.88), "cloth2": Color(0.35, 0.25, 0.18), "hair": Color(0.3, 0.3, 0.3), "talk": true})
	_npc("old", S["old"], -PI * 0.5, {"skin": Color(0.9, 0.78, 0.7), "cloth": Color(0.45, 0.3, 0.45), "cloth2": Color(0.25, 0.2, 0.25), "hair": Color(0.85, 0.85, 0.85), "talk": true})
	_npc("shop", S["shopkeeper"], float(S["shopkeeper_yaw"]), {"cloth": Color(0.25, 0.22, 0.2), "cloth2": Color(0.15, 0.13, 0.12), "hair": Color(0.1, 0.1, 0.1), "talk": true})
	var walkers: Array = [
		[Vector3(-40, 0, -6.6), Vector3(-6, 0, -6.6), Color(0.6, 0.2, 0.2)],
		[Vector3(10, 0, 6.6), Vector3(44, 0, 6.6), Color(0.2, 0.4, 0.3)],
		[Vector3(-72, 0, 6.6), Vector3(-50, 0, 6.6), Color(0.3, 0.3, 0.6)],
		[Vector3(48, 0, -6.6), Vector3(82, 0, -6.6), Color(0.5, 0.45, 0.2)],
	]
	for i in range(walkers.size()):
		var wk: Array = walkers[i]
		_npc("walker_%d" % i, wk[0], 0.0, {"cloth": wk[2], "mode": "patrol", "a": wk[0], "b": wk[1], "solid": false, "speed": 1.0 + 0.1 * float(i)})
	var gs: Array = world.spots["guests"]
	var gt: Array = [["red_eyes"], ["one_leg"], ["four_legs"], ["mixed"]]
	var gc: Array = [Color(0.35, 0.1, 0.12), Color(0.2, 0.3, 0.35), Color(0.3, 0.3, 0.12), Color(0.3, 0.15, 0.35)]
	for i in range(4):
		var g := _npc("guest_%d" % i, gs[i], 0.0, {"traits": gt[i], "cloth": gc[i], "skin": Color(0.78, 0.74, 0.7), "solid": true})
		guests.append(g)
	_npc("adam", world.spots["adam_cell"], 0.0, {"traits": ["child"], "cloth": Color(0.55, 0.35, 0.2), "cloth2": Color(0.2, 0.25, 0.4), "hair": Color(0.2, 0.12, 0.08), "talk": true, "solid": false})


func _restore_state() -> void:
	var sk: Npc = npcs["shop"]
	if GameState.has_flag("talked_shopkeeper"):
		sk.global_position = world.spots["shopkeeper_hotel"]
		sk.rotation.y = 0.0
		npcs["baker"].look_at_player = true
	if GameState.has_flag("light_sequence_done"):
		(world.refs["wardrobe_prop"] as StoryProp).enabled = not GameState.has_flag("wardrobe_open")
	if GameState.has_flag("wardrobe_open"):
		_open_wardrobe(true)
		_guests_to_watchers()
	if GameState.has_flag("gen_room_open") and not GameState.has_flag("found_adam"):
		_spawn_gen_hunters()
	if GameState.has_flag("found_adam"):
		_adam_follow()
		sk.global_position = _hot(Vector3(-5.0, 0.0, 0.5))
		(world.refs["gen_prop"] as StoryProp).enabled = not GameState.has_flag("generator_on")
	if GameState.has_flag("generator_on"):
		_generator_effects()
	if GameState.has_flag("left_hotel") and not GameState.has_flag("escaped"):
		_spawn_hunters()
	if GameState.has_flag("in_car_with_adam"):
		(npcs["adam"] as Npc).deactivate()


# ------------------------------------------------------------------ opening
func _opening() -> void:
	_busy = true
	GameState.input_locked = true
	await Dialogue.fade(1.0, 0.01)
	Dialogue.cine_begin()
	Dialogue.title_card(Loc.t("t_open"), 4.0)
	await Dialogue.fade(0.0, 1.8)
	var sp: Vector3 = world.spots["spawn"]
	await Dialogue.shot(Vector3(-130, 70, 60), Vector3(-60, 34, 36), Vector3(0, 0, 0), Vector3(-10, 1, 4), 7.0, 62.0)
	await Dialogue.shot(Vector3(-34, 7, 24), Vector3(-17, 2.6, 11), sp + Vector3(0, 1, 0), world.spots["car"] + Vector3(0, 1, 0), 5.0, 55.0)
	await Dialogue.shot(sp + Vector3(0.5, 1.9, 3.5), sp + Vector3(0.2, 1.7, 1.0), sp + Vector3(1.5, 1.2, -4.0), sp + Vector3(2.5, 1.4, -6.0), 3.5, 50.0)
	Dialogue.cine_end()
	_busy = false
	var cp: Vector3 = world.spots["car"]
	_teleport_player(sp, atan2(-(cp.x - sp.x), -(cp.z - sp.z)))
	await Dialogue.run([["mother", "s_intro_1"], ["mother", "s_intro_2"], ["mother", "s_intro_3"]])


# -------------------------------------------------------------- triggers
func _is_player(b: Node) -> bool:
	return b.is_in_group("player")


func _on_enter(body: Node, tname: String) -> void:
	match tname:
		"sign":
			if _is_player(body) and not GameState.has_flag("found_sign") and not _busy:
				_sign_scene()
		"shop_near":
			if _is_player(body) and GameState.has_flag("found_sign") and not GameState.has_flag("shop_seen"):
				GameState.flags["shop_seen"] = true
				Dialogue.say_async("mother", "s_shop_see")
		"hotel_zone":
			if _is_player(body):
				atmosphere.set_indoor(2 if (_in_room7 and not _light_on) else 1)
		"room7":
			if _is_player(body):
				_in_room7 = true
				if not _light_on:
					atmosphere.set_indoor(2)
				if GameState.has_flag("talked_shopkeeper") and not GameState.has_flag("in_room7"):
					_room_intro()
		"exit":
			if body.is_in_group("vehicle") and GameState.has_flag("in_car_with_adam") and not _busy:
				_ending()


func _on_exit(body: Node, tname: String) -> void:
	match tname:
		"hotel_zone":
			if _is_player(body):
				atmosphere.set_indoor(0)
				if GameState.has_flag("generator_on"):
					GameState.set_flag("left_hotel")
		"room7":
			if _is_player(body):
				_in_room7 = false
				if not _light_on:
					atmosphere.set_indoor(1)


func _on_language() -> void:
	for l in get_tree().get_nodes_in_group("loc_sign"):
		var lb := l as Label3D
		if lb != null and lb.has_meta("loc_key"):
			lb.text = Loc.t(str(lb.get_meta("loc_key")))


# -------------------------------------------------------------- talk events
func _on_talk(id: String) -> void:
	if _busy:
		return
	match id:
		"baker":
			if not GameState.has_flag("talked_baker"):
				await _talk(npcs["baker"], [["mother", "s_baker_1"], ["baker", "s_baker_2"], ["baker", "s_baker_3"]])
				GameState.set_flag("talked_baker")
			else:
				await _talk(npcs["baker"], [["baker", "s_baker_again"]])
		"old":
			if not GameState.has_flag("talked_old"):
				await _talk(npcs["old"], [["old", "s_old_1"], ["old", "s_old_2"]])
				GameState.set_flag("talked_old")
			else:
				await _talk(npcs["old"], [["old", "s_old_again"]])
		"shop":
			if not GameState.has_flag("talked_shopkeeper"):
				_shop_scene()
		"adam":
			if GameState.has_flag("gen_room_open") and not GameState.has_flag("found_adam"):
				_reunion()


func _talk(n: Npc, lines: Array) -> void:
	_busy = true
	GameState.input_locked = true
	n.face_point(player.global_position, true)
	player.face_point(n.global_position, 0.4)
	await Dialogue.run(lines)
	GameState.input_locked = false
	_busy = false


# -------------------------------------------------------------- cinematics
func _sign_scene() -> void:
	_busy = true
	Dialogue.cine_begin()
	var sp: Vector3 = world.spots["sign"]
	await _beat([["mother", "s_sign_1"]], sp + Vector3(0, 0.6, 7.0), sp + Vector3(0, 1.0, 3.4), sp + Vector3(0, 0.2, 0), sp + Vector3(0, 0.5, 0), 52.0)
	await _beat([["mother", "s_sign_2"]], sp + Vector3(-2.5, 1.8, 3.5), sp + Vector3(-1.0, 1.7, 4.5), sp, Vector3(112.0, 2.0, -34.0), 55.0)
	await Dialogue.shot(Vector3(100.0, 1.7, -29.0), Vector3(106.0, 1.8, -31.0), Vector3(122.0, 2.0, -34.0), Vector3(121.0, 1.8, -34.0), 3.0, 48.0)
	Dialogue.cine_end()
	GameState.set_flag("found_sign")
	_busy = false


func _shop_scene() -> void:
	_busy = true
	var sk: Npc = npcs["shop"]
	sk.face_point(player.global_position, true)
	Dialogue.cine_begin()
	var a := sk.global_position + Vector3(0, 1.5, 0)
	var b := player.global_position + Vector3(0, 1.5, 0)
	var dir := (a - b)
	dir.y = 0.0
	dir = dir.normalized()
	var side := dir.cross(Vector3.UP)
	var mid := (a + b) * 0.5
	await _beat([["shop", "s_shop_1"], ["mother", "s_shop_2"]], mid + side * 3.4, mid + side * 2.6, mid, mid, 55.0)
	await _beat([["shop", "s_shop_3"], ["shop", "s_shop_4"]], a - dir * 1.5 + side * 0.3, a - dir * 1.1 + side * 0.15, a, a, 42.0)
	await _beat([["mother", "s_shop_5"], ["mother", "s_shop_6"]], b - dir * 0.35 + side * 0.3, b + dir * 0.1 + side * 0.25, a, a, 50.0)
	await _beat([["shop", "s_shop_7"]], mid - side * 3.0 + Vector3(0, 0.2, 0), mid - side * 2.4, mid, mid, 55.0)
	await _to_hotel()
	GameState.set_flag("talked_shopkeeper")
	Dialogue.cine_end()
	_busy = false


func _to_hotel() -> void:
	await Dialogue.fade(1.0, 0.8)
	var S := world.spots
	vehicle.global_transform = Transform3D(Basis(Vector3.UP, PI * 0.5), S["hotel_park"])
	vehicle.linear_velocity = Vector3.ZERO
	vehicle.angular_velocity = Vector3.ZERO
	_teleport_player(S["lobby_player"], 0.0)
	var sk: Npc = npcs["shop"]
	sk.global_position = S["shopkeeper_hotel"]
	sk.face_point(S["lobby_player"], true)
	for g in guests:
		(g as Npc).face_point(S["lobby_player"], true)
	atmosphere.set_indoor(1)
	Dialogue.title_card(Loc.t("s_title_hotel"), 4.0)
	await Dialogue.fade(0.0, 1.2)
	var hx := 108.0
	# exterior crane shot, then the lobby
	await Dialogue.shot(Vector3(hx - 6.0, 1.8, 42.0), Vector3(hx - 14.0, 10.0, 31.0), Vector3(hx - 3.0, 2.5, 9.0), Vector3(hx - 2.0, 3.0, 9.0), 4.5, 58.0)
	var g_red: Npc = guests[0]
	var g_leg: Npc = guests[1]
	var g_four: Npc = guests[2]
	await _face_beat(g_red, 2.0, [["guest", "g_red"]])
	await _face_beat(g_leg, 2.4, [["guest", "g_leg"]])
	await _face_beat(g_four, 2.4, [["guest", "g_four"]])
	var pe: Vector3 = (S["lobby_player"] as Vector3) + Vector3(0, 1.5, 0)
	await _beat([["mother", "s_lobby_1"], ["mother", "s_lobby_2"], ["mother", "s_lobby_3"]], pe + Vector3(0, 0, 3.5), pe + Vector3(0, 0.2, 1.5), _hot(Vector3(-9.5, 1.6, -3.2)), _hot(Vector3(-4.0, 1.6, -6.0)), 60.0)
	await _beat([["shop", "s_shop_8"]], pe + Vector3(1.5, 0.2, 2.0), pe + Vector3(1.0, 0.1, 1.2), sk.global_position + Vector3(0, 1.6, 0), sk.global_position + Vector3(0, 1.6, 0), 45.0)


func _room_intro() -> void:
	GameState.set_flag("in_room7")
	Dialogue.run([["mother", "s_room_1"], ["mother", "s_room_2"]])


# ------------------------------------------------------- the light sequence
func _on_prop(event: String) -> void:
	match event:
		"light":
			_toggle_light()
		"wardrobe":
			_wardrobe_scene()
		"generator":
			_generator_scene()


func _toggle_light() -> void:
	if _busy:
		return
	_light_on = not _light_on
	var sw: Node3D = world.refs["switch"]
	AudioBank.play_3d(sw, "switch", sw.global_position, 0.0)
	(world.refs["room_light"] as OmniLight3D).light_energy = 2.2 if _light_on else 0.0
	atmosphere.set_indoor(1 if _light_on else 2)
	var mon: Node3D = world.refs["monster"]
	var ml: OmniLight3D = world.refs["monster_light"]
	if _light_on:
		mon.visible = false
		ml.light_energy = 0.0
		_on_count += 1
		if _on_count == 1:
			Dialogue.say_async("mother", "s_dark_2")
		elif _on_count == 2:
			_after_second_light()
	else:
		_off_count += 1
		mon.visible = true
		ml.light_energy = 0.9
		mon.position.x = 14.3 if _off_count < 2 else 13.75
		if _off_count == 1:
			_monster_scare(true)
		elif _off_count == 2:
			AudioBank.play_2d(self, "knock", 0.0)
			AudioBank.play_2d(self, "growl", -2.0)
			Dialogue.say_async("mother", "s_dark_3")
		else:
			AudioBank.play_2d(self, "growl", -4.0)


func _monster_scare(first: bool) -> void:
	_busy = true
	AudioBank.play_2d(self, "scare", 0.0)
	AudioBank.play_2d(self, "growl", -2.0)
	Dialogue.cine_begin()
	var mon: Node3D = world.refs["monster"]
	var head := mon.global_position + Vector3(0, 1.6, 0)
	var eye := player.global_position + Vector3(0, 1.5, 0)
	await Dialogue.shot(eye, eye + (head - eye).normalized() * 1.2, head, head, 1.6, 40.0)
	Dialogue.say_async("mother", "s_dark_1")
	await Dialogue.shot(eye + (head - eye).normalized() * 1.2, eye, head, head + Vector3(0, -0.3, 0), 1.2, 55.0)
	await Dialogue.wait_idle()
	Dialogue.cine_end()
	_busy = false


func _after_second_light() -> void:
	_busy = true
	await Dialogue.say("mother", "s_dark_4")
	GameState.set_flag("light_sequence_done")
	(world.refs["wardrobe_prop"] as StoryProp).enabled = true
	(world.refs["lullaby"] as AudioStreamPlayer3D).play()
	await Dialogue.say("mother", "s_sing_1")
	_busy = false


# ------------------------------------------------------- wardrobe + nursery
func _open_wardrobe(instant: bool) -> void:
	var wd: Node3D = world.refs["wardrobe"]
	(world.refs["wardrobe_prop"] as StoryProp).enabled = false
	if instant:
		wd.position.x = 9.4
	else:
		var tw := create_tween()
		tw.tween_property(wd, "position:x", 9.4, 1.6).set_trans(Tween.TRANS_SINE)
		AudioBank.play_3d(wd, "door_open", wd.global_position, 0.0, 0.7)
		await tw.finished


func _wardrobe_scene() -> void:
	if _busy or GameState.has_flag("wardrobe_open"):
		return
	_busy = true
	GameState.input_locked = true
	await Dialogue.say("mother", "s_wardrobe")
	await _open_wardrobe(false)
	Dialogue.cine_begin()
	(world.refs["lullaby"] as AudioStreamPlayer3D).stop()
	var c := _hot(Vector3(6.0, 1.7, 1.2))
	await _beat([["mother", "s_nursery_1"]], c, _hot(Vector3(9.0, 1.7, 3.2)), _hot(Vector3(4.0, 0.7, 2.0)), _hot(Vector3(4.0, 0.7, 6.0)), 62.0)
	await _beat([["mother", "s_nursery_2"]], _hot(Vector3(8.0, 1.2, 5.0)), _hot(Vector3(6.5, 1.0, 4.5)), _hot(Vector3(4.0, 0.5, 6.4)), _hot(Vector3(3.5, 0.5, 6.7)), 50.0)
	GameState.set_flag("wardrobe_open")
	_guests_to_watchers()
	Dialogue.cine_end()
	GameState.input_locked = false
	_busy = false


func _guests_to_watchers() -> void:
	for g in guests:
		var n: Npc = g
		n.mode = "watcher"
		n.speed = 1.05
		n.look_at_player = false


# ------------------------------------------------------------ flags / keys
func _on_flag(flag: String) -> void:
	match flag:
		"got_toy":
			Dialogue.say_async("mother", "s_toy")
		"got_drawing":
			Dialogue.say_async("mother", "s_school_1")
			Dialogue.say_async("mother", "s_school_2")
		"got_staff_key":
			Dialogue.say_async("mother", "s_desk_1")
			Dialogue.say_async("mother", "s_watch")
		"gen_room_open":
			Dialogue.say_async("mother", "s_gen_1")
			Dialogue.say_async("mother", "s_gen_2")
			_spawn_gen_hunters()
		"left_hotel":
			_spawn_hunters()
			Dialogue.say_async("mother", "s_esc_1")
			Dialogue.say_async("adam", "s_esc_2")


func _spawn_gen_hunters() -> void:
	for pos in [_hot(Vector3(-2.5, 0.0, 6.0)), _hot(Vector3(-8.0, 0.0, 3.5))]:
		hunters.append(_hunter(pos, 1.1))


func _spawn_hunters() -> void:
	for pos in world.spots["hunters"]:
		hunters.append(_hunter(pos, 1.5))


func _hunter(pos: Vector3, spd: float) -> Npc:
	var n := Npc.new()
	n.setup({"id": "hunter", "traits": ["zombie"], "mode": "hunter", "speed": spd, "solid": false, "look": false})
	world.add_child(n)
	n.global_position = pos
	return n


# ------------------------------------------------------------ reunion
func _adam_follow() -> void:
	var adam: Npc = npcs["adam"]
	adam.talk = false
	adam.remove_from_group("interactable")
	adam.mode = "follow"
	adam.look_at_player = false
	if player != null:
		adam.global_position = player.global_position + Vector3(1.2, 0.0, 1.2)


func _reunion() -> void:
	_busy = true
	Dialogue.cine_begin()
	var adam: Npc = npcs["adam"]
	adam.face_point(player.global_position, true)
	await _face_beat(adam, 1.6, [["adam", "s_adam_1"]], 40.0)
	var pe := player.global_position + Vector3(0, 1.5, 0)
	await _beat([["mother", "s_adam_2"], ["adam", "s_adam_3"], ["mother", "s_adam_4"]], pe + Vector3(0.6, 0.0, 2.0), pe + Vector3(0.3, 0.1, 1.0), adam.global_position + Vector3(0, 0.9, 0), adam.global_position + Vector3(0, 0.9, 0), 45.0)
	for hn in hunters:
		(hn as Npc).deactivate()
	hunters.clear()
	GameState.set_flag("found_adam")
	_adam_follow()
	var sk: Npc = npcs["shop"]
	sk.global_position = _hot(Vector3(-5.0, 0.0, 0.5))
	sk.face_point(player.global_position, true)
	var head := sk.global_position + Vector3(0, 1.6, 0)
	await _beat([["shop", "s_rev_1"], ["shop", "s_rev_2"], ["shop", "s_rev_3"]], head + Vector3(0.2, 0.1, -2.4), head + Vector3(0.1, 0.0, -1.7), head, head, 42.0)
	await _beat([["mother", "s_rev_4"], ["shop", "s_rev_5"]], head + Vector3(-2.0, 0.2, -2.8), head + Vector3(-1.2, 0.2, -2.2), head, head, 50.0)
	(world.refs["gen_prop"] as StoryProp).enabled = true
	Dialogue.cine_end()
	_busy = false


# ------------------------------------------------------------ generator
func _generator_effects() -> void:
	(world.refs["gen_light"] as OmniLight3D).light_energy = 2.5
	for f in world.refs["floods"]:
		(f as OmniLight3D).light_energy = 3.5
	for g in guests:
		(g as Npc).deactivate()
	for hn in hunters:
		(hn as Npc).deactivate()
	hunters.clear()
	(world.refs["gen_prop"] as StoryProp).enabled = false


func _generator_scene() -> void:
	if _busy:
		return
	_busy = true
	Dialogue.cine_begin()
	var gp := _hot(Vector3(-6.0, 1.4, 6.0))
	AudioBank.play_3d(self, "engine", gp, 3.0, 0.6)
	await Dialogue.shot(gp + Vector3(0, 0.3, -3.2), gp + Vector3(0, 0.2, -2.2), gp, gp, 2.6, 50.0)
	AudioBank.play_2d(self, "switch", 0.0)
	_generator_effects()
	AudioBank.play_2d(self, "growl", -3.0)
	await _beat([["adam", "s_gen_on"]], _hot(Vector3(-6.0, 1.7, 3.8)), _hot(Vector3(-5.0, 2.6, -4.0)), _hot(Vector3(-6.0, 1.8, -8.0)), _hot(Vector3(-5.0, 1.8, -9.0)), 62.0)
	GameState.set_flag("generator_on")
	Dialogue.cine_end()
	_busy = false


# ------------------------------------------------------------ car / ending
func _vehicle_gate() -> bool:
	if GameState.has_flag("found_adam") and not GameState.has_flag("in_car_with_adam"):
		var adam: Npc = npcs["adam"]
		if adam.global_position.distance_to(vehicle.global_position) > 10.0:
			GameState.message.emit(Loc.t("m_waitadam"))
			return false
		GameState.set_flag("in_car_with_adam")
		adam.deactivate()
		Dialogue.say_async("mother", "s_car")
	return true


func _ending() -> void:
	_busy = true
	GameState.input_locked = true
	Dialogue.cine_begin()
	atmosphere.dawn(8.0)
	atmosphere.set_indoor(0)
	var c: Vector3 = vehicle.global_position
	await _beat([["adam", "s_end_1"], ["mother", "s_end_2"]], c + Vector3(-9, 2.5, -4), c + Vector3(-15, 7.0, -7), c + Vector3(2, 1, 0), c + Vector3(4, 1.5, 0), 55.0)
	await Dialogue.title_card(Loc.t("t_end"), 3.5)
	GameState.set_flag("escaped")
	Dialogue.cine_end()
	GameState.input_locked = false
	_busy = false


# ------------------------------------------------------------ being caught
func _on_caught() -> void:
	if _busy or Dialogue.cine_active:
		return
	_busy = true
	GameState.input_locked = true
	Dialogue.say_async("mother", "s_caught")
	AudioBank.play_2d(self, "scare", -2.0)
	await Dialogue.fade(1.0, 0.5)
	var respawn: Vector3
	if GameState.has_flag("generator_on"):
		respawn = world.spots["hotel_front"]
	elif GameState.has_flag("wardrobe_open"):
		respawn = world.spots["room7"]
	else:
		respawn = world.spots["lobby_player"]
	_teleport_player(respawn, 0.0)
	var gs: Array = world.spots["guests"]
	for i in range(guests.size()):
		(guests[i] as Npc).global_position = gs[i]
	if GameState.has_flag("found_adam") and not GameState.has_flag("in_car_with_adam"):
		(npcs["adam"] as Npc).global_position = respawn + Vector3(1.0, 0.0, 1.0)
	GameState.message.emit(Loc.t("m_caught"))
	await Dialogue.fade(0.0, 0.8)
	GameState.input_locked = false
	_busy = false
