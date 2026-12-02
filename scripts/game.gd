## Autoload "Game": settings shared between menus and matches (saved to user://settings.cfg),
## character catalog, bot roster, map list and input setup.
extends Node

const DEFAULT_PORT := 7777
const SETTINGS_PATH := "user://settings.cfg"
const BUILTIN_MAPS_DIR := "res://scenes/maps"
const CUSTOM_MAPS_DIR := "user://maps"
const RECEIVED_MAPS_DIR := "user://maps_received"
const CATALOG_PATH := "res://characters/catalog.json"
const BOT_NAMES := ["Viper", "Rook", "Nomad", "Spike", "Jinx", "Wraith", "Sarge", "Dusty", "Ember", "Tank", "Gizmo", "Blitz"]

var mode := "solo"          # "solo", "host", "join"
## Animation Editor "Test in game": start on this weapon level (-1 = normal) and return here.
var test_weapon_level := -1
## Test runs (--startlevel=N): everyone, bots included, starts on ladder weapon N (0-based).
var test_start_level := -1
var return_scene := ""
var map_path := "res://scenes/maps/dust2.tscn"
var join_ip := "127.0.0.1"
var port := DEFAULT_PORT
var bot_count := 5
var bot_skill := 1          # 0 easy, 1 normal, 2 hard
## Bots sharpen up as the match goes on (time played and how far up the ladder the leader is).
var difficulty_ramp := true
var player_name := "Player"
var character := "random"   # catalog path or "random"
## Bot roster: [{name, character ("random" or path), skill (-1 = use bot_skill)}]
var bots: Array = []
# match rules (the host's apply to everyone)
var quirk_vote := true        # vote on a bot quirk when a match starts
var cheater_on := true        # an extra bot running the old snap-aim AI
var cheater_name := "Havoc"
var cheater_title := "CHEATER"
var grenade_choice := true    # players may pick their grenade (off: everyone gets a random one)
var grenade := "random"       # your pick: random | frag | plasma
var overkill := true          # kill someone enough times and they come after you
var gore := 2                 # 0 off, 1 blood, 2 full (head pops and gibs); yours only
var allow_small := true       # characters the locker / random picks may use
var allow_big := true
# your nameplate: a title under your name and its colour
var player_title := ""
var plate_color := 0
const PLATE_COLORS := [Color(1, 1, 1), Color(1.0, 0.66, 0.13), Color(0.45, 0.85, 1.0), Color(0.5, 1.0, 0.45),
	Color(1.0, 0.4, 0.4), Color(0.85, 0.55, 1.0), Color(1.0, 0.9, 0.35), Color(1.0, 0.55, 0.8)]
var mouse_sens := 0.0025
var fov := 80.0
## Audio out. On Linux ALSA the default device is often an HDMI output while the speakers sit on
## the analog/USB card, which sounds like the game has no audio at all.
var audio_device := "Default"
var audio_db := 0.0
var music_db := -14.0
var _music: AudioStreamPlayer
var _music_track := ""
var last_error := ""
var autotest := ""
var autotest_time := 0.0
## Party, at /root/Game/Party (see party.gd).
var party: Party
## Tests: --party=host|join, --partysize=N (host starts once N are in), --quitafter=S.
var party_test := ""
var party_size := 2

var _catalog: Array = []

func _ready() -> void:
	_setup_input()
	load_settings()
	apply_audio()
	_setup_music()
	# every button in every menu clicks
	get_tree().node_added.connect(_on_node_added)
	party = Party.new()
	party.name = "Party"
	add_child(party)
	for a in OS.get_cmdline_user_args():
		if a == "--autosolo": autotest = "solo"
		elif a == "--autohost": autotest = "host"
		elif a == "--autojoin": autotest = "join"
		elif a.begins_with("--bots="): bot_count = int(a.substr(7))
		elif a.begins_with("--name="): player_name = a.substr(7)
		elif a.begins_with("--time="): autotest_time = float(a.substr(7))
		elif a.begins_with("--ip="): join_ip = a.substr(5)
		elif a.begins_with("--map="): map_path = a.substr(6)
		elif a.begins_with("--speed="): Engine.time_scale = float(a.substr(8))
		elif a.begins_with("--startlevel="): test_start_level = int(a.substr(13))
		elif a.begins_with("--party="): party_test = a.substr(8)
		elif a.begins_with("--partysize="): party_size = int(a.substr(12))
		elif a.begins_with("--quitafter="):
			get_tree().create_timer(float(a.substr(12)), true, false, true).timeout.connect(func() -> void: get_tree().quit())

