extends Node
## Avventura engine singleton, available everywhere as `Adv`.
##
## It loads rooms, runs AdvScript and offers the same commands to GDScript:
##   await Adv.say("nina", "Hello!")
##   await Adv.walk("nina", "door")
##   Adv.inventory_add("key")
##   await Adv.change_room("beach", "pier")
## GUIs listen to its signals; tools and tests drive it through [AdvController].

signal language_changed(code: String)
signal game_started
signal room_entered(room_id: String)
signal room_exiting(room_id: String)
signal speech_started(char_id: String, text: String)
signal speech_finished(char_id: String)
signal choice_requested(options: Array)
signal choice_made(index: int)
signal inventory_changed(char_id: String)
signal item_selected(item_id: String)
signal busy_changed(busy: bool)
signal cutscene_changed(active: bool)
signal player_changed(char_id: String)
signal transcript_line(text: String)
signal action_performed(verb: String, target: String, item: String)
signal game_ended
signal notify(text: String)
signal line_skipped
signal skip_started

enum Mode { IDLE, BUSY, CHOICE }

const VERSION := "0.1.0"
const DIRECTIONS := ["left", "right", "up", "down"]
const DEFAULTS := {
	"avventura/general/game_dir": "res://game",
	"avventura/general/source_language": "it",
	"avventura/general/intro_video": "",
	"avventura/audio/music_fade": 1.5,
	"avventura/audio/music_resume_seconds": 180.0,
	"avventura/audio/room_sound_fade": 1.0,
	"avventura/gui/language": "",
	"avventura/gui/scene": "res://addons/avventura/gui/two_click_gui.tscn",
	"avventura/gui/show_title_menu": true,
	"avventura/text/seconds_per_character": 0.05,
	"avventura/text/min_seconds": 1.5,
	"avventura/interaction/walk_before_look": false,
	"avventura/dialog/player_says_options": true,
	"avventura/debug/remote_control": false,
	"avventura/debug/remote_port": 7777,
	"avventura/debug/console": true,
	"avventura/debug/show_walk_areas": false,
}

var registry := AdvRegistry.new()
var state := AdvState.new()
var interp: AdvInterpreter
var controller: AdvController
## Current room node.
var room: AdvRoom
## Node of the character controlled by the player (in the current room).
var player: AdvCharacter
var world: Node2D
var camera: Camera2D
var gui: Node
## Optional res://game/game.gd, instantiated at start: its functions are callable from AdvScript.
var game_script: Node
var mode := Mode.IDLE
## Instant mode: no walking animation, no text delays. Used by tests and headless play.
var fast := false
## True while a cutscene is being skipped.
var skipping := false
var game_over := false
var selected_item := ""
## Incremented on new game / load: scripts from a previous game stop.
var generation := 0
var rng := RandomNumberGenerator.new()
var game_dir := "res://game"
var player_says_options := true
var walk_before_look := false
## Pixels covered by a GUI panel at the bottom (SCUMM interface): the camera can scroll above it.
var gui_bottom_margin := 0.0
var error_count := 0
## Characters currently speaking.
var speaking: Dictionary = {}
## Options waiting for a choice (texts).
var pending_choices: Array = []
## Parsed --adv-* command line arguments.
var args: Dictionary = {}
## Where save slots live (tests use their own folder, so they never touch the player's saves).
var save_dir := "user://saves"
## Game state at the last arrival in a room, before its `on enter` ran (for chapter starts).
var arrival_snapshot: Dictionary = {}
## Player preferences (user://settings.cfg).
var prefs := {"text_speed": 1.0, "auto_advance": true, "music_volume": 0.8, "sfx_volume": 1.0, "fullscreen": false,
	"language": ""}
## The game's translations (<game_dir>/lang/*.po), registered with the TranslationServer.
var _game_translations: Array[Translation] = []

var _main: Node
const OVERLAYS := "_overlays"
var _overlay_layer: CanvasLayer
## Fixed screen positions of the lines being spoken (say with @X,Y).
var speech_pos: Dictionary = {}
var _fade_rect: ColorRect
var _follow: Node2D
var _approaching := false
var _interaction := 0
var _busy := 0
var _cutscene_depth := 0
var _in_transition := false
var _recent: PackedStringArray = PackedStringArray()
var _music: AudioStreamPlayer
var _music_name := ""
## Track name -> {pos, t}: where each track was when it faded out, to resume it (play_music).
var _music_marks := {}
## The entered room's music, until its 'on enter' script has had the chance to choose another.
var _pending_room_music := ""
var _shake := 0.0
var _warned: Dictionary = {}
var _entered := 0
var _icons: Dictionary = {}
var _regions_inside: Dictionary = {}
var _pending_regions: Array = []  # [event, region id] met while a script was running
var _playing_video := false
var _footstep_cache := {}


class _Waiter:
	extends RefCounted
	signal finished
	var _done := false

	func done(_a: Variant = null) -> void:
		if _done:
			return
		_done = true
		finished.emit()


func _ready() -> void:
	interp = AdvInterpreter.new(self)
	args = _parse_args()
	if args.has("test") or args.has("run") or args.has("run-file"):
		save_dir = "user://saves_test"
	game_dir = str(args.get("game-dir", setting("avventura/general/game_dir"))).trim_suffix("/")
	player_says_options = setting("avventura/dialog/player_says_options")
	walk_before_look = setting("avventura/interaction/walk_before_look")
	if args.has("seed"):
		rng.seed = int(args.seed)
	else:
		rng.randomize()
	_load_prefs()


static func setting(name: String) -> Variant:
	return ProjectSettings.get_setting(name, DEFAULTS.get(name))


## Starts the engine. Called by the main scene (addons/avventura/core/adv_main.tscn).
func boot(main: Node) -> void:
	_main = main
	reload_scripts()
	apply_language()
	_build_world()
	controller = AdvController.new()
	controller.name = "Controller"
	controller.adv = self
	add_child(controller)
	var headless := DisplayServer.get_name() == "headless"
	var cli := args.has("lint") or args.has("strings") or args.has("test") or args.has("scaffold") or args.has("run") or args.has("run-file")
	if cli:
		# Command line runs must always end, even if a script error aborts a coroutine.
		var limit := float(args.get("timeout", 600))
		get_tree().create_timer(limit, true, false, true).timeout.connect(func():
			printerr("Avventura: timeout after %d seconds (a script error may have stopped the run)" % limit)
			get_tree().quit(2))
	fast = args.has("fast") or args.has("test") or args.has("run") or args.has("run-file") or args.has("lint")
	if not headless and not args.has("lint") and not args.has("test") and not args.has("scaffold"):
		_create_gui()
	if args.has("lint"):
		controller.cli_lint()
		return
	if args.has("strings"):
		controller.cli_strings(str(args.strings))
		return
	if args.has("test"):
		controller.cli_test(str(args.test))
		return
	if args.has("scaffold"):
		controller.cli_scaffold(str(args.scaffold))
		return
	if args.has("run") or args.has("run-file"):
		controller.cli_run()
		return
	if args.has("remote") or (OS.is_debug_build() and setting("avventura/debug/remote_control")):
		var port := int(args.remote) if str(args.get("remote", "")).is_valid_int() else int(setting("avventura/debug/remote_port"))
		controller.start_remote(port)
	if args.has("record"):
		controller.start_recording(str(args.record))
	if args.has("load"):
		await load_game(str(args.load))
	elif args.has("start") or gui == null or not setting("avventura/gui/show_title_menu"):
		await new_game(str(args.get("start", "")))
	else:
		await gui.show_splash()
		gui.show_title()
	if args.has("screenshot"):
		await controller.cli_screenshot(str(args.screenshot))


func _parse_args() -> Dictionary:
	var out := {}
	for a in Array(OS.get_cmdline_args()) + Array(OS.get_cmdline_user_args()):
		if not a.begins_with("--adv-"):
			continue
		var s: String = a.substr(6)
		var eq := s.find("=")
		if eq == -1:
			out[s] = true
		else:
			out[s.left(eq)] = s.substr(eq + 1)
	return out


## (Re)loads all .adv scripts. Safe while playing: running scripts keep their code.
func reload_scripts() -> Array:
	registry.load_game(game_dir)
	_load_translations()
	_icons.clear()
	for i in registry.issues:
		if i.level == "error":
			printerr("%s:%d: %s" % [i.file, i.line, i.msg])
	return registry.issues


