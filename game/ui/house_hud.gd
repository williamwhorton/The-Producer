extends CanvasLayer

signal pause_changed(paused: bool)
signal speed_changed(index: int)
signal action_confirmed(action: StringName)
signal order_cancelled(ticket: int)

@onready var _room: Label = $Footer/Room
@onready var _pause: Button = $TimeControls/Pause
@onready var _action: OptionButton = $Interventions/Action
@onready var _confirm: Button = $Interventions/Confirm
@onready var _pending: OptionButton = $Interventions/Pending
@onready var _cancel: Button = $Interventions/Cancel


func _ready() -> void:
	_pause.toggled.connect(_set_paused)
	$TimeControls/Speed.item_selected.connect(speed_changed.emit)
	_confirm.pressed.connect(_confirm_action)
	_cancel.pressed.connect(_cancel_order)
	show_pending({})


func show_target(room_name: String, devices: String, actions: Dictionary[StringName, String]) -> void:
	_room.text = "No room selected" if room_name.is_empty() else room_name
	$Interventions/Devices.text = devices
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
