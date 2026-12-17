extends CanvasLayer

signal command_pressed(action: StringName)
## Screen-space cockpit and multitouch input for the Android build.

const EXTENT := Vector2(1280.0, 720.0)
const WALK := [
	[&"forward", "↑", "ВПЕРЁД", 156, 520, 94, 82],
	[&"left", "←", "ВЛЕВО", 54, 600, 94, 82],
	[&"back", "↓", "НАЗАД", 156, 610, 94, 82],
	[&"right", "→", "ВПРАВО", 258, 600, 94, 82],
	[&"action", "×", "ИМПУЛЬС", 1148, 598, 108, 94],
	[&"vehicle", "↔", "В МАШИНУ", 912, 604, 104, 88],
	[&"interact", "•", "ЗАДАНИЕ", 1030, 604, 104, 88],
]
const DRIVE := [
	[&"left", "←", "ВЛЕВО", 54, 600, 112, 82],
	[&"right", "→", "ВПРАВО", 181, 600, 112, 82],
	[&"handbrake", "≋", "РУЧНИК", 310, 614, 109, 68],
	[&"brake", "↓", "ТОРМОЗ", 1018, 604, 105, 88],
	[&"accelerate", "↑", "ГАЗ", 1140, 571, 116, 121],
	[&"vehicle", "↔", "ВЫЙТИ", 1020, 510, 100, 79],
	[&"interact", "•", "ЗАДАНИЕ", 1014, 420, 108, 76],
	[&"garage", "◇", "ТЮНИНГ", 1141, 479, 113, 78],
]
const PAUSE := [&"pause", "Ⅱ", "ПАУЗА", 1138, 25, 117, 52]
const CONTINUOUS := [&"forward", &"back", &"left", &"right", &"accelerate", &"brake", &"handbrake"]
const C_INK := Color("#edf2f2")
const C_MUTED := Color("#a6bac0")
const C_ACCENT := Color("#71e1cf")
const C_ALERT := Color("#ffb76d")
const C_PANEL := Color(0.035, 0.058, 0.071, 0.9)
const C_LINE := Color(0.42, 0.59, 0.62, 0.35)

var _view: Control
var _scale := 1.0
var _origin := Vector2.ZERO
var _touch := OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
var _fingers: Dictionary = {}
var _panel_styles: Dictionary = {}
var _wrap_cache: Dictionary = {}
var _state: Dictionary = {
	"in_car": false, "speed": 0.0, "damage": 0.0, "objective": "", "dialogue": "",
	"cash": 0, "wanted": 0, "weather": "", "time": "", "marker_distance": -1.0,
}

func _ready() -> void:
	layer = 12
	process_mode = Node.PROCESS_MODE_ALWAYS
	_view = Control.new()
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_view.draw.connect(_draw_hud)
	get_viewport().size_changed.connect(_resize)
	_resize()

func _exit_tree() -> void:
	_release_all()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_release_all()

func _resize() -> void:
	var vp_size := get_viewport().get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return
	_scale = minf(vp_size.x / EXTENT.x, vp_size.y / EXTENT.y)
	_origin = (vp_size - EXTENT * _scale) * 0.5
	_view.position = _origin
	_view.scale = Vector2.ONE * _scale
	_view.size = EXTENT
	_view.queue_redraw()

func update_status(data: Dictionary) -> void:
	var old_drive := bool(_state.get("in_car", false))
	var changed := false
	for key: String in data:
		var value: Variant = data[key]
		if key == "speed" or key == "damage" or key == "marker_distance" or key == "health":
			value = roundf(float(value))
		elif key == "capture_pressure":
			value = snappedf(float(value), 0.01)
		if _state.get(key) != value:
			_state[key] = value
			changed = true
	if not changed:
		return
	if old_drive != bool(_state.get("in_car", false)):
		_release_all()
	if is_instance_valid(_view):
		_view.queue_redraw()

func _buttons() -> Array:
	var result := DRIVE.duplicate() if bool(_state.get("in_car", false)) else WALK.duplicate()
	result.append(PAUSE)
	return result

