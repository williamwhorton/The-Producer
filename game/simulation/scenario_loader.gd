extends RefCounted
## Load the local authored scenario against the existing single-house layout.

const HouseLayout = preload("res://simulation/house_layout.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Calendar = preload("res://simulation/scenario_calendar.gd")
const DEFAULT_PATH := "res://scenarios/house_preview.json"
const DEFAULT_TIMING := {
	"start_second": 28_800, "calendar_seconds_per_tick": 48, "normal_tick_usec": 500_000,
	"slow_divisor": 2, "fast_multiplier": 2, "very_fast_multiplier": 4,
	"nightly_checkpoint_second": 7_200, # Provisional preview time: 02:00.
	"nightly_preparation_seconds": Calendar.SECONDS_PER_HOUR,
}
const TIMING_RANGES := {
	"start_second": Vector2i(0, Calendar.SECONDS_PER_DAY - 1),
	"nightly_checkpoint_second": Vector2i(0, Calendar.SECONDS_PER_DAY - 1),
	"nightly_preparation_seconds": Vector2i(1, Calendar.SECONDS_PER_DAY - 1),
	"calendar_seconds_per_tick": Vector2i(1, Calendar.SECONDS_PER_HOUR),
	"normal_tick_usec": Vector2i(10_000, 60_000_000),
	"slow_divisor": Vector2i(2, 16), "fast_multiplier": Vector2i(2, 16),
	"very_fast_multiplier": Vector2i(3, 16),
}
const PORTRAIT_DIR := "res://scenarios/portraits/"
const DOSSIER_TEXT_FIELDS := ["name", "sex", "occupation", "background"]
const PORCELAIN_DOLL_FEAR_HOOK := "porcelain_doll_fear"
const BRIEFING_FIELDS := ["title", "premise", "surveillance", "objective"]
const MOTIVES := {
	"keep_distance": Runtime.Motive.KEEP_DISTANCE,
	"understand_cue": Runtime.Motive.UNDERSTAND_CUE,
}


static func load_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("%s: %s" % [path, error_string(FileAccess.get_open_error())])
	var result := parse(file.get_as_text())
	if not result.error.is_empty():
		result.error = "%s: %s" % [path, result.error]
	return result


static func parse(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _failure("JSON line %d: %s" % [json.get_error_line(), json.get_error_message()])
	if not json.data is Dictionary:
		return _failure("expected a scenario object")
	var data: Dictionary = json.data
	var id: Variant = data.get("id")
	if not _is_id(id):
		return _failure("id: expected a non-empty scenario identifier")
	var house_id: Variant = data.get("house_id")
	if not house_id is String or house_id != HouseLayout.ID:
		return _failure("house_id: unknown house '%s' (expected '%s')" % [house_id, HouseLayout.ID])
	var stair_error := HouseLayout.validate_stairs()
	if not stair_error.is_empty():
		return _failure(stair_error)

	var natural_floorboards := {}
	if data.has("natural_floorboards"):
		var floorboards := _read_natural_floorboards(data.natural_floorboards)
		if not floorboards.error.is_empty():
			return _failure("natural_floorboards" + floorboards.error)
		natural_floorboards = floorboards.config

	var timing: Variant = data.get("timing", {})
	if not timing is Dictionary:
		return _failure("timing: expected an object")
	var configured_timing := DEFAULT_TIMING.duplicate()
	for field: String in timing:
		if not TIMING_RANGES.has(field):
			return _failure("timing.%s: unknown setting" % field)
		var limits: Vector2i = TIMING_RANGES[field]
		var value: Variant = timing[field]
		if not value is float or value != floorf(value) or value < limits.x or value > limits.y:
			return _failure("timing.%s: expected a whole number from %d to %d" % [field, limits.x, limits.y])
		configured_timing[field] = int(value)
	if configured_timing.very_fast_multiplier <= configured_timing.fast_multiplier:
		return _failure("timing.very_fast_multiplier: must exceed timing.fast_multiplier")

	# Older authored scenarios opt into their original setup and nightly rules
	# by omitting this block. The playable Rowan scenarios specify it explicitly.
	var preparation_resources := {}
	if data.has("preparation_resources"):
		var resources: Variant = data.preparation_resources
		if not resources is Dictionary or resources.size() != 2:
			return _failure("preparation_resources: expected points and kit_capacity")
		for field: String in ["points", "kit_capacity"]:
			var amount: Variant = resources.get(field)
			if amount is not float or amount != floorf(amount) or amount < 0 or amount > 2_147_483_647:
				return _failure("preparation_resources.%s: expected a nonnegative whole number (32-bit)" % field)
			preparation_resources[field] = int(amount)

	var briefing := {}
	if data.has("briefing"):
		if not data.briefing is Dictionary:
			return _failure("briefing: expected an object")
		for field: String in BRIEFING_FIELDS:
			var value: Variant = data.briefing.get(field)
			if not _is_id(value):
				return _failure("briefing.%s: expected non-blank text without surrounding whitespace" % field)
			briefing[field] = value

	var parameters: Variant = data.get("parameters")
	if not parameters is Dictionary:
		return _failure("parameters: expected an object")
	var exit_id: Variant = parameters.get("required_exit_id")
	if not exit_id is String or not HouseLayout.EXITS.has(StringName(exit_id)):
		return _failure("parameters.required_exit_id: unknown exit '%s'" % [exit_id])
	var example: Variant = _read_cell(parameters.get("navigation_example_start"))
	if example == null or HouseLayout.route_to_exit(example, StringName(exit_id)).is_empty():
		return _failure("parameters.navigation_example_start: expected a walkable cell with a route to exit '%s'" % exit_id)
	var reading_rows: Variant = parameters.get("additional_reading_spots", [])
	if not reading_rows is Array:
		return _failure("parameters.additional_reading_spots: expected an array of cells")
	var reading_spots: Array[Vector3i] = []
	for row: Variant in reading_rows:
		var spot: Variant = _read_cell(row)
		if spot == null or HouseLayout.route_to_exit(spot, StringName(exit_id)).is_empty():
			return _failure("parameters.additional_reading_spots: expected a walkable cell with a route to the exit")
		if spot in reading_spots:
			return _failure("parameters.additional_reading_spots: duplicate cell %s" % str(spot))
		reading_spots.append(spot)

	var cast_rows: Variant = data.get("cast")
	if not cast_rows is Array or cast_rows.is_empty():
		return _failure("cast: expected a non-empty array")
	var cast: Dictionary[StringName, Dictionary] = {}
	var dossiers: Dictionary[StringName, Dictionary] = {}
	var doll_hook_participants: Array[StringName] = []
	var motives: Dictionary[StringName, int] = {}
	var trusted_contacts: Dictionary[StringName, Array] = {}
	for i in cast_rows.size():
		var member: Variant = cast_rows[i]
		var field := "cast[%d]" % i
		if not member is Dictionary or not _is_id(member.get("id")):
			return _failure("%s.id: expected a non-empty cast identifier" % field)
		var member_id := StringName(member.id)
		field += " (%s)" % member_id
		if cast.has(member_id):
			return _failure("%s.id: duplicate cast identifier" % field)
		var room: Variant = member.get("room_id")
		if not room is String or not HouseLayout.ROOMS.has(StringName(room)):
			return _failure("%s.room_id: unknown room '%s'" % [field, room])
		var cell: Variant = _read_cell(member.get("start_cell"))
		if cell == null:
			return _failure("%s.start_cell: expected three integers [column, floor, row]" % field)
		if not HouseLayout.is_walkable(cell) or HouseLayout.room_at(cell) != StringName(room):
			return _failure("%s.start_cell: %s is not walkable in room '%s'" % [field, cell, room])
		if HouseLayout.route_to_exit(cell, StringName(exit_id)).is_empty():
			return _failure("%s.start_cell: %s cannot reach exit '%s'" % [field, cell, exit_id])
		cast[member_id] = {"room_id": StringName(room), "start_cell": cell}
		if member.has("motive"):
			if not member.motive is String or not MOTIVES.has(member.motive):
				return _failure("%s.motive: unknown motive '%s'" % [field, member.motive])
			motives[member_id] = MOTIVES[member.motive]
		if member.has("trusted_contacts"):
			if not member.trusted_contacts is Array:
				return _failure("%s.trusted_contacts: expected an array of cast identifiers" % field)
			var contacts: Array[StringName] = []
			for contact: Variant in member.trusted_contacts:
				if not _is_id(contact) or StringName(contact) == member_id or StringName(contact) in contacts:
					return _failure("%s.trusted_contacts: expected distinct other cast identifiers" % field)
				contacts.append(StringName(contact))
			trusted_contacts[member_id] = contacts
		# Older test/custom scenarios may omit research. A supplied card must be valid.
		if member.has("dossier"):
			var result := _read_dossier(member.dossier)
			if not result.error.is_empty():
				return _failure("%s.dossier%s" % [field, result.error])
			dossiers[member_id] = result.dossier
			if member.dossier.get("known_hook") == PORCELAIN_DOLL_FEAR_HOOK:
				doll_hook_participants.append(member_id)

	for member_id: StringName in trusted_contacts:
		for contact: StringName in trusted_contacts[member_id]:
			if not cast.has(contact):
				return _failure("cast (%s).trusted_contacts: unknown cast identifier '%s'" % [member_id, contact])
	if not briefing.is_empty() and dossiers.size() != cast.size():
		return _failure("briefing: every participant must have a dossier")

	var doll_for: StringName = &""
	if data.has("nightly_doll_for"):
		var target: Variant = data.nightly_doll_for
		if not _is_id(target) or StringName(target) not in doll_hook_participants:
			return _failure("nightly_doll_for: expected a participant with known_hook '%s'" % PORCELAIN_DOLL_FEAR_HOOK)
		doll_for = StringName(target)

	var surveillance: Variant = data.get("surveillance")
	if not surveillance is Dictionary or not surveillance.get("camera_rooms") is Array:
		return _failure("surveillance.camera_rooms: expected an array of room identifiers")
	var camera_rooms: Array[StringName] = []
	for room: Variant in surveillance.camera_rooms:
		if not room is String or not HouseLayout.ROOMS.has(StringName(room)):
			return _failure("surveillance.camera_rooms: unknown room '%s'" % [room])
		if StringName(room) in camera_rooms:
			return _failure("surveillance.camera_rooms: duplicate room '%s'" % room)
		camera_rooms.append(StringName(room))
	for room: StringName in HouseLayout.ROOMS:
		if room not in camera_rooms:
			return _failure("surveillance.camera_rooms: missing coverage for room '%s'" % room)

	return {"error": "", "scenario": {
		"id": id,
		"house_id": house_id,
		"briefing": briefing,
		"natural_floorboards": natural_floorboards,
		"timing": configured_timing,
		"preparation_resources": preparation_resources,
		"cast": cast,
		"dossiers": dossiers,
		"nightly_doll_for": doll_for,
		"motives": motives,
		"trusted_contacts": trusted_contacts,
		"surveillance": {"camera_rooms": camera_rooms},
		"parameters": {
			"required_exit_id": StringName(exit_id), "navigation_example_start": example,
			"additional_reading_spots": reading_spots,
		},
	}}


static func _read_natural_floorboards(value: Variant) -> Dictionary:
	if not value is Dictionary or not value.get("candidates") is Array:
		return {"error": ".candidates: expected an array of cells"}
	var candidates: Array[Vector3i] = []
	for row: Variant in value.candidates:
		var cell: Variant = _read_cell(row)
		if cell == null or not HouseLayout.is_walkable(cell) \
				or HouseLayout.room_at(cell) not in HouseLayout.TIMBER_FLOOR_ROOMS:
			return {"error": ".candidates: expected a walkable timber cell, got %s" % str(row)}
		if cell in candidates:
			return {"error": ".candidates: duplicate cell %s" % str(cell)}
		candidates.append(cell)

	var limits: Variant = value.get("count_range")
	if not limits is Array or limits.size() != 2:
		return {"error": ".count_range: expected [minimum, maximum]"}
	for limit: Variant in limits:
		if not limit is float or limit != floorf(limit) or limit < 0 or limit > candidates.size():
			return {"error": ".count_range: counts must be whole numbers within the candidate count"}
	if limits[0] > limits[1]:
		return {"error": ".count_range: minimum must not exceed maximum"}
	return {"error": "", "config": {"candidates": candidates,
		"min_count": int(limits[0]), "max_count": int(limits[1])}}


static func select_natural_floorboards(config: Dictionary, scenario_seed: int) -> Array[Vector3i]:
	var selected: Array[Vector3i] = []
	if config.is_empty():
		return selected
	# Placement has its own random stream; adding candidates cannot advance the
	# scheduler's draws for ordinary activities or emergence.
	var rng := RandomNumberGenerator.new()
	rng.seed = scenario_seed
	var count := rng.randi_range(config.min_count, config.max_count)
	var remaining: Array[Vector3i] = config.candidates.duplicate()
	for index in count:
		var candidate_index := rng.randi_range(0, remaining.size() - 1)
		selected.append(remaining[candidate_index])
		remaining.remove_at(candidate_index)
	return selected


static func _read_dossier(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {"error": ": expected an object"}
	var card := {}
	for field: String in DOSSIER_TEXT_FIELDS:
		var text: Variant = value.get(field)
		if not _is_id(text):
			return {"error": ".%s: expected non-blank text without surrounding whitespace" % field}
		card[field] = text
	var age: Variant = value.get("age")
	if not age is float or age != floorf(age) or age < 1 or age > 150:
		return {"error": ".age: expected a whole age from 1 to 150"}
	card.age = int(age)
	var portrait: Variant = value.get("portrait")
	if not portrait is String or not portrait.begins_with(PORTRAIT_DIR) \
			or portrait.get_base_dir() != PORTRAIT_DIR.trim_suffix("/") \
			or not ResourceLoader.exists(portrait, "Texture2D"):
		return {"error": ".portrait: expected a local portrait texture in " + PORTRAIT_DIR}
	var texture := ResourceLoader.load(portrait, "Texture2D") as Texture2D
	if texture == null:
		return {"error": ".portrait: could not load portrait texture"}
	card.portrait = texture
	if value.has("known_hook"):
		if not _is_id(value.known_hook):
			return {"error": ".known_hook: expected non-blank text or an omitted field"}
		card.known_hook = ("Reported a fear of porcelain dolls during the intake interview."
				if value.known_hook == PORCELAIN_DOLL_FEAR_HOOK else value.known_hook)
	# Only pre-contest research fields cross into the card; cast rows and runtime state do not.
	return {"error": "", "dossier": card}


static func _read_cell(value: Variant) -> Variant:
	if not value is Array or value.size() != 3:
		return null
	# Godot's JSON parser returns floats; reject fractions and int32 overflow before converting.
	for component: Variant in value:
		if not component is float or component != floorf(component) \
				or component < -2147483648.0 or component > 2147483647.0:
			return null
	return Vector3i(int(value[0]), int(value[1]), int(value[2]))


static func _is_id(value: Variant) -> bool:
	return value is String and not value.is_empty() and value == value.strip_edges()


static func _failure(message: String) -> Dictionary:
	return {"error": message, "scenario": {}}
