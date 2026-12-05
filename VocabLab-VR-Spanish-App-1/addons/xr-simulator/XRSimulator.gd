extends Node

enum ControllerSelectionMode {Hold, Toggle}

@export var enabled: bool
@export var controller_selection_mode: ControllerSelectionMode = ControllerSelectionMode.Toggle
@export var device_x_sensitivity: float = 1
@export var device_y_sensitivity: float = 1
@export var scroll_sensitivity: float = 1
@export var is_camera_height_limited: bool = true
@export var min_camera_height: float = 0.5
@export var max_camera_height: float = 2.0

var camera: XRCamera3D
var left_controller: XRController3D
var right_controller: XRController3D
var left_tracker: XRControllerTracker
var right_tracker: XRControllerTracker

var toggle_left_controller = false
var toggle_right_controller = false
var toggle_shift = false
var _left_press_time_ms: int = 0
var _right_press_time_ms: int = 0
var _left_dragged: bool = false
var _right_dragged: bool = false
var _status_label: Label

var key_map = {
	KEY_1: "by_button",
	KEY_2: "ax_button",
	KEY_3: "by_touch",
	KEY_4: "ax_touch",
	KEY_5: "trigger_touch",
	KEY_6: "grip_touch",
	KEY_7: "secondary_click",
	KEY_8: "secondary_touch",
	KEY_9: "",
	KEY_0: "",
	KEY_MINUS: "primary_click",
	KEY_EQUAL: "primary_touch",
	KEY_BACKSPACE: "",
	KEY_ENTER: "menu_button"
}

@onready var viewport: Viewport = get_viewport()

func _is_xr_running() -> bool:
	var primary := XRServer.primary_interface
	return primary != null and primary.is_initialized()

func _sync_tracker_pose(controller: XRController3D):
	if not is_instance_valid(controller):
		return
	var tracker := left_tracker if controller.tracker == "left_hand" else right_tracker
	if tracker:
		tracker.set_pose(controller.pose, controller.transform, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)

func _on_node_added(node: Node):
	if _is_xr_running():
		return
	if node is XRCamera3D:
		camera = node
		camera.rotate_y(deg_to_rad(1.0))
	elif node is XRController3D:
		if node.tracker == "left_hand":
			if node.position.y <= 1.1 and node.position.y > 0.1:
				node.position = Vector3(-0.25, 1.45, -0.5)
			else:
				node.position.x += -0.1
			left_controller = node
			_sync_tracker_pose(left_controller)
			XRServer.add_tracker(left_tracker)
		elif node.tracker == "right_hand":
			if node.position.y <= 1.1 and node.position.y > 0.1:
				node.position = Vector3(0.25, 1.45, -0.5)
			else:
				node.position.x += 0.1
			right_controller = node
			_sync_tracker_pose(right_controller)
			XRServer.add_tracker(right_tracker)

func _search_first_xr_nodes(node: Node):
	for child in node.get_children():
		_search_first_xr_nodes(child)
		_on_node_added(child)

func _ready():
	if not enabled or not OS.has_feature("editor"):
		enabled = false
		return
	
	var left_hand = XRServer.get_tracker("left_hand")
	if left_hand == null:
		left_tracker = XRControllerTracker.new()
		left_tracker.type = XRServer.TRACKER_CONTROLLER
		left_tracker.hand = XRPositionalTracker.TRACKER_HAND_LEFT
		left_tracker.name = "left_hand"
	else:
		left_tracker = left_hand
	
	var right_hand = XRServer.get_tracker("right_hand")
	if right_hand == null:
		right_tracker = XRControllerTracker.new()
		right_tracker.type = XRServer.TRACKER_CONTROLLER
		right_tracker.hand = XRPositionalTracker.TRACKER_HAND_RIGHT
		right_tracker.name = "right_hand"
	else:
		right_tracker = right_hand
	
	get_tree().node_added.connect(_on_node_added)
	if not _is_xr_running():
		_search_first_xr_nodes(get_tree().root)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_setup_status_hud()

func _setup_status_hud():
	var canvas := CanvasLayer.new()
	canvas.layer = 100
	_status_label = Label.new()
	_status_label.position = Vector2(12, 12)
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	_status_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_status_label.add_theme_constant_override("outline_size", 3)
	canvas.add_child(_status_label)
	add_child(canvas)
	_update_status_hud()

