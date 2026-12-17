extends Node3D
## Story and time trials use only in-world markers; no external data or services.

signal chapter_changed(stage: int)
signal race_finished(seconds: float, new_record: bool)
signal fight_requested(arena: Vector3)

const CONTACT := Vector3(0, 0, -36)
const ARCHIVE := Vector3(72, 0, -36)
const RIVER := Vector3(72, 0, 108)
const PRESS := Vector3(-72, 0, 108)
const HOME := Vector3(-36, 0, 0)
const DEPOT := Vector3(108, 0, -72)
const ARENA := Vector3(108, 0, -108)
const BRIDGE := Vector3(0, 0, -144)
const MEMORIAL := Vector3(-108, 0, -108)
const COURIER_START := Vector3(-108, 0, 36)
const COURIER_END := Vector3(-108, 0, 72)
const FIGHT_STAGE := 7
const COURIER_LIMIT := 35.0
const RACE_START := Vector3(0, 0, 72)
const CHECKPOINTS := [
	Vector3(36, 0, 72),
	Vector3(36, 0, 144),
	Vector3(-36, 0, 144),
	Vector3(-36, 0, 72),
	RACE_START,
]
const RACE_LIMIT := 48.0
const STORY_RADII := [8.0, 8.0, 9.0, 8.0, 8.0, 9.0, 9.0, 9.0, 9.0, 9.0]
const TARGETS := [CONTACT, ARCHIVE, RIVER, PRESS, HOME, ARCHIVE, DEPOT, ARENA, BRIDGE, MEMORIAL]
const TARGET_NAMES := ["ОСТАНОВКА", "АРХИВ", "РЕЧНОЙ КПП", "РЕДАКЦИЯ", "ДВОР", "АРХИВ", "ДЕПО", "ПЛОЩАДЬ", "МОСТ", "МЕМОРИАЛ"]
const STORY_OBJECTIVES := [
	"Глава 1 · Встретьте Лиду на остановке",
	"Глава 1 · Заберите папку из архива",
	"Глава 2 · Доберитесь до речного КПП",
	"Глава 2 · Передайте документы редактору",
	"Глава 3 · Позвоните Лиде из старого двора",
	"Глава 4 · Найдите свидетеля у архива",
	"Глава 4 · Встретьте Лиду у депо",
	"Глава 5 · Защитите свидетеля на площади",
	"Глава 5 · Отвезите свидетеля к мосту",
	"Эпилог · Встретьтесь у мемориала",
]
const SPEECH := [
	"Лида: Брат не пропал. Его имя вычеркнули из списка смены. В архиве ещё лежит копия.",
	"Охранник: Вот папка. Там наши подписи, но не наши решения. Уезжай, пока ворота открыты.",
	"Лида: Первая страница уже у редактора. Привези оригинал. Люди должны увидеть подписи.",
	"Редактор: Публикуем утром. За молчание платили годами. Теперь пусть отвечают вслух.",
	"Лида: Он позвонил. Живой. Сказал, что вернётся, когда снова сможет назвать город своим.",
	"Семён: Я подписал ведомость и промолчал. Думал, так сохраню работу. Теперь готов назвать имена.",
	"Лида: Семён ждёт на площади. Он согласился выступить открыто. Только не оставляй его там одного.",
	"Семён: Я думал, больше не увижу реку. Довези меня до моста. Дальше я пойду сам.",
	"Семён: Я не прошу прощения. Просто принесу им всё, что знаю. Пусть в суде это услышат.",
	"Лида: Мы всегда проходили мимо этих имён. Сегодня к ним принесли цветы. Побудем здесь минуту.",
]
const REWARDS := [0, 750, 500, 1400, 1100, 0, 600, 1600, 800, 1200]
const STEEL := Color(0.39, 0.84, 1.0)
const AMBER := Color(1.0, 0.72, 0.25)

var objective: String = STORY_OBJECTIVES[0]
var dialogue: String = ""
var cash: int = 0
var wanted: int = 0
var stage: int = 0
var race_best: float = 0.0
var race_index: int = -1
var race_remaining: float = 0.0
var line_remaining: float = 0.0
var story_pin: Node3D
var race_pin: Node3D
var story_label: Label3D
var race_label: Label3D
var lap_bonus_paid := false
var visual_phase: float = 0.0
var fight_active := false
var courier_remaining := 0.0
var courier_done := false
var courier_pin: Node3D


func _ready() -> void:
	story_pin = _make_pin(STEEL)
	race_pin = _make_pin(AMBER)
	courier_pin = _make_pin(Color(0.52, 1.0, 0.69))
	story_label = story_pin.get_node("Label") as Label3D
	race_label = race_pin.get_node("Label") as Label3D
	_update_pins()


