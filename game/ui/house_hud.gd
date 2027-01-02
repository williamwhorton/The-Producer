extends CanvasLayer

signal pause_changed(paused: bool)
signal speed_changed(speed: int)
signal floor_changed(floor: int)
signal overview_requested
signal view_rotated(quarter_turn: int)
signal view_zoomed(button: MouseButton)
signal dock_changed(width: float)
signal order_requested(room: StringName, action: StringName)
signal order_cancelled(ticket: int)
signal history_opened
signal dossier_requested
signal setup_dossier_requested(id: StringName)
signal skirmish_started(start_paused: bool)
signal abandon_confirmed
signal results_requested
signal new_skirmish_requested
signal main_menu_requested
signal nightly_preparation_requested
signal nightly_preparation_confirmed(choice: StringName)
signal preparation_drag_requested(effect: StringName, point: Vector2)
signal kit_changed(effect: StringName, retain: bool)
signal portable_cancel_requested
signal nightly_undo_requested
signal nightly_recover_requested(unit: int)
signal effect_audio_muted(muted: bool)
signal flashes_reduced(reduced: bool)

const HousePreview = preload("res://observation/house_preview.gd")
const AFTERMATH_COLOR := Color(0.64, 0.88, 0.82)
const CAPTION_SECONDS := 1.5
const NAVIGATION_HINT := "Right-drag / scroll · 1/2: floor · F6: effects"
const Catalogue = preload("res://simulation/intervention_catalogue.gd")
const Ledger = preload("res://simulation/intervention_ledger.gd")
const ITEM_ICONS := {&"floorboards": "▤", &"thermostat": "◈", &"phone": "☎", &"bulb": "☼", &"doll": "♟"}
const ITEM_LABELS := {
	&"floorboards": "Creaky floorboards", &"thermostat": "Remote thermostat",
	&"phone": "Remote phone ring", &"bulb": "Popping bulb", &"doll": "Porcelain doll",
}
const ITEM_DETAILS := {
	&"floorboards": "Drag onto eligible timber or a highlighted stair tread. Creaks are triggered by footsteps.",
	&"thermostat": "Drag onto a highlighted thermostat to install remote temperature control.",
	&"phone": "Drag onto the house phone to prepare the disconnected remote ringer.",
	&"bulb": "Drag onto a highlighted light fixture to prepare a one-use pop.",
	&"doll": "Drag to supported open floor or a surface. Green marks a valid drop; Escape cancels.",
}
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
var _inventory_buttons: Dictionary[StringName, Button] = {}
var _resources_enabled := false
var _night_doll_stock := false
var _mode := &"briefing"
var _dock_open := true

@onready var _room: Label = $Footer/Room
@onready var _pause: Button = $TimeControls/Pause
@onready var _pending: OptionButton = $OrdersPanel/List/Pending
@onready var _cancel: Button = $OrdersPanel/List/Cancel
@onready var _round: VBoxContainer = $RoundCheckpoint/Center/Card/Content
@onready var _nightly: VBoxContainer = $NightlyPreparation/Content
@onready var _card: VBoxContainer = $DossierPanel/Scroll/Card


