extends Node3D
## Североград. Offline game session and system integration.
const CityScript = preload("res://scripts/city.gd")
const VehicleScript = preload("res://scripts/vehicle.gd")
const TrafficScript = preload("res://scripts/traffic.gd")
const MissionScript = preload("res://scripts/missions.gd")
const HudScript = preload("res://scripts/hud.gd")
const CombatScript = preload("res://scripts/combat.gd")
const DistrictScript = preload("res://scripts/district_scene.gd")
const SAVE_PATH := "user://severograd-v1.json"
const SPAWN := Vector3(0, 0.02, 0)
const CAR_SPAWN := Vector3(2.4, 0, -6.5)
const BOARDING_RADIUS := 8.0
const GARAGE := Vector3(36, 0, 12)
const PAINTS := [Color("#ac503c"), Color("#315e75"), Color("#b5a56d"), Color("#424756")]
const WEATHER := ["Ясно", "Пасмурно", "Дождь"]

var car
var traffic
var missions
var combat
var district
var capture_pressure := 0.0
var hidden_time := 0.0
var escaped_stage := -1
var capture_grace := 0.0
var bump_cooldown := 0.0
var graphics_mode := 1
var graphics_button: Button
var hud
var player: CharacterBody3D
var avatar: Node3D
var camera: Camera3D
var sun: DirectionalLight3D
var sky: ProceduralSkyMaterial
var atmosphere: Environment
var pause_menu: CanvasLayer
var garage_marker: Node3D
var rain: GPUParticles3D
var ring: MeshInstance3D
var click: AudioStreamPlayer
var engine: AudioStreamPlayer
var sprint_cycle := 0.0
var heading := 0.0
var clock_hours := 15.0
var elapsed := 0.0
var autosave := 0.0
var weather := 0
var paint_index := 0
var tune_level := 0
var in_car := false
var _reported_driving := false
var _reported_walking := false
var _touch_commands: Dictionary = {}
var notice := ""
var notice_for := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().quit_on_go_back = false
	_configure_input()
	_create_environment()
	add_child(CityScript.new())
	car = VehicleScript.new()
	car.position = CAR_SPAWN
	add_child(car)
	car.process_mode = Node.PROCESS_MODE_PAUSABLE
	_make_player()
	missions = MissionScript.new()
	add_child(missions)
	combat = CombatScript.new()
	add_child(combat)
	combat.finished.connect(_combat_finished)
	missions.fight_requested.connect(_begin_combat)
	district = DistrictScript.new()
	add_child(district)
	district.settled.connect(_district_settled)
	traffic = TrafficScript.new()
	add_child(traffic)
	traffic.process_mode = Node.PROCESS_MODE_PAUSABLE
	traffic.target = player
	camera = Camera3D.new()
	camera.fov = 63.0
	camera.far = 370.0
	add_child(camera)
	camera.make_current()
	_make_garage()
	_make_rain()
	_make_effect()
	hud = HudScript.new()
	add_child(hud)
	hud.command_pressed.connect(_queue_touch_command)
	_make_pause()
	_load_game()
	_apply_graphics()
	_update_camera(1.0, true)
	print("GTA_RUSSIA_READY")

func _configure_input() -> void:
	var bindings := {
		"forward": [KEY_W, KEY_UP], "back": [KEY_S, KEY_DOWN],
		"left": [KEY_A, KEY_LEFT], "right": [KEY_D, KEY_RIGHT],
		"accelerate": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN],
		"handbrake": [KEY_SPACE], "vehicle": [KEY_E], "interact": [KEY_F],
		"garage": [KEY_G], "pause": [KEY_ESCAPE], "action": [KEY_R],
	}
	for action: String in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for code: int in bindings[action]:
			var event := InputEventKey.new()
			event.physical_keycode = code
			InputMap.action_add_event(action, event)

func _create_environment() -> void:
	sky = ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("#47718e")
	sky.sky_horizon_color = Color("#b9c3c0")
	sky.ground_bottom_color = Color("#252e3c")
	sky.ground_horizon_color = Color("#b9c3c0")
	var sk := Sky.new()
	sk.sky_material = sky
	atmosphere = Environment.new()
	atmosphere.background_mode = Environment.BG_SKY
	atmosphere.sky = sk
	atmosphere.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	atmosphere.ambient_light_color = Color("#a9bdcf")
	atmosphere.ambient_light_energy = 0.63
	atmosphere.fog_enabled = true
	atmosphere.fog_light_color = Color("#acb9bf")
	atmosphere.fog_density = 0.003
	var world := WorldEnvironment.new()
	world.environment = atmosphere
	add_child(world)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 66.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.light_color = Color("#ffe4c3")
	add_child(sun)
	_update_atmosphere()

