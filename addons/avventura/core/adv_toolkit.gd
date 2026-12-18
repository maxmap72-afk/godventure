class_name AdvToolkit
extends Node
## The scene toolkit: functions the game's scripts call with `call NAME(...)`, besides AdvScript's own
## statements. Made with two games (Ritorno al Futuro and I Predatori dell'Arca Perduta), kept general:
## cutscene moves, close-ups and cards, sounds and music with their timing, effects drawn by code,
## commands to click in time, minigames and the travel map. The names are Italian, like the games'.
##
## A game's game.gd that `extends AdvToolkit` has them all and adds its own; a game with no game.gd
## gets them as they are; a game.gd that extends Node keeps its own functions, and the toolkit answers
## for the names it lacks. Paths: GAME is the game folder (avventura/general/game_dir); `tex` arguments
## are paths in it. Everything here is silent, or at its end at once, in fast mode (the tests) and while
## a cutscene is skipped, so a skipped scene ends where it would have ended.


## The look of the cards (`didascalia`) and the buttons (`al_volo`, `bottoni`): set them in the game's
## game.gd (`_init`). The font is GAME/gui/font.ttf when there is one.
var colore_didascalia := Color(1.0, 0.84, 0.12)
var colore_didascalia_bordo := Color(0.16, 0.09, 0.02)
var colore_bottone := Color(0.42, 0.24, 0.09)
var colore_bottone_bordo := Color(0.95, 0.81, 0.53)
var colore_barra := Color(1.0, 0.82, 0.3)
var dimensione_didascalia := 74
var dimensione_bottoni := 46


func _ready() -> void:
	var adv = get_node("/root/Adv")
	adv.skip_started.connect(_sfuma_suoni_scena)
	adv.game_ended.connect(silenzio.bind(2.0))


func _process(_delta: float) -> void:
	_carichi_in_spalla()
	_guarda()


## The game folder (res://game, or the project's avventura/general/game_dir).
func _dir() -> String:
	return str(get_node("/root/Adv").game_dir)


## The game's font (GAME/gui/font.ttf), else the theme's.
func _font() -> Font:
	var p := _dir() + "/gui/font.ttf"
	if ResourceLoader.exists(p):
		return load(p)
	return ThemeDB.fallback_font


## The size of the screen, in the project's pixels (the layers over the room are drawn in them).
func _schermo() -> Vector2:
	return get_viewport().get_visible_rect().size


## A card came up (`didascalia`): a game.gd can take away something of its own here (a black screen of
## its start).
func _didascalia_su() -> void:
	pass


# --- Waiting -----------------------------------------------------------------------------------------


## Waits for a tween; if the player skips the cutscene meanwhile, the tween jumps to its end.
func _attendi(t: Tween) -> void:
	var adv = get_node("/root/Adv")
	while t.is_valid() and t.is_running():
		if adv.skipping:
			t.custom_step(3600.0)
			return
		await get_tree().process_frame



# --- black screen, cards, close-ups ------------------------------------------------------------------


## A black screen under the interface (the engine's `fade out` covers the speech as well): what is
## written while it is down shows on the black. On (`acceso`) it fades in over `secs`; off it fades out
## and goes. It belongs to the room, so a room change takes it away.
func buio(acceso: bool, secs: float = 1.0) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null:
		return
	var layer: CanvasLayer = adv.room.get_node_or_null("Buio")
	if acceso and layer == null:
		layer = CanvasLayer.new()
		layer.name = "Buio"
		layer.layer = 6   # over the room and the overlays (5), under the interface (10)
		var nero := ColorRect.new()
		nero.name = "Nero"
		nero.color = Color.BLACK
		nero.set_anchors_preset(Control.PRESET_FULL_RECT)
		nero.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nero.modulate.a = 0.0
		layer.add_child(nero)
		adv.room.add_child(layer)
	if layer == null:
		return
	var rect: ColorRect = layer.get_node("Nero")
	var target := 1.0 if acceso else 0.0
	if adv.fast or adv.skipping or secs <= 0.0:
		rect.modulate.a = target
	else:
		var t := create_tween()
		t.tween_property(rect, "modulate:a", target, secs)
		await t.finished
	if not acceso:
		layer.queue_free()


## A card: a black screen with a line in yellow in the middle (a place and a date, "Perù, 1936") coming
## in, then the black fades away on the scene. With `sfondo` (a picture GAME/gui/didascalie/NAME.png,
## the screen's size) the picture comes in from the black first, the line over it, and the whole
## card then dissolves on the scene. Over the interface, so nothing else shows; it goes by itself, so it
## never stays up (a save loaded where it was put up), and `didascalia_attesa` waits for it. Its text
## goes through tr(): write it once more as tr("...") in the game's game.gd, so `adv.py i18n` collects it.
## Its look: `colore_didascalia`, `colore_didascalia_bordo`, `dimensione_didascalia`, the game's font.
func didascalia(testo: String, tieni: float = 2.4, secs: float = 1.6, sfondo: String = "") -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var layer := CanvasLayer.new()
	layer.name = "Didascalia"
	layer.layer = 11   # over the interface (10), under the engine's fade (100)
	var nero := ColorRect.new()
	nero.color = Color.BLACK
	nero.set_anchors_preset(Control.PRESET_FULL_RECT)
	nero.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(nero)
	var quadro: TextureRect = null
	if sfondo != "":
		quadro = TextureRect.new()
		quadro.texture = load(_dir() + "/gui/didascalie/%s.png" % sfondo)
		quadro.set_anchors_preset(Control.PRESET_FULL_RECT)
		quadro.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		quadro.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		quadro.mouse_filter = Control.MOUSE_FILTER_IGNORE
		quadro.modulate.a = 0.0
		nero.add_child(quadro)
	var scritta := Label.new()
	scritta.text = tr(testo)
	scritta.set_anchors_preset(Control.PRESET_FULL_RECT)
	scritta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	scritta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var stile := LabelSettings.new()
	stile.font = _font()
	stile.font_size = dimensione_didascalia
	stile.font_color = colore_didascalia
	if quadro != null:   # on the picture: a dark rim and a shadow, so the line reads on the sky
		stile.outline_size = 12
		stile.outline_color = colore_didascalia_bordo
		stile.shadow_size = 0
		stile.shadow_color = Color(0, 0, 0, 0.6)
		stile.shadow_offset = Vector2(4, 4)
	scritta.label_settings = stile
	scritta.modulate.a = 0.0
	nero.add_child(scritta)
	adv.room.add_child(layer)
	_didascalia_su()
	var t := nero.create_tween()
	if quadro != null:
		t.tween_property(quadro, "modulate:a", 1.0, 1.5)
	t.tween_property(scritta, "modulate:a", 1.0, 0.9)
	t.tween_interval(tieni)
	t.tween_property(nero, "modulate:a", 0.0, secs)
	t.tween_callback(layer.queue_free)


## Waits until the card is gone (skipping the cutscene takes it away at once).
func didascalia_attesa() -> void:
	var adv = get_node("/root/Adv")
	while adv.room != null:
		var layer = adv.room.get_node_or_null("Didascalia")
		if layer == null or layer.is_queued_for_deletion():
			return
		if adv.skipping:
			layer.queue_free()
			return
		await get_tree().process_frame


## A close-up: the painting GAME/primi_piani/NAME.png (the room's size, black under it where the
## interface is; or the whole screen's) fades in over the room in `secs`, or over the close-up already
## shown, which then goes. It is under the interface (layer 6), so the speech stays readable; a game's
## interface can read the layer's meta "schermo" (true for a painting as tall as the screen) to put the
## lines over its bottom. With `attendi` false the script goes on while it fades (a line said meanwhile). It belongs to
## the room, like `buio`: `primo_piano_fine` takes it away. A painting not made yet is no close-up: the
## scene stays in the room.
func primo_piano(nome: String, secs: float = 0.8, attendi: bool = true) -> void:
	var adv = get_node("/root/Adv")
	var quadro_path := _dir() + "/primi_piani/%s.png" % nome
	if adv.room == null or not ResourceLoader.exists(quadro_path):
		return
	var layer: CanvasLayer = adv.room.get_node_or_null("PrimoPiano")
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "PrimoPiano"
		layer.layer = 6   # over the room and the overlays (5), under the interface and the speech (10)
		adv.room.add_child(layer)
	var prima: Array = layer.get_children()
	var quadro := Control.new()
	quadro.name = "Quadro"
	quadro.set_anchors_preset(Control.PRESET_FULL_RECT)
	quadro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nero := ColorRect.new()
	nero.color = Color.BLACK
	nero.set_anchors_preset(Control.PRESET_FULL_RECT)
	nero.mouse_filter = Control.MOUSE_FILTER_IGNORE
	quadro.add_child(nero)
	var quadro_tex := TextureRect.new()
	quadro_tex.texture = load(quadro_path)
	quadro_tex.position = Vector2.ZERO
	quadro_tex.size = quadro_tex.texture.get_size()   # 1280x530 the room's size, 1280x720 the whole screen
	quadro_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	quadro.add_child(quadro_tex)
	layer.add_child(quadro)
	layer.set_meta("schermo", quadro_tex.size.y >= _schermo().y)   # the lines go over its bottom, not under it
	var via := func() -> void:
		for q in prima:
			if is_instance_valid(q):
				q.queue_free()
	if adv.fast or adv.skipping or secs <= 0.0:
		via.call()
		return
	quadro.modulate.a = 0.0
	var t := quadro.create_tween()
	t.tween_property(quadro, "modulate:a", 1.0, secs)
	t.tween_callback(via)
	quadro.set_meta("tween", t)
	if attendi:
		await _attendi(t)


## The end of a close-up: it fades out over `secs`, and the room is back.
func primo_piano_fine(secs: float = 0.8) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or not adv.room.has_node("PrimoPiano"):
		return
	var layer: CanvasLayer = adv.room.get_node("PrimoPiano")
	layer.name = "PrimoPianoFinito"   # its lines are over; a new close-up may start while it fades
	for q in layer.get_children():
		if q.has_meta("tween"):   # a fade that did not wait (the player was quicker)
			var prima = q.get_meta("tween")
			if prima is Tween and prima.is_valid():
				prima.kill()
	if not (adv.fast or adv.skipping or secs <= 0.0):
		var t := create_tween().set_parallel(true)
		for q in layer.get_children():
			t.tween_property(q, "modulate:a", 0.0, secs)
		await _attendi(t)
	layer.queue_free()


## A cutaway while a piece of music goes on: the close-up NAME crossfades in over `dissolvenza`, stays,
## and crossfades back to the room, all in `secs`; one not painted yet leaves the room on screen for the
## same time, so the scene keeps the music's time either way.
func stacco(nome: String, secs: float, dissolvenza: float = 0.5) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	if not ResourceLoader.exists(_dir() + "/primi_piani/%s.png" % nome):
		await adv.wait(secs)
		return
	await primo_piano(nome, dissolvenza)
	await adv.wait(maxf(secs - 2.0 * dissolvenza, 0.0))
	await primo_piano_fine(dissolvenza)



# --- sounds and music --------------------------------------------------------------------------------


