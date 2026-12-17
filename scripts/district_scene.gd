extends Node3D
## One original neighborhood encounter. Every interactive fixture and actor is native 3D geometry.
signal settled(cash: int)

const PLAZA := Vector3(-18, 0.17, -18)
const NINA_POST := Vector3(-23.3, 0.17, -13.6)
const MAKS_POST := Vector3(-12.2, 0.17, -21.8)
const SIGNAL_POST := Vector3(-23.5, 0.17, -23.8)
const INTERACT_RADIUS := 2.8
const REWARD := 600
const COOL := Color("#73e8c9")
const WARM := Color("#ffd097")

var district_stage: int = 0 # 0 introduction, 1 service marker, 2 choice, 3 cash, 4 community.
var hint: String = ""
var line: String = ""
var line_left := 0.0
var _phase := 0.0
var _figures: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _roles: Array[Label3D] = []
var _device_label: Label3D
var _goal: MeshInstance3D
var _lamp: MeshInstance3D
var _public_bulbs: Array[MeshInstance3D] = []
var _plaza_glow: OmniLight3D
var _materials: Dictionary = {}

func _ready() -> void:
	_make_scene()
	_refresh()

func tick(delta: float, player: Vector3, on_foot: bool) -> void:
	_phase += delta
	line_left = maxf(0.0, line_left - delta)
	if line_left <= 0.0:
		line = ""
	hint = ""
	if on_foot and player.distance_to(PLAZA) < 14.0:
		if district_stage == 0:
			hint = "Площадь Речников · поговорите с Ниной"
		elif district_stage == 1:
			hint = "Площадь Речников · проверьте янтарную метку"
		elif district_stage == 2:
			hint = "Площадь Речников · награда у Нины или свет для площади у Макса"
	for i in _figures.size():
		var body := _figures[i]
		var offset := player - body.position
		var distance := Vector2(offset.x, offset.z).length()
		if on_foot and distance < 8.0 and distance > 0.2:
			body.rotation.y = lerp_angle(body.rotation.y, atan2(-offset.x, -offset.z), minf(delta * 6.0, 1.0))
		_arms[i].rotation.x = -0.75 + 0.16 * sin(_phase * 2.0 + i) if distance < INTERACT_RADIUS and on_foot else 0.05 * sin(_phase * 1.4 + i)
		_roles[i].modulate = Color.WHITE if distance < 14.0 else Color(1, 1, 1, 0.74)
	if is_instance_valid(_goal):
		_goal.position.y = 0.06 + 0.022 * sin(_phase * 4.0)

func goal_position(player: Vector3) -> Vector2:
	if district_stage >= 3 or player.distance_to(PLAZA) > 24.0:
		return Vector2(INF, INF)
	var at := SIGNAL_POST if district_stage == 1 else NINA_POST
	return Vector2(at.x, at.z)

func try_interact(player: Vector3, in_car: bool) -> bool:
	if in_car:
		return false
	if _near(player, NINA_POST):
		match district_stage:
			0:
				district_stage = 1
				_say("Нина: Фонарь на площади не зажигается. Посмотрите табличку у янтарной метки, я подожду здесь.")
			1:
				_say("Нина: Табличка у столбика в дальнем углу площади. Там отмечено, какая лампа погасла.")
			2:
				district_stage = 3
				_say("Нина: Спасибо за помощь. Держите обещанные 600 ₽.")
				settled.emit(REWARD)
			3:
				_say("Нина: Помощь не забывается. Площадь уже понемногу оживает.")
			4:
				_say("Нина: Видите тёплые фонари? Теперь площадь не пустеет с наступлением темноты.")
		_refresh()
		return true
	if _near(player, MAKS_POST):
		match district_stage:
			0, 1:
				_say("Макс: Нина у стенда. Она знает, какие фонари здесь ещё работают.")
			2:
				district_stage = 4
				_say("Макс: Отдали награду на свет для площади. Лампы теперь зажигаются все разом. Спасибо.")
				settled.emit(0)
			3:
				_say("Макс: Нина рассчиталась с вами. Когда привезут лампы, займусь дальним рядом.")
			4:
				_say("Макс: Весь ряд светится. Можно читать таблички, даже когда закрывается трамвайное депо.")
		_refresh()
		return true
	if district_stage == 1 and _near(player, SIGNAL_POST):
		district_stage = 2
		_say("На табличке: «Дальний ряд. Нужны четыре лампы». Заберите оплату у Нины или отдайте её Максу на фонари.")
		_refresh()
		return true
	return false

func snapshot() -> Dictionary:
	return {"stage": district_stage}

func restore(data: Dictionary) -> void:
	district_stage = clampi(int(data.get("stage", 0)), 0, 4)
	hint = ""
	line = ""
	line_left = 0.0
	_refresh()

func _near(player: Vector3, place: Vector3) -> bool:
	var gap := player - place
	return absf(gap.y) < 1.8 and Vector2(gap.x, gap.z).length_squared() <= INTERACT_RADIUS * INTERACT_RADIUS

func _say(words: String) -> void:
	line = words
	line_left = 8.0

func _refresh() -> void:
	if not is_instance_valid(_goal):
		return
	_goal.visible = district_stage == 1
	_device_label.visible = district_stage == 1
	_lamp.material_override = _mat(COOL if district_stage >= 2 else WARM, true)
	_plaza_glow.visible = district_stage == 4
	for bulb in _public_bulbs:
		bulb.material_override = _mat(WARM if district_stage == 4 else Color("#646964"), district_stage == 4)

