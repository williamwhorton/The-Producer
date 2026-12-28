extends RefCounted
## Private simulation clock and event ordering. No scene tree or player-facing output.

enum Speed { NORMAL, FAST, VERY_FAST, SLOW }

var _rng := RandomNumberGenerator.new()
var _tick_units: int
var _rates: Array[int]
var _speed := Speed.NORMAL
var _paused := false
var _advancing := false
var _elapsed_units := 0
var _tick := 0
var _events: Dictionary[int, Array] = {}
var _live_triggers: Dictionary[int, Callable] = {}
var _accepts_live_triggers := true
var _next_trigger_id := 1
var _trace_sink: Callable


func _init(seed_value: int, tick_usec: int, fast_rate: int, very_fast_rate: int,
		trace_sink: Callable = Callable(), slow_divisor: int = 2) -> void:
	if tick_usec <= 0 or fast_rate <= 1 or very_fast_rate <= fast_rate or slow_divisor <= 1:
		push_error("Simulation timing requires a positive tick and increasing speed rates.")
		return
	_rng.seed = seed_value
	# Keep fractional microseconds exact even if playback switches out of Slow.
	_tick_units = tick_usec * slow_divisor
	_rates = [slow_divisor, fast_rate * slow_divisor, very_fast_rate * slow_divisor, 1]
	# Only explicitly wired, headless runs of the development editor can collect
	# traces. Export templates (even debug ones) have no editor feature.
	if OS.has_feature("editor") and DisplayServer.get_name() == "headless":
		_trace_sink = trace_sink
	_trace(&"run", {"seed": seed_value, "tick_usec": tick_usec,
		"engine": Engine.get_version_info().string})


func _trace(kind: StringName, details: Dictionary) -> void:
	if _trace_sink.is_valid():
		_trace_sink.call({"tick": _tick, "kind": kind, "details": details.duplicate(true)})


func current_tick() -> int:
	return _tick


func tick_progress() -> float:
	return float(_elapsed_units) / _tick_units


func _initial_seed() -> int:
	return _rng.seed


func set_paused(paused: bool) -> void:
	if not _advancing:
		_paused = paused


func set_speed(speed: Speed) -> void:
	if not _advancing:
		_speed = speed


func draw_int(minimum: int, maximum: int) -> int:
	var value := _rng.randi_range(minimum, maximum)
	_trace(&"random_draw", {"minimum": minimum, "maximum": maximum, "value": value})
	return value


func schedule_autonomous(due_tick: int, resolve: Callable) -> bool:
	# Resolvers may schedule follow-up work, but cannot extend the current batch.
	if due_tick <= _tick:
		return false
	var events: Array = _events.get_or_add(due_tick, [])
	events.append(resolve)
	return true


func queue_live_trigger(can_execute: Callable, execute: Callable) -> int:
	if not _accepts_live_triggers:
		return 0
	var trigger_id := _next_trigger_id
	_next_trigger_id += 1
	_live_triggers[trigger_id] = func() -> void:
		var accepted: bool = can_execute.call()
		_trace(&"live_trigger", {"id": trigger_id, "accepted": accepted})
		if accepted:
			execute.call()
	return trigger_id


func close_live_triggers() -> void:
	_accepts_live_triggers = false
	_live_triggers.clear()


func cancel_live_trigger(trigger_id: int) -> bool:
	var cancelled := _paused and _live_triggers.erase(trigger_id)
	if cancelled:
		_trace(&"cancelled_trigger", {"id": trigger_id})
	return cancelled


func advance(elapsed_usec: int, stop_tick := -1, stop_fraction := 0.0,
		after_tick := Callable()) -> bool:
	if _paused or _advancing or elapsed_usec <= 0 or _tick_units == 0:
		return false
	# Paused wall time is discarded; keep any fractional progress from running.
	_elapsed_units += elapsed_usec * _rates[_speed]
	var reached_stop := false
	if stop_tick >= 0:
		var remaining := (stop_tick - _tick) * _tick_units + roundi(stop_fraction * _tick_units)
		reached_stop = _elapsed_units >= remaining
		# Discard wall time beyond the stop, but keep progress toward the next
		# tick when the boundary falls between two world updates.
		_elapsed_units = mini(_elapsed_units, remaining)
	_advancing = true
	while _elapsed_units >= _tick_units:
		_elapsed_units -= _tick_units
		_tick += 1
		_resolve_tick()
		if after_tick.is_valid():
			after_tick.call()
	_advancing = false
	return reached_stop


func _resolve_tick() -> void:
	# Godot dictionaries iterate in insertion order. Detach the current commands
	# so work queued during resolution is eligible on the next tick, not this one.
	var triggers := _live_triggers
	_live_triggers = {}
	for resolve: Callable in triggers.values():
		resolve.call()

	if _events.has(_tick):
		var events: Array = _events[_tick]
		_events.erase(_tick)
		for index in events.size():
			_trace(&"autonomous_event", {"batch_index": index})
			var resolve: Callable = events[index]
			resolve.call()
