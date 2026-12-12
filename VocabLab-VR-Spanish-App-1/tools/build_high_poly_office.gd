extends RefCounted
## Generator for res://scenes/learn_area/high_poly_learn.tscn  (revision 2)
##
## A high-poly office whose lay-out follows room_learn.tscn. Rules of this
## revision:
##   * every asset of res://assets/High-Poly/ is used at most ONCE (no repeats)
##   * exactly 50 props live under "Furnitures"
##   * props without a High-Poly asset are PLACEHOLDER grey boxes so a real
##     model can be dropped in later
##   * nothing outside high_poly_learn.tscn is touched
##
## Assets are measured at runtime (axis aligned bounds of every mesh of the
## packed scene) then scaled / rotated / aligned so the footprint centre lands
## on the requested x/z and the lowest point on the requested y (floor, desk or
## table top).

const HP := "res://assets/High-Poly/"
const TARGET_PROPS := 50

var ext_ids: Dictionary = {}
var ext_lines: Array[String] = []
var sub_lines: Array[String] = []
var node_lines: Array[String] = []
var report: Array[String] = []
var id_counter: int = 0
var furn_index: int = 0
var placeholders: Array[String] = []
var assets_used: Array[String] = []

# ---------------------------------------------------------------- helpers

func num(v: float) -> String:
	return String.num(v, 8)

func fmt_transform(basis: Basis, origin: Vector3) -> String:
	var n: Array[String] = [
		num(basis.x.x), num(basis.x.y), num(basis.x.z),
		num(basis.y.x), num(basis.y.y), num(basis.y.z),
		num(basis.z.x), num(basis.z.y), num(basis.z.z),
		num(origin.x), num(origin.y), num(origin.z),
	]
	return "transform = Transform3D(%s)" % ", ".join(n)

func fmt_vec(v: Vector3) -> String:
	return "Vector3(%s, %s, %s)" % [num(v.x), num(v.y), num(v.z)]

