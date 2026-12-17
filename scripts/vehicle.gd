extends CharacterBody3D
## Izar 1700: fictional compact sedan. Wheelbase and forces are in metres/SI.
var controlled: bool = false
var damage: float = 0.0
var drive_tune: int:
	get:
		return clampi(int(get_meta("garage_tune", 0)), 0, 3)
	set(value):
		set_meta("garage_tune", clampi(value, 0, 3))
var slip_amount: float = 0.0
var _paint_color: Color = Color("#49777f")
var _front_bumper: MeshInstance3D
var _front_lamps: Array[MeshInstance3D] = []
var _hood_crease: MeshInstance3D
var _visual_damage := -1.0
var _body_paint: StandardMaterial3D
var _brake_light: StandardMaterial3D
var _front_knuckles: Array[Node3D] = []
var _hubs: Array[Node3D] = []
var _steer: float = 0.0
var _travel: float = 0.0
var _hit_cooldown: float = 0.0
var _body: Node3D
var _pitch: float = 0.0
var _roll: float = 0.0


func _ready() -> void:
	floor_snap_length = 0.24
	floor_max_angle = deg_to_rad(48.0)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.76, 1.36, 4.12)
	collision.shape = shape
	collision.position.y = 0.68
	add_child(collision)
	_body = Node3D.new()
	add_child(_body)
	if _body_paint == null:
		paint(Color("#49777f"))
	_build_car()


func paint(color: Color) -> void:
	_paint_color = color
	_visual_damage = -1.0
	if _body_paint == null:
		_body_paint = _material(color, 0.48, 0.29)
	else:
		_body_paint.albedo_color = color


func speed_kmh() -> float:
	return Vector2(velocity.x, velocity.z).length() * 3.6


func reset_to(at: Vector3, heading: float = 0.0) -> void:
	position = at
	rotation = Vector3(0.0, heading, 0.0)
	velocity = Vector3.ZERO
	damage = 0.0


func _strength(action: StringName) -> float:
	return Input.get_action_strength(action) if controlled and InputMap.has_action(action) else 0.0


func _physics_process(dt: float) -> void:
	var throttle := _strength(&"accelerate")
	var brake := _strength(&"brake")
	var handbrake := _strength(&"handbrake")
	var steering := _strength(&"right") - _strength(&"left")
	var forward := -global_transform.basis.z
	var right := global_transform.basis.x
	var longitudinal := velocity.dot(forward)
	var lateral := velocity.dot(right)
	var old_long := longitudinal

	_steer = move_toward(_steer, steering, dt * 5.2)
	# Speed-sensitive steering prevents a tiny input flick from spinning the car at speed.
	var limit := lerpf(0.53, 0.19, clampf(absf(longitudinal) / 34.0, 0.0, 1.0))
	var front_angle := _steer * limit
	if throttle > 0.01:
		var drive_health := lerpf(1.0, 0.46, clampf(damage / 100.0, 0.0, 1.0))
		var tuning := 1.0 + 0.15 * drive_tune
		var pull := 8.6 * drive_health * tuning * (1.0 - clampf(longitudinal / 45.0, 0.0, 0.96))
		if longitudinal < -0.5:
			longitudinal = move_toward(longitudinal, 0.0, throttle * 14.0 * dt)
		else:
			longitudinal += throttle * pull * dt
	if brake > 0.01:
		if longitudinal > 0.85:
			longitudinal = move_toward(longitudinal, 0.0, brake * 15.0 * dt)
		elif throttle < 0.01:
			longitudinal = move_toward(longitudinal, -7.5, brake * 5.2 * dt)
	longitudinal = move_toward(longitudinal, 0.0, dt * (0.32 + longitudinal * longitudinal * 0.0065))
	longitudinal = move_toward(longitudinal, 0.0, dt * handbrake * 5.8)
	var grip := lerpf(5.5 + 0.65 * drive_tune, 0.82, handbrake)
	var wheelbase := 2.53
	var yaw_rate := clampf(longitudinal * tan(front_angle) / wheelbase, -1.32, 1.32)
	if is_on_floor():
		# Retain inertia in world space as the chassis yaws, then pull it into the new
		# forward axis. Low lateral grip while the rear axle is locked permits slides.
		var flat := forward * longitudinal + right * lateral
		rotate_y(-yaw_rate * dt)
		forward = -global_transform.basis.z
		right = global_transform.basis.x
		longitudinal = flat.dot(forward)
		lateral = flat.dot(right) * exp(-grip * dt)
	slip_amount = clampf(absf(lateral) / 6.0, 0.0, 1.0) if is_on_floor() else 0.0
	velocity.x = forward.x * longitudinal + right.x * lateral
	velocity.z = forward.z * longitudinal + right.z * lateral
	velocity.y = maxf(velocity.y - 20.0 * dt, -25.0)
	var incoming := velocity
	move_and_slide()

	_hit_cooldown = maxf(_hit_cooldown - dt, 0.0)
	if _hit_cooldown <= 0.0:
		for i in range(get_slide_collision_count()):
			var hit := get_slide_collision(i)
			var normal := hit.get_normal()
			var severity := -incoming.dot(normal)
			if absf(normal.y) < 0.55 and severity > 4.0:
				damage = minf(100.0, damage + (severity - 2.8) * 1.4)
				velocity += normal * minf(severity * 0.20, 4.5)
				_hit_cooldown = 0.42
				break

	# Keep the visual weight transfer subtle; the collision shape remains stable.
	_pitch = lerpf(_pitch, clampf((longitudinal - old_long) * 0.18, -0.07, 0.065), 1.0 - exp(-10.0 * dt))
	_roll = lerpf(_roll, clampf(yaw_rate * longitudinal * 0.007, -0.10, 0.10), 1.0 - exp(-8.0 * dt))
	_body.rotation.x = _pitch
	_body.rotation.z = _roll
	_travel = fposmod(_travel + longitudinal * dt / 0.34, TAU)
	for knuckle in _front_knuckles:
		knuckle.rotation.y = -front_angle
	for hub in _hubs:
		hub.rotation.x = -_travel
	_update_damage_visuals()
	_brake_light.emission_energy_multiplier = 1.7 if brake > 0.08 or handbrake > 0.08 else 0.28