func _build_world() -> void:
	world = Node2D.new()
	world.name = "World"
	_main.add_child(world)
	camera = Camera2D.new()
	camera.name = "Camera"
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	world.add_child(camera)
	camera.make_current()
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.name = "Overlays"
	_overlay_layer.layer = 5
	_main.add_child(_overlay_layer)
	var layer := CanvasLayer.new()
	layer.name = "Fade"
	layer.layer = 100
	_main.add_child(layer)
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color.BLACK
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.modulate.a = 0.0
	layer.add_child(_fade_rect)
	_bus("Music")
	_bus("SFX")
	_apply_prefs()
	var gd_path := game_dir + "/game.gd"
	if ResourceLoader.exists(gd_path):
		var s = load(gd_path)
		if s is Script:
			game_script = s.new()
			game_script.name = "GameScript"
			add_child(game_script)


func _create_gui() -> void:
	var path := str(args.get("gui", setting("avventura/gui/scene")))
	if not "/" in path:
		path = "res://addons/avventura/gui/%s_gui.tscn" % path  # --adv-gui=scumm | two_click
	if not ResourceLoader.exists(path):
		push_error("Avventura: GUI scene not found: " + path)
		return
	gui = load(path).instantiate()
	_main.add_child(gui)


func _process(delta: float) -> void:
	if room and not game_over and not get_tree().paused:
		state.playtime += delta
		_update_followers(delta)
		if mode == Mode.IDLE:
			_check_regions()
		else:  # like AGS, region events met during blocking scripts are queued and run afterwards
			_track_regions()
	if camera == null:
		return
	if _follow and is_instance_valid(_follow):
		camera.global_position = _follow.global_position + Vector2(0, -60)
	if _shake > 0.0:
		_shake -= delta
		camera.offset = Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)) if _shake > 0.0 else Vector2.ZERO


# --- game and rooms -----------------------------------------------------------------------

## Starts a new game. [param start] can be "room" or "room:entry" to begin elsewhere.
func new_game(start: String = "") -> void:
	_stop_title_music()
	_reset_runtime()
	state = AdvState.new()
	game_over = false
	var ctx := interp.new_ctx("", "", "init")
	for v in registry.vars:
		ctx.file = v.file
		ctx.line = v.line
		state.vars[v.name] = interp.eval(v.expr, ctx)
	state.player = registry.game.player
	if state.player == "":
		state.player = registry.characters.keys()[0] if not registry.characters.is_empty() else "player"
	for id in registry.characters:
		var p: Dictionary = registry.characters[id].get("props", {})
		if p.has("room"):
			state.chars[id] = {"room": str(p.room), "at": str(p.get("at", "")), "pos": _vec(p.get("pos", "")), "dir": str(p.get("face", ""))}
	if not state.chars.has(state.player):
		state.chars[state.player] = {"room": "", "at": "", "pos": null, "dir": ""}
	var room_id: String = registry.game.start
	var at: String = registry.game.start_at
	if start != "":
		var parts := start.split(":")
		room_id = parts[0]
		at = parts[1] if parts.size() > 1 else ""
	if room_id == "" and not registry.rooms.is_empty():
		var ids := registry.rooms.keys()
		ids.sort()
		room_id = ids[0]
	if room_id == "":
		script_error("no rooms found in %s/rooms" % game_dir)
		return
	game_started.emit()
	log_line("[new game]")
	_set_busy(true)
	await _enter_room(room_id, at, "new")
	var h := registry.find_event("", "start")
	var entered := _entered
	if not h.is_empty() and not args.has("from-room"):
		await interp.run_handler(h)
	if _entered == entered and room:
		await _room_event("enter")
	_set_busy(false)


## Moves the player to another room, running `on exit` / `on setup` / `on enter`.
## [param pos] (room coordinates) places the player at an exact point instead of an entry.
func change_room(room_id: String, at: String = "", pos: Variant = null) -> void:
	if not registry.rooms.has(room_id):
		script_error("unknown room '%s' (rooms: %s)" % [room_id, ", ".join(registry.rooms.keys())])
		return
	_set_busy(true)
	await _enter_room(room_id, at, "goto", pos)
	_set_busy(false)


func _enter_room(room_id: String, at: String, how: String, pos: Variant = null) -> void:
	var from := state.room
	_in_transition = true
	if room:
		if how == "goto":
			await _room_event("exit")
			room_exiting.emit(from)
		await fade(true, 0.3)
		if how != "load":   # on load the state is already the saved one: the old room must not overwrite it
			_store_characters()
		_unload_room()
	var scene = load(registry.rooms.get(room_id, ""))
	var node: Node = scene.instantiate() if scene is PackedScene else null
	if not node is AdvRoom:
		script_error("room '%s': the scene root must be an AdvRoom node" % room_id)
		if node:
			node.free()
		_in_transition = false
		return
	room = node
	state.room = room_id
	if how != "load":
		state.visited[room_id] = int(state.visited.get(room_id, 0)) + 1
	world.add_child(room)
	_apply_room_state()
	_spawn_characters()
	var pc := _ensure_player()
	_apply_outfits()
	if pc:
		var c: Dictionary = state.chars[state.player]
		if how == "load" or (at == "" and c.get("room", "") == room_id and c.get("pos") is Vector2 and how != "new"):
			pc.teleport(c.pos if c.get("pos") is Vector2 else pc.room_position())
			if str(c.get("dir", "")) in DIRECTIONS:
				pc.face_dir(c.dir)
		elif pos is Vector2:
			pc.teleport(pos)
		else:
			var e := _entry_point(at, from)
			pc.teleport(e.pos)
			if e.face != "":
				pc.face_dir(e.face)
		c.room = room_id
	_bring_followers(from)
	_setup_camera()
	_regions_inside = _regions_at_player()
	_pending_regions.clear()
	log_line("[room] %s" % room_id)
	await _room_event("setup")
	if room == null:
		_in_transition = false
		return
	# The room's own music waits for its 'on enter' script to start: a script that picks another
	# track (day/night themes...) wins, so the room track doesn't start just to fade out again.
	_pending_room_music = ""
	if room.music != "":
		if how == "goto":
			_pending_room_music = room.music
		else:
			play_music(room.music)
	await fade(false, 0.3)
	_in_transition = false
	room_entered.emit(room_id)
	if how == "goto":
		_store_characters()
		arrival_snapshot = state.to_dict()
		_start_room_music_soon()
		await _room_event("enter")


## Regions: `on walk_onto REGION:` / `on walk_off REGION:` when the player crosses them.
func _regions_at_player() -> Dictionary:
	var out := {}
	if room == null or player == null:
		return out
	var p := player.room_position()
	for r in room.get_regions():
		if r.enabled and r.contains(p, room):
			out[r.get_region_id()] = true
	return out


func _check_regions() -> void:
	if room == null or player == null or _in_transition:
		return
	_track_regions()
	if not _pending_regions.is_empty():
		var ev: Array = _pending_regions.pop_front()
		_region_event(ev[0], ev[1])


## Notes the regions the player entered or left since the last look (run later by _check_regions).
func _track_regions() -> void:
	if room == null or player == null or _in_transition:
		return
	var now := _regions_at_player()
	if now == _regions_inside:
		return
	for id in _regions_inside:
		if not now.has(id):
			_pending_regions.append(["walk_off", id])
	for id in now:
		if not _regions_inside.has(id):
			_pending_regions.append(["walk_onto", id])
	_regions_inside = now


## Instant moves (fast mode, skipped cutscenes) still cross the regions on their way, as a walk would.
func _track_regions_along(ch: AdvCharacter, route: PackedVector2Array) -> void:
	if ch != player or room == null or room.get_regions().is_empty():
		return
	var end := ch.room_position()
	for k in range(1, route.size()):
		var a := route[k - 1]
		var b := route[k]
		var steps := int(a.distance_to(b) / 8.0)
		for i in range(1, steps + 1):
			ch.set_room_position(a.lerp(b, float(i) / steps))
			_track_regions()
	ch.set_room_position(end)
	_track_regions()


func _region_event(event: String, id: String) -> void:
	var h := registry.find_handler(state.room, event, id, "", false)
	if h.is_empty():
		return
	log_line("[region] %s %s" % [event, id])
	_set_busy(true)
	await interp.run_handler(h, {"verb": event, "target": id, "item": ""})
	_set_busy(false)


func _room_event(event: String) -> void:
	var h := registry.find_event(state.room, event)
	if h.is_empty():
		return
	if event == "enter":
		_entered += 1
	await interp.run_handler(h)


func _unload_room() -> void:
	if room == null:
		return
	_fade_out_room_sounds(room)
	world.remove_child(room)
	room.queue_free()
	room = null
	player = null
	_follow = null


