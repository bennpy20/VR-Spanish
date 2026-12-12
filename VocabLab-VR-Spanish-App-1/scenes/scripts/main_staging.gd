@tool
class_name MainStaging
extends XRToolsStaging


## VocabLab VR staging
##
## Extends the XR Tools [XRToolsStaging] so the player is first shown a VR
## start menu (a 2D control scene rendered by an [XRToolsViewport2DIn3D] screen)
## instead of jumping straight into the main scene.
##
## The player aims a controller laser at the menu and presses the trigger to
## change the Fidelity / Usability options, then presses Start. The selected
## fidelity scene is loaded with the selection passed through as user data.
##
## Unlike the stock staging script, this override does NOT auto-load
## [member main_scene] on ready, and returning to the main menu shows this menu
## again instead of reloading a main scene. Note that [member prompt_for_continue]
## should stay off, otherwise the (unreachable) "hold trigger to continue"
## prompt of the loading screen would block the transition.


## Scene loaded when the player picks "High Fidelity" in the start menu
@export_file("*.tscn") var high_fidelity_scene: String

## Scene loaded when the player picks "Low Fidelity" in the start menu
@export_file("*.tscn") var low_fidelity_scene: String


## Distance in front of the player to place the start menu (metres)
const MENU_DISTANCE: float = 1.3


## Name of the viewport-2D-in-3D screen holding the start menu
const MENU_SCREEN_NAME: String = "Viewport2Din3D"


## Name of the loading screen node
const LOADING_SCREEN_NAME: String = "LoadingScreen"


## Name of the XR Tools start-XR node
const START_XR_NAME: String = "StartXR"


## The start menu screen and the menu control itself
var menu_screen: XRToolsViewport2DIn3D
var menu: VRStartMenu

## The two function pointers (under the hand controllers) used to click the menu
var _left_pointer: XRToolsFunctionPointer
var _right_pointer: XRToolsFunctionPointer

## Whether each pointer is currently held down by the analog-threshold path
var _left_trigger_latched: bool = false
var _right_trigger_latched: bool = false

## Analog trigger value the XR runtime must report before a click counts
const TRIGGER_CLICK_THRESHOLD: float = 0.5

## The analog trigger input this project binds in its OpenXR action map.
## The OpenXR action name "trigger_click" is a Bool action; some runtimes
## never apply a threshold to it, so it never fires - the analog "trigger"
## value is what actually moves. See _process_trigger().
const TRIGGER_ANALOG_NAME: StringName = &"trigger"

## The Bool action the function pointers listen for
const TRIGGER_CLICK_ACTION: StringName = &"trigger_click"

## Fallback InputMap actions (joypad motion): used when a runtime does not
## deliver the OpenXR action at all. Polled every frame while the menu is up.
const LEFT_TRIGGER_INPUT_ACTION: StringName = &"left_trigger"
const RIGHT_TRIGGER_INPUT_ACTION: StringName = &"right_trigger"

## Show live trigger values on the menu (a debug readout). Set to false for
## release. It stays on by default during development so a headset whose
## action map does not deliver trigger input can be diagnosed in-headset.
const DEBUG_TRIGGER_FEEDBACK: bool = true

## Candidate analog trigger action names, polled in order. Runtimes bind the
## physical trigger to different names depending on the interaction profile
## (e.g. "select" on the simple-controller profile used by hand tracking).
const TRIGGER_ANALOG_NAMES: Array[StringName] = [&"trigger", &"select", &"trigger_value"]

func _ready() -> void:
	# Do not initialise if in the editor
	if Engine.is_editor_hint():
		return

	# XRToolsStaging declares xr_origin and xr_camera as @onready properties.
	# As this script overrides _ready() - so the main scene is not loaded
	# immediately - they have to be initialised here instead of by super().
	xr_origin = XRHelpers.get_xr_origin(self)
	xr_camera = XRHelpers.get_xr_camera(self)

	# Let the loading screen follow the player camera (as the stock staging does)
	var loading_screen: Node3D = get_node_or_null(LOADING_SCREEN_NAME) as Node3D
	if loading_screen and xr_camera and loading_screen.has_method("set_camera"):
		loading_screen.call("set_camera", xr_camera)

	print("=== STAGING READY ===")
	print("XR Origin: ", xr_origin)
	print("XR Camera: ", xr_camera)

	setup_start_menu()

	# XR poses are only valid once the session is running, so place the menu in
	# front of the player when XR reports it started, plus a delayed fallback for
	# when XR never starts (for example when running without a headset).
	var start_xr: XRToolsStartXR = get_node_or_null(START_XR_NAME) as XRToolsStartXR
	if start_xr and not start_xr.xr_started.is_connected(_on_xr_started):
		start_xr.xr_started.connect(_on_xr_started)

	place_menu_in_front_of_player()
	_place_menu_after_delay()


# --------------------------------------------------
# START MENU
# --------------------------------------------------