func local_transform_to_root(n: Node3D, root: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != root:
		var n3 := c as Node3D
		if n3 != null:
			t = n3.transform * t
		c = c.get_parent()
	return t

func measure_local(inst: Node3D, skip: Array = []) -> AABB:
	var aabb := AABB()
	var first := true
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and not skip.has(n.name):
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				var a: AABB = local_transform_to_root(mi, inst) * mi.mesh.get_aabb()
				if first:
					aabb = a
					first = false
				else:
					aabb = aabb.merge(a)
	return aabb

func find_node(root: Node, nm: String) -> Node:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if str(n.name) == nm:
			return n
		for c in n.get_children():
			stack.append(c)
	return null

func add_ext(path: String, type: String) -> String:
	if ext_ids.has(path):
		return str(ext_ids[path])
	var id := "e%d" % id_counter
	id_counter += 1
	ext_ids[path] = id
	ext_lines.append('[ext_resource type="%s" path="%s" id="%s"]' % [type, path, id])
	return id

func new_id(prefix: String) -> String:
	var id := "%s_%d" % [prefix, id_counter]
	id_counter += 1
	return id

func add_box_shape(size: Vector3) -> String:
	var id := new_id("BoxShape3D")
	sub_lines.append('[sub_resource type="BoxShape3D" id="%s"]\nsize = %s' % [id, fmt_vec(size)])
	return id

func add_box_mesh(size: Vector3) -> String:
	var id := new_id("BoxMesh")
	sub_lines.append('[sub_resource type="BoxMesh" id="%s"]\nmaterial = SubResource("PlaceholderMat")\nsize = %s' % [id, fmt_vec(size)])
	return id

func world_aabb(local: AABB, basis: Basis, origin: Vector3) -> Array:
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for i in range(8):
		var c := local.position + Vector3(
			local.size.x if (i & 1) else 0.0,
			local.size.y if (i & 2) else 0.0,
			local.size.z if (i & 4) else 0.0)
		var w: Vector3 = (basis * c) + origin
		lo = lo.min(w)
		hi = hi.max(w)
	return [lo, hi]

# ---------------------------------------------------------------- placement

## Places one High-Poly asset. pos = footprint centre, pos.y = surface it
## stands on. pitch_deg tips the asset over (used to lay a flat model down).
## hide_nodes hides (and ignores when measuring) stray meshes of a multi
## variant "pack" asset.
func place(name: String, asset: String, pos: Vector3, yaw_deg: float, scl: Vector3,
		collide: bool = true, hide_nodes: Array = [], pitch_deg: float = 0.0, note: String = "") -> void:
	var path := HP + asset + ".glb"
	var ext := add_ext(path, "PackedScene")
	var ps: PackedScene = load(path)
	var inst: Node3D = ps.instantiate()
	var local := measure_local(inst, hide_nodes)
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw_deg)) * Basis(Vector3.RIGHT, deg_to_rad(pitch_deg))
	basis = basis.scaled(scl)
	var box: Array = world_aabb(local, basis, Vector3.ZERO)
	var lo: Vector3 = box[0]
	var hi: Vector3 = box[1]
	var origin: Vector3 = pos - Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	node_lines.append('[node name="%s" parent="Furnitures" index="%d" instance=ExtResource("%s")]\n%s'
		% [name, furn_index, ext, fmt_transform(basis, origin)])
	furn_index += 1
	assets_used.append(asset)
	for ov in hide_nodes:
		var target := find_node(inst, str(ov))
		if target != null and target is MeshInstance3D:
			var parent: Node = target.get_parent()
			var parent_path := "Furnitures/" + name
			if parent != inst:
				parent_path += "/" + str(inst.get_path_to(parent))
			node_lines.append('[node name="%s" parent="%s" index="%d"]\nvisible = false'
				% [target.name, parent_path, target.get_index()])
	if collide:
		var sid := add_box_shape(local.size)
		node_lines.append('[node name="StaticBody3D" type="StaticBody3D" parent="Furnitures/%s" index="%d"]'
			% [name, inst.get_child_count()])
		node_lines.append('[node name="CollisionShape3D" type="CollisionShape3D" parent="Furnitures/%s/StaticBody3D" index="0"]\n%s\nshape = SubResource("%s")'
			% [name, fmt_transform(Basis.IDENTITY, local.position + local.size * 0.5), sid])
	report.append("%-24s %-38s pos=(%6.2f,%5.2f,%6.2f) yaw=%6.1f foot=(%.2f,%.2f) h=%.2f  x[%6.2f..%6.2f] z[%6.2f..%6.2f] %s"
		% [name, asset.get_file(), pos.x, pos.y, pos.z, yaw_deg, hi.x - lo.x, hi.z - lo.z, hi.y - lo.y,
			origin.x + lo.x, origin.x + hi.x, origin.z + lo.z, origin.z + hi.z, note])
	inst.free()

func placeholder_box(name: String, pos: Vector3, size: Vector3, yaw_deg: float = 0.0,
		collide: bool = true, note: String = "") -> void:
	node_lines.append('[node name="%s" type="StaticBody3D" parent="Furnitures" index="%d"]\n%s'
		% [name, furn_index, fmt_transform(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos + Vector3(0, size.y * 0.5, 0))])
	furn_index += 1
	node_lines.append('[node name="MeshInstance3D" type="MeshInstance3D" parent="Furnitures/%s" index="0"]\nmesh = SubResource("%s")'
		% [name, add_box_mesh(size)])
	if collide:
		node_lines.append('[node name="CollisionShape3D" type="CollisionShape3D" parent="Furnitures/%s" index="1"]\nshape = SubResource("%s")'
			% [name, add_box_shape(size)])
	placeholders.append(name)
	report.append("%-24s %-38s pos=(%6.2f,%5.2f,%6.2f) size=(%.2f,%.2f,%.2f) %s"
		% [name, "PLACEHOLDER box", pos.x, pos.y, pos.z, size.x, size.y, size.z, note])