func _ready() -> void:
	_pause.toggled.connect(_set_paused)
	var speed_menu: OptionButton = $TimeControls/Speed
	speed_menu.item_selected.connect(func(index: int) -> void:
		speed_changed.emit(speed_menu.get_item_id(index)))
	$Floor.item_selected.connect(floor_changed.emit)
	$Overview.pressed.connect(overview_requested.emit)
	$Rotation/Left.pressed.connect(view_rotated.emit.bind(-1))
	$Rotation/Right.pressed.connect(view_rotated.emit.bind(1))
	$Rotation/ZoomOut.pressed.connect(view_zoomed.emit.bind(MOUSE_BUTTON_WHEEL_DOWN))
	$Rotation/ZoomIn.pressed.connect(view_zoomed.emit.bind(MOUSE_BUTTON_WHEEL_UP))
	$Equipment.order_requested.connect(order_requested.emit)
	$DockToggle.pressed.connect(_toggle_dock)
	_cancel.pressed.connect(_cancel_order)
	$TimeControls/History.toggled.connect(_toggle_history)
	$TimeControls/Orders.toggled.connect(_toggle_orders)
	$Interventions/Dossier.pressed.connect(dossier_requested.emit)
	_card.get_node("Close").pressed.connect(hide_dossier)
	$PreparationControls/Start.pressed.connect(skirmish_started.emit.bind(false))
	$PreparationControls/StartPaused.pressed.connect(skirmish_started.emit.bind(true))
	for effect: StringName in ITEM_ICONS:
		var row := VBoxContainer.new()
		row.name = effect
		$Inventory/Items.add_child(row)
		var controls := HBoxContainer.new()
		controls.name = "Controls"
		row.add_child(controls)
		var item := Button.new()
		item.name = "Item"
		item.text = "%s  %s" % [ITEM_ICONS[effect], ITEM_LABELS[effect]]
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.tooltip_text = ITEM_DETAILS[effect]
		item.alignment = HORIZONTAL_ALIGNMENT_LEFT
		item.mouse_entered.connect(_describe_item.bind(effect))
		item.focus_entered.connect(_describe_item.bind(effect))
		item.gui_input.connect(_drag_item.bind(item, effect))
		controls.add_child(item)
		_inventory_buttons[effect] = item
		if effect in [&"doll", &"bulb"]:
			for retain: bool in [false, true]:
				var change := Button.new()
				change.name = "Retain" if retain else "Refund"
				change.text = "+" if retain else "−"
				change.custom_minimum_size.x = 30
				change.tooltip_text = ("Retain: " if retain else "Refund: ") + ITEM_LABELS[effect]
				if retain:
					change.tooltip_text += "\n%d points · %d kit space" % [
						Catalogue.DEFINITIONS[effect].points, Catalogue.DEFINITIONS[effect].bulk]
					change.mouse_entered.connect(_describe_item.bind(effect))
					change.focus_entered.connect(_describe_item.bind(effect))
				change.pressed.connect(kit_changed.emit.bind(effect, retain))
				controls.add_child(change)
		var count := Label.new()
		count.name = "Count"
		count.add_theme_font_size_override("font_size", 14)
		row.add_child(count)
	$Briefing/Center/Card/Content/Continue.pressed.connect(enter_preparation)
	$TimeControls/Abandon.pressed.connect(_ask_to_abandon)
	$NightAbandon.pressed.connect(_ask_to_abandon)
	$AbandonConfirmation.confirmed.connect(abandon_confirmed.emit)
	$TimeControls/Results.pressed.connect(results_requested.emit)
	$Results/Card/Content/NewSkirmish.pressed.connect(new_skirmish_requested.emit)
	$Results/Card/Content/MainMenu.pressed.connect(main_menu_requested.emit)
	_round.get_node("Continue").pressed.connect(nightly_preparation_requested.emit)
	_nightly.get_node("Resume").pressed.connect(_confirm_nightly_preparation)
	_nightly.get_node("DraftButtons/Cancel").pressed.connect(portable_cancel_requested.emit)
	_nightly.get_node("DraftButtons/Undo").pressed.connect(nightly_undo_requested.emit)
	$Inventory/DollControls/Recover.pressed.connect(func() -> void:
		nightly_recover_requested.emit(selected_nightly_doll()))
	$Inventory/DollControls/Recover.tooltip_text = "Return the selected doll to the kit (%d action)." \
			% Catalogue.DEFINITIONS.doll.nightly[Catalogue.Operation.RECOVER]
	$Inventory/DollControls/Selection.item_selected.connect(func(index: int) -> void:
		$Inventory/DollControls/Recover.disabled = index == 0
		_inventory_buttons[&"doll"].disabled = index == 0 and not _night_doll_stock)
	$Inventory.resized.connect(_position_nightly_panel)
	$RoundCheckpoint/Center/Card/Content/History.toggled.connect(_toggle_round_history)
	$EffectOptions.add_check_item("Mute effect audio")
	$EffectOptions.add_check_item("Reduce flashes")
	$EffectOptions.set_item_checked(0, mute_effect_audio)
	$EffectOptions.set_item_checked(1, reduce_flashes)
	$EffectOptions.index_pressed.connect(_toggle_effect_option)
	for button: MenuButton in [$PreparationControls/Cast, $Interventions/Cast]:
		var cast_menu := button.get_popup()
		cast_menu.index_pressed.connect(func(index: int) -> void:
			setup_dossier_requested.emit(cast_menu.get_item_metadata(index)))
	show_focus("")
	show_target("", "", "")
	show_pending({})
	_sync_dock()


