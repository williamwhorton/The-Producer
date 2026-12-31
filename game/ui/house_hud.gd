extends CanvasLayer

signal pause_changed(paused: bool)
signal speed_changed(speed: int)
signal floor_changed(floor: int)
signal overview_requested
signal view_rotated(quarter_turn: int)
signal action_confirmed(action: StringName)
signal order_cancelled(ticket: int)
signal history_opened
signal drawer_opened
signal dossier_requested
signal setup_dossier_requested(id: StringName)
signal skirmish_started(start_paused: bool)
signal abandon_confirmed
signal results_requested
signal new_skirmish_requested
signal main_menu_requested
signal nightly_preparation_requested
signal nightly_preparation_confirmed(choice: StringName)
signal fixture_preparation_requested(effect: StringName)
signal portable_drag_requested(point: Vector2)
signal portable_cancel_requested
signal effect_audio_muted(muted: bool)
signal flashes_reduced(reduced: bool)

const HousePreview = preload("res://observation/house_preview.gd")
const AFTERMATH_COLOR := Color(0.64, 0.88, 0.82)
const CAPTION_SECONDS := 1.5
const NAVIGATION_HINT := "Right-drag / scroll · Alt / H: highlight · F6: effects"
const SOUND_TEXT := {
	&"telephone_ring": "Ring",
	&"knock": "Knock",
	&"floorboard_creak": "Creak",
	&"bulb_pop": "Sharp pop",
	&"sharp_pop": "Sharp pop",
	&"indistinct_speech": "Indistinct speech",
}

# The title screen and F6 share these effect preferences until the game exits.
static var mute_effect_audio := false
static var reduce_flashes := false

var _captions: Dictionary[StringName, Dictionary] = {}
var _participant_names: Dictionary[StringName, String]

@onready var _room: Label = $Footer/Room
@onready var _pause: Button = $TimeControls/Pause
@onready var _action: OptionButton = $Interventions/Action
@onready var _confirm: Button = $Interventions/Confirm
@onready var _pending: OptionButton = $OrdersPanel/List/Pending
@onready var _cancel: Button = $OrdersPanel/List/Cancel
@onready var _context: VBoxContainer = $Interventions
@onready var _round: VBoxContainer = $RoundCheckpoint/Center/Card/Content
@onready var _nightly: GridContainer = $NightlyPreparation/Content


func _ready() -> void:
	_pause.toggled.connect(_set_paused)
	var speed_menu: OptionButton = $TimeControls/Speed
	speed_menu.item_selected.connect(func(index: int) -> void:
		speed_changed.emit(speed_menu.get_item_id(index)))
	$Floor.item_selected.connect(floor_changed.emit)
	$Overview.pressed.connect(overview_requested.emit)
	$Rotation/Left.pressed.connect(view_rotated.emit.bind(-1))
	$Rotation/Right.pressed.connect(view_rotated.emit.bind(1))
	_confirm.pressed.connect(_confirm_action)
	_cancel.pressed.connect(_cancel_order)
	$TimeControls/History.toggled.connect(_toggle_history)
	$TimeControls/Orders.toggled.connect(_toggle_orders)
	$Interventions/Dossier.pressed.connect(dossier_requested.emit)
	$DossierPanel/Card/Close.pressed.connect(hide_dossier)
	$PreparationControls/Start.pressed.connect(skirmish_started.emit.bind(false))
	$PreparationControls/StartPaused.pressed.connect(skirmish_started.emit.bind(true))
	var fixtures: PopupMenu = $PreparationControls/Fixtures.get_popup()
	var names: Dictionary = preload("res://simulation/skirmish_preparations.gd").NAMES
	for effect: StringName in names:
		fixtures.add_item(names[effect])
		fixtures.set_item_metadata(fixtures.item_count - 1, effect)
	fixtures.index_pressed.connect(func(index: int) -> void:
		fixture_preparation_requested.emit(fixtures.get_item_metadata(index)))
	$Briefing/Center/Card/Content/Continue.pressed.connect(enter_preparation)
	$TimeControls/Abandon.pressed.connect(_ask_to_abandon)
	$AbandonConfirmation.confirmed.connect(abandon_confirmed.emit)
	$TimeControls/Results.pressed.connect(results_requested.emit)
	$Results/Card/Content/NewSkirmish.pressed.connect(new_skirmish_requested.emit)
	$Results/Card/Content/MainMenu.pressed.connect(main_menu_requested.emit)
	_round.get_node("Continue").pressed.connect(nightly_preparation_requested.emit)
	_nightly.get_node("Resume").pressed.connect(_confirm_nightly_preparation)
	_nightly.get_node("Cancel").pressed.connect(portable_cancel_requested.emit)
	_nightly.get_node("Doll").gui_input.connect(_drag_portable)
	$RoundCheckpoint/Center/Card/Content/History.toggled.connect(_toggle_round_history)
	$EffectOptions.add_check_item("Mute effect audio")
	$EffectOptions.add_check_item("Reduce flashes")
	$EffectOptions.set_item_checked(0, mute_effect_audio)
	$EffectOptions.set_item_checked(1, reduce_flashes)
	$EffectOptions.index_pressed.connect(_toggle_effect_option)
	var cast_menu: PopupMenu = $PreparationControls/Cast.get_popup()
	cast_menu.index_pressed.connect(func(index: int) -> void:
		setup_dossier_requested.emit(cast_menu.get_item_metadata(index)))
	show_focus("")
	show_target("", "", {})
	show_pending({})