func placeholder_lamp(name: String, pos: Vector3) -> void:
	node_lines.append('[node name="%s" type="StaticBody3D" parent="Furnitures" index="%d"]\n%s'
		% [name, furn_index, fmt_transform(Basis.IDENTITY, pos)])
	furn_index += 1
	var off := fmt_transform(Basis.IDENTITY, Vector3(0, 0.725, 0))
	node_lines.append('[node name="MeshInstance3D" type="MeshInstance3D" parent="Furnitures/%s" index="0"]\n%s\nmesh = SubResource("CylMesh_lamp")' % [name, off])
	node_lines.append('[node name="CollisionShape3D" type="CollisionShape3D" parent="Furnitures/%s" index="1"]\n%s\nshape = SubResource("CylShape_lamp")' % [name, off])
	node_lines.append('[node name="OmniLight3D" type="OmniLight3D" parent="Furnitures/%s" index="2"]\n%s\nvisible = false\nlight_energy = 0.5\nshadow_enabled = true\nshadow_blur = 10.0\nomni_range = 3.0'
		% [name, fmt_transform(Basis.IDENTITY, Vector3(0, 1.5, 0))])
	placeholders.append(name)
	report.append("%-24s %-38s pos=(%6.2f,%5.2f,%6.2f) size=(0.52,1.45,0.52)"
		% [name, "PLACEHOLDER lamp", pos.x, pos.y, pos.z])

# ---------------------------------------------------------------- build