func _update_damage_visuals() -> void:
	var amount := clampf(damage / 100.0, 0.0, 1.0)
	if is_equal_approx(amount, _visual_damage):
		return
	_visual_damage = amount
	_body_paint.albedo_color = _paint_color.lerp(_paint_color.darkened(0.35), amount)
	_body_paint.roughness = lerpf(0.29, 0.74, amount)
	_front_bumper.position.y = 0.58 - amount * 0.18
	_front_bumper.rotation.z = amount * 0.14
	for i in range(_front_lamps.size()):
		_front_lamps[i].visible = amount < (0.32 if i == 0 else 0.68)
	_hood_crease.visible = amount >= 0.28
	_hood_crease.scale.y = maxf(0.4, amount * 1.4)


func _build_car() -> void:
	var trim := _material(Color("#222d34"), 0.22, 0.49)
	var rubber := _material(Color("#151a1e"), 0.03, 0.84)
	var alloy := _material(Color("#9cacb1"), 0.69, 0.36)
	var glass := _material(Color("#243e4d"), 0.42, 0.16)
	var head := _material(Color("#fff1c8"), 0.12, 0.26)
	head.emission_enabled = true
	head.emission = Color("#ffedbe")
	head.emission_energy_multiplier = 0.55
	var amber := _material(Color("#d27b29"), 0.08, 0.45)
	_brake_light = _material(Color("#ad3338"), 0.12, 0.35)
	_brake_light.emission_enabled = true
	_brake_light.emission = Color("#ff392e")
	var plate := _material(Color("#dfddc3"), 0.08, 0.61)
	# Chamfered profile rings: nose/grille, bonnet, sills, shoulders and tail.
	_loft(_body, [
		Vector4(-2.10, 0.69, 0.46, 0.77),
		Vector4(-1.91, 0.87, 0.34, 0.86),
		Vector4(-0.74, 0.91, 0.33, 0.94),
		Vector4(0.93, 0.90, 0.33, 0.93),
		Vector4(1.92, 0.86, 0.38, 0.96),
		Vector4(2.10, 0.73, 0.45, 0.83)
	], _body_paint)
	_loft(_body, [
		Vector4(-0.86, 0.78, 0.89, 0.98),
		Vector4(-0.31, 0.67, 1.01, 1.46),
		Vector4(0.57, 0.65, 1.03, 1.46),
		Vector4(1.08, 0.78, 0.91, 0.98)
	], glass)
	_loft(_body, [
		Vector4(-0.36, 0.61, 1.41, 1.46),
		Vector4(-0.28, 0.65, 1.43, 1.50),
		Vector4(0.54, 0.63, 1.43, 1.50),
		Vector4(0.64, 0.58, 1.41, 1.46)
	], _body_paint)
	_front_bumper = _box(_body, Vector3(0.0, 0.58, -2.104), Vector3(1.48, 0.13, 0.043), trim)
	_hood_crease = _box(_body, Vector3(0.20, 0.895, -1.43), Vector3(0.075, 0.065, 0.64), trim)
	_hood_crease.rotation.y = -0.57
	_hood_crease.visible = false
	_box(_body, Vector3(0.0, 0.56, 2.10), Vector3(1.49, 0.12, 0.05), trim)
	_box(_body, Vector3(0.0, 0.71, -2.115), Vector3(0.58, 0.09, 0.035), trim)
	_box(_body, Vector3(0.0, 0.73, 2.115), Vector3(0.31, 0.105, 0.028), plate)
	_box(_body, Vector3(0.0, 0.56, -2.129), Vector3(0.25, 0.07, 0.022), plate)
	for side in [-1.0, 1.0]:
		var sign_x: float = side
		_front_lamps.append(_box(_body, Vector3(0.51 * sign_x, 0.71, -2.108), Vector3(0.28, 0.105, 0.048), head))
		_box(_body, Vector3(0.686 * sign_x, 0.69, -2.094), Vector3(0.073, 0.064, 0.046), amber)
		_box(_body, Vector3(0.52 * sign_x, 0.745, 2.091), Vector3(0.35, 0.108, 0.052), _brake_light)
		_box(_body, Vector3(0.90 * sign_x, 0.50, 0.02), Vector3(0.04, 0.085, 1.64), trim)
		_box(_body, Vector3(0.901 * sign_x, 0.85, 0.22), Vector3(0.035, 0.034, 0.14), trim)
		_box(_body, Vector3(0.899 * sign_x, 0.85, 0.80), Vector3(0.035, 0.034, 0.14), trim)
		_box(_body, Vector3(0.94 * sign_x, 1.02, -0.56), Vector3(0.20, 0.095, 0.17), _body_paint)
		_box(_body, Vector3(1.025 * sign_x, 1.024, -0.53), Vector3(0.035, 0.066, 0.13), glass)
		var pillar := _box(_body, Vector3(0.696 * sign_x, 1.22, 0.10), Vector3(0.065, 0.44, 0.071), trim)
		pillar.rotation.z = sign_x * 0.30
		_make_wheel(Vector3(0.824 * sign_x, 0.345, -1.28), true, sign_x, rubber, alloy)
		_make_wheel(Vector3(0.824 * sign_x, 0.345, 1.25), false, sign_x, rubber, alloy)