func show_preparation(participant_names: Dictionary[StringName, String], briefing: Dictionary,
		scenario_seed: int) -> void:
	_participant_names = participant_names
	var cast_menu: PopupMenu = $PreparationControls/Cast.get_popup()
	for id: StringName in participant_names:
		cast_menu.add_item(participant_names[id])
		cast_menu.set_item_metadata(cast_menu.item_count - 1, id)
	$PreparationControls/Cast.visible = not participant_names.is_empty()
	$PreparationControls.show()
	$TimeControls.hide()
	if briefing.is_empty():
		enter_preparation()
		return
	$Heading/Subtitle.text = "SCENARIO BRIEFING"
	$Floor.hide()
	$Overview.hide()
	_show_navigation(false)
	$Footer.hide()
	$PreparationControls/Start.hide()
	$PreparationControls/StartPaused.hide()
	$PreparationControls/Fixtures.hide()
	var content := $Briefing/Center/Card/Content
	content.get_node("Title").text = briefing.title
	content.get_node("Premise").text = briefing.premise + "\n\n" + briefing.surveillance
	content.get_node("Objective").text = briefing.objective
	content.get_node("Seed").text = "Scenario seed: %d" % scenario_seed
	$Briefing.show()
	content.get_node("Continue").grab_focus()


func enter_preparation() -> void:
	$Briefing.hide()
	hide_dossier()
	$Floor.show()
	$Overview.show()
	_show_navigation(true)
	$Footer.show()
	$PreparationControls/Start.show()
	$PreparationControls/StartPaused.show()
	$PreparationControls/Fixtures.show()
	$Heading/Subtitle.text = "PREPARATION  /  SIMULATION STOPPED"
	_room.text = "Before participants arrive"
	show_fixture_targeting("")
	$PreparationControls/Bulb.show()
	$Heading/Title.hide()
	$Heading/Subtitle.text = "PREPARATION  /  SIMULATION STOPPED"
	_room.text = "Before participants arrive"
	$Footer/Hint.text = NAVIGATION_HINT
	_confirm.text = "Apply change"


func show_fixture_targeting(name: String, feedback := "") -> void:
	$PreparationControls/Fixtures.text = "Prepare fixture" if name.is_empty() else name
	$Footer/Hint.text = feedback if not feedback.is_empty() else (
		"Teal: prepare  ·  Amber: remove  ·  Esc: cancel" if not name.is_empty()
		else "Choose a preparation, then click its site  ·  Right-drag / scroll: navigate  ·  F6: effects")


func select_floor(floor: int) -> void:
	$Floor.select(floor)


func _show_navigation(visible: bool) -> void:
	$Floor.visible = visible
	$Rotation.visible = visible