func tick(delta: float, player_pos: Vector3, in_car: bool) -> void:
	var dt := maxf(delta, 0.0)
	line_remaining = maxf(0.0, line_remaining - dt)
	if line_remaining == 0.0:
		dialogue = ""

	if race_index >= 0:
		race_remaining = maxf(0.0, race_remaining - dt)
		if not in_car:
			_cancel_race("Заезд прерван: вы вышли из машины.")
		elif race_remaining == 0.0:
			_cancel_race("Время вышло. Возвращайтесь к старту для новой попытки.")
		elif _close(player_pos, CHECKPOINTS[race_index], 9.0):
			race_index += 1
			if race_index == CHECKPOINTS.size():
				_finish_race()
			_update_pins()

	if courier_remaining > 0.0:
		courier_remaining = maxf(0.0, courier_remaining - dt)
		if in_car or courier_remaining == 0.0:
			courier_remaining = 0.0
			_say("Доставка прервана. Можно повторить у старта.")
			_update_pins()

	visual_phase = fmod(visual_phase + dt * 2.4, TAU)
	if is_instance_valid(story_pin):
		story_pin.position.y = sin(visual_phase) * 0.18
		race_pin.position.y = sin(visual_phase + 0.7) * 0.18
	_refresh_objective(player_pos, in_car)


func interact(player_pos: Vector3, in_car: bool) -> void:
	if race_index >= 0 or fight_active:
		return
	if courier_remaining > 0.0:
		if not in_car and _close(player_pos, COURIER_END, 8.0):
			courier_done = true
			courier_remaining = 0.0
			cash += 550
			_say("Аптекарь: Спасибо. Теперь хватит до утра. +550 ₽")
			_update_pins()
		_refresh_objective(player_pos, in_car)
		return
	if not courier_done and _close(player_pos, COURIER_START, 8.0):
		if in_car:
			_say("Аптекарь: Дойдите пешком до соседнего квартала.")
			return
		courier_remaining = COURIER_LIMIT
		_say("Аптекарь: Там ждут лекарство. Донесите его до зелёной метки.")
		_update_pins()
		_refresh_objective(player_pos, in_car)
		return
	if stage < TARGETS.size() and _close(player_pos, TARGETS[stage], STORY_RADII[stage]):
		if stage == FIGHT_STAGE:
			if in_car:
				_say("Семён: Выйди из машины. Я у площади.")
				return
			fight_active = true
			_update_pins()
			_say("Семён: Они пришли за мной. Не уходи.")
			_refresh_objective(player_pos, in_car)
			fight_requested.emit(ARENA)
			return
		if stage == 2 and not in_car:
			_say("Лида: Дальше путь через весь город. Возьми машину.")
			return
		var reward: int = REWARDS[stage]
		_say(SPEECH[stage] + ("  +%d ₽" % reward if reward > 0 else ""))
		cash += reward
		stage += 1
		wanted = _wanted_for_stage()
		chapter_changed.emit(stage)
		_update_pins()
	elif _close(player_pos, RACE_START, 10.0):
		if not in_car:
			_say("Ночной круг: подъезжайте к старту на машине.")
			return
		race_index = 0
		race_remaining = RACE_LIMIT
		_say("Ночной круг: пять ворот. После финиша время появится в рекордах.")
		_update_pins()
	_refresh_objective(player_pos, in_car)


func snapshot() -> Dictionary:
	return {
		"version": 2,
		"courier_done": courier_done,
		"stage": stage,
		"cash": cash,
		"race_best": race_best,
		"lap_bonus_paid": lap_bonus_paid,
	}


func restore(data: Dictionary) -> void:
	fight_active = false
	courier_remaining = 0.0
	courier_done = bool(data.get("courier_done", false))
	stage = clampi(int(data.get("stage", 0)), 0, TARGETS.size())
	cash = clampi(int(data.get("cash", 0)), 0, 100000000)
	race_best = clampf(float(data.get("race_best", 0.0)), 0.0, RACE_LIMIT)
	lap_bonus_paid = bool(data.get("lap_bonus_paid", race_best > 0.0))
	race_index = -1
	race_remaining = 0.0
	dialogue = ""
	line_remaining = 0.0
	wanted = _wanted_for_stage()
	_update_pins()
	_refresh_objective(Vector3.ZERO, false)


func combat_result(won: bool) -> void:
	if not fight_active or stage != FIGHT_STAGE:
		return
	fight_active = false
	if won:
		cash += REWARDS[stage]
		_say(SPEECH[stage] + "  +%d ₽" % REWARDS[stage])
		stage += 1
		wanted = _wanted_for_stage()
		chapter_changed.emit(stage)
	else:
		_say("Попытка не удалась. Вернитесь на площадь, чтобы повторить.")
	_update_pins()
	_refresh_objective(Vector3.ZERO, false)


