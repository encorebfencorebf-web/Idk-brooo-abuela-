extends CanvasLayer
## Kontrol sentuh virtual untuk Android (joystick + tombol).
## Dibuat lewat kode supaya scene game asli tidak perlu diubah.
## Tampil hanya saat gameplay (scene di folder WORLD). Di menu, sentuhan tetap normal.

const TAMPILKAN_SELALU := false  # true = tampil juga di menu (menu jadi tidak bisa disentuh, hanya untuk melihat bentuk)
const SKALA_KAMERA := 1.6        # naikkan kalau kamera terasa lambat
const JALUR_KAMERA := "keduanya" # "mouse", "stick" (camera_left/right/up/down), atau "keduanya"
const STICK_PEMBAGI := 20.0      # piksel geser per frame untuk stick penuh
const JOY_RADIUS := 90.0
const JOY_DEADZONE := 0.18
const BASE_TINGGI := 648.0

# anchor "br" = dari pojok kanan bawah, "tc" = dari tengah atas
const TOMBOL: Array = [
	{"label": "FIRE", "action": "use", "anchor": "br", "pos": Vector2(-150, -160), "r": 58.0},
	{"label": "JUMP", "action": "jump", "anchor": "br", "pos": Vector2(-300, -100), "r": 50.0},
	{"label": "USE", "action": "interact", "anchor": "br", "pos": Vector2(-300, -230), "r": 46.0},
	{"label": "RUN", "action": "run", "anchor": "br", "pos": Vector2(-150, -300), "r": 46.0},
	{"label": "CROUCH", "action": "crouch", "anchor": "br", "pos": Vector2(-440, -100), "r": 46.0},
	{"label": "DROP", "action": "drop_item", "anchor": "br", "pos": Vector2(-440, -220), "r": 40.0},
	{"label": "1", "action": "slot_1", "anchor": "tc", "pos": Vector2(-135, 50), "r": 30.0},
	{"label": "2", "action": "slot_2", "anchor": "tc", "pos": Vector2(-45, 50), "r": 30.0},
	{"label": "3", "action": "slot_3", "anchor": "tc", "pos": Vector2(45, 50), "r": 30.0},
	{"label": "4", "action": "slot_4", "anchor": "tc", "pos": Vector2(135, 50), "r": 30.0},
]

var _ui: Control
var _aktif := false
var _skala := 1.0
var _joy_rest := Vector2.ZERO
var _joy_origin := Vector2.ZERO
var _joy_finger := -1
var _joy_vec := Vector2.ZERO
var _look_finger := -1
var _tombol: Array = []
var _kuat := {}
var _stick_baru := false


func _ready() -> void:
	if not (OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()):
		set_process(false)
		set_process_input(false)
		return
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ui = Control.new()
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ui)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.draw.connect(_gambar)
	_ui.resized.connect(_susun)
	_ui.visible = false
	_susun()


func _susun() -> void:
	var ukuran := _ui.size
	if ukuran.x <= 0.0 or ukuran.y <= 0.0:
		ukuran = get_viewport().get_visible_rect().size
	_skala = ukuran.y / BASE_TINGGI
	_joy_rest = Vector2(170.0 * _skala, ukuran.y - 170.0 * _skala)
	var lama := {}
	for t in _tombol:
		lama[t["action"]] = t["finger"]
	_tombol.clear()
	for d in TOMBOL:
		var pos: Vector2 = d["pos"] * _skala
		var pusat: Vector2
		if d["anchor"] == "br":
			pusat = Vector2(ukuran.x + pos.x, ukuran.y + pos.y)
		else:
			pusat = Vector2(ukuran.x * 0.5 + pos.x, pos.y)
		_tombol.append({
			"label": d["label"],
			"action": d["action"],
			"center": pusat,
			"r": float(d["r"]) * _skala,
			"finger": lama.get(d["action"], -1),
		})
	_ui.queue_redraw()


func _process(_delta: float) -> void:
	# Godot mengirim input dari node paling bawah dulu, jadi kita pindah ke posisi terakhir
	var akar := get_tree().root
	if get_index() != akar.get_child_count() - 1:
		akar.move_child.call_deferred(self, -1)
	if JALUR_KAMERA != "mouse" and not _stick_baru:
		for a in ["camera_left", "camera_right", "camera_up", "camera_down"]:
			_kirim(a, false)
	_stick_baru = false
	var main := TAMPILKAN_SELALU or _sedang_main()
	if main != _aktif:
		_aktif = main
		_ui.visible = main
		if not main:
			_lepas_semua()


func _sedang_main() -> bool:
	var cs := get_tree().current_scene
	if cs != null and cs.scene_file_path.contains("/WORLD/"):
		return true
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if not _aktif:
		return
	if event is InputEventMouse:
		# buang mouse palsu hasil sentuhan, supaya joystick tidak ikut memutar kamera
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_sentuh_turun(event.index, event.position)
		else:
			_sentuh_naik(event.index)
	elif event is InputEventScreenDrag:
		_sentuh_geser(event.index, event.position, event.relative)