## A sound effect of the game (GAME/audio/NAME.ogg, or any format `sound` plays), played in the room,
## so that leaving the room fades it out. Unlike AdvScript's `sound` it is silent in fast mode and while
## a cutscene is skipped (skipping runs the rest of the scene at once: its sounds would all come
## together), and a skip fades out the ones already playing. `volume_db` makes it softer or louder;
## `dopo` starts it that many seconds later without making the script wait; `giro` plays it round and
## round until `suono_fine`.
func suono(nome: String, volume_db: float = 0.0, dopo: float = 0.0, giro: bool = false) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var stream: AudioStream = adv._audio(nome)
	if stream == null:
		push_warning("sound '%s' not found in %s/audio" % [nome, adv.game_dir])
		return
	if giro and "loop" in stream:
		stream.set("loop", true)
	if dopo > 0.0:
		# no await here: the script calling it goes on at once
		var stanza: Node = adv.room
		get_tree().create_timer(dopo).timeout.connect(func() -> void:
			if is_instance_valid(stanza) and adv.room == stanza and not adv.skipping:
				_suona(nome, stream, volume_db))
		return
	_suona(nome, stream, volume_db)


func _suona(nome: String, stream: AudioStream, volume_db: float) -> void:
	var adv = get_node("/root/Adv")
	adv.log_line("[sound] " + nome)
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = "SFX"
	p.volume_db = volume_db
	p.set_meta("nome", nome)
	p.add_to_group("suoni_scena")
	adv.room.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## Music that does not go round from its start: `music NAME` loops the whole file, these play their
## opening once and then go round from here (seconds into the file); set them in the game's game.gd.
## "NAME": seconds
var giri := {}


## The music NAME, crossfaded like `music NAME` (and like it going on from room to room), but going
## round from its point in `giri`, or, `una_volta`, not at all: played whole, once. When a music played
## once is over, the game variable named like it, if there is one, goes back to false: the rooms that
## start it again for a loaded game (`if tema_x:` in their `on setup`) then leave it over (never in
## fast mode, so the chapter starts never depend on the time a test took). `entra`: the seconds of the
## crossfade, else the project's own.
func musica(nome: String, una_volta: bool = false, entra: float = -1.0) -> void:
	var adv = get_node("/root/Adv")
	var stream: AudioStream = adv._audio(nome)
	if stream != null and "loop_offset" in stream:
		stream.set("loop_offset", float(giri.get(nome, 0.0)))
	adv.play_music(nome, entra)
	# play_music sets the stream looping: the same resource (load()'s cache), set back
	if una_volta and stream != null and "loop" in stream:
		stream.set("loop", false)
	# in fast mode (the tests) never: the chapter starts they write must not depend on the time taken
	var p = adv._music
	if una_volta and not adv.fast and adv.get_var(nome) != null and adv._music_name == nome and p != null \
			and is_instance_valid(p) and not p.has_meta("finita"):
		p.set_meta("finita", true)
		p.finished.connect(_musica_finita.bind(p, nome), CONNECT_ONE_SHOT)


## The music NAME stopped (faded out) if it is the one playing: a room's music that stays in it (a
## bar's, stopped in the street). Any other music goes on.
func musica_via(nome: String) -> void:
	var adv = get_node("/root/Adv")
	if adv._music_name == nome:
		adv.stop_music()


## The music NAME as `musica` starts it, but after the music playing now when that one is played once:
## it waits for its end, and starts nothing if in between another music takes its place or the music
## stops (`music stop`). With no music playing, the same one or one going round, it is `musica`.
func musica_dopo(nome: String, una_volta: bool = false) -> void:
	var adv = get_node("/root/Adv")
	var ora = adv._music
	if not adv.fast and adv._music_name != nome and ora != null and is_instance_valid(ora) and ora.playing \
			and ora.stream != null and "loop" in ora.stream and not ora.stream.get("loop"):
		if not ora.has_meta("poi"):
			ora.set_meta("poi", nome)
			ora.finished.connect(_musica_poi.bind(ora, nome, una_volta), CONNECT_ONE_SHOT)
		return
	musica(nome, una_volta)


## A music played once is over (`musica`): its variable back to false, if it was still the music.
func _musica_finita(p, nome: String) -> void:
	var adv = get_node("/root/Adv")
	if adv._music == p:
		adv.set_var(nome, false)


## The music before is over (`musica_dopo`): the next one, if nothing has taken its place.
func _musica_poi(ora, nome: String, una_volta: bool) -> void:
	var adv = get_node("/root/Adv")
	if adv._music == ora:
		musica(nome, una_volta)


## A music cue played once in place of the music that is on, which comes back after it, going on from
## where it was (a short theme every time a photo is shown close up); where no
## music was playing, silence after it.
func musica_intermezzo(nome: String) -> void:
	var adv = get_node("/root/Adv")
	var prima := ""
	if adv._music != null and is_instance_valid(adv._music) and adv._music.playing:
		prima = str(adv._music_name)
	musica(nome, true, 0.5)
	if prima != "" and prima != nome:
		musica_dopo(prima)


## Where the music playing is, in seconds of its file; -1 with none.
func _posizione_musica() -> float:
	var adv = get_node("/root/Adv")
	var p = adv._music
	if p == null or not is_instance_valid(p) or not p.playing:
		return -1.0
	return p.get_playback_position() + AudioServer.get_time_since_last_mix()


## Waits until the music playing reaches `secondi` (a flash on its hit): at once in fast mode, while
## skipping, with no music playing or once past it.
func musica_a(secondi: float) -> void:
	var adv = get_node("/root/Adv")
	while not adv.fast and not adv.skipping:
		var ora := _posizione_musica()
		if ora < 0.0 or ora >= secondi:
			return
		await get_tree().process_frame


## Waits for the end of the music played once that is on (a black screen holding until the ending's
## music is over, then the credits). With `poi`, that music starts (once) `anticipo` seconds before the
## end, the two cross-faded over them, so that nothing is silent between them. At once in fast mode,
## with no music playing or with one going round; skipping the cutscene ends it.
func fine_musica(poi: String = "", anticipo: float = 0.0) -> void:
	var adv = get_node("/root/Adv")
	var p = adv._music
	if adv.fast or p == null or not is_instance_valid(p) or not p.playing or p.stream == null \
			or not ("loop" in p.stream) or p.stream.get("loop"):
		return
	var fine: float = p.stream.get_length() - anticipo
	while not adv.skipping and is_instance_valid(p) and p.playing and adv._music == p:
		if poi != "" and _posizione_musica() >= fine:
			musica(poi, true, anticipo)
			return
		await get_tree().process_frame


## Fades out a sound of `suono` still playing.
func suono_fine(nome: String, secs: float = 0.3) -> void:
	for p in get_tree().get_nodes_in_group("suoni_scena"):
		if p is AudioStreamPlayer and str(p.get_meta("nome", "")) == nome:
			_sfuma(p, secs)


## Waits until the sound `nome` of `suono` reaches `secondi` of its own time, or with no `secondi` until
## it is over (a scene that moves on a track's sections). At once in fast mode, while skipping, or when
## that sound is not playing.
func suono_a(nome: String, secondi: float = -1.0) -> void:
	var adv = get_node("/root/Adv")
	while not adv.fast and not adv.skipping:
		var p: AudioStreamPlayer = null
		for n in get_tree().get_nodes_in_group("suoni_scena"):
			if n is AudioStreamPlayer and n.playing and str(n.get_meta("nome", "")) == nome:
				p = n
		if p == null:
			return
		if secondi >= 0.0 and p.get_playback_position() + AudioServer.get_time_since_last_mix() >= secondi:
			return
		await get_tree().process_frame


## The room's ambience: a loop of GAME/audio/NAME.ogg that comes in softly and goes on until the room
## is left (the engine fades out whatever plays in a room). Called from the room's `on setup`, so that a
## game loaded there has it too: called again with the same name it changes nothing; another name
## crossfades, "" fades it out. Silent in fast mode (the tests).
func ambiente(nome: String, volume_db: float = 0.0, secs: float = 1.5) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast:
		return
	var vecchio: AudioStreamPlayer = adv.room.get_node_or_null("Ambiente")
	if vecchio and str(vecchio.get_meta("nome", "")) == nome:
		return
	if vecchio:
		vecchio.name = "AmbienteFinito"
		_sfuma(vecchio, secs)
	if nome == "":
		return
	var stream: AudioStream = adv._audio(nome)
	if stream == null:
		push_warning("ambience '%s' not found in %s/audio" % [nome, adv.game_dir])
		return
	if "loop" in stream:
		stream.set("loop", true)
	var p := AudioStreamPlayer.new()
	p.name = "Ambiente"
	p.stream = stream
	p.bus = "SFX"
	p.set_meta("nome", nome)
	p.volume_db = -60.0
	adv.room.add_child(p)
	# from a different point every time, so the loop never starts the same way
	p.play(randf() * maxf(stream.get_length() - 1.0, 0.0))
	var t := p.create_tween()
	t.tween_property(p, "volume_db", volume_db, secs).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# leaving the room in the meantime, the engine's fade-out takes over
	p.tree_exiting.connect(t.kill, CONNECT_ONE_SHOT)


## The room's ambience, as `ambiente` plays it, only where no music plays: with no music it starts at
## once; under a music played once (`musica(NAME, true)`) it waits for its end, and for the end of the
## one that may follow it (`musica_dopo`), and starts if the player is still in the room; under a music
## going round it stays off.
func ambiente_senza_musica(nome: String, volume_db: float = 0.0) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast:
		return
	var p = adv._music
	if p == null or not is_instance_valid(p) or not p.playing:
		ambiente(nome, volume_db)
		return
	var chiave := "ambiente_" + str(adv.state.room)
	if p.stream == null or not ("loop" in p.stream) or p.stream.get("loop") or p.has_meta(chiave):
		return
	p.set_meta(chiave, true)
	p.finished.connect(_ambiente_poi.bind(nome, volume_db, str(adv.state.room)), CONNECT_ONE_SHOT)


## The music played once is over (`ambiente_senza_musica`): a frame later, once whatever follows it has
## started (`musica_dopo` waits for the same end), the ambience, if the player is still in that room.
func _ambiente_poi(nome: String, volume_db: float, stanza: String) -> void:
	await get_tree().process_frame
	var adv = get_node("/root/Adv")
	if adv.room != null and is_instance_valid(adv.room) and str(adv.state.room) == stanza:
		ambiente_senza_musica(nome, volume_db)


## Thunder on the room's lightning (an AnimatedSprite2D loop of flashes, `nodo`): when it shows the frame
## `fotogramma`, now and then (`quanti`, the share of flashes), a clap of thunder a moment later, from
## further or nearer each time: the sound `nome` of GAME/audio.
func tuoni(nodo: String, fotogramma: int, quanti: float = 0.4, volume_db: float = -6.0, nome: String = "tuono") -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast:
		return
	var lampi := adv.room.find_child(nodo, true, false) as AnimatedSprite2D
	if lampi == null or lampi.has_meta("tuoni"):
		return
	lampi.set_meta("tuoni", true)
	lampi.frame_changed.connect(func() -> void:
		if lampi.frame == fotogramma and randf() < quanti and not adv.in_cutscene():
			suono(nome, volume_db - randf() * 6.0, randf_range(0.3, 1.4)))


## A sound ringing round and round in the room until `squilla_fine(nome)` (a phone until it is answered,
## an alarm). Not a sound of the scene: skipping the scene that starts it neither stops it nor keeps it
## from starting; leaving the room fades it out, and the room's `on setup` starts it again while it
## should still ring. A second call while it rings changes nothing. Silent in fast mode.
func squilla(nome: String, volume_db: float = 0.0) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.room.has_node("Squilla_" + nome):
		return
	var segno := Node.new()
	segno.name = "Squilla_" + nome
	adv.room.add_child(segno)
	var stream: AudioStream = adv._audio(nome)
	if adv.fast or stream == null:
		return
	if "loop" in stream:
		stream.set("loop", true)
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = "SFX"
	p.volume_db = volume_db
	segno.add_child(p)
	p.play()