## Grab the start menu out of the viewport-2D-in-3D screen and connect it up.
func setup_start_menu() -> void:
	# The menu replaces the loading screen while the player makes a choice
	var loading_screen: Node3D = get_node_or_null(LOADING_SCREEN_NAME) as Node3D
	if loading_screen:
		loading_screen.visible = false
		loading_screen.set("follow_camera", false)

	menu_screen = get_node_or_null(MENU_SCREEN_NAME) as XRToolsViewport2DIn3D
	if not menu_screen:
		push_error("Staging has no %s node - loading the high fidelity scene" % MENU_SCREEN_NAME)
		load_scene(high_fidelity_scene)
		return

	menu = menu_screen.get_scene_instance() as VRStartMenu
	if not menu:
		push_error("Staging %s has no start menu scene - loading the high fidelity scene"
				% MENU_SCREEN_NAME)
		menu_screen.visible = false
		load_scene(high_fidelity_scene)
		return

	if not menu.start_requested.is_connected(_on_start_requested):
		menu.start_requested.connect(_on_start_requested)

	# Find the laser pointers under the hand controllers. They turn physical
	# trigger presses into clicks on the menu screen, so the menu must not be
	# shown with dead pointers.
	_find_pointers()

	if DEBUG_TRIGGER_FEEDBACK and menu.debug_label:
		menu.debug_label.visible = true

	print("Start menu: ", menu)
	show_start_menu(true)


## Locate (and enable) the laser pointers under the hand controllers
func _find_pointers() -> void:
	var left_controller: XRController3D = get_node_or_null("XROrigin3D/LeftHandController") as XRController3D
	var right_controller: XRController3D = get_node_or_null("XROrigin3D/RightHandController") as XRController3D
	_left_pointer = left_controller.get_node_or_null("FunctionPointer") as XRToolsFunctionPointer if left_controller else null
	_right_pointer = right_controller.get_node_or_null("FunctionPointer") as XRToolsFunctionPointer if right_controller else null

	if _left_pointer:
		_left_pointer.enabled = true
	if _right_pointer:
		_right_pointer.enabled = true
	if not _left_pointer and not _right_pointer:
		push_warning("Staging has no FunctionPointer under either hand controller - "
				+ "the start menu cannot be clicked in VR")


# While the start menu is up, keep the laser pointers responsive to the trigger.
#
# The function pointers are driven by XRController3D.button_pressed("trigger_click"),
# which is a *boolean* OpenXR action. On several runtimes an analog trigger bound
# to a boolean action never crosses a threshold, so the signal never fires and
# pressing the trigger does nothing (this was the reported bug). XR Tools itself
# recommends thresholding the analog value instead.
#
# So every frame, while the menu is visible, we poll the analog "trigger" value
# (and, as a fallback, the project's joypad left_trigger/right_trigger InputMap
# actions) and drive the pointer's own press/release handlers directly once the
# value crosses the threshold. The controller's native signal path keeps working
# untouched on runtimes where it does fire.
#
# Note: this is _process(), not _physics_process() - the pointer raycast is
# refreshed in _process(), so the press must go through the same frame.
func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or not menu_screen or not menu_screen.visible:
		return

	_left_trigger_latched = _process_trigger(_left_pointer, LEFT_TRIGGER_INPUT_ACTION, _left_trigger_latched, true)
	_right_trigger_latched = _process_trigger(_right_pointer, RIGHT_TRIGGER_INPUT_ACTION, _right_trigger_latched, false)

	if DEBUG_TRIGGER_FEEDBACK and menu:
		menu.set_debug_text(_trigger_debug_line())


# One-line readout of both controllers' trigger state, for the on-menu debug label
func _trigger_debug_line() -> String:
	var left_controller: XRController3D = get_node_or_null("XROrigin3D/LeftHandController") as XRController3D
	var right_controller: XRController3D = get_node_or_null("XROrigin3D/RightHandController") as XRController3D
	return "L trigger=%s click=%s | R trigger=%s click=%s" % [
		_float_text(left_controller, TRIGGER_ANALOG_NAME),
		_bool_text(left_controller, TRIGGER_CLICK_ACTION),
		_float_text(right_controller, TRIGGER_ANALOG_NAME),
		_bool_text(right_controller, TRIGGER_CLICK_ACTION),
	]


func _float_text(p_controller: XRController3D, p_name: StringName) -> String:
	if not p_controller:
		return "-"
	var value: float = p_controller.get_float(p_name)
	return "%.2f" % value


func _bool_text(p_controller: XRController3D, p_name: StringName) -> String:
	if not p_controller:
		return "-"
	return "Y" if p_controller.is_button_pressed(p_name) else "n"