func on_capture() -> void:
	var interrupted := fight_active or race_index >= 0 or courier_remaining > 0.0
	combat_result(false)
	race_index = -1
	race_remaining = 0.0
	courier_remaining = 0.0
	if interrupted:
		_say("Задание прервано. Вернитесь к метке, чтобы повторить.")
	_update_pins()
	_refresh_objective(Vector3.ZERO, false)


func _wanted_for_stage() -> int:
	if stage == 2:
		return 1
	if stage == 3:
		return 2
	return 0


func _close(player_pos: Vector3, target: Vector3, radius: float) -> bool:
	var difference := Vector2(player_pos.x - target.x, player_pos.z - target.z)
	return difference.length_squared() <= radius * radius and absf(player_pos.y - target.y) < 6.0


func _say(line: String) -> void:
	dialogue = line
	line_remaining = 10.0


func _cancel_race(line: String) -> void:
	race_index = -1
	race_remaining = 0.0
	_say(line)
	_update_pins()


func _finish_race() -> void:
	var seconds := RACE_LIMIT - race_remaining
	var record := race_best <= 0.0 or seconds < race_best
	if record:
		race_best = maxf(0.01, seconds)
	var reward := 100
	if not lap_bonus_paid:
		reward = 900
		lap_bonus_paid = true
	elif record:
		reward = 350
	cash += reward
	_cancel_race("Финиш: %.1f с · %s · +%d ₽" % [seconds, "новый рекорд" if record else "круг засчитан", reward])
	race_finished.emit(seconds, record)


func _refresh_objective(player_pos: Vector3, in_car: bool) -> void:
	if fight_active:
		objective = "Глава 5 · Защитите свидетеля"
		return
	if courier_remaining > 0.0:
		objective = "Срочная доставка · %.1f с" % courier_remaining
		if _close(player_pos, COURIER_END, 8.0):
			objective += " · Действие"
		return
	if not courier_done and race_index < 0 and _close(player_pos, COURIER_START, 8.0):
		objective = "Срочная доставка · " + ("Выйдите из машины" if in_car else "Действие")
		return
	if race_index >= 0:
		objective = "Ночной круг · Ворота %d/%d · %.1f с" % [race_index + 1, CHECKPOINTS.size(), race_remaining]
		return
	if _close(player_pos, RACE_START, 10.0):
		var best := " · рекорд %.1f с" % race_best if race_best > 0 else ""
		objective = ("Ночной круг · Действие: старт" if in_car else "Ночной круг · Нужна машина") + best
		return
	if stage >= TARGETS.size():
		objective = "Кампания завершена · Свободная игра"
		return
	objective = STORY_OBJECTIVES[stage]
	if _close(player_pos, TARGETS[stage], STORY_RADII[stage]):
		objective += " · Нужна машина" if stage == 2 and not in_car else " · Действие"


func _update_pins() -> void:
	if not is_instance_valid(story_pin):
		return
	courier_pin.visible = not courier_done and race_index < 0 and not fight_active
	courier_pin.position = COURIER_END if courier_remaining > 0.0 else COURIER_START
	(courier_pin.get_node("Label") as Label3D).text = "ПОЛУЧАТЕЛЬ" if courier_remaining > 0.0 else "ДОСТАВКА"
	race_pin.visible = courier_remaining <= 0.0 and not fight_active
	story_pin.visible = race_index < 0 and courier_remaining <= 0.0 and stage < TARGETS.size()
	if stage < TARGETS.size():
		story_pin.position = TARGETS[stage]
		story_label.text = TARGET_NAMES[stage]
	if race_index < 0:
		race_pin.position = RACE_START
		race_label.text = "НОЧНОЙ КРУГ"
	else:
		race_pin.position = CHECKPOINTS[race_index]
		race_label.text = "ВОРОТА %d/%d" % [race_index + 1, CHECKPOINTS.size()]


func _make_pin(color: Color) -> Node3D:
	var pin := Node3D.new()
	add_child(pin)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	var band := TorusMesh.new()
	band.inner_radius = 2.05
	band.outer_radius = 2.19
	band.rings = 24
	band.ring_segments = 8
	var ring := MeshInstance3D.new()
	ring.mesh = band
	ring.material_override = material
	ring.position.y = 0.26
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pin.add_child(ring)
	var diamond := PrismMesh.new()
	diamond.size = Vector3(0.90, 0.60, 0.35)
	var arrow := MeshInstance3D.new()
	arrow.mesh = diamond
	arrow.material_override = material
	arrow.rotation.z = PI
	arrow.position.y = 2.9
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pin.add_child(arrow)
	var label := Label3D.new()
	label.name = "Label"
	label.modulate = color
	label.outline_modulate = Color(0.018, 0.029, 0.042)
	label.outline_size = 8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.pixel_size = 0.013
	label.position.y = 3.65
	pin.add_child(label)
	return pin