func _material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	return m

func _part(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	node.mesh = shape
	node.material_override = _material(color)
	node.position = at
	parent.add_child(node)
	return node

func _make_player() -> void:
	player = CharacterBody3D.new()
	player.position = SPAWN
	player.floor_snap_length = 0.3
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.7
	collider.shape = capsule
	collider.position.y = 0.85
	player.add_child(collider)
	avatar = Node3D.new()
	player.add_child(avatar)
	_part(avatar, Vector3(0, 1.18, 0), Vector3(0.53, 0.55, 0.32), Color("#5b655b"))
	_part(avatar, Vector3(0, 1.56, 0), Vector3(0.3, 0.29, 0.28), Color("#c68d70"))
	_part(avatar, Vector3(0, 1.73, 0.01), Vector3(0.32, 0.11, 0.31), Color("#322e2b"))
	for side: int in [-1, 1]:
		var arm := _part(avatar, Vector3(side * 0.34, 1.12, 0), Vector3(0.16, 0.5, 0.19), Color("#4b5751"))
		arm.name = "ArmL" if side < 0 else "ArmR"
		var leg := _part(avatar, Vector3(side * 0.14, 0.43, 0), Vector3(0.21, 0.85, 0.22), Color("#282e39"))
		leg.name = "LegL" if side < 0 else "LegR"
	add_child(player)

func _make_garage() -> void:
	garage_marker = Node3D.new()
	garage_marker.position = GARAGE
	add_child(garage_marker)
	var label := Label3D.new()
	label.text = "ГАРАЖ"
	label.font_size = 48
	label.outline_size = 9
	label.pixel_size = 0.014
	label.position.y = 2.4
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("#ffd299")
	garage_marker.add_child(label)
	var beacon := _part(garage_marker, Vector3(0, 0.02, 0), Vector3(3.1, 0.035, 4.3), Color("#be8653"))
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _make_rain() -> void:
	rain = GPUParticles3D.new()
	rain.amount = 140
	rain.lifetime = 0.85
	rain.emitting = false
	rain.visibility_aabb = AABB(Vector3(-16, -8, -16), Vector3(32, 18, 32))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(11, 0.5, 11)
	pm.direction = Vector3(0.12, -1.0, 0.08)
	pm.spread = 0.0
	pm.initial_velocity_min = 13.0
	pm.initial_velocity_max = 19.0
	pm.gravity = Vector3.ZERO
	rain.process_material = pm
	var drop := BoxMesh.new()
	drop.size = Vector3(0.017, 0.46, 0.017)
	var mat := _material(Color(0.63, 0.75, 0.82, 0.55))
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = mat
	rain.draw_pass_1 = drop
	add_child(rain)

func _make_effect() -> void:
	ring = MeshInstance3D.new()
	var shape := TorusMesh.new()
	shape.inner_radius = 0.96
	shape.outer_radius = 1.0
	var mat := _material(Color("#f7b76b"))
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shape.material = mat
	ring.mesh = shape
	ring.hide()
	add_child(ring)
	click = AudioStreamPlayer.new()
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 22050
	var bytes := PackedByteArray()
	bytes.resize(2646)
	for i in range(1323):
		var a := float(i) / 1323.0
		bytes.encode_s16(i * 2, int(3500.0 * sin(TAU * (550.0 * a - 130.0 * a * a) * 0.06) * exp(-6.0 * a)))
	wave.data = bytes
	click.stream = wave
	add_child(click)
	engine = AudioStreamPlayer.new()
	var loop := AudioStreamWAV.new()
	loop.format = AudioStreamWAV.FORMAT_16_BITS
	loop.mix_rate = 22050
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = 22050
	var samples := PackedByteArray()
	samples.resize(44100)
	for i in range(22050):
		var t := float(i) / 22050.0
		var cycle := TAU * t
		var mix_sample := 1350.0 * sin(cycle * 34.0) + 580.0 * sin(cycle * 68.0)
		mix_sample += 300.0 * sin(cycle * 103.0) * (0.65 + 0.35 * sin(cycle * 17.0))
		samples.encode_s16(i * 2, int(mix_sample))
	loop.data = samples
	engine.stream = loop
	engine.volume_db = -48.0
	add_child(engine)
	if DisplayServer.get_name() != "headless":
		engine.play()

func _make_pause() -> void:
	pause_menu = CanvasLayer.new()
	pause_menu.layer = 20
	add_child(pause_menu)
	var dim := ColorRect.new()
	dim.color = Color("#101822e8")
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pause_menu.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 13)
	center.add_child(stack)
	var label := Label.new()
	label.text = "СЕВЕРОГРАД"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 32)
	stack.add_child(label)
	var hint := Label.new()
	hint.text = "WASD: движение  ·  E: машина  ·  F: разговор\nПробел: ручник  ·  G: гараж  ·  R: импульс"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(hint)
	for title in ["Продолжить", "Сохранить", "Графика", "Вернуться к старту"]:
		var button := Button.new()
		button.text = title
		button.custom_minimum_size.y = 51
		stack.add_child(button)
		if title == "Продолжить":
			button.pressed.connect(_toggle_pause)
		elif title == "Сохранить":
			button.pressed.connect(func() -> void: _save_game(); _toggle_pause())
		elif title == "Графика":
			graphics_button = button
			button.pressed.connect(_cycle_graphics)
		else:
			button.pressed.connect(func() -> void: _recover(); _toggle_pause())
	pause_menu.hide()

