extends XROrigin3D

const TELEPORT_TEXTURE := preload("res://addons/godot-xr-tools/images/teleport_target.png")
const FADE_SCENE := preload("res://addons/godot-xr-tools/effects/fade.tscn")
const DOUBLE_CLICK_WINDOW_MS: int = 400
const MAX_FLOOR_SLOPE_DEG: float = 25.0
const FLOOR_COLLISION_MASK: int = 1
const TELEPORT_FADE_OUT_SEC: float = 0.15
const TELEPORT_FADE_IN_SEC: float = 0.2

# Grab the pointer and player nodes directly from your scene tree
@onready var left_hand: XRController3D = get_node_or_null("LeftHand")
@onready var left_pointer = get_node_or_null("LeftHand/FunctionPointer")
@onready var left_pickup = get_node_or_null("LeftHand/FunctionPickup")
@onready var right_hand: XRController3D = get_node_or_null("RightHand")
@onready var right_pointer = get_node_or_null("RightHand/FunctionPointer")
@onready var right_pickup = get_node_or_null("RightHand/FunctionPickup")
@onready var player_body: XRToolsPlayerBody = get_node_or_null("PlayerBody")

var _teleport_ring: MeshInstance3D
var _has_teleport_target: bool = false
var _teleport_target_pos: Vector3 = Vector3.ZERO
var _last_left_trigger_press_ms: int = 0
var _highlighted_pointer_target: Node3D = null
var _teleport_fade_tween: Tween = null
var _is_teleport_fading: bool = false

func _ready():
	if left_hand:
		left_hand.button_pressed.connect(_on_left_hand_button_pressed)
	else:
		printerr("[Player Rig] Could not find LeftHand!")

	if not left_pointer:
		printerr("[Player Rig] Could not find FunctionPointer on LeftHand!")

	if right_pointer:
		right_pointer.pointing_event.connect(_on_pointer_event)
	else:
		printerr("[Player Tracker] Could not find FunctionPointer on RightHand!")

	if right_hand:
		right_hand.button_pressed.connect(_on_right_hand_button_pressed)
	else:
		printerr("[Player Rig] Could not find RightHand!")

	if player_body and player_body.has_signal("player_teleported"):
		player_body.player_teleported.connect(_on_player_teleported)

	_ensure_fade_node()
	_setup_pointer_hit_feedback()
	_setup_teleport_ring()

func _setup_pointer_hit_feedback():
	if is_instance_valid(right_pointer) and right_pointer.laser_hit_material == null:
		var hit_mat := StandardMaterial3D.new()
		hit_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hit_mat.albedo_color = Color(0.0, 1.0, 0.85, 1.0)
		right_pointer.laser_hit_material = hit_mat

func _exit_tree():
	XRToolsFade.set_fade(self, Color(0, 0, 0, 0))

func _ensure_fade_node():
	if get_tree().get_nodes_in_group("fade_mesh").is_empty():
		var fade_node := FADE_SCENE.instantiate()
		add_child(fade_node)

func _setup_teleport_ring():
	_teleport_ring = MeshInstance3D.new()
	_teleport_ring.name = "PointerTeleportRing"
	_teleport_ring.top_level = true
	_teleport_ring.visible = false
	_teleport_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mesh := PlaneMesh.new()
	mesh.size = Vector2(0.85, 0.85)
	_teleport_ring.mesh = mesh

	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = TELEPORT_TEXTURE
	mat.albedo_color = Color(0.15, 0.55, 1.0, 0.9)
	_teleport_ring.set_surface_override_material(0, mat)

	add_child(_teleport_ring)

func _physics_process(_delta: float):
	_update_pointer_teleport_target()
	_update_right_pointer_highlight()

func _update_right_pointer_highlight():
	if not is_instance_valid(right_pointer) or not right_pointer.enabled:
		_set_pointer_highlight(null)
		return
	if is_instance_valid(right_pickup) and is_instance_valid(right_pickup.picked_up_object):
		_set_pointer_highlight(null)
		return
	_set_pointer_highlight(_get_right_pointed_pickable())

