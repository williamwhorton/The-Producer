extends RefCounted
## Private psychic conditions and the first entity's emergence. Does not emit world events.

const House = preload("res://simulation/house_layout.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")

# Provisional prototype values. Emergence is never a guaranteed unlock.
const _ROOM_DECAY := 1
const _BELIEF_BONUS := 5
const _MAX_CHANCE := 35
const _SEED_SALT := 0x36

var _clock: Scheduler
var _rng := RandomNumberGenerator.new()
var _room_energy: Dictionary[StringName, int] = {}
var _acute_input: Dictionary[StringName, int] = {}
var _imprint_cells: Dictionary[StringName, Vector3i] = {}
var _entity: Dictionary = {}


func _init(clock: Scheduler) -> void:
	_clock = clock
	# Emergence chances must not change how the same seed breaks contestant route ties.
	_rng.seed = clock._initial_seed() ^ _SEED_SALT


func _record_startle(cell: Vector3i, intensity: int) -> void:
	var room := House.room_at(cell)
	_acute_input[room] = _acute_input.get(room, 0) + intensity
	_imprint_cells[room] = cell


func _step(stress_by_room: Dictionary[StringName, int], believers_by_room: Dictionary[StringName, int]) -> void:
	var house_energy := 0
	var origin: StringName = &""
	var local_score := 0
	for room: StringName in House.ROOMS:
		var energy := maxi(0, _room_energy.get(room, 0) - _ROOM_DECAY)
		energy += stress_by_room.get(room, 0) + _acute_input.get(room, 0)
		_room_energy[room] = energy
		house_energy += energy
		var score: int = energy + _BELIEF_BONUS * believers_by_room.get(room, 0)
		# Belief can favor one live concentration over another, but cannot create one.
		if energy > 0 and score > local_score:
			origin = room
			local_score = score
	_acute_input.clear()
	if not _entity.is_empty() or origin == &"":
		return

	var chance := mini(_MAX_CHANCE, house_energy + local_score)
	var roll := _rng.randi_range(1, 100)
	_clock._trace(&"emergence_check", {"house_energy": house_energy, "room_energy": _room_energy,
		"room": origin, "local_believers": believers_by_room.get(origin, 0),
		"chance": chance, "roll": roll})
	if roll <= chance:
		# Creation preserves the psychic conditions. This record is neither an
		# anchor nor a manifestation; actions and persistence are separate rules.
		_entity = {"emerged_tick": _clock.current_tick(), "origin_room": origin}
		if _imprint_cells.has(origin):
			_entity["imprint_cell"] = _imprint_cells[origin]
		_clock._trace(&"entity_emerged", _entity)