func show_preparation(participant_names: Dictionary[StringName, String], briefing: Dictionary,
		scenario_seed: int) -> void:
	_participant_names = participant_names
	for button: MenuButton in [$PreparationControls/Cast, $Interventions/Cast]:
		var cast_menu := button.get_popup()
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
	var content := $Briefing/Center/Card/Content
	content.get_node("Title").text = briefing.title
	content.get_node("Premise").text = briefing.premise + "\n\n" + briefing.surveillance
	content.get_node("Objective").text = briefing.objective
	content.get_node("Seed").text = "Scenario seed: %d" % scenario_seed
	$Briefing.show()
	content.get_node("Continue").grab_focus()


func enter_preparation() -> void:
	_mode = &"setup"
	$Briefing.hide()
	hide_dossier()
	$Floor.show()
	$Overview.show()
	_show_navigation(true)
	$Footer.show()
	$PreparationControls/Start.show()
	$PreparationControls/StartPaused.show()
	$Heading/Subtitle.text = "PREPARATION · STOPPED"
	_room.text = "Plan installations"
	$Footer/Hint.text = NAVIGATION_HINT
	_set_inventory(false)
	_sync_dock()


func show_fixture_targeting(effect: StringName, feedback := "") -> void:
	$Inventory/Details.text = feedback if not feedback.is_empty() else (
		"Teal: install · Amber: remove\n1/2: change floor · Esc: cancel" if effect != &"" else
		"Drag to install or remove at a fixture. Use + to retain kit stock, − to refund it."
		if _resources_enabled else "Drag to install or remove at a compatible fixture.")


func _set_inventory(nightly: bool, can_place_doll := false) -> void:
	for effect: StringName in _inventory_buttons:
		var row := $Inventory/Items.get_node(NodePath(String(effect)))
		var tracking := _resources_enabled and not nightly
		row.visible = not nightly
		if effect in [&"doll", &"bulb"]:
			if nightly:
				row.visible = _resources_enabled or (effect == &"doll" and can_place_doll)
			elif effect == &"doll":
				row.visible = tracking
			row.get_node("Controls/Retain").visible = tracking
			row.get_node("Controls/Refund").visible = tracking
			_inventory_buttons[effect].disabled = not nightly and effect == &"doll"
		_inventory_buttons[effect].visible = row.visible
		row.get_node("Count").visible = _resources_enabled
	$Inventory/DollControls.hide()
	$Inventory/Resources.visible = _resources_enabled and not nightly
	if nightly:
		$Inventory/Details.text = ITEM_DETAILS.doll if can_place_doll else "No minor change available."
	else:
		show_fixture_targeting(&"")


func _describe_item(effect: StringName) -> void:
	if _mode == &"night" and _resources_enabled:
		return
	$Inventory/Details.text = ITEM_DETAILS[effect]


func show_preparation_resources(snapshot: Dictionary) -> void:
	var was_enabled := _resources_enabled
	_resources_enabled = not snapshot.is_empty()
	if _mode == &"setup" and was_enabled != _resources_enabled:
		_set_inventory(false)
	if not _resources_enabled:
		return
	$Inventory/Resources.text = "Preparation points: %d left\nKit space: %d / %d used" % [
		snapshot.points_left, snapshot.kit_used, snapshot.kit_capacity]
	for effect: StringName in _inventory_buttons:
		var installed := 0
		var retained := 0
		for unit: Dictionary in snapshot.units.values():
			if unit.capability == effect:
				installed += int(unit.state == Ledger.State.INSTALLED)
				retained += int(unit.state == Ledger.State.KIT)
		var row := $Inventory/Items.get_node(NodePath(String(effect)))
		var definition: Dictionary = Catalogue.DEFINITIONS[effect]
		if effect in [&"doll", &"bulb"]:
			row.get_node("Count").text = "%d installed · %d kit · %d pts each" % [installed, retained, definition.points]
			row.get_node("Controls/Retain").disabled = snapshot.points_left < definition.points \
					or snapshot.kit_used + definition.bulk > snapshot.kit_capacity
			row.get_node("Controls/Refund").disabled = retained == 0
		else:
			row.get_node("Count").text = "%d installed · %d pts each · install only" % [installed, definition.points]