func _toggle_pause() -> void:
	_touch_commands.clear()
	pause_menu.visible = not pause_menu.visible
	get_tree().paused = pause_menu.visible
	# Gameplay uses raw multitouch; standard menu controls need mouse emulation.
	Input.emulate_mouse_from_touch = pause_menu.visible
	engine.stream_paused = pause_menu.visible
	if OS.has_feature("android"):
		print("GTA_RUSSIA_PAUSED" if pause_menu.visible else "GTA_RUSSIA_RESUMED")

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not event.is_echo():
		_toggle_pause()
		get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if _take_command(&"vehicle"):
		_toggle_car()
	if _take_command(&"garage"):
		_use_garage()
	if _take_command(&"interact"):
		_interact_with_city()
	if _take_command(&"action") and not in_car:
		if combat.active:
			combat.fire(player.position, -avatar.global_basis.z, _world_exclusions())
			click.play()
		else:
			_notice("Импульс доступен в боевом задании.", 1.5)
	if not in_car:
		_move_player(delta)
	else:
		player.position = car.position
		traffic.target = car
		if OS.has_feature("android") and not _reported_driving and absf(car.speed_kmh()) > 5.0:
			_reported_driving = true
			print("GTA_RUSSIA_DRIVING")
		if car.damage >= 100.0:
			_notice("Машина повреждена. Возврат к старту.")
			_recover()
	if absf(_focus().x) > 183.0 or absf(_focus().z) > 183.0 or _focus().y < -8.0:
		_recover()
	missions.tick(delta, _focus(), in_car)
	district.tick(delta, _focus(), not in_car)
	combat.tick(delta, _focus(), in_car, _world_exclusions())
	_update_pursuit(delta)
	_update_camera(delta)

