extends SceneTree
## Unit tests for the AdvScript language and the pathfinder.
##   godot --headless --path . --script res://tests/unit/run_unit_tests.gd

var failures := 0
var checks := 0


class Env:
	var vars := {"coins": 3, "name": "Nina", "flag": true}

	func expr_get_var(n):
		return vars.get(n, null)

	func expr_call(n, args):
		if n == "has":
			return args[0] == "key"
		return null


func _init() -> void:
	test_expressions()
	test_parser()
	test_parser_errors()
	test_parser_say_at()
	test_parser_fade()
	test_outfit()
	test_pathfinder()
	test_trails()
	test_walk_behind()
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("FAIL: " + what)


func test_expressions() -> void:
	var env := Env.new()
	var cases := {
		"coins + 1": 4, "coins == 3 and flag": true, "not missing": true, "missing == 0": true,
		"missing == false": true, "has(key)": true, "has(rope)": false, "\"a\" + coins": "a3",
		"coins > 2 or false": true, "7 / 2": 3.5, "6 / 2": 3, "coins in [1, 2, 3]": true,
		"name == \"Nina\"": true, "true == 1": true, "coins not in [4]": true, "-coins + 10": 7,
		"(1 + 2) * 3": 9, "7 % 4": 3, "\"ab\" < \"b\"": true, "null == \"\"": true,
	}
	for src in cases:
		var r := AdvExpr.parse(src)
		if r.has("error"):
			check(false, "parse %s: %s" % [src, r.error])
			continue
		var v = AdvExpr.evaluate(r.ast, env)
		check(typeof(v) == typeof(cases[src]) and v == cases[src], "%s => %s (expected %s)" % [src, v, cases[src]])
	for bad in ["x = 1", "a +", "has(", "\"open", "a b", ""]:
		check(AdvExpr.parse(bad).has("error"), "expected an error for '%s'" % bad)
	var t := AdvExpr.parse_template("Hai {coins} monete, {name}! \\{no}")
	check(AdvExpr.render_template(t.parts, env) == "Hai 3 monete, Nina! {no}", "template rendering")


func test_parser() -> void:
	var src := """
title "Test"
player nina
start beach at dock
var coins = 0
item key "Key":
    icon = res://key.png
    color = #ffaa00
character beppe "Beppe":
    color = #ffcc00

on enter:
    if first:
        nina: Hello! # comment after text is kept
    elif coins > 2:
        nina(happy): "Rich: {coins}!" # comment after quotes is dropped
    else:
        narrator: Nothing.
    walk to 400, 300 nowait
    walk beppe to barrel
    random:
        nina: A
        nina: B
    cutscene:
        dialog beppe

on use key on door:
    nina: Open.

dialog beppe:
    option "Who?" once:
        beppe: Me.
    option lh "Lighthouse" hidden if coins > 1:
        option off lh
        back

function help(n):
    stop
"""
	var p := AdvParser.parse(src, "res://t.adv")
	check(p.errors.is_empty(), "no parse errors: %s" % str(p.errors))
	check(p.handlers.size() == 2, "two handlers")
	check(p.dialogs.has("beppe") and p.dialogs.beppe.options.size() == 2, "dialog with two options")
	check(p.functions.has("help") and p.functions.help.params == ["n"], "function with a parameter")
	var decls := {}
	for d in p.decls:
		decls[d.k + ":" + str(d.get("id", d.get("name", d.get("value", d.get("room", "")))))] = d
	check(decls.has("item:key") and decls["item:key"].props.color == "#ffaa00", "hex colors are not comments")
	var body: Array = p.handlers[0].body
	check(body[0].k == "if" and body[0].branches.size() == 3, "if/elif/else chain")
	check(body[0].branches[0].body[0].text == "Hello! # comment after text is kept", "unquoted text keeps #")
	check(body[0].branches[1].body[0].text == "Rich: {coins}!" and body[0].branches[1].body[0].mood == "happy", "quoted text, mood, comment dropped")
	check(body[1].nowait and body[1].loc.pos == Vector2(400, 300), "walk to coordinates nowait")
	check(body[2].who == "beppe" and body[2].loc.id == "barrel", "walk character to target")
	check(p.dialogs.beppe.options[1].body[0].ref == "beppe.lh", "option ref resolved inside dialog")
	check(p.handlers[1].item == "key" and p.handlers[1].target == "door", "item handler")


func test_parser_say_at() -> void:
	var p := AdvParser.parse("on enter:\n    nina@586, 60: Over here\n    nina(sad): plain\n", "res://t.adv")
	check(p.errors.is_empty(), "say@ parses: %s" % str(p.errors))
	var b: Array = p.handlers[0].body
	check(b[0].k == "say" and b[0].who == "nina" and b[0].at == Vector2(586, 60) and b[0].text == "Over here", "say at a fixed position")
	check(b[1].at == null and b[1].mood == "sad", "plain say has no position")