## Applies saved object overrides (visibility, state, enabled) to the room nodes.
func _apply_room_state() -> void:
	_apply_overlays()
	var prefix := state.room + "/"
	for key in state.objects:
		if not key.begins_with(prefix):
			continue
		var id: String = key.substr(prefix.length())
		var o: Dictionary = state.objects[key]
		var n := _object_node(id)
		if n == null:
			continue
		if o.has("visible") and n is CanvasItem:
			n.visible = o.visible
		if o.has("enabled"):
			if n is AdvHotspot:
				n.interactive = o.enabled
			elif n is AdvWalkArea or n is AdvWalkPath or n is AdvRegion:
				n.enabled = o.enabled
		if o.has("state"):
			_apply_state(n, str(o.state))
	# Characters managed by the engine that are elsewhere now.
	for h in room.get_hotspots():
		if h is AdvCharacter and state.chars.has(h.get_id()) and state.chars[h.get_id()].get("room", "") != state.room:
			h.get_parent().remove_child(h)
			h.queue_free()
	room.rebuild_walkable()


func _spawn_characters() -> void:
	for id in state.chars:
		var c: Dictionary = state.chars[id]
		if c.get("room", "") != state.room:
			continue
		var node := get_character(id)
		if node == null:
			node = create_character(id)
			room.add_child(node)
		if c.get("pos") is Vector2:
			node.teleport(c.pos, true)   # a saved spot is trusted (it may be off the walk area: in water, off screen)
		elif str(c.get("at", "")) != "":
			var e := _entry_point(str(c.at), "")
			node.teleport(e.pos)
		if str(c.get("dir", "")) in DIRECTIONS:
			node.face_dir(c.dir)


func _ensure_player() -> AdvCharacter:
	var node := get_character(state.player)
	if node == null and state.player != "":
		node = create_character(state.player)
		room.add_child(node)
	player = node
	return node


func _store_characters() -> void:
	if room == null:
		return
	for h in room.get_hotspots():
		if h is AdvCharacter and state.chars.has(h.get_id()):
			var c: Dictionary = state.chars[h.get_id()]
			c.pos = h.room_position()
			c.dir = h.direction


## Where to put the player: entry [param at], else a marker named like the previous
## room, else "default"/"start", else the middle of the walk area.
func _entry_point(at: String, from: String) -> Dictionary:
	var names := [at] if at != "" else [from, "default", "start"]
	for id in names:
		if id == "":
			continue
		var m := room.find_marker(id)
		if m == null:
			continue
		var face := ""
		var pos: Vector2
		if m is AdvHotspot:
			pos = room.to_local(m.get_walk_point(m.global_position))
			if m.face != "auto":
				face = m.face
		else:
			pos = room.to_local(m.global_position)
			if m is AdvEntry and m.face != "auto":
				face = m.face
		return {"pos": pos, "face": face}
	if at != "":
		script_error("room '%s' has no entry point '%s' (markers: %s)" % [state.room, at, ", ".join(room.get_markers())])
	var s := room.get_size()
	return {"pos": room.closest_walkable(Vector2(s.x / 2.0, s.y * 0.8)), "face": ""}


func _setup_camera() -> void:
	var s := room.get_size()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(s.x)
	camera.limit_bottom = int(s.y + gui_bottom_margin)
	_follow = player if room.camera_follow and player else null
	if _follow:
		camera.global_position = _follow.global_position
	else:
		camera.global_position = room.to_global(s / 2.0)
	camera.reset_smoothing()


# --- characters ---------------------------------------------------------------------------

func resolve_char(who: String) -> String:
	return state.player if who == "player" else who


## The node of a character in the current room (null when not here).
func get_character(id: String) -> AdvCharacter:
	id = resolve_char(id)
	if room == null:
		return null
	for h in room.get_hotspots():
		if h is AdvCharacter and h.get_id() == id and not h.is_queued_for_deletion():
			return h
	return null


## Creates a character node from its scene (game/characters/<id>/<id>.tscn) or a placeholder,
## applying the properties of its `character` declaration.
func create_character(id: String) -> AdvCharacter:
	var decl: Dictionary = registry.characters.get(id, {})
	var node: AdvCharacter
	var scene_path: String = decl.get("scene", "")
	if scene_path != "":
		var inst = load(scene_path).instantiate()
		if inst is AdvCharacter:
			node = inst
		else:
			script_error("character scene %s: the root must be an AdvCharacter" % scene_path)
			if inst:
				inst.free()
	if node == null:
		node = AdvCharacter.new()
	node.hotspot_id = id
	node.name = id
	node.outfit = str(state.outfits.get(id, ""))
	if decl.get("name", "") != "":
		node.display_name = decl.name
	var p: Dictionary = decl.get("props", {})
	if p.has("color"):
		node.text_color = Color.from_string(str(p.color), node.text_color)
		if scene_path == "":
			node.body_color = node.text_color.darkened(0.15)
	if p.has("body"):
		node.body_color = Color.from_string(str(p.body), node.body_color)
	if p.has("skin"):
		node.skin_color = Color.from_string(str(p.skin), node.skin_color)
	if p.has("hair"):
		node.hair_color = Color.from_string(str(p.hair), node.hair_color)
	if p.has("speed"):
		node.walk_speed = float(p.speed)
	if p.has("scale"):
		node.scale = Vector2.ONE * float(p.scale)
	if p.has("anim_speed"):
		for c in node.get_children():
			if c is AnimatedSprite2D:
				c.speed_scale = float(p.anim_speed)
	if p.has("height"):
		node.height = float(p.height)
	if p.has("description"):
		node.description = str(p.description)
	return node


func character_room(id: String) -> String:
	id = resolve_char(id)
	if state.chars.has(id):
		return str(state.chars[id].get("room", ""))
	return state.room if get_character(id) else ""


## Moves a character: to a target in the current room, or into another room.
## `anywhere`: keep the exact point even off the walkable area (to start a walk-in off screen).
func place(who: String, room_id: String, loc: Variant, anywhere: bool = false) -> void:
	var id := resolve_char(who)
	if room_id == "":
		room_id = state.room
	if not registry.rooms.has(room_id):
		script_error("place: unknown room '%s'" % room_id)
		return
	if not state.chars.has(id):
		state.chars[id] = {"room": "", "at": "", "pos": null, "dir": ""}
	var c: Dictionary = state.chars[id]
	var old_room: String = c.get("room", "")
	if id == state.player and room_id != state.room:
		script_error("place: use 'goto' to move the player to another room")
		return
	c.room = room_id
	c.at = loc if loc is String else ""
	c.pos = loc if loc is Vector2 else null
	if room_id == state.room and room:
		var node := get_character(id)
		if node == null:
			node = create_character(id)
			room.add_child(node)
		var p = position_of(loc, node) if loc != null else _entry_point("", "").pos
		if p != null:
			node.teleport(p, anywhere)
			c.pos = node.room_position()
	elif old_room == state.room and room:
		var node := get_character(id)
		if node:
			node.get_parent().remove_child(node)
			node.queue_free()


## Dresses a character in an outfit: its walk/idle/talk animations become NAME_walk_*,
## NAME_idle_*, NAME_talk_* where the scene has them (like AGS ChangeView). "" or "none" = normal.
func set_outfit(who: String, outfit: String) -> void:
	var id := resolve_char(who)
	if outfit == "none":
		outfit = ""
	if outfit == "":
		state.outfits.erase(id)
	else:
		state.outfits[id] = outfit
	var node := get_character(id)
	if node:
		node.outfit = outfit


## Makes [param who] follow [param leader] around, also into other rooms (AGS FollowCharacter):
## it walks back next to the leader when it gets farther than [param dist] pixels (0 = default).
## leader "" or "none" stops following.
func set_follow(who: String, leader: String, dist: int = 0) -> void:
	var id := resolve_char(who)
	if leader in ["", "none"]:
		state.follows.erase(id)
		return
	state.follows[id] = {"leader": resolve_char(leader), "dist": dist}


const FOLLOW_GAP := 60.0

var _follow_t := 0.0


func _update_followers(delta: float) -> void:
	_follow_t -= delta
	if _follow_t > 0.0 or _in_transition or state.follows.is_empty():
		return
	_follow_t = 0.3
	for id in state.follows:
		var f: Dictionary = state.follows[id]
		var node := get_character(id)
		var lead := get_character(str(f.get("leader", "")))
		if node == null or lead == null or node.is_walking:
			continue
		var gap: float = maxf(float(f.get("dist", 0)), FOLLOW_GAP)
		var lp := lead.room_position()
		var p := node.room_position()
		if p.distance_to(lp) > gap * 1.8:
			node.move_to(lp + Vector2(gap if p.x > lp.x else -gap, 0))