func _process(delta: float) -> void:
	if get_tree().paused:
		return
	elapsed += delta
	var drive_speed: float = absf(car.speed_kmh())
	engine.pitch_scale = lerpf(0.74, 1.77, clampf(drive_speed / 120.0, 0.0, 1.0))
	engine.volume_db = move_toward(engine.volume_db, -14.0 if in_car else -55.0, delta * 66.0)
	clock_hours = fposmod(clock_hours + delta * 0.015, 24.0)
	weather = int(elapsed / 105.0) % WEATHER.size()
	_update_atmosphere()
	rain.emitting = weather == 2
	if rain.emitting:
		rain.position = _focus() + Vector3.UP * 10.0
	if ring.visible:
		ring.scale += Vector3.ONE * delta * 6.0
		if ring.scale.x > 4.0:
			ring.hide()
	notice_for = maxf(0.0, notice_for - delta)
	autosave += delta
	if autosave > 20.0:
		autosave = 0.0
		_save_game()
	var task: String = missions.objective
	if combat.active:
		task = "Отключите автоматы охраны: %d" % combat.remaining
	var marker := -1.0
	var map_target := Vector2(INF, INF)
	if missions.race_index >= 0 and missions.race_pin.visible:
		var race_position: Vector3 = missions.race_pin.position
		marker = _focus().distance_to(race_position)
		map_target = Vector2(race_position.x, race_position.z)
	elif missions.story_pin.visible:
		var story_position: Vector3 = missions.story_pin.position
		marker = _focus().distance_to(story_position)
		map_target = Vector2(story_position.x, story_position.z)
	if not combat.active and missions.race_index < 0 and not district.hint.is_empty():
		task = district.hint + " · «Задание» / F"
		var district_goal: Vector2 = district.goal_position(_focus())
		if district_goal.is_finite():
			map_target = district_goal
			marker = Vector2(_focus().x, _focus().z).distance_to(district_goal)
	if not in_car and player.position.distance_to(car.position) < BOARDING_RADIUS:
		task += "\nРядом машина: «Сесть» / E"
	if _focus().distance_to(GARAGE) < 9.0:
		task += "\nГараж: окраска и настройка / G"
	hud.update_status({
		"in_car": in_car, "speed": car.speed_kmh(), "damage": car.damage,
		"objective": task, "dialogue": _active_dialogue(),
		"cash": missions.cash, "wanted": traffic.wanted,
		"health": combat.health, "combat_active": combat.active, "combat_remaining": combat.remaining,
		"capture_pressure": capture_pressure, "garage_level": tune_level,
		"garage_near": _focus().distance_to(GARAGE) < 9.0,
		"weather": WEATHER[weather], "time": "%02d:%02d" % [int(clock_hours), int(fmod(clock_hours, 1.0) * 60)],
		"marker_distance": marker,
		"map_player": Vector2(_focus().x, _focus().z).snapped(Vector2.ONE),
		"map_target": map_target, "map_race": missions.race_index >= 0,
		"map_heading": snappedf(car.rotation.y if in_car else avatar.rotation.y, 0.065),
	})

func _move_player(delta: float) -> void:
	var analog := Input.get_vector("left", "right", "forward", "back")
	var motion := Vector3(analog.x, 0.0, analog.y)
	player.velocity.x = move_toward(player.velocity.x, motion.x * 6.0, 30.0 * delta)
	player.velocity.z = move_toward(player.velocity.z, motion.z * 6.0, 30.0 * delta)
	player.velocity.y = -0.5 if player.is_on_floor() else player.velocity.y - 20.0 * delta
	player.move_and_slide()
	if OS.has_feature("android") and not _reported_walking and player.position.distance_to(SPAWN) >= 1.0:
		_reported_walking = true
		print("GTA_RUSSIA_WALKED")
	if motion.length_squared() > 0.01:
		avatar.rotation.y = lerp_angle(avatar.rotation.y, atan2(-motion.x, -motion.z), delta * 15.0)
		sprint_cycle += delta * 12.0
	var step := sin(sprint_cycle) * minf(Vector2(player.velocity.x, player.velocity.z).length() * 0.095, 0.57)
	avatar.get_node("LegL").rotation.x = step
	avatar.get_node("LegR").rotation.x = -step
	avatar.get_node("ArmL").rotation.x = -step * 0.65
	avatar.get_node("ArmR").rotation.x = step * 0.65

func _focus() -> Vector3:
	return car.position if in_car else player.position

func _toggle_car() -> void:
	if combat.active and not in_car:
		_notice("Сначала завершите задание или покиньте его район.")
		return
	if OS.has_feature("android"):
		print("GTA_RUSSIA_BOARDING_REQUEST distance=", snappedf(player.position.distance_to(car.position), 0.1))
	if not in_car and player.position.distance_to(car.position) >= BOARDING_RADIUS:
		_notice("Подойдите к машине.")
		return
	if in_car and absf(car.speed_kmh()) > 22.0:
		_notice("Сбавьте скорость, чтобы выйти.")
		return
	_set_driver(not in_car)

