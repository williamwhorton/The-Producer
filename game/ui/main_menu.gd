extends CenterContainer

const HouseHUD = preload("res://ui/house_hud.gd")

@onready var _menu: VBoxContainer = $Card/Menu
@onready var _settings: VBoxContainer = $Card/Settings


func _ready() -> void:
	_menu.get_node("Title").text = ProjectSettings.get_setting("application/config/name")
	_menu.get_node("NewGame").pressed.connect(_start_game)
	_menu.get_node("OpenSettings").pressed.connect(_show_settings)
	_menu.get_node("Exit").pressed.connect(get_tree().quit)
	_settings.get_node("Mute").toggled.connect(func(enabled: bool) -> void:
		HouseHUD.mute_effect_audio = enabled)
	_settings.get_node("ReduceFlashes").toggled.connect(func(enabled: bool) -> void:
		HouseHUD.reduce_flashes = enabled)
	_settings.get_node("Back").pressed.connect(_close_settings)
	_menu.get_node("NewGame").grab_focus()


func _start_game() -> void:
	var error := get_tree().change_scene_to_file("res://main.tscn")
	if error != OK:
		push_error("Cannot start skirmish: " + error_string(error))


func _show_settings() -> void:
	_settings.get_node("Mute").set_pressed_no_signal(HouseHUD.mute_effect_audio)
	_settings.get_node("ReduceFlashes").set_pressed_no_signal(HouseHUD.reduce_flashes)
	_menu.hide()
	_settings.show()
	_settings.get_node("Mute").grab_focus()


func _close_settings() -> void:
	_settings.hide()
	_menu.show()
	_menu.get_node("OpenSettings").grab_focus()
