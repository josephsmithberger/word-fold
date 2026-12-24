class_name CameraFeedView
extends TextureRect

signal photo_taken(image: Image)
signal camera_ready()
signal camera_unavailable(reason: String)

@export var web_capture_max_size := Vector2i(640, 640)
@export_range(1, 60, 1) var web_preview_fps := 15
@export var face_output_size := 256

@onready var _flash_overlay: ColorRect = $FlashOverlay

var _feed: CameraFeed
var _feed_id := -1
var _tex_y: CameraTexture
var _tex_cbcr: CameraTexture
var _tex_rgba: CameraTexture
var _web_preview_accum := 0.0
var _web_started := false
var _web_polling := false
var _web_upload_polling := false
var _native_ready := false
var _last_web_frame: Image
var _watching_feeds := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	flip_h = true
	if OS.has_feature("web"):
		_init_web_js()
	else:
		_start_native_camera()


func _exit_tree() -> void:
	stop_camera()


func stop_camera() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.wordFoldStopCamera && window.wordFoldStopCamera();", true)
		_web_started = false
		_web_polling = false
		_web_upload_polling = false
		return
	if _watching_feeds and CameraServer.camera_feed_added.is_connected(_on_camera_feed_added):
		CameraServer.camera_feed_added.disconnect(_on_camera_feed_added)
	_watching_feeds = false
	if _feed != null:
		_feed.set_active(false)
		_feed = null
	_native_ready = false
	CameraServer.set_monitoring_feeds(false)


func request_web_camera() -> void:
	if not OS.has_feature("web") or _web_polling:
		return
	_web_polling = true
	JavaScriptBridge.eval("window.wordFoldStartCamera && window.wordFoldStartCamera();", true)
	for _i in 240:
		if not is_inside_tree():
			_web_polling = false
			return
		var is_ready := bool(JavaScriptBridge.eval("window.wordFoldCameraReady === true", true))
		if is_ready:
			_web_started = true
			_web_polling = false
			camera_ready.emit()
			return
		var err := str(JavaScriptBridge.eval("window.wordFoldCameraError || \"\"", true))
		if not err.is_empty():
			_web_polling = false
			camera_unavailable.emit(err)
			return
		await get_tree().process_frame
	_web_polling = false
	camera_unavailable.emit("timeout")


func request_web_photo_upload() -> void:
	if not OS.has_feature("web") or _web_upload_polling:
		return
	_web_upload_polling = true
	JavaScriptBridge.eval("window.wordFoldPickPhoto && window.wordFoldPickPhoto();", true)
	for _i in 600:
		if not is_inside_tree():
			_web_upload_polling = false
			return
		var status := str(JavaScriptBridge.eval("window.wordFoldUploadStatus || \"\"", true))
		if status == "ready":
			var data_url := str(JavaScriptBridge.eval("window.wordFoldUploadDataUrl || \"\"", true))
			JavaScriptBridge.eval("window.wordFoldUploadStatus = \"\"; window.wordFoldUploadDataUrl = \"\";", true)
			_web_upload_polling = false
			var img := _decode_data_url(data_url)
			if img != null and not img.is_empty():
				var masked := FacePatchBuilder.crop_and_mask_face(img, face_output_size, false)
				photo_taken.emit(masked)
			return
		if status == "cancelled":
			JavaScriptBridge.eval("window.wordFoldUploadStatus = \"\";", true)
			_web_upload_polling = false
			return
		await get_tree().process_frame
	_web_upload_polling = false


func load_image_file(path: String) -> bool:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return false
	_play_flash()
	var masked := FacePatchBuilder.crop_and_mask_face(img, face_output_size, false)
	photo_taken.emit(masked)
	return true


func is_camera_active() -> bool:
	return _web_started if OS.has_feature("web") else _native_ready


func take_photo() -> void:
	_play_flash()
	var raw := _capture_raw_image()
	if raw == null or raw.is_empty():
		return
	var masked := FacePatchBuilder.crop_and_mask_face(raw, face_output_size, flip_h)
	photo_taken.emit(masked)


func _play_flash() -> void:
	if _flash_overlay == null:
		return
	_flash_overlay.color.a = 0.0
	var tw := create_tween()
	tw.tween_property(_flash_overlay, "color:a", 0.85, 0.05)
	tw.tween_property(_flash_overlay, "color:a", 0.0, 0.2)


func _decode_data_url(data_url: String) -> Image:
	if not data_url.begins_with("data:image"):
		return null
	var comma := data_url.find(",")
	if comma == -1:
		return null
	var bytes := Marshalls.base64_to_raw(data_url.substr(comma + 1))
	var img := Image.new()
	if img.load_png_from_buffer(bytes) == OK:
		return img
	if img.load_jpg_from_buffer(bytes) == OK:
		return img
	if img.load_webp_from_buffer(bytes) == OK:
		return img
	return null


