extends Node

enum Role {
	NONE,
	HOST,
	PLAYER,
}

signal connection_state_changed(state: String, detail: String)
signal room_created(room_code: String, join_url: String)
signal joined_room(room_code: String, player_id: String, waiting_for_next_round: bool)
signal room_state_synced(state: Dictionary)
signal player_joined(player_id: String, display_name: String, tint: Color, face_image: Image)
signal player_updated(player_id: String, display_name: String, tint: Color, face_image: Image)
signal player_left(player_id: String, display_name: String)
signal player_reconnecting(player_id: String, display_name: String)
signal player_reconnected(player_id: String, display_name: String)
signal round_started(board: BoardData, round_num: int, round_seconds: int, starts_at_ms: int, ends_at_ms: int, server_time_ms: int)
signal fold_updated(side: int, folded: bool, folded_sides: Array, player_id: String)
signal word_result_received(word: String, accepted: bool, reason: String, score: int, word_count: int)
signal player_count_updated(player_id: String, word_count: int, word: String)
signal round_reveal_started(results: Dictionary)
signal round_ended
signal round_results_received(results: Dictionary)
signal room_closed(reason: String)
signal server_error(code: String, message: String)

const DEFAULT_PROD_WS := "wss://wordfold-api.josephsmithberger.com/ws"
const DEFAULT_LOCAL_WS := "ws://127.0.0.1:8080/ws"
const PING_INTERVAL_SEC := 25.0
const RECONNECT_DELAYS := [1.0, 2.0, 4.0, 8.0]
const MAX_FACE_DIM := 96
const ROOM_CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

var role: Role = Role.NONE
var room_code: String = ""
var host_token: String = ""
var player_id: String = ""
var reconnect_token: String = ""
var public_client_url: String = "https://wordfold.josephsmithberger.com"
var pending_join_room_code: String = ""
var room_phase: String = "lobby"
var waiting_for_next_round: bool = false
var players: Dictionary = {} # player_id -> {id, name, color, face_image, connected, joined_mid_round, total_score, word_count}
var player_order: Array[String] = []
var current_board: BoardData = null
var current_round: int = 0
var current_round_seconds: int = 90
var current_fold_scope: String = "personal"
var current_starts_at_ms: int = 0
var current_ends_at_ms: int = 0
var last_results: Dictionary = {}
var my_round_words: PackedStringArray = PackedStringArray()
var server_time_offset_ms: float = 0.0

var _ws: WebSocketPeer = null
var _connected: bool = false
var _hello_received: bool = false
var _ping_timer: float = 0.0
var _reconnect_timer: float = 0.0
var _reconnect_attempt: int = 0
var _waiting_to_reconnect: bool = false
var _manual_close: bool = false
var _pending_action: Dictionary = {}
var _server_url_override: String = ""
var _initial_room_consumed: bool = false
var _last_profile: CharacterProfile = null


func _ready() -> void:
	set_process(true)


func set_server_url_override(url: String) -> void:
	_server_url_override = url.strip_edges()


func is_online() -> bool:
	return role != Role.NONE


func is_online_host() -> bool:
	return role == Role.HOST


func is_online_player() -> bool:
	return role == Role.PLAYER


func is_socket_connected() -> bool:
	return _connected and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func get_server_url() -> String:
	if not _server_url_override.is_empty():
		return _server_url_override

	for arg in OS.get_cmdline_args():
		if arg.begins_with("--server="):
			var val := arg.substr(9).strip_edges()
			if not val.is_empty():
				return val
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server="):
			var val := arg.substr(9).strip_edges()
			if not val.is_empty():
				return val

	if OS.has_feature("web"):
		var host := str(JavaScriptBridge.get_interface("window").location.hostname).to_lower()
		if host == "localhost" or host == "127.0.0.1":
			return DEFAULT_LOCAL_WS
		return DEFAULT_PROD_WS

	var env_url := OS.get_environment("WORDFOLD_SERVER_URL").strip_edges()
	if not env_url.is_empty():
		return env_url

	return DEFAULT_LOCAL_WS if OS.is_debug_build() else DEFAULT_PROD_WS


