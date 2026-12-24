class_name ConfettiOverlay
extends Control

const PALETTE: Array[Color] = [
	Color("#ffcf88"),
	Color("#99f1d4"),
	Color("#ffabc3"),
	Color("#b6caff"),
	Color("#ffd54f"),
	Color("#d8b4fe"),
]

var _particles: Array[Dictionary] = []
var _celebrating: bool = false
var _burst_timer: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func burst(origin_ratio: Vector2 = Vector2(0.5, 0.32), count: int = 48) -> void:
	var view_size: Vector2 = size if size.x > 10.0 and size.y > 10.0 else Vector2(1152.0, 648.0)
	var origin: Vector2 = Vector2(view_size.x * origin_ratio.x, view_size.y * origin_ratio.y)
	for _i in count:
		var angle: float = randf_range(-PI * 0.92, -PI * 0.08)
		var speed: float = randf_range(210.0, 580.0)
		_particles.append({
			"pos": origin + Vector2(randf_range(-18.0, 18.0), randf_range(-10.0, 10.0)),
			"vel": Vector2.from_angle(angle) * speed,
			"rot": randf_range(0.0, TAU),
			"rot_speed": randf_range(-9.0, 9.0),
			"w": randf_range(7.0, 13.0),
			"h": randf_range(4.0, 8.0),
			"color": PALETTE[randi() % PALETTE.size()],
			"life": 0.0,
			"max_life": randf_range(2.2, 3.6),
			"flutter_phase": randf_range(0.0, TAU),
		})
	set_process(true)
	queue_redraw()


func start_celebration() -> void:
	_celebrating = true
	_burst_timer = 1.2
	burst(Vector2(0.24, 0.38), 36)
	burst(Vector2(0.76, 0.38), 36)
	burst(Vector2(0.50, 0.24), 28)
	set_process(true)


func stop_celebration() -> void:
	_celebrating = false


func clear() -> void:
	_celebrating = false
	_particles.clear()
	set_process(false)
	queue_redraw()


func is_celebrating() -> bool:
	return _celebrating


func get_particle_count() -> int:
	return _particles.size()


func _process(delta: float) -> void:
	if _celebrating:
		_burst_timer -= delta
		if _burst_timer <= 0.0:
			_burst_timer = 1.25
			burst(Vector2(randf_range(0.18, 0.82), randf_range(0.20, 0.36)), 22)

	var keep: Array[Dictionary] = []
	var max_y: float = (size.y if size.y > 10.0 else 648.0) + 60.0
	for p in _particles:
		var life: float = float(p["life"]) + delta
		var max_life: float = float(p["max_life"])
		if life >= max_life:
			continue
		var vel: Vector2 = p["vel"]
		vel.y += 420.0 * delta
		vel *= maxf(0.0, 1.0 - 0.85 * delta)
		var pos: Vector2 = p["pos"]
		var phase: float = float(p["flutter_phase"]) + delta * 6.5
		pos += vel * delta
		pos.x += sin(phase) * 32.0 * delta
		if pos.y > max_y and vel.y > 0.0:
			continue
		p["life"] = life
		p["vel"] = vel
		p["pos"] = pos
		p["rot"] = float(p["rot"]) + float(p["rot_speed"]) * delta
		p["flutter_phase"] = phase
		keep.append(p)
	_particles = keep

	if _particles.is_empty() and not _celebrating:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	for p in _particles:
		var life_ratio: float = float(p["life"]) / float(p["max_life"])
		var alpha: float = 1.0 - clampf((life_ratio - 0.72) / 0.28, 0.0, 1.0)
		var color: Color = p["color"]
		color.a = alpha
		var w: float = float(p["w"])
		var h: float = float(p["h"]) * maxf(0.22, absf(cos(float(p["flutter_phase"]))))
		draw_set_transform(p["pos"], float(p["rot"]), Vector2.ONE)
		draw_rect(Rect2(-w * 0.5, -h * 0.5, w, h), color, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)