## Party: get friends together in the menu, then the leader starts a match and everyone goes in
## together. Lives at /root/Game/Party so it survives scene changes and exists on every peer.
##
## The leader opens a small lobby on Game.port and friends join it by IP. PLAY tells everyone
## to go, closes the lobby, and the leader hosts the match on the same port; the others join it a
## moment later. When the match is left, everyone lands back in the menu and the party regroups:
## the leader reopens the lobby and the members reconnect to it.
##
## Joining an IP that's in a match (a party mid-game, or anyone hosting) gets you into that match.
class_name Party
extends Node

signal changed                      # roster / role / state changed: menus redraw
signal message(text: String, err: bool)

const MAX_MEMBERS := 8
## Members wait this long after "go" before joining, so the leader's match is up.
const JOIN_DELAY := 1.5
## A member back in the menu keeps trying to reach the leader's lobby this long.
const REJOIN_FOR := 25.0
const REJOIN_EVERY := 4.0

enum Role { NONE, LEADER, MEMBER }
var role := Role.NONE
var leader_ip := ""
## peer id -> {"name", "character"}; 1 is the leader. The leader owns it and sends it round.
var members := {}
## Our multiplayer peer is the party lobby (as opposed to a match or nothing).
var in_lobby := false
## Member: the leader is in a match right now (offer to join it).
var leader_in_match := false
var _rejoin_left := 0.0
var _rejoin_t := 0.0
var _manual_join := false
var _starting := false

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	multiplayer.peer_disconnected.connect(_on_peer_gone)

func is_leader() -> bool:
	return role == Role.LEADER

func is_member() -> bool:
	return role == Role.MEMBER

func size() -> int:
	return maxi(1, members.size())

# ---------------------------------------------------------------- actions (menu)

## Leader: open the lobby so friends can join.
func open() -> bool:
	if role != Role.NONE:
		return role == Role.LEADER
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(Game.port, MAX_MEMBERS)
	if err != OK:
		message.emit("Couldn't open a party on port %d (is something else using it?)" % Game.port, true)
		return false
	multiplayer.multiplayer_peer = peer
	role = Role.LEADER
	in_lobby = true
	leader_in_match = false
	members = {1: _me()}
	changed.emit()
	return true

## Join a friend's party (or their match) by IP.
func join(ip: String) -> void:
	leave(true)
	role = Role.MEMBER
	leader_ip = ip.strip_edges()
	_manual_join = true
	_rejoin_left = 0.0
	_connect()
	message.emit("Joining %s..." % leader_ip, false)

## Leave the party (or close it, as leader: everyone else is dropped).
func leave(quiet: bool = false) -> void:
	_close_peer()
	role = Role.NONE
	members.clear()
	leader_in_match = false
	_rejoin_left = 0.0
	_manual_join = false
	if not quiet:
		message.emit("Left the party", false)
	changed.emit()

## Leader: everyone into a match. Alone (no party) the menu plays offline instead.
func start_match() -> void:
	if role != Role.LEADER or _starting:
		return
	_starting = true
	cl_go.rpc()
	# let "go" reach everyone before the lobby closes
	await get_tree().create_timer(0.3).timeout
	_close_peer()
	_starting = false
	Game.mode = "host"
	get_tree().change_scene_to_file("res://scenes/world.tscn")

## Member: the leader is mid-match, go join it.
func join_match() -> void:
	if role != Role.MEMBER:
		return
	_close_peer()
	_go_join()

## Called by the menu when it opens: regroup after a match.
func on_menu() -> void:
	_starting = false
	if role == Role.LEADER and not in_lobby:
		role = Role.NONE
		if not open():
			role = Role.NONE
		else:
			members = {1: _me()}
			message.emit("Party lobby open again", false)
	elif role == Role.MEMBER and not in_lobby:
		_manual_join = false
		_rejoin_left = REJOIN_FOR
		_rejoin_t = 0.5
		message.emit("Rejoining the party...", false)
	elif in_lobby:
		_send_me()
	changed.emit()

## Your name or look changed in the menu: tell the party.
func refresh_me() -> void:
	if in_lobby:
		_send_me()

# ---------------------------------------------------------------- lobby networking

var _test_left := false
func _process(delta: float) -> void:
	if role == Role.LEADER and not _test_left and _in_match() and OS.has_environment("PARTY_LEAVE_AFTER"):
		_test_left = true
		get_tree().create_timer(float(OS.get_environment("PARTY_LEAVE_AFTER")), true, false, true).timeout.connect(func() -> void:
			print("[party] leader leaving the match")
			var s := get_tree().current_scene
			if s and s.has_method("leave"):
				s.leave())
	if role == Role.MEMBER and not in_lobby and _rejoin_left > 0.0 and _in_menu():
		_rejoin_left -= delta
		_rejoin_t -= delta
		if _rejoin_t <= 0.0:
			_rejoin_t = REJOIN_EVERY
			_connect()
		if _rejoin_left <= 0.0 and not in_lobby:
			message.emit("Couldn't reach the party leader at %s" % leader_ip, true)