## Followers of the player who were in the room just left arrive with the player.
func _bring_followers(from: String) -> void:
	if player == null or from == "" or from == state.room:
		return
	var k := 0
	for id in state.follows:
		var f: Dictionary = state.follows[id]
		if str(f.get("leader", "")) != state.player or not state.chars.has(id):
			continue
		var c: Dictionary = state.chars[id]
		if c.get("room", "") != from:
			continue
		var node := get_character(id)
		if node == null:
			node = create_character(id)
			room.add_child(node)
		k += 1
		var gap: float = maxf(float(f.get("dist", 0)), FOLLOW_GAP)
		node.teleport(player.room_position() + Vector2(-gap * k if k % 2 == 1 else gap * k, 0))
		node.face_dir(player.direction)
		c.room = state.room
		c.at = ""
		c.pos = node.room_position()


func _apply_outfits() -> void:
	if room == null:
		return
	for h in room.get_hotspots():
		if h is AdvCharacter:
			h.outfit = str(state.outfits.get(h.get_id(), ""))


## Switches the character controlled by the player (Maniac Mansion style).
func set_player(id: String) -> void:
	if not state.chars.has(id):
		if get_character(id) == null:
			script_error("control: character '%s' is not placed in any room (use 'place %s in ROOM')" % [id, id])
			return
		state.chars[id] = {"room": state.room, "at": "", "pos": get_character(id).room_position(), "dir": ""}
	_store_characters()
	state.player = id
	var r: String = state.chars[id].get("room", "")
	if r != state.room and r != "":
		await change_room(r)
	else:
		player = get_character(id)
		if room and room.camera_follow:
			_follow = player
	player_changed.emit(id)
	inventory_changed.emit(id)


# --- player actions -----------------------------------------------------------------------

## Is the game waiting for the player? (no script, no walk, no transition)
func is_idle() -> bool:
	return mode == Mode.IDLE and not _approaching and not _in_transition and _pending_regions.is_empty() \
		and (player == null or not player.is_walking)


## Can the player click on things now? (walking can be interrupted by a new click)
func accepts_input() -> bool:
	return mode == Mode.IDLE and not _in_transition and _cutscene_depth == 0 and not game_over and room != null


## Performs a player action, exactly like a click: walks to the target, then runs the
## matching `on VERB TARGET` (or `on VERB ITEM on TARGET`) handler.
func perform(verb: String, target: String, item: String = "", instant: bool = false) -> void:
	if not accepts_input():
		return
	var hs: AdvHotspot = room.find_hotspot(target)
	if hs and (not hs.is_visible_in_tree() or not hs.interactive):
		hs = null
	var inv := hs == null and has_item(target)
	if hs == null and not inv:
		log_line("[nothing] there is no '%s' here" % target)
		return
	if item != "" and not has_item(item):
		log_line("[nothing] you don't have '%s'" % item)
		return
	action_performed.emit(verb, target, item)
	_interaction += 1
	var my := _interaction
	var unreachable := false
	if hs and hs != player and player:
		if hs.walk_before and (verb != "look" or walk_before_look):
			var ok := await _approach(hs, my, instant)
			if my != _interaction:
				return
			if not ok:
				log_line("[unreachable] %s" % target)
				unreachable = true
		else:
			player.face_towards(hs.global_position)
	if not accepts_input():
		return
	# On a map, a spot on a trail network the player isn't on (across a river): nothing happens but
	# a look or a word; exits are handled by _builtin (no room change). Elsewhere handlers decide
	# (a seated player still reaches the table).
	if unreachable and room.has_trails() and not (hs and hs.is_exit()) and not verb in ["look", "talk"]:
		_set_busy(true)
		await say(state.player, tr("I can't get there from here."))
		_set_busy(false)
		return
	_set_busy(true)
	var locals := {"verb": verb, "target": target, "item": item}
	var h := registry.find_handler(state.room, verb, target, item, false)
	if item != "" and h.is_empty() and verb == "use" and hs != null and hs == player:
		h = registry.find_handler(state.room, "use", item, "", false)   # use ITEM on oneself: its own use
	if item != "" and h.is_empty() and verb == "use" and hs is AdvCharacter:
		h = registry.find_handler(state.room, "give", target, item, false)
	if not h.is_empty():
		await interp.run_handler(h, locals)
	else:
		var done: bool = await _builtin(verb, hs, target, item, unreachable)
		if not done:
			h = registry.find_handler(state.room, verb, target, item, true)
			if not h.is_empty():
				await interp.run_handler(h, locals)
			else:
				await say(state.player, tr(_fallback_line(verb)))
	_set_busy(false)


## Walks the player to a point of the room (floor click). Cancels a pending action.
func walk_player(to: Vector2) -> void:
	if not accepts_input() or player == null:
		return
	# `on walk floor:` in the room script runs first; a `stop` in it cancels the walk
	# (a player held fast, a floor that gives way...).
	var h := registry.find_handler(state.room, "walk", "floor", "", false)
	if not h.is_empty():
		_interaction += 1
		_set_busy(true)
		var r: int = await interp.run_handler(h, {"verb": "walk", "target": "floor", "item": "",
			"x": roundi(to.x), "y": roundi(to.y)})
		_set_busy(false)
		if r == AdvInterpreter.STOP or not accepts_input():
			return
	_interaction += 1
	_approaching = false
	if fast:
		var route := room.find_path(player.room_position(), to)
		if _jump(player, to):
			_track_regions_along(player, route)
	else:
		player.move_to(to)


func _approach(hs: AdvHotspot, my: int, instant: bool) -> bool:
	var dest := room.to_local(hs.get_walk_point(player.global_position))
	_approaching = true
	var ok := true
	if fast or skipping or instant:
		ok = _jump(player, dest)
	else:
		ok = await player.move_to(dest)
	if my != _interaction:
		return false
	if ok and room and player.room_position().distance_to(room.closest_walkable(dest)) > 8.0:
		ok = false   # stopped short: the spot is in a part of the room that can't be reached
	_approaching = false
	if hs.face != "auto":
		player.face_dir(hs.face)
	else:
		player.face_towards(hs.global_position)
	if hs is AdvCharacter and hs.turns_to_player:
		hs.face_towards(player.global_position)
	return ok


func _builtin(verb: String, hs: AdvHotspot, target: String, item: String, unreachable := false) -> bool:
	if item != "":
		return false
	if unreachable and hs and hs.is_exit():
		return verb == "walk" or verb == hs.get_default_verb()   # can't get there: no room change
	if hs == null:
		if verb == "look":
			var desc := str(registry.items.get(target, {}).get("props", {}).get("description", ""))
			if desc != "":
				await say(state.player, tr(desc))
				return true
		return false
	if hs.is_exit() and (verb == "walk" or verb == hs.get_default_verb()):
		await change_room(hs.exit_to, hs.exit_entry)
		return true
	if verb == "walk":
		return true
	if verb == "look" and hs.description != "":
		await say(state.player, tr(hs.description))
		return true
	if verb == "pick" and hs.pickup_item != "":
		await pickup(hs.get_id(), hs.pickup_item)
		return true
	return false


func _fallback_line(verb: String) -> String:
	match verb:
		"look":
			return "Nothing special."
		"talk":
			return "No answer."
		"pick":
			return "I can't pick that up."
		"open":
			return "It doesn't open."
		"close":
			return "It doesn't close."
		"push", "pull":
			return "It won't move."
	return "That doesn't work."


func select_item(item: String) -> void:
	if item != "" and not has_item(item):
		return
	selected_item = item
	item_selected.emit(item)


# --- commands used by scripts -------------------------------------------------------------

## Shows a line of dialogue and waits for it (click to skip).
## [param at]: optional fixed screen position of the text (top-left), like AGS SayAt.
func say(who: String, text: String, mood: String = "", at: Variant = null) -> void:
	var id := resolve_char(who)
	log_line("%s: %s" % [id, text])
	var ch := get_character(id)
	speaking[id] = true
	if at is Vector2:
		speech_pos[id] = at
	else:
		speech_pos.erase(id)
	speech_started.emit(id, text)
	if ch:
		ch.start_talking(mood)
	if not (fast or skipping):
		var secs := maxf(float(setting("avventura/text/min_seconds")), text.length() * float(setting("avventura/text/seconds_per_character")))
		secs /= maxf(float(prefs.text_speed), 0.1)
		var w := _Waiter.new()
		if prefs.auto_advance:
			get_tree().create_timer(secs, false).timeout.connect(w.done)
		line_skipped.connect(w.done, CONNECT_ONE_SHOT)
		await w.finished
	if ch and is_instance_valid(ch):
		ch.stop_talking()
	speaking.erase(id)
	speech_finished.emit(id)
	speech_pos.erase(id)


