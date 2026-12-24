extends RefCounted


func test_solo_rank_tiers() -> Variant:
	var cases := [
		[0, 0, "Warming Up", false],
		[5, 1, "Word Sprout", false],
		[15, 2, "Fold Explorer", true],
		[30, 3, "Word Weaver", true],
		[50, 4, "Fold Master", true],
		[80, 5, "Word Legend!", true],
	]
	for entry in cases:
		var score: int = int(entry[0])
		var r := WordScorer.get_solo_rank(score)
		if int(r["tier"]) != int(entry[1]):
			return "Score %d expected tier %d, got %d" % [score, int(entry[1]), int(r["tier"])]
		if str(r["title"]) != str(entry[2]):
			return "Score %d expected title %s, got %s" % [score, str(entry[2]), str(r["title"])]
		if bool(r["is_win"]) != bool(entry[3]):
			return "Score %d expected is_win=%s, got %s" % [score, str(entry[3]), str(r["is_win"])]
	return true


func test_multiplayer_tally_unique_and_duplicates() -> Variant:
	var words := {
		"p1": PackedStringArray(["cat", "cats", "folds", "cat"]), # shared: cat(1)+cats(2), unique: folds(3*2=6) => 9
		"p2": PackedStringArray(["cat", "cats", "folding"]), # shared: cat(1)+cats(2), unique: folding(5*4=20) => 23
		"p3": PackedStringArray(["cat"]), # shared: cat(1) => 1
	}
	var tally := WordScorer.tally_multiplayer_round(words, 3)
	var players: Dictionary = tally["players"]
	if int(players["p1"]["score"]) != 9:
		return "Expected p1 score 9, got %d" % int(players["p1"]["score"])
	if int(players["p2"]["score"]) != 23:
		return "Expected p2 score 23, got %d" % int(players["p2"]["score"])
	if int(players["p3"]["score"]) != 1:
		return "Expected p3 score 1, got %d" % int(players["p3"]["score"])
	if (players["p1"]["duplicate_words"] as PackedStringArray) != PackedStringArray(["cat", "cats"]):
		return "Expected p1 duplicate_words=[cat, cats]"
	var standings: PackedStringArray = tally["standings_order"]
	var reveal: PackedStringArray = tally["reveal_order"]
	if standings != PackedStringArray(["p2", "p1", "p3"]):
		return "Standings mismatch: %s" % str(standings)
	if reveal != PackedStringArray(["p3", "p1", "p2"]):
		return "Reveal order mismatch: %s" % str(reveal)
	var winners: PackedStringArray = tally["winner_ids"]
	if winners != PackedStringArray(["p2"]) or bool(tally["is_tie"]):
		return "Expected sole winner p2, got %s" % str(winners)

	var timeline: Array = tally["word_timeline"] as Array
	var order := PackedStringArray()
	for entry in timeline:
		order.append(str((entry as Dictionary)["word"]))
	if order != PackedStringArray(["cat", "cats", "folds", "folding"]):
		return "Timeline order mismatch: %s" % str(order)
	var best_word: Dictionary = tally["best_word"] as Dictionary
	if str(best_word.get("word", "")) != "folding" or int(best_word.get("multiplier", 0)) != 4 or int(best_word.get("points", 0)) != 20:
		return "Unexpected best_word: %s" % str(best_word)
	return true


func test_multiplayer_tally_tie_and_score_duplicates() -> Variant:
	var words := {
		"a": PackedStringArray(["cat", "foldable"]), # shared 1 + unique 8-letter (6*6=36) = 37
		"b": PackedStringArray(["cat", "outplays"]), # shared 1 + unique 8-letter (6*6=36) = 37
	}
	var tally_cancel := WordScorer.tally_multiplayer_round(words, 3, false)
	if not bool(tally_cancel["is_tie"]) or int(tally_cancel["best_score"]) != 36:
		return "Expected tie at 36 pts when duplicates canceled, got %s" % str(tally_cancel)
	var tally_default := WordScorer.tally_multiplayer_round(words, 3, true)
	if not bool(tally_default["is_tie"]) or int(tally_default["best_score"]) != 37:
		return "Expected tie at 37 pts with shared 1x scoring, got %d" % int(tally_default["best_score"])
	var solo_tally := WordScorer.tally_multiplayer_round({"only": PackedStringArray(["foldable"])}, 3)
	if int(solo_tally["best_score"]) != 18:
		return "Expected 1-player room score 18 (3x length only, no 2x unique), got %d" % int(solo_tally["best_score"])
	return true


