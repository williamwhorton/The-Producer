extends SceneTree

const Loader = preload("res://simulation/scenario_loader.gd")
const Preview = preload("res://observation/house_preview.gd")

var _failures := 0


func _initialize() -> void:
	_test_authored_scenarios()
	_test_rejections()
	_test_dossiers()
	_test_briefing_and_cast_inputs()
	if _failures == 0:
		print("PASS: authored and modified scenarios, reference, location and dossier validation")
	quit(0 if _failures == 0 else 1)


func _test_authored_scenarios() -> void:
	var original := Loader.load_file(Loader.DEFAULT_PATH)
	var modified := Loader.load_file("res://tests/fixtures/modified_scenario.json")
	for result in [original, modified]:
		_check(result.error.is_empty(), "expected a valid fixture: " + result.error)
	if not original.error.is_empty() or not modified.error.is_empty():
		return

	var first: Dictionary = original.scenario
	var second: Dictionary = modified.scenario
	_check(first.id == "rowan_house_study" and second.id == "modified_test_only",
			"scenario identifiers come from the files")
	_check(first.house_id == "preview_house" and second.house_id == first.house_id,
			"both fixtures select the same house")
	_check(first.preparation_resources == {"points": 23, "kit_capacity": 2}
			and second.preparation_resources.is_empty(), "authored resources opt in; older scenarios still load")
	_check(first.nightly_doll_for == &"test_a" and second.nightly_doll_for == &"",
			"the authored doll is linked to the known hook; older scenarios have no doll")
	_check(first.cast == {
		&"test_a": {"room_id": &"parlor", "start_cell": Vector3i(-3, 0, 2)},
		&"test_b": {"room_id": &"study", "start_cell": Vector3i(1, 0, 1)},
	}, "default cast and starts were loaded")
	_check(second.cast == {
		&"test_c": {"room_id": &"study", "start_cell": Vector3i(2, 0, 1)},
	}, "modified cast and start were loaded")
	_check(second.surveillance.camera_rooms == [&"study", &"parlor", &"entry_hall", &"stair_hall",
			&"rear_hall", &"kitchen", &"dining", &"powder_room", &"primary_bedroom", &"bedroom",
			&"en_suite", &"landing", &"reading_room", &"bathroom"],
			"authored surveillance values were retained")
	_check(first.parameters.additional_reading_spots == [Vector3i(-2, 0, -5), Vector3i(3, 1, 2)]
			and second.parameters.additional_reading_spots.is_empty(),
			"the live scenario adds validated reading spots on both floors; old scenarios need no extra field")
	var start: Vector3i = second.parameters.navigation_example_start
	var exit_id: StringName = second.parameters.required_exit_id
	var plan := Preview.floor_plan(true, start, exit_id)
	_check(plan.example_route == [Vector3i(2, 0, 1), Vector3i(2, 0, 2), Vector3i(3, 0, 2),
			Vector3i(3, 0, 3)],
			"modified parameters change the preview projection without a new house")
	_check(not plan.has("cast") and not plan.has("surveillance") and not plan.has("parameters"),
			"the renderer gets the floor plan and example, not the scenario")


