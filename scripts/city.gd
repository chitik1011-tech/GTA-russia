extends Node3D
## Deterministic, original geometry for Severograd. World coordinates are metres.

const STEP := 36.0
const EDGE := 180.0
const ROAD := 11.6
const CHUNK := 72.0

const PALETTE := {
	"road": "#343b41", "road_alt": "#394048", "concrete": "#8f9695", "curb": "#b6bbaf",
	"stripe": "#c0ad7b", "crossing": "#bfc5bf", "dark": "#252d36", "base": "#515862",
	"cream": "#b8ab90", "green": "#708b86", "brick": "#99685a", "gray": "#859096",
	"ochre": "#b49a68", "blue": "#627c91", "tile": "#c4b8a1", "roof": "#424d55",
	"glass": "#405f71", "window_light": "#c7a86f", "soil": "#53634b", "leaves": "#4d6549",
	"leaves_alt": "#62744e", "trunk": "#56493e", "metal": "#454e54", "lamp": "#dfe0bf",
	"accent": "#954d40", "grass": "#657355", "water": "#547987", "bollard": "#6c543a"
}

var _rng := RandomNumberGenerator.new()
var _boxes: Dictionary = {}
var _rounds: Dictionary = {}
var _materials: Dictionary = {}
var _box_mesh := BoxMesh.new()
var _tree_mesh := SphereMesh.new()

func _ready() -> void:
	_rng.seed = 4206731
	_tree_mesh.radial_segments = 8
	_tree_mesh.rings = 4
	_tree_mesh.radius = 0.5
	_tree_mesh.height = 1.0
	for key: String in PALETTE:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(PALETTE[key])
		mat.roughness = 0.9
		if key == "glass":
			mat.roughness = 0.28
			mat.metallic = 0.25
		elif key == "window_light" or key == "lamp":
			mat.emission_enabled = true
			mat.emission = mat.albedo_color * 0.43
		_materials[key] = mat
	_roads()
	_tram_boulevard()
	for x in range(-5, 5):
		for z in range(-5, 5):
			_block(x, z)
	_central_plaza(Vector3(-18, 0, -18))
	_batch(_boxes, _box_mesh)
	_batch(_rounds, _tree_mesh)
	_boxes.clear()
	_rounds.clear()

func _remember(to: Dictionary, key: String, p: Vector3, size: Vector3) -> void:
	var cx := floori((p.x + EDGE) / CHUNK)
	var cz := floori((p.z + EDGE) / CHUNK)
	var id := "%s|%d|%d" % [key, cx, cz]
	if not to.has(id):
		to[id] = []
	to[id].append(Transform3D(Basis.from_scale(size), p))

func _visual(key: String, p: Vector3, size: Vector3) -> void:
	_remember(_boxes, key, p, size)

func _batch(collection: Dictionary, mesh: Mesh) -> void:
	for id: String in collection:
		var transforms: Array = collection[id]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			mm.set_instance_transform(i, transforms[i])
		var draw := MultiMeshInstance3D.new()
		draw.multimesh = mm
		var material_key := id.get_slice("|", 0)
		draw.material_override = _materials[material_key]
		if material_key not in ["cream", "green", "brick", "gray", "ochre", "blue", "roof", "leaves", "leaves_alt"]:
			draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(draw)