func _set_driver(value: bool) -> void:
	in_car = value
	car.controlled = value
	if value and OS.has_feature("android"):
		print("GTA_RUSSIA_ENTERED_CAR")
	player.visible = not value
	player.collision_layer = 0 if value else 1
	player.collision_mask = 0 if value else 1
	player.velocity = Vector3.ZERO
	if not value:
		var side: Vector3 = car.global_basis.x * 1.9
		var excluded: Array[RID] = [car.get_rid(), player.get_rid()]
		var query := PhysicsRayQueryParameters3D.create(car.position + Vector3.UP, car.position + Vector3.UP + side, 1, excluded)
		if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			side = -side
		player.position = car.position + side + Vector3.UP * 0.15
	traffic.target = car if value else player

func _use_garage() -> void:
	if _focus().distance_to(GARAGE) > 9.0:
		_notice("Гараж у перекрёстка к востоку от старта.")
		return
	if car.position.distance_to(GARAGE) > 10.0:
		_notice("Подгоните машину к гаражу.")
		return
	var cost := 350 + tune_level * 300 if tune_level < 3 else 150
	if missions.cash < cost:
		_notice("Гараж: нужно %d ₽." % cost)
		return
	if tune_level < 3:
		tune_level += 1
		car.set_meta("garage_tune", tune_level)
	missions.cash -= cost
	car.damage = 0.0
	paint_index = (paint_index + 1) % PAINTS.size()
	car.paint(PAINTS[paint_index])
	_notice("Гараж: кузов восстановлен, настройка уровня %d." % tune_level)
	_save_game()

func _update_camera(delta: float, instant := false) -> void:
	var focus := _focus() + Vector3.UP * (1.45 if in_car else 1.35)
	heading = lerp_angle(heading, car.rotation.y if in_car else 0.0, minf(delta * 4.5, 1.0))
	var offset := Vector3(0.0, 3.5 if in_car else 4.6, 8.3 if in_car else 6.4).rotated(Vector3.UP, heading)
	var desired := focus + offset
	var exclude: Array[RID] = [player.get_rid(), car.get_rid()]
	var query := PhysicsRayQueryParameters3D.create(focus, desired, 1, exclude)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if not result.is_empty():
		desired = result.position + (focus - Vector3(result.position)).normalized() * 0.32
	camera.position = desired if instant else camera.position.lerp(desired, 1.0 - exp(-delta * 9.0))
	camera.look_at(focus + Vector3(0, 0, -1.7 if in_car else -0.4).rotated(Vector3.UP, heading))

func _update_atmosphere() -> void:
	var day := clampf(sin((clock_hours - 5.5) * PI / 13.0), 0.0, 1.0)
	var overcast := 0.0 if weather == 0 else (0.25 if weather == 1 else 0.50)
	sun.rotation_degrees = Vector3(-12.0 - 57.0 * day, -62.0 + clock_hours * 6.0, 0.0)
	sun.light_energy = lerpf(0.14, 0.99 - overcast, day)
	atmosphere.ambient_light_energy = lerpf(0.29, 0.66 - overcast * 0.24, day)
	sky.sky_top_color = Color("#101b32").lerp(Color("#557f9d").lerp(Color("#57636d"), overcast * 1.6), day)
	sky.sky_horizon_color = Color("#485468").lerp(Color("#bec7c0"), day)
	sky.ground_horizon_color = sky.sky_horizon_color
	atmosphere.fog_light_color = sky.sky_horizon_color
	atmosphere.fog_density = 0.007 if weather == 2 else 0.003

func _notice(message: String, seconds := 3.0) -> void:
	notice = message
	notice_for = seconds

func _recover() -> void:
	if in_car:
		_set_driver(false)
	car.reset_to(CAR_SPAWN, 0.0)
	player.position = SPAWN
	player.velocity = Vector3.ZERO
	heading = 0.0
	_update_camera(1.0, true)

func _save_game() -> void:
	var file := FileAccess.open(SAVE_PATH + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"version": 1, "mission": missions.snapshot(), "district": district.snapshot(), "clock": clock_hours,
		"paint": paint_index, "tune": tune_level, "graphics": graphics_mode,
	}))
	file.close()
	DirAccess.rename_absolute(SAVE_PATH + ".tmp", SAVE_PATH)

func _load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not data is Dictionary or data.get("version", 0) != 1:
		return
	if data.get("mission") is Dictionary:
		missions.restore(data.mission)
	if data.get("district") is Dictionary:
		district.restore(data.district)
	clock_hours = clampf(float(data.get("clock", 15.0)), 0.0, 23.999)
	paint_index = clampi(int(data.get("paint", 0)), 0, PAINTS.size() - 1)
	tune_level = clampi(int(data.get("tune", 0)), 0, 3)
	graphics_mode = clampi(int(data.get("graphics", 1)), 0, 2)
	car.set_meta("garage_tune", tune_level)
	car.paint(PAINTS[paint_index])