func show_live_controls() -> void:
	$Briefing.hide()
	$Floor.show()
	$Overview.show()
	_show_navigation(true)
	$Footer.show()
	$PreparationControls.hide()
	$TimeControls.show()
	$Heading/Title.hide()
	$Heading/Subtitle.text = "STUDY IN PROGRESS  /  LIVE CAMERAS"
	show_focus("")
	$Footer/Hint.text = NAVIGATION_HINT
	_confirm.text = "Confirm order"


func _ask_to_abandon() -> void:
	$AbandonConfirmation.popup_centered()
	$AbandonConfirmation.get_cancel_button().grab_focus()


func show_round_end(round_number: int, date: String) -> void:
	close_drawers()
	$AbandonConfirmation.hide()
	$EffectOptions.hide()
	$TimeControls/Speed.get_popup().hide()
	$Floor.get_popup().hide()
	$Interventions/Action.get_popup().hide()
	_pending.get_popup().hide()
	$TimeControls.hide()
	$Floor.hide()
	$Overview.hide()
	_show_navigation(false)
	$Footer.hide()
	$Caption.hide()
	_round.get_node("Title").text = "Round %d complete" % round_number
	_round.get_node("Date").text = date
	_round.get_node("Detail").text = "The house is paused. Take as long as you need."
	_round.get_node("History").show()
	_round.get_node("Continue").show()
	$RoundCheckpoint.show()
	_round.get_node("Continue").grab_focus()


func show_nightly_preparation(end_label: String, can_place_doll: bool, participant_name: String) -> void:
	_round.get_node("History").button_pressed = false
	$RoundCheckpoint.hide()
	$Floor.show()
	$Overview.show()
	_show_navigation(true)
	$Footer.show()
	$Footer/Hint.text = "1 / 2: change floor while dragging · Esc: cancel placement"
	$Heading.hide()
	_nightly.get_node("Date").text = "%s (paused)\nResume through %s" % [_round.get_node("Date").text, end_label]
	var doll: Button = _nightly.get_node("Doll")
	doll.tooltip_text = "%s’s dossier documents a fear of porcelain dolls." % participant_name
	doll.visible = can_place_doll
	var status := "Drag to open floor or a tabletop. A green preview marks a valid drop." if can_place_doll else (
		"No minor change available." if participant_name.is_empty() else "The doll is already staged.")
	show_portable_proposal("", status)
	$NightlyPreparation.show()