# ---------------------------------------------------------------- settings

func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		player_name = cf.get_value("player", "name", player_name)
		character = cf.get_value("player", "character", character)
		mouse_sens = cf.get_value("player", "mouse_sens", mouse_sens)
		fov = cf.get_value("player", "fov", fov)
		bot_count = cf.get_value("match", "bot_count", bot_count)
		bot_skill = cf.get_value("match", "bot_skill", bot_skill)
		difficulty_ramp = cf.get_value("match", "difficulty_ramp", difficulty_ramp)
		map_path = cf.get_value("match", "map", map_path)
		join_ip = cf.get_value("net", "ip", join_ip)
		port = cf.get_value("net", "port", port)
		bots = cf.get_value("bots", "roster", [])
		# "Havoc" is the cheater's name now; the old 4th default bot becomes Spike
		for b in bots:
			if b is Dictionary and String(b.get("name", "")).to_lower() == "havoc":
				b["name"] = "Spike"
		audio_device = cf.get_value("audio", "device", audio_device)
		audio_db = cf.get_value("audio", "volume_db", audio_db)
		music_db = cf.get_value("audio", "music_db", music_db)
		binds = cf.get_value("keys", "binds", {})
		quirk_vote = cf.get_value("rules", "quirk_vote", quirk_vote)
		cheater_on = cf.get_value("rules", "cheater_on", cheater_on)
		cheater_name = cf.get_value("rules", "cheater_name", cheater_name)
		cheater_title = cf.get_value("rules", "cheater_title", cheater_title)
		grenade_choice = cf.get_value("rules", "grenade_choice", grenade_choice)
		overkill = cf.get_value("rules", "overkill", overkill)
		allow_small = cf.get_value("rules", "allow_small", allow_small)
		allow_big = cf.get_value("rules", "allow_big", allow_big)
		grenade = cf.get_value("player", "grenade", grenade)
		gore = cf.get_value("player", "gore", gore)
		player_title = cf.get_value("player", "title", player_title)
		plate_color = cf.get_value("player", "plate_color", plate_color)
	ensure_bot_roster(12)
	apply_binds()

func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("player", "name", player_name)
	cf.set_value("player", "character", character)
	cf.set_value("player", "mouse_sens", mouse_sens)
	cf.set_value("player", "fov", fov)
	cf.set_value("match", "bot_count", bot_count)
	cf.set_value("match", "bot_skill", bot_skill)
	cf.set_value("match", "difficulty_ramp", difficulty_ramp)
	cf.set_value("match", "map", map_path)
	cf.set_value("net", "ip", join_ip)
	cf.set_value("net", "port", port)
	cf.set_value("bots", "roster", bots)
	cf.set_value("audio", "device", audio_device)
	cf.set_value("audio", "volume_db", audio_db)
	cf.set_value("audio", "music_db", music_db)
	cf.set_value("keys", "binds", binds)
	cf.set_value("rules", "quirk_vote", quirk_vote)
	cf.set_value("rules", "cheater_on", cheater_on)
	cf.set_value("rules", "cheater_name", cheater_name)
	cf.set_value("rules", "cheater_title", cheater_title)
	cf.set_value("rules", "grenade_choice", grenade_choice)
	cf.set_value("rules", "overkill", overkill)
	cf.set_value("rules", "allow_small", allow_small)
	cf.set_value("rules", "allow_big", allow_big)
	cf.set_value("player", "grenade", grenade)
	cf.set_value("player", "gore", gore)
	cf.set_value("player", "title", player_title)
	cf.set_value("player", "plate_color", plate_color)
	cf.save(SETTINGS_PATH)

# ---------------------------------------------------------------- music

## Ambience per map (res://audio/music); anything else gets the frost one.
const MAP_MUSIC := {"dust2": "desert", "beaver_creek": "woods", "snark_pit": "sewers"}

func _setup_music() -> void:
	if AudioServer.get_bus_index("Music") < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, "Music")
		AudioServer.set_bus_send(i, "Master")
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), music_db)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), music_db <= -40.0)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)

func _on_node_added(n: Node) -> void:
	if n is BaseButton:
		var b := n as BaseButton
		b.mouse_entered.connect(func() -> void:
			if not b.disabled: Sfx.play(self, "ui_hover", Vector3.ZERO, 1.0, true, -14.0))
		b.pressed.connect(func() -> void: Sfx.play(self, "ui_select", Vector3.ZERO, 1.0, true, -8.0))

