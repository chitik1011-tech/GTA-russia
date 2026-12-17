extends SceneTree
## Runs the integrated project entry scene. The CI runner uses isolated Godot data.
const World = preload("res://main.tscn")

var failures: PackedStringArray = []
var fixed_steps: int = 0

func _initialize() -> void:
	call_deferred("_run")

func require(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
		printerr("CHECK FAILED: ", label)

func frames(count: int) -> void:
	for i in range(count):
		await physics_frame
		await process_frame
		fixed_steps += 1

func _run() -> void:
	var game = World.instantiate()
	root.add_child(game)
	await frames(9)
	require(game.player.is_on_floor(), "player stands on actual city collision")
	require(game.camera.current, "main scene has an active 3D camera")
	require(game.hud != null and game.traffic != null, "HUD and living city created")
	game._toggle_pause()
	require(paused and game.pause_menu.visible and Input.emulate_mouse_from_touch, "pause menu accepts mobile touch")
	game._toggle_pause()
	require(not paused and not Input.emulate_mouse_from_touch, "raw multitouch restored after pause")
	var start: Vector3 = game.player.position
	Input.action_press("forward")
	await frames(35)
	Input.action_release("forward")
	require(game.player.position.z < start.z - 1.0, "walk input moves the player")
	game.player.position = game.car.position + Vector3(3.0, 0.1, 0.0)
	game.hud._emit_action(&"vehicle", true)
	game.hud._emit_action(&"vehicle", false)
	await frames(2)
	require(game.in_car and game.car.controlled, "nearby car can be entered")
	var car_start: Vector3 = game.car.position
	Input.action_press("accelerate")
	await frames(60)
	Input.action_release("accelerate")
	require(game.car.speed_kmh() > 5.0 and game.car.position.z < car_start.z - 1.0, "car accelerates along the road")
	game._set_driver(false)
	require(not game.in_car and game.player.visible, "can return to on-foot mode")
	game.missions.restore({})
	game.missions.interact(Vector3(0, 0, -36), false)
	game.missions.interact(Vector3(72, 0, -36), false)
	require(game.missions.stage == 2 and game.missions.wanted == 1, "story reward and police state advance")
	game.missions.interact(Vector3(72, 0, 108), false)
	require(game.missions.stage == 2, "pursuit stage requires a vehicle")
	game.missions.interact(Vector3(72, 0, 108), true)
	game.missions.interact(Vector3(-72, 0, 108), true)
	game.missions.interact(Vector3(-36, 0, 0), false)
	require(game.missions.stage == 5 and game.missions.wanted == 0, "first arc clears wanted while retaining new story")
	game.missions.interact(Vector3(0, 0, 72), true)
	for gate in [Vector3(36, 0, 72), Vector3(36, 0, 144), Vector3(-36, 0, 144), Vector3(-36, 0, 72), Vector3(0, 0, 72)]:
		game.missions.tick(1.0, gate, true)
	require(game.missions.race_best > 0.0, "checkpoint race completes and sets record")
	game._save_game()
	game.missions.restore({})
	game._load_game()
	require(game.missions.stage == 5 and game.missions.race_best > 0.0, "save is read back through game session")

	var arena := Vector3(108, 0, -108)
	game.missions.interact(Vector3(72, 0, -36), false)
	game.missions.interact(Vector3(108, 0, -72), false)
	require(game.missions.stage == 7, "old stage-five save continues into the second arc")
	game.missions.interact(arena, true)
	require(not game.combat.active, "arena cannot start while driving")
	game.player.position = arena
	game.missions.interact(arena, false)
	require(game.combat.active and game.combat.remaining == 4, "combat scene spawns through story interaction")
	game.combat.tick(0.016, arena + Vector3(45, 0, 0), false, game._world_exclusions())
	require(not game.combat.active and game.missions.stage == 7, "combat failure remains retryable")
	game.player.position = arena
	game.missions.interact(arena, false)
	for i in range(4):
		if game.combat.opponents.is_empty():
			break
		var robot: Node3D = game.combat.opponents[0].actor
		var aim := (robot.position - arena).normalized()
		for shot in range(2):
			game.combat.cooldown = 0.0
			game.combat.fire(arena, aim, game._world_exclusions())
	require(game.missions.stage == 8 and not game.combat.active, "pulses clear the encounter and advance story")
	game.missions.interact(Vector3(0, 0, -144), false)
	game.missions.interact(Vector3(-108, 0, -108), false)
	require(game.missions.stage == 10, "new campaign can reach its ending")
	var before_courier: int = game.missions.cash
	game.missions.interact(Vector3(-108, 0, 36), false)
	game.missions.interact(Vector3(-108, 0, 72), false)
	require(game.missions.courier_done and game.missions.cash == before_courier + 550, "courier task pays once")
	game.car.position = Vector3(36, 0, 12)
	game.player.position = Vector3(37, 0, 12)
	game._use_garage()
	game._use_garage()
	require(game.tune_level == 2 and game.car.get_meta("garage_tune") == 2, "garage has persistent successive upgrades")
	game._save_game()
	game.missions.restore({})
	game._load_game()
	require(game.missions.stage == 10 and game.missions.courier_done and game.tune_level == 2, "expanded game state persists")

	var nina := Vector3(-23.3, 0.17, -13.6)
	var maks := Vector3(-12.2, 0.17, -21.8)
	var device := Vector3(-23.5, 0.17, -23.8)
	var cash_before_plaza: int = game.missions.cash
	var story_before_plaza: int = game.missions.stage
	game.player.position = nina
	game._interact_with_city()
	require(game.district.district_stage == 1 and game.district.line.begins_with("Нина"), "actual game interaction opens plaza story")
	require(not game.district.try_interact(device, true), "plaza fixture cannot be read from a vehicle")
	game.player.position = device
	game._interact_with_city()
	require(game.district.district_stage == 2, "interactive fixture unlocks a choice")
	game.player.position = maks
	game._interact_with_city()
	require(game.district.district_stage == 4 and game.district._plaza_glow.visible, "community choice visibly turns on plaza lighting")
	game.player.position = nina
	game._interact_with_city()
	require(game.missions.cash == cash_before_plaza, "community choice cannot also claim the cash")
	game._save_game()
	game.district.restore({})
	game._load_game()
	require(game.district.district_stage == 4 and game.district._plaza_glow.visible, "plaza choice and light survive save and relaunch")
	game.district.restore({"stage": 2})
	game._interact_with_city()
	game._interact_with_city()
	require(game.missions.cash == cash_before_plaza + 600 and game.missions.stage == story_before_plaza, "cash choice pays once without affecting main story")
	game.queue_free()
	await process_frame
	if failures.is_empty():
		print("GTA_RUSSIA_SMOKE_PASS (%d physics steps)" % fixed_steps)
		quit(0)
	else:
		print("GTA_RUSSIA_SMOKE_FAIL: ", failures)
		quit(1)
