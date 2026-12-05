extends XROrigin3D

const TELEPORT_TEXTURE := preload("res://addons/godot-xr-tools/images/teleport_target.png")
const DOUBLE_CLICK_WINDOW_MS: int = 400
const MAX_FLOOR_SLOPE_DEG: float = 25.0
const FLOOR_COLLISION_MASK: int = 1

# Grab the pointer and player nodes directly from your scene tree
@onready var right_hand: XRController3D = $RightHand
@onready var right_pointer = $RightHand/FunctionPointer
@onready var right_pickup = $RightHand/FunctionPickup
@onready var player_body: XRToolsPlayerBody = $PlayerBody

var _teleport_ring: MeshInstance3D
var _has_teleport_target: bool = false
var _teleport_target_pos: Vector3 = Vector3.ZERO
var _last_trigger_press_ms: int = 0

func _ready():
	if right_pointer:
		right_pointer.pointing_event.connect(_on_pointer_event)
	else:
		printerr("[Player Tracker] Could not find FunctionPointer on RightHand!")

	if right_hand:
		right_hand.button_pressed.connect(_on_right_hand_button_pressed)

	_setup_teleport_ring()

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

func _update_pointer_teleport_target():
	if not is_instance_valid(_teleport_ring):
		return

	if not is_instance_valid(right_pointer) or not right_pointer.enabled:
		_clear_teleport_target()
		return

	# Don't show floor teleport circle while holding an object or pointing at an interactable/UI
	if is_instance_valid(right_pickup) and is_instance_valid(right_pickup.picked_up_object):
		_clear_teleport_target()
		return
	if right_pointer.last_target != null:
		_clear_teleport_target()
		return

	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if not space_state:
		_clear_teleport_target()
		return

	var ray_origin: Vector3 = right_pointer.global_transform * Vector3(0.0, right_pointer.y_offset * XRServer.world_scale, 0.0)
	var ray_dir: Vector3 = -right_pointer.global_transform.basis.z.normalized()
	var ray_length: float = right_pointer.distance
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

func _on_right_hand_button_pressed(button_name: String):
	if button_name != "trigger_click":
		return
	if not _has_teleport_target or not is_instance_valid(player_body):
		_last_trigger_press_ms = 0
		return

	var now_ms: int = Time.get_ticks_msec()
	if _last_trigger_press_ms > 0 and (now_ms - _last_trigger_press_ms) <= DOUBLE_CLICK_WINDOW_MS:
		_last_trigger_press_ms = 0
		var target_transform := Transform3D(player_body.global_transform.basis, _teleport_target_pos)
		player_body.teleport(target_transform)
		_clear_teleport_target()
	else:
		_last_trigger_press_ms = now_ms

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