func squilla_fine(nome: String) -> void:
	var adv = get_node("/root/Adv")
	if adv.room and adv.room.has_node("Squilla_" + nome):
		var n: Node = adv.room.get_node("Squilla_" + nome)
		n.name = "SquillaFinita"
		n.queue_free()


## A sound going round in the room until `continuo_fine` (an engine idling while it waits): unlike
## `suono(..., giro)`, skipping a cutscene neither silences nor stops it, and calling it again while it
## plays changes nothing, so the room's `on setup` starts it again for a loaded game. It comes in over
## `entra` seconds. Silent in fast mode.
func continuo(nome: String, volume_db: float = 0.0, entra: float = 0.0) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.room.has_node("Continuo_" + nome):
		return
	var stream: AudioStream = adv._audio(nome)
	if stream == null:
		push_warning("sound '%s' not found in %s/audio" % [nome, adv.game_dir])
		return
	if "loop" in stream:
		stream.set("loop", true)
	var p := AudioStreamPlayer.new()
	p.name = "Continuo_" + nome
	p.stream = stream
	p.bus = "SFX"
	adv.room.add_child(p)
	if entra > 0.0 and not adv.skipping:
		p.volume_db = volume_db - 40.0
		p.create_tween().tween_property(p, "volume_db", volume_db, entra)
	else:
		p.volume_db = volume_db
	p.play()


## The end of a `continuo`, fading out over `secs`.
func continuo_fine(nome: String, secs: float = 0.4) -> void:
	var adv = get_node("/root/Adv")
	if adv.room and adv.room.has_node("Continuo_" + nome):
		var p: Node = adv.room.get_node("Continuo_" + nome)
		p.name = "ContinuoFinito"
		_sfuma(p, 0.0 if adv.skipping else secs)


## A character's own sound instead of a written line (an animal's cry): its talking animation while the
## sound plays, from `anim_da` seconds into it, then still again; the script waits for it as for a line.
func verso(chi: String, nome: String, volume_db: float = 0.0, anim_da: float = 0.0) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var stream: AudioStream = adv._audio(nome)
	var durata: float = stream.get_length() if stream else 0.6
	var ch = adv.get_character(chi)
	suono(nome, volume_db)
	if anim_da > 0.0:
		await get_tree().create_timer(anim_da).timeout
	if is_instance_valid(ch):
		ch.play_anim("talk", false)
	await get_tree().create_timer(maxf(durata - anim_da, 0.2)).timeout
	if is_instance_valid(ch):
		ch.play_anim("idle", false)


## Every sound of the room fades out (the game is over: the credits; the title screen, under its music,
## while the room is still loaded behind it).
func silenzio(secs: float = 1.5) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null:
		return
	for p in adv.room.find_children("*", "AudioStreamPlayer", true, false):
		_sfuma(p, secs)


## Fades the player `p` (an AudioStreamPlayer) out and frees it.
func _sfuma(p, secs: float) -> void:
	if p.has_meta("sfuma"):
		return
	p.set_meta("sfuma", true)
	if p.is_in_group("suoni_scena"):
		p.remove_from_group("suoni_scena")
	if not p.playing or secs <= 0.0:
		p.queue_free()
		return
	var t: Tween = p.create_tween()
	t.tween_property(p, "volume_db", minf(float(p.volume_db), 0.0) - 50.0, secs)
	t.tween_callback(p.queue_free)


## Skipping a cutscene: its sounds still playing fade out quickly.
func _sfuma_suoni_scena() -> void:
	for p in get_tree().get_nodes_in_group("suoni_scena"):
		if p is AudioStreamPlayer:
			_sfuma(p, 0.3)



# --- characters and objects moving -------------------------------------------------------------------


## A character carried along, not walking (on a board, in a cart, thrown): the gesture `anim`, looped
## ("fall" stays on its last frame), from where he is to (x, y), off screen too, in `secs`, facing the way
## he goes; with `attendi` false the script goes on.
func scivola(chi: String, x: float, y: float, secs: float, anim: String = "skate", attendi: bool = true) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null:
		return
	var goal := Vector2(x, y)
	if ch.has_meta("scivola_tween"):   # a slide that did not wait: it stops where it is
		var prima = ch.get_meta("scivola_tween")
		if prima is Tween and prima.is_valid():
			prima.kill()
		ch.remove_meta("scivola_tween")
	var da: Vector2 = ch.room_position()
	if absf(goal.x - da.x) > 1.0:
		ch.face_dir("right" if goal.x > da.x else "left")
	if adv.fast or adv.skipping or secs <= 0.0:
		ch.set_room_position(goal)
		return
	ch.play_anim(anim, false, true)
	var t: Tween = ch.create_tween()
	if anim == "fall":
		t.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_method(ch.set_room_position, da, goal, secs)
	if anim == "run":   # arrived, it stands (also when the script did not wait: it does not run on the spot)
		t.tween_callback(func() -> void:
			if is_instance_valid(ch) and ch._custom_anim == "run":
				ch.play_anim("idle"))
	ch.set_meta("scivola_tween", t)
	if attendi:
		await _attendi(t)


## `chi` runs to (x, y) of the room playing his "run" animation, at `vel` pixels a second from
## wherever he is (`scivola` with the time worked out): for running away, off screen.
func corri(chi: String, x: float, y: float, vel: float = 420.0, attendi: bool = true) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null:
		return
	var secs: float = ch.room_position().distance_to(Vector2(x, y)) / maxf(vel, 1.0)
	await scivola(chi, x, y, secs, "run", attendi)


## `chi` runs off screen on his side of the player (left if he stands left of him, otherwise
## right), keeping his height on the floor: `corri` to x -160 or the room's width + 160.
func scappa(chi: String, vel: float = 420.0, attendi: bool = true) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var pc = adv.get_character(adv.state.player)
	if ch == null or adv.room == null:
		return
	var da: Vector2 = ch.room_position()
	var x := -160.0
	if pc == null or da.x >= pc.room_position().x:
		x = adv.room.get_size().x + 160.0
	await corri(chi, x, da.y, vel, attendi)


## `chi` jumps to (x, y) of the room with the jump frames, along an arc `alto` pixels high.
func salta(chi: String, x: float, y: float, secs: float = 0.8, alto: float = 90.0) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null:
		return
	var p0: Vector2 = ch.room_position()
	var p1 := Vector2(x, y)
	if absf(p1.x - p0.x) > 1.0:
		ch.face_dir("right" if p1.x > p0.x else "left")
	if adv.fast or adv.skipping or secs <= 0.0:
		ch.set_room_position(p1)
		return
	ch.play_anim("jump", false)
	# the crouch first, in place; then the flight
	await get_tree().create_timer(0.18).timeout
	var arco := func(f: float) -> void:
		ch.set_room_position(p0.lerp(p1, f) + Vector2(0, -alto * 4.0 * f * (1.0 - f)))
	var t := create_tween()
	t.tween_method(arco, 0.0, 1.0, secs)
	await _attendi(t)
	await get_tree().create_timer(0.2).timeout
	ch.play_anim("idle")


## A character thrown back: its fall played where it stands while it slides to the room's marker
## `dove`; it stays down, on the fall's last frame, until an `anim` gets it up. (When the author paints a
## thrown-back figure, the animation `sbalzo`, it is played instead.) Skipped or in fast mode it only
## lands there.
func sbalzo(chi: String, dove: String, secs: float = 0.8) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var marker: Node2D = null
	if adv.room:
		marker = adv.room.find_child(dove, true, false) as Node2D
	if ch == null or marker == null:
		return
	var goal: Vector2 = adv.room.to_local(marker.global_position)
	if adv.fast or adv.skipping:
		ch.set_room_position(goal)
		return
	ch.play_anim("sbalzo" if ch.has_anim("sbalzo") else "fall", false, true)
	var t := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_method(ch.set_room_position, ch.room_position(), goal, secs)
	await t.finished


## A fall from above: the fall played while the character drops to the room's marker `dove`, faster and
## faster; it stays down, on the fall's last frame, until an `anim` gets it up.
func caduta(chi: String, dove: String, secs: float = 0.6) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var marker: Node2D = null
	if adv.room:
		marker = adv.room.find_child(dove, true, false) as Node2D
	if ch == null or marker == null:
		return
	var goal: Vector2 = adv.room.to_local(marker.global_position)
	if adv.fast or adv.skipping:
		ch.set_room_position(goal)
		return
	ch.play_anim("fall", false, true)
	var t: Tween = ch.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_method(ch.set_room_position, ch.room_position(), goal, secs)
	await _attendi(t)


## Someone knocked back: `chi` slides `quanto` pixels away from `da`, as he is, in `secs` (and `dy`
## pixels up or down the floor).
func rinculo(chi: String, da: String, quanto: float, secs: float = 0.25, dy: float = 0.0) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var att = adv.get_character(da)
	if ch == null:
		return
	var verso := 1.0
	if att and att.room_position().x > ch.room_position().x:
		verso = -1.0
	var goal: Vector2 = ch.room_position() + Vector2(verso * quanto, dy)
	if adv.fast or adv.skipping or secs <= 0.0:
		ch.set_room_position(goal)
		return
	var t: Tween = ch.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_method(ch.set_room_position, ch.room_position(), goal, secs)
	await _attendi(t)


## One character walks up to another until their figures touch: the opaque pixels of the two frames on
## screen, facing each other, with `gap` pixels left between them (0: touching; negative: overlapping).
func accosta(chi: String, a: String, gap: float = 0.0) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var other = adv.get_character(a)
	if adv.room == null or ch == null or other == null:
		return
	var p: Vector2 = ch.room_position()
	var verso := 1.0 if other.room_position().x > p.x else -1.0
	ch.face_dir("right" if verso > 0.0 else "left")
	other.face_dir("left" if verso > 0.0 else "right")
	var e1 := _bordi(ch)
	var e2 := _bordi(other)
	var dx := (e2.x - e1.y - gap) if verso > 0.0 else -(e1.x - e2.y - gap)
	if absf(dx) < 1.0:
		return
	var goal := p + Vector2(dx, 0.0)
	if adv.fast or adv.skipping:
		ch.set_room_position(goal)
		return
	var passo: float = maxf(ch.walk_speed * adv.room.scale_at(p.y), 60.0)
	ch.play_anim("walk", false, true)
	var t: Tween = ch.create_tween()
	t.tween_method(ch.set_room_position, p, goal, clampf(absf(dx) / passo, 0.15, 1.5))
	await _attendi(t)
	ch.play_anim("idle")


