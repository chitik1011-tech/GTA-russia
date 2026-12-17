extends Node3D
## Lightweight decorative traffic, animated residents and arcade pursuit.
## Agents stay on a navigable road grid. All visual parts are instanced meshes.

const GRID := 36.0
const EDGE := 4
const CIVILIANS := 19
const PATROLS := 3
const RESIDENTS := 30
const LANE := 2.45
const SIDEWALK := 6.45
const CAPTURE_RADIUS := 13.0
const CAPTURE_SPEED_KMH := 38.0
const STEPS := [Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT, Vector2i.DOWN]
const PAINT := [Color("#984643"), Color("#395876"), Color("#a5a9a4"), Color("#bf8a37"),
	Color("#343b42"), Color("#7d9082"), Color("#ede3cc")]
const CLOTHES := [Color("#7f414f"), Color("#344b59"), Color("#b37d55"),
	Color("#52623d"), Color("#4b3b64"), Color("#97744f")]

var target: Node3D
var wanted: int = 0
var rng := RandomNumberGenerator.new()
var clock: float = 0.0

class Vehicle:
	var node: Vector2i
	var next: Vector2i
	var distance: float = 0.0
	var speed: float = 0.0
	var cruise: float = 8.0
	var position: Vector3
	var heading: float
	var police: bool = false

class Resident:
	var block: Vector2i
	var phase: float
	var speed: float

var cars: Array[Vehicle] = []
var people: Array[Resident] = []
var batches: Dictionary = {}

func _ready() -> void:
	rng.seed = 611044
	var count := CIVILIANS + PATROLS
	_batch("body", Vector3(1.72, 0.48, 3.80), Color.WHITE, count, true)
	_batch("cabin", Vector3(1.39, 0.39, 1.65), Color("#263b4a"), count)
	_batch("bumper", Vector3(1.76, 0.13, 0.13), Color("#313537"), count * 2)
	_batch("tire", Vector3(0.54, 0.24, 0.54), Color("#202326"), count * 4, false, true)
	_batch("headlight", Vector3(0.37, 0.13, 0.045), Color("#efe3b6"), count * 2)
	_batch("taillight", Vector3(0.34, 0.11, 0.045), Color("#eb4947"), count * 2)
	_batch("lightbar", Vector3(0.41, 0.115, 0.17), Color.WHITE, PATROLS * 2, true)
	_batch("coat", Vector3(0.42, 0.52, 0.25), Color.WHITE, RESIDENTS, true)
	_batch("head", Vector3(0.21, 0.24, 0.22), Color.WHITE, RESIDENTS, true)
	_batch("leg", Vector3(0.13, 0.48, 0.14), Color("#343c46"), RESIDENTS * 2)
	_batch("arm", Vector3(0.105, 0.40, 0.12), Color.WHITE, RESIDENTS * 2, true)
	for i in count:
		var car := Vehicle.new()
		car.police = i >= CIVILIANS
		car.node = _random_node()
		car.next = _choose_exit(car, Vector2i(99, 99))
		car.distance = rng.randf_range(3.0, GRID - 3.0)
		car.cruise = rng.randf_range(6.5, 11.0)
		car.speed = car.cruise
		car.heading = _yaw(car.next - car.node)
		cars.append(car)
	for i in RESIDENTS:
		var resident := Resident.new()
		resident.block = Vector2i(rng.randi_range(-EDGE, EDGE - 1), rng.randi_range(-EDGE, EDGE - 1))
		resident.phase = rng.randf() * 200.0
		resident.speed = rng.randf_range(0.9, 1.7)
		people.append(resident)

func _batch(id: String, size: Vector3, color: Color, count: int, tint: bool = false, cylinder: bool = false) -> void:
	var mesh: PrimitiveMesh
	if cylinder:
		var wheel := CylinderMesh.new()
		wheel.radial_segments = 8
		wheel.rings = 1
		wheel.top_radius = size.x * 0.5
		wheel.bottom_radius = size.x * 0.5
		wheel.height = size.y
		mesh = wheel
	else:
		var block := BoxMesh.new()
		block.size = size
		mesh = block
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = tint
	mat.roughness = 0.64
	mesh.material = mat
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = tint
	multi.mesh = mesh
	multi.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.name = id
	node.multimesh = multi
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	batches[id] = multi
	for i in count:
		multi.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -50.0, 0.0)))