func _update_pointer_teleport_target():
	if not is_instance_valid(_teleport_ring):
		return

	if not is_instance_valid(left_pointer) or not left_pointer.enabled:
		_clear_teleport_target()
		return

	# Don't show floor teleport circle while left hand holds an object or points at UI
	if is_instance_valid(left_pickup) and is_instance_valid(left_pickup.picked_up_object):
		_clear_teleport_target()
		return
	if left_pointer.last_target != null:
		_clear_teleport_target()
		return

	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if not space_state:
		_clear_teleport_target()
		return

	var ray_origin: Vector3 = left_pointer.global_transform * Vector3(0.0, left_pointer.y_offset * XRServer.world_scale, 0.0)
	var ray_dir: Vector3 = -left_pointer.global_transform.basis.z.normalized()
	var ray_length: float = left_pointer.distance
	var ray_end: Vector3 = ray_origin + ray_dir * ray_length

	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end, FLOOR_COLLISION_MASK)
	if is_instance_valid(player_body):
		query.exclude = [player_body.get_rid()]

	var hit: Dictionary = space_state.intersect_ray(query)
	if hit.is_empty():
		_clear_teleport_target()
		return

	var hit_pos: Vector3 = hit["position"]
	var hit_normal: Vector3 = hit["normal"]
	var min_up_dot: float = cos(deg_to_rad(MAX_FLOOR_SLOPE_DEG))
	if hit_normal.dot(Vector3.UP) < min_up_dot or hit_pos.y > global_position.y + 1.0:
		_clear_teleport_target()
		return

	_has_teleport_target = true
	_teleport_target_pos = hit_pos

	var ring_basis := Basis()
	var forward: Vector3 = ray_dir.slide(hit_normal)
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD.slide(hit_normal)
	forward = forward.normalized()
	ring_basis.y = hit_normal
	ring_basis.z = -forward
	ring_basis.x = ring_basis.y.cross(ring_basis.z).normalized()
	ring_basis.z = ring_basis.x.cross(ring_basis.y).normalized()

	_teleport_ring.global_transform = Transform3D(ring_basis, hit_pos + hit_normal * 0.015)
	_teleport_ring.visible = true

func _clear_teleport_target():
	_has_teleport_target = false
	if is_instance_valid(_teleport_ring):
		_teleport_ring.visible = false

func _on_left_hand_button_pressed(button_name: String):
	if button_name != "trigger_click":
		return
	if _is_teleport_fading or not _has_teleport_target or not is_instance_valid(player_body):
		_last_left_trigger_press_ms = 0
		return

	var now_ms: int = Time.get_ticks_msec()
	if _last_left_trigger_press_ms > 0 and (now_ms - _last_left_trigger_press_ms) <= DOUBLE_CLICK_WINDOW_MS:
		_last_left_trigger_press_ms = 0
		var target_transform := Transform3D(player_body.global_transform.basis, _teleport_target_pos)
		_clear_teleport_target()
		_teleport_with_fade(target_transform)
	else:
		_last_left_trigger_press_ms = now_ms

func _set_teleport_fade_alpha(alpha: float):
	XRToolsFade.set_fade(self, Color(0, 0, 0, alpha))

func _teleport_with_fade(target_transform: Transform3D):
	if not is_instance_valid(player_body):
		return
	_ensure_fade_node()
	if _teleport_fade_tween:
		_teleport_fade_tween.kill()

	_is_teleport_fading = true
	_teleport_fade_tween = create_tween()
	_teleport_fade_tween.tween_method(_set_teleport_fade_alpha, 0.0, 1.0, TELEPORT_FADE_OUT_SEC)
	_teleport_fade_tween.tween_callback(func():
		if is_instance_valid(player_body):
			player_body.teleport(target_transform)
	)
	_teleport_fade_tween.tween_interval(0.03)
	_teleport_fade_tween.tween_method(_set_teleport_fade_alpha, 1.0, 0.0, TELEPORT_FADE_IN_SEC)
	_teleport_fade_tween.tween_callback(func():
		_is_teleport_fading = false
		XRToolsFade.set_fade(self, Color(0, 0, 0, 0))
	)

func _on_player_teleported(_delta_transform: Transform3D):
	# Also fade in when teleported via FunctionTeleport (thumbstick primary_click)
	if _is_teleport_fading:
		return
	_ensure_fade_node()
	if _teleport_fade_tween:
		_teleport_fade_tween.kill()

	_teleport_fade_tween = create_tween()
	_teleport_fade_tween.tween_method(_set_teleport_fade_alpha, 1.0, 0.0, TELEPORT_FADE_IN_SEC)
	_teleport_fade_tween.tween_callback(func():
		XRToolsFade.set_fade(self, Color(0, 0, 0, 0))
	)

func _on_right_hand_button_pressed(button_name: String):
	if button_name != "trigger_click":
		return
	if not is_instance_valid(right_pointer) or not right_pointer.enabled:
		return
	if not is_instance_valid(right_pickup) or not right_pickup.enabled:
		return

	_handle_right_pointer_select()