## A kiss: `chi` walks up to `a`, the two facing each other, just as far as the last frame of her gesture
## `anim` needs (bent forward, the lips pursed: the author's frames) for her lips to touch his face at
## their height; then she leans in and stays on that frame (`anim CHI ..._fine` straightens her up), and
## a heart, the author's (GAME/characters/CHI/cuore.png), floats up from the kiss.
func bacia(chi: String, a: String, anim: String = "bacio") -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var other = adv.get_character(a)
	if adv.room == null or ch == null or other == null:
		return
	var p: Vector2 = ch.room_position()
	var verso := 1.0 if other.room_position().x > p.x else -1.0
	ch.face_dir("right" if verso > 0.0 else "left")
	other.face_dir("left" if verso > 0.0 else "right")
	var s := ch.get_node_or_null("Sprite") as AnimatedSprite2D
	var nome := anim + "_side"
	if s == null or s.sprite_frames == null or not s.sprite_frames.has_animation(nome):
		await accosta(chi, a)
		return
	await get_tree().process_frame   # the two turned: their sprites show it
	# her lips: the tip of the top 40% of the drawing (the head) towards him, in the kiss frame
	var punti := _punti_opachi(s, s.sprite_frames.get_frame_texture(nome, s.sprite_frames.get_frame_count(nome) - 1))
	var labbra := Vector2.ZERO
	var dx := 0.0
	if not punti.is_empty():
		var alto := INF
		var basso := -INF
		for q in punti:
			alto = minf(alto, q.y)
			basso = maxf(basso, q.y)
		var testa := alto + (basso - alto) * 0.4
		labbra = Vector2(-INF if verso > 0.0 else INF, 0.0)
		for q in punti:
			if q.y <= testa and (q.x - labbra.x) * verso > 0.0:
				labbra = q
		# his face: the nearest pixel to her at the height of her lips
		var sua := other.get_node_or_null("Sprite") as AnimatedSprite2D
		if sua and sua.sprite_frames:
			var viso := INF if verso > 0.0 else -INF
			for q in _punti_opachi(sua, sua.sprite_frames.get_frame_texture(sua.animation, sua.frame)):
				if absf(q.y - labbra.y) <= 6.0 and (viso - q.x) * verso > 0.0:
					viso = q.x
			if is_finite(viso) and is_finite(labbra.x):
				dx = viso - labbra.x
	var goal := p + Vector2(dx, 0.0)
	if adv.fast or adv.skipping:
		ch.set_room_position(goal)
		ch.play_anim(anim, false, true)
		return
	if absf(dx) >= 1.0:
		var passo: float = maxf(ch.walk_speed * adv.room.scale_at(p.y), 60.0)
		ch.play_anim("walk", false, true)
		var t: Tween = ch.create_tween()
		t.tween_method(ch.set_room_position, p, goal, clampf(absf(dx) / passo, 0.15, 1.5))
		await _attendi(t)
		ch.play_anim("idle")
	ch.play_anim(anim, false, true)
	if s.is_playing() and not adv.skipping:
		await s.animation_finished
	if not adv.skipping and labbra != Vector2.ZERO:
		cuore(chi, labbra + Vector2(dx, 0.0))


