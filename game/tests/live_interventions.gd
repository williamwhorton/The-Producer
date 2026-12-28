extends SceneTree

const Main = preload("res://main.gd")
const PreviewFixture = preload("res://tests/fixtures/preview_preparations.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const STEP := Main.TICK_USEC / 1_000_000.0
const PARLOR := &"parlor"
const A := &"test_a"
const B := &"test_b"
const WARD_SEED := 67

var _failures := 0
var _main: Main
var _action: OptionButton
var _pending: OptionButton
var _confirm: Button
var _cancel: Button
var _pause: Button
var _devices: Label
var _ring: Label3D
var _world: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _load_preview()
	await _check_unavailable()
	var ordinary_step := await _check_temperature()
	await _load_preview()
	await _check_ring(ordinary_step)
	await _load_preview()
	await _check_knock()
	await _load_preview()
	_check_creak()
	await _load_preview()
	_check_ordinary_poses()
	await _load_preview()
	await _check_bulb()
	await _load_preview()
	await _check_adjacent_effects()
	if _failures == 0:
		print("PASS: live prepared targets, confirmed orders, cancellation, pause, and visible reactions")
		print("PASS: the configured scene captions an unexplained knock without producer orders")
		print("PASS: the configured scene projects the ward gesture without exposing its result")
		print("PASS: ordinary preview routes repeatedly cross the prepared board with silence between cues")
		print("PASS: the configured scene shows pickup, travel, and reading while others rest or move")
		print("PASS: the live bulb order shows one localized flash and pop, then persistent Parlor dimming")
		print("PASS: adjacent audio withholds a local ring and captures the bulb pop without a source marker")
	quit(0 if _failures == 0 else 1)


func _load_preview() -> void:
	var scene := preload("res://main.tscn")
	if scene == null:
		push_error("Cannot load the configured main scene")
		quit(1)
		return
	# Use the two-room activity fixture for these cue and display regressions.
	if is_instance_valid(_main):
		_main.free()
	_main = scene.instantiate()
	_main.scenario_path = "res://tests/fixtures/original_activities.json"
	root.add_child(_main)
	_main.set_process(false)
	PreviewFixture.start(_main)
	_action = _main.get_node("HouseHUD/Interventions/Action")
	_pending = _main.get_node("HouseHUD/OrdersPanel/List/Pending")
	_confirm = _main.get_node("HouseHUD/Interventions/Confirm")
	_cancel = _main.get_node("HouseHUD/OrdersPanel/List/Cancel")
	_pause = _main.get_node("HouseHUD/TimeControls/Pause")
	_devices = _main.get_node("HouseHUD/Interventions/Devices")
	_world = _main.get_node("Dollhouse")
	_ring = _world.get_node("RingCue")
	await process_frame


func _check_creak() -> void:
	# Advance the regular preview, with no producer orders or injected perceptions.
	var caption: Label = _main.get_node("HouseHUD/Caption")
	_main._select_target(PARLOR, &"room", Vector3(-0.55, 0, 1.4))
	var board := Vector3(-1.5, 0, 0)
	var last_crossing := -10
	var crossings := 0
	_check(caption.text.is_empty(), "the prepared board is silent at launch")
	for tick in range(1, 121):
		var previous_a := _marker(A).position
		var previous_b := _marker(B).position
		_main._process(STEP)
		var crossed := (_marker(A).position == board and previous_a != board
				or _marker(B).position == board and previous_b != board)
		if crossed:
			last_crossing = tick
			crossings += 1
		_check(("Creak" in caption.text) == (tick - last_crossing < 3),
			"creak caption follows an ordinary footfall and expires at tick %d" % tick)
	_check(crossings >= 2, "the seed includes repeated crossings of the actual prepared board")


func _check_ordinary_poses() -> void:
	var picked_up := false
	var walked_with_book := false
	var read_at_spot := false
	var read_while_peer_moved := false
	for tick in range(1, 121):
		var previous_b := _marker(B).position
		_main._process(STEP)
		var pose := _pose(B)
		if pose == &"picks_up_book":
			if not picked_up:
				_check(_pose(A) in [&"standing_rest", &"seated_rest"],
						"the other contestant keeps resting during the first pickup")
			_check(_marker(B).position == Vector3(0.5, 0, -2), "pickup appears beside the bookshelf")
			picked_up = true
			walked_with_book = false
		elif pose == &"reading":
			_check(picked_up and walked_with_book and _marker(B).position == previous_b,
				"reading appears only after walking to a distinct cell and remaining there")
			read_at_spot = true
			read_while_peer_moved = read_while_peer_moved \
				or _main._runtime.camera_snapshot().contestants[0].activity == &"moving"
		elif picked_up and _marker(B).position != previous_b:
			walked_with_book = true
	_check(read_at_spot and read_while_peer_moved, "the seed includes reading while a peer keeps moving")


func _check_unavailable() -> void:
	_check(_confirm.disabled and _action.disabled and _pending.disabled,
			"the HUD needs a valid selected target and starts with an empty queue")
	await _select_floor(Vector3(0.50, 0, 1.0))
	_check(_confirm.disabled and _devices.text.is_empty(),
			"Study is selectable but neither intervention is prepared there")
	_main._confirm_action(&"hot")
	_main._confirm_action(&"ring")
	_main._confirm_action(&"pop_bulb")
	_main._confirm_action(&"cold")
	_check(_main._pending_orders.is_empty(), "invalid targets cannot submit prepared interventions")


func _check_temperature() -> Vector3:
	await _select_floor(Vector3(-0.55, 0, 1.4))
	_check(not _confirm.disabled and _action.item_count == 5
			and _devices.text == "Thermostat: Comfortable\nDisconnected phone: ready\nPrepared bulb: ready",
			"Parlor exposes the installed thermostat setpoint, ready phone and ready bulb")
	_click(_pause)
	_pick(_action, &"hot")
	_main._confirm_action(&"unknown")
	_check(_pending.disabled, "selecting an action is a draft and unknown actions do not queue")
	_click(_confirm)
	_pick(_action, &"cold")
	_click(_confirm)
	_pick(_action, &"ring")
	_click(_confirm)
	_check(_pending.item_count == 3 and not _cancel.disabled, "all confirmed orders are listed")
	_click(_main.get_node("HouseHUD/TimeControls/Orders"))
	await process_frame
	_pending.get_popup().index_pressed.emit(2)
	_click(_cancel)
	_pending.get_popup().index_pressed.emit(1)
	_click(_cancel)
	await _select_floor(Vector3(0.50, 0, 1.0))
	_check(_pending.item_count == 1 and _pending.text == "Parlor: Set hot" and _confirm.disabled,
			"changing selection leaves the confirmed target intact")
	var initial := _main._runtime.camera_snapshot()
	_main._process(STEP * 8)
	_check(_main._runtime.camera_snapshot() == initial and not _ring.visible
			and _main._runtime.thermostat_setting(PARLOR) == Runtime.Temperature.COMFORTABLE,
			"pause freezes cameras and neither command executes while paused")
	_click(_pause)
	_check(_cancel.disabled, "cancellation is unavailable while running")
	_main._process(STEP / 2)
	_check(_main._clock.current_tick() == 0 and not _pending.disabled,
			"a confirmed order remains pending until a tick is due")
	_main._process(STEP / 2)
	await _select_floor(Vector3(-0.55, 0, 1.4))
	_check(_main._clock.current_tick() == 1 and _pending.disabled and not _ring.visible
			and _devices.text.begins_with("Thermostat: Hot"),
			"only the uncancelled heat order executes on the first tick after resume")
	_main._process(STEP)
	_check(_pose(A) not in [&"fans_self", &"rubs_arms"] and _pose(B) not in [&"fans_self", &"rubs_arms"],
			"an immediate setpoint change is not an immediate camera reaction")
	_main._process(STEP)
	var ordinary_step := _marker(A).position
	_check(_advance_until_pose(&"fans_self"), "sustained heat can produce a visible action")

	_pick(_action, &"cold")
	_click(_confirm)
	_main._process(STEP)
	_check(_devices.text.begins_with("Thermostat: Cold")
			and (_pose(A) == &"rubs_arms" or _advance_until_pose(&"rubs_arms")),
			"the running cold order and reaction work")
	_pick(_action, &"comfortable")
	_click(_confirm)
	_main._process(STEP)
	_check(_devices.text.begins_with("Thermostat: Comfortable"), "comfort reset executes")
	var discomfort := [&"fans_self", &"rubs_arms"]
	for i in range(12):
		_check(_pose(A) not in discomfort and _pose(B) not in discomfort,
				"comfortable rooms produce no discomfort gesture")
		_main._process(STEP)
	return ordinary_step


func _check_ring(ordinary_step: Vector3) -> void:
	await _select_floor(Vector3(-0.55, 0, 1.4))
	_click(_pause)
	_pick(_action, &"ring")
	_click(_confirm)
	_main._process(STEP * 8)
	_check(not _ring.visible and _pose(A) == &"stationary", "queued ring is silent during pause")
	_click(_pause)
	_main._process(STEP)
	_check(_ring.visible and _ring.position.is_equal_approx(Vector3(-2.10, 1.55, -0.81))
			and _ring.text == "BRRING!" and _pending.disabled,
			"the captured ring is rendered at the prepared phone on the first tick")
	_check(_pose(A) == &"turns_toward_sound" and _pose(B) == &"stationary",
			"the witness's visible action is projected; the other-room contestant does not react")
	var frame := _main._runtime.camera_snapshot()
	var observation: Dictionary = frame.contestants.front()
	_check(observation.size() == 7 and observation.gesture == &"turns_toward_sound"
			and observation.facing == Vector2i(0, -1)
			and observation.activity == &"stationary" and observation.source == &"house_cameras"
			and observation.location.size() == 2,
			"the camera reveals a physical gesture alongside the existing fields, never the route")
	_check(_main._runtime.take_audible_events().is_empty()
			and _main._runtime._observations.attended_speech_history().is_empty(),
			"the scene consumes the cue once without generating a call or transcript")
	_main._process(STEP)
	_main._process(STEP)
	_check(_marker(A).position != ordinary_step,
			"the witness changes course rather than following the whole ordinary route")
	_check(not _ring.visible, "the brief ring cue expires")

	var speed: OptionButton = _main.get_node("HouseHUD/TimeControls/Speed")
	speed.get_popup().index_pressed.emit(3)
	_click(_confirm)
	_main._process(STEP)
	_check(_main._clock.current_tick() == 7 and _ring.visible,
			"the ring remains visible even when multiple ticks advance in a render frame")


func _check_knock() -> void:
	# Match the counterplay regression seed for its known lone and paired attempts.
	_main._clock._rng.seed = WARD_SEED
	_main._runtime._emergence._rng.seed = WARD_SEED ^ _main._runtime._emergence._SEED_SALT
	# Keep the live controls available through the later ward so this fixture
	# can distinguish a new producer action from the existing five choices.
	_main._runtime._emergence._anchor_threshold = 1000
	var caption: Label = _main.get_node("HouseHUD/Caption")
	await _select_floor(Vector3(-0.55, 0, 1.4))
	_click(_pause)
	_pick(_action, &"hot")
	_click(_confirm)
	_click(_pause)
	_main._process(STEP)
	_check("Knock" not in caption.text, "the heat order and silent emergence show no knock")
	await process_frame
	_main._process(STEP)
	_check("Knock" in caption.text and not _ring.visible
			and _main._pending_orders.is_empty() and _action.item_count == 5,
			"tick 2 captions a captured knock without pinning its hidden origin")
	await process_frame
	await process_frame
	_main._process(STEP)
	_main._process(STEP)
	_main._process(STEP)
	_check("Knock" not in caption.text and _main._clock.current_tick() == 5, "the cue fades as time continues")

	for tick in range(6, 71):
		_main._process(STEP)
		if tick in [16, 59]:
			_check(_pose(B) == &"raises_hands" and _action.item_count == 5,
					"ward at tick %d shows only a physical gesture and no producer control" % tick)
			await process_frame
			await process_frame
		if tick in [19, 70]:
			_check("Knock" in caption.text, "knocks continue after failure and return after suppression")
			await process_frame
			await process_frame
		if tick >= 60 and tick <= 67:
			_check("Knock" not in caption.text, "the successful attempt leaves the room quiet")


func _check_bulb() -> void:
	await _select_floor(Vector3(-0.55, 0, 1.4))
	var flash: MeshInstance3D = _world.get_node("BulbFlash")
	var pop: Label3D = _world.get_node("PopCue")
	var parlor: MeshInstance3D = _world._floors[PARLOR]
	var study: MeshInstance3D = _world._floors[&"study"]
	var parlor_before: Color = parlor.mesh.material.albedo_color
	var highlight_before: Color = parlor.material_override.albedo_color
	var study_before: Color = study.mesh.material.albedo_color
	_click(_pause)
	_pick(_action, &"pop_bulb")
	_click(_confirm)
	_click(_confirm)
	_main._process(STEP * 4)
	_check(_pending.item_count == 2 and not flash.visible and not pop.visible
			and parlor.mesh.material.albedo_color == parlor_before, "pending orders leave the bulb lit")
	await process_frame
	_click(_pause)
	_main._process(STEP)
	_check(flash.visible and flash.position.is_equal_approx(Vector3(-2.5, _world.BULB_HEIGHT, 1))
			and pop.visible and pop.text == "POP!"
			and pop.position.is_equal_approx(Vector3(-2.5, _world.BULB_HEIGHT + 0.35, 1))
			and _devices.text.ends_with("Bulb: spent") and _action.item_count == 4 and _pending.disabled,
			"the first resumed tick shows flash and sound at the fixture, then removes the spent order")
	_check(parlor.mesh.material.albedo_color.v < parlor_before.v
			and parlor.material_override.albedo_color.v < highlight_before.v
			and study.mesh.material.albedo_color == study_before,
			"only the Parlor dims, even with its floor selected")
	await process_frame
	await process_frame
	_main._process(STEP * 4)
	_check(not flash.visible and not pop.visible and parlor.mesh.material.albedo_color.v < parlor_before.v,
			"the brief cues expire while the Parlor stays dim")
	await _select_floor(Vector3(0.50, 0, 0))
	_check(_confirm.disabled and parlor.material_override == null
			and parlor.mesh.material.albedo_color.v < parlor_before.v,
			"Study offers no trigger and changing rooms does not clear dimming")
	await _select_floor(Vector3(-0.55, 0, 1.4))
	await process_frame
	_check(_main._runtime.replace_spent_bulb(PARLOR), "a trusted replacement is accepted")
	_main._process(STEP)
	_check(parlor.mesh.material.albedo_color == parlor_before
			and parlor.material_override.albedo_color == highlight_before
			and _devices.text.ends_with("Bulb: replaced") and _action.item_count == 4,
			"replacement restores lighting without offering repair or another pop")


func _advance_until_pose(pose: StringName) -> bool:
	for i in range(24):
		_main._process(STEP)
		if _pose(A) == pose or _pose(B) == pose:
			return true
	return false


func _check_adjacent_effects() -> void:
	await _select_floor(Vector3(-2.10, 0.58, -0.81))
	_check(_main._selected_target == &"phone" and _action.item_count == 1,
			"direct phone selection offers only the phone order")
	_click(_pause)
	_click(_confirm)
	await _select_floor(Vector3(-2.5, _world.BULB_HEIGHT, 1.0))
	_check(_main._selected_target == &"bulb" and _action.item_count == 1,
			"direct bulb selection offers only the bulb order")
	_click(_confirm)
	await _select_floor(Vector3(0.50, 0, 0))
	_click(_pause)
	_main._process(STEP)
	var caption: Label = _main.get_node("HouseHUD/Caption")
	var pop: Label3D = _world.get_node("PopCue")
	var flash: MeshInstance3D = _world.get_node("BulbFlash")
	var audio: AudioStreamPlayer = _world.get_node("PopAudio")
	_check(_main._selected_room == &"study" and not _ring.visible and not pop.visible
			and flash.visible and caption.text == "Sharp pop" and _pending.disabled and audio.playing,
			"adjacent audio hears an unlocated pop but misses the ring; cameras still show the flash")
	if audio.playing:
		await audio.finished


func _marker(id: StringName) -> Node3D:
	return _world._contestant_markers[id]


func _pose(id: StringName) -> StringName:
	return _marker(id).get_node("PickBody/Figure").pose


func _pick(options: OptionButton, action: StringName) -> void:
	for index in options.item_count:
		if options.get_item_metadata(index) == action:
			options.get_popup().index_pressed.emit(index)
			return
	_check(false, "the requested action is offered")


func _select_floor(world_position: Vector3) -> void:
	_click_at(root.get_camera_3d().unproject_position(world_position))
	await physics_frame
	await physics_frame


func _click(button: Button) -> void:
	_click_at(button.get_global_rect().get_center())


func _click_at(position: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