func _handle_right_pointer_select():
	var pointed_pickable := _get_right_pointed_pickable()

	if is_instance_valid(pointed_pickable):
		if is_instance_valid(right_pickup.picked_up_object) and right_pickup.picked_up_object == pointed_pickable:
			_set_pointer_highlight(null)
			right_pickup.drop_object()
			return

		if pointed_pickable.has_method("can_pick_up") and pointed_pickable.can_pick_up(right_pickup):
			_set_pointer_highlight(null)
			right_pickup._pick_up_object(pointed_pickable)
			return

	if is_instance_valid(right_pickup.picked_up_object):
		right_pickup.drop_object()

func _get_right_pointed_pickable() -> Node3D:
	if not is_instance_valid(right_pointer):
		return null

	# 1. Prioritize Layer 3 (small/medium items) so items inside/on furniture can still be grabbed
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space_state:
		var ray_origin: Vector3 = right_pointer.global_transform * Vector3(0.0, right_pointer.y_offset * XRServer.world_scale, 0.0)
		var ray_dir: Vector3 = -right_pointer.global_transform.basis.z.normalized()
		var ray_end: Vector3 = ray_origin + ray_dir * right_pointer.distance

		var exclude_rids: Array[RID] = []
		if is_instance_valid(player_body):
			exclude_rids.append(player_body.get_rid())

		for _attempt in range(4):
			var layer3_query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end, 4)
			layer3_query.exclude = exclude_rids
			var layer3_hit: Dictionary = space_state.intersect_ray(layer3_query)
			if layer3_hit.is_empty():
				break
			var hit_col := layer3_hit["collider"] as CollisionObject3D
			var item_pickable := _resolve_pickable_target(hit_col)
			if not is_instance_valid(item_pickable):
				if hit_col:
					exclude_rids.append(hit_col.get_rid())
				continue
			# Ensure no solid room architecture wall blocks the item (allow furniture Layer 1)
			var wall_blocked := false
			var wall_query := PhysicsRayQueryParameters3D.create(ray_origin, layer3_hit["position"], 1)
			if is_instance_valid(player_body):
				wall_query.exclude = [player_body.get_rid()]
			var wall_hit: Dictionary = space_state.intersect_ray(wall_query)
			if not wall_hit.is_empty():
				var wall_collider := wall_hit["collider"] as Node
				if wall_collider and wall_collider.name in ["Room", "Kitchen", "Class", "Walls", "Floor"]:
					wall_blocked = true
			if not wall_blocked:
				return item_pickable
			break

	# 2. Fall back to normal FunctionPointer RayCast (hits Layer 21 large furniture or UI/pointables)
	var raycast := right_pointer.get_node_or_null("RayCast") as RayCast3D
	if is_instance_valid(raycast):
		raycast.force_raycast_update()
		if raycast.is_colliding():
			var hit_pickable := _resolve_pickable_target(raycast.get_collider() as Node)
			if is_instance_valid(hit_pickable):
				return hit_pickable

	var target_pickable := _resolve_pickable_target(right_pointer.target)
	if is_instance_valid(target_pickable):
		return target_pickable

	return _resolve_pickable_target(right_pointer.last_target)

func _resolve_pickable_target(node: Node) -> Node3D:
	var current := node
	while is_instance_valid(current):
		if current is Node3D and current.has_method("pick_up") and current.has_method("can_pick_up"):
			if not current.is_visible_in_tree():
				return null
			return current as Node3D
		current = current.get_parent()
	return null

func _set_pointer_highlight(target: Node3D):
	if _highlighted_pointer_target == target:
		return

	if is_instance_valid(_highlighted_pointer_target) and _highlighted_pointer_target.has_method("request_highlight"):
		_highlighted_pointer_target.request_highlight(right_pointer, false)

	_highlighted_pointer_target = target
	if is_instance_valid(_highlighted_pointer_target) and _highlighted_pointer_target.has_method("request_highlight"):
		_highlighted_pointer_target.request_highlight(right_pointer, true)

# This receives the XRToolsPointerEvent variant
func _on_pointer_event(event: Variant):
	# ONLY trigger the exact moment the laser enters the object
	if event.event_type == XRToolsPointerEvent.Type.ENTERED:
		var target = event.target
		
		if target == null:
			return
			
		# Check if the object we hit lives on Layer 3 (Pickable Objects)
		if target is CollisionObject3D and target.get_collision_layer_value(3):
			print("Pickable object detected")
			# Look for the TaskBoard in the current room
			var managers = get_tree().get_nodes_in_group("analytics")
			
			# If a TaskBoard exists (We are in a Testing Room!), count the hit
			if managers.size() > 0:
				var game_manager = managers[0]
				if game_manager.has_method("register_object_detected"):
					game_manager.register_object_detected()
					print("[Player Tracker] Target scanned: ", target.name)