## The heart of a kiss (GAME/characters/CHI/cuore.png, drawn at the character's size): from the point `at` of the room it floats up and fades, over both
## characters, at the room's scale there.
func cuore(chi: String, at: Vector2) -> void:
	var adv = get_node("/root/Adv")
	var path := _dir() + "/characters/%s/cuore.png" % chi
	if adv.room == null or adv.fast or adv.skipping or not ResourceLoader.exists(path):
		return
	var c := Sprite2D.new()
	c.texture = load(path)
	c.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var k: float = adv.room.scale_at(at.y)
	c.scale = Vector2(k, k)
	c.position = at + Vector2(0.0, -10.0 * k)
	c.z_index = 50
	c.modulate.a = 0.0
	adv.room.add_child(c)
	var t := c.create_tween()
	t.tween_property(c, "modulate:a", 1.0, 0.15)
	t.parallel().tween_property(c, "position:y", c.position.y - 46.0 * k, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(c, "scale", Vector2(k, k) * 1.35, 1.4)
	t.tween_property(c, "modulate:a", 0.0, 0.35)
	t.tween_callback(c.queue_free)


## The opaque pixels (alpha over 96) of a frame `tex` as the sprite `s` would draw it where it stands,
## in room coordinates.
func _punti_opachi(s: AnimatedSprite2D, tex: Texture2D) -> PackedVector2Array:
	var adv = get_node("/root/Adv")
	var out := PackedVector2Array()
	if s == null or tex == null:
		return out
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return out
	if img.is_compressed():
		img.decompress()
	var size := tex.get_size()
	var ox := s.offset.x - (size.x / 2.0 if s.centered else 0.0)
	var oy := s.offset.y - (size.y / 2.0 if s.centered else 0.0)
	var used := img.get_used_rect()
	for yy in range(used.position.y, used.end.y):
		for xx in range(used.position.x, used.end.x):
			if img.get_pixel(xx, yy).a > 0.38:
				var lx := float(xx) + 0.5
				if s.flip_h:
					lx = size.x - lx
				out.append(adv.room.to_local(s.to_global(Vector2(ox + lx, oy + float(yy) + 0.5))))
	return out


## Left and right, in room x, of the opaque pixels of the frame a character shows (its whole cell
## where the picture cannot be read: about a figure's width around the feet).
func _bordi(ch) -> Vector2:
	var adv = get_node("/root/Adv")
	var p: Vector2 = ch.room_position()
	var guess := Vector2(p.x - 20.0, p.x + 20.0)
	var s := ch.get_node_or_null("Sprite") as AnimatedSprite2D
	if s == null or s.sprite_frames == null or not s.sprite_frames.has_animation(s.animation):
		return guess
	var tex: Texture2D = s.sprite_frames.get_frame_texture(s.animation, s.frame)
	var img: Image = tex.get_image() if tex else null
	if img == null or img.is_empty():
		return guess
	if img.is_compressed():
		img.decompress()
	var used := img.get_used_rect()
	if used.size.x <= 0:
		return guess
	var size := tex.get_size()
	var x0 := float(used.position.x)
	var x1 := float(used.position.x + used.size.x)
	if s.flip_h:
		var t := x0
		x0 = size.x - x1
		x1 = size.x - t
	var ox := s.offset.x - (size.x / 2.0 if s.centered else 0.0)
	var l: Vector2 = adv.room.to_local(s.to_global(Vector2(ox + x0, 0.0)))
	var r: Vector2 = adv.room.to_local(s.to_global(Vector2(ox + x1, 0.0)))
	return Vector2(minf(l.x, r.x), maxf(l.x, r.x))


## A character pushing something along: it moves by `dx` in `secs` doing its `spinta` (or its giving
## frames with the arm out), facing the way; the pushed object's `percorso` starts just before it without
## waiting. With `indietro` it pulls: it faces the thing behind it and walks backwards.
func trascina(chi: String, dx: float, secs: float, indietro: bool = false) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null:
		return
	var goal: Vector2 = ch.room_position() + Vector2(dx, 0)
	if adv.fast or adv.skipping or secs <= 0.0:
		ch.set_room_position(goal)
		return
	ch.face_dir("right" if (dx > 0) != indietro else "left")
	var gesto := "spinta" if ch.has_anim("spinta") else "give"
	if indietro and ch.has_anim("tira"):
		gesto = "tira"   # pulling, stepping backwards
	ch.play_anim(gesto, false, true)
	var t: Tween = ch.create_tween()
	t.tween_method(ch.set_room_position, ch.room_position(), goal, secs)
	await _attendi(t)
	ch.play_anim("idle")


## `chi` walks up to `a`, wherever `a` stands in the room, and stops `distanza` pixels short on his own
## side (a guard who comes running from the door at the other end of a wide room).
func raggiungi(chi: String, a: String, distanza: float = 110.0) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var other = adv.get_character(a)
	if adv.room == null or ch == null or other == null:
		return
	var p: Vector2 = other.room_position()
	var verso := 1.0 if ch.room_position().x > p.x else -1.0
	await adv.walk(chi, p + Vector2(verso * distanza, 0.0), true, false)
	ch.face_dir("left" if verso > 0.0 else "right")


## `chi` at the player's heels, where he stands (a companion coming in through the same door).
func dietro(chi: String) -> void:
	var adv = get_node("/root/Adv")
	if adv.player == null or adv.room == null:
		return
	adv.place(chi, adv.state.room, adv.player.room_position() + Vector2(0, -1))


## `chi` drawn over the room's objects (standing on top of the tripod, whose base is lower on the floor
## than his feet), or, with `si` false, back among them by the y of his feet.
func in_cima(chi: String, si: bool = true) -> void:
	var ch = get_node("/root/Adv").get_character(chi)
	if ch:
		ch.z_index = 1 if si else 0


## Someone fading out of existence (or a ghost going): flickering, more and more transparent, gone in
## `secs`.
func svanisci(chi: String, secs: float = 3.0) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null:
		return
	if adv.fast or adv.skipping:
		ch.modulate.a = 0.0
		return
	var t: Tween = ch.create_tween()
	for a in [0.35, 0.9, 0.25, 0.7, 0.15, 0.45, 0.0]:
		t.tween_property(ch, "modulate:a", a, secs / 7.0)
	await _attendi(t)


## `chi` gone from sight where he stands in `secs` (into a car): faded out, at once in fast mode or while
## a cutscene is skipped. The next room gives him back as himself; in the same room `ricompari`.
func dissolvi(chi: String, secs: float = 0.35) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null:
		return
	if adv.fast or adv.skipping or secs <= 0.0:
		ch.modulate.a = 0.0
		return
	var t: Tween = ch.create_tween()
	t.tween_property(ch, "modulate:a", 0.0, secs)
	await _attendi(t)


## `chi` seen again as himself after `sali_e_sparisci` or `svanisci` (once he is out of the room): opaque,
## his size the room's again.
func ricompari(chi: String) -> void:
	var ch = get_node("/root/Adv").get_character(chi)
	if ch == null:
		return
	ch.scale_locked = false
	ch.modulate.a = 1.0


## A character the player does not know yet: shown as `nome`, and he does not turn when the player comes
## to him. `nome` "" gives him back his own name and his turning. Not saved: the room's setup says it again.
func sconosciuto(chi: String, nome: String) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null:
		return
	if nome != "":
		ch.display_name = nome
		ch.turns_to_player = false
	else:
		var c: Dictionary = adv.registry.characters.get(chi, {})
		ch.display_name = str(c.get("name", ""))
		ch.turns_to_player = true


## Whether a character can be clicked. AdvScript's `enable`/`disable` only know the room's own objects;
## this is not saved, so the room's setup says it again.
func cliccabile(chi: String, si: bool) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch:
		ch.interactive = si


## `chi` keeps his eyes on `verso` (a character), turning whenever the other moves and he is standing
## still with no gesture of his own; `verso` "" lets him be.
func guarda(chi: String, verso: String = "") -> void:
	if verso == "":
		_sguardi.erase(chi)
	else:
		_sguardi[chi] = verso


var _sguardi := {}


func _guarda() -> void:
	var adv = get_node_or_null("/root/Adv")
	if adv == null or adv.room == null:
		return
	for chi in _sguardi.keys():
		var c = adv.get_character(chi)
		var v = adv.get_character(_sguardi[chi])
		if c == null or v == null or not c.is_inside_tree() or not v.is_inside_tree():
			continue
		if c.is_walking or str(c.get("_custom_anim")) != "":
			continue
		var d: Vector2 = v.global_position - c.global_position
		if d.length() < 1.0:
			continue
		var dir: String = c.dir_of(d)
		if dir != str(c.direction):
			c.face_towards(v.global_position)


## `chi` turns to `verso` sideways, left or right, never to the camera or his back: for a gesture
## drawn only from the side (a pistol), which must point at whom it is meant for.
func di_fianco(chi: String, verso: String) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var v = adv.get_character(verso)
	if ch == null or v == null:
		return
	ch.face_dir("left" if v.room_position().x < ch.room_position().x else "right")


## A line shouted from afar (`chi` off the room or out of sight) while the scene goes on: written at
## (x, y) of the screen for `secs`, not waited for. Not said in fast mode or while a cutscene is skipped.
## Its text goes through tr(), like `didascalia`'s.
func di_lontano(chi: String, testo: String, x: float, y: float, secs: float = 2.5) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var id: String = adv.resolve_char(chi)
	adv.say(id, tr(testo), "", Vector2(x, y))
	await get_tree().create_timer(secs).timeout
	if adv.speaking.has(id):
		adv.skip_line()


## A room object driven like a vehicle (a truck, a plane, a boulder): the point `ax, ay` of it, where it
## stands at rest (a car's wheels, in the middle), goes through the points of `punti`, "x,y;x,y;...", at
## a steady speed in `secs`. A point may add its size against the rest and a tilt in degrees,
## "x,y,k,deg" ("*" for the size the room's perspective gives there, which is the default). `specchio`
## mirrors it; with `attendi` false the script goes on while it moves (two vehicles at once). Where it
## stands at rest is kept: `percorso_fine` puts it back. The y-sort is the node's origin: a vehicle that
## tilts has its hotspot's origin (`pos`) on that anchor.
func percorso(id: String, ax: float, ay: float, punti: String, secs: float, specchio: bool = false,
		attendi: bool = true) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null:
		return
	var n: Node2D = adv.room.find_hotspot(id)
	if n == null:
		return
	if not n.has_meta("riposo"):
		n.set_meta("riposo", n.position)
	var rest: Vector2 = n.get_meta("riposo")
	var rest_scale: float = adv.room.scale_at(ay)
	var local := Vector2(ax, ay) - rest          # the anchor in the node's own coordinates
	var pts := []
	for p in punti.split(";", false):
		var c: PackedStringArray = str(p).strip_edges().split(",")
		if c.size() < 2:
			continue
		var at := Vector2(float(c[0]), float(c[1]))
		var k: float = adv.room.scale_at(at.y) / rest_scale
		if c.size() > 2 and c[2].strip_edges() != "*":
			k = float(c[2])
		var deg := float(c[3]) if c.size() > 3 else 0.0
		pts.append([at, k, deg_to_rad(deg)])
	if pts.is_empty():
		return
	_ferma_percorso(n)
	# a car's wheels (sprites "RuotaN" with their rolling radius in the meta "raggio") turn
	# by the way it goes
	var ruote: Array = n.find_children("Ruota*", "Sprite2D", true, false)
	var place := func(at: Vector2, k: float, rot: float) -> void:
		var sx := -k if specchio else k
		var prima: float = n.position.x
		n.rotation = rot
		n.scale = Vector2(sx, k)
		n.position = at - Transform2D(rot, Vector2.ZERO) * Vector2(local.x * sx, local.y * k)
		for r in ruote:
			var raggio: float = float(r.get_meta("raggio", 0.0)) * absf(sx)
			if raggio > 0.0:
				r.rotation += (n.position.x - prima) / raggio * signf(sx)
	if adv.fast or adv.skipping or secs <= 0.0:
		place.call(pts[-1][0], pts[-1][1], pts[-1][2])
		return
	# from where the anchor is now; each leg takes its share of the time by its length
	var cur: Vector2 = n.position + Transform2D(n.rotation, Vector2.ZERO) * Vector2(local.x * n.scale.x, local.y * n.scale.y)
	var legs := []
	var total := 0.0
	var a: Array = [cur, absf(n.scale.y), n.rotation]
	for p in pts:
		var d: float = a[0].distance_to(p[0])
		legs.append([a, p, d])
		total += d
		a = p
	# the tween belongs to the object: it stops if the room goes
	var t := n.create_tween()
	n.set_meta("percorso_tween", t)
	for leg in legs:
		var p0: Array = leg[0]
		var p1: Array = leg[1]
		var dur: float = secs * leg[2] / total if total > 0.0 else secs / legs.size()
		var step := func(u: float) -> void: place.call(p0[0].lerp(p1[0], u), lerpf(p0[1], p1[1], u), lerpf(p0[2], p1[2], u))
		t.tween_method(step, 0.0, 1.0, maxf(dur, 0.01))
	if attendi:
		await _attendi(t)


## An object moved by `percorso` back where it stands in the room, at its size, not mirrored.
func percorso_fine(id: String) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null:
		return
	var n: Node2D = adv.room.find_hotspot(id)
	if n and n.has_meta("riposo"):
		_ferma_percorso(n)
		n.position = n.get_meta("riposo")
		n.scale = Vector2.ONE
		n.rotation = 0.0


## A picture of a room object turning about its own position (a ramp lowered, a lid, a lever), from `da`
## degrees to `a`, shown first.
func ruota(id: String, figlio: String, da: float, a: float, secs: float) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null:
		return
	var n: Node = adv.room.find_hotspot(id)
	var c: Node2D = n.get_node_or_null(figlio) if n else null
	if c == null:
		return
	c.visible = true
	if adv.fast or adv.skipping or secs <= 0.0:
		c.rotation_degrees = a
		return
	c.rotation_degrees = da
	var t := c.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(c, "rotation_degrees", a, secs)
	await _attendi(t)


## The movement `percorso` gave an object, if it is still going (a car that did not wait for it): it
## stops where it is, so it does not drag the object back after a newer `percorso` or `percorso_fine`.
func _ferma_percorso(n: Node) -> void:
	if not n.has_meta("percorso_tween"):
		return
	var t = n.get_meta("percorso_tween")
	if t is Tween and t.is_valid():
		t.kill()
	n.remove_meta("percorso_tween")



# --- things carried, thrown, dropped -----------------------------------------------------------------


## `chi` carries the picture `tex` (a path in the game folder) on his back, at `alto` of his height: a
## sprite child of the character, so it walks and scales with him, drawn at the room's size (the same
## pictures lie on the floor when dropped). Over him when he shows his back, behind him otherwise.
## Once: a second call for the same character changes nothing.
func in_spalla(chi: String, tex: String, alto: float = 0.62) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null or ch.has_node("Carico"):
		return
	var sp := Sprite2D.new()
	sp.name = "Carico"
	sp.texture = load(_dir() + "/" + tex)
	sp.set_meta("alto", alto)
	sp.add_to_group("carichi_in_spalla")
	ch.add_child(sp)
	_metti_carico(sp)


func _carichi_in_spalla() -> void:
	for sp in get_tree().get_nodes_in_group("carichi_in_spalla"):
		if sp.has_meta("posato"):
			continue
		_metti_carico(sp)


func _metti_carico(sp: Sprite2D) -> void:
	var ch = sp.get_parent()
	if ch == null or not "height" in ch:
		return
	var k := absf(ch.scale.y) if absf(ch.scale.y) > 0.01 else 1.0
	sp.scale = Vector2.ONE / k
	var h: float = ch.height
	var y := -h * float(sp.get_meta("alto", 0.62))
	match str(ch.direction):
		"up":
			sp.position = Vector2(0, y)
			sp.z_index = 1
		"down":
			sp.position = Vector2(0, y - h * 0.05)
			sp.z_index = -1
		"left":
			sp.position = Vector2(h * 0.12, y)
			sp.z_index = -1
		_:
			sp.position = Vector2(-h * 0.12, y)
			sp.z_index = -1


## `chi` holds up the picture `tex` (a path in the game folder) in his raised hand: a sprite child of the
## character, `px` of his height tall, its bottom `alto` of his height above his feet and `dx` of it to
## the side (mirrored when his picture is). `tex` "" takes it away. A treasure held up.
func in_mano(chi: String, tex: String, dx: float = -0.17, alto: float = 0.97, px: float = 0.22) -> void:
	var ch = get_node("/root/Adv").get_character(chi)
	if ch == null:
		return
	var prima: Node = ch.get_node_or_null("InMano")
	if prima:
		ch.remove_child(prima)
		prima.queue_free()
	if tex == "":
		return
	var sp := Sprite2D.new()
	sp.name = "InMano"
	sp.texture = load(_dir() + "/" + tex)
	var h: float = ch.height
	var alto_tex: float = sp.texture.get_size().y
	sp.scale = Vector2.ONE * (h * px / maxf(alto_tex, 1.0))
	var spr = ch.get("_sprite")
	var lato := -1.0 if spr != null and spr.flip_h else 1.0
	sp.position = Vector2(dx * h * lato, -h * alto - h * px * 0.5)
	sp.z_index = 1
	ch.add_child(sp)


## `chi` lets his load fall to the floor with its centre at (x, y) of the room, turning by `giro`
## degrees on the way (a basket tips over), in `secs`; the picture stays there until `via_carichi`
## (the room's own picture of the loads takes its place: `show carichi`).
func posa_carico(chi: String, x: float, y: float, giro: float = 0.0, secs: float = 0.35, attendi: bool = true) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null or not ch.has_node("Carico"):
		return
	var sp: Sprite2D = ch.get_node("Carico")
	sp.set_meta("posato", true)
	var g := sp.global_position
	var s := sp.global_scale
	ch.remove_child(sp)
	adv.room.add_child(sp)
	sp.global_position = g
	sp.global_scale = s
	sp.z_index = 0
	var dove: Vector2 = adv.room.to_global(Vector2(x, y))
	var r := deg_to_rad(giro)
	if adv.fast or adv.skipping or secs <= 0.0:
		sp.global_position = dove
		sp.rotation = r
		return
	var t := sp.create_tween().set_parallel()
	t.tween_property(sp, "global_position", dove, secs).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(sp, "rotation", r, secs)
	if attendi:
		await t.finished


## The loads dropped by `posa_carico` go (the room's own picture is shown instead).
func via_carichi() -> void:
	for sp in get_tree().get_nodes_in_group("carichi_in_spalla"):
		sp.queue_free()


## Something thrown from `da`'s hand to `a`'s along a parabola `alto` pixels high: the picture `tex`
## (a path in the game folder), at `px` pixels wide, turning as it flies.
func lancia_oggetto(da: String, a: String, tex: String, secs: float = 0.9, alto: float = 140.0, px: float = 40.0) -> void:
	var adv = get_node("/root/Adv")
	var c1 = adv.get_character(da)
	var c2 = adv.get_character(a)
	if c1 == null or c2 == null or adv.room == null or adv.fast or adv.skipping:
		return
	var sp := Sprite2D.new()
	sp.texture = load(_dir() + "/" + tex)
	sp.scale = Vector2.ONE * (px / float(sp.texture.get_width()))
	sp.z_as_relative = false
	sp.z_index = 50
	adv.room.add_child(sp)
	var p0: Vector2 = c1.room_position() + Vector2(0, -c1.height * absf(c1.scale.y) * 0.6)
	var p1: Vector2 = c2.room_position() + Vector2(0, -c2.height * absf(c2.scale.y) * 0.6)
	var volo := func(f: float) -> void:
		sp.position = p0.lerp(p1, f) + Vector2(0, -alto * 4.0 * f * (1.0 - f))
		sp.rotation = f * TAU * (1.0 if p1.x > p0.x else -1.0)
	var t := create_tween()
	t.tween_method(volo, 0.0, 1.0, secs)
	t.tween_callback(sp.queue_free)
	await _attendi(t)


## Something flying from (x0, y0) to (x1, y1) of the room along an arc `alto` pixels high, turning
## `giri` times: the picture `tex` (a path in the game folder) at `px` pixels wide. `resta`: it stays where
## it lands (a node of the room called so, under the flames: z 19), else it goes.
func lancia_punto(tex: String, x0: float, y0: float, x1: float, y1: float, secs: float = 0.9, alto: float = 120.0,
		px: float = 40.0, giri: float = 2.0, resta: String = "") -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null:
		return
	var sp := Sprite2D.new()
	sp.texture = load(_dir() + "/" + tex)
	sp.scale = Vector2.ONE * (px / float(sp.texture.get_width()))
	sp.z_as_relative = false
	sp.z_index = 50
	adv.room.add_child(sp)
	var p0 := Vector2(x0, y0)
	var p1 := Vector2(x1, y1)
	var verso := 1.0 if x1 > x0 else -1.0
	var volo := func(f: float) -> void:
		sp.position = p0.lerp(p1, f) + Vector2(0, -alto * 4.0 * f * (1.0 - f))
		sp.rotation = f * TAU * giri * verso
	if adv.fast or adv.skipping:
		volo.call(1.0)
	else:
		var t := create_tween()
		t.tween_method(volo, 0.0, 1.0, secs)
		await _attendi(t)
	if resta == "":
		sp.queue_free()
		return
	sp.name = resta
	sp.z_index = 19
	# lying down, a little askew
	sp.rotation = 0.12 * verso


## Something thrown away out of `chi`'s hand to (x, y) of the room, turning in the air: the picture
## `tex` (a path in the game folder) at `px` pixels wide; it goes where it lands (into a fire).
func getta(chi: String, tex: String, x: float, y: float, secs: float = 0.7, alto: float = 90.0, px: float = 48.0) -> void:
	var adv = get_node("/root/Adv")
	var c = adv.get_character(chi)
	if c == null:
		return
	var k: float = absf(c.scale.y)
	var verso := -1.0 if x < c.room_position().x else 1.0
	var mano: Vector2 = c.room_position() + Vector2(verso * c.height * k * 0.15, -c.height * k * 0.6)
	await lancia_punto(tex, mano.x, mano.y, x, y, secs, alto, px * k, 1.5)



# --- effects drawn by code ---------------------------------------------------------------------------


## A flash of white light over the whole room, under the interface: a quick burst that fades. With
## `attendi` false the script goes on at once.
func lampo(forza: float = 0.85, secs: float = 0.4, attendi: bool = true) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var layer := CanvasLayer.new()
	layer.layer = 5   # over the room and its pictures, under the close-ups (6) and the interface (10)
	var luce := ColorRect.new()
	luce.color = Color(0.94, 0.96, 1.0, 0.0)
	luce.set_anchors_preset(Control.PRESET_FULL_RECT)
	luce.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(luce)
	adv.room.add_child(layer)
	var t := luce.create_tween()
	t.tween_property(luce, "color:a", forza, 0.05)
	t.tween_property(luce, "color:a", 0.0, secs)
	t.tween_callback(layer.queue_free)
	if attendi:
		await _attendi(t)


## A shower of sparks at (x, y) of the room: square pixels from white to orange, flying up and falling.
## Waits a moment, so a line after it comes once the sparks are seen.
func scintille(x: float, y: float, quante: int = 28) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var p := CPUParticles2D.new()
	p.position = Vector2(x, y)
	p.z_index = 30
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = quante
	p.lifetime = 0.6
	p.direction = Vector2(0, -1)
	p.spread = 85.0
	p.initial_velocity_min = 90.0
	p.initial_velocity_max = 230.0
	p.gravity = Vector2(0, 560)
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.0
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 0.9, 1.0))
	g.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	g.add_point(0.35, Color(1.0, 0.86, 0.3, 1.0))
	p.color_ramp = g
	adv.room.add_child(p)
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)
	await get_tree().create_timer(0.45).timeout