func _test_rejections() -> void:
	var text := FileAccess.get_file_as_string(Loader.DEFAULT_PATH)
	for value: Variant in [-1, 1.5, "23", 2_147_483_648]:
		var source: Dictionary = JSON.parse_string(text)
		source.preparation_resources.points = value
		_expect_error(Loader.parse(JSON.stringify(source)), "preparation_resources.points")
	_expect_error(Loader.load_file("res://scenarios/missing.json"), "missing.json")
	_expect_error(Loader.parse("{broken"), "JSON line")
	_expect_error(Loader.parse("[]"), "expected a scenario object")
	_expect_error(Loader.parse(text.replace('"preview_house"', '"unbuilt"')), "unknown house 'unbuilt'")
	_expect_error(Loader.parse(text.replace('"front"', '"back"')), "unknown exit 'back'")
	_expect_error(Loader.parse(text.replace('"front"', '[]')), "parameters.required_exit_id")
	_expect_error(Loader.parse(text.replace('"id": "test_b"', '"id": "test_a"')), "duplicate cast identifier")
	_expect_error(Loader.parse(text.replace('"room_id": "study"', '"room_id": "attic"')),
			"cast[1] (test_b).room_id: unknown room 'attic'")
	for cell in ["[1, 0, -1]", "[1, 1, 1]", "[3, 0, 4]", "[-3, 0, 2]"]:
		_expect_error(Loader.parse(text.replace("[1, 0, 1]", cell)), "is not walkable in room 'study'")
	for cell in ["[1.5, 0, 1]", "[4294967297, 0, 1]", "[1, 0]"]:
		_expect_error(Loader.parse(text.replace("[1, 0, 1]", cell)), "expected three integers")
	_expect_error(Loader.parse(text.replace('"study", "entry_hall"', '"attic", "entry_hall"')),
			"surveillance.camera_rooms: unknown room 'attic'")
	_expect_error(Loader.parse(text.replace('"study", "entry_hall"', '"parlor", "entry_hall"')),
			"surveillance.camera_rooms: duplicate room 'parlor'")
	_expect_error(Loader.parse(text.replace('"study", "entry_hall"', '"entry_hall"')),
			"surveillance.camera_rooms: missing coverage for room 'study'")
	_expect_error(Loader.parse(text.replace(', "bathroom"', '')),
			"surveillance.camera_rooms: missing coverage for room 'bathroom'")
	_expect_error(Loader.parse(text.replace(', "reading_room"', '')),
			"surveillance.camera_rooms: missing coverage for room 'reading_room'")
	_expect_error(Loader.parse(text.replace(', "stair_hall"', '')),
			"surveillance.camera_rooms: missing coverage for room 'stair_hall'")
	var upper_cast := Loader.parse(text.replace('"room_id": "study", "start_cell": [1, 0, 1]',
			'"room_id": "reading_room", "start_cell": [3, 1, 2]'))
	_check(upper_cast.error.is_empty(), "an upstairs start with stair access to the exit is valid")
	_expect_error(Loader.parse(text.replace('"navigation_example_start": [-3, 0, 2]',
			'"navigation_example_start": [3, 0, 4]')), "expected a walkable cell with a route")
	var upper_landing := Loader.parse(text.replace("[[-2, 0, -5], [3, 1, 2]]", "[[5, 1, -2]]"))
	_check(upper_landing.error.is_empty(), "the upper landing is a valid walkable cell")
	for invalid in ["{}", "[[2, 0, -1]]", "[[-2, 0, -5], [-2, 0, -5]]",
			"[[5, 1, -1]]", "[[0, 2, -1]]", "[[5, 0, -1]]", "[[-4, 1, -6]]"]:
		_expect_error(Loader.parse(text.replace("[[-2, 0, -5], [3, 1, 2]]", invalid)),
				"parameters.additional_reading_spots")


