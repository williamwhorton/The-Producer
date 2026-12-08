extends RefCounted
## Disposable #18 checkpoint schema for one deterministic fixture.

const SCENARIO_PATH := preload("res://simulation/scenario_loader.gd").DEFAULT_PATH
const FIXTURE := "house_preview_persistence_1"
const TICK_USEC := 100
const MAX_TICKS := 20


static func read(path: String, binary: bool) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "Could not open checkpoint: %s" % error_string(FileAccess.get_open_error())}
	var data: Variant
	if binary:
		data = file.get_var(false)
	else:
		var json := JSON.new()
		if json.parse(file.get_as_text()) != OK:
			return {"error": "Invalid checkpoint JSON: %s" % json.get_error_message()}
		data = json.data
	return _normalize(data)


static func write(path: String, data: Dictionary, binary: bool) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	if binary:
		return file.store_var(data, false)
	return file.store_string(JSON.stringify(data, "\t") + "\n")


static func _normalize(data: Variant) -> Dictionary:
	if not data is Dictionary:
		return {"error": "Expected a checkpoint object"}
	var version: Variant = data.get("schema_version")
	if not _whole_number_in_range(version, 1, 2):
		return {"error": "Unsupported checkpoint schema version"}
	if data.get("fixture") != FIXTURE or data.get("scenario_sha256") != FileAccess.get_sha256(SCENARIO_PATH):
		return {"error": "Checkpoint belongs to a different fixture or scenario revision"}
	var seed: Variant = data.get("seed")
	# Godot parses JSON numbers as floats; keep a signed 64-bit seed exact.
	if not seed is String or not seed.is_valid_int() or str(seed.to_int()) != seed:
		return {"error": "Expected a canonical signed 64-bit seed string"}
	var ring_before: Variant = data.get("ring_before_checkpoint")
	var ring_pending: Variant = data.get("ring_pending")
	if not ring_before is bool or not ring_pending is bool:
		return {"error": "Expected boolean ring inputs"}
	var elapsed_usec: int
	if version == 1:
		var ticks: Variant = data.get("completed_ticks")
		if not _whole_number_in_range(ticks, 1, MAX_TICKS):
			return {"error": "Invalid v1 completed tick count"}
		elapsed_usec = int(ticks) * TICK_USEC
	else:
		var elapsed: Variant = data.get("elapsed_usec")
		if not _whole_number_in_range(elapsed, TICK_USEC, MAX_TICKS * TICK_USEC):
			return {"error": "Invalid v2 elapsed time"}
		elapsed_usec = int(elapsed)
	return {"error": "", "checkpoint": {
		"schema_version": 2,
		"fixture": FIXTURE,
		"scenario_sha256": data.scenario_sha256,
		"seed": seed,
		"elapsed_usec": elapsed_usec,
		"ring_before_checkpoint": ring_before,
		"ring_pending": ring_pending,
	}}


static func _whole_number_in_range(value: Variant, minimum: int, maximum: int) -> bool:
	# Check bounds before conversion (including on JSON's float path).
	return (value is int or value is float) and value >= minimum and value <= maximum \
		and value == int(value)