func _notification(what: int) -> void:
	if not is_instance_valid(missions):
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_game()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST and is_instance_valid(pause_menu):
		_toggle_pause()

func _exit_tree() -> void:
	if is_instance_valid(engine):
		engine.stop()
	if is_instance_valid(click):
		click.stop()
	Input.emulate_mouse_from_touch = false

func _world_exclusions() -> Array[RID]:
	return [player.get_rid(), car.get_rid()]

func _begin_combat(center: Vector3) -> void:
	if not combat.active:
		combat.start(center, 4)

func _combat_finished(won: bool) -> void:
	missions.combat_result(won)
	if not won:
		_recover()
	else:
		_save_game()

func _active_dialogue() -> String:
	if notice_for > 0.0:
		return notice
	if combat.feedback_time > 0.0:
		return combat.feedback
	if district.line_left > 0.0:
		return district.line
	return missions.dialogue

func _update_pursuit(delta: float) -> void:
	bump_cooldown = maxf(0.0, bump_cooldown - delta)
	if in_car and bump_cooldown == 0.0 and traffic.has_method("civilian_bump"):
		var impact: float = traffic.civilian_bump(car.position, car.velocity)
		if impact > 3.0:
			car.damage = minf(100.0, car.damage + clampf(impact * 1.3, 5.0, 30.0))
			car.velocity *= 0.48
			bump_cooldown = 1.15
	capture_grace = maxf(0.0, capture_grace - delta)
	var wanted_now: int = missions.wanted
	if escaped_stage == missions.stage or capture_grace > 0.0 or combat.active:
		wanted_now = 0
	traffic.wanted = wanted_now
	if wanted_now == 0:
		capture_pressure = 0.0
		hidden_time = 0.0
		return
	var distance: float = traffic.nearest_patrol_distance(_focus())
	var pressure: float = traffic.capture_pressure(_focus(), absf(car.speed_kmh()) if in_car else 0.0)
	if pressure > 0.0:
		capture_pressure = minf(1.0, capture_pressure + delta * pressure * 0.55)
	else:
		capture_pressure = maxf(0.0, capture_pressure - delta * 0.39)
	if distance > 49.0:
		hidden_time += delta
	else:
		hidden_time = maxf(0.0, hidden_time - delta * 2.0)
	if hidden_time > 10.0:
		escaped_stage = missions.stage
		traffic.wanted = 0
		_notice("Патруль потерял след.")
	if capture_pressure >= 1.0:
		var fee := mini(250, int(missions.cash))
		missions.cash -= fee
		missions.on_capture()
		capture_grace = 18.0
		capture_pressure = 0.0
		_recover()
		_notice("Патруль остановил вас. Штраф: %d ₽. Задание можно продолжить." % fee, 4.0)
		_save_game()

func _cycle_graphics() -> void:
	graphics_mode = (graphics_mode + 1) % 3
	_apply_graphics()
	_save_game()

func _apply_graphics() -> void:
	var modes := ["Экономия (30 кадров/с)", "Баланс (45 кадров/с)", "Качество (60 кадров/с)"]
	var scales := [0.72, 0.88, 1.0]
	var limits := [30, 45, 60]
	Engine.max_fps = limits[graphics_mode] if DisplayServer.get_name() != "headless" else 0
	get_viewport().scaling_3d_scale = scales[graphics_mode]
	sun.shadow_enabled = graphics_mode > 0
	if is_instance_valid(graphics_button):
		graphics_button.text = "Графика: %s" % modes[graphics_mode]


func _queue_touch_command(action: StringName) -> void:
	if not get_tree().paused:
		_touch_commands[action] = true

func _take_command(action: StringName) -> bool:
	var from_touch := _touch_commands.erase(action)
	return from_touch or Input.is_action_just_pressed(action)

func _interact_with_city() -> void:
	if not combat.active and missions.race_index < 0 and district.try_interact(_focus(), in_car):
		return
	missions.interact(_focus(), in_car)

func _district_settled(cash: int) -> void:
	missions.cash += cash
	_save_game()
