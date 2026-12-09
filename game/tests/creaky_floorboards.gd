extends SceneTree

const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Projector = preload("res://observation/observation_projector.gd")

const TICK_USEC := 100
const WALKER := &"walker"
const NEARBY := &"nearby"
const DISTANT := &"distant"
const PARLOR := &"parlor"
const STUDY := &"study"
const START := Vector3i(-3, 0, 2)
const FIRST_BOARD := Vector3i(-3, 0, 1)
const SECOND_BOARD := Vector3i(-2, 0, 0)

var _failures := 0


func _initialize() -> void:
	var covered := _run(true, [PARLOR], false)
	var uncovered := _run(true, [STUDY], false)
	var control := _run(false, [PARLOR, STUDY], false)
	_check(covered == _run(true, [PARLOR], true),
			"the same footsteps, memories and observations repeat at 2x")
	_check(covered.sounds == [_creak(FIRST_BOARD, 2), _creak(SECOND_BOARD, 4),
			_creak(SECOND_BOARD, 5)], "one sound per step onto prepared cells, including revisits")
	_check(control.sounds.is_empty() and uncovered.sounds.is_empty(),
			"no creaks without prepared boards, and no projection without source-room audio coverage")
	_check(covered.states == uncovered.states and covered.cameras == control.cameras,
			"audio coverage does not change contestants' hearing, and appraisal does not script movement")
	var first_memory := [{"tick": 2, "cell": FIRST_BOARD, "cue": Runtime.Cue.FLOORBOARD_CREAK}]
	_check(covered.states[1][WALKER].memory == first_memory
			and covered.states[1][NEARBY].memory == first_memory
			and covered.states[1][WALKER].fear == 1 and covered.states[1][NEARBY].fear == 1,
			"the stepper and a nearby occupant privately appraise the first audible cue")
	_check(covered.states[4][WALKER].memory.size() == 3
			and covered.states[4][NEARBY].memory.size() == 3
			and covered.states[4][WALKER].fear == 0 and covered.states[4][NEARBY].fear == 0,
			"familiar listeners keep noticing creaks without renewed unease")
	for tick in range(5):
		_check(covered.states[tick][DISTANT] == control.states[tick][DISTANT],
				"study occupant remains unaffected while in another room")
	_check(covered.states[5][WALKER].fear == control.states[5][WALKER].fear
			and covered.states[5][WALKER].ring_familiarity == 1
			and covered.states[5][WALKER].memory.back().cue == Runtime.Cue.TELEPHONE_RING,
			"creak familiarity does not attenuate the first telephone ring")
	if _failures == 0:
		print("PASS: prepared footsteps, room-local hearing, cue-specific habituation, and authorized creaks")
	quit(0 if _failures == 0 else 1)


func _run(prepared: bool, audio_rooms: Array, fast: bool) -> Dictionary:
	var clock := Scheduler.new(21, TICK_USEC, 2, 4)
	var cast: Dictionary[StringName, Dictionary] = {
		WALKER: {"start_cell": START, "room_id": PARLOR},
		NEARBY: {"start_cell": Vector3i(-4, 0, 0), "room_id": PARLOR},
		DISTANT: {"start_cell": Vector3i(1, 0, 1), "room_id": STUDY},
	}
	var cells := [START, FIRST_BOARD, SECOND_BOARD, SECOND_BOARD, Vector3i(2, 0, 3), "invalid"]
	var projector := Projector.new([PARLOR, STUDY], audio_rooms)
	var runtime := Runtime.new(cast, clock, {}, {}, {}, &"front", {
		"creaky_cells": cells if prepared else [],
		"telephone": {"cell": Vector3i(-2, 0, 1), "disconnected": true, "ringer_prepared": true},
	}, projector)
	cells.clear()
	_check(runtime.take_audible_events().is_empty(), "spawning on prepared boards is silent")
	clock.set_paused(true)
	clock.advance(10 * TICK_USEC)
	_check(runtime.take_audible_events().is_empty() and clock.current_tick() == 0,
			"pause cannot generate a footstep or advance appraisal")
	clock.set_paused(false)
	if fast:
		clock.set_speed(Scheduler.Speed.FAST)
	var elapsed := TICK_USEC / 2 if fast else TICK_USEC
	var result := {"sounds": [], "states": [], "cameras": []}
	# Control occupancy and steps here; the live scene separately exercises
	# unmodified seed-driven routes over its board.
	for id: StringName in cast:
		var actor: Dictionary = runtime._actors[id]
		actor.activity = &"rest"
		actor.ordinary = {"phase": Runtime.OrdinaryPhase.SUSTAIN, "target": actor.cell,
			"remaining": 5, "holds_book": false}
	for tick in range(1, 6):
		if tick == 2:
			runtime._actors[WALKER].route.assign([
				FIRST_BOARD, Vector3i(-3, 0, 0), SECOND_BOARD, Vector3i(-1, 0, 0)])
		if tick == 4:
			runtime._actors[NEARBY].route.assign([Vector3i(-3, 0, 0), SECOND_BOARD])
		clock.advance(elapsed)
		var sounds := runtime.take_audible_events()
		if tick == 1:
			_check(sounds.is_empty(), "dwelling on a board without moving is silent")
		result.sounds.append_array(sounds)
		result.states.append(runtime._actors.duplicate(true))
		result.cameras.append(runtime.camera_snapshot())
		_check(runtime.take_audible_events().is_empty(), "captured sounds are consumed once")
	_check(projector.attended_speech_history().is_empty(), "creaks do not create dialogue")
	runtime.queue_telephone_ring()
	clock.advance(elapsed)
	result.states.append(runtime._actors.duplicate(true))
	return result


func _creak(cell: Vector3i, tick: int) -> Dictionary:
	return {"kind": &"floorboard_creak", "source": Projector.HOUSE_AUDIO, "tick": tick,
		"location": {"room_id": PARLOR, "cell": cell}, "freshness": &"current"}


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
