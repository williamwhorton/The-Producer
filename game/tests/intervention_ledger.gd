extends SceneTree

const Ledger = preload("res://simulation/intervention_ledger.gd")
const Catalogue = preload("res://simulation/intervention_catalogue.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const House = Catalogue.House
const Op = Catalogue.Operation
const State = Ledger.State
const BULB := Vector3i(-3, 0, 1)
const FLOOR := Vector3i(-2, 0, 0)
const UPPER := Vector3i(4, 1, -2)
const TABLE := Vector3i(-4, 0, -1)

var _failures := 0


func _initialize() -> void:
	_initial_allocation()
	_bulb_and_remote_use()
	_nightly_doll()
	_property_only()
	if _failures == 0:
		print("PASS: intervention allocation, lifecycle, atomic nightly changes and property-only eligibility")
	quit(0 if _failures == 0 else 1)


func _initial_allocation() -> void:
	var ledger := Ledger.new(19, 3)
	var bulbs := ledger.acquire_kit(&"bulb", 2)
	_check(bulbs.size() == 2 and ledger.snapshot().kit_used == 2, "bulk acquisition reserves separate units")
	var before := ledger.snapshot()
	for invalid: Variant in [0, -1, 1.0, true, "1", null, 9223372036854775807]:
		_check(ledger.acquire_kit(&"bulb", invalid).is_empty(), "invalid or excessive quantity rejected")
	_check(ledger.acquire_kit(&"doll").is_empty()
			and ledger.acquire_kit(&"cord_cutting").is_empty(), "capacity and unavailable IDs rejected")
	_check(ledger.acquire_installed(&"bulb", FLOOR) == 0
			and ledger.acquire_installed(&"phone", FLOOR) == 0
			and ledger.acquire_installed(&"doll", TABLE) == 0
			and ledger.acquire_installed(&"doll", House.STAIR_CREAK_CELL) == 0
			and ledger.snapshot() == before, "failed initial edits do not spend resources")
	var board := ledger.acquire_installed(&"floorboards", FLOOR)
	var stair := ledger.acquire_installed(&"floorboards", House.STAIR_CREAK_CELL)
	var bulb := ledger.acquire_installed(&"bulb", BULB)
	var phone := ledger.acquire_installed(&"phone", House.PHONE_CELL)
	_check(ledger.acquire_installed(&"bulb", BULB) == 0
			and ledger.acquire_installed(&"floorboards", FLOOR) == 0
			and ledger.snapshot().points_left == 4, "duplicate fixture installs rejected despite sufficient points")
	var control := ledger.acquire_installed(&"thermostat", Vector3i(-5, 0, 2))
	_check(board > 0 and stair > 0 and bulb > 0 and phone > 0 and control > 0
			and ledger.snapshot().kit_used == 2, "coexisting room fixtures and stair tread use points only")
	_check(ledger.acquire_installed(&"doll", UPPER) == 0
			and ledger.acquire_kit(&"bulb").is_empty(), "excess points rejected despite remaining kit space")
	_check(ledger.undo_initial(board) and not ledger.undo_initial(board)
			and not bulbs.is_empty() and ledger.undo_initial(bulbs[0])
			and ledger.snapshot().points_left == 5 and ledger.snapshot().kit_used == 1,
			"undo refunds exactly one installed and one retained unit")
	_check(not ledger.open_night(1) and not ledger.record_activation(bulb), "live phases require start")
	var frozen := ledger.snapshot()
	ledger.start()
	_check(not ledger.undo_initial(bulb) and ledger.acquire_kit(&"bulb").is_empty()
			and ledger.acquire_installed(&"doll", UPPER) == 0
			and ledger.snapshot() == frozen, "even unspent points cannot buy equipment after start")


func _bulb_and_remote_use() -> void:
	var ledger := Ledger.new(15, 3)
	var bulb := ledger.acquire_installed(&"bulb", BULB)
	var phone := ledger.acquire_installed(&"phone", House.PHONE_CELL)
	var control := ledger.acquire_installed(&"thermostat", Vector3i(0, 1, -4))
	var spares := ledger.acquire_kit(&"bulb")
	var dolls := ledger.acquire_kit(&"doll")
	if spares.size() != 1 or dolls.size() != 1:
		_check(false, "spare bulb and doll acquired")
		return
	var spare := spares[0]
	var acquired := ledger.snapshot()
	ledger.start()
	for iteration in range(3):
		_check(ledger.record_activation(phone) and ledger.record_activation(control)
				and ledger.snapshot() == acquired, "repeatable activation has no resource charge")
	_check(not ledger.record_activation(spare) and ledger.record_activation(bulb)
			and not ledger.record_activation(bulb), "only an installed ready bulb can be spent")
	_check(ledger.open_night(1) and not ledger.record_activation(phone), "checkpoint freezes live use")
	_check(not ledger.revise_night(1, [_at(Op.RESET, bulb, BULB)])
			and not ledger.revise_night(1, [_at(Op.RESET, spare, House.CEILING_BULBS[1])])
			and not ledger.revise_night(1, [_at(Op.PLACE, spare, BULB)]),
			"reset needs a different kit unit and the exact spent fixture")
	var reset := _at(Op.RESET, spare, BULB)
	var place := _at(Op.PLACE, dolls[0], UPPER)
	_check(ledger.revise_night(1, [place]) and not ledger.revise_night(1, [place, reset])
			and ledger.snapshot().draft_effort == 1, "two eligible changes cannot borrow a fourth action")
	_check(ledger.revise_night(1, [reset])
			and ledger.snapshot().draft_effort == 3 and _state(ledger, spare) == State.KIT,
			"reset uses three effort and remains provisional")
	_check(ledger.commit_night(1) and not ledger.commit_night(1) and not ledger.open_night(1),
			"checkpoint commits exactly once")
	_check(_state(ledger, bulb) == State.SPENT and _state(ledger, spare) == State.INSTALLED
			and ledger.snapshot().kit_used == 2 and ledger.record_activation(spare)
			and not ledger.record_activation(spare), "only the replacement becomes ready, then spends")
	_check(ledger.open_night(2) and not ledger.revise_night(2, [_at(Op.RESET, bulb, BULB)])
			and ledger.commit_night(2), "a new night does not refill stock or allow reuse of spent units")
	_check(ledger.snapshot().units.keys() == acquired.units.keys()
			and ledger.snapshot().points_left == acquired.points_left, "acquired identities and points conserved")


func _nightly_doll() -> void:
	var ledger := Ledger.new(20, 3)
	var doll := ledger.acquire_installed(&"doll", TABLE, true)
	var board := ledger.acquire_installed(&"floorboards", FLOOR)
	var retained := ledger.acquire_kit(&"doll")
	var spare := ledger.acquire_kit(&"bulb")
	if retained.size() != 1 or spare.size() != 1:
		_check(false, "nightly kit is full with one doll and one bulb")
		return
	var other := retained[0]
	var initial := ledger.snapshot()
	ledger.start()
	_check(not ledger.open_night(0) and ledger.open_night(1) and not ledger.open_night(2),
			"only one positive checkpoint may be open")
	var place := _at(Op.PLACE, other, UPPER)
	var move := _at(Op.RELOCATE, doll, FLOOR)
	var recover := {"kind": Op.RECOVER, "unit": doll}
	_check(not ledger.revise_night(1, [recover])
			and not ledger.revise_night(1, [{"kind": Op.RECOVER, "unit": board}])
			and not ledger.revise_night(1, [_at(Op.PLACE, other, TABLE, true)])
			and not ledger.revise_night(1, [_at(Op.PLACE, other, House.STAIR_CREAK_CELL)]),
			"capacity, phase eligibility, occupied surfaces and stair safety apply")
	_check(ledger.revise_night(1, [move, place]) and ledger.snapshot().draft_effort == 3,
			"two-effort relocation plus one-effort placement fit")
	var valid := ledger.snapshot()
	_check(not ledger.revise_night(1, [place, _at(Op.RELOCATE, other, FLOOR)])
			and not ledger.revise_night(1, [move, place, _at(Op.RESET, spare[0], BULB)])
			and not ledger.revise_night(1, [place, {"kind": Op.RECOVER, "unit": "invalid"}])
			and not ledger.revise_night(2, []) and not ledger.commit_night(2)
			and ledger.snapshot() == valid, "duplicates, overrun, malformed or stale edits are atomic")
	_check(ledger.revise_night(1, []) and ledger.snapshot().draft_effort == 0
			and ledger.snapshot().units == initial.units, "empty revision cancels without expenditure")
	_check(ledger.revise_night(1, [place, recover]) and ledger.commit_night(1)
			and _state(ledger, doll) == State.RECOVERED and _state(ledger, other) == State.INSTALLED
			and ledger.snapshot().kit_used == 3, "placement frees capacity for a reusable recovered unit")
	_check(ledger.open_night(2) and ledger.snapshot().nightly_allowance == 3
			and ledger.snapshot().draft_effort == 0, "unused effort and draft do not carry forward")
	_check(ledger.revise_night(2, [_at(Op.PLACE, doll, TABLE, true)]) and ledger.commit_night(2)
			and _state(ledger, doll) == State.INSTALLED and ledger.snapshot().kit_used == 1
			and ledger.snapshot().units.keys() == initial.units.keys()
			and ledger.snapshot().points_left == initial.points_left, "the same reusable ID returns to play")


func _property_only() -> void:
	var original := Loader.load_file(Loader.DEFAULT_PATH)
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Loader.DEFAULT_PATH))
	source.cast[0].motive = "understand_cue"
	source.cast[0].dossier.erase("known_hook")
	source.erase("nightly_doll_for")
	var changed := Loader.parse(JSON.stringify(source))
	_check(original.error.is_empty() and changed.error.is_empty(), "both scenario fixtures load")
	if not original.error.is_empty() or not changed.error.is_empty():
		return
	var baseline := Ledger.new(4, 3)
	var comparison := Ledger.new(4, 3)
	var before := baseline.snapshot()
	var natural := Loader.select_natural_floorboards(original.scenario.natural_floorboards, 21)
	_check(not natural.is_empty() and baseline.snapshot() == before, "seeded natural boards are free")
	_check(original.scenario.nightly_doll_for != changed.scenario.nightly_doll_for,
			"the legacy doll hook differs across the fixtures")
	_check(baseline.acquire_installed(&"doll", TABLE, true) > 0
			and comparison.acquire_installed(&"doll", TABLE, true) > 0
			and baseline.snapshot() == comparison.snapshot(),
			"same property and investment produce identical equipment without private cast inputs")
	var detached := baseline.snapshot()
	detached.units[1].state = State.SPENT
	_check(_state(baseline, 1) == State.INSTALLED
			and baseline.snapshot().units[1].keys() == ["capability", "state", "cell", "on_furniture"],
			"readback contains detached equipment data only")


func _at(kind: Op, unit: int, cell: Vector3i, on_furniture := false) -> Dictionary:
	return {"kind": kind, "unit": unit, "cell": cell, "on_furniture": on_furniture}


func _state(ledger: Ledger, unit: int) -> int:
	return ledger.snapshot().units.get(unit, {}).get("state", -1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