## Bullets striking round a room object wherever it is now (a car under fire): three small showers of sparks on the ground beside it, one after another.
func scintille_su(id: String, quante: int = 14) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var n: Node2D = adv.room.find_hotspot(id)
	if n == null:
		return
	for i in 3:
		var at: Vector2 = n.position + Vector2(randf_range(-190.0, 190.0), randf_range(-6.0, 22.0))
		scintille(at.x, at.y, quante)
		await get_tree().create_timer(0.16).timeout


## Particles of `quante` square pixels at `at` of the room (a helper of esplosione and incendio): out
## in `direzione` within `spread` degrees, `colori` from birth to death, `grandi` (min, max) pixels.
func _particelle(at: Vector2, quante: int, vita: float, direzione: Vector2, spread: float, velocita: Vector2,
		colori: Array, grandi: Vector2, gravita: Vector2 = Vector2.ZERO, z: int = 30) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.position = at
	p.z_as_relative = false
	p.z_index = z
	p.amount = quante
	p.lifetime = vita
	p.direction = direzione
	p.spread = spread
	p.initial_velocity_min = velocita.x
	p.initial_velocity_max = velocita.y
	p.gravity = gravita
	p.scale_amount_min = grandi.x
	p.scale_amount_max = grandi.y
	var g := Gradient.new()
	g.set_color(0, colori[0])
	g.set_color(1, colori[colori.size() - 1])
	for i in range(1, colori.size() - 1):
		g.add_point(float(i) / float(colori.size() - 1), colori[i])
	p.color_ramp = g
	return p


## Something blowing up at (x, y) of the room, `largo` pixels across (a truck): a ball of fire that
## opens and goes dark, sparks flying high and falling, a puff of black smoke rising, and a quick warm
## glow. The script goes on at once (its sound and lampo are the script's own).
func esplosione(x: float, y: float, largo: float = 160.0) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var at := Vector2(x, y)
	var k := largo / 160.0
	var pezzi := []
	# the fireball: big squares out from the middle, white to yellow to orange to a dark red gone
	var fuoco := _particelle(at, int(80 * k), 1.0, Vector2(0, -1), 180.0, Vector2(50.0, 190.0) * k,
		[Color(1, 0.95, 0.55, 1), Color(1, 0.62, 0.1, 1), Color(0.92, 0.26, 0.04, 0.95), Color(0.22, 0.12, 0.08, 0.0)],
		Vector2(6.0, 16.0) * k, Vector2(0, -90), 42)
	fuoco.damping_min = 180.0
	fuoco.damping_max = 320.0
	fuoco.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	fuoco.emission_sphere_radius = 18.0 * k
	pezzi.append(fuoco)
	# the sparks: small and fast, up and out, falling back
	pezzi.append(_particelle(at, int(90 * k), 1.6, Vector2(0, -1), 75.0, Vector2(220.0, 560.0),
		[Color(1, 1, 0.9, 1), Color(1, 0.8, 0.25, 1), Color(1, 0.3, 0.05, 0.0)], Vector2(2.0, 4.0),
		Vector2(0, 520), 43))
	# the black smoke of the blast, rising and spreading
	var fumo_nero := _particelle(at + Vector2(0, -20), int(40 * k), 3.0, Vector2(0.15, -1), 40.0,
		Vector2(40.0, 120.0), [Color(0.2, 0.18, 0.17, 0.9), Color(0.12, 0.11, 0.11, 0.7),
		Color(0.25, 0.24, 0.24, 0.0)], Vector2(14.0, 26.0) * k, Vector2(8, -20), 41)
	fumo_nero.damping_min = 30.0
	fumo_nero.damping_max = 60.0
	var c := Curve.new()
	c.max_value = 2.0
	c.add_point(Vector2(0.0, 0.6))
	c.add_point(Vector2(1.0, 1.9))
	fumo_nero.scale_amount_curve = c
	pezzi.append(fumo_nero)
	for p in pezzi:
		p.one_shot = true
		p.explosiveness = 0.92
		adv.room.add_child(p)
		p.emitting = true
		get_tree().create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)
	# the glow: a warm light that swells and fades
	var bagliore := Sprite2D.new()
	var g := GradientTexture2D.new()
	g.width = 128
	g.height = 128
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	var gr := Gradient.new()
	gr.set_color(0, Color(1.0, 0.6, 0.2, 0.45))
	gr.set_color(1, Color(1.0, 0.35, 0.08, 0.0))
	g.gradient = gr
	bagliore.texture = g
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	bagliore.material = m
	bagliore.position = at
	bagliore.z_as_relative = false
	bagliore.z_index = 40
	bagliore.scale = Vector2.ONE * largo * 1.5 / 128.0
	adv.room.add_child(bagliore)
	var t := bagliore.create_tween().set_parallel(true)
	t.tween_property(bagliore, "scale", Vector2.ONE * largo * 4.0 / 128.0, 0.5)
	t.tween_property(bagliore, "modulate:a", 0.0, 1.2).set_delay(0.2)
	t.chain().tween_callback(bagliore.queue_free)


## Something left burning in the box (x0, y0)-(x1, y1) of the room (the truck after esplosione): tongues
## of fire licking up, embers flying, thick black smoke rising and drifting, for as long as the room is
## shown. Called again it changes nothing.
func incendio(x0: float, y0: float, x1: float, y1: float) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.room.has_node("Incendio"):
		return
	var box := Rect2(x0, y0, x1 - x0, y1 - y0)
	var n := Node2D.new()
	n.name = "Incendio"
	adv.room.add_child(n)
	var largo := box.size.x
	var fiamme := _particelle(Vector2(box.get_center().x, box.end.y - box.size.y * 0.3), int(clampf(largo / 3.0, 20, 70)),
		0.7, Vector2(0, -1), 12.0, Vector2(50.0, 130.0), [Color(1, 0.95, 0.6, 0.95), Color(1, 0.6, 0.12, 0.9),
		Color(0.8, 0.18, 0.04, 0.0)], Vector2(5.0, 11.0), Vector2(0, -80), 38)
	fiamme.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	fiamme.emission_rect_extents = Vector2(largo * 0.45, box.size.y * 0.25)
	var c := Curve.new()
	c.add_point(Vector2(0.0, 1.0))
	c.add_point(Vector2(1.0, 0.2))
	fiamme.scale_amount_curve = c
	fiamme.preprocess = 0.7
	n.add_child(fiamme)
	var braci := _particelle(box.get_center(), int(clampf(largo / 8.0, 8, 26)), 1.8, Vector2(0.2, -1), 30.0,
		Vector2(50.0, 170.0), [Color(1, 0.9, 0.4, 1), Color(1, 0.35, 0.05, 0.0)], Vector2(2.0, 3.0),
		Vector2(10, -20), 39)
	braci.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	braci.emission_rect_extents = box.size * 0.4
	n.add_child(braci)
	var fumo_nero := _particelle(Vector2(box.get_center().x, box.position.y), int(clampf(largo / 4.0, 18, 46)), 4.0,
		Vector2(0.1, -1), 18.0, Vector2(30.0, 70.0), [Color(0.12, 0.11, 0.11, 0.0), Color(0.12, 0.11, 0.11, 0.92),
		Color(0.28, 0.27, 0.28, 0.0)], Vector2(12.0, 22.0), Vector2(4, -10), 37)
	fumo_nero.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	fumo_nero.emission_rect_extents = Vector2(largo * 0.4, 6.0)
	var cf := Curve.new()
	cf.max_value = 3.0
	cf.add_point(Vector2(0.0, 0.7))
	cf.add_point(Vector2(1.0, 2.6))
	fumo_nero.scale_amount_curve = cf
	fumo_nero.preprocess = 1.5
	n.add_child(fumo_nero)
	for p in [fiamme, braci, fumo_nero]:
		p.emitting = true


## Smoke out of something burnt (a blown amplifier): grey puffs out of the
## box (x0, y0)-(x1, y1), rising and spreading, for as long as the room is shown. `gia` (the room's
## setup, already burnt): it is smoking when the room appears.
func fumo(x0: float, y0: float, x1: float, y1: float, gia: bool = false) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.room.has_node("Fumo"):
		return
	var p := CPUParticles2D.new()
	p.name = "Fumo"
	p.position = Vector2((x0 + x1) / 2.0, (y0 + y1) / 2.0)
	p.z_index = 5
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2((x1 - x0) / 2.0, (y1 - y0) / 2.0)
	p.amount = 48
	p.lifetime = 3.4
	if gia:
		p.preprocess = 3.0
	p.direction = Vector2(0.25, -1)
	p.spread = 22.0
	p.initial_velocity_min = 16.0
	p.initial_velocity_max = 42.0
	p.gravity = Vector2(5, -12)
	p.scale_amount_min = 5.0
	p.scale_amount_max = 11.0
	var c := Curve.new()
	c.max_value = 2.0
	c.add_point(Vector2(0.0, 0.5))
	c.add_point(Vector2(1.0, 1.8))
	p.scale_amount_curve = c
	var g := Gradient.new()
	g.set_color(0, Color(0.62, 0.62, 0.66, 0.85))
	g.set_color(1, Color(0.24, 0.24, 0.26, 0.0))
	p.color_ramp = g
	adv.room.add_child(p)
	p.emitting = true