func _update_status_hud():
	if not is_instance_valid(_status_label):
		return
	if _is_xr_running() or not enabled:
		_status_label.visible = false
		return
	_status_label.visible = true
	var mode_str := "Camera Look"
	if Input.is_physical_key_pressed(KEY_Q) or toggle_left_controller:
		mode_str = "LEFT Hand (Q)"
	elif Input.is_physical_key_pressed(KEY_E) or toggle_right_controller:
		mode_str = "RIGHT Hand (E)"
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_status_label.text = "XRSimulator [Click window to capture mouse] | Active: %s" % mode_str
	else:
		_status_label.text = "XRSimulator | Active: %s | [Q/E] Select Hand | [Shift] Rotate | [Scroll] Depth | [LMB] Trigger | [RMB] Grip | [WASD] Move | [ESC] Release Mouse" % mode_str

func _process(_delta):
	if not enabled or not OS.has_feature("editor") or _is_xr_running():
		if is_instance_valid(_status_label):
			_status_label.visible = false
		return
	if not left_tracker or not right_tracker or not is_instance_valid(camera):
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		simulate_joysticks()
	_update_status_hud()

func _input(event):
	if not enabled or not OS.has_feature("editor") or _is_xr_running():
		return
	if not left_tracker or not right_tracker or not is_instance_valid(camera):
		return
	if not is_instance_valid(left_controller) or not is_instance_valid(right_controller):
		return
	if Input.is_key_pressed(KEY_ESCAPE):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and event is InputEventMouseButton:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	
	simulate_joysticks()
	var is_any_controller_selected = false
	if event is InputEventMouseMotion:
		if Input.is_physical_key_pressed(KEY_Q) or toggle_left_controller:
			is_any_controller_selected = true
			_left_dragged = true
			if Input.is_key_pressed(KEY_SHIFT):
				rotate_device(event, left_controller)
			else:
				move_controller(event, left_controller)
		if Input.is_physical_key_pressed(KEY_E) or toggle_right_controller:
			is_any_controller_selected = true
			_right_dragged = true
			if Input.is_key_pressed(KEY_SHIFT):
				rotate_device(event, right_controller)
			else:
				move_controller(event, right_controller)
		if not is_any_controller_selected:
			rotate_device(event, camera)
	elif event is InputEventMouseButton:
		if Input.is_physical_key_pressed(KEY_Q) or toggle_left_controller:
			is_any_controller_selected = true
			if not Input.is_key_pressed(KEY_SHIFT):
				attract_controller(event, left_controller)
			else:
				rotate_z_axis(event, left_controller)
			simulate_trigger(event, left_controller)
			simulate_grip(event, left_controller)
		if Input.is_physical_key_pressed(KEY_E) or toggle_right_controller:
			is_any_controller_selected = true
			if not Input.is_key_pressed(KEY_SHIFT):
				attract_controller(event, right_controller)
			else:
				rotate_z_axis(event, right_controller)
			simulate_trigger(event, right_controller)
			simulate_grip(event, right_controller)
		if not is_any_controller_selected:
			camera_height(event)
			simulate_trigger(event, right_controller)
			simulate_grip(event, right_controller)
	elif event is InputEventKey:
		if controller_selection_mode == ControllerSelectionMode.Toggle and not event.is_echo():
			if event.physical_keycode == KEY_Q:
				if event.pressed:
					if toggle_left_controller:
						toggle_left_controller = false
					else:
						toggle_left_controller = true
						toggle_right_controller = false
						_left_press_time_ms = Time.get_ticks_msec()
						_left_dragged = false
				else:
					if _left_dragged and (Time.get_ticks_msec() - _left_press_time_ms) > 250:
						toggle_left_controller = false
			elif event.physical_keycode == KEY_E:
				if event.pressed:
					if toggle_right_controller:
						toggle_right_controller = false
					else:
						toggle_right_controller = true
						toggle_left_controller = false
						_right_press_time_ms = Time.get_ticks_msec()
						_right_dragged = false
				else:
					if _right_dragged and (Time.get_ticks_msec() - _right_press_time_ms) > 250:
						toggle_right_controller = false
			
		if Input.is_physical_key_pressed(KEY_Q) or toggle_left_controller:
			simulate_buttons(event, left_controller)
		if Input.is_physical_key_pressed(KEY_E) or toggle_right_controller:
			simulate_buttons(event, right_controller)
			