func _connect() -> void:
	_close_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(leader_ip, Game.port)
	if err != OK:
		message.emit("Couldn't connect to %s (error %d)" % [leader_ip, err], true)
		return
	multiplayer.multiplayer_peer = peer
	in_lobby = true

func _close_peer() -> void:
	if in_lobby and multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	if in_lobby:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	in_lobby = false

func _on_connected() -> void:
	if not in_lobby or role != Role.MEMBER:
		return
	srv_hello.rpc_id(1, Game.player_name, Game.my_character())

func _on_failed() -> void:
	if not in_lobby or role != Role.MEMBER:
		return
	in_lobby = false
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if _rejoin_left <= 0.0:
		message.emit("Couldn't reach %s" % leader_ip, true)
		role = Role.NONE
		changed.emit()

func _on_server_gone() -> void:
	if not in_lobby or role != Role.MEMBER or _starting:
		return
	in_lobby = false
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	members.clear()
	role = Role.NONE
	message.emit("The party was closed", true)
	changed.emit()

func _on_peer_gone(id: int) -> void:
	# (members dropping off because the match is starting aren't leaving the party)
	if not in_lobby or role != Role.LEADER or _starting:
		return
	if members.has(id):
		message.emit("%s left the party" % members[id].get("name", "?"), false)
		members.erase(id)
		_broadcast()

func _me() -> Dictionary:
	return {"name": Game.player_name, "character": Game.my_character()}

func _send_me() -> void:
	if role == Role.LEADER:
		members[1] = _me()
		_broadcast()
	elif role == Role.MEMBER:
		srv_hello.rpc_id(1, Game.player_name, Game.my_character())

func _broadcast() -> void:
	if Game.party_test != "":
		print("[party] roster: ", members.values().map(func(m): return m["name"]))
	cl_roster.rpc(members)
	changed.emit()

func _in_menu() -> bool:
	var s := get_tree().current_scene
	return s != null and s.has_method("on_party_changed")

func _in_match() -> bool:
	var s := get_tree().current_scene
	return s != null and s.has_method("leave") and s.has_method("near_miss")

func _go_join() -> void:
	if Game.party_test != "":
		print("[party] joining the match at %s" % leader_ip)
	Game.mode = "join"
	Game.join_ip = leader_ip
	get_tree().change_scene_to_file("res://scenes/world.tscn")

## Anyone -> leader (or whoever is at that IP): "I'm here".
@rpc("any_peer", "call_remote", "reliable")
func srv_hello(pname: String, character: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _in_match():
		# they reached a match, not a lobby
		cl_in_match.rpc_id(id)
		return
	if role != Role.LEADER or not in_lobby:
		cl_no_party.rpc_id(id)
		return
	var fresh := not members.has(id)
	if fresh and members.size() >= MAX_MEMBERS:
		cl_no_party.rpc_id(id)
		return
	pname = pname.strip_edges().substr(0, 16)
	members[id] = {"name": pname if pname != "" else "Player%d" % (id % 1000), "character": character}
	if fresh:
		message.emit("%s joined the party" % members[id]["name"], false)
	_broadcast()

@rpc("authority", "call_remote", "reliable")
func cl_roster(roster: Dictionary) -> void:
	if role != Role.MEMBER:
		return
	var was_joining := _manual_join or _rejoin_left > 0.0
	members = roster
	leader_in_match = false
	_rejoin_left = 0.0
	if was_joining:
		message.emit("In %s's party" % members.get(1, {}).get("name", "the"), false)
		_manual_join = false
	changed.emit()

## Leader -> members: the match is starting, follow me in.
@rpc("authority", "call_remote", "reliable")
func cl_go() -> void:
	if role != Role.MEMBER:
		return
	_starting = true
	message.emit("Starting the match...", false)
	_close_peer()
	await get_tree().create_timer(JOIN_DELAY).timeout
	_starting = false
	_go_join()

## The IP we reached is in a match: join it if we asked to, else offer it.
@rpc("any_peer", "call_remote", "reliable")
func cl_in_match() -> void:
	if role != Role.MEMBER:
		return
	_close_peer()
	_rejoin_left = 0.0
	if _manual_join:
		_manual_join = false
		message.emit("They're in a match: joining it", false)
		_go_join()
		return
	leader_in_match = true
	message.emit("Your party is in a match", false)
	changed.emit()

@rpc("any_peer", "call_remote", "reliable")
func cl_no_party() -> void:
	if role != Role.MEMBER:
		return
	_close_peer()
	role = Role.NONE
	members.clear()
	_rejoin_left = 0.0
	message.emit("No party to join at %s" % leader_ip, true)
	changed.emit()

## This machine's LAN address(es) to give friends (IPv4, local network first).
static func share_address() -> String:
	var best := ""
	for a in IP.get_local_addresses():
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			return a
		if best == "":
			best = a
	return best if best != "" else "127.0.0.1"