func test_winner_positions_symmetric_and_spaced() -> Variant:
	for count in range(1, 5):
		var pts := HollowStage.compute_winner_positions(count)
		if pts.size() != count:
			return "Count %d returned %d positions" % [count, pts.size()]
		var sum_x := 0.0
		for i in count:
			if absf(pts[i].z - 11.75) > 0.001:
				return "Expected z=11.75, got %f" % pts[i].z
			sum_x += pts[i].x
			if i > 0 and pts[i].x - pts[i - 1].x < 1.0:
				return "Winners too close for count %d" % count
		if absf(sum_x) > 0.001:
			return "Winner positions not centered for count %d" % count
	return true


func test_reusable_ui_components_smoke() -> Variant:
	var crown := WinnerCrown.new()
	crown.size = Vector2(32, 24)
	crown.set_animated(true)
	crown.set_animated(false)
	crown.free()

	var confetti := ConfettiOverlay.new()
	confetti.size = Vector2(1152, 648)
	confetti.burst(Vector2(0.5, 0.3), 12)
	if confetti.get_particle_count() != 12:
		confetti.free()
		return "Expected 12 confetti particles"
	confetti.start_celebration()
	if not confetti.is_celebrating():
		confetti.free()
		return "Expected celebrating state true"
	confetti.clear()
	if confetti.get_particle_count() != 0 or confetti.is_celebrating():
		confetti.free()
		return "Expected clear() to reset confetti"
	confetti.free()

	var toast := EventToast.new()
	toast.show_event("Pip joined!", Color("#ffcf88"), 1.0)
	if toast.get_child_count() != 1:
		toast.free()
		return "Expected 1 toast item"
	toast.clear_all()
	if toast.get_child_count() != 0:
		toast.free()
		return "Expected clear_all() to remove toasts"
	toast.free()

	var toast_scene := load("res://scenes/shared/event_toast.tscn") as PackedScene
	var toast_inst := toast_scene.instantiate()
	if toast_inst == null:
		return "event_toast.tscn failed to instantiate"
	toast_inst.free()

	var cd := RoundCountdownOverlay.new()
	if cd.is_running():
		cd.free()
		return "Countdown should start idle"
	cd.cancel()
	cd.free()

	var cd_scene := load("res://scenes/shared/countdown_overlay.tscn") as PackedScene
	var cd_inst := cd_scene.instantiate()
	if cd_inst == null or not cd_inst.has_node("Center/NumberLabel"):
		if cd_inst != null:
			cd_inst.free()
		return "countdown_overlay.tscn missing expected nodes"
	cd_inst.free()

	var row := RevealRow.new()
	row.setup("p1", "Pip", Color("#ffcf88"), PackedStringArray(["fold"]), PackedStringArray(["cat"]))
	row.set_final_standing(1, 5, true)
	if row.final_score != 5:
		row.free()
		return "Expected row final_score=5"
	row.setup_for_live_reveal("p1", "Pip", Color("#ffcf88"), 36)
	row.add_revealed_word("foldable", 36, 6, true, 0.1)
	if row.running_score != 36 or row.running_word_count != 1:
		row.free()
		return "RevealRow live accumulation failed"
	row.free()

	var row_scene := load("res://scenes/host/reveal_row.tscn") as PackedScene
	var row_inst := row_scene.instantiate()
	if row_inst == null or not row_inst.has_node("Margin/VBox/TopRow/Crown") or not row_inst.has_node("Margin/VBox/TopRow/ScoreLabel") or not row_inst.has_node("Margin/VBox/TopRow/DeltaLabel") or not row_inst.has_node("Margin/VBox/GrowthBar"):
		if row_inst != null:
			row_inst.free()
		return "reveal_row.tscn missing expected nodes"
	row_inst.free()

	var host_scene := load("res://scenes/host/host_game.tscn") as PackedScene
	var host_inst := host_scene.instantiate()
	var spot_base := "SafeMargin/Stack/Layout/Stage/Results/SummaryPanel/Margin/Summary/WordSpotlight/Margin/VBox"
	if host_inst == null or not host_inst.has_node(spot_base + "/WordRow/WordLabel") or not host_inst.has_node(spot_base + "/WordRow/MultBadge") or not host_inst.has_node(spot_base + "/WordRow/PointsLabel"):
		if host_inst != null:
			host_inst.free()
		return "host_game.tscn missing WordSpotlight nodes"
	host_inst.free()
	return true