func camera_height(event: InputEventMouseButton):
	var direction = -1
	
	if not event.pressed:
		return
	
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		direction = 1
	elif event.button_index != MOUSE_BUTTON_WHEEL_DOWN:
		return
	
	var pos = camera.transform.origin
	var camera_y = pos.y + (scroll_sensitivity * direction)/20
	if (camera_y >= max_camera_height or camera_y <= min_camera_height) and is_camera_height_limited:
		camera_y = pos.y
	camera.transform.origin = Vector3(pos.x, camera_y , pos.z)

func simulate_joysticks():
	var vec_left = vector_key_mapping(KEY_D, KEY_A, KEY_W, KEY_S)
	left_tracker.set_input("primary", vec_left)

	var vec_right = vector_key_mapping(KEY_RIGHT, KEY_LEFT, KEY_UP, KEY_DOWN)
	
	right_tracker.set_input("primary", vec_right)

func simulate_trigger(event: InputEventMouseButton, controller: XRController3D):
	if event.button_index == MOUSE_BUTTON_LEFT:
		if controller.tracker == "left_hand":
			left_tracker.set_input("trigger", float(event.pressed))
			left_tracker.set_input("trigger_click", event.pressed)
		else:
			right_tracker.set_input("trigger", float(event.pressed))
			right_tracker.set_input("trigger_click", event.pressed)

func simulate_grip(event: InputEventMouseButton, controller: XRController3D):
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if controller.tracker == "left_hand":
			left_tracker.set_input("grip", float(event.pressed))
			left_tracker.set_input("grip_click", event.pressed)
		else:
			right_tracker.set_input("grip", float(event.pressed))
			right_tracker.set_input("grip_click", event.pressed)

func simulate_buttons(event: InputEventKey, controller: XRController3D):
	if key_map.has(event.keycode):
		var button = key_map[event.keycode]
		if controller.tracker == "left_hand":
			left_tracker.set_input(button, event.pressed)
		else:
			right_tracker.set_input(button, event.pressed)

func move_controller(event: InputEventMouseMotion, controller: XRController3D):
	if not is_instance_valid(camera):
		return
	var movement = Vector3()
	movement += camera.global_transform.basis.x * event.relative.x * device_x_sensitivity * 0.002
	movement += camera.global_transform.basis.y * event.relative.y * -device_y_sensitivity * 0.002
	controller.global_translate(movement)
	_sync_tracker_pose(controller)
	
func attract_controller(event: InputEventMouseButton, controller: XRController3D):
	if not is_instance_valid(camera):
		return
	var direction: int = -1
	
	if not event.pressed:
		return
	
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		direction = 1
	elif event.button_index != MOUSE_BUTTON_WHEEL_DOWN:
		return
	
	var cam_forward: Vector3 = -camera.global_transform.basis.z.normalized()
	var step: Vector3 = cam_forward * (scroll_sensitivity * 0.08 * float(direction))
	var next_pos: Vector3 = controller.global_transform.origin + step
	var next_dist: float = next_pos.distance_to(camera.global_transform.origin)
	var depth_along_cam: float = (next_pos - camera.global_transform.origin).dot(cam_forward)
	if (direction > 0 and next_dist <= 2.5) or (direction < 0 and depth_along_cam >= 0.15):
		controller.global_translate(step)
		_sync_tracker_pose(controller)

func rotate_z_axis(event: InputEventMouseButton, controller: XRController3D):
	var direction = -1
	
	if not event.pressed:
		return
	
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		direction = 1
	elif event.button_index != MOUSE_BUTTON_WHEEL_DOWN:
		return
	controller.rotate_object_local(Vector3.BACK, scroll_sensitivity * direction * 0.1)
	_sync_tracker_pose(controller)

func rotate_device(event: InputEventMouseMotion, device: Node3D):
	var motion = event.relative
	var sens_scale: float = 0.003 if device is XRController3D else 0.001
	device.rotate_y(motion.x * -device_x_sensitivity * sens_scale)
	device.rotate_object_local(Vector3.RIGHT, motion.y * -device_y_sensitivity * sens_scale)
	if device is XRController3D:
		_sync_tracker_pose(device)
	
func vector_key_mapping(key_positive_x: int, key_negative_x: int, key_positive_y: int, key_negative_y: int):
	var x = 0
	var y = 0
	if Input.is_physical_key_pressed (key_positive_y):
		y = 1
	elif Input.is_physical_key_pressed (key_negative_y):
		y = -1
	
	if Input.is_physical_key_pressed (key_positive_x):
		x = 1
	elif Input.is_physical_key_pressed (key_negative_x):
		x = -1
	
	var vec = Vector2(x, y)
	
	if vec:
		vec = vec.normalized()
	
	return vec