func consume_initial_room_code() -> String:
	if _initial_room_consumed:
		return ""
	_initial_room_consumed = true

	var raw := ""
	if OS.has_feature("web"):
		raw = _web_query_param("room")
	if raw.is_empty():
		for arg in OS.get_cmdline_args():
			if arg.begins_with("--room="):
				raw = arg.substr(7)
				break
	if raw.is_empty():
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--room="):
				raw = arg.substr(7)
				break

	var clean := sanitize_room_code(raw)
	if clean.length() == 4:
		pending_join_room_code = clean
		return clean
	return ""


static func sanitize_room_code(raw: String) -> String:
	var upper := raw.strip_edges().to_upper()
	var out := ""
	for i in upper.length():
		var ch := upper[i]
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			out += ch
			if out.length() >= 4:
				break
	return out


func _web_query_param(key: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var location: JavaScriptObject = JavaScriptBridge.get_interface("window").location
	var query: JavaScriptObject = JavaScriptBridge.create_object("URLSearchParams", location.search)
	var values: JavaScriptObject = query.getAll(key)
	if values.length == 0 or str(values["0"]).is_empty():
		var fragment := str(location.hash).trim_prefix("#")
		if "?" in fragment:
			fragment = fragment.get_slice("?", 1)
		values = JavaScriptBridge.create_object("URLSearchParams", fragment).getAll(key)
	return str(values["0"]).strip_edges() if values.length > 0 else ""


static func encode_face_png_base64(img: Image) -> String:
	if img == null or img.is_empty():
		return ""
	var copy := img.duplicate() as Image
	if copy.get_width() > MAX_FACE_DIM or copy.get_height() > MAX_FACE_DIM:
		var scale_f := float(MAX_FACE_DIM) / float(maxi(copy.get_width(), copy.get_height()))
		var tw := maxi(1, int(roundf(float(copy.get_width()) * scale_f)))
		var th := maxi(1, int(roundf(float(copy.get_height()) * scale_f)))
		copy.resize(tw, th, Image.INTERPOLATE_BILINEAR)
	if copy.get_format() != Image.FORMAT_RGBA8:
		copy.convert(Image.FORMAT_RGBA8)
	var bytes := copy.save_png_to_buffer()
	if bytes.is_empty():
		return ""
	return Marshalls.raw_to_base64(bytes)


static func decode_face_png_base64(b64: String) -> Image:
	if b64.is_empty():
		return null
	var raw := Marshalls.base64_to_raw(b64)
	if raw.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(raw) != OK:
		return null
	return img


static func build_config_dict(config: BoardConfig) -> Dictionary:
	if config == null:
		return {}
	return {
		"gridSize": config.grid_size,
		"roundSeconds": config.round_seconds,
		"minWordLength": config.min_word_length,
		"foldEnabled": config.fold_enabled,
		"foldPermanent": config.fold_permanent,
		"foldScope": "shared" if config.fold_scope == BoardConfig.FoldScope.SHARED else "personal",
		"foldSize": config.fold_size,
	}


static func _parse_timeline_entry(raw: Dictionary) -> Dictionary:
	var owners := PackedStringArray()
	var raw_owners: Variant = raw.get("owners", [])
	if raw_owners is Array or raw_owners is PackedStringArray:
		for o in raw_owners:
			owners.append(str(o))
	var word_str := str(raw.get("word", "")).to_lower()
	var length_val := int(raw.get("length", word_str.length()))
	var owner_count := int(raw.get("ownerCount", raw.get("owner_count", owners.size())))
	var is_unique := bool(raw.get("isUnique", raw.get("is_unique", owner_count == 1)))
	var is_shared := bool(raw.get("isShared", raw.get("is_shared", owner_count > 1)))
	var base_pts := int(raw.get("basePoints", raw.get("base_points", WordScorer.base_points_for_length(length_val))))
	var lmult := int(raw.get("lengthMult", raw.get("length_mult", WordScorer.length_multiplier(length_val))))
	var umult := int(raw.get("uniqueMult", raw.get("unique_mult", 1 if is_shared else 2)))
	var mult := int(raw.get("multiplier", lmult * umult))
	var pts := int(raw.get("points", base_pts * mult))
	var tier := str(raw.get("tier", "shared" if is_shared else ("epic" if length_val >= 8 else ("long" if length_val >= 6 else "unique"))))
	return {
		"word": word_str,
		"owners": owners,
		"owner_count": owner_count,
		"is_unique": is_unique,
		"is_shared": is_shared,
		"length": length_val,
		"base_points": base_pts,
		"length_mult": lmult,
		"unique_mult": umult,
		"multiplier": mult,
		"points": pts,
		"tier": tier,
	}


static func round_highlights(results: Dictionary) -> String:
	var lines := PackedStringArray()
	var record: Variant = results.get("sessionRecord")
	if record is Dictionary:
		var names := PackedStringArray(record.get("names", []))
		var holder := names[0] if names.size() == 1 else "%d players" % names.size()
		var title := "New session best!" if results.get("newRecord", false) else "Session best"
		lines.append("%s · %s · %d pts" % [title, holder, int(record.get("score", 0))])
	var missed := str(results.get("missedLongest", ""))
	if not missed.is_empty():
		lines.append("Longest missed word · %s" % missed.to_upper())
	return "\n".join(lines)


static func build_tally_from_results(results: Dictionary) -> Dictionary:
	var raw_players: Dictionary = results.get("players", {}) as Dictionary
	var players_out: Dictionary = {}
	var words_for_fallback: Dictionary = {}
	for raw_pid in raw_players:
		var pid := str(raw_pid)
		var info: Dictionary = raw_players[raw_pid] as Dictionary
		var unique := PackedStringArray()
		var dups := PackedStringArray()
		var all_words := PackedStringArray()
		for w in (info.get("uniqueWords", []) as Array):
			unique.append(str(w))
		for w in (info.get("duplicateWords", []) as Array):
			dups.append(str(w))
		for w in (info.get("words", []) as Array):
			all_words.append(str(w))
		words_for_fallback[pid] = all_words
		var word_scores_out: Dictionary = {}
		var raw_ws: Variant = info.get("wordScores", info.get("word_scores", {}))
		if raw_ws is Dictionary:
			for raw_w in (raw_ws as Dictionary):
				var ws_val: Variant = (raw_ws as Dictionary)[raw_w]
				if ws_val is Dictionary:
					var wsd := ws_val as Dictionary
					word_scores_out[str(raw_w).to_lower()] = {
						"base_points": int(wsd.get("basePoints", wsd.get("base_points", 0))),
						"length_mult": int(wsd.get("lengthMult", wsd.get("length_mult", 1))),
						"unique_mult": int(wsd.get("uniqueMult", wsd.get("unique_mult", 1))),
						"multiplier": int(wsd.get("multiplier", 1)),
						"points": int(wsd.get("points", 0)),
						"is_unique": bool(wsd.get("isUnique", wsd.get("is_unique", false))),
					}
		players_out[pid] = {
			"score": int(info.get("score", 0)),
			"words": all_words,
			"unique_words": unique,
			"duplicate_words": dups,
			"word_scores": word_scores_out,
			"longest_word": str(info.get("longestWord", "")),
			"rank": int(info.get("rank", 1)),
			"is_winner": bool(info.get("isWinner", false)),
			"total_score": int(info.get("totalScore", info.get("score", 0))),
		}

	var standings := PackedStringArray()
	for pid in (results.get("standingsOrder", []) as Array):
		standings.append(str(pid))
	var reveal := PackedStringArray()
	for pid in (results.get("revealOrder", []) as Array):
		reveal.append(str(pid))
	var winners := PackedStringArray()
	for pid in (results.get("winnerIds", []) as Array):
		winners.append(str(pid))

	var timeline: Array[Dictionary] = []
	var best_word: Dictionary = {}
	var has_timeline := results.has("wordTimeline") and results["wordTimeline"] is Array
	if has_timeline:
		for raw_entry in (results["wordTimeline"] as Array):
			if raw_entry is Dictionary:
				timeline.append(_parse_timeline_entry(raw_entry as Dictionary))
		var raw_bw: Variant = results.get("bestWord", null)
		if raw_bw is Dictionary and not (raw_bw as Dictionary).is_empty():
			best_word = _parse_timeline_entry(raw_bw as Dictionary)
	else:
		var fallback_src: Dictionary = {}
		var raw_wbp: Variant = results.get("wordsByPlayer", null)
		if raw_wbp is Dictionary and not (raw_wbp as Dictionary).is_empty():
			fallback_src = raw_wbp as Dictionary
		else:
			fallback_src = words_for_fallback
		if not fallback_src.is_empty():
			var synth := WordScorer.tally_multiplayer_round(fallback_src, 3, true)
			timeline = synth["word_timeline"] as Array[Dictionary]
			best_word = synth["best_word"] as Dictionary
			var synth_players: Dictionary = synth["players"] as Dictionary
			for pid in players_out:
				if (players_out[pid]["word_scores"] as Dictionary).is_empty() and synth_players.has(pid):
					players_out[pid]["word_scores"] = synth_players[pid]["word_scores"]

	return {
		"players": players_out,
		"standings_order": standings,
		"reveal_order": reveal,
		"best_score": int(results.get("bestScore", 0)),
		"winner_ids": winners,
		"is_tie": bool(results.get("isTie", winners.size() > 1)),
		"word_timeline": timeline,
		"best_word": best_word,
		"highlights": round_highlights(results),
	}


func get_round_remaining_seconds() -> float:
	if current_ends_at_ms <= 0:
		return 0.0
	var now_server_ms := float(Time.get_ticks_msec()) + server_time_offset_ms
	var rem_ms := float(current_ends_at_ms) - now_server_ms
	return clampf(rem_ms / 1000.0, 0.0, float(maxi(1, current_round_seconds)))


func has_round_started_on_server() -> bool:
	if current_starts_at_ms <= 0:
		return true
	var now_server_ms := float(Time.get_ticks_msec()) + server_time_offset_ms
	return now_server_ms >= float(current_starts_at_ms)


func host_create_room(config: BoardConfig = null) -> void:
	_reset_state()
	role = Role.HOST
	_manual_close = false
	_pending_action = {
		"type": "create_room",
		"syncReveal": true,
		"config": build_config_dict(config),
	}
	_ensure_connected()


func host_start_round(config: BoardConfig = null) -> void:
	if role != Role.HOST:
		return
	var msg := {
		"type": "start_round",
		"hostToken": host_token,
	}
	if config != null:
		msg["config"] = build_config_dict(config)
	_send_json(msg)


func host_complete_reveal() -> void:
	if is_online_host() and room_phase == "revealing":
		_send_json({"type": "reveal_complete", "round": current_round})


func host_end_round() -> void:
	if role != Role.HOST:
		return
	_send_json({
		"type": "end_round",
		"hostToken": host_token,
	})


func player_join_room(code: String, profile: CharacterProfile) -> void:
	var clean_code := sanitize_room_code(code)
	if clean_code.length() != 4:
		server_error.emit("invalid_room", "Enter a 4-letter room code.")
		return
	_last_profile = profile
	var existing_token := reconnect_token if (role == Role.PLAYER and room_code == clean_code) else ""
	role = Role.PLAYER
	room_code = clean_code
	_manual_close = false
	var payload := {
		"type": "join_room",
		"roomCode": clean_code,
		"name": profile.display_name,
		"color": "#" + profile.body_color.to_html(false),
	}
	var face_b64 := encode_face_png_base64(profile.face_image)
	if not face_b64.is_empty():
		payload["face"] = face_b64
	if not existing_token.is_empty():
		payload["reconnectToken"] = existing_token
	_pending_action = payload
	_ensure_connected()


func send_toggle_fold(side: int) -> void:
	if role != Role.PLAYER:
		return
	_send_json({
		"type": "toggle_fold",
		"side": side,
	})


func send_submit_word(path: PackedInt32Array) -> void:
	if role != Role.PLAYER:
		return
	var path_arr: Array[int] = []
	for idx in path:
		path_arr.append(idx)
	_send_json({
		"type": "submit_word",
		"path": path_arr,
	})


func leave_room() -> void:
	_manual_close = true
	_waiting_to_reconnect = false
	_pending_action.clear()
	if is_socket_connected():
		_send_json({"type": "leave_room"})
	_close_socket()
	_reset_state()


func _reset_state() -> void:
	role = Role.NONE
	room_code = ""
	host_token = ""
	player_id = ""
	reconnect_token = ""
	room_phase = "lobby"
	waiting_for_next_round = false
	players.clear()
	player_order.clear()
	current_board = null
	current_round = 0
	current_round_seconds = 90
	current_fold_scope = "personal"
	current_starts_at_ms = 0
	current_ends_at_ms = 0
	last_results.clear()
	my_round_words.clear()
	_reconnect_attempt = 0


func _ensure_connected() -> void:
	if is_socket_connected():
		if _hello_received and not _pending_action.is_empty():
			var action := _pending_action.duplicate(true)
			_pending_action.clear()
			_send_json(action)
		return
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		return
	_connect_socket()


func _connect_socket() -> void:
	_close_socket()
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1048576 # Host reconnect can include eight face images.
	_ws.outbound_buffer_size = 131072
	_connected = false
	_hello_received = false
	_ping_timer = 0.0
	var url := get_server_url()
	var detail := "Connecting…" if _reconnect_attempt == 0 else ("Server offline — retrying…" if _reconnect_attempt >= 2 else "Reconnecting…")
	connection_state_changed.emit("reconnecting", detail)
	var err := _ws.connect_to_url(url)
	if err != OK:
		_ws = null
		connection_state_changed.emit("disconnected", "Offline")
		if role != Role.NONE and not _manual_close:
			_schedule_reconnect()


func _close_socket() -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	_connected = false
	_hello_received = false


func _schedule_reconnect() -> void:
	if _manual_close or role == Role.NONE:
		return
	var delay: float = float(RECONNECT_DELAYS[mini(_reconnect_attempt, RECONNECT_DELAYS.size() - 1)])
	_reconnect_attempt += 1
	_reconnect_timer = delay
	_waiting_to_reconnect = true
	var detail := "Server offline — retrying…" if _reconnect_attempt >= 2 else "Reconnecting…"
	connection_state_changed.emit("reconnecting", detail)


func _send_json(payload: Dictionary) -> void:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_ws.send_text(JSON.stringify(payload))


func _process(delta: float) -> void:
	if _waiting_to_reconnect:
		_reconnect_timer -= delta
		if _reconnect_timer <= 0.0:
			_waiting_to_reconnect = false
			_connect_socket()
		return

	if _ws == null:
		return

	_ws.poll()
	var state := _ws.get_ready_state()
	match state:
		WebSocketPeer.STATE_OPEN:
			if not _connected:
				_connected = true
				_reconnect_attempt = 0
				_ping_timer = 0.0
				connection_state_changed.emit("connected", "Online")
			while _ws.get_available_packet_count() > 0:
				var raw := _ws.get_packet().get_string_from_utf8()
				_handle_raw_message(raw)
			_ping_timer += delta
			if _ping_timer >= PING_INTERVAL_SEC:
				_ping_timer = 0.0
				_send_json({"type": "ping"})
		WebSocketPeer.STATE_CLOSED:
			_ws = null
			_connected = false
			_hello_received = false
			connection_state_changed.emit("disconnected", "Disconnected")
			if not _manual_close and role != Role.NONE:
				_schedule_reconnect()


func _sync_server_clock(server_time_val: Variant) -> void:
	if server_time_val == null:
		return
	var st := float(server_time_val)
	if st > 0.0:
		server_time_offset_ms = st - float(Time.get_ticks_msec())


func _handle_raw_message(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var msg := parsed as Dictionary
	var msg_type := str(msg.get("type", ""))
	if msg.has("serverTime"):
		_sync_server_clock(msg["serverTime"])

	match msg_type:
		"hello":
			_hello_received = true
			if msg.has("publicClientUrl"):
				var pub := str(msg["publicClientUrl"]).strip_edges()
				if not pub.is_empty():
					public_client_url = pub
			if not _pending_action.is_empty():
				var action := _pending_action.duplicate(true)
				_pending_action.clear()
				_send_json(action)
			elif role == Role.HOST and not room_code.is_empty() and not host_token.is_empty():
				_send_json({
					"type": "reconnect_host",
					"roomCode": room_code,
					"hostToken": host_token,
				})
			elif role == Role.PLAYER and not room_code.is_empty() and not reconnect_token.is_empty():
				var payload := {
					"type": "join_room",
					"roomCode": room_code,
					"reconnectToken": reconnect_token,
				}
				if _last_profile != null:
					payload["name"] = _last_profile.display_name
					payload["color"] = "#" + _last_profile.body_color.to_html(false)
				_send_json(payload)

		"pong":
			pass

		"room_created":
			room_code = str(msg.get("roomCode", ""))
			host_token = str(msg.get("hostToken", ""))
			var join_url := str(msg.get("joinUrl", ""))
			room_created.emit(room_code, join_url)

		"joined_room":
			room_code = str(msg.get("roomCode", room_code))
			player_id = str(msg.get("playerId", ""))
			reconnect_token = str(msg.get("reconnectToken", reconnect_token))
			waiting_for_next_round = bool(msg.get("waitingForNextRound", false))
			pending_join_room_code = ""
			if _last_profile != null:
				_last_profile.display_name = str(msg.get("name", _last_profile.display_name))
			joined_room.emit(room_code, player_id, waiting_for_next_round)

		"room_state":
			var previous_phase := room_phase
			var previous_round := current_round
			_apply_room_state(msg)
			room_state_synced.emit(msg)
			if room_phase == "results" and previous_phase != "results" and not last_results.is_empty():
				round_results_received.emit(last_results)
			elif room_phase == "revealing":
				if is_online_host() and not last_results.is_empty():
					host_complete_reveal()
				elif previous_phase != "revealing":
					round_ended.emit()
			elif room_phase == "playing" and current_board != null and current_round != previous_round:
				round_started.emit(current_board, current_round, current_round_seconds, current_starts_at_ms, current_ends_at_ms, int(msg.get("serverTime", 0)))

		"player_joined":
			var pdict := msg.get("player", {}) as Dictionary
			var entry := _upsert_player(pdict)
			player_joined.emit(entry["id"], entry["name"], entry["color"], entry["face_image"])

		"player_updated":
			var pdict := msg.get("player", {}) as Dictionary
			var entry := _upsert_player(pdict)
			player_updated.emit(entry["id"], entry["name"], entry["color"], entry["face_image"])

		"player_left":
			var pid := str(msg.get("playerId", ""))
			var pname := str(msg.get("name", pid))
			players.erase(pid)
			player_order.erase(pid)
			player_left.emit(pid, pname)

		"player_reconnecting":
			var pid := str(msg.get("playerId", ""))
			var pname := str(msg.get("name", pid))
			if players.has(pid):
				players[pid]["connected"] = false
			player_reconnecting.emit(pid, pname)

		"player_reconnected":
			var pid := str(msg.get("playerId", ""))
			var pname := str(msg.get("name", pid))
			if players.has(pid):
				players[pid]["connected"] = true
			player_reconnected.emit(pid, pname)

		"round_started":
			room_phase = "playing"
			waiting_for_next_round = false
			current_round = int(msg.get("round", current_round + 1))
			current_round_seconds = int(msg.get("roundSeconds", 90))
			current_starts_at_ms = int(msg.get("startsAt", 0))
			current_ends_at_ms = int(msg.get("endsAt", 0))
			var bdict := msg.get("board", {}) as Dictionary
			current_fold_scope = str(bdict.get("foldScope", "personal"))
			current_board = BoardData.from_network_dict(bdict)
			my_round_words.clear()
			last_results.clear()
			round_started.emit(current_board, current_round, current_round_seconds, current_starts_at_ms, current_ends_at_ms, int(msg.get("serverTime", 0)))

		"fold_updated":
			var side := int(msg.get("side", msg.get("corner", -1)))
			var folded := bool(msg.get("folded", false))
			var folded_sides := msg.get("foldedSides", []) as Array
			var pid := str(msg.get("playerId", ""))
			if current_board != null and side >= 0 and side < 4:
				if current_fold_scope == "shared" or pid == player_id:
					current_board.folded_sides[side] = folded
			fold_updated.emit(side, folded, folded_sides, pid)

		"word_result":
			var word := str(msg.get("word", ""))
			var accepted := bool(msg.get("accepted", false))
			var reason := str(msg.get("reason", ""))
			var pts := int(msg.get("score", 0))
			var wc := int(msg.get("wordCount", 0))
			if accepted and not word.is_empty() and not my_round_words.has(word):
				my_round_words.append(word)
			word_result_received.emit(word, accepted, reason, pts, wc)

		"player_count_update":
			var pid := str(msg.get("playerId", ""))
			var wc := int(msg.get("wordCount", 0))
			if players.has(pid):
				players[pid]["word_count"] = wc
			player_count_updated.emit(pid, wc, str(msg.get("word", "")))

		"round_reveal":
			room_phase = "revealing"
			round_reveal_started.emit(msg)

		"round_ended":
			room_phase = "revealing"
			round_ended.emit()

		"round_results":
			room_phase = "results"
			last_results = msg.duplicate(true)
			round_results_received.emit(last_results)

		"room_closed":
			var reason := str(msg.get("reason", "closed"))
			_manual_close = true
			_waiting_to_reconnect = false
			_close_socket()
			_reset_state()
			room_closed.emit(reason)

		"error":
			var code := str(msg.get("code", "error"))
			var message := str(msg.get("message", code))
			server_error.emit(code, message)


func _apply_room_state(msg: Dictionary) -> void:
	room_code = str(msg.get("roomCode", room_code))
	room_phase = str(msg.get("phase", "lobby"))
	current_round = int(msg.get("round", 0))
	current_round_seconds = int(msg.get("roundSeconds", 90))
	current_starts_at_ms = int(msg.get("startsAt", 0))
	current_ends_at_ms = int(msg.get("endsAt", 0))
	waiting_for_next_round = bool(msg.get("waitingForNextRound", false))
	var cfg := msg.get("config", {}) as Dictionary
	current_fold_scope = str(cfg.get("foldScope", "personal"))

	players.clear()
	player_order.clear()
	for raw_p in (msg.get("players", []) as Array):
		if raw_p is Dictionary:
			_upsert_player(raw_p as Dictionary)

	if msg.has("board") and msg["board"] is Dictionary:
		current_board = BoardData.from_network_dict(msg["board"] as Dictionary)
	else:
		current_board = null

	if msg.has("myWords") and msg["myWords"] is Array:
		my_round_words.clear()
		for w in (msg["myWords"] as Array):
			my_round_words.append(str(w))

	if msg.has("lastResults") and msg["lastResults"] is Dictionary:
		last_results = (msg["lastResults"] as Dictionary).duplicate(true)


func _upsert_player(pdict: Dictionary) -> Dictionary:
	var pid := str(pdict.get("id", ""))
	var pname := str(pdict.get("name", pid))
	var col_str := str(pdict.get("color", "#ffcf88"))
	var tint := Color.from_string(col_str, Color("#ffcf88"))
	var face_img: Image = null
	if pdict.has("face"):
		face_img = decode_face_png_base64(str(pdict["face"]))
	elif players.has(pid):
		face_img = players[pid]["face_image"] as Image

	var entry := {
		"id": pid,
		"name": pname,
		"color": tint,
		"face_image": face_img,
		"connected": bool(pdict.get("connected", true)),
		"joined_mid_round": bool(pdict.get("joinedMidRound", false)),
		"total_score": int(pdict.get("totalScore", 0)),
		"word_count": int(pdict.get("wordCount", 0)),
	}
	players[pid] = entry
	if not player_order.has(pid):
		player_order.append(pid)
	return entry