func _drag_item(event: InputEvent, item: Button, effect: StringName) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		preparation_drag_requested.emit(effect, item.get_global_transform_with_canvas() * event.position)


func _toggle_dock() -> void:
	if _dock_open:
		close_drawers()
		$DossierPanel.hide()
	_dock_open = not _dock_open
	_sync_dock()


func _sync_dock() -> void:
	var active := _mode in [&"setup", &"live", &"night"]
	var open := _dock_open and active
	var drawer: bool = $DossierPanel.visible or $HistoryPanel.visible or $OrdersPanel.visible
	$DockToggle.visible = active
	$DockToggle.text = "Hide panel" if open else "Show panel"
	$ContextBackground.visible = open
	$Inventory.visible = open and not drawer and _mode in [&"setup", &"night"]
	$Interventions.visible = open and not drawer and _mode == &"live"
	$NightlyPreparation.visible = open and not drawer and _mode == &"night"
	$NightAbandon.visible = _mode == &"night"
	$Equipment.visible = active
	var width := 288.0 if open else 0.0
	$Caption.offset_right = -width
	# Keep floor and camera controls clear of the nightly draft controls.
	var night_dock := width if _mode == &"night" else 0.0
	$Overview.offset_left = -251 - night_dock
	$Overview.offset_right = -164 - night_dock
	$Floor.offset_left = -158 - night_dock
	$Floor.offset_right = -16 - night_dock
	$Rotation.offset_left = -405 - night_dock
	$Rotation.offset_right = -256 - night_dock
	dock_changed.emit(width)


func show_equipment(entries: Array[Dictionary]) -> void:
	$Equipment.show_equipment(entries)


func select_floor(floor: int) -> void:
	$Floor.select(floor)


func _show_navigation(visible: bool) -> void:
	$Floor.visible = visible
	$Rotation.visible = visible


func show_live_controls() -> void:
	_mode = &"live"
	$Briefing.hide()
	$Floor.show()
	$Overview.show()
	_show_navigation(true)
	$Footer.show()
	$PreparationControls.hide()
	$TimeControls.show()
	$Heading/Title.hide()
	$Heading/Subtitle.text = "LIVE CAMERAS"
	show_focus("")
	$Footer/Hint.text = NAVIGATION_HINT
	_sync_dock()


func _ask_to_abandon() -> void:
	$AbandonConfirmation.popup_centered()
	$AbandonConfirmation.get_cancel_button().grab_focus()


func show_round_end(round_number: int, date: String) -> void:
	_mode = &"checkpoint"
	close_drawers()
	$DossierPanel.hide()
	$AbandonConfirmation.hide()
	$EffectOptions.hide()
	$TimeControls/Speed.get_popup().hide()
	$Floor.get_popup().hide()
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
	_sync_dock()
	_round.get_node("Continue").grab_focus()


func show_nightly_preparation(end_label: String, can_place_doll: bool, participant_name: String,
		resource_plan: bool) -> void:
	_mode = &"night"
	_dock_open = true
	_round.get_node("History").button_pressed = false
	$RoundCheckpoint.hide()
	$Floor.show()
	$Overview.show()
	_show_navigation(true)
	$Footer.show()
	$Footer/Hint.text = "1/2: floor · Esc: cancel drag"
	$Heading/Subtitle.text = "NIGHTLY PREPARATION · PAUSED"
	_nightly.get_node("Date").text = "%s (paused)\nResume through %s" % [_round.get_node("Date").text, end_label]
	_set_inventory(true, can_place_doll)
	_nightly.get_node("DraftButtons/Undo").hide()
	if not resource_plan:
		_nightly.get_node("Allowance").text = "Allowance: 1 minor change"
		_inventory_buttons[&"doll"].tooltip_text = "%s’s dossier documents a fear of porcelain dolls." % participant_name
		var status := "No minor change available."
		if can_place_doll:
			status = "Drag to open floor or a tabletop. A green preview marks a valid drop."
		elif not participant_name.is_empty():
			status = "The doll is already staged."
		show_portable_proposal("", status)
	_sync_dock()


func selected_nightly_doll() -> int:
	var selection: OptionButton = $Inventory/DollControls/Selection
	return maxi(0, selection.get_selected_id())