## The smoke of `fumo` dies away: no more puffs, the last ones rise and fade, then it goes.
func fumo_fine() -> void:
	var adv = get_node("/root/Adv")
	var p: CPUParticles2D = adv.room.get_node_or_null("Fumo") if adv.room else null
	if p == null:
		return
	p.name = "FumoFinito"
	p.emitting = false
	get_tree().create_timer(p.lifetime + 0.3).timeout.connect(p.queue_free)


## Dust kicked up round the feet of a room object that walks (a procession, a herd, a cart moved with
## `percorso`): light brown specks, square like the pixels of the paintings, rising from where its picture
## touches the ground up to about `alto` pixels (the legs) and settling behind it as it goes, so that steps
## drawn in few frames do not show their slipping. The feet are found in the object's picture (its first
## frame): the columns whose opaque pixels reach the bottom, not the gaps between the figures. `quanta`
## scales the number of specks. It goes on until `polvere_fine`; a second call changes nothing.
func polvere(id: String, alto: float = 40.0, quanta: float = 1.0) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var n: Node2D = adv.room.find_hotspot(id)
	if n == null or n.has_node("Polvere"):
		return
	var piedi := _piedi(n)
	if piedi.is_empty():
		return
	var p := CPUParticles2D.new()
	p.name = "Polvere"
	p.show_behind_parent = false   # over its legs, and with it behind what stands in front of it
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINTS
	p.emission_points = piedi
	p.amount = clampi(int(piedi.size() * 2.0 * quanta), 24, 2000)
	p.lifetime = 1.4
	p.randomness = 0.5
	p.direction = Vector2(-0.6, -1)
	p.spread = 50.0
	p.initial_velocity_min = alto * 0.6
	p.initial_velocity_max = alto * 1.4
	p.damping_min = alto * 0.6
	p.damping_max = alto * 1.0
	p.gravity = Vector2(-4, 2)
	p.scale_amount_min = 5.0
	p.scale_amount_max = 11.0
	var c := Curve.new()   # each speck swells as it rises and thins out
	c.min_value = 0.0
	c.max_value = 3.0
	c.add_point(Vector2(0.0, 0.9))
	c.add_point(Vector2(1.0, 2.4))
	p.scale_amount_curve = c
	var g := Gradient.new()   # in, thick, thinning out (offsets and colours set together, in order)
	g.offsets = PackedFloat32Array([0.0, 0.1, 0.5, 1.0])
	g.colors = PackedColorArray([Color(0.92, 0.84, 0.68, 0.0), Color(0.93, 0.86, 0.71, 0.75),
		Color(0.88, 0.79, 0.63, 0.45), Color(0.84, 0.74, 0.58, 0.0)])
	p.color_ramp = g
	n.add_child(p)
	p.emitting = true


## The dust of `polvere` settles: no more specks, the last ones fade, then it goes.
func polvere_fine(id: String) -> void:
	var adv = get_node("/root/Adv")
	var n: Node2D = adv.room.find_hotspot(id) if adv.room else null
	var p: CPUParticles2D = n.get_node_or_null("Polvere") if n else null
	if p == null:
		return
	p.name = "PolvereFinita"
	p.emitting = false
	get_tree().create_timer(p.lifetime + 0.3).timeout.connect(p.queue_free)


## Where a room object's picture touches the ground, in the object's own coordinates: for each column
## of its first sprite (the first frame of an animated one) whose opaque pixels reach within a few pixels
## of the lowest of them all, the point at its foot. A shadow under it (see-through) is left out.
func _piedi(n: Node2D) -> PackedVector2Array:
	var out := PackedVector2Array()
	var s: Node2D = null
	var tex: Texture2D = null
	for c in n.get_children():
		if c is AnimatedSprite2D and c.sprite_frames and c.sprite_frames.has_animation(c.animation):
			s = c
			tex = c.sprite_frames.get_frame_texture(c.animation, 0)
			break
		if c is Sprite2D and c.texture:
			s = c
			tex = c.texture
			break
	if tex == null:
		return out
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return out
	if img.is_compressed():
		img.decompress()
	var w := img.get_width()
	var h := img.get_height()
	var fondo := PackedInt32Array()
	fondo.resize(w)
	var piu_basso := -1
	for x in w:
		fondo[x] = -1
		for y in range(h - 1, maxi(h - 120, -1), -1):
			if img.get_pixel(x, y).a > 0.85:
				fondo[x] = y
				piu_basso = maxi(piu_basso, y)
				break
	if piu_basso < 0:
		return out
	var size := Vector2(w, h)
	var off: Vector2 = s.offset - (size / 2.0 if s.centered else Vector2.ZERO)
	for x in range(0, w, 2):
		if fondo[x] >= piu_basso - 10:
			out.append(s.transform * (off + Vector2(x + 0.5, fondo[x] - 2.0)))
	return out


## Vapour rising all along a room object while `acceso` (frost on a car).
## (x, y) is the middle of its bottom at rest, `largo` and `alto` its size. It belongs to the object, so
## it is drawn with it, over what is behind it and under what is in front.
func vapore(id: String, x: float, y: float, largo: float, alto: float, acceso: bool = true) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null:
		return
	var n: Node2D = adv.room.find_hotspot(id)
	if n == null:
		return
	var old: CPUParticles2D = n.get_node_or_null("Vapore")
	if not acceso:
		if old:
			old.emitting = false
			old.name = "VaporeFinito"
			get_tree().create_timer(old.lifetime + 0.2).timeout.connect(old.queue_free)
		return
	if old or adv.fast:
		return
	var rest: Vector2 = n.get_meta("riposo", n.position)
	var p := CPUParticles2D.new()
	p.name = "Vapore"
	p.position = Vector2(x, y - alto * 0.45) - rest
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(largo * 0.45, alto * 0.4)
	p.amount = 60
	p.lifetime = 1.8
	p.preprocess = 1.0
	p.direction = Vector2(0, -1)
	p.spread = 25.0
	p.initial_velocity_min = 8.0
	p.initial_velocity_max = 26.0
	p.gravity = Vector2(0, -18)
	p.scale_amount_min = 4.0
	p.scale_amount_max = 9.0
	var c := Curve.new()
	c.max_value = 2.0
	c.add_point(Vector2(0.0, 0.6))
	c.add_point(Vector2(1.0, 1.7))
	p.scale_amount_curve = c
	var g := Gradient.new()
	g.set_color(0, Color(0.86, 0.95, 1.0, 0.0))
	g.set_color(1, Color(0.8, 0.9, 1.0, 0.0))
	g.add_point(0.25, Color(0.9, 0.97, 1.0, 0.55))
	p.color_ramp = g
	n.add_child(p)
	p.emitting = true


## Scraps of white paper from someone's hands, fluttering down to the ground at his feet, where they
## lie a moment and go (a letter torn up).
func pezzi_carta(chi: String, quanti: int = 24) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if adv.room == null or ch == null or adv.fast or adv.skipping:
		return
	var feet: Vector2 = ch.room_position()
	var top: Vector2 = adv.room.to_local(ch.get_speech_anchor()) + Vector2(0, 14)
	var alto := maxf(feet.y - top.y, 40.0)
	var mani := Vector2(feet.x, top.y + alto * 0.45)
	var k := maxf(adv.room.scale_at(feet.y), 0.5)
	# white paper under the night's light
	var carta := Color(0.86, 0.88, 0.97) if ch.has_method("_di_notte") and ch._di_notte() else Color(0.97, 0.96, 0.92)
	for _i in quanti:
		var p := Polygon2D.new()
		var w := randf_range(2.5, 5.0) * k
		var h := randf_range(1.5, 3.5) * k
		p.polygon = PackedVector2Array([Vector2(-w, -h), Vector2(w, -h), Vector2(w, h), Vector2(-w, h)])
		p.color = carta.darkened(randf_range(0.0, 0.18))
		p.position = mani
		p.z_index = 30
		adv.room.add_child(p)
		var x0 := mani.x + randf_range(-12.0, 12.0) * k
		var y0 := mani.y + randf_range(-10.0, 6.0) * k
		var drift := randf_range(-70.0, 70.0) * k
		var floor_y := feet.y + randf_range(-10.0, 8.0) * k
		var amp := randf_range(4.0, 12.0) * k
		var freq := randf_range(5.0, 11.0)
		var giro := randf_range(-9.0, 9.0)
		var step := func(u: float) -> void:
			p.position = Vector2(x0 + drift * u + sin(u * freq) * amp, lerpf(y0, floor_y, u * u))
			p.rotation = u * giro
		var t := p.create_tween()
		t.tween_method(step, 0.0, 1.0, randf_range(0.9, 1.7))
		t.tween_interval(randf_range(1.2, 2.4))
		t.tween_property(p, "modulate:a", 0.0, 0.6)
		t.tween_callback(p.queue_free)


## A punch landing: a burst of white specks and a white flash at the head of `chi`, on the side of
## `da` (who throws it), and its sound, `rumore` (GAME/audio/pugno, or a heavier one). The puncher's
## gesture lands at its full stretch: `anim X punch nowait`, a short `wait`, then `call colpo(...)`.
func colpo(chi: String, da: String, rumore: String = "pugno") -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	var att = adv.get_character(da)
	if adv.room == null or ch == null or adv.fast or adv.skipping:
		return
	suono(rumore)
	var lato := 1.0
	if att and att.room_position().x < ch.room_position().x:
		lato = -1.0
	var feet: Vector2 = ch.room_position()
	var top: Vector2 = adv.room.to_local(ch.get_speech_anchor()) + Vector2(0, 14)
	var alto := maxf(feet.y - top.y, 40.0)
	var at := Vector2(feet.x + lato * alto * 0.13, top.y + alto * 0.11)
	var p := CPUParticles2D.new()
	p.position = at
	p.z_index = 40
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 26
	p.lifetime = 0.45
	p.direction = Vector2(-lato, -0.35)
	p.spread = 70.0
	p.initial_velocity_min = 140.0
	p.initial_velocity_max = 320.0
	p.damping_min = 260.0
	p.damping_max = 420.0
	p.scale_amount_min = 3.0
	p.scale_amount_max = 6.0
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	g.set_color(1, Color(1.0, 0.95, 0.75, 0.0))
	p.color_ramp = g
	adv.room.add_child(p)
	p.emitting = true
	# the flash: a white star that opens and goes in a moment
	var stella := Polygon2D.new()
	var punti := PackedVector2Array()
	for i in 16:
		var r := 26.0 if i % 2 == 0 else 9.0
		var a := TAU * i / 16.0
		punti.append(Vector2(cos(a), sin(a)) * r)
	stella.polygon = punti
	stella.color = Color(1, 1, 1, 0.95)
	stella.position = at
	stella.z_index = 41
	stella.scale = Vector2(0.3, 0.3)
	adv.room.add_child(stella)
	var t := stella.create_tween().set_parallel(true)
	t.tween_property(stella, "scale", Vector2(1.3, 1.3), 0.16)
	t.tween_property(stella, "modulate:a", 0.0, 0.2).set_delay(0.06)
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)
	get_tree().create_timer(0.4).timeout.connect(stella.queue_free)