func skip_line() -> void:
	line_skipped.emit()


func is_speaking() -> bool:
	return not speaking.is_empty()


func walk(who: String, target: Variant, wait_arrival: bool = true, anywhere: bool = false) -> void:
	var ch := get_character(who)
	if ch == null:
		script_error("walk: '%s' is not in room '%s'" % [resolve_char(who), state.room])
		return
	var pos = position_of(target, ch)
	if pos == null:
		return
	if fast or skipping:
		var from := ch.room_position()
		var route := PackedVector2Array([from, pos])
		if anywhere:
			ch.stop()
			ch.set_room_position(pos)
		elif ch == player and room:
			route = room.find_path(from, pos)
			_jump(ch, pos)
		else:
			_jump(ch, pos)
		_track_regions_along(ch, route)
		return
	if wait_arrival:
		await ch.move_to(pos, anywhere)
	else:
		ch.move_to(pos, anywhere)


## Instant move that still respects the walk areas: false (and no move) when unreachable.
func _jump(ch: AdvCharacter, dest: Vector2) -> bool:
	var path := room.find_path(ch.room_position(), dest) if room else PackedVector2Array([dest])
	if path.is_empty():
		return false
	ch.teleport(path[path.size() - 1])
	return true


func face(who: String, to: String) -> void:
	var ch := get_character(who)
	if ch == null:
		script_error("face: '%s' is not in room '%s'" % [resolve_char(who), state.room])
		return
	if to in DIRECTIONS:
		ch.face_dir(to)
		return
	var n := room.find_marker(resolve_char(to))
	if n == null:
		script_error("face: unknown target '%s'" % to)
		return
	ch.face_towards(n.global_position)


func anim(who: String, anim_name: String, wait_end: bool = true, loop: bool = false) -> void:
	var ch := get_character(who)
	if ch == null:
		script_error("anim: '%s' is not in room '%s'" % [resolve_char(who), state.room])
		return
	if fast or skipping:
		if loop or anim_name in ["idle", "stop"]:
			ch.play_anim(anim_name, false, loop)
		return
	if wait_end:
		await ch.play_anim(anim_name, true, loop)
	else:
		ch.play_anim(anim_name, false, loop)


func wait(secs: float) -> void:
	if fast or skipping or secs <= 0.0:
		return
	var w := _Waiter.new()
	get_tree().create_timer(secs, false).timeout.connect(w.done)
	skip_started.connect(w.done, CONNECT_ONE_SHOT)
	await w.finished


## A position in room coordinates: a Vector2, or the walk point of a hotspot/marker/character.
func position_of(target: Variant, walker: Node2D = null) -> Variant:
	if target is Vector2:
		return target
	var id := resolve_char(str(target))
	var n: Node2D = room.find_marker(id) if room else null
	if n == null:
		script_error("unknown target '%s' in room '%s'" % [id, state.room])
		return null
	if n is AdvHotspot:
		return room.to_local(n.get_walk_point(walker.global_position if walker else n.global_position))
	return room.to_local(n.global_position)


func inventory_add(item: String, who: String = "player") -> void:
	var id := resolve_char(who)
	if not registry.items.has(item):
		_warn_once("item '%s' is not declared (add a line: item %s \"Name\")" % [item, item])
	var inv := state.items_of(id)
	if item in inv:
		return
	inv.append(item)
	log_line("[+%s] %s" % ["" if id == state.player else " " + id, item])
	inventory_changed.emit(id)


func inventory_remove(item: String, who: String = "player") -> void:
	var id := resolve_char(who)
	var inv := state.items_of(id)
	if not item in inv:
		return
	inv.erase(item)
	if selected_item == item and id == state.player:
		select_item("")
	log_line("[-%s] %s" % ["" if id == state.player else " " + id, item])
	inventory_changed.emit(id)


func has_item(item: String, who: String = "") -> bool:
	var id := resolve_char(who if who != "" else "player")
	return item in state.items_of(id)


## Walks to an object, picks it up (hides it) and adds the item to the inventory.
func pickup(obj: String, item: String = "") -> void:
	var hs: AdvHotspot = room.find_hotspot(obj) if room else null
	if item == "":
		item = hs.pickup_item if hs and hs.pickup_item != "" else obj
	if hs and player and hs != player and (fast or skipping):
		_jump(player, room.to_local(hs.get_walk_point(player.global_position)))
	elif hs and player and hs != player:
		var dest := room.to_local(hs.get_walk_point(player.global_position))
		if player.room_position().distance_to(dest) > 12.0:
			await player.move_to(dest)
		player.face_towards(hs.global_position)
		if player.has_anim("pickup"):
			await player.play_anim("pickup")
		else:
			player.play_anim("pickup", false)
			await wait(0.35)
	if hs:
		set_object_visible(obj, false)
	inventory_add(item)


func set_object_visible(obj: String, value: bool, room_id: String = "") -> void:
	_set_object(obj, "visible", value, room_id)


## Shows or hides an object with a dissolve of [param secs] seconds (`show obj fade 2`).
func fade_object(obj: String, value: bool, secs: float, room_id: String = "") -> void:
	var n := _object_node(obj) if room_id == "" or room_id == state.room else null
	if n == null or not n is CanvasItem or fast or skipping or secs <= 0.0:
		set_object_visible(obj, value, room_id)
		return
	var item := n as CanvasItem
	var alpha := item.modulate.a if item.visible else 0.0
	if value:
		item.modulate.a = alpha
		set_object_visible(obj, true, room_id)
	var tw := create_tween()
	tw.tween_property(item, "modulate:a", 1.0 if value else 0.0, secs)
	await tw.finished
	if not value:
		set_object_visible(obj, false, room_id)
	item.modulate.a = 1.0


func set_object_enabled(obj: String, value: bool, room_id: String = "") -> void:
	_set_object(obj, "enabled", value, room_id)


func set_object_state(obj: String, value: String, room_id: String = "") -> void:
	_set_object(obj, "state", value, room_id)


func _set_object(obj: String, key: String, value: Variant, room_id: String) -> void:
	if key == "visible" and room_id == "" and registry.overlays.has(obj) and _object_node(obj) == null:
		set_overlay_visible(obj, value)
		return
	var rid := room_id if room_id != "" else state.room
	if not registry.rooms.has(rid):
		script_error("unknown room '%s'" % rid)
		return
	state.set_object(rid, obj, key, value)
	if rid != state.room or room == null:
		return
	var n := _object_node(obj)
	if n == null:
		script_error("room '%s' has no object '%s'" % [rid, obj])
		return
	match key:
		"visible":
			if n is CanvasItem:
				n.visible = value
		"enabled":
			if n is AdvHotspot:
				n.interactive = value
			elif n is AdvWalkArea or n is AdvWalkPath:
				n.enabled = value
				room.rebuild_walkable()
			elif n is AdvRegion:
				n.enabled = value
		"state":
			_apply_state(n, str(value))


func _apply_state(n: Node, value: String) -> void:
	if n is AdvHotspot:
		n.set_state(value)
	elif n is AnimatedSprite2D and n.sprite_frames and n.sprite_frames.has_animation(value):
		n.play(value)
	elif n is AnimationPlayer and n.has_animation(value):
		n.play(value)


func _object_node(id: String) -> Node:
	if room == null:
		return null
	var h := room.find_hotspot(id)
	if h:
		return h
	var a := room.find_walk_area(id)
	if a:
		return a
	for r in room.get_regions():
		if r.get_region_id() == id:
			return r
	return room.find_marker(id)


func get_object_state(obj: String, room_id: String = "") -> String:
	var rid := room_id if room_id != "" else state.room
	var o := state.object(rid, obj)
	if o.has("state"):
		return str(o.state)
	if rid == state.room:
		var h := room.find_hotspot(obj) if room else null
		if h:
			return h.state
	return ""