func _test_dossiers() -> void:
	var text := FileAccess.get_file_as_string(Loader.DEFAULT_PATH)
	var original: Dictionary = JSON.parse_string(text)
	var result := Loader.parse(text)
	if not result.error.is_empty():
		_check(false, result.error)
		return
	var dossiers: Dictionary = result.scenario.dossiers
	_check(dossiers.size() == 2 and dossiers[&"test_a"].age == 34
			and dossiers[&"test_a"].known_hook == "Reported a fear of porcelain dolls during the intake interview."
			and not dossiers[&"test_b"].has("known_hook")
			and dossiers[&"test_a"].portrait is Texture2D and dossiers[&"test_b"].portrait is Texture2D,
			"both cards have portraits; only one has a documented hook")
	var authored: Dictionary = original.cast[0].dossier
	for field: String in authored.keys():
		var incomplete := original.duplicate(true)
		incomplete.cast[0].dossier.erase(field)
		if field == "known_hook":
			_expect_error(Loader.parse(JSON.stringify(incomplete)), "nightly_doll_for")
			incomplete.erase("nightly_doll_for")
			_check(Loader.parse(JSON.stringify(incomplete)).error.is_empty(),
					"a scenario without a doll does not require anyone to have a hook")
		else:
			_expect_error(Loader.parse(JSON.stringify(incomplete)), "cast[0] (test_a).dossier." + field)
	for invalid: Variant in ["test_b", "unknown", []]:
		var changed := original.duplicate(true)
		changed.nightly_doll_for = invalid
		_expect_error(Loader.parse(JSON.stringify(changed)), "nightly_doll_for")
	var unrelated := original.duplicate(true)
	unrelated.cast[0].dossier.known_hook = "Avoids thunderstorms"
	_expect_error(Loader.parse(JSON.stringify(unrelated)), "nightly_doll_for")
	unrelated.erase("nightly_doll_for")
	var unrelated_result := Loader.parse(JSON.stringify(unrelated))
	_check(unrelated_result.error.is_empty()
			and unrelated_result.scenario.dossiers[&"test_a"].known_hook == "Avoids thunderstorms",
			"unrelated hook text is valid dossier research without the doll")
	for invalid: Array in [
		["age", 34.5], ["age", 0], ["age", "34"], ["occupation", []], ["background", " "],
		["portrait", "res://scenarios/portraits/missing.svg"],
		["portrait", "res://scenarios/portraits/../house_preview.json"], ["known_hook", null],
	]:
		var changed := original.duplicate(true)
		changed.cast[0].dossier[invalid[0]] = invalid[1]
		_expect_error(Loader.parse(JSON.stringify(changed)), "cast[0] (test_a).dossier." + invalid[0])
	original.cast[1].dossier = null
	_expect_error(Loader.parse(JSON.stringify(original)), "cast[1] (test_b).dossier: expected an object")
	original.cast[1].erase("dossier")
	_expect_error(Loader.parse(JSON.stringify(original)), "every participant must have a dossier")
	original.erase("briefing")
	authored.private_memory = {"thought": "Do not project this"}
	authored.fear = 90
	result = Loader.parse(JSON.stringify(original))
	_check(result.error.is_empty() and result.scenario.dossiers.size() == 1
			and result.scenario.dossiers[&"test_a"] == dossiers[&"test_a"]
			and not result.scenario.cast[&"test_a"].has("dossier"),
			"missing cards stay absent and non-allowlisted fields never leave the authored row")


func _test_briefing_and_cast_inputs() -> void:
	var text := FileAccess.get_file_as_string(Loader.DEFAULT_PATH)
	var original: Dictionary = JSON.parse_string(text)
	var scenario: Dictionary = Loader.parse(text).scenario
	_check(scenario.briefing.title == "The Rowan House Study"
			and scenario.motives == {&"test_a": Loader.Runtime.Motive.KEEP_DISTANCE,
				&"test_b": Loader.Runtime.Motive.UNDERSTAND_CUE}
			and scenario.trusted_contacts == {&"test_a": [&"test_b"]}
			and not scenario.dossiers[&"test_a"].has("motive")
			and not scenario.dossiers[&"test_a"].has("trusted_contacts"),
			"the briefing and runtime inputs load; private inputs stay out of the dossiers")
	for field: String in Loader.BRIEFING_FIELDS:
		var incomplete := original.duplicate(true)
		incomplete.briefing.erase(field)
		_expect_error(Loader.parse(JSON.stringify(incomplete)), "briefing." + field)
	_expect_error(Loader.parse(text.replace('"understand_cue"', '"unimplemented"')), "unknown motive")
	_expect_error(Loader.parse(text.replace('["test_b"]', '["unknown"]')), "unknown cast identifier")
	_expect_error(Loader.parse(text.replace('["test_b"]', '["test_a"]')), "distinct other cast identifiers")
	_expect_error(Loader.parse(text.replace('["test_b"]', '["test_b", "test_b"]')), "distinct other cast identifiers")


func _expect_error(result: Dictionary, reason: String) -> void:
	_check(result.scenario.is_empty() and reason in result.error,
			"expected rejection mentioning '%s', got '%s'" % [reason, result.error])


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