func _capture_raw_image() -> Image:
	if OS.has_feature("web"):
		var max_w := maxi(1, web_capture_max_size.x)
		var max_h := maxi(1, web_capture_max_size.y)
		var data_url := str(JavaScriptBridge.eval(
			"window.wordFoldCapturePng && window.wordFoldCapturePng(%d, %d);" % [max_w, max_h],
			true
		))
		var img := _decode_data_url(data_url)
		return img if img != null else _last_web_frame

	if _native_ready:
		var vp_tex := get_viewport().get_texture()
		if vp_tex != null:
			var vp_img := vp_tex.get_image()
			if vp_img != null and not vp_img.is_empty():
				var rect := get_global_rect()
				var iw := vp_img.get_width()
				var ih := vp_img.get_height()
				var scale_x := float(iw) / maxf(1.0, get_viewport_rect().size.x)
				var scale_y := float(ih) / maxf(1.0, get_viewport_rect().size.y)
				var x := clampi(floori(rect.position.x * scale_x), 0, iw - 1)
				var y := clampi(floori(rect.position.y * scale_y), 0, ih - 1)
				var w := clampi(ceili(rect.size.x * scale_x), 1, iw - x)
				var h := clampi(ceili(rect.size.y * scale_y), 1, ih - y)
				return vp_img.get_region(Rect2i(x, y, w, h))
	return null


func _process(delta: float) -> void:
	if not OS.has_feature("web") or not _web_started:
		return
	var interval := 1.0 / float(clampi(web_preview_fps, 1, 60))
	_web_preview_accum += delta
	if _web_preview_accum < interval:
		return
	_web_preview_accum = fmod(_web_preview_accum, interval)
	_update_web_preview()


func _update_web_preview() -> void:
	var max_w := maxi(1, web_capture_max_size.x)
	var max_h := maxi(1, web_capture_max_size.y)
	var data_url := str(JavaScriptBridge.eval(
		"window.wordFoldCapturePng && window.wordFoldCapturePng(%d, %d);" % [max_w, max_h],
		true
	))
	var img := _decode_data_url(data_url)
	if img == null or img.is_empty():
		return
	_last_web_frame = img
	if texture is ImageTexture and (texture as ImageTexture).get_size() == Vector2(img.get_size()):
		(texture as ImageTexture).update(img)
	else:
		texture = ImageTexture.create_from_image(img)


func _start_native_camera() -> void:
	OS.request_permissions()
	CameraServer.set_monitoring_feeds(true)
	if not CameraServer.camera_feed_added.is_connected(_on_camera_feed_added):
		CameraServer.camera_feed_added.connect(_on_camera_feed_added)
		_watching_feeds = true

	for _i in 30:
		if not is_inside_tree() or _native_ready:
			return
		var feeds := CameraServer.feeds()
		if not feeds.is_empty():
			_activate_native_feed(feeds[0])
			return
		await get_tree().process_frame
	if not _native_ready:
		camera_unavailable.emit("no_camera")


func _on_camera_feed_added(feed_id: int) -> void:
	if _native_ready or not is_inside_tree():
		return
	var feed := CameraServer.get_feed(feed_id)
	if feed != null:
		_activate_native_feed(feed)


func _activate_native_feed(feed: CameraFeed) -> void:
	_feed = feed
	_feed_id = feed.get_id()
	feed.set_active(true)

	var use_ycbcr := _try_set_output(feed, "separate") or _try_set_output(feed, "copy")
	if use_ycbcr:
		_apply_ycbcr_material()
		_tex_y = CameraTexture.new()
		_tex_y.camera_feed_id = _feed_id
		_tex_y.which_feed = CameraServer.FEED_Y_IMAGE
		_tex_y.camera_is_active = true

		_tex_cbcr = CameraTexture.new()
		_tex_cbcr.camera_feed_id = _feed_id
		_tex_cbcr.which_feed = CameraServer.FEED_CBCR_IMAGE
		_tex_cbcr.camera_is_active = true

		var mat := material as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("cbcr_tex", _tex_cbcr)
		texture = _tex_y
	else:
		material = null
		_tex_rgba = CameraTexture.new()
		_tex_rgba.camera_feed_id = _feed_id
		_tex_rgba.which_feed = CameraServer.FEED_RGBA_IMAGE
		_tex_rgba.camera_is_active = true
		texture = _tex_rgba

	_native_ready = true
	camera_ready.emit()