func is_object_visible(obj: String, room_id: String = "") -> bool:
	if room_id == "" and registry.overlays.has(obj) and _object_node(obj) == null:
		return bool(state.object(OVERLAYS, obj).get("visible", false))
	var rid := room_id if room_id != "" else state.room
	var o := state.object(rid, obj)
	if o.has("visible"):
		return o.visible
	if rid == state.room:
		var n := _object_node(obj)
		if n is CanvasItem:
			return n.visible
	return true


func is_object_enabled(obj: String, room_id: String = "") -> bool:
	var rid := room_id if room_id != "" else state.room
	var o := state.object(rid, obj)
	if o.has("enabled"):
		return o.enabled
	if rid == state.room:
		var n := _object_node(obj)
		if n is AdvHotspot:
			return n.interactive
		if n is AdvWalkArea or n is AdvWalkPath or n is AdvRegion:
			return n.enabled
	return true


func set_option(ref: String, on: bool) -> void:
	var parts := ref.split(".")
	var d: Dictionary = registry.dialogs.get(parts[0], {})
	var found := false
	if parts.size() == 2 and not d.is_empty():
		for o in d.options:
			if o.id == parts[1]:
				found = true
				break
	if not found:
		script_error("option: unknown dialog option '%s'" % ref)
		return
	state.option(ref).on = on


func get_var(name: String) -> Variant:
	return state.vars.get(name, null)


## The score kept by the game's `score VAR MAX` declaration as [points, most points], or [] when
## the game keeps no score. Shown in the pause menu.
func score() -> Array:
	if registry.game.score == "":
		return []
	return [int(get_var(registry.game.score) if get_var(registry.game.score) != null else 0), int(registry.game.score_max)]


func set_var(name: String, value: Variant) -> void:
	state.vars[name] = value


# --- dialogs, cutscenes, fades ----------------------------------------------------------------

## Shows dialog options and waits for the choice. Returns the index (or -1 if aborted).
func request_choice(texts: Array) -> int:
	pending_choices = texts.duplicate()
	mode = Mode.CHOICE
	var shown := []
	for i in texts.size():
		shown.append("%d) %s" % [i + 1, texts[i]])
	log_line("[choose] " + "  ".join(shown))
	choice_requested.emit(texts)
	var idx: int = await choice_made
	pending_choices = []
	if mode == Mode.CHOICE:
		mode = Mode.BUSY if _busy > 0 else Mode.IDLE
	return idx


func choose(index: int) -> void:
	if mode != Mode.CHOICE or index < 0 or index >= pending_choices.size():
		return
	mode = Mode.BUSY
	choice_made.emit(index)


func begin_cutscene() -> void:
	_cutscene_depth += 1
	if _cutscene_depth == 1:
		cutscene_changed.emit(true)


func end_cutscene() -> void:
	_cutscene_depth = maxi(0, _cutscene_depth - 1)
	if _cutscene_depth == 0:
		skipping = false
		cutscene_changed.emit(false)


func in_cutscene() -> bool:
	return _cutscene_depth > 0


## Fast-forwards the running cutscene (Esc).
func skip_cutscene() -> void:
	if _cutscene_depth > 0 and not skipping:
		skipping = true
		log_line("[skip]")
		skip_started.emit()
		line_skipped.emit()


func fade(out: bool, secs: float = 0.5) -> void:
	if _fade_rect == null:
		return
	var target := 1.0 if out else 0.0
	if fast or skipping or secs <= 0.0:
		_fade_rect.modulate.a = target
		return
	var tw := create_tween()
	tw.tween_property(_fade_rect, "modulate:a", target, secs)
	await tw.finished


func end_game() -> void:
	game_over = true
	log_line("[game ended]")
	game_ended.emit()


# --- camera and audio ---------------------------------------------------------------------------

func camera_follow(who: String) -> void:
	_follow = get_character(who)


func camera_to(target: Variant, secs: float = 0.0) -> void:
	_follow = null
	var p: Variant = target
	if not target is Vector2:
		var n: Node2D = room.find_marker(resolve_char(str(target))) if room else null
		if n == null:
			script_error("camera: unknown target '%s'" % target)
			return
		p = room.to_local(n.global_position)
	var gp: Vector2 = room.to_global(p)
	if fast or skipping or secs <= 0.0:
		camera.global_position = gp
		camera.reset_smoothing()
		return
	camera.position_smoothing_enabled = false
	var tw := create_tween()
	tw.tween_property(camera, "global_position", gp, secs).set_trans(Tween.TRANS_SINE)
	await tw.finished
	camera.position_smoothing_enabled = true


func camera_shake(secs: float = 0.5) -> void:
	_shake = secs


func play_sound(sound_name: String) -> void:
	var stream := _audio(sound_name)
	if stream == null:
		_warn_once("sound '%s' not found in %s/audio" % [sound_name, game_dir])
		return
	log_line("[sound] " + sound_name)
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = "SFX"
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## A footstep of [param ch] on the room's floor (AdvRoom.footsteps), from where the character
## is: softer for far (smaller) figures, slightly varied each time.
func footstep(ch: AdvCharacter) -> void:
	if room == null or room.footsteps == "" or fast or skipping or ch.get_parent() == null:
		return
	var variants: Array = _footstep_cache.get(room.footsteps, [])
	if variants.is_empty():
		for i in range(1, 9):
			var v := _audio("%s_%d" % [room.footsteps, i])
			if v:
				variants.append(v)
		if variants.is_empty() and _audio(room.footsteps):
			variants.append(_audio(room.footsteps))
		if variants.is_empty():
			_warn_once("footsteps '%s' not found in %s/audio" % [room.footsteps, game_dir])
			return
		_footstep_cache[room.footsteps] = variants
	var p := AudioStreamPlayer2D.new()
	p.stream = variants[randi() % variants.size()]
	p.bus = "SFX"
	p.max_distance = 4000.0
	p.attenuation = 0.4
	p.pitch_scale = randf_range(0.92, 1.08)
	p.volume_db = linear_to_db(clampf(absf(ch.scale.y), 0.25, 1.2)) - (0.0 if ch == player else 3.0) + randf_range(-1.5, 1.0)
	ch.get_parent().add_child(p)
	p.global_position = ch.global_position
	p.finished.connect(p.queue_free)
	p.play()


# --- music (iMuse-like transitions) -------------------------------------------------------------
# A new track never cuts in: the old one fades out while the new one fades in (equal power,
# avventura/audio/music_fade seconds). Coming back to a track heard recently resumes it where it
# was (within avventura/audio/music_resume_seconds), so walking between two rooms with different
# music doesn't restart them every time.

## Plays a music track (game/audio/NAME), crossfading from the current one. [param fade] < 0 uses
## the project setting; 0 cuts.
func play_music(music_name: String, fade: float = -1.0) -> void:
	_pending_room_music = ""
	if music_name == _music_name and _music and _music.playing:
		return
	var stream := _audio(music_name)
	if stream == null:
		_warn_once("music '%s' not found in %s/audio" % [music_name, game_dir])
		return
	if "loop" in stream:
		stream.loop = true
	log_line("[music] " + music_name)
	var secs := _music_fade_secs(fade)
	_fade_out_music(secs)
	_music_name = music_name
	_music = AudioStreamPlayer.new()
	_music.bus = _bus("Music")
	_music.stream = stream
	add_child(_music)
	var from := 0.0
	var mark: Dictionary = _music_marks.get(music_name, {})
	if not mark.is_empty() and Time.get_ticks_msec() - int(mark.t) < float(setting("avventura/audio/music_resume_seconds")) * 1000.0:
		from = float(mark.pos)
		var length := stream.get_length()
		if length > 0.0:
			from = fmod(from, length)
	if secs <= 0.0:
		_music.play(from)
		return
	_music.volume_db = -80.0
	_music.play(from)
	var p := _music
	var t := p.create_tween()
	t.tween_method(func(v: float): p.volume_db = linear_to_db(maxf(sin(v * PI / 2.0), 0.0001)), 0.0, 1.0, secs)


## Stops the music, fading it out (see play_music).
func stop_music(fade: float = -1.0) -> void:
	_pending_room_music = ""
	_fade_out_music(_music_fade_secs(fade))
	_music_name = ""


## Starts the room's music a couple of frames after its 'on enter' script began, unless the script
## has chosen the music itself (play_music / stop_music clear the pending track).
func _start_room_music_soon() -> void:
	if _pending_room_music == "":
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if _pending_room_music != "":
		play_music(_pending_room_music)


func _music_fade_secs(fade: float) -> float:
	if fast or skipping:
		return 0.0
	return float(setting("avventura/audio/music_fade")) if fade < 0.0 else fade


