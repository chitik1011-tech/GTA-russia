extends Node3D
## Closed, fictional arcade encounters. Input controls an electric pulse in a cone.
signal finished(won: bool)

const PULSE_RANGE := 24.0
const LEASH := 39.0
const MAX_HEALTH := 100.0
const SHELL := Color("#343c4d")
const LIGHT := Color("#ff8052")

var active := false
var health := MAX_HEALTH
var remaining := 0
var arena := Vector3.ZERO
var feedback := ""
var feedback_time := 0.0
var cooldown := 0.0
var opponents: Array[Dictionary] = []
var beams: Array[Dictionary] = []
var mats: Dictionary = {}

func start(center: Vector3, count := 4) -> void:
	clear()
	arena = center
	health = MAX_HEALTH
	cooldown = 0.0
	active = true
	var slots := [Vector3(0, 0, -11), Vector3(12, 0, 0), Vector3(-12, 0, 0),
		Vector3(0, 0, 15), Vector3(2, 0, -19), Vector3(-2, 0, 22)]
	for index in range(clampi(count, 1, slots.size())):
		var actor := Node3D.new()
		actor.position = arena + slots[index]
		if absf(actor.position.x) > 176.0 or absf(actor.position.z) > 176.0:
			actor.position = arena - slots[index]
		add_child(actor)
		_box(actor, Vector3(0, 1.1, 0), Vector3(0.55, 0.6, 0.45), SHELL)
		_box(actor, Vector3(0, 1.55, 0.0), Vector3(0.35, 0.32, 0.32), SHELL)
		_box(actor, Vector3(0, 1.55, -0.17), Vector3(0.25, 0.075, 0.05), LIGHT, true)
		for side in [-1, 1]:
			_box(actor, Vector3(side * 0.33, 1.08, -0.06), Vector3(0.19, 0.34, 0.26), SHELL)
			_box(actor, Vector3(side * 0.17, 0.45, 0), Vector3(0.22, 0.52, 0.23), SHELL)
		opponents.append({"actor": actor, "hp": 2, "fire": 2.4 + index * 0.37})
	remaining = opponents.size()
	_note("Автоматы охраны активированы. Направьте героя на цель и нажмите «Импульс».", 4.0)

func clear() -> void:
	for opponent in opponents:
		opponent.actor.queue_free()
	opponents.clear()
	for pulse in beams:
		pulse.mesh.queue_free()
	beams.clear()
	remaining = 0
	active = false

func tick(delta: float, player: Vector3, in_car: bool, excluded: Array[RID]) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	feedback_time = maxf(0.0, feedback_time - delta)
	for i in range(beams.size() - 1, -1, -1):
		beams[i].time -= delta
		if beams[i].time <= 0.0:
			beams[i].mesh.queue_free()
			beams.remove_at(i)
	if not active:
		return
	if in_car or player.distance_to(arena) > LEASH:
		_end(false)
		return
	for opponent in opponents:
		var actor: Node3D = opponent.actor
		var distance := player.distance_to(actor.position)
		var aim := Vector3(player.x, actor.position.y, player.z)
		if distance > 0.3:
			actor.look_at(aim)
		var origin := actor.position + Vector3.UP * 1.20
		var target := player + Vector3.UP * 1.0
		if distance > 7.0 and distance < 29.0:
			var movement := (aim - actor.position).normalized() * (delta * 1.55)
			if not _occluded(origin, origin + movement.normalized() * 0.58, excluded):
				actor.position += movement
		opponent.fire = maxf(0.0, float(opponent.fire) - delta)
		if opponent.fire <= 0.0 and distance < 19.0 and not _occluded(origin, target, excluded):
			opponent.fire = 2.7
			_beam(origin, target, LIGHT)
			health = maxf(0.0, health - 10.0)
			if health <= 0.0:
				_end(false)
				return

func fire(player: Vector3, forward: Vector3, excluded: Array[RID]) -> void:
	if not active or cooldown > 0.0:
		return
	cooldown = 0.35
	var origin := player + Vector3.UP * 1.2
	var aim := Vector3(forward.x, 0, forward.z).normalized()
	var best := -1
	var best_score := -INF
	var end := origin + PULSE_RANGE * aim
	for i in range(opponents.size()):
		var actor: Node3D = opponents[i].actor
		var target := actor.position + Vector3.UP * 1.25
		var gap := target - origin
		var length := gap.length()
		var alignment := aim.dot(gap.normalized())
		if length > PULSE_RANGE or alignment < 0.40:
			continue
		var score := 2.4 * alignment - length * 0.049
		if score > best_score and not _occluded(origin, target, excluded):
			best = i
			best_score = score
			end = target
	if best < 0:
		var hit := _ray(origin, end, excluded)
		if not hit.is_empty():
			end = hit.position
	else:
		opponents[best].hp -= 1
		if opponents[best].hp <= 0:
			opponents[best].actor.queue_free()
			opponents.remove_at(best)
			remaining = opponents.size()
			_note("Автомат отключён. Осталось: %d" % remaining, 1.4)
	_beam(origin, end, Color("#6fe8ff"))
	if remaining == 0:
		_end(true)

func _end(won: bool) -> void:
	clear()
	_note("Территория свободна." if won else "Попытка прервана. К заданию можно вернуться.", 3.0)
	finished.emit(won)

func _note(message: String, seconds: float) -> void:
	feedback = message
	feedback_time = seconds

func _ray(a: Vector3, b: Vector3, excluded: Array[RID]) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(a, b, 1, excluded))

func _occluded(a: Vector3, b: Vector3, excluded: Array[RID]) -> bool:
	return not _ray(a, b, excluded).is_empty()

func _material(color: Color, glow: bool) -> StandardMaterial3D:
	var key := "%s %s" % [color, glow]
	if mats.has(key):
		return mats[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.62
	if glow:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mats[key] = material
	return material

func _box(parent: Node3D, at: Vector3, size: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color, glow)
	instance.position = at
	parent.add_child(instance)
	return instance

func _beam(a: Vector3, b: Vector3, color: Color) -> void:
	if a.distance_squared_to(b) < 0.0025:
		return
	var mesh := _box(self, (a + b) * 0.5, Vector3(0.041, 0.041, a.distance_to(b)), color, true)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.look_at(b)
	beams.append({"mesh": mesh, "time": 0.16})