func _apply_ycbcr_material() -> void:
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
uniform sampler2D cbcr_tex;
void fragment() {
	float y = texture(TEXTURE, UV).r;
	vec2 cbcr = texture(cbcr_tex, UV).rg;
	float cb = cbcr.r - 0.5;
	float cr = cbcr.g - 0.5;
	float r = y + 1.402 * cr;
	float g = y - 0.344136 * cb - 0.714136 * cr;
	float b = y + 1.772 * cb;
	COLOR = vec4(clamp(vec3(r, g, b), 0.0, 1.0), 1.0);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	material = mat


func _try_set_output(feed: CameraFeed, output: String) -> bool:
	var formats := feed.get_formats()
	for i in formats.size():
		var params: Dictionary = formats[i]
		if params.is_empty():
			continue
		var merged := params.duplicate(true)
		merged["output"] = output
		if feed.set_format(i, merged):
			return true
	return false


func _init_web_js() -> void:
	JavaScriptBridge.eval("""
	(() => {
		window.wordFoldCameraReady = false;
		window.wordFoldCameraError = "";
		window.wordFoldUploadStatus = "";
		window.wordFoldUploadDataUrl = "";
		window.wordFoldStartCamera = async () => {
			window.wordFoldCameraError = "";
			if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
				window.wordFoldCameraError = "unsupported";
				return;
			}
			let stream;
			try {
				stream = await navigator.mediaDevices.getUserMedia({
					video: { facingMode: "user" },
					audio: false
				});
			} catch (_firstErr) {
				try {
					stream = await navigator.mediaDevices.getUserMedia({ video: true, audio: false });
				} catch (e) {
					window.wordFoldCameraError = (e && e.name) ? e.name : "denied";
					return;
				}
			}
			let video = document.getElementById("wordfold-camera-video");
			if (!video) {
				video = document.createElement("video");
				video.id = "wordfold-camera-video";
				video.playsInline = true;
				video.muted = true;
				video.autoplay = true;
				video.style.display = "none";
				document.body.appendChild(video);
			}
			try {
				video.srcObject = stream;
				await video.play();
				window.wordFoldCameraStream = stream;
				window.wordFoldCameraReady = true;
			} catch (e) {
				if (stream) stream.getTracks().forEach(t => t.stop());
				window.wordFoldCameraError = (e && e.name) ? e.name : "play_failed";
			}
		};
		window.wordFoldStopCamera = () => {
			if (window.wordFoldCameraStream) {
				window.wordFoldCameraStream.getTracks().forEach(t => t.stop());
				window.wordFoldCameraStream = null;
			}
			window.wordFoldCameraReady = false;
		};
		window.wordFoldCapturePng = (maxW, maxH) => {
			const video = document.getElementById("wordfold-camera-video");
			if (!video || !video.videoWidth || !video.videoHeight) return "";
			const vw = video.videoWidth;
			const vh = video.videoHeight;
			const s = Math.min(maxW / vw, maxH / vh, 1.0);
			const tw = Math.max(1, Math.floor(vw * s));
			const th = Math.max(1, Math.floor(vh * s));
			const c = document.createElement("canvas");
			c.width = tw;
			c.height = th;
			const ctx = c.getContext("2d");
			ctx.drawImage(video, 0, 0, tw, th);
			return c.toDataURL("image/png");
		};
		window.wordFoldPickPhoto = () => {
			window.wordFoldUploadStatus = "pending";
			window.wordFoldUploadDataUrl = "";
			const input = document.createElement("input");
			input.type = "file";
			input.accept = "image/*";
			input.capture = "user";
			input.onchange = () => {
				const file = input.files && input.files[0];
				if (!file) { window.wordFoldUploadStatus = "cancelled"; return; }
				const reader = new FileReader();
				reader.onload = () => {
					const img = new Image();
					img.onload = () => {
						const maxD = 512;
						const s = Math.min(maxD / img.width, maxD / img.height, 1.0);
						const c = document.createElement("canvas");
						c.width = Math.max(1, Math.floor(img.width * s));
						c.height = Math.max(1, Math.floor(img.height * s));
						c.getContext("2d").drawImage(img, 0, 0, c.width, c.height);
						window.wordFoldUploadDataUrl = c.toDataURL("image/png");
						window.wordFoldUploadStatus = "ready";
					};
					img.onerror = () => { window.wordFoldUploadStatus = "cancelled"; };
					img.src = reader.result;
				};
				reader.readAsDataURL(file);
			};
			input.oncancel = () => { window.wordFoldUploadStatus = "cancelled"; };
			input.click();
		};
	})();
	""", true)
