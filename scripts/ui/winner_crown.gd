class_name WinnerCrown
extends Control

@export var crown_color: Color = Color("#ffd54f")
@export var outline_color: Color = Color("#3a280a")
@export var gem_color: Color = Color("#ff7aa2")

var _animated: bool = false
var _phase: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(_animated)


func set_animated(active: bool) -> void:
	_animated = active
	if not active:
		_phase = 0.0
	set_process(active)
	queue_redraw()


func _process(delta: float) -> void:
	if not _animated:
		return
	_phase += delta * 4.2
	queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 12.0)
	var h: float = maxf(size.y, 10.0)
	var bob: float = sin(_phase) * (h * 0.09) if _animated else 0.0
	var shimmer: float = 0.5 + 0.5 * sin(_phase * 1.35) if _animated else 0.0

	var pts := PackedVector2Array([
		Vector2(w * 0.10, h * 0.80 + bob),
		Vector2(w * 0.06, h * 0.28 + bob),
		Vector2(w * 0.30, h * 0.52 + bob),
		Vector2(w * 0.50, h * 0.12 + bob),
		Vector2(w * 0.70, h * 0.52 + bob),
		Vector2(w * 0.94, h * 0.28 + bob),
		Vector2(w * 0.90, h * 0.80 + bob),
	])

	var fill: Color = crown_color.lerp(Color.WHITE, shimmer * 0.22)
	draw_colored_polygon(pts, fill)

	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, outline_color, maxf(1.5, h * 0.085), true)

	var band_rect := Rect2(w * 0.11, h * 0.70 + bob, w * 0.78, h * 0.13)
	draw_rect(band_rect, crown_color.darkened(0.16), true)
	draw_rect(band_rect, outline_color, false, maxf(1.2, h * 0.065))

	var dot_r: float = maxf(1.5, h * 0.075)
	draw_circle(Vector2(w * 0.50, h * 0.12 + bob), dot_r * 1.15, gem_color)
	draw_circle(Vector2(w * 0.06, h * 0.28 + bob), dot_r * 0.9, crown_color.lerp(Color.WHITE, 0.5))
	draw_circle(Vector2(w * 0.94, h * 0.28 + bob), dot_r * 0.9, crown_color.lerp(Color.WHITE, 0.5))
	draw_circle(Vector2(w * 0.50, h * 0.59 + bob), dot_r * 0.95, gem_color)
	draw_circle(Vector2(w * 0.27, h * 0.63 + bob), dot_r * 0.72, Color("#99f1d4"))
	draw_circle(Vector2(w * 0.73, h * 0.63 + bob), dot_r * 0.72, Color("#b6caff"))