func _solid(body: StaticBody3D, p: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = p
	body.add_child(collider)

func _roads() -> void:
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	add_child(ground)
	_solid(ground, Vector3(0, -0.5, 0), Vector3(380, 1, 380))
	_visual("road", Vector3(0, -0.08, 0), Vector3(380, 0.16, 380))
	for k in range(-5, 6):
		var street := k * STEP
		for i in range(-5, 5):
			for dash in [-9.0, -3.0, 3.0, 9.0]:
				var along: float = (i + 0.5) * STEP + dash
				_visual("stripe", Vector3(street, 0.016, along), Vector3(0.10, 0.018, 2.4))
				_visual("stripe", Vector3(along, 0.016, street), Vector3(2.4, 0.018, 0.10))
			if k % 2 == 0:
				for side in [-1, 1]:
					var stop: float = i * STEP + 7.6 * side
					if stop >= -EDGE and stop <= EDGE:
						for band in range(-4, 5):
							_visual("crossing", Vector3(street + band * 1.03, 0.018, stop), Vector3(0.52, 0.014, 1.8))
							_visual("crossing", Vector3(stop, 0.020, street + band * 1.03), Vector3(1.8, 0.014, 0.52))
	for side in [-1, 1]:
		_solid(ground, Vector3(side * 182.0, 2.4, 0), Vector3(1, 5, 366))
		_solid(ground, Vector3(0, 2.4, side * 182.0), Vector3(366, 5, 1))

func _block(gx: int, gz: int) -> void:
	var c := Vector3((gx + 0.5) * STEP, 0, (gz + 0.5) * STEP)
	var body := StaticBody3D.new()
	body.name = "Block_%d_%d" % [gx, gz]
	body.position = c
	add_child(body)
	var pave := STEP - ROAD
	_visual("curb", c + Vector3(0, 0.045, 0), Vector3(pave, 0.09, pave))
	_visual("concrete", c + Vector3(0, 0.085, 0), Vector3(pave - 0.25, 0.05, pave - 0.25))
	# Keep vehicle movement predictable when crossing the 11 cm curb.
	_solid(body, Vector3(0, -0.025, 0), Vector3(pave, 0.11, pave))
	for s in [-1, 1]:
		_lamppost(c + Vector3(11.25 * s, 0, 11.25 * s), s)
	if Vector2i(gx, gz) == Vector2i(-1, -1):
		return
	if Vector2i(gx, gz) in [ Vector2i(1, -2), Vector2i(-3, 2), Vector2i(3, 3)]:
		_park(c)
		return
	if Vector2i(gx, gz) == Vector2i(0, -1):
		_cinema(c, body)
		return
	if Vector2i(gx, gz) == Vector2i(-2, -2):
		_station(c, body)
		return
	if absi(gx) >= 4 or absi(gz) >= 4:
		if (gx + gz) % 3 == 0:
			_park(c)
			return
	var styles: Array[String] = ["cream", "green", "brick", "gray", "ochre", "blue"]
	var pick := styles[_rng.randi_range(0, styles.size() - 1)]
	var height := _rng.randf_range(7.5, 19.5)
	if (gx + gz) % 5 == 0:
		_apartment(c, body, Vector3(0, 0, -2.7), 18.2, 9.0, height, pick)
		_apartment(c, body, Vector3(5, 0, 6.7), 8.5, 5.0, 4.7, "brick")
		_tree(c + Vector3(-6, 0, 6), 2.6)
	else:
		_apartment(c, body, Vector3(-4.75, 0, -1.6), 7.0, 12.7, height, pick)
		_apartment(c, body, Vector3(5.1, 0, 2.6), 7.2, 10.1, height * 0.76, styles[(gx + gz + 24) % styles.size()])
		_tree(c + Vector3(-4.8, 0, 8.8), 2.7)

func _apartment(c: Vector3, body: StaticBody3D, offset: Vector3, w: float, d: float, h: float, key: String) -> void:
	var p := c + offset
	_visual(key, p + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_solid(body, offset + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_visual("base", p + Vector3(0, 0.63, 0), Vector3(w + 0.07, 1.24, d + 0.07))
	_visual("roof", p + Vector3(0, h + 0.10, 0), Vector3(w + 0.28, 0.20, d + 0.28))
	_visual("roof", p + Vector3(w * 0.22, h + 0.55, -d * 0.18), Vector3(1.5, 0.90, 2.0))
	_visual("dark", p + Vector3(0, 0.97, d * 0.5 + 0.047), Vector3(1.45, 1.93, 0.095))
	_visual("tile", p + Vector3(0, 2.12, d * 0.5 + 0.30), Vector3(2.4, 0.18, 0.65))
	var floors := floori((h - 0.75) / 2.65)
	for y in range(floors):
		var elev := 2.0 + y * 2.65
		for i in range(floori(w / 2.15)):
			var dx := -w * 0.5 + 1.22 + i * 2.12
			var light := "window_light" if (i + y * 7 + floori(p.x)) % 13 == 0 else "glass"
			_visual(light, p + Vector3(dx, elev, d * 0.5 + 0.025), Vector3(0.98, 1.10, 0.055))
			_visual("glass", p + Vector3(dx, elev, -d * 0.5 - 0.025), Vector3(0.98, 1.10, 0.055))
			if y > 0 and i == 1 and key != "gray":
				_visual("base", p + Vector3(dx, elev - 0.55, d * 0.5 + 0.30), Vector3(1.55, 0.12, 0.65))
				_visual("tile", p + Vector3(dx, elev - 0.23, d * 0.5 + 0.63), Vector3(1.55, 0.49, 0.065))
		for i in range(floori(d / 3.0)):
			var dz := -d * 0.5 + 1.4 + i * 2.88
			for side in [-1, 1]:
				_visual("glass", p + Vector3(side * (w * 0.5 + 0.027), elev, dz), Vector3(0.055, 1.12, 1.08))

func _tree(p: Vector3, height: float) -> void:
	_visual("trunk", p + Vector3(0, height * 0.39, 0), Vector3(0.17, height * 0.76, 0.17))
	var key := "leaves" if _rng.randi_range(0, 1) == 0 else "leaves_alt"
	_remember(_rounds, key, p + Vector3(0, height * 0.80, 0), Vector3(height * 0.79, height * 0.74, height * 0.73))
	_remember(_rounds, key, p + Vector3(-0.45, height * 0.87, 0.28), Vector3(height * 0.62, height * 0.64, height * 0.60))

func _lamppost(p: Vector3, side: int) -> void:
	_visual("metal", p + Vector3(0, 2.12, 0), Vector3(0.13, 4.18, 0.13))
	_visual("metal", p + Vector3(side * 0.27, 4.17, 0), Vector3(0.59, 0.12, 0.15))
	_visual("lamp", p + Vector3(side * 0.54, 4.10, 0), Vector3(0.33, 0.16, 0.16))

func _park(c: Vector3) -> void:
	for off in [Vector2(-5.65, -5.65), Vector2(5.65, -5.65), Vector2(-5.65, 5.65), Vector2(5.65, 5.65)]:
		_visual("grass", c + Vector3(off.x, 0.13, off.y), Vector3(8.7, 0.08, 8.7))
		_tree(c + Vector3(off.x - 1.6, 0, off.y + 1.1), _rng.randf_range(2.9, 4.15))
		_tree(c + Vector3(off.x + 1.8, 0, off.y - 1.0), _rng.randf_range(2.5, 3.7))
		_visual("trunk", c + Vector3(off.x, 0.62, off.y * 0.58), Vector3(1.65, 0.12, 0.40))
		_visual("metal", c + Vector3(off.x, 0.35, off.y * 0.58), Vector3(1.36, 0.52, 0.14))
	_visual("tile", c + Vector3(0, 0.22, 0), Vector3(3.2, 0.33, 3.2))
	_visual("water", c + Vector3(0, 0.40, 0), Vector3(2.7, 0.05, 2.7))
	_visual("base", c + Vector3(0, 0.73, 0), Vector3(0.55, 0.77, 0.55))

func _cinema(c: Vector3, body: StaticBody3D) -> void:
	_apartment(c, body, Vector3(0, 0, -2.8), 18.2, 12.1, 8.9, "cream")
	_visual("accent", c + Vector3(0, 6.25, 3.33), Vector3(15.8, 1.48, 0.22))
	_visual("tile", c + Vector3(0, 2.85, 4.20), Vector3(17.2, 0.32, 2.1))
	for x in [-7.7, -3.8, 3.8, 7.7]:
		_visual("tile", c + Vector3(x, 1.48, 4.7), Vector3(0.42, 2.75, 0.42))
	_sign("КИНОТЕАТР  «МАЯК»", c + Vector3(0, 6.24, 3.49), Color("#f3d9b2"), 54)
	_cinema_mosaic(c + Vector3(-9.13, 4.65, -2.8))

func _station(c: Vector3, body: StaticBody3D) -> void:
	_apartment(c, body, Vector3(0, 0, -3.1), 18.4, 9.5, 6.6, "ochre")
	_apartment(c, body, Vector3(0, 0, -3.3), 5.1, 6.5, 14.2, "brick")
	_visual("tile", c + Vector3(0, 12.34, 0.01), Vector3(1.48, 1.48, 0.10))
	_sign("◷", c + Vector3(0, 12.32, 0.08), Color("#383b3c"), 78)
	_sign("СЕВЕРОРЕЧЕНСК", c + Vector3(0, 4.30, 1.72), Color("#f0d7b5"), 43)

func _sign(value: String, p: Vector3, color: Color, font: int) -> void:
	var panel := Label3D.new()
	panel.text = value
	panel.position = p
	panel.font_size = font
	panel.outline_size = 3
	panel.pixel_size = 0.017
	panel.modulate = color
	add_child(panel)

func _tram_boulevard() -> void:
	# All rail meshes are flush scenery; traffic and player keep the original road.
	for part in range(-5, 5):
		var z := (part + 0.5) * STEP
		for rail in [-3.3, -2.1, 2.1, 3.3]:
			_visual("metal", Vector3(rail, 0.032, z), Vector3(0.06, 0.019, STEP))
		for lane in [-2.7, 2.7]:
			_visual("metal", Vector3(lane, 5.84, z), Vector3(0.028, 0.028, STEP))
		var mast_x := 7.25 if part % 2 == 0 else -7.25
		_visual("metal", Vector3(mast_x, 3.0, z), Vector3(0.18, 5.90, 0.18))
		_visual("metal", Vector3(mast_x * 0.25, 5.86, z), Vector3(11.0, 0.035, 0.035))
	for z in [-49.0, 50.0]:
		_visual("green", Vector3(9.25, 2.61, z), Vector3(3.2, 0.14, 1.30))
		_visual("glass", Vector3(9.85, 1.53, z), Vector3(0.07, 2.16, 2.85))
		for dz in [-1.4, 1.4]:
			_visual("metal", Vector3(9.87, 1.35, z + dz), Vector3(0.12, 2.65, 0.12))
		_visual("trunk", Vector3(9.42, 0.67, z), Vector3(0.65, 0.12, 2.1))
		_sign("ТРАМВАЙ   01", Vector3(8.7, 2.94, z + 1.1), Color("#f1e4c9"), 30)

func _central_plaza(c: Vector3) -> void:
	_visual("gray", c + Vector3(0, 0.15, 0), Vector3(15.1, 0.035, 15.1))
	for i in range(-3, 4):
		_visual("tile", c + Vector3(i * 2.1, 0.174, 0), Vector3(0.05, 0.008, 15.1))
		_visual("tile", c + Vector3(0, 0.175, i * 2.1), Vector3(15.1, 0.008, 0.05))
	_visual("gray", c + Vector3(0, 0.32, 0), Vector3(4.65, 0.33, 4.65))
	_visual("water", c + Vector3(0, 0.51, 0), Vector3(4.08, 0.038, 4.08))
	_visual("tile", c + Vector3(0, 0.66, 0), Vector3(1.6, 0.31, 1.6))
	for i in range(5):
		var width := 0.92 - i * 0.1
		_visual("green", c + Vector3(0, 0.95 + i * 0.32, 0), Vector3(width, 0.34, width))
	_visual("lamp", c + Vector3(0, 2.52, 0), Vector3(0.52, 0.26, 0.52))
	_sign("ПЛОЩАДЬ  РЕЧНИКОВ", c + Vector3(0, 0.92, 2.37), Color("#efe2c9"), 31)

func _cinema_mosaic(p: Vector3) -> void:
	_visual("gray", p, Vector3(0.14, 4.0, 6.68))
	for row in range(9):
		for col in range(15):
			var key := "green" if row < 3 else "blue"
			if (Vector2(col, row) - Vector2(10.3, 6.1)).length_squared() < 7.9:
				key = "ochre"
			if row in [2, 3, 4, 5, 6] and col in [4, 5]:
				key = "tile" if row % 2 == 0 else "accent"
			if row >= 7 and col in [3, 4, 5, 6]:
				key = "tile" if row == 7 else "accent"
			_visual(key, p + Vector3(-0.085, (row - 4) * 0.425, (col - 7) * 0.425), Vector3(0.045, 0.40, 0.40))