func _place(id: String, index: int, transform: Transform3D, tint: Color = Color.WHITE) -> void:
	var multi: MultiMesh = batches[id]
	multi.set_instance_transform(index, transform)
	if multi.use_colors:
		multi.set_instance_color(index, tint)

func _random_node() -> Vector2i:
	var result := Vector2i(rng.randi_range(-EDGE, EDGE), rng.randi_range(-EDGE, EDGE))
	if result.length_squared() <= 2:
		result.x = 2
	return result

func _choose_exit(car: Vehicle, preceding: Vector2i) -> Vector2i:
	var exits: Array[Vector2i] = []
	for step in STEPS:
		var next: Vector2i = car.node + step
		if absi(next.x) <= EDGE and absi(next.y) <= EDGE and next != preceding:
			exits.append(next)
	if exits.is_empty():
		return preceding
	if not car.police or wanted == 0 or not is_instance_valid(target):
		return exits[rng.randi_range(0, exits.size() - 1)]
	var t := to_local(target.global_position)
	var goal := Vector2(t.x, t.z) / GRID
	var best: Vector2i = exits[0]
	var best_cost := INF
	for exit in exits:
		var gap := Vector2(exit) - goal
		var cost := absf(gap.x) + absf(gap.y)
		if cost < best_cost:
			best = exit
			best_cost = cost
	return best

func _yaw(step: Vector2i) -> float:
	return atan2(-float(step.x), -float(step.y))

func _process(delta: float) -> void:
	clock += delta
	for i in cars.size():
		var car := cars[i]
		var cruise := car.cruise
		if car.police and wanted > 0:
			cruise = 12.0 + wanted * 2.4
			if is_instance_valid(target):
				var player := to_local(target.global_position)
				var delta_to_player := player - car.position
				var forward := Vector3.FORWARD.rotated(Vector3.UP, car.heading)
				if absf(delta_to_player.y) < 3.0 and delta_to_player.length_squared() < CAPTURE_RADIUS * CAPTURE_RADIUS:
					# Ease off around the player without locking the lane.
					var ahead := delta_to_player.dot(forward)
					cruise = clampf((ahead - 3.0) * 1.5, 1.5, cruise)
		for other in cars:
			if car != other and car.node == other.node and car.next == other.next:
				var gap := other.distance - car.distance
				if gap > 0.0 and gap < 8.0:
					cruise = minf(cruise, maxf(0.0, (gap - 4.1) * 2.8))
		car.speed = move_toward(car.speed, cruise, delta * 6.0)
		car.distance += car.speed * delta
		if car.distance >= GRID:
			car.distance -= GRID
			var previous := car.node
			car.node = car.next
			car.next = _choose_exit(car, previous)
		var heading := _yaw(car.next - car.node)
		car.heading = lerp_angle(car.heading, heading, minf(delta * 9.0, 1.0))
		var direction := Vector3(car.next.x - car.node.x, 0.0, car.next.y - car.node.y)
		var start := Vector3(car.node.x, 0.0, car.node.y) * GRID
		var lane := direction.cross(Vector3.UP) * LANE * sin(PI * clampf(minf(car.distance, GRID - car.distance) / 8.0, 0.0, 1.0) * 0.5)
		var desired := start + direction * car.distance + lane
		if car.position == Vector3.ZERO:
			car.position = desired
		else:
			car.position = car.position.lerp(desired, minf(1.0, delta * 12.0))
		_draw_car(i, car)
	for i in people.size():
		_draw_person(i, people[i])

## Nearest patrol in world metres, or INF when none has been positioned.
func nearest_patrol_distance(at: Vector3) -> float:
	var local_at := to_local(at)
	var best_squared := INF
	for car in cars:
		if car.police and car.position != Vector3.ZERO:
			best_squared = minf(best_squared, local_at.distance_squared_to(car.position))
	return sqrt(best_squared)

## 0..1 normalized proximity pressure. The caller integrates it and handles cooldown.
## No pressure when not wanted, out of range, or going fast enough to get away.
func capture_pressure(at: Vector3, player_speed_kmh: float) -> float:
	if wanted <= 0:
		return 0.0
	var distance := nearest_patrol_distance(at)
	var proximity := 1.0 - smoothstep(3.0, CAPTURE_RADIUS, distance)
	var slow_factor := 1.0 - smoothstep(9.0, CAPTURE_SPEED_KMH, absf(player_speed_kmh))
	return proximity * slow_factor