## A gunshot's flash: yellow and orange fire out of a muzzle at (x, y) of the room, towards the right
## (`verso` 1) or the left (-1). Its sound is the script's own `suono`.
func sparo(x: float, y: float, verso: float = 1.0) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null or adv.fast or adv.skipping:
		return
	var p := CPUParticles2D.new()
	p.position = Vector2(x, y)
	p.z_index = 30
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 36
	p.lifetime = 0.35
	p.direction = Vector2(verso, -0.1)
	p.spread = 16.0
	p.initial_velocity_min = 140.0
	p.initial_velocity_max = 380.0
	p.gravity = Vector2.ZERO
	p.damping_min = 250.0
	p.damping_max = 600.0
	p.scale_amount_min = 3.0
	p.scale_amount_max = 7.0
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 0.85, 1.0))
	g.set_color(1, Color(0.55, 0.08, 0.0, 0.0))
	g.add_point(0.3, Color(1.0, 0.88, 0.25, 1.0))
	g.add_point(0.65, Color(1.0, 0.5, 0.06, 0.9))
	p.color_ramp = g
	adv.room.add_child(p)
	p.emitting = true
	get_tree().create_timer(1.2).timeout.connect(p.queue_free)


## A shot from `chi`'s gun: the flash at (dx, dy) from his feet as he faces right, mirrored when he
## faces left (a pistol drawn aiming right is flipped for the left).
func sparo_di(chi: String, dx: float, dy: float) -> void:
	var adv = get_node("/root/Adv")
	var ch = adv.get_character(chi)
	if ch == null:
		return
	var verso := -1.0 if ch.direction == "left" else 1.0
	var piedi: Vector2 = ch.room_position()
	sparo(piedi.x + verso * dx, piedi.y + dy, verso)



# --- commands on the screen --------------------------------------------------------------------------


## A command to click in time, as in Dragon's Lair: `testo` on a button that comes up over the room, and
## a bar under it that runs out in `secs`. The result is the game variable `al_volo_ok`: true if it was
## clicked in time. In fast mode (the tests) it is `al_volo_prova`: true unless a test sets it false, for
## one miss (then it is true again, so a scene that starts again by itself after a miss ends); skipping
## the scene counts as clicked. Declare both variables in game.adv.
func al_volo(testo: String, secs: float) -> void:
	var adv = get_node("/root/Adv")
	if adv.fast:
		var riesce: bool = adv.get_var("al_volo_prova") != false
		adv.set_var("al_volo_ok", riesce)
		if not riesce:
			adv.set_var("al_volo_prova", true)
		return
	if adv.skipping:
		adv.set_var("al_volo_ok", true)
		return
	var layer := CanvasLayer.new()
	layer.name = "AlVolo"
	layer.layer = 12   # over the interface: the panel is hidden, the speech too is under it
	var b := Button.new()
	b.text = tr(testo)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", _font())
	b.add_theme_font_size_override("font_size", dimensione_bottoni)
	for st in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = colore_bottone if st == "normal" else colore_bottone.lightened(0.2)
		sb.border_color = colore_bottone_bordo
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(6)
		sb.content_margin_left = 26
		sb.content_margin_right = 26
		sb.content_margin_top = 4
		sb.content_margin_bottom = 8
		b.add_theme_stylebox_override(st, sb)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, Color.WHITE)
	layer.add_child(b)
	var barra := ColorRect.new()
	barra.color = colore_barra
	barra.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(barra)
	add_child(layer)
	var dim := b.get_combined_minimum_size()
	b.size = dim
	b.pivot_offset = dim / 2.0
	b.position = Vector2(_schermo().x / 2.0 - dim.x / 2.0, 120.0)
	barra.position = b.position + Vector2(0, dim.y + 8)
	barra.size = Vector2(dim.x, 8)
	var preso := [false]
	b.pressed.connect(func() -> void: preso[0] = true)
	var pulsa := b.create_tween().set_loops()
	pulsa.tween_property(b, "scale", Vector2(1.08, 1.08), 0.18)
	pulsa.tween_property(b, "scale", Vector2(1.0, 1.0), 0.18)
	var resta := secs
	while resta > 0.0 and not preso[0] and not adv.skipping:
		await get_tree().process_frame
		resta -= get_process_delta_time()
		barra.size.x = dim.x * maxf(resta, 0.0) / secs
	adv.set_var("al_volo_ok", preso[0] or adv.skipping)
	layer.queue_free()


## A choice of a moment, on buttons that come up over the room like `al_volo`'s, side by side, with no
## time limit. The game variable `bottone_scelto` is the number of the one clicked, from 1. In fast mode
## (the tests) it is `bottone_prova` (1 unless a test says otherwise); skipping the scene chooses the
## first. Declare both variables in game.adv.
func bottoni(a: String, b: String = "", c: String = "") -> void:
	var adv = get_node("/root/Adv")
	if adv.fast:
		adv.set_var("bottone_scelto", int(adv.get_var("bottone_prova")))
		return
	if adv.skipping:
		adv.set_var("bottone_scelto", 1)
		return
	var testi := [a, b, c].filter(func(t: String) -> bool: return t != "")
	var layer := CanvasLayer.new()
	layer.name = "Bottoni"
	layer.layer = 12   # over the interface, like al_volo
	add_child(layer)
	var fila := HBoxContainer.new()
	fila.add_theme_constant_override("separation", 40)
	layer.add_child(fila)
	var scelto := [0]
	for i in testi.size():
		var bt := Button.new()
		bt.text = tr(testi[i])
		bt.focus_mode = Control.FOCUS_NONE
		bt.add_theme_font_override("font", _font())
		bt.add_theme_font_size_override("font_size", dimensione_bottoni)
		for st in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = colore_bottone if st == "normal" else colore_bottone.lightened(0.2)
			sb.border_color = colore_bottone_bordo
			sb.set_border_width_all(3)
			sb.set_corner_radius_all(6)
			sb.content_margin_left = 26
			sb.content_margin_right = 26
			sb.content_margin_top = 4
			sb.content_margin_bottom = 8
			bt.add_theme_stylebox_override(st, sb)
		for col in ["font_color", "font_hover_color", "font_pressed_color"]:
			bt.add_theme_color_override(col, Color.WHITE)
		var n := i + 1
		bt.pressed.connect(func() -> void: scelto[0] = n)
		fila.add_child(bt)
	var dim := fila.get_combined_minimum_size()
	fila.size = dim
	fila.position = Vector2(_schermo().x / 2.0 - dim.x / 2.0, 120.0)
	while scelto[0] == 0 and not adv.skipping:
		await get_tree().process_frame
	adv.set_var("bottone_scelto", scelto[0] if scelto[0] > 0 else 1)
	layer.queue_free()



# --- minigames and the map ---------------------------------------------------------------------------


## A minigame: the game's own scene, the script GAME/minigiochi/NAME.gd, started over everything; its
## signal `finito` gives the result, put in the game variable NAME_esito. In fast mode (the tests) and
## while skipping it is NAME_prova instead (declare both in game.adv, the _prova with the result a test
## wants): a minigame must win by itself in fast mode, so the walkthroughs never play it. The script
## extends a Node (a CanvasLayer, usually) and has `signal finito(esito)`.
func minigioco(nome: String) -> void:
	var adv = get_node("/root/Adv")
	if adv.fast or adv.skipping:
		adv.set_var(nome + "_esito", adv.get_var(nome + "_prova"))
		return
	var gioco = load("%s/minigiochi/%s.gd" % [_dir(), nome]).new()
	# deferred: a command run at start-up (the CI's screenshots) calls it while the tree is still being built
	get_tree().root.add_child.call_deferred(gioco)
	var esito = await gioco.finito
	gioco.queue_free()
	adv.set_var(nome + "_esito", esito)


## A map room (the travel map, or a town map in the inventory): `mappa` is its room; the room the player
## is in and where he stands are kept in game variables (mappa_da, mappa_x, mappa_y: declare them), so
## a save on the map keeps them, and `chiudi_mappa` takes him back there.
func apri_mappa(mappa: String) -> void:
	var adv = get_node("/root/Adv")
	var pc = adv.get_character(adv.state.player)
	adv.set_var("mappa_da", adv.state.room)
	if pc:
		var at: Vector2 = pc.room_position()
		adv.set_var("mappa_x", at.x)
		adv.set_var("mappa_y", at.y)
	await adv.change_room(mappa)


## Closes the map: back to the room it was opened in, where the player was standing (to `riserva` when
## that room is unknown).
func chiudi_mappa(riserva: String) -> void:
	var adv = get_node("/root/Adv")
	var da := str(adv.get_var("mappa_da"))
	if not adv.registry.rooms.has(da) or da == str(adv.state.room):
		await adv.change_room(riserva)
		return
	var at := Vector2(float(adv.get_var("mappa_x")), float(adv.get_var("mappa_y")))
	await adv.change_room(da, "", at)


## A journey's red line on the map (the room `mappa`): drawn through the points of `punti` ("x,y" of
## the room or the name of a marker, separated by ";") at a steady speed in `secs`, with a plane drawn
## at its head, turned the way it flies. The line stays until the room is left.
func linea_rossa(punti: String, secs: float) -> void:
	var adv = get_node("/root/Adv")
	if adv.room == null:
		return
	var pts := PackedVector2Array()
	for p in punti.split(";", false):
		var s := str(p).strip_edges()
		var m := adv.room.get_node_or_null(s) as Node2D
		if m != null:
			pts.append(m.position)
		elif s.contains(","):
			var c := s.split(",")
			pts.append(Vector2(float(c[0]), float(c[1])))
	if pts.size() < 2:
		return
	var lung := 0.0
	for i in range(1, pts.size()):
		lung += pts[i - 1].distance_to(pts[i])
	var linea := Line2D.new()
	linea.name = "LineaRossa"
	linea.width = 5.0
	linea.default_color = Color(0.78, 0.08, 0.06)
	linea.joint_mode = Line2D.LINE_JOINT_ROUND
	linea.begin_cap_mode = Line2D.LINE_CAP_ROUND
	linea.end_cap_mode = Line2D.LINE_CAP_ROUND
	linea.z_index = 20
	adv.room.add_child(linea)
	# the plane: a silhouette seen from above, its nose to the right (+x)
	var aereo := Polygon2D.new()
	aereo.polygon = PackedVector2Array([Vector2(16, 0), Vector2(10, -3), Vector2(3, -3), Vector2(-2, -18),
		Vector2(-7, -18), Vector2(-5, -3), Vector2(-12, -3), Vector2(-15, -8), Vector2(-18, -8),
		Vector2(-17, 0), Vector2(-18, 8), Vector2(-15, 8), Vector2(-12, 3), Vector2(-5, 3), Vector2(-7, 18),
		Vector2(-2, 18), Vector2(3, 3), Vector2(10, 3)])
	aereo.color = Color(0.93, 0.91, 0.86)
	aereo.z_index = 21
	var bordo := Line2D.new()
	bordo.points = aereo.polygon
	bordo.closed = true
	bordo.width = 1.5
	bordo.default_color = Color(0.2, 0.17, 0.12)
	aereo.add_child(bordo)
	adv.room.add_child(aereo)
	var disegna := func(f: float) -> void:
		var resto := f * lung
		var fatti := PackedVector2Array([pts[0]])
		var testa := pts[0]
		var verso := (pts[1] - pts[0]).normalized()
		for i in range(1, pts.size()):
			var d := pts[i - 1].distance_to(pts[i])
			verso = (pts[i] - pts[i - 1]).normalized()
			if resto >= d:
				resto -= d
				testa = pts[i]
				fatti.append(testa)
			else:
				testa = pts[i - 1] + verso * resto
				fatti.append(testa)
				break
		linea.points = fatti
		aereo.position = testa
		aereo.rotation = verso.angle()
	if adv.fast or adv.skipping or secs <= 0.0:
		disegna.call(1.0)
		return
	disegna.call(0.0)
	var t := create_tween()
	t.tween_method(disegna, 0.0, 1.0, secs)
	await _attendi(t)