func test_outfit() -> void:
	var p := AdvParser.parse("on enter:\n    outfit ray tuta\n    outfit civile\n    outfit ray none\n", "res://t.adv")
	check(p.errors.is_empty(), "outfit parses: %s" % str(p.errors))
	var b: Array = p.handlers[0].body
	check(b[0].k == "outfit" and b[0].who == "ray" and b[0].name == "tuta", "outfit character name")
	check(b[1].who == "player" and b[1].name == "civile", "outfit of the player")
	check(AdvParser.parse("on enter:\n    outfit a b c\n", "res://t.adv").errors.size() == 1, "outfit with too many words")
	var st := AdvState.new()
	st.outfits = {"ray": "tuta"}
	var back := AdvState.new()
	back.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
	check(back.outfits.get("ray", "") == "tuta", "outfits are saved")
	var f := AdvParser.parse("on enter:\n    follow peter ray 60\n    follow egon ray\n    follow peter none\n    follow a\n", "res://t.adv")
	check(f.errors.size() == 1, "follow parses (one bad line): %s" % str(f.errors))
	var fb: Array = f.handlers[0].body
	check(fb[0].k == "follow" and fb[0].who == "peter" and fb[0].leader == "ray" and fb[0].dist == 60, "follow with distance")
	check(fb[1].dist == 0 and fb[2].leader == "none", "follow default distance, follow none")
	st.follows = {"peter": {"leader": "ray", "dist": 60}}
	back.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
	check(str(back.follows.get("peter", {}).get("leader", "")) == "ray", "followers are saved")


func test_parser_fade() -> void:
	var p := AdvParser.parse("on enter:\n    show alba fade 2.5\n    hide luna\n    show x in b\n", "res://t.adv")
	check(p.errors.is_empty(), "show fade parses: %s" % str(p.errors))
	var b: Array = p.handlers[0].body
	check(b[0].obj == "alba" and is_equal_approx(b[0].fade, 2.5), "show OBJ fade SECONDS")
	check(b[1].obj == "luna" and b[1].fade == 0.0, "hide without fade")
	check(b[2].obj == "x" and b[2].room == "b", "show in room still works")
	var q := AdvParser.parse("on enter:\n    place bob in molo at -60, 400 anywhere\n    place bob at porta\n", "res://t.adv")
	check(q.errors.is_empty(), "place anywhere parses: %s" % str(q.errors))
	var c: Array = q.handlers[0].body
	check(c[0].anywhere and c[0].room == "molo" and c[0].loc.pos == Vector2(-60, 400), "place ... anywhere keeps the point")
	check(not c[1].anywhere, "plain place is clamped")


func test_parser_errors() -> void:
	var bad := "on look x\n  nina: a\non use a:\n  foo bar\n  walk 1\n  if x = 1:\n    nina: b\n  else:\n    nina: c\nnina: hello\n"
	var p := AdvParser.parse(bad, "res://bad.adv")
	var lines := []
	for e in p.errors:
		lines.append(e.line)
	check(1 in lines, "missing colon reported")
	check(4 in lines, "unknown statement reported")
	check(5 in lines, "bad walk reported")
	check(6 in lines, "= in condition reported")
	check(not 8 in lines, "else after a broken if still attaches")
	check(10 in lines, "dialogue at top level reported")


func test_pathfinder() -> void:
	var pf := AdvPathfinder.new()
	var square := PackedVector2Array([Vector2(0, 0), Vector2(400, 0), Vector2(400, 400), Vector2(0, 400)])
	var hole := PackedVector2Array([Vector2(150, 100), Vector2(250, 100), Vector2(250, 400), Vector2(150, 400)])
	pf.build([square], [hole])
	var path := pf.find_path(Vector2(50, 300), Vector2(350, 300))
	check(path.size() >= 3, "path bends around the obstacle (%s)" % str(path))
	for i in range(1, path.size()):
		var mid := (path[i - 1] + path[i]) / 2.0
		check(not Geometry2D.is_point_in_polygon(mid, hole), "segment %d avoids the hole" % i)
	for p in path:
		check(p.y < 100.5 or not (p.x > 150 and p.x < 250), "path points stay out of the hole")
	# direct line when nothing is in the way
	check(pf.find_path(Vector2(50, 50), Vector2(350, 50)).size() == 2, "straight line when visible")
	# points outside are clamped inside
	var c := pf.closest_walkable(Vector2(-100, 200))
	check(pf.is_walkable(c) and c.x < 10, "closest walkable point")
	# separate areas: unreachable until joined
	var island := PackedVector2Array([Vector2(600, 0), Vector2(800, 0), Vector2(800, 200), Vector2(600, 200)])
	pf.build([square, island], [])
	check(pf.find_path(Vector2(50, 50), Vector2(700, 100)).is_empty(), "separate area is unreachable")
	var bridge := PackedVector2Array([Vector2(390, 80), Vector2(610, 80), Vector2(610, 120), Vector2(390, 120)])
	pf.build([square, island, bridge], [])
	check(not pf.find_path(Vector2(50, 300), Vector2(700, 100)).is_empty(), "bridge joins the areas")
	# U shape (concave polygon)
	var u := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 300), Vector2(300, 300), Vector2(300, 0),
		Vector2(400, 0), Vector2(400, 400), Vector2(0, 400)])
	pf.build([u], [])
	var up := pf.find_path(Vector2(50, 50), Vector2(350, 50))
	check(up.size() >= 4, "U-shaped path goes down and up (%s)" % str(up))