## Relative closing speed in metres/sec for a civilian contact, or zero.
## Contacts are non-blocking: the caller can apply light damage/braking with a cooldown.
## Pass the player's car centre and world-space velocity.
func civilian_bump(at: Vector3, player_velocity: Vector3) -> float:
	var local_at := to_local(at)
	if absf(local_at.y) > 1.55:
		return 0.0
	var local_velocity := global_basis.inverse() * player_velocity
	local_velocity.y = 0.0
	if local_velocity.length_squared() < 1.0:
		return 0.0
	var strongest := 0.0
	for car in cars:
		if car.police or car.position == Vector3.ZERO:
			continue
		var offset := car.position - local_at
		offset.y = 0.0
		if offset.length_squared() > 15.0:
			continue
		var frame := Basis(Vector3.UP, car.heading)
		var aligned := frame.transposed() * offset
		if absf(aligned.x) > 1.52 or absf(aligned.z) > 3.15:
			continue
		var relative := local_velocity - (frame * Vector3.FORWARD) * car.speed
		var contact_normal := offset.normalized() if offset.length_squared() > 0.01 else local_velocity.normalized()
		var closing := relative.dot(contact_normal)
		if closing > 1.5:
			strongest = maxf(strongest, closing)
	return strongest

func _draw_car(index: int, car: Vehicle) -> void:
	var base := Transform3D(Basis(Vector3.UP, car.heading), car.position)
	var color: Color = Color("#d9e3ed") if car.police else PAINT[index % PAINT.size()]
	_place("body", index, base.translated_local(Vector3(0.0, 0.59, 0.0)), color)
	_place("cabin", index, base.translated_local(Vector3(0.0, 1.01, 0.24)))
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		_place("bumper", index * 2 + k, base.translated_local(Vector3(0.0, 0.36, side * 1.88)))
		_place("headlight", index * 2 + k, base.translated_local(Vector3(side * 0.57, 0.64, -1.91)))
		_place("taillight", index * 2 + k, base.translated_local(Vector3(side * 0.59, 0.65, 1.91)))
		for j in 2:
			var wheel_pos := Vector3(side * 0.84, 0.29, -1.23 if j == 0 else 1.16)
			var wheel := Transform3D(Basis(Vector3.FORWARD, PI / 2.0), wheel_pos)
			_place("tire", index * 4 + k * 2 + j, base * wheel)
	if car.police:
		for k in 2:
			var hue := Color("#45688b")
			if wanted > 0 and int(clock * 8.0) % 2 == k:
				hue = Color("#47abff") if k == 0 else Color("#ff4651")
			_place("lightbar", (index - CIVILIANS) * 2 + k,
				base.translated_local(Vector3(-0.2 if k == 0 else 0.2, 1.27, 0.25)), hue)

func _draw_person(index: int, person: Resident) -> void:
	var length := GRID - SIDEWALK * 2.0
	var distance := fposmod(clock * person.speed + person.phase, length * 4.0)
	var leg := floori(distance / length)
	var offset := fmod(distance, length)
	var corners := [Vector2.ZERO, Vector2(length, 0.0), Vector2(length, length), Vector2(0.0, length)]
	var direction: Vector2 = (corners[(leg + 1) % 4] - corners[leg]).normalized()
	var p: Vector2 = Vector2(person.block) * GRID + Vector2.ONE * SIDEWALK + corners[leg] + direction * offset
	var base := Transform3D(Basis(Vector3.UP, atan2(-direction.x, -direction.y)), Vector3(p.x, 0.16, p.y))
	var walk := sin(clock * person.speed * 9.0 + person.phase)
	var coat: Color = CLOTHES[index % CLOTHES.size()]
	var skin := Color("#b58a6f") if index % 3 == 0 else Color("#e0b99a")
	_place("coat", index, base.translated_local(Vector3(0.0, 0.89 + absf(walk) * 0.025, 0.0)), coat)
	_place("head", index, base.translated_local(Vector3(0.0, 1.28 + absf(walk) * 0.025, 0.0)), skin)
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		var stride := side * walk * 0.5
		var leg_transform := Transform3D(Basis(Vector3.RIGHT, stride), Vector3(side * 0.1, 0.29, -stride * 0.2))
		var arm_transform := Transform3D(Basis(Vector3.RIGHT, -stride), Vector3(side * 0.26, 0.86, stride * 0.18))
		_place("leg", index * 2 + k, base * leg_transform)
		_place("arm", index * 2 + k, base * arm_transform, coat)
