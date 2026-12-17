extends Node3D
## Story and time trials use only in-world markers; no external data or services.

signal chapter_changed(stage: int)
signal race_finished(seconds: float, new_record: bool)

const CONTACT := Vector3(0, 0, -36)
const ARCHIVE := Vector3(72, 0, -36)
const RIVER := Vector3(72, 0, 108)
const PRESS := Vector3(-72, 0, 108)
const HOME := Vector3(-36, 0, 0)
const RACE_START := Vector3(0, 0, 72)
const CHECKPOINTS := [
	Vector3(36, 0, 72),
	Vector3(36, 0, 144),
	Vector3(-36, 0, 144),
	Vector3(-36, 0, 72),
	RACE_START,
]
const RACE_LIMIT := 48.0
const STORY_RADII := [8.0, 8.0, 9.0, 8.0, 8.0]
const TARGETS := [CONTACT, ARCHIVE, RIVER, PRESS, HOME]
const TARGET_NAMES := ["ОСТАНОВКА", "АРХИВ", "РЕЧНОЙ КПП", "РЕДАКЦИЯ", "ДВОР"]
const STORY_OBJECTIVES := [
	"Глава 1 · Встретьте Лиду на остановке",
	"Глава 1 · Заберите папку из архива",
	"Глава 2 · Доберитесь до речного КПП",
	"Глава 2 · Передайте документы редактору",
	"Глава 3 · Позвоните Лиде из старого двора",
]
const SPEECH := [
	"Лида: Брат не пропал. Его имя вычеркнули из списка смены. В архиве ещё лежит копия.",
	"Охранник: Вот папка. Там наши подписи, но не наши решения. Уезжай, пока ворота открыты.",
	"Лида: Первая страница уже у редактора. Привези оригинал. Люди должны увидеть подписи.",
	"Редактор: Публикуем утром. За молчание платили годами. Теперь пусть отвечают вслух.",
	"Лида: Он позвонил. Живой. Сказал, что вернётся, когда снова сможет назвать город своим.",
]
const REWARDS := [0, 750, 500, 1400, 1100]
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


func _ready() -> void:
	story_pin = _make_pin(STEEL)
	race_pin = _make_pin(AMBER)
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

	visual_phase = fmod(visual_phase + dt * 2.4, TAU)
	if is_instance_valid(story_pin):
		story_pin.position.y = sin(visual_phase) * 0.18
		race_pin.position.y = sin(visual_phase + 0.7) * 0.18
	_refresh_objective(player_pos, in_car)


func interact(player_pos: Vector3, in_car: bool) -> void:
	if race_index >= 0:
		return
	if stage < TARGETS.size() and _close(player_pos, TARGETS[stage], STORY_RADII[stage]):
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
		"version": 1,
		"stage": stage,
		"cash": cash,
		"race_best": race_best,
		"lap_bonus_paid": lap_bonus_paid,
	}


func restore(data: Dictionary) -> void:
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
	story_pin.visible = race_index < 0 and stage < TARGETS.size()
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