func show_nightly_plan(snapshot: Dictionary, stock: Dictionary, installed: Dictionary[int, String],
		descriptions: PackedStringArray, feedback: String) -> void:
	var selection: OptionButton = $Inventory/DollControls/Selection
	var selected := selected_nightly_doll()
	selection.clear()
	selection.add_item("Doll from kit", 0)
	selection.select(0)
	for id: int in installed:
		selection.add_item(installed[id], id)
		if id == selected:
			selection.select(selection.item_count - 1)
	$Inventory/DollControls.visible = not installed.is_empty()
	$Inventory/DollControls/Recover.disabled = selected_nightly_doll() == 0
	var spent := 0
	for unit: Dictionary in snapshot.units.values():
		spent += int(unit.capability == &"bulb" and unit.state == Ledger.State.SPENT and unit.cell != null)
	var bulb: Button = _inventory_buttons[&"bulb"]
	bulb.text = "☼  Reset prepared bulb"
	bulb.tooltip_text = "Drag a spare onto a spent prepared fixture (%d actions)." \
			% Catalogue.DEFINITIONS.bulb.nightly[Catalogue.Operation.RESET]
	bulb.disabled = spent == 0 or not snapshot.units.values().any(func(unit: Dictionary) -> bool:
		return unit.capability == &"bulb" and unit.state == Ledger.State.KIT)
	var doll: Button = _inventory_buttons[&"doll"]
	doll.tooltip_text = "%s\nPlace: %d action · Move: %d actions" % [
		ITEM_DETAILS.doll, Catalogue.DEFINITIONS.doll.nightly[Catalogue.Operation.PLACE],
		Catalogue.DEFINITIONS.doll.nightly[Catalogue.Operation.RELOCATE]]
	_night_doll_stock = snapshot.units.values().any(func(unit: Dictionary) -> bool:
		return unit.capability == &"doll" and unit.state in [Ledger.State.KIT, Ledger.State.RECOVERED])
	doll.disabled = selected_nightly_doll() == 0 and not _night_doll_stock
	$Inventory/Items/doll/Count.text = "%d available in kit" % stock.doll
	$Inventory/Items/bulb/Count.text = "Kit spares: %d · Spent fixtures: %d" % [stock.bulb, spent]
	$Inventory/Details.text = "Drag to place or reset. Select a placed doll to move or recover."
	_nightly.get_node("Allowance").text = "%d / %d actions remaining" % [
		snapshot.nightly_allowance - snapshot.draft_effort, snapshot.nightly_allowance]
	var status := "\n".join(descriptions) if not descriptions.is_empty() else "No changes drafted."
	_nightly.get_node("Status").text = status if feedback.is_empty() else status + "\n" + feedback
	_nightly.get_node("DraftButtons/Undo").visible = not descriptions.is_empty()
	_nightly.get_node("DraftButtons/Cancel").visible = not descriptions.is_empty()
	_nightly.get_node("DraftButtons/Cancel").text = "Clear draft"
	_nightly.get_node("Resume").text = "Commit and resume" if not descriptions.is_empty() else "Resume without changes"
	_position_nightly_panel()


func _position_nightly_panel() -> void:
	$NightlyPreparation.offset_top = maxf(255, $Inventory.offset_top + $Inventory.size.y + 8)


func show_portable_proposal(room: String, feedback: String) -> void:
	var pending := not room.is_empty()
	_nightly.get_node("DraftButtons/Cancel").visible = pending
	_nightly.get_node("Status").text = ("Proposed: %s (1 change). Drag again to move it. " % room if pending else "") + feedback
	_nightly.get_node("Resume").text = "Stage doll and resume" if pending else "Resume without a change"


func _confirm_nightly_preparation() -> void:
	if _resources_enabled:
		nightly_preparation_confirmed.emit(&"commit")
	else:
		nightly_preparation_confirmed.emit(&"doll" if _nightly.get_node("DraftButtons/Cancel").visible else &"skip")


func start_nightly_window(effort: int, allowance: int) -> void:
	$Heading/Subtitle.text = "NIGHTLY WINDOW  /  %d OF %d ACTIONS USED" % [effort, allowance]


func finish_nightly_window() -> void:
	$Heading/Subtitle.text = "LIVE CAMERAS"