# Latch one pointer's press state from the trigger value; returns the new latch state
#
# Note the guard on the pointer's own held target: on a healthy runtime the
# controller's button_pressed("trigger_click") signal already pressed the
# pointer natively, so this poll must adopt that state instead of pressing
# again - otherwise one physical press produces two press events and Start
# would load a scene twice for a single click.
func _process_trigger(
		p_pointer: XRToolsFunctionPointer,
		p_input_action: StringName,
		p_latched: bool,
		p_is_left: bool) -> bool:
	if not p_pointer or not p_pointer.enabled:
		return false

	# The pointer is driven by its parent controller's input
	var controller: XRController3D = p_pointer.get_parent() as XRController3D
	if not controller:
		return false

	# Did the native signal path already press this pointer?
	var held_by_signal: bool = p_pointer.target != null

	var pressed_now: bool = controller.is_button_pressed(TRIGGER_CLICK_ACTION)
	if not pressed_now:
		# Analog trigger value (thresholded here, per XR Tools' recommendation).
		# Poll every candidate name: runtimes bind the physical trigger to
		# different actions depending on the interaction profile.
		for analog_name: StringName in TRIGGER_ANALOG_NAMES:
			var analog: float = controller.get_float(analog_name)
			if analog >= TRIGGER_CLICK_THRESHOLD:
				pressed_now = true
				break

	if not pressed_now and InputMap.has_action(p_input_action):
		# Fallback: joypad trigger from the InputMap (gamepad / desktop)
		pressed_now = Input.is_action_pressed(p_input_action)

	if pressed_now and not p_latched and not held_by_signal:
		p_pointer._button_pressed()
	elif not pressed_now and p_latched and held_by_signal:
		p_pointer._button_released()

	# The pointer counts as held if either path says so
	return pressed_now or held_by_signal


## Show or hide the start menu (and the loading screen)
func show_start_menu(p_show: bool) -> void:
	if menu_screen:
		menu_screen.visible = p_show

	if p_show and menu:
		menu.reset_start_button()

	# Release any latched trigger presses so a held trigger carried over from
	# the menu does not immediately re-press on return
	for pointer: XRToolsFunctionPointer in [_left_pointer, _right_pointer]:
		if pointer and pointer.target:
			pointer._button_released()
	_left_trigger_latched = false
	_right_trigger_latched = false
	if menu_screen and menu_screen.visible:
		_find_pointers()

	var loading_screen: Node3D = get_node_or_null(LOADING_SCREEN_NAME) as Node3D
	if loading_screen and p_show:
		loading_screen.visible = false
		loading_screen.set("follow_camera", false)


## Place the menu in front of the player at their eye height, facing them
func place_menu_in_front_of_player() -> void:
	if not is_inside_tree() or not menu_screen or not xr_camera:
		return

	# Use the player's horizontal view direction so the menu always ends up
	# straight in front of them, wherever their play space is
	var camera_transform: Transform3D = xr_camera.global_transform
	var forward: Vector3 = -camera_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = Vector3.FORWARD # (0, 0, -1)
	forward = forward.normalized()

	# The screen quad faces +Z, so looking along the players forward direction
	# turns the menu back towards the player
	menu_screen.global_transform = Transform3D(
			Basis.looking_at(forward, Vector3.UP),
			camera_transform.origin + forward * MENU_DISTANCE)


# Place the menu again shortly after startup
func _place_menu_after_delay() -> void:
	await get_tree().create_timer(0.75).timeout
	if not is_inside_tree():
		return
	place_menu_in_front_of_player()


# XR reports the session started
func _on_xr_started() -> void:
	place_menu_in_front_of_player()


# Whether a scene load has already been requested from the menu.
# Guards against a doubled click (or any other double emission) loading twice.
var _load_requested: bool = false


# Start button handler
func _on_start_requested(p_fidelity: int, p_usability: int) -> void:
	if _load_requested:
		return
	_load_requested = true

	var scene_path: String = high_fidelity_scene if p_fidelity == 0 else low_fidelity_scene

	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		push_error("Staging selected scene '%s' does not exist" % scene_path)
		return

	# Second selection is passed through to the scene as user data
	var config: Dictionary = {
		"fidelity": "High" if p_fidelity == 0 else "Low",
		"usability": "High" if p_usability == 0 else "Low",
		"is_high_usability": p_usability == 0,
	}

	print("Staging loading: ", scene_path, " with ", config)

	show_start_menu(false)
	load_scene(scene_path, config)


# --------------------------------------------------
# RETURN TO MAIN MENU
# --------------------------------------------------

func _on_exit_to_main_menu() -> void:
	# Unload the current scene and show the start menu again
	if current_scene:
		current_scene.scene_pre_exiting(null)
		_remove_signals(current_scene)

		$Scene.remove_child(current_scene)
		current_scene.queue_free()
		current_scene = null

	current_scene_path = ""
	_load_requested = false

	show_start_menu(true)
	place_menu_in_front_of_player()


# --------------------------------------------------
# CONFIGURATION WARNINGS
# --------------------------------------------------

func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()

	var test_origin: XROrigin3D = XRHelpers.get_xr_origin(self)
	if not test_origin:
		warnings.append("No XROrigin3D node found, please add one")

	var test_camera: XRCamera3D = XRHelpers.get_xr_camera(self)
	if not test_camera:
		warnings.append("No XRCamera3D node found, please add one to your XROrigin3D node")

	if low_fidelity_scene.is_empty():
		warnings.append("Low Fidelity scene not selected")

	if high_fidelity_scene.is_empty():
		warnings.append("High Fidelity scene not selected")

	if not get_node_or_null(MENU_SCREEN_NAME):
		warnings.append("No %s node found, the start menu will not be shown" % MENU_SCREEN_NAME)

	return warnings