func _sentuh_turun(idx: int, pos: Vector2) -> void:
	for t in _tombol:
		if t["finger"] == -1 and pos.distance_to(t["center"]) <= t["r"] * 1.2:
			t["finger"] = idx
			_kirim(t["action"], true)
			_ui.queue_redraw()
			return
	var ukuran := _ui.size
	if _joy_finger == -1 and pos.x < ukuran.x * 0.45 and pos.y > ukuran.y * 0.3:
		_joy_finger = idx
		_joy_origin = pos
		_joy_vec = Vector2.ZERO
		_ui.queue_redraw()
		return
	if _look_finger == -1:
		_look_finger = idx


func _sentuh_naik(idx: int) -> void:
	for t in _tombol:
		if t["finger"] == idx:
			t["finger"] = -1
			_kirim(t["action"], false)
	if idx == _joy_finger:
		_joy_finger = -1
		_joy_vec = Vector2.ZERO
		_atur_gerak()
	if idx == _look_finger:
		_look_finger = -1
	_ui.queue_redraw()


func _sentuh_geser(idx: int, pos: Vector2, rel: Vector2) -> void:
	if idx == _joy_finger:
		_joy_vec = ((pos - _joy_origin) / (JOY_RADIUS * _skala)).limit_length(1.0)
		_atur_gerak()
		_ui.queue_redraw()
	elif idx == _look_finger:
		var gerak := rel * SKALA_KAMERA
		if JALUR_KAMERA != "stick":
			var ev := InputEventMouseMotion.new()
			ev.relative = gerak
			ev.screen_relative = gerak
			ev.velocity = gerak * 60.0
			ev.screen_velocity = ev.velocity
			ev.position = _ui.size * 0.5
			ev.global_position = ev.position
			Input.parse_input_event(ev)
		if JALUR_KAMERA != "mouse":
			_stick_kamera(gerak)


func _stick_kamera(gerak: Vector2) -> void:
	_stick_baru = true
	var x := clampf(gerak.x / STICK_PEMBAGI, -1.0, 1.0)
	var y := clampf(gerak.y / STICK_PEMBAGI, -1.0, 1.0)
	_sumbu("camera_left", "camera_right", x)
	_sumbu("camera_up", "camera_down", y)


func _atur_gerak() -> void:
	_sumbu("move_left", "move_right", _joy_vec.x)
	_sumbu("move_up", "move_down", _joy_vec.y)


func _sumbu(neg: String, pos: String, nilai: float) -> void:
	var a := absf(nilai)
	if a < JOY_DEADZONE:
		_kirim(neg, false)
		_kirim(pos, false)
	elif nilai < 0.0:
		_kirim(neg, true, a)
		_kirim(pos, false)
	else:
		_kirim(pos, true, a)
		_kirim(neg, false)


func _kirim(aksi: String, tekan: bool, kuat: float = 1.0) -> void:
	var sebelum: float = _kuat.get(aksi, 0.0)
	var sesudah: float = kuat if tekan else 0.0
	if is_equal_approx(sebelum, sesudah):
		return
	_kuat[aksi] = sesudah
	var ev := InputEventAction.new()
	ev.action = aksi
	ev.pressed = tekan
	ev.strength = sesudah
	Input.parse_input_event(ev)


func _lepas_semua() -> void:
	for t in _tombol:
		t["finger"] = -1
	_joy_finger = -1
	_look_finger = -1
	_joy_vec = Vector2.ZERO
	for aksi in _kuat.keys():
		_kirim(aksi, false)
	_ui.queue_redraw()


func _gambar() -> void:
	var font := ThemeDB.fallback_font
	var pusat := _joy_origin if _joy_finger != -1 else _joy_rest
	var rj := JOY_RADIUS * _skala
	_ui.draw_circle(pusat, rj, Color(1, 1, 1, 0.10))
	_ui.draw_arc(pusat, rj, 0.0, TAU, 48, Color(1, 1, 1, 0.45), 3.0)
	_ui.draw_circle(pusat + _joy_vec * rj, rj * 0.42, Color(1, 1, 1, 0.35))
	for t in _tombol:
		var ditekan: bool = t["finger"] != -1
		var r: float = t["r"]
		var c: Vector2 = t["center"]
		var isi := Color(1.0, 0.85, 0.3, 0.45) if ditekan else Color(0, 0, 0, 0.35)
		_ui.draw_circle(c, r, isi)
		_ui.draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.6), 3.0)
		var fs := int(r * 0.38)
		var teks: String = t["label"]
		var ukuran_teks := font.get_string_size(teks, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		_ui.draw_string(font, c + Vector2(-ukuran_teks.x * 0.5, ukuran_teks.y * 0.3), teks, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.9))
