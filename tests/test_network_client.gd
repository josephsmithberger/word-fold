extends RefCounted

const NetClientScript := preload("res://scripts/net/net_client.gd")
const RoomQR := preload("res://scripts/core/room_qr.gd")


func test_board_data_from_network_dict() -> Variant:
	var front := []
	var back := []
	for i in 25:
		front.append("A" if i % 2 == 0 else "B")
		back.append("Qu" if i == 0 else "E")
	var payload := {
		"gridSize": 5,
		"seed": 12345,
		"frontLetters": front,
		"backLetters": back,
		"foldEnabled": true,
		"foldSize": 1,
		"foldPermanent": true,
		"foldedSides": [true, false, false, false],
	}
	var board := BoardData.from_network_dict(payload)
	if board.grid_size != 5 or board.seed_value != 12345:
		return "Grid/seed mismatch"
	if not board.fold_permanent or not board.folded_sides[0] or board.folded_sides[1]:
		return "Fold flags mismatch"
	if board.get_letter_at(0) != "Qu":
		return "Expected folded cell 0 to return Qu, got %s" % board.get_letter_at(0)
	if board.get_letter_at(12) != "A":
		return "Expected center cell 12 to return A, got %s" % board.get_letter_at(12)
	return true


func test_face_png_base64_roundtrip() -> Variant:
	var src := FacePatchBuilder.make_default_face(Color("#99f1d4"), 128)
	var b64 := NetClientScript.encode_face_png_base64(src)
	if b64.is_empty():
		return "Expected non-empty base64 string"
	if b64.length() > 48000:
		return "Encoded face exceeds server limit: %d" % b64.length()
	var decoded := NetClientScript.decode_face_png_base64(b64)
	if decoded == null:
		return "Failed to decode PNG base64"
	if decoded.get_width() > 96 or decoded.get_height() > 96:
		return "Expected resized <=96px, got %dx%d" % [decoded.get_width(), decoded.get_height()]
	if decoded.get_pixel(0, 0).a > 0.05:
		return "Expected transparent corner after roundtrip"
	if decoded.get_pixel(decoded.get_width() / 2, decoded.get_height() / 2).a < 0.9:
		return "Expected opaque center after roundtrip"
	return true


func test_build_tally_from_results() -> Variant:
	var results := {
		"players": {
			"p1": {
				"score": 5,
				"words": ["cat", "folding"],
				"uniqueWords": ["folding"],
				"duplicateWords": ["cat"],
				"longestWord": "folding",
				"rank": 1,
				"isWinner": true,
				"totalScore": 12,
			},
			"p2": {
				"score": 0,
				"words": ["cat"],
				"uniqueWords": [],
				"duplicateWords": ["cat"],
				"longestWord": "cat",
				"rank": 2,
				"isWinner": false,
				"totalScore": 4,
			},
		},
		"standingsOrder": ["p1", "p2"],
		"revealOrder": ["p2", "p1"],
		"winnerIds": ["p1"],
		"bestScore": 5,
		"isTie": false,
	}
	var tally := NetClientScript.build_tally_from_results(results)
	if int(tally["best_score"]) != 5 or bool(tally["is_tie"]):
		return "Top-level tally fields mismatch: %s" % str(tally)
	if (tally["standings_order"] as PackedStringArray) != PackedStringArray(["p1", "p2"]):
		return "standings_order mismatch"
	if (tally["reveal_order"] as PackedStringArray) != PackedStringArray(["p2", "p1"]):
		return "reveal_order mismatch"
	if (tally["winner_ids"] as PackedStringArray) != PackedStringArray(["p1"]):
		return "winner_ids mismatch"
	var p1: Dictionary = tally["players"]["p1"]
	if int(p1["score"]) != 5 or (p1["unique_words"] as PackedStringArray) != PackedStringArray(["folding"]):
		return "p1 entry mismatch: %s" % str(p1)
	# Legacy payload without wordTimeline should synthesize timeline and best_word
	var synth_tl: Array = tally.get("word_timeline", []) as Array
	if synth_tl.size() != 2 or str((synth_tl[0] as Dictionary)["word"]) != "cat":
		return "Fallback word_timeline mismatch: %s" % str(synth_tl)
	var synth_bw: Dictionary = tally.get("best_word", {}) as Dictionary
	if str(synth_bw.get("word", "")) != "folding":
		return "Fallback best_word mismatch: %s" % str(synth_bw)

	# Explicit server wordTimeline & bestWord parsing
	results["wordTimeline"] = [
		{"word": "cat", "owners": ["p1", "p2"], "ownerCount": 2, "isUnique": false, "isShared": true, "length": 3, "basePoints": 1, "lengthMult": 1, "uniqueMult": 1, "multiplier": 1, "points": 1, "tier": "shared"},
		{"word": "folding", "owners": ["p1"], "ownerCount": 1, "isUnique": true, "isShared": false, "length": 7, "basePoints": 5, "lengthMult": 2, "uniqueMult": 2, "multiplier": 4, "points": 20, "tier": "long"},
	]
	results["bestWord"] = results["wordTimeline"][1]
	results["players"]["p1"]["wordScores"] = {"folding": {"basePoints": 5, "lengthMult": 2, "uniqueMult": 2, "multiplier": 4, "points": 20, "isUnique": true}}
	var tally_explicit := NetClientScript.build_tally_from_results(results)
	var bw: Dictionary = tally_explicit["best_word"] as Dictionary
	if str(bw.get("word", "")) != "folding" or int(bw.get("multiplier", 0)) != 4 or int(bw.get("points", 0)) != 20:
		return "Explicit best_word mismatch: %s" % str(bw)
	var ws_map: Dictionary = tally_explicit["players"]["p1"]["word_scores"] as Dictionary
	if int((ws_map.get("folding", {}) as Dictionary).get("points", 0)) != 20:
		return "Explicit word_scores mismatch: %s" % str(ws_map)
	return true