func set_music_volume(db: float) -> void:
	music_db = db
	var i := AudioServer.get_bus_index("Music")
	AudioServer.set_bus_volume_db(i, db)
	AudioServer.set_bus_mute(i, db <= -40.0)

## Loops `track` (a file in res://audio/music without .ogg); keeps playing if it already is.
func play_music(track: String) -> void:
	if _music == null or (track == _music_track and _music.playing):
		return
	var path := "res://audio/music/%s.ogg" % track
	if not ResourceLoader.exists(path):
		return
	var st: AudioStreamOggVorbis = load(path)
	st.loop = true
	_music_track = track
	_music.stream = st
	_music.play()

func music_for_map(path: String) -> String:
	for k in MAP_MUSIC:
		if path.contains(k):
			return MAP_MUSIC[k]
	return "frost"

## Applies the saved output device and master volume.
func apply_audio() -> void:
	if audio_device != "" and AudioServer.get_output_device_list().has(audio_device):
		AudioServer.set_output_device(audio_device)
	else:
		audio_device = "Default"
	AudioServer.set_bus_volume_db(0, audio_db)

func ensure_bot_roster(n: int) -> void:
	while bots.size() < n:
		var i := bots.size()
		bots.append({"name": BOT_NAMES[i % BOT_NAMES.size()], "character": "random", "skill": -1})

# ---------------------------------------------------------------- characters

## Models that failed to load this session (e.g. a broken import); skipped everywhere.
var bad_characters := {}

func catalog() -> Array:
	if _catalog.is_empty() and FileAccess.file_exists(CATALOG_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
		if parsed is Array:
			for e in parsed:
				if ResourceLoader.exists(e["path"]):
					_catalog.append(e)
	return _catalog

func random_character() -> String:
	var c := catalog().filter(func(e): return not bad_characters.has(e["path"]) and size_allowed(e["path"]))
	if c.is_empty():
		c = catalog().filter(func(e): return not bad_characters.has(e["path"]))
	return c[randi() % c.size()]["path"] if not c.is_empty() else ""

## Catalog fields with defaults: franchise (else the old category), gender male | female |
## unknown, size small | normal | large.
func char_entry(path: String) -> Dictionary:
	for e in catalog():
		if e["path"] == path:
			return e
	return {}

func char_size(path: String) -> String:
	return String(char_entry(path).get("size", "normal"))

func char_gender(path: String) -> String:
	return String(char_entry(path).get("gender", "unknown"))

func char_franchise(path: String) -> String:
	var e := char_entry(path)
	return String(e.get("franchise", e.get("category", "Other")))

## "Large Fem", "Normal Male", "Small Unknown"...
func char_tag(path: String) -> String:
	return "%s %s" % [char_size(path).capitalize(), {"male": "Male", "female": "Fem"}.get(char_gender(path), "Unknown")]

## Small / big skins can be banned (locker): random picks skip them, and a banned pick of yours
## is swapped for an allowed one when the match starts.
func size_allowed(path: String) -> bool:
	var s := char_size(path)
	return not ((s == "small" and not allow_small) or (s == "large" and not allow_big))

## Your character for this session: a "random" pick stays the same until you change it (so the
## menu and your party see one character, not a new one every refresh).
var _session_pick := ""
var _session_for := ""
func my_character() -> String:
	if character != "random":
		return resolve_character(character)
	if _session_for != character or _session_pick == "":
		_session_pick = resolve_character(character)
		_session_for = character
	return _session_pick

func resolve_character(c: String) -> String:
	if c == "" or c == "random" or not ResourceLoader.exists(c) or not size_allowed(c):
		return random_character()
	return c

func character_name(path: String) -> String:
	for e in catalog():
		if e["path"] == path:
			return e["name"]
	return "Random" if path == "random" else path.get_file().get_basename()

# ---------------------------------------------------------------- maps

## [{name, path, custom}] — built-in scenes plus maps made in the map editor.
func list_maps() -> Array:
	var out := []
	for f in ResourceLoader.list_directory(BUILTIN_MAPS_DIR):
		if f.ends_with(".tscn") or f.ends_with(".scn"):
			out.append({"name": f.get_basename().capitalize(), "path": BUILTIN_MAPS_DIR.path_join(f), "custom": false})
	DirAccess.make_dir_recursive_absolute(CUSTOM_MAPS_DIR)
	for d in DirAccess.get_directories_at(CUSTOM_MAPS_DIR):
		var p := CUSTOM_MAPS_DIR.path_join(d).path_join("map.json")
		if FileAccess.file_exists(p):
			var data = JSON.parse_string(FileAccess.get_file_as_string(p))
			var nm: String = data.get("name", d) if data is Dictionary else d
			out.append({"name": nm + "  (custom)", "path": p, "custom": true})
	return out

static func is_custom_map(path: String) -> bool:
	return path.ends_with(".json")

# ---------------------------------------------------------------- input

func _add_action(action: String, keys: Array = [], mouse_buttons: Array = []) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)
	for b in mouse_buttons:
		var mb := InputEventMouseButton.new()
		mb.button_index = b
		InputMap.action_add_event(action, mb)

