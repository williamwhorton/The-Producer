extends RefCounted
## Resource accounting only. Does not run effects or advance the scenario.

const Catalogue = preload("res://simulation/intervention_catalogue.gd")
const NIGHTLY_ALLOWANCE := 3
enum State { KIT, INSTALLED, SPENT, RECOVERED }

var _points_left: int
var _kit_capacity: int
var _units: Dictionary[int, Dictionary] = {}
var _next_id := 1
var _started := false
var _last_committed_night := 0
var _open_night := 0
var _draft_units: Dictionary[int, Dictionary] = {}
var _draft_effort := 0


func _init(initial_points: int, kit_capacity: int) -> void:
	_points_left = maxi(initial_points, 0)
	_kit_capacity = maxi(kit_capacity, 0)


func snapshot() -> Dictionary:
	return {"points_left": _points_left, "kit_capacity": _kit_capacity,
		"kit_used": _kit_used(_units), "units": _units.duplicate(true),
		"open_night": _open_night, "nightly_allowance": NIGHTLY_ALLOWANCE if _open_night else 0,
		"draft_effort": _draft_effort}


func acquire_kit(capability: StringName, quantity: Variant = 1) -> Array[int]:
	var ids: Array[int] = []
	if _started or quantity is not int or quantity < 1 or not Catalogue.DEFINITIONS.has(capability):
		return ids
	var definition: Dictionary = Catalogue.DEFINITIONS[capability]
	@warning_ignore("integer_division")
	if quantity > _points_left / definition.points \
			or quantity > (_kit_capacity - _kit_used(_units)) / definition.bulk:
		return ids
	for index in range(quantity):
		ids.append(_acquire(capability, State.KIT, null, false))
	return ids


func acquire_installed(capability: StringName, cell: Vector3i, on_furniture := false) -> int:
	if not can_acquire_installed(capability, cell, on_furniture):
		return 0
	return _acquire(capability, State.INSTALLED, cell, on_furniture)


func can_acquire_installed(capability: StringName, cell: Vector3i, on_furniture := false) -> bool:
	var definition: Dictionary = Catalogue.DEFINITIONS.get(capability, {})
	if _started or definition.is_empty() or not definition.initial or definition.points > _points_left:
		return false
	return Catalogue.supports_target(capability, cell, on_furniture) \
			and _occupant(_units, capability, {"cell": cell, "on_furniture": on_furniture}) == 0


func undo_initial(unit_id: int) -> bool:
	if _started or not _units.has(unit_id):
		return false
	_points_left += Catalogue.DEFINITIONS[_units[unit_id].capability].points
	_units.erase(unit_id)
	return true


func start() -> void:
	_started = true


func open_night(night: int) -> bool:
	if not _started or _open_night != 0 or night <= _last_committed_night:
		return false
	_open_night = night
	_draft_units = _units.duplicate(true)
	return true


# Replace the entire draft. Each operation uses a unit once; operations are
# evaluated in order and a failed replacement leaves the previous draft intact.
func revise_night(night: int, operations: Array) -> bool:
	return _validate_night(night, operations, true)


func can_revise_night(night: int, operations: Array) -> bool:
	return _validate_night(night, operations, false)


func _validate_night(night: int, operations: Array, save: bool) -> bool:
	if _open_night == 0 or night != _open_night or operations.size() > NIGHTLY_ALLOWANCE:
		return false
	var proposed := _units.duplicate(true)
	var effort := 0
	var used := {}
	for operation: Variant in operations:
		if operation is not Dictionary or operation.get("kind") is not int \
				or operation.get("unit") is not int:
			return false
		var id: int = operation.unit
		if not proposed.has(id) or used.has(id):
			return false
		var unit: Dictionary = proposed[id]
		var cost: int = Catalogue.DEFINITIONS[unit.capability].nightly.get(operation.kind, 0)
		if cost == 0 or effort + cost > NIGHTLY_ALLOWANCE:
			return false
		if not _apply_operation(proposed, operation):
			return false
		used[id] = true
		effort += cost
	if save:
		_draft_units = proposed
		_draft_effort = effort
	return true


func commit_night(night: int) -> bool:
	if _open_night == 0 or night != _open_night:
		return false
	_units = _draft_units
	_last_committed_night = night
	return cancel_night(night)


func cancel_night(night: int) -> bool:
	if _open_night == 0 or night != _open_night:
		return false
	_draft_units = {}
	_draft_effort = 0
	_open_night = 0
	return true


