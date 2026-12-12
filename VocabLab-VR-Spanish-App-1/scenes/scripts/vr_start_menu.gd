class_name VRStartMenu
extends Control


## VocabLab VR start menu
##
## This 2D control scene is designed to be rendered inside an XR Tools
## [XRToolsViewport2DIn3D] screen, which maps controller pointer events into
## the [SubViewport] so the player can pick the options with the laser and the
## trigger button.
##
## The options are plain toggle buttons (radio groups) rather than dropdowns,
## because a [PopupMenu] opens an OS window which collapses immediately when
## the game window does not own the OS focus - as is normal in VR.
##
## The menu only reports the players choice - loading the actual scene is the
## job of [MainStaging].


## Emitted when the player presses Start.
##
## [param fidelity_index] is 0 for high fidelity, 1 for low fidelity, and
## [param usability_index] is 0 for high usability, 1 for low usability.
signal start_requested(fidelity_index: int, usability_index: int)


@onready var high_fidelity_button: Button = $Panel/VBox/FidelityRow/HighFidelityButton
@onready var low_fidelity_button: Button = $Panel/VBox/FidelityRow/LowFidelityButton
@onready var high_usability_button: Button = $Panel/VBox/UsabilityRow/HighUsabilityButton
@onready var low_usability_button: Button = $Panel/VBox/UsabilityRow/LowUsabilityButton
@onready var start_button: Button = $Panel/VBox/StartButton

## Whether Start has already been pressed (Start is a one-shot action)
var _start_pressed: bool = false

## Debug readout (hidden by default; see MainStaging.DEBUG_TRIGGER_FEEDBACK)
@onready var debug_label: Label = $Panel/VBox/DebugLabel


func _ready() -> void:
	# Default selection: high fidelity, high usability
	high_fidelity_button.button_pressed = true
	high_usability_button.button_pressed = true

	# Avoid double connections if the scene is refreshed in the editor
	if not start_button.pressed.is_connected(_on_start_button_pressed):
		start_button.pressed.connect(_on_start_button_pressed)


## Re-arm the Start button (e.g. when the menu is shown again)
func reset_start_button() -> void:
	_start_pressed = false
	start_button.disabled = false


## Update the on-screen debug readout (live trigger values, for diagnosing
## why a press does not register on a particular headset/runtime)
func set_debug_text(p_text: String) -> void:
	if debug_label:
		debug_label.text = p_text


## The currently selected fidelity index (0 = high, 1 = low)
func get_fidelity_index() -> int:
	return 0 if high_fidelity_button.button_pressed else 1


## The currently selected usability index (0 = high, 1 = low)
func get_usability_index() -> int:
	return 0 if high_usability_button.button_pressed else 1


## Programmatically select the fidelity option
func select_fidelity(p_index: int) -> void:
	high_fidelity_button.button_pressed = p_index == 0
	low_fidelity_button.button_pressed = p_index == 1


## Programmatically select the usability option
func select_usability(p_index: int) -> void:
	high_usability_button.button_pressed = p_index == 0
	low_usability_button.button_pressed = p_index == 1


# Start button handler
func _on_start_button_pressed() -> void:
	# Start is a one-shot action: a second click while the scene is loading
	# must not emit again
	if _start_pressed:
		return
	_start_pressed = true
	start_button.disabled = true

	start_requested.emit(get_fidelity_index(), get_usability_index())
