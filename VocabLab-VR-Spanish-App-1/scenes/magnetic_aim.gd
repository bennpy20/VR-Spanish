extends Area3D

@onready var controller: XRController3D = get_parent()
var xr_pointer: Node3D = null

# Keep track of physical bodies inside our assist cone
var nearby_targets: Array[Node3D] = []

func _ready():
	body_entered.connect(_on_target_body_entered)
	body_exited.connect(_on_target_body_exited)
	call_deferred("_find_xr_pointer")

func _find_xr_pointer():
	for child in controller.get_children():
		if "FunctionPointer" in child.name or child.has_method("pointer_event"):
			xr_pointer = child
			break

func _process(_delta):
	if not xr_pointer or nearby_targets.is_empty():
		return
		
	# Find the closest unheld target inside our assist cone
	var best_target = _get_closest_target_to_aim()
	if best_target:
		_snap_pointer_to_target(best_target)
	else:
		xr_pointer.transform.basis = Basis()

# --- FIXED: Removed the has_method() filter entirely! ---
func _on_target_body_entered(body: Node3D):
	# Since your Mask strictly filters for Layer 3, anything entering is guaranteed to be a target
	if body not in nearby_targets:
		nearby_targets.append(body)

func _on_target_body_exited(body: Node3D):
	if body in nearby_targets:
		nearby_targets.erase(body)
	
	# If we just left the last object, reset the pointer rotation to straight forward
	if nearby_targets.is_empty() and xr_pointer:
		xr_pointer.transform.basis = Basis() # Resets rotation to default

func _is_valid_aim_target(target: Node3D) -> bool:
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		return false
	if "enabled" in target and not target.enabled:
		return false
	if target.has_method("is_picked_up") and target.is_picked_up():
		return false
	return true

func _get_target_aim_point(target: Node3D) -> Vector3:
	for child in target.get_children():
		if child is CollisionShape3D and not child.disabled and child.shape != null:
			if child.shape is ConvexPolygonShape3D and child.shape.points.size() > 0:
				var sum := Vector3.ZERO
				for pt in child.shape.points:
					sum += pt
				var local_center := sum / float(child.shape.points.size())
				return child.global_transform * local_center
			return child.global_position
	return target.global_position

func _get_closest_target_to_aim() -> Node3D:
	var best_priority_target: Node3D = null
	var best_priority_dot: float = -1.0
	var best_fallback_target: Node3D = null
	var best_fallback_dot: float = -1.0
	
	var hand_pos = global_position
	var aim_dir = -global_transform.basis.z.normalized() # VR forward is -Z
	
	for target in nearby_targets:
		if not _is_valid_aim_target(target):
			continue
			
		var aim_point = _get_target_aim_point(target)
		var to_target = aim_point - hand_pos
		if to_target.length_squared() < 0.0001:
			continue
		var dir_to_target = to_target.normalized()
		var dot = aim_dir.dot(dir_to_target)

		# Prioritize small/medium objects (Layer 3) over large furniture (Layer 21 only)
		var is_layer3: bool = target is CollisionObject3D and target.get_collision_layer_value(3)
		if is_layer3:
			if dot > best_priority_dot:
				best_priority_dot = dot
				best_priority_target = target
		else:
			if dot > best_fallback_dot:
				best_fallback_dot = dot
				best_fallback_target = target
			
	return best_priority_target if best_priority_target else best_fallback_target

func _snap_pointer_to_target(target: Node3D):
	# Force the FunctionPointer to physically tilt so its RayCast (offset by y_offset) hits the collider center
	var aim_point := _get_target_aim_point(target)
	if xr_pointer.global_position.distance_squared_to(aim_point) < 0.0001:
		return
	var dir := (aim_point - xr_pointer.global_position).normalized()
	var up_vec := Vector3.RIGHT if abs(dir.dot(Vector3.UP)) > 0.99 else Vector3.UP
	var y_comp: float = 0.0
	if "y_offset" in xr_pointer:
		y_comp = xr_pointer.y_offset * XRServer.world_scale
	var right_vec := dir.cross(up_vec).normalized()
	var local_up := right_vec.cross(dir).normalized()
	var look_target := aim_point - local_up * y_comp
	xr_pointer.look_at(look_target, up_vec)