# Acknowledge actual, successful live execution, never an order merely queued.
# Context checks (including the phone's disconnection and ringer) and effect
# delivery belong to the existing runtime. Nightly deliberation freezes live use.
func record_activation(unit_id: int) -> bool:
	if not _started or _open_night != 0 or not _units.has(unit_id):
		return false
	var unit := _units[unit_id]
	if unit.state != State.INSTALLED:
		return false
	match Catalogue.DEFINITIONS[unit.capability].lifecycle:
		Catalogue.Lifecycle.CONSUMABLE:
			unit.state = State.SPENT
			return true
		Catalogue.Lifecycle.REPEATABLE, Catalogue.Lifecycle.ADJUSTABLE:
			return true
	return false


func _acquire(capability: StringName, state: State, cell: Variant, on_furniture: bool) -> int:
	var id := _next_id
	_next_id += 1
	_points_left -= Catalogue.DEFINITIONS[capability].points
	_units[id] = {"capability": capability, "state": state,
		"cell": cell, "on_furniture": on_furniture}
	return id


func _apply_operation(units: Dictionary[int, Dictionary], operation: Dictionary) -> bool:
	var unit := units[operation.unit]
	if operation.kind == Catalogue.Operation.RECOVER:
		if unit.state != State.INSTALLED \
				or _kit_used(units) + Catalogue.DEFINITIONS[unit.capability].bulk > _kit_capacity:
			return false
		_set_location(unit, State.RECOVERED, null, false, null)
		return true

	var cell: Variant = operation.get("cell")
	var on_furniture: Variant = operation.get("on_furniture", false)
	if cell is not Vector3i or on_furniture is not bool \
			or not Catalogue.supports_target(unit.capability, cell, on_furniture):
		return false
	var position: Variant = operation.get("position")
	if unit.capability == &"doll" and operation.has("position"):
		if position is not Vector3 or not position.is_finite() \
				or floori(position.x) != cell.x or floori(position.z + 0.5) != cell.z:
			return false
	var occupant := _occupant(units, unit.capability, operation, operation.unit)
	match operation.kind:
		Catalogue.Operation.PLACE:
			if not _in_kit(unit) or occupant != 0:
				return false
		Catalogue.Operation.RELOCATE:
			if unit.state != State.INSTALLED or occupant != 0:
				return false
		Catalogue.Operation.RESET:
			if not _in_kit(unit) or occupant == 0:
				return false
			var spent := units[occupant]
			if spent.state != State.SPENT or spent.cell != cell:
				return false
			_set_location(spent, State.SPENT, null, false, null)
	_set_location(unit, State.INSTALLED, cell, on_furniture, position if unit.capability == &"doll" else null)
	return true


func _set_location(unit: Dictionary, state: State, cell: Variant, on_furniture: bool, position: Variant) -> void:
	unit.state = state
	unit.cell = cell
	unit.on_furniture = on_furniture
	if position == null:
		unit.erase("position")
	else:
		unit.position = position


func _occupant(units: Dictionary[int, Dictionary], capability: StringName,
		target: Dictionary, moving_unit := 0) -> int:
	for id: int in units:
		var unit := units[id]
		if id == moving_unit or unit.capability != capability or unit.cell == null:
			continue
		if capability == &"doll":
			if _dolls_overlap(target, unit):
				return id
		elif Catalogue.fixture_slot(capability, target.cell) == Catalogue.fixture_slot(capability, unit.cell):
			return id
	return 0


func _dolls_overlap(target: Dictionary, installed: Dictionary) -> bool:
	if target.cell.y != installed.cell.y:
		return false
	# Standalone cell-only callers have no exact footprint to compare.
	if not target.has("position") or not installed.has("position"):
		return target.cell == installed.cell and target.get("on_furniture", false) == installed.on_furniture
	var offset: Vector3 = (target.position - installed.position).abs()
	var clearance := Catalogue.DOLL_CLEARANCE
	return offset.x < clearance.x and offset.y < clearance.y and offset.z < clearance.z


func _in_kit(unit: Dictionary) -> bool:
	return unit.state == State.KIT or unit.state == State.RECOVERED


func _kit_used(units: Dictionary[int, Dictionary]) -> int:
	var bulk := 0
	for unit: Dictionary in units.values():
		if _in_kit(unit):
			bulk += Catalogue.DEFINITIONS[unit.capability].bulk
	return bulk
