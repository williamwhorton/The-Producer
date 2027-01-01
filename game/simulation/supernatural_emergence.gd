extends RefCounted
## Private psychic conditions, emergence, and residency. Does not emit world events.

const House = preload("res://simulation/house_layout.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")

# Provisional prototype values. Emergence is never a guaranteed unlock.
const _ROOM_DECAY := 1
const _BELIEF_BONUS := 5
const _MAX_CHANCE := 35
const _SEED_SALT := 0x36
const _EMERGENCE_CHECK_INTERVAL := 8

const DEFAULT_ANCHOR_THRESHOLD := 600
const _STRONG_ACUTE_INPUT := 4
const _STRONG_ANCHOR_GAIN := 3
const _SUSTAINED_ANCHOR_GAIN := 1
const _ANCHOR_LOSS := 2
const _RESIDENT_ENERGY := 2
const _INT_MAX := 9223372036854775807

var _clock: Scheduler
var _anchor_threshold: int
var _check_interval := _EMERGENCE_CHECK_INTERVAL
var _next_check_tick := 0
var _rng := RandomNumberGenerator.new()
var _room_energy: Dictionary[StringName, int] = {}
var _acute_input: Dictionary[StringName, int] = {}
var _imprint_cells: Dictionary[StringName, Vector3i] = {}
var _entity: Dictionary = {}


func _init(clock: Scheduler, anchor_threshold: int = DEFAULT_ANCHOR_THRESHOLD) -> void:
	_clock = clock
	_anchor_threshold = maxi(1, anchor_threshold)
	# Emergence chances must not change how the same seed breaks contestant route ties.
	_rng.seed = clock._initial_seed() ^ _SEED_SALT


func _record_startle(cell: Vector3i, intensity: int) -> void:
	var room := House.room_at(cell)
	_acute_input[room] = _add_energy(_acute_input.get(room, 0), intensity)
	_imprint_cells[room] = cell


func _has_resident() -> bool:
	return _entity.get("permanent", false)


func _can_manifest() -> bool:
	return not _entity.is_empty() and (_has_resident() or _room_energy.get(_entity.origin_room, 0) > 0)


func _step(stress_by_room: Dictionary[StringName, int], believers_by_room: Dictionary[StringName, int]) -> void:
	var entity_room: StringName = _entity.get("origin_room", &"")
	var resident := _has_resident()
	var house_energy := 0
	var origin: StringName = &""
	var local_score := 0
	for room: StringName in House.ROOMS:
		var energy := maxi(0, _room_energy.get(room, 0) - _ROOM_DECAY)
		energy = _add_energy(energy, stress_by_room.get(room, 0))
		energy = _add_energy(energy, _acute_input.get(room, 0))
		if resident and room == entity_room:
			energy = _add_energy(energy, _RESIDENT_ENERGY)
		_room_energy[room] = energy
		if entity_room != &"":
			continue
		house_energy = _add_energy(house_energy, energy)
		var score := _add_energy(energy, _BELIEF_BONUS * believers_by_room.get(room, 0))
		# Belief can favor one live concentration over another, but cannot create one.
		if energy > 0 and score > local_score:
			origin = room
			local_score = score
	if entity_room != &"" and not resident:
		_step_anchor(stress_by_room.get(entity_room, 0), _acute_input.get(entity_room, 0))
	_acute_input.clear()
	if origin == &"":
		_next_check_tick = 0
		return

	# Check at the onset of a live concentration, then give that episode
	# time to change before checking again. A new episode has its own onset.
	var tick := _clock.current_tick()
	if tick < _next_check_tick:
		return
	_next_check_tick = tick + _check_interval

	var chance := mini(_MAX_CHANCE, _add_energy(house_energy, local_score))
	var roll := _rng.randi_range(1, 100)
	_clock._trace(&"emergence_check", {"house_energy": house_energy, "room_energy": _room_energy,
		"room": origin, "local_believers": believers_by_room.get(origin, 0),
		"chance": chance, "roll": roll})
	if roll <= chance:
		# Creation preserves the psychic conditions and starts unanchored.
		_entity = {"emerged_tick": tick, "origin_room": origin}
		if _imprint_cells.has(origin):
			_entity["imprint_cell"] = _imprint_cells[origin]
		_clock._trace(&"entity_emerged", _entity)
		_entity["anchoring"] = 0
		_entity["permanent"] = false


func _step_anchor(stress: int, acute: int) -> void:
	var gain := -_ANCHOR_LOSS
	if _room_energy[_entity.origin_room] > 0:
		if acute >= _STRONG_ACUTE_INPUT:
			gain = _STRONG_ANCHOR_GAIN
		elif stress > 0:
			gain = _SUSTAINED_ANCHOR_GAIN
	var previous: int = _entity.anchoring
	var score := maxi(0, previous + mini(gain, _anchor_threshold - previous))
	_entity.anchoring = score
	_entity.permanent = score == _anchor_threshold
	if score != previous:
		_clock._trace(&"entity_anchoring", {"room": _entity.origin_room, "score": score,
			"threshold": _anchor_threshold, "permanent": _entity.permanent})


static func _add_energy(energy: int, contribution: int) -> int:
	# Nonnegative inputs; bound only at the signed integer representation limit.
	return energy + mini(contribution, _INT_MAX - energy)