func _make_wheel(at: Vector3, front: bool, side: float, rubber: Material, alloy: Material) -> void:
	var knuckle := Node3D.new()
	knuckle.position = at
	_body.add_child(knuckle)
	if front:
		_front_knuckles.append(knuckle)
	var hub := Node3D.new()
	knuckle.add_child(hub)
	_hubs.append(hub)
	_round(hub, Vector3.ZERO, 0.345, 0.205, rubber)
	_round(hub, Vector3(0.103 * side, 0.0, 0.0), 0.219, 0.021, alloy)
	_round(hub, Vector3(0.119 * side, 0.0, 0.0), 0.074, 0.032, alloy)
	for n in range(5):
		var angle := TAU * float(n) / 5.0
		_round(hub, Vector3(0.12 * side, cos(angle) * 0.111, sin(angle) * 0.111), 0.022, 0.014, rubber)


func _material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	return mat


func _box(parent: Node3D, at: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, at, mesh, mat)


func _round(parent: Node3D, at: Vector3, radius: float, width: float, mat: Material) -> void:
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 12
	cylinder.rings = 1
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = width
	var wheel := _mesh(parent, at, cylinder, mat)
	wheel.rotation.z = PI * 0.5


func _mesh(parent: Node3D, at: Vector3, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = mat
	part.position = at
	parent.add_child(part)
	return part


func _loft(parent: Node3D, rings: Array, mat: Material) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	var profile: Array[PackedVector3Array] = []
	for ring in rings:
		var section: Vector4 = ring
		var z := section.x
		var w := section.y
		var b := section.z
		var t := section.w
		var bevel := minf(0.12, w * 0.14)
		profile.append(PackedVector3Array([
			Vector3(-w + bevel, t, z), Vector3(w - bevel, t, z),
			Vector3(w, t - (t - b) * 0.23, z), Vector3(w, b + (t - b) * 0.22, z),
			Vector3(w - bevel, b, z), Vector3(-w + bevel, b, z),
			Vector3(-w, b + (t - b) * 0.22, z), Vector3(-w, t - (t - b) * 0.23, z)
		]))
	for k in range(profile.size() - 1):
		for n in range(8):
			var m := (n + 1) % 8
			_tri(surface, profile[k][n], profile[k][m], profile[k + 1][m])
			_tri(surface, profile[k][n], profile[k + 1][m], profile[k + 1][n])
	var last := profile.size() - 1
	for n in range(1, 7):
		_tri(surface, profile[0][0], profile[0][n + 1], profile[0][n])
		_tri(surface, profile[last][0], profile[last][n], profile[last][n + 1])
	surface.generate_normals()
	_mesh(parent, Vector3.ZERO, surface.commit(), mat)


func _tri(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	surface.add_vertex(a)
	surface.add_vertex(b)
	surface.add_vertex(c)