func test_room_qr_with_base_url() -> Variant:
	var default_tex := RoomQR.make("M7KP")
	var custom_tex := RoomQR.make("M7KP", "http://localhost:8060")
	var fallback_tex := RoomQR.make("M7KP", "https://this-url-is-way-too-long-to-fit-in-a-version-3-qr-code.example.com/subpath")
	if default_tex == null or custom_tex == null or fallback_tex == null:
		return "RoomQR.make returned null"
	if custom_tex.get_width() != 37 or custom_tex.get_height() != 37:
		return "Unexpected QR dimensions: %dx%d" % [custom_tex.get_width(), custom_tex.get_height()]
	return true


func test_character_creator_autofills_pending_room_code() -> Variant:
	if NetClientScript.sanitize_room_code(" 28ve ") != "28VE":
		return "sanitize_room_code failed for lowercase/whitespace input"
	if NetClientScript.sanitize_room_code("ab-cd12") != "ABCD":
		return "sanitize_room_code failed to strip punctuation and clamp to 4 chars"
	var packed := load("res://scenes/player/character_creator.tscn") as PackedScene
	if packed == null:
		return "Failed to load character_creator.tscn"
	var inst := packed.instantiate()
	var room_input := inst.get_node_or_null("SafeMargin/Stack/Layout/PreviewPane/RoomCodeInput") as LineEdit
	var name_input := inst.get_node_or_null("SafeMargin/Stack/Layout/PreviewPane/NameInput") as LineEdit
	var join_btn := inst.get_node_or_null("SafeMargin/Stack/Layout/PreviewPane/JoinButton") as Button
	var ok := room_input != null and name_input != null and join_btn != null
	if ok:
		var prev_pending: String = str(NetClient.get("pending_join_room_code")) if "pending_join_room_code" in NetClient else ""
		var prev_room: String = str(NetClient.get("room_code")) if "room_code" in NetClient else ""
		if "pending_join_room_code" in NetClient:
			NetClient.set("room_code", "")
			NetClient.set("pending_join_room_code", "28ve")
			var tree := Engine.get_main_loop() as SceneTree
			tree.root.add_child(inst)
			ok = room_input.text == "28VE" and not join_btn.disabled
			if ok:
				name_input.text = "Alex"
				inst.call("_sync_join_state")
				ok = not join_btn.disabled
			tree.root.remove_child(inst)
			NetClient.set("pending_join_room_code", prev_pending)
			NetClient.set("room_code", prev_room)
	inst.free()
	if not ok:
		return "Autofill room code or Join button enable check failed"
	return true

func test_session_highlights() -> Variant:
	var results := {"newRecord": true, "sessionRecord": {"score": 42, "names": ["Pip"]}, "missedLongest": "quilt"}
	var highlights := NetClientScript.round_highlights(results)
	if not highlights.contains("Pip") or not highlights.contains("42 pts") or not highlights.contains("QUILT"):
		return "Missing round highlights"
	if not NetClientScript.round_highlights({"sessionRecord": null, "missedLongest": ""}).is_empty():
		return "Unexpected record or missed word"
	return true