func build() -> String:
	# sub resources that other sub resources reference must come first
	sub_lines.append('[sub_resource type="StandardMaterial3D" id="PlaceholderMat"]\nalbedo_color = Color(0.62, 0.65, 0.7, 1)\nroughness = 0.85')
	sub_lines.append('[sub_resource type="CylinderMesh" id="CylMesh_lamp"]\nmaterial = SubResource("PlaceholderMat")\ntop_radius = 0.2\nbottom_radius = 0.26\nheight = 1.45')
	sub_lines.append('[sub_resource type="CylinderShape3D" id="CylShape_lamp"]\nheight = 1.45\nradius = 0.26')

	var desk_s := 0.8343     # office_desk -> 0.75 m high, top surface 0.75
	var table_top := 0.76    # PLACEHOLDER_WorkTable top
	var desk_top := 0.75

	# ============ 1..12  workstation on the east wall ============
	place("Office Desk", "office_desk", Vector3(2.6, 0, -0.2), 90.0, Vector3(desk_s, desk_s, desk_s))
	place("Office chair", "executive-chair/source/Executive Chair", Vector3(3.4, 0, -0.2), -90.0, Vector3.ONE)
	place("Computer Screen", "ultrawide_monitor", Vector3(2.5, desk_top, 0.2), 90.0, Vector3(0.0839, 0.0839, 0.0839))
	place("Keyboard", "logitech-mechanical-gaming-keyboard/source/logitech_mechanical_gaming_keyboard", Vector3(2.85, desk_top, 0.0), -90.0, Vector3(0.001, 0.001, 0.001))
	place("Mousepad", "mouse_pad", Vector3(2.9, desk_top, -0.6), 0.0, Vector3(0.148, 0.148, 0.148))
	place("Computer mouse", "computer_mouse_a4tech_bloody_v7", Vector3(2.9, desk_top + 0.013, -0.6), -90.0, Vector3(0.0141, 0.0141, 0.0141), false)
	place("Desk Lamp", "modern_curved_desk_lamp", Vector3(2.35, desk_top, -1.2), 0.0, Vector3(0.6, 0.6, 0.6), false)
	place("Cup", "paper_coffee_cup", Vector3(2.4, desk_top, -0.75), 0.0, Vector3(0.0002232, 0.0002232, 0.0002232), false)
	place("Calendar", "office_decor_calendar_desk", Vector3(2.75, desk_top, 0.6), 0.0, Vector3.ONE, false)
	place("Phone", "handphone-mobile/source/Handphone", Vector3(2.25, desk_top, 0.5), -20.0, Vector3(0.36, 0.36, 0.36), false, [], -90.0, "lies flat on the desk")
	place("Cpu", "lain_li_pc_case", Vector3(3.7, 0, 0.7), 0.0, Vector3(0.024, 0.024, 0.024))
	place("Trashbin", "city_trash_can", Vector3(3.7, 0, -1.8), 0.0, Vector3(0.0198, 0.0198, 0.0198))

	# ============ 13..22  work table in the middle ============
	placeholder_box("PLACEHOLDER_WorkTable", Vector3(0.2, 0, -2.4), Vector3(2.6, 0.76, 1.6), 0.0, true, "no High-Poly table asset")
	place("Binder", "binder", Vector3(0.8, table_top, -2.9), 180.0, Vector3(0.55, 0.55, 0.55), false)
	place("Book Stack", "childhood_books", Vector3(0.3, table_top, -2.9), 0.0, Vector3(0.5, 0.5, 0.5), false)
	place("Small Stack of Paper", "paper_stack", Vector3(-0.7, table_top, -2.85), 0.0, Vector3(0.42, 0.42, 0.42), false)
	place("Tissue box", "paper_tissue_box", Vector3(-0.1, table_top, -2.9), 0.0, Vector3(0.8, 0.8, 0.8), false)
	place("clipboard", "clipboard", Vector3(-0.6, table_top, -2.2), 20.0, Vector3(0.42, 0.42, 0.42), false)
	place("Stapler", "stapler", Vector3(0.2, table_top, -2.15), 0.0, Vector3(0.08, 0.08, 0.08), false)
	place("Ruler", "metal_ruler", Vector3(0.65, table_top, -2.35), 0.0, Vector3(0.0086, 0.0086, 0.0086), false)
	place("Pencil", "pencil_low", Vector3(0.35, table_top, -2.05), 25.0, Vector3(1.5, 1.5, 1.5), false)
	place("Pen", "simple_pen_2.0", Vector3(0.5, table_top, -2.05), 0.0, Vector3(0.014, 0.014, 0.014), false)

	# ============ 23..28  lounge in the south half ============
	place("Couch", "sofa", Vector3(-1.2, 0, 1.555), 90.0, Vector3(0.023, 0.023, 0.023))
	place("pillow_A", "pillows", Vector3(-1.2, 0.40, 1.32), 90.0, Vector3(0.1875, 0.1875, 0.1875), false)
	place("rug_rectangle_stripes_A", "carpet_fluffy", Vector3(-1.2, 0.002, 2.6), 0.0, Vector3(2.08, 0.4, 1.0), false)
	place("Coffee cup", "coffee_cup_with_plate", Vector3(-1.33, 0.42, 3.41), 0.0, Vector3.ONE, false)
	placeholder_box("PLACEHOLDER_CoffeeTable", Vector3(-1.066, 0, 3.55), Vector3(1.2, 0.42, 0.6), 0.0, true, "coffee table, on the rug")
	placeholder_box("PLACEHOLDER_Armchair", Vector3(1.6, 0, 3.2), Vector3(0.9, 0.85, 0.9), 180.0, true, "armchair, faces the coffee table")

	# ============ 29..34  west wall, north wall shelf ============
	place("Medium Book Shelf", "bookshelf", Vector3(-3.75, 0, -0.42), 180.0, Vector3.ONE)
	place("cactus_medium_A", "cactus", Vector3(-3.7, 2.062, -0.5), 0.0, Vector3(0.00112, 0.00112, 0.00112), false, [], 0.0, "on top of the book shelf")
	place("Whiteboard", "whiteboards", Vector3(-3.3, 0, -2.2), 90.0, Vector3(0.8, 0.8, 0.8), true,
		["WBoard_V1_White_Board_0", "WBoard_V3_White_Board_0", "WBoard_V1_Markers_White_Board_0", "WBoard_V3_Markers_White_Board_0"], 0.0, "2 spare variants hidden")
	place("Wall Art 02", "picture_frame", Vector3(-3.98, 1.5, 2.8), 0.0, Vector3(0.6, 0.6, 0.6), false)
	placeholder_box("PLACEHOLDER_PictureFrame", Vector3(-2.0, 0, -3.95), Vector3(0.45, 0.6, 0.04), 0.0, true, "picture frame at the north wall")
	place("Analog clock", "clock", Vector3(-3.95, 2.35, 0.03), 90.0, Vector3(0.16, 0.16, 0.16), false)

	# ============ 35..38  east wall ============
	place("File Cabinet", "office-storage-filing-cabinet/source/office_storage_filing_cabinet", Vector3(3.75, 0, 2.23), -90.0, Vector3.ONE)
	place("Safe", "safe", Vector3(3.75, 0.978, 2.23), -90.0, Vector3(0.0964, 0.0964, 0.0964), false, [], 0.0, "on top of the file cabinet")
	place("Night Stand", "nightstand", Vector3(3.75, 0, 1.3), 0.0, Vector3.ONE)
	place("Printer", "generic_printer", Vector3(3.75, 0.511, 1.3), -90.0, Vector3(0.0025, 0.0025, 0.0025), false, [], 0.0, "on top of the night stand")

	# ============ 39..43  north wall, corners, west corner ============
	place("Water Cooler", "water_dispenser", Vector3(3.5, 0, -3.75), 0.0, Vector3(0.1914, 0.1914, 0.1914))
	place("Houseplant", "aloe_vera_in_pot_realistic_indoor_plant_3d_model", Vector3(2.65, 0, -3.6), 0.0, Vector3(0.01687, 0.01687, 0.01687), false)
	place("shelf_A_big", "floating_wall_shelf_unit", Vector3(-3.0, 2.0, -3.88), 0.0, Vector3(1.5, 1.5, 1.5), false)
	placeholder_lamp("PLACEHOLDER_FloorLamp", Vector3(-3.3, 0, 1.9))

	# ============ 44..50  south wall ============
	place("Doorway", "door-pack-free", Vector3(-2.6, 0, 3.9), 180.0, Vector3(0.8567, 0.8567, 0.8567), false)
	place("Light Switch", "light_switch", Vector3(-1.0, 1.35, 3.99), 90.0, Vector3(0.8, 0.8, 0.8), false)
	place("Power Strip", "power_strip", Vector3(1.05, 0, 3.86), 0.0, Vector3(0.235, 0.235, 0.235), false)
	place("Dartboard", "dart_board_with_three_darts", Vector3(-0.59, 2.0, 3.9), 180.0, Vector3.ONE, false)
	place("AC", "air_conditioner", Vector3(0.22, 2.5, 3.88), 180.0, Vector3(0.0643, 0.0643, 0.0643), false)
	place("Fire Extinguisher", "fire_extinguisher", Vector3(2.85, 1.1, 3.88), -90.0, Vector3(0.25, 0.25, 0.25), false)
	place("CCTV Camera", "sci-fi_security_camera", Vector3(3.8, 2.6, 3.8), -135.0, Vector3(0.16, 0.16, 0.16), false)

	# ============ 51  free stander: coat rack in the south east corner ============
	place("Coat rack", "coat_rack", Vector3(3.43, 0, 3.06), 0.0, Vector3(0.0095, 0.0095, 0.0095))

	# ---- scene shell (same rig / room / light / portal as room_learn) ----
	var zone_ext := add_ext("res://scenes/zone_base.tscn", "PackedScene")
	var tp_ext := add_ext("res://scenes/teleport_area.tscn", "PackedScene")
	var mesh_ext := add_ext("res://scenes/learn_area/high_poly_room_mesh.tres", "ArrayMesh")
	var shape_ext := add_ext("res://scenes/learn_area/high_poly_room_shape.tres", "ConcavePolygonShape3D")

	sub_lines.append('[sub_resource type="ProceduralSkyMaterial" id="SkyMat"]\nsky_horizon_color = Color(0.66224277, 0.6717428, 0.6867428, 1)\nground_horizon_color = Color(0.66224277, 0.6717428, 0.6867428, 1)')
	sub_lines.append('[sub_resource type="Sky" id="Sky"]\nsky_material = SubResource("SkyMat")')
	sub_lines.append('[sub_resource type="Environment" id="Env"]\nbackground_mode = 2\nbackground_energy_multiplier = 2.2\nsky = SubResource("Sky")\ntonemap_mode = 2')

	var guide := "Kantor High-Poly\\n-\\n%d prop: setiap aset High-Poly dipakai\\nsekali, sisanya placeholder (kotak abu-abu)\\nuntuk diisi model nanti.\\n-\\nLayout mengikuti room_learn.tscn.\\n-\\nTeleportArea di sudut ruangan\\nbelum diisi target scene." % TARGET_PROPS

	var pre: Array[String] = []
	pre.append('[node name="HighPolyLearn" instance=ExtResource("%s")]' % zone_ext)
	pre.append('[node name="XROrigin3D" parent="." index="0"]\n%s' % fmt_transform(Basis.IDENTITY, Vector3(-0.072793484, 0, 0)))
	pre.append('[node name="WorldEnvironment" type="WorldEnvironment" parent="." index="1"]\nenvironment = SubResource("Env")')
	pre.append('[node name="DirectionalLight3D" type="DirectionalLight3D" parent="." index="2"]\ntransform = Transform3D(-0.8660254, -0.43301278, 0.25, 0, 0.49999997, 0.86602545, -0.50000006, 0.75, -0.43301266, 0, 0, 0)\nshadow_enabled = true')
	pre.append('[node name="Interior" type="Node3D" parent="." index="3"]\ntransform = Transform3D(0.7, 0, 0, 0, 0.7, 0, 0, 0, 0.7, 0, 0, 0)')
	pre.append('[node name="Room" type="StaticBody3D" parent="Interior" index="0"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 2.25, 0)')
	pre.append('[node name="RoomMesh" type="MeshInstance3D" parent="Interior/Room" index="0"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -0.00744152, 0.00329566, 0.0073113954)\nmesh = ExtResource("%s")' % mesh_ext)
	pre.append('[node name="RoomCollision" type="CollisionShape3D" parent="Interior/Room" index="1"]\nshape = ExtResource("%s")' % shape_ext)
	pre.append('[node name="CeilingLight" type="OmniLight3D" parent="Interior" index="1"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 4.2901597, 0)\nvisible = false\nshadow_enabled = true\nomni_range = 6.5')
	pre.append('[node name="TeleportArea" parent="Interior" index="2" instance=ExtResource("%s")]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -5.122627, 0, 5.115514)\ncollision_mask = 524288' % tp_ext)
	pre.append('[node name="Label3D" type="Label3D" parent="Interior/TeleportArea" index="3"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 3.7, 0)\nbillboard = 1\ntext = "Portal"\nfont_size = 64')
	pre.append('[node name="Guide" type="Label3D" parent="Interior" index="3"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -0.1343404, 2.5, -4.986956)\ntext = "%s"' % guide)
	pre.append('[node name="Furnitures" type="Node3D" parent="." index="4"]')

	var out: Array[String] = []
	out.append('[gd_scene load_steps=%d format=3 uid="uid://bsiw1mmh6hdow"]' % (ext_lines.size() + sub_lines.size() + 1))
	out.append("")
	out.append_array(ext_lines)
	out.append("")
	out.append_array(sub_lines)
	out.append("")
	out.append_array(pre)
	out.append("")
	out.append_array(node_lines)
	return "\n".join(out) + "\n"

func dump_report() -> void:
	for line in report:
		print(line)
	print("--- props = ", report.size(), " (assets ", assets_used.size(), " + placeholders ", placeholders.size(), ")")
	print("--- assets used: ", ", ".join(assets_used))
	print("--- placeholders: ", ", ".join(placeholders))
	var dupes: Array[String] = []
	for a in assets_used:
		if assets_used.count(a) > 1 and not dupes.has(a):
			dupes.append(a)
	print("--- repeated assets: ", (", ".join(dupes) if dupes.size() > 0 else "none"))