## The controls Options lets you rebind, in the order it lists them:
## [action, label, default keys, default mouse buttons]. Pause stays on Esc.
const BINDABLE := [
	["move_forward", "Move forward", [KEY_W, KEY_UP], []],
	["move_back", "Move back", [KEY_S, KEY_DOWN], []],
	["move_left", "Move left", [KEY_A, KEY_LEFT], []],
	["move_right", "Move right", [KEY_D, KEY_RIGHT], []],
	["jump", "Jump", [KEY_SPACE], []],
	["sprint", "Sprint", [KEY_SHIFT], []],
	["crouch", "Crouch", [KEY_CTRL, KEY_C], []],
	["fire", "Fire", [], [MOUSE_BUTTON_LEFT]],
	["aim", "Aim / grab", [], [MOUSE_BUTTON_RIGHT]],
	["reload", "Reload", [KEY_R], []],
	["melee", "Melee", [KEY_V], []],
	["grenade", "Grenade", [KEY_G], []],
	["flashlight", "Flashlight", [KEY_F], []],
	["scoreboard", "Scores", [KEY_TAB], []],
]
## Your rebinds: action -> {"key": physical keycode} or {"mouse": button index}.
var binds := {}

func _setup_input() -> void:
	for b in BINDABLE:
		_add_action(b[0], b[2], b[3])
	_add_action("pause", [KEY_ESCAPE])

## Put your saved rebinds into the input map.
func apply_binds() -> void:
	for action in binds:
		if InputMap.has_action(action):
			_set_bind(action, binds[action])

func _set_bind(action: String, d: Dictionary) -> void:
	InputMap.action_erase_events(action)
	if d.has("key"):
		var ev := InputEventKey.new()
		ev.physical_keycode = int(d["key"])
		InputMap.action_add_event(action, ev)
	elif d.has("mouse"):
		var mb := InputEventMouseButton.new()
		mb.button_index = int(d["mouse"])
		InputMap.action_add_event(action, mb)

## Rebind an action to a key press or mouse button (replaces its old keys). Saved.
func rebind(action: String, ev: InputEvent) -> void:
	var d := {}
	if ev is InputEventKey:
		var k := ev as InputEventKey
		d = {"key": k.physical_keycode if k.physical_keycode != 0 else k.keycode}
	elif ev is InputEventMouseButton:
		d = {"mouse": (ev as InputEventMouseButton).button_index}
	else:
		return
	binds[action] = d
	_set_bind(action, d)
	save_settings()

func reset_binds() -> void:
	binds.clear()
	for b in BINDABLE:
		InputMap.action_erase_events(b[0])
		_add_action(b[0], b[2], b[3])
	save_settings()

## What an action is bound to, for display ("W", "Mouse 1", ...).
func bind_text(action: String) -> String:
	var evs := InputMap.action_get_events(action)
	if evs.is_empty():
		return "-"
	var parts := []
	for ev in evs.slice(0, 2):
		if ev is InputEventKey:
			var k := ev as InputEventKey
			var code := DisplayServer.keyboard_get_keycode_from_physical(k.physical_keycode) if k.physical_keycode != 0 else k.keycode
			parts.append(OS.get_keycode_string(code))
		elif ev is InputEventMouseButton:
			var mb := (ev as InputEventMouseButton).button_index
			parts.append({MOUSE_BUTTON_LEFT: "Mouse 1", MOUSE_BUTTON_RIGHT: "Mouse 2", MOUSE_BUTTON_MIDDLE: "Mouse 3",
				MOUSE_BUTTON_WHEEL_UP: "Wheel up", MOUSE_BUTTON_WHEEL_DOWN: "Wheel down"}.get(mb, "Mouse %d" % mb))
	return " / ".join(parts)