func test_trails() -> void:
	var pf := AdvPathfinder.new()
	# a cross, an L touching it with a vertex, and a separate dead-end trail
	pf.build_network([PackedVector2Array([Vector2(0, 100), Vector2(200, 100)]),
		PackedVector2Array([Vector2(100, 0), Vector2(100, 200)]),
		PackedVector2Array([Vector2(200, 102), Vector2(200, 300), Vector2(400, 300)]),
		PackedVector2Array([Vector2(600, 0), Vector2(600, 300)])])
	var path := pf.find_path(Vector2(100, 0), Vector2(400, 300))
	check(path.size() >= 4 and path[path.size() - 1].distance_to(Vector2(400, 300)) < 0.5,
		"trail path through the crossing and the touching vertex (%s)" % str(path))
	for p in path:
		check(p.x < 0.5 or absf(p.y - 100) < 3 or absf(p.x - 100) < 0.5 or absf(p.x - 200) < 3 or absf(p.y - 300) < 0.5,
			"trail path stays on the lines (%s)" % str(p))
	check(pf.closest_walkable(Vector2(150, 140)).distance_to(Vector2(150, 100)) < 0.5, "clicks snap to the nearest trail")
	check(pf.is_walkable(Vector2(50, 104)) and not pf.is_walkable(Vector2(50, 150)), "only near a trail is walkable")
	var stuck := pf.find_path(Vector2(0, 100), Vector2(600, 150))
	check(stuck.size() >= 2 and stuck[stuck.size() - 1].distance_to(Vector2(400, 300)) < 0.5,
		"an unreachable trail: walk to the nearest reachable point (%s)" % str(stuck))


func test_walk_behind() -> void:
	var room := Node2D.new()
	var bg := Sprite2D.new()
	bg.name = "Background"
	bg.centered = false
	var img := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	bg.texture = ImageTexture.create_from_image(img)
	room.add_child(bg)
	# polygon: moved down to its lowest point, drawn in the same place, uv = background pixels
	var wb := AdvWalkBehind.new()
	wb.polygon = PackedVector2Array([Vector2(10, 4), Vector2(30, 4), Vector2(30, 20), Vector2(10, 20)])
	room.add_child(wb)
	# mask: its opaque pixels, sorted at the given baseline
	var mimg := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	mimg.fill_rect(Rect2i(40, 2, 4, 10), Color.WHITE)
	var wm := AdvWalkBehind.new()
	wm.mask = ImageTexture.create_from_image(mimg)
	wm.baseline = 25.0
	room.add_child(wm)
	get_root().add_child(room)
	wb.build()   # the tree isn't running yet: _ready comes later (and then does nothing)
	wm.build()
	check(is_equal_approx(wb.position.y, 20.0), "walk-behind sorts at its lowest point (%s)" % wb.position)
	check(wb.polygon[0] + wb.position == Vector2(10, 4), "walk-behind is drawn where it was")
	check(wb.uv.size() == 4 and wb.uv[0] == Vector2(10, 4), "walk-behind uv = background pixels")
	check(wb.texture == bg.texture and wb.color == Color.WHITE, "walk-behind shows the background")
	check(is_equal_approx(wm.position.y, 25.0), "mask walk-behind sorts at its baseline")
	var cut := wm.texture.get_image()
	check(cut.get_pixel(41, 5).a > 0.9 and cut.get_pixel(41, 5).r > 0.9, "mask keeps the background under it")
	check(cut.get_pixel(20, 5).a < 0.1, "mask drops the rest of the background")
	check(wm.polygon[0] + wm.position == Vector2(40, 2), "mask walk-behind covers the mask's used rect")
	room.queue_free()