## The current track fades out on its own player and frees itself; its position is remembered.
func _fade_out_music(secs: float) -> void:
	var p := _music
	_music = null
	if p == null or not is_instance_valid(p):
		return
	if p.playing and _music_name != "":
		_music_marks[_music_name] = {"pos": p.get_playback_position(), "t": Time.get_ticks_msec()}
	if secs <= 0.0 or not p.playing:
		p.queue_free()
		return
	var start := p.volume_db
	var t := p.create_tween()
	t.tween_method(func(v: float): p.volume_db = start + linear_to_db(maxf(cos(v * PI / 2.0), 0.0001)), 0.0, 1.0, secs)
	t.tween_callback(p.queue_free)


## Sounds still playing in a room that is being left (ambiences, loops) fade out instead of
## stopping dead: their players move to Adv for the fade.
func _fade_out_room_sounds(node: Node) -> void:
	var secs := 0.0 if (fast or skipping) else float(setting("avventura/audio/room_sound_fade"))
	for p in node.find_children("*", "AudioStreamPlayer", true, false):
		if not p.playing or secs <= 0.0:
			continue
		var pos: float = p.get_playback_position()
		p.get_parent().remove_child(p)
		add_child(p)
		p.play(pos)
		var start: float = p.volume_db
		var t := p.create_tween()
		t.tween_method(func(v: float): p.volume_db = start + linear_to_db(maxf(1.0 - v, 0.0001)), 0.0, 1.0, secs)
		t.tween_callback(p.queue_free)


## Plays a video full screen and waits for its end; a click or Esc skips it unless
## [param skippable] is false.
func play_video(video_name: String, skippable: bool = true) -> void:
	var path := _video_path(video_name)
	if path == "":
		_warn_once("video '%s' not found in %s/video" % [video_name, game_dir])
		return
	log_line("[video] " + video_name)
	if fast or skipping or DisplayServer.get_name() == "headless":
		return
	var layer := CanvasLayer.new()
	layer.layer = 101   # above the fade layer (100): a video started after `fade out` is seen
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var player_node := VideoStreamPlayer.new()
	player_node.stream = load(path)
	player_node.expand = true
	player_node.set_anchors_preset(Control.PRESET_FULL_RECT)
	player_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(player_node)
	add_child(layer)
	var w := _Waiter.new()
	player_node.finished.connect(w.done)
	if skippable:
		line_skipped.connect(w.done, CONNECT_ONE_SHOT)
		skip_started.connect(w.done, CONNECT_ONE_SHOT)
	_playing_video = true
	player_node.play()
	await w.finished
	_playing_video = false
	layer.queue_free()


func _video_path(video_name: String) -> String:
	for dir in ["video", "videos", "audio"]:
		for ext in ["ogv", "webm"]:
			var p := "%s/%s/%s.%s" % [game_dir, dir, video_name, ext]
			if ResourceLoader.exists(p) or FileAccess.file_exists(p):
				return p
	return ""


func is_playing_video() -> bool:
	return _playing_video


## Title-screen music: an audio file named like one of these (game/audio/menu.mp3...).
const TITLE_MUSIC := ["menu", "title", "titolo"]


## The intro movie (setting avventura/general/intro_video, a name in GAME/video/), played when a
## new game starts from the title menu; it cannot be skipped.
func play_intro() -> void:
	var v := str(setting("avventura/general/intro_video"))
	if v == "":
		return
	stop_music()
	await play_video(v, false)


## Plays the title-screen music, if the game has one. It stops when a game starts or is loaded.
func play_title_music() -> void:
	for n in TITLE_MUSIC:
		if _audio(n) != null:
			play_music(n)
			return


func _stop_title_music() -> void:
	if _music_name in TITLE_MUSIC:
		stop_music()




func _audio(sound_name: String) -> AudioStream:
	for dir in ["audio", "music", "sounds"]:
		for ext in ["ogg", "wav", "mp3"]:
			var p := "%s/%s/%s.%s" % [game_dir, dir, sound_name, ext]
			if ResourceLoader.exists(p):
				return load(p)
	return null


func _bus(bus_name: String) -> String:
	if AudioServer.get_bus_index(bus_name) == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, bus_name)
		AudioServer.set_bus_send(i, "Master")
	return bus_name


# --- queries for GUIs and tools -----------------------------------------------------------------

## The topmost interactive hotspot at a world position.
## with_player: the player character counts too (a target for "use ITEM with").
func hotspot_at(world_pos: Vector2, with_player := false) -> AdvHotspot:
	if room == null:
		return null
	var best: AdvHotspot = null
	var best_key := []
	for h in room.get_hotspots():
		if (h == player and not with_player) or not h.interactive or not h.is_visible_in_tree():
			continue
		if not h.contains_point(world_pos):
			continue
		var key := [h.click_priority, 1 if h is AdvCharacter else 0, h.z_index, -_click_area(h)]
		if best == null or key > best_key:
			best = h
			best_key = key
	return best


func _click_area(h: AdvHotspot) -> float:
	for c in h.get_children():
		if c is CollisionPolygon2D:
			var a := 0.0
			var p: PackedVector2Array = c.polygon
			for i in p.size():
				a += p[i].cross(p[(i + 1) % p.size()])
			return absf(a) / 2.0
		if c is CollisionShape2D and c.shape:
			var r: Rect2 = c.shape.get_rect()
			return r.size.x * r.size.y
		if c is Sprite2D or c is AnimatedSprite2D:
			var r := AdvHotspot.sprite_rect(c)
			return r.size.x * r.size.y
	var fr := h._fallback_rect()
	return fr.size.x * fr.size.y if fr.size != Vector2.ZERO else 1e9


func screen_to_world(screen_pos: Vector2) -> Vector2:
	return world.get_viewport().get_canvas_transform().affine_inverse() * screen_pos


func world_to_screen(world_pos: Vector2) -> Vector2:
	return world.get_viewport().get_canvas_transform() * world_pos


## Screen position above a speaking character (null when not in the room).
func speech_anchor(char_id: String) -> Variant:
	var ch := get_character(char_id)
	if ch:
		return world_to_screen(ch.get_speech_anchor())
	# Objects can talk too (a parrot, a talking skull...): above their shape.
	var h: AdvHotspot = room.find_hotspot(char_id) if room else null
	if h and h.is_visible_in_tree():
		var b := h.get_global_bounds()
		return world_to_screen(Vector2(b.get_center().x, b.position.y - 10))
	return null


func display_name(id: String) -> String:
	if room:
		var h := room.find_hotspot(id)
		if h:
			return tr(h.get_display_name())
	if registry.items.has(id):
		return tr(registry.item_name(id))
	var c: Dictionary = registry.characters.get(id, {})
	if c.get("name", "") != "":
		return tr(c.name)
	return tr(id.capitalize())


func text_color(char_id: String) -> Color:
	var ch := get_character(char_id)
	if ch:
		return ch.text_color
	var p: Dictionary = registry.characters.get(resolve_char(char_id), {}).get("props", {})
	if p.has("color"):
		return Color.from_string(str(p.color), Color.WHITE)
	return Color(0.95, 0.95, 0.95)


func item_icon(item: String) -> Texture2D:
	# Cached: textures must stay referenced while the GUI draws them.
	if _icons.has(item):
		return _icons[item]
	var tex := _find_item_icon(item)
	_icons[item] = tex
	return tex


func _find_item_icon(item: String) -> Texture2D:
	var p: Dictionary = registry.items.get(item, {}).get("props", {})
	var candidates := []
	if p.has("icon"):
		candidates.append(str(p.icon))
	for ext in ["png", "svg", "webp"]:
		candidates.append("%s/items/%s.%s" % [game_dir, item, ext])
	for path in candidates:
		if ResourceLoader.exists(path):
			var t = load(path)
			if t is Texture2D:
				return t
	return null


func item_color(item: String) -> Color:
	var p: Dictionary = registry.items.get(item, {}).get("props", {})
	if p.has("color"):
		return Color.from_string(str(p.color), Color(0.6, 0.5, 0.35))
	return Color.from_hsv(float(hash(item) % 360) / 360.0, 0.45, 0.75)


func player_items() -> Array:
	return state.items_of(state.player).duplicate()


func recently_said(text: String) -> bool:
	var t := text.to_lower()
	for line in _recent:
		if t in line.to_lower():
			return true
	return false


func clear_recent() -> void:
	_recent = PackedStringArray()


## A GDScript object (room script or game.gd) that has [param method].
func find_script_method(method: String) -> Object:
	if room and room.has_method(method):
		return room
	if game_script and game_script.has_method(method):
		return game_script
	return null