func _drag_portable(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		portable_drag_requested.emit($NightlyPreparation/Content/Doll.get_global_transform_with_canvas() * event.position)


func show_portable_proposal(room: String, feedback: String) -> void:
	var pending := not room.is_empty()
	_nightly.get_node("Cancel").visible = pending
	_nightly.get_node("Status").text = ("Proposed: %s (1 change). Drag again to move it. " % room if pending else "") + feedback
	_nightly.get_node("Resume").text = "Stage doll and resume" if pending else "Resume without a change"


func _confirm_nightly_preparation() -> void:
	nightly_preparation_confirmed.emit(&"doll" if _nightly.get_node("Cancel").visible else &"skip")


func start_nightly_window(used_change: bool) -> void:
	$Heading/Subtitle.text = "NIGHTLY WINDOW  /  %d OF 1 CHANGE USED" % int(used_change)


func finish_nightly_window() -> void:
	$Heading/Subtitle.text = "STUDY IN PROGRESS  /  LIVE CAMERAS"


func _toggle_round_history(open: bool) -> void:
	$RoundCheckpoint/Center/Card/Content/Records.visible = open
	if open:
		history_opened.emit()


func hide_round_end() -> void:
	$RoundCheckpoint/Center/Card/Content/History.button_pressed = false
	$RoundCheckpoint.hide()
	$NightlyPreparation.hide()
	$Heading.show()
	$TimeControls.show()
	$Floor.show()
	$Overview.show()
	_show_navigation(true)
	$Footer.show()
	$Caption.show()
	$Footer/Hint.text = NAVIGATION_HINT
	_pause.grab_focus()


func show_aftermath() -> void:
	$AbandonConfirmation.hide()
	$TimeControls/Abandon.hide()
	$TimeControls/Results.show()
	$Heading/Subtitle.text = "VICTORY  /  HAUNTING ESTABLISHED"
	$Heading/Subtitle.add_theme_color_override("font_color", AFTERMATH_COLOR)
	$Footer/Hint.text = "Observation only · " + NAVIGATION_HINT


func show_results(victory: bool, scenario_seed: int) -> void:
	close_drawers()
	$AbandonConfirmation.hide()
	$TimeControls.hide()
	$Floor.hide()
	$Overview.hide()
	_show_navigation(false)
	$Footer.hide()
	$Caption.hide()
	$Heading/Title.show()
	$Heading/Subtitle.text = "SKIRMISH RESULTS"
	if victory:
		$Results/Card/Content/Outcome.text = "Victory"
		$Results/Card/Content/Outcome.add_theme_color_override("font_color", AFTERMATH_COLOR)
		$Results/Card/Content/Detail.text = "A permanent haunting was established."
	else:
		$Results/Card/Content/Outcome.text = "Skirmish abandoned"
		$Results/Card/Content/Detail.text = "No permanent haunting was established."
	$Results/Card/Content/Seed.text = "Scenario seed: %d" % scenario_seed
	$Results.show()
	$Results/Card/Content/NewSkirmish.grab_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if not $RoundCheckpoint.visible and event.is_pressed() and not event.is_echo() and event.keycode == KEY_F6:
		$EffectOptions.popup_on_parent(Rect2i(28, 80, 0, 0))
		get_viewport().set_input_as_handled()


func _toggle_effect_option(index: int) -> void:
	var options: PopupMenu = $EffectOptions
	var checked := not options.is_item_checked(index)
	options.set_item_checked(index, checked)
	match index:
		0:
			mute_effect_audio = checked
			effect_audio_muted.emit(checked)
		1:
			reduce_flashes = checked
			flashes_reduced.emit(checked)


func show_calendar(text: String) -> void:
	$TimeControls/Calendar.text = text


func set_paused(paused: bool) -> void:
	_pause.button_pressed = paused


func show_focus(room_name: String) -> void:
	_room.text = "Mic off" if room_name.is_empty() else "Mic · " + room_name


func show_target(room_name: String, devices: String, actions: Dictionary[StringName, String],
		has_dossier := false) -> void:
	$Interventions/Heading.text = room_name
	$Interventions/Devices.text = devices
	$Interventions/Devices.visible = not devices.is_empty()
	var previous: Variant = _action.get_selected_metadata()
	_action.clear()
	for action: StringName in actions:
		_action.add_item(actions[action])
		var index := _action.item_count - 1
		_action.set_item_metadata(index, action)
		if action == previous:
			_action.select(index)
	if actions.is_empty():
		_action.add_item("No available action")
	if _action.selected == -1:
		_action.select(0)
	_action.disabled = actions.is_empty()
	_confirm.disabled = _action.disabled
	_action.visible = not actions.is_empty()
	_confirm.visible = _action.visible
	$Interventions/Dossier.visible = has_dossier


func place_target(anchor: Vector2) -> void:
	var view := get_viewport().get_visible_rect()
	if not view.grow_individual(0, -$TopStrip.size.y, 0, -$BottomStrip.size.y).has_point(anchor):
		hide_target()
		return
	_context.show()
	_context.reset_size()
	var menu_size := _context.get_combined_minimum_size()
	var side := -menu_size.x - 18 if anchor.x < view.get_center().x else 18.0
	var position := anchor + Vector2(side, 12)
	# Leave space for the action dropdown to open below the context controls.
	_context.position = position.clamp(Vector2(14, 56), view.end - menu_size - Vector2(14, 116))
	$ContextBackground.position = _context.position - Vector2(8, 6)
	$ContextBackground.size = menu_size + Vector2(16, 12)
	$ContextBackground.show()


func hide_target() -> void:
	_context.hide()
	$ContextBackground.hide()


func show_dossier(card: Dictionary) -> void:
	$DossierPanel/Card/Portrait.texture = card.portrait
	$DossierPanel/Card/Name.text = card.name
	$DossierPanel/Card/Biography.text = "Age: %d  ·  Sex: %s\nOccupation: %s\n\n%s" % [
		card.age, card.sex, card.occupation, card.background,
	]
	var hook: Label = $DossierPanel/Card/KnownHook
	hook.visible = card.has("known_hook")
	hook.text = "Documented hook: " + card.known_hook if hook.visible else ""
	$DossierPanel.show()
	# Shrink after the wrapped labels have been laid out at their card width.
	$DossierPanel.reset_size.call_deferred()
	$DossierPanel/Card/Close.grab_focus()


func hide_dossier() -> void:
	$DossierPanel.hide()


func close_drawers() -> void:
	$TimeControls/History.button_pressed = false
	$TimeControls/Orders.button_pressed = false


func _toggle_history(open: bool) -> void:
	$HistoryPanel.visible = open
	if open:
		$TimeControls/Orders.button_pressed = false
		drawer_opened.emit()
		history_opened.emit()


func _toggle_orders(open: bool) -> void:
	$OrdersPanel.visible = open
	if open:
		$TimeControls/History.button_pressed = false
		drawer_opened.emit()


func history_visible() -> bool:
	return $HistoryPanel.visible


func show_history(records: Array[Dictionary], calendar_label: Callable) -> void:
	var blocks: Array[String] = []
	for record: Dictionary in records:
		var lines: Array[String] = []
		for line: Dictionary in record.lines:
			lines.append("%s · Room mic\n%s" % [calendar_label.call(line.tick), _speech_text(line)])
		blocks.append("\n".join(lines))
	var text := "No attended dialogue yet." if blocks.is_empty() else "\n\n".join(blocks)
	if $RoundCheckpoint.visible:
		$RoundCheckpoint/Center/Card/Content/Records.text = text
	else:
		$HistoryPanel/Records.text = text


func update_captions(delta: float, events: Array[Dictionary]) -> void:
	for kind: StringName in _captions.keys():
		_captions[kind].seconds -= delta
		if _captions[kind].seconds <= 0.0:
			_captions.erase(kind)
	for event: Dictionary in events:
		var kind: StringName = event.kind
		var text: String
		if kind in [&"speech", &"indistinct_speech"]:
			# Replace the last speech caption even when intelligibility changes.
			text = _speech_text(event) if kind == &"speech" else SOUND_TEXT[kind]
			kind = &"speech"
		else:
			text = SOUND_TEXT[kind]
		_captions[kind] = {"text": text, "seconds": CAPTION_SECONDS}
	var lines: Array[String] = []
	for caption: Dictionary in _captions.values():
		lines.append(caption.text)
	$Caption.text = "\n".join(lines)


func clear_captions() -> void:
	_captions.clear()
	$Caption.text = ""


func _speech_text(line: Dictionary) -> String:
	var attribution: Array[String] = []
	if line.has("location"):
		attribution.append(HousePreview.room_name(line.location.room_id))
	if line.has("speaker"):
		attribution.append(_participant_names.get(line.speaker, String(line.speaker)))
	return line.text if attribution.is_empty() else "%s: %s" % [" · ".join(attribution), line.text]


func show_pending(orders: Dictionary[int, String]) -> void:
	var previous := _pending.get_selected_id()
	_pending.clear()
	for ticket: int in orders:
		_pending.add_item(orders[ticket], ticket)
		if ticket == previous:
			_pending.select(_pending.item_count - 1)
	if orders.is_empty():
		_pending.add_item("No pending orders")
	if _pending.selected == -1:
		_pending.select(0)
	_pending.disabled = orders.is_empty()
	if orders.is_empty():
		$TimeControls/Orders.button_pressed = false
	$TimeControls/Orders.text = "Orders (%d)" % orders.size()
	$TimeControls/Orders.visible = not orders.is_empty()
	_update_cancel()


func _confirm_action() -> void:
	if not _confirm.disabled:
		action_confirmed.emit(_action.get_selected_metadata())


func _cancel_order() -> void:
	if not _cancel.disabled:
		order_cancelled.emit(_pending.get_selected_id())


func _update_cancel() -> void:
	_cancel.disabled = not _pause.button_pressed or _pending.disabled


func _set_paused(paused: bool) -> void:
	_pause.text = "Resume" if paused else "Pause"
	_confirm.text = "Confirm for resume" if paused else "Confirm order"
	_update_cancel()
	pause_changed.emit(paused)