func _toggle_round_history(open: bool) -> void:
	$RoundCheckpoint/Center/Card/Content/Records.visible = open
	if open:
		history_opened.emit()


func hide_round_end() -> void:
	_mode = &"live"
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
	_sync_dock()
	_pause.grab_focus()


func show_aftermath() -> void:
	$AbandonConfirmation.hide()
	$TimeControls/Abandon.hide()
	$TimeControls/Results.show()
	$Heading/Subtitle.text = "HAUNTING ESTABLISHED"
	$Heading/Subtitle.add_theme_color_override("font_color", AFTERMATH_COLOR)
	$Footer/Hint.text = NAVIGATION_HINT


func show_results(victory: bool, scenario_seed: int) -> void:
	_mode = &"results"
	close_drawers()
	$DossierPanel.hide()
	$AbandonConfirmation.hide()
	$TimeControls.hide()
	$Floor.hide()
	$Overview.hide()
	_show_navigation(false)
	$Footer.hide()
	$Caption.hide()
	$Heading/Subtitle.text = "SKIRMISH RESULTS"
	_sync_dock()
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


func show_target(room_name: String, devices: String, recent: String, has_dossier := false) -> void:
	$Interventions/Heading.text = room_name if not room_name.is_empty() else "SELECT A ROOM OR PARTICIPANT"
	$Interventions/Devices.text = devices
	$Interventions/Devices.visible = not devices.is_empty()
	$Interventions/Recent.visible = not recent.is_empty()
	if $Interventions/Recent.text != recent:
		$Interventions/Recent.text = recent
	$Interventions/Dossier.visible = has_dossier


func reveal_context() -> void:
	_dock_open = true
	close_drawers()
	hide_dossier()


func hide_target() -> void:
	show_target("", "", "")


func show_dossier(card: Dictionary) -> void:
	close_drawers()
	_dock_open = true
	_card.get_node("Portrait").texture = card.portrait
	_card.get_node("Name").text = card.name
	_card.get_node("Biography").text = "Age: %d  ·  Sex: %s\nOccupation: %s\n\n%s" % [
		card.age, card.sex, card.occupation, card.background,
	]
	var hook: Label = _card.get_node("KnownHook")
	hook.visible = card.has("known_hook")
	hook.text = "Documented hook: " + card.known_hook if hook.visible else ""
	$DossierPanel.show()
	_sync_dock()
	_card.get_node("Close").grab_focus()


func hide_dossier() -> void:
	$DossierPanel.hide()
	_sync_dock()


func close_drawers() -> void:
	$TimeControls/History.button_pressed = false
	$TimeControls/Orders.button_pressed = false


func _toggle_history(open: bool) -> void:
	if open:
		$TimeControls/Orders.button_pressed = false
		$DossierPanel.hide()
		_dock_open = true
	$HistoryPanel.visible = open
	_sync_dock()
	if open:
		history_opened.emit()


func _toggle_orders(open: bool) -> void:
	if open:
		$TimeControls/History.button_pressed = false
		$DossierPanel.hide()
		_dock_open = true
	$OrdersPanel.visible = open
	_sync_dock()


func history_visible() -> bool:
	return $HistoryPanel.visible


func show_history(records: Array[Dictionary], calendar_label: Callable) -> void:
	var blocks: Array[String] = []
	for record: Dictionary in records:
		var lines: Array[String] = []
		for line: Dictionary in record.lines:
			lines.append("%s · Room mic\n%s" % [calendar_label.call(line.tick), speech_text(line)])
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
			text = speech_text(event) if kind == &"speech" else SOUND_TEXT[kind]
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


func speech_text(line: Dictionary) -> String:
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
	var entries: PackedStringArray = []
	for order: String in orders.values():
		entries.append(order)
	$OrdersPanel/List/Summary.text = "\n".join(entries) if not entries.is_empty() else "No pending orders"
	$TimeControls/Orders.text = "Orders (%d)" % orders.size()
	_update_cancel()


func _cancel_order() -> void:
	if not _cancel.disabled:
		order_cancelled.emit(_pending.get_selected_id())


func _update_cancel() -> void:
	_cancel.disabled = not _pause.button_pressed or _pending.disabled


func _set_paused(paused: bool) -> void:
	_pause.text = "Resume" if paused else "Pause"
	_update_cancel()
	pause_changed.emit(paused)