func _hit(screen: Vector2, continuous_only: bool = false) -> StringName:
	var p := (screen - _origin) / _scale
	for def: Array in _buttons():
		var action: StringName = def[0]
		if continuous_only and not CONTINUOUS.has(action):
			continue
		if _button_rect(def).has_point(p):
			return action
	return &""

func _button_rect(def: Array) -> Rect2:
	return Rect2(float(def[3]), float(def[4]), float(def[5]), float(def[6]))

func _input(event: InputEvent) -> void:
	if not is_instance_valid(_view):
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and not touch.canceled:
			if not _touch:
				_touch = true
				_view.queue_redraw()
			var action := _hit(touch.position)
			if action != &"":
				_set_finger(touch.index, action)
				get_viewport().set_input_as_handled()
		elif _fingers.has(touch.index):
			_set_finger(touch.index, &"")
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if not _fingers.has(drag.index):
			return
		var active: StringName = _fingers[drag.index]
		if active == &"" or CONTINUOUS.has(active):
			_set_finger(drag.index, _hit(drag.position, true), true)
		get_viewport().set_input_as_handled()

func _emit_action(action: StringName, pressed: bool) -> void:
	if action == &"" or not InputMap.has_action(action):
		return
	# Discrete touch commands survive a full press/release between physics ticks.
	if not CONTINUOUS.has(action) and action != &"pause":
		if pressed:
			command_pressed.emit(action)
		return
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	ev.device = 41
	Input.parse_input_event(ev)

func _set_finger(index: int, action: StringName, keep: bool = false) -> void:
	var previous: StringName = _fingers.get(index, &"")
	if previous == action:
		if action == &"" and not keep:
			_fingers.erase(index)
		return
	var press := action != &"" and not _fingers.values().has(action)
	if action != &"" or keep:
		_fingers[index] = action
	else:
		_fingers.erase(index)
	if previous != &"" and not _fingers.values().has(previous):
		_emit_action(previous, false)
	if press:
		_emit_action(action, true)
	_view.queue_redraw()

func _release_all() -> void:
	var held := _fingers.values()
	_fingers.clear()
	var released: Dictionary = {}
	for action: StringName in held:
		if action != &"" and not released.has(action):
			released[action] = true
			_emit_action(action, false)
	if is_instance_valid(_view):
		_view.queue_redraw()

func _panel(rect: Rect2, color: Color = C_PANEL, border: Color = C_LINE, corner: int = 12) -> void:
	var key := "%s|%s|%d" % [color, border, corner]
	var style: StyleBoxFlat = _panel_styles.get(key)
	if style == null:
		style = StyleBoxFlat.new()
		style.bg_color = color
		style.border_color = border
		style.set_border_width_all(1)
		style.set_corner_radius_all(corner)
		style.anti_aliasing = true
		_panel_styles[key] = style
	_view.draw_style_box(style, rect)