func _make_scene() -> void:
	var green := Color("#214c47")
	var wood := Color("#775441")
	var stone := Color("#594d4b")
	var iron := Color("#293943")
	_box(self, NINA_POST + Vector3(-1.03, 1.12, 0), Vector3(0.12, 2.24, 1.7), green)
	_box(self, NINA_POST + Vector3(-0.96, 1.40, 0), Vector3(0.03, 0.81, 1.24), Color("#e8ddbd"))
	for row in range(3):
		_box(self, NINA_POST + Vector3(-0.937, 1.58 - row * 0.19, 0), Vector3(0.022, 0.043, 0.86 - row * 0.1), iron)
	_box(self, MAKS_POST + Vector3(0.82, 0.59, 0.1), Vector3(1.12, 0.21, 0.50), wood)
	for side in [-1, 1]:
		_box(self, MAKS_POST + Vector3(0.82 + side * 0.38, 0.28, 0.1), Vector3(0.10, 0.55, 0.42), stone)
	_box(self, SIGNAL_POST + Vector3(0, 0.53, 0), Vector3(0.53, 1.04, 0.48), iron)
	_box(self, SIGNAL_POST + Vector3(0.01, 0.79, 0.25), Vector3(0.35, 0.31, 0.045), wood)
	_lamp = _box(self, SIGNAL_POST + Vector3(0, 0.87, 0.28), Vector3(0.14, 0.08, 0.05), WARM)
	var circle := TorusMesh.new()
	circle.inner_radius = 0.83
	circle.outer_radius = 0.95
	_goal = _mesh(self, circle, SIGNAL_POST + Vector3.UP * 0.06, WARM, true)
	_device_label = _label(self, SIGNAL_POST + Vector3.UP * 1.35, "ТАБЛИЧКА", WARM)
	for dx in [-5.8, 5.8]:
		for dz in [-4.6, 4.6]:
			var where := PLAZA + Vector3(dx, 0.0, dz)
			_box(self, where + Vector3.UP * 0.48, Vector3(0.11, 0.96, 0.11), iron)
			_public_bulbs.append(_box(self, where + Vector3.UP * 1.01, Vector3(0.22, 0.14, 0.22), Color("#646964")))
	_plaza_glow = OmniLight3D.new()
	_plaza_glow.position = PLAZA + Vector3.UP * 3.8
	_plaza_glow.light_color = WARM
	_plaza_glow.light_energy = 0.55
	_plaza_glow.omni_range = 11.0
	_plaza_glow.shadow_enabled = false
	add_child(_plaza_glow)
	_character(NINA_POST, "НИНА · ДИСПЕТЧЕР", green, Color("#c49772"), false)
	_character(MAKS_POST, "МАКС · МАСТЕР", Color("#aa6234"), Color("#b17a57"), true)

func _character(at: Vector3, name_text: String, jacket: Color, skin: Color, cap: bool) -> void:
	var body := Node3D.new()
	body.position = at
	body.rotation.y = -0.60 if cap else 0.85
	add_child(body)
	_figures.append(body)
	var dark := Color("#272c38")
	var hair := Color("#35282c")
	_rounded(body, Vector3(0, 1.13, 0), Vector3(0.57, 0.69, 0.36), jacket)
	_box(body, Vector3(0, 1.22, -0.188), Vector3(0.041, 0.44, 0.023), Color("#d3b38b"))
	_box(body, Vector3(0, 1.45, -0.047), Vector3(0.35, 0.13, 0.31), dark)
	_rounded(body, Vector3(0, 1.66, -0.024), Vector3(0.32, 0.38, 0.31), skin)
	_rounded(body, Vector3(0, 1.79, 0.009), Vector3(0.36, 0.17, 0.34), dark if cap else hair)
	if cap:
		_box(body, Vector3(0, 1.77, -0.135), Vector3(0.36, 0.038, 0.22), dark)
	else:
		_rounded(body, Vector3(0.125, 1.69, 0.092), Vector3(0.13, 0.28, 0.15), hair)
	for side in [-1, 1]:
		_box(body, Vector3(side * 0.072, 1.687, -0.164), Vector3(0.034, 0.022, 0.025), dark)
		_rounded(body, Vector3(side * 0.133, 0.44, 0.02), Vector3(0.24, 0.72, 0.23), dark)
		_rounded(body, Vector3(side * 0.133, 0.113, -0.06), Vector3(0.25, 0.18, 0.32), hair)
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.27, 1.37, 0)
		arm.rotation.z = side * 0.19
		body.add_child(arm)
		_rounded(arm, Vector3(0, -0.22, 0), Vector3(0.185, 0.46, 0.19), jacket)
		_rounded(arm, Vector3(0, -0.461, 0), Vector3(0.14, 0.16, 0.14), skin)
		if side > 0:
			_arms.append(arm)
	_roles.append(_label(body, Vector3.UP * 2.06, name_text, COOL))

func _rounded(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var shape := SphereMesh.new()
	shape.radial_segments = 8
	shape.rings = 4
	shape.radius = 0.5
	shape.height = 1.0
	var out := _mesh(parent, shape, at, color)
	out.scale = size
	return out

func _label(parent: Node3D, at: Vector3, words: String, color: Color) -> Label3D:
	var label := Label3D.new()
	label.position = at
	label.text = words
	label.font_size = 30
	label.pixel_size = 0.012
	label.outline_size = 7
	label.modulate = color
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(label)
	return label

func _box(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return _mesh(parent, shape, at, color)

func _mesh(parent: Node3D, shape: Mesh, at: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	instance.material_override = _mat(color, glow)
	instance.position = at
	parent.add_child(instance)
	return instance

func _mat(color: Color, glow: bool) -> StandardMaterial3D:
	var key := "%s %s" % [color, glow]
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.83
	if glow:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_materials[key] = material
	return material