# --- save / load -----------------------------------------------------------------------------

func can_save() -> bool:
	return mode == Mode.IDLE and not _in_transition and _cutscene_depth == 0 and room != null and not game_over


func save_game(slot: String) -> bool:
	if room == null:
		return false
	_store_characters()
	var path := save_path(slot)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var data := state.to_dict()
	data["meta"] = {"title": registry.game.title, "room_name": room.get_display_name(),
		"time": Time.get_datetime_string_from_system(false, true), "engine": VERSION}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		script_error("cannot write save file %s" % path)
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	log_line("[saved] %s" % path)
	return true


func load_game(slot: String) -> bool:
	_stop_title_music()
	var path := save_path(slot)
	if not FileAccess.file_exists(path):
		script_error("save file not found: %s" % path)
		return false
	var s := AdvState.from_json(FileAccess.get_file_as_string(path))
	if s == null or not registry.rooms.has(s.room):
		script_error("invalid save file: %s" % path)
		return false
	_reset_runtime()
	state = s
	game_over = false
	_set_busy(true)
	await _enter_room(state.room, "", "load")
	_set_busy(false)
	log_line("[loaded] %s" % path)
	return true


## Chapter starts: saves in GAME_DIR/scene/*.json made by the walkthrough with `checkpoint`.
func chapters_dir() -> String:
	return game_dir + "/scene"


## Chapter starts, sorted by file name: [{path, title}].
func list_chapters() -> Array:
	var out := []
	var dir := chapters_dir()
	if not DirAccess.dir_exists_absolute(dir):
		return out
	var files := Array(DirAccess.get_files_at(dir))
	files.sort()
	for f in files:
		if f.get_extension() != "json":
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + f))
		if data is Dictionary:
			out.append({"path": dir + "/" + f, "title": str(data.get("meta", {}).get("chapter", f.get_basename()))})
	return out


## Saves the state of the last room arrival as a chapter start (`checkpoint` command).
func save_chapter(id: String, title: String) -> bool:
	if arrival_snapshot.is_empty():
		script_error("checkpoint: no room arrival to save yet")
		return false
	var data := arrival_snapshot.duplicate(true)
	data["meta"] = {"title": registry.game.title, "chapter": title, "engine": VERSION}
	var path := chapters_dir() + "/" + id + ".json"
	DirAccess.make_dir_recursive_absolute(chapters_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		script_error("cannot write chapter file %s" % path)
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	log_line("[chapter] %s" % path)
	return true


## Starts playing from a chapter: loads its state and replays the room's arrival.
func load_chapter(path: String) -> bool:
	if not await load_game(path):
		return false
	await _room_event("enter")
	return true


func save_path(slot: String) -> String:
	if slot.contains("/") or slot.ends_with(".json"):
		return slot
	return "%s/%s.json" % [save_dir, slot]


## Save slots with their metadata, newest first.
func list_saves() -> Array:
	var out := []
	if not DirAccess.dir_exists_absolute(save_dir):
		return out
	for f in DirAccess.get_files_at(save_dir):
		if f.get_extension() != "json":
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(save_dir + "/" + f))
		if data is Dictionary:
			out.append({"slot": f.get_basename(), "meta": data.get("meta", {}),
				"modified": FileAccess.get_modified_time(save_dir + "/" + f)})
	out.sort_custom(func(a, b): return a.modified > b.modified)
	return out


# --- overlays ----------------------------------------------------------------------------------

## Shows or hides a full-screen overlay (game/overlays/ID.tscn), drawn above the room and
## below the interface. Imported AGS GUIs become overlays.
func set_overlay_visible(id: String, value: bool) -> void:
	state.set_object(OVERLAYS, id, "visible", value)
	log_line("[overlay] %s %s" % [id, "show" if value else "hide"])
	_apply_overlays()


func _apply_overlays() -> void:
	if _overlay_layer == null:
		return
	for c in _overlay_layer.get_children():
		if not bool(state.object(OVERLAYS, str(c.name)).get("visible", false)):
			_overlay_layer.remove_child(c)
			c.queue_free()
	for id in registry.overlays:
		if bool(state.object(OVERLAYS, id).get("visible", false)) and not _overlay_layer.has_node(NodePath(id)):
			var inst: Node = load(registry.overlays[id]).instantiate()
			inst.name = id
			_overlay_layer.add_child(inst)


# --- internals ---------------------------------------------------------------------------------

func _reset_runtime() -> void:
	generation += 1
	_interaction += 1
	_approaching = false
	_busy = 0
	_cutscene_depth = 0
	skipping = false
	mode = Mode.IDLE
	speaking.clear()
	speech_pos.clear()
	selected_item = ""
	pending_choices = []
	_in_transition = false
	line_skipped.emit()
	skip_started.emit()
	choice_made.emit(-1)
	item_selected.emit("")
	cutscene_changed.emit(false)
	if _fade_rect:
		_fade_rect.modulate.a = 0.0


func _set_busy(b: bool) -> void:
	_busy = _busy + 1 if b else maxi(0, _busy - 1)
	if mode == Mode.CHOICE:
		return
	var m := Mode.BUSY if _busy > 0 else Mode.IDLE
	if m != mode:
		mode = m
		busy_changed.emit(mode != Mode.IDLE)


func log_line(text: String) -> void:
	_recent.append(text)
	if _recent.size() > 400:
		_recent = _recent.slice(200)
	transcript_line.emit(text)
	if args.has("verbose"):
		print(text)


func script_error(msg: String, file: String = "", line: int = 0) -> void:
	error_count += 1
	var where := "%s:%d: " % [file, line] if file != "" else ""
	printerr("Avventura: " + where + msg)
	log_line("[error] " + where + msg)


func _warn_once(msg: String) -> void:
	if _warned.has(msg):
		return
	_warned[msg] = true
	log_line("[warning] " + msg)


func _vec(v: Variant) -> Variant:
	if v is Vector2:
		return v
	var parts := str(v).split(",")
	if parts.size() == 2 and parts[0].strip_edges().is_valid_float() and parts[1].strip_edges().is_valid_float():
		return Vector2(parts[0].strip_edges().to_float(), parts[1].strip_edges().to_float())
	return null


# --- languages -----------------------------------------------------------------------------------

func _load_translations() -> void:
	for t in _game_translations:
		TranslationServer.remove_translation(t)
	_game_translations = AdvI18n.load_translations(game_dir)
	apply_language()


## The game's source language first, then one per translation file.
func languages() -> PackedStringArray:
	var out := PackedStringArray([str(setting("avventura/general/source_language"))])
	for t in _game_translations:
		if not t.locale in out:
			out.append(t.locale)
	return out


## The language in use: --adv-lang, else the player's choice, else avventura/gui/language,
## else the system language if the game has it, else the source language.
func language() -> String:
	var langs := languages()
	if not args.has("lang") and (args.has("test") or args.has("run") or args.has("run-file") or args.has("lint")):
		return langs[0]   # walkthroughs check the source text
	for want in [str(args.get("lang", "")), str(prefs.language), str(setting("avventura/gui/language"))]:
		if want != "" and want in langs:
			return want
	var sys := OS.get_locale_language()
	return sys if sys in langs else langs[0]


## Only the current language's translation is registered: Godot looks texts up in the fallback
## locale too, so an English translation would otherwise show through the Italian original.
func apply_language() -> void:
	var lang := language()
	for t in _game_translations:
		if t.locale == lang:
			TranslationServer.add_translation(t)
		else:
			TranslationServer.remove_translation(t)
	TranslationServer.set_locale(lang)


## Switches language (from the settings menu); the GUI relabels itself.
func set_language(code: String) -> void:
	prefs.language = code
	save_prefs()
	apply_language()
	language_changed.emit(code)


# --- preferences ---------------------------------------------------------------------------------

func _load_prefs() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") != OK:
		return
	for k in prefs:
		prefs[k] = cfg.get_value("prefs", k, prefs[k])


func save_prefs() -> void:
	var cfg := ConfigFile.new()
	for k in prefs:
		cfg.set_value("prefs", k, prefs[k])
	cfg.save("user://settings.cfg")
	_apply_prefs()


func _apply_prefs() -> void:
	for pair in [["Music", "music_volume"], ["SFX", "sfx_volume"]]:
		var i := AudioServer.get_bus_index(pair[0])
		if i != -1:
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(float(prefs[pair[1]]), 0.0001)))
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if prefs.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if (DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN) != prefs.fullscreen:
			DisplayServer.window_set_mode(want)