func _text(value: String, p: Vector2, size: int, color: Color = C_INK, width: float = -1.0, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	_view.draw_string(ThemeDB.fallback_font, p, value, align, width, size, color)

func _wrap(value: String, font_size: int, width: float, max_lines: int) -> PackedStringArray:
	var key := "%d:%d:%s" % [font_size, max_lines, value]
	if _wrap_cache.has(key):
		return _wrap_cache[key]
	if _wrap_cache.size() >= 24:
		_wrap_cache.clear()
	var lines := PackedStringArray()
	var buffer := ""
	var words := value.replace("\n", " ").split(" ", false)
	for word: String in words:
		var next := word if buffer.is_empty() else buffer + " " + word
		if ThemeDB.fallback_font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
			buffer = next
		else:
			if not buffer.is_empty():
				lines.append(buffer)
			buffer = word
			if lines.size() >= max_lines:
				lines[max_lines - 1] = lines[max_lines - 1].strip_edges().left(-1) + "…"
				_wrap_cache[key] = lines
				return lines
	if not buffer.is_empty() and lines.size() < max_lines:
		lines.append(buffer)
	_wrap_cache[key] = lines
	return lines

func _draw_hud() -> void:
	var in_car := bool(_state.get("in_car", false))
	var wanted := clampi(int(_state.get("wanted", 0)), 0, 3)
	var objective := str(_state.get("objective", ""))
	var dialogue := str(_state.get("dialogue", ""))
	var weather := str(_state.get("weather", ""))
	var hour := str(_state.get("time", ""))
	var status := hour + ("  /  " if not hour.is_empty() and not weather.is_empty() else "") + weather
	var cash := int(_state.get("cash", 0))
	var distance := float(_state.get("marker_distance", -1.0))

	_panel(Rect2(24, 24, 295, 101))
	_view.draw_rect(Rect2(37, 36, 3, 25), C_ACCENT)
	_text("GTA RUSSIA", Vector2(49, 57), 26)
	_text(status, Vector2(38, 84), 16, C_MUTED, 270)
	_text("%d ₽" % cash, Vector2(38, 109), 19, C_ACCENT)
	for i in range(3):
		_view.draw_circle(Vector2(246 + 23 * i, 101), 5, C_ALERT if i < wanted else C_LINE)
	if wanted > 0:
		_text("РОЗЫСК", Vector2(155, 108), 13, C_ALERT)

	_draw_map()
	_draw_player_status(in_car, wanted)

	if not objective.is_empty():
		var lines := _wrap(objective, 21, 494, 2)
		_panel(Rect2(377, 24, 526, 65 + 25 * maxi(0, lines.size() - 1)))
		_text("ЗАДАНИЕ", Vector2(393, 46), 13, C_ACCENT)
		if distance >= 0.0:
			_text("%.0f м" % distance, Vector2(735, 48), 16, C_ACCENT, 152, HORIZONTAL_ALIGNMENT_RIGHT)
		for i in range(lines.size()):
			_text(lines[i], Vector2(393, 72 + 25 * i), 21, C_INK, 494)

	if not dialogue.is_empty():
		var lines := _wrap(dialogue, 20, 516, 3)
		var height := 39 + 24 * lines.size()
		var top := 488 - height
		_panel(Rect2(362, top, 556, height), Color(0.033, 0.05, 0.06, 0.95), C_LINE)
		_text("ДИАЛОГ", Vector2(382, top + 23), 12, C_ALERT)
		for i in range(lines.size()):
			_text(lines[i], Vector2(382, top + 48 + 24 * i), 20, C_INK, 516)

	if in_car:
		var speed := absf(float(_state.get("speed", 0.0)))
		var damage := clampf(float(_state.get("damage", 0.0)), 0, 100)
		_panel(Rect2(530, 577, 220, 111))
		_text("%03d" % roundi(speed), Vector2(546, 630), 46)
		_text("КМ/Ч", Vector2(675, 626), 14, C_MUTED)
		_text("СОСТОЯНИЕ АВТО", Vector2(546, 652), 12, C_MUTED)
		_view.draw_rect(Rect2(546, 661, 188, 6), Color(0.66, 0.73, 0.75, 0.2))
		_view.draw_rect(Rect2(546, 661, 188 * (1.0 - damage / 100.0), 6), C_ACCENT.lerp(C_ALERT, damage / 100.0))

	if _touch:
		for def: Array in _buttons():
			_draw_control(def)
	else:
		_text("WASD / стрелки   •   E / F   •   Esc", Vector2(22, 693), 14, C_MUTED)

func _draw_map() -> void:
	var panel := Rect2(24, 136, 155, 159)
	_panel(panel)
	_text("СЕВЕРОГРАД", panel.position + Vector2(11, 19), 12, C_MUTED)
	var map := Rect2(panel.position + Vector2(14, 28), Vector2(126, 118))
	_view.draw_rect(map, Color(0.13, 0.20, 0.21, 0.94))
	for i in range(1, 10):
		var x := map.position.x + map.size.x * float(i) / 10.0
		var y := map.position.y + map.size.y * float(i) / 10.0
		_view.draw_line(Vector2(x, map.position.y), Vector2(x, map.end.y), C_LINE, 1.0)
		_view.draw_line(Vector2(map.position.x, y), Vector2(map.end.x, y), C_LINE, 1.0)
	var pos: Vector2 = _state.get("map_player", Vector2.ZERO)
	var goal: Vector2 = _state.get("map_target", Vector2(INF, INF))
	var player := _map_point(pos, map)
	if goal.is_finite():
		var marker := _map_point(goal, map)
		var hue := C_ALERT if _state.get("map_race", false) else C_ACCENT
		_view.draw_line(player, marker, Color(hue, 0.55), 1.8, true)
		_view.draw_circle(marker, 5.0, hue, true, -1.0, true)
	var angle := -float(_state.get("map_heading", 0.0))
	var tip := Vector2(0, -7).rotated(angle)
	var left := Vector2(-4, 5).rotated(angle)
	var right := Vector2(4, 5).rotated(angle)
	_view.draw_colored_polygon(PackedVector2Array([player + tip, player + left, player + right]), C_INK)

func _map_point(world: Vector2, map: Rect2) -> Vector2:
	var fraction := (world + Vector2(180.0, 180.0)) / 360.0
	return map.position + fraction.clamp(Vector2.ZERO, Vector2.ONE) * map.size

func _draw_player_status(in_car: bool, wanted: int) -> void:
	var health := clampf(float(_state.get("health", 100)), 0.0, 100.0)
	var pressure := clampf(float(_state.get("capture_pressure", 0.0)), 0.0, 1.0)
	var combat := bool(_state.get("combat_active", false))
	var next_y := 91.0
	if combat:
		var color := C_ALERT if health <= 30.0 else C_ACCENT
		_panel(Rect2(981, next_y, 275, 94), C_PANEL, C_ALERT)
		_text("СТОЛКНОВЕНИЕ: %d" % int(_state.get("combat_remaining", 0)), Vector2(997, next_y + 24), 15, C_ALERT)
		_text("Здоровье: %d / 100" % roundi(health), Vector2(997, next_y + 52), 17, color)
		_view.draw_rect(Rect2(997, next_y + 69, 244, 5), C_LINE)
		_view.draw_rect(Rect2(997, next_y + 69, 244.0 * health / 100.0, 5), color)
		next_y += 105.0
	if wanted > 0 or pressure > 0.0:
		_panel(Rect2(981, next_y, 275, 70), C_PANEL, C_ALERT if pressure >= 0.65 else C_LINE)
		_text("ПРЕСЛЕДОВАНИЕ", Vector2(997, next_y + 22), 13, C_ALERT)
		_text("Риск задержания: %d%%" % roundi(pressure * 100.0), Vector2(997, next_y + 46), 17)
		_view.draw_rect(Rect2(997, next_y + 55, 244, 5), C_LINE)
		_view.draw_rect(Rect2(997, next_y + 55, 244.0 * pressure, 5), C_ALERT)
	if in_car and bool(_state.get("garage_near", false)):
		var level := clampi(int(_state.get("garage_level", 0)), 0, 3)
		_panel(Rect2(24, 305, 295, 62), C_PANEL, C_ACCENT)
		_text("ГАРАЖ РЯДОМ", Vector2(38, 328), 13, C_ACCENT)
		_text("Тюнинг: максимум" if level == 3 else "Тюнинг: уровень %d из 3" % level, Vector2(38, 352), 18)

func _draw_control(def: Array) -> void:
	var rect := _button_rect(def)
	var pressed := _fingers.values().has(def[0])
	var is_pause: bool = def[0] == &"pause"
	var fill := Color(0.14, 0.36, 0.37, 0.91) if pressed else Color(0.03, 0.08, 0.09, 0.69)
	var border := C_ACCENT if pressed else Color(0.46, 0.66, 0.68, 0.6)
	if not pressed and def[0] == &"garage" and bool(_state.get("garage_near", false)):
		border = C_ACCENT
	elif not pressed and def[0] == &"action" and bool(_state.get("combat_active", false)):
		border = C_ALERT
	_panel(rect, fill, border, 15)
	if is_pause:
		_text("Ⅱ", rect.position + Vector2(14, 33), 23, C_ACCENT)
		_text("ПАУЗА", rect.position + Vector2(42, 33), 15)
		return
	var icon_pos := rect.position + Vector2(0, rect.size.y * 0.50)
	_text(str(def[1]), icon_pos, 32, C_ACCENT if pressed else C_INK, rect.size.x, HORIZONTAL_ALIGNMENT_CENTER)
	_text(str(def[2]), rect.position + Vector2(0, rect.size.y * 0.77), 12, C_INK, rect.size.x, HORIZONTAL_ALIGNMENT_CENTER)
