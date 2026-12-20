extends "res://scripts/day/day_props.gd"
# The school's teaching rooms dressed by day (Ngày 2), one node per room, after classroom_decor.gd:
# what each kind of room needs to read as itself, built from primitives at run time so the baked
# map and navigation stay as they are.
#  - every room: curtains at its windows, a fire extinguisher and a bin by the door;
#  - classroom / lecture / computer: the teacher's desk set (flowers, books, the class logbook),
#    the register in chalk on the board, the class book corner, the cleaning corner, a PA speaker,
#    a plant; lecture rooms a projector, screen, podium and speakers; computer rooms a network rack,
#    an air conditioner and the room's rules;
#  - art: easels round a still life of plaster shapes, framed pictures, paint shelves;
#  - music: an upright piano, a drum kit, guitars, music stands, a stave board, foam panels;
#  - lab: a fume hood, a sink counter, a chemicals cabinet, the periodic table, safety signs;
#  - staff room: a meeting table, lockers, the week's duty board, a water dispenser;
#  - infirmary: bed curtains, a medicine cabinet, a scale, a health poster.
# The node sits at the room's centre turned so local -Z is the teaching wall ("front", as
# tools/build_map.gd furnish_room lays it out; block B's south rooms are built turned round).
const WALL := 0.13
const CEILING := 3.5
const SEEN_FROM := 26.0
const KINDS := ["classroom", "lecture", "computer", "art", "music", "lab", "staff", "infirmary"]
# Rooms another day script furnishes (library_room, club_room, lab_room, canteen, guard room).
const SKIP := [105, 106, 108, 204, 206]
const CHALK := Color(0.93, 0.93, 0.88)
static var shared := {}
var room := {}
var W := 15.0
var D := 18.0
# Spans taken along each wall, as [from, to]: `openings` at eye height (windows, doors, what
# hangs), `low` on the floor (doors and what stands there): low things fit under the windows.
var openings := {"front": [], "back": [], "left": [], "right": []}
var low := {"front": [], "back": [], "left": [], "right": []}
var windows: Array = []
var door_wall := ""
var door_along := 0.0
var built: Array[String] = []

# Every window pane of the map once: [world position, size].
static func panes(school: Node3D) -> Array:
	var found := []
	var holder := school.get_node_or_null("Architecture")
	if holder == null:
		return found
	for node in holder.get_children():
		if not node.name.begins_with("TransparentWindow"):
			continue
		var shape := node.get_node_or_null("Collision") as CollisionShape3D
		var size := Vector3(2.4, 1.3, 0.03)
		if shape != null and shape.shape is BoxShape3D:
			size = (shape.shape as BoxShape3D).size
		found.append([(node as Node3D).global_position, size])
	return found

# What classroom_decor.gd hangs in a room, as [world position, half width], to keep clear of.
static func decor_spots(entry: Dictionary, teacher: Array) -> Array:
	if teacher.is_empty():
		return []
	var center: Vector3 = entry.center
	var size: Vector2 = entry.size
	var board_side := signf(teacher[0][0].z - center.z)
	if board_side == 0.0:
		board_side = -1.0
	var half := size.y * 0.5 - WALL
	var spots := [[Vector3(center.x + 5.3, center.y, center.z + board_side * half), 0.4],
		[Vector3(center.x - size.x * 0.5 + WALL, center.y, center.z + board_side * (size.y * 0.5 - 2.2)), 0.6]]
	for x in [center.x - 3.6, center.x + 3.6]:
		spots.append([Vector3(x, center.y, center.z - board_side * half), 1.4])
	return spots

static func dress_all(school: Node3D, life: Node) -> Array:
	var made := []
	var all_panes := panes(school)
	for entry in life.rooms():
		if not entry.kind in KINDS or entry.number in SKIP:
			continue
		var dressing = load("res://scripts/day/room_dressing.gd").new()
		var teacher: Array = life.desks.get(entry.number, [])
		dressing.setup(school, entry, teacher, all_panes, decor_spots(entry, teacher) if entry.kind in ["classroom", "lecture", "computer"] else [])
		made.append(dressing)
	return made

func setup(school: Node3D, entry: Dictionary, teacher: Array, all_panes: Array, taken: Array) -> void:
	world = school
	room = entry
	name = "Dressing%d" % entry.number
	school.add_child(self)
	W = entry.size.x
	D = entry.size.y
	# The teaching wall: where the teacher's desk is; block B's south rooms are built turned round.
	var turned: bool = entry.block == "B" and entry.center.z > -40.0
	if not teacher.is_empty():
		turned = teacher[0][0].z > entry.center.z
	global_position = entry.center
	rotation.y = PI if turned else 0.0
	_find_openings(all_panes, taken)
	_reserve_built()
	_curtains()
	_by_the_door()
	match entry.kind:
		"classroom", "lecture", "computer":
			_classroom(teacher)
			if entry.kind == "lecture":
				_lecture()
			elif entry.kind == "computer":
				_computer()
		"art": _art()
		"music": _music()
		"lab": _lab()
		"staff": _staff()
		"infirmary": _infirmary()
	_counters()
	_bake()

# Every plain part of the room baked into one mesh per kind of surface (matte, metal, each glowing
# colour), the colours carried on the vertices: a few draw calls a room instead of hundreds.
# Glass (seen through) and models stay as they are.
func _bake() -> void:
	var groups := {}
	var inverse := global_transform.affine_inverse()
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if not mesh.mesh is PrimitiveMesh or mesh.transparency > 0.0:
			continue
		var material := mesh.material_override as StandardMaterial3D
		var key := "matte"
		if material.emission_enabled:
			key = "glow_%d" % material.get_instance_id()
		elif material.metallic > 0.0:
			key = "metal"
		if not groups.has(key):
			groups[key] = {"material": material, "vertex": PackedVector3Array(), "normal": PackedVector3Array(), "color": PackedColorArray(), "index": PackedInt32Array()}
		var group: Dictionary = groups[key]
		var arrays: Array = (mesh.mesh as PrimitiveMesh).get_mesh_arrays()
		var xform := inverse * mesh.global_transform
		var turn := xform.basis.inverse().transposed()
		var start: int = group.vertex.size()
		var colour: Color = material.albedo_color
		for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			group.vertex.append(xform * v)
			group.color.append(colour)
		for n: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
			group.normal.append((turn * n).normalized())
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			group.index.append(start + i)
		mesh.get_parent().remove_child(mesh)
		mesh.free()
	for key in groups:
		var group: Dictionary = groups[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = group.vertex
		arrays[Mesh.ARRAY_NORMAL] = group.normal
		arrays[Mesh.ARRAY_COLOR] = group.color
		arrays[Mesh.ARRAY_INDEX] = group.index
		var baked := ArrayMesh.new()
		baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var holder := MeshInstance3D.new()
		holder.name = "Baked_" + key
		holder.mesh = baked
		holder.material_override = _baked_material(key, group.material)
		holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.visibility_range_end = SEEN_FROM + maxf(W, D) * 0.5
		add_child(holder)

func _baked_material(key: String, source: StandardMaterial3D) -> StandardMaterial3D:
	if key.begins_with("glow"):
		return source
	var cache := "baked_" + key
	if not shared.has(cache):
		var made := StandardMaterial3D.new()
		made.vertex_color_use_as_albedo = true
		made.vertex_color_is_srgb = true
		made.metallic = 0.6 if key == "metal" else 0.0
		made.roughness = 0.4 if key == "metal" else 0.85
		shared[cache] = made
	return shared[cache]

# --- Materials and parts (local to an anchor: x along, y up, z out of the wall) ---

func m(key: String, colour: Color, emission := 0.0, metal := 0.0) -> StandardMaterial3D:
	if not shared.has(key):
		var made := StandardMaterial3D.new()
		made.albedo_color = colour
		made.metallic = metal
		made.roughness = 0.4 if metal > 0.0 else 0.85
		if emission > 0.0:
			made.emission_enabled = true
			made.emission = colour
			made.emission_energy_multiplier = emission
		shared[key] = made
	return shared[key]

func _keep(mesh: MeshInstance3D) -> MeshInstance3D:
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.visibility_range_end = SEEN_FROM
	return mesh

func piece(parent: Node3D, size: Vector3, at: Vector3, material: Material, yaw := 0.0) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	mesh.rotation.y = yaw
	parent.add_child(mesh)
	return _keep(mesh)

func tube(parent: Node3D, radius: float, height: float, at: Vector3, material: Material, top := -1.0, tilt := Vector3.ZERO) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := CylinderMesh.new()
	shape.top_radius = radius if top < 0.0 else top
	shape.bottom_radius = radius
	shape.height = height
	shape.radial_segments = 16
	shape.rings = 1
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	mesh.rotation = tilt
	parent.add_child(mesh)
	return _keep(mesh)

func ball(parent: Node3D, radius: float, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	shape.radial_segments = 12
	shape.rings = 6
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)
	return _keep(mesh)

func solid(parent: Node3D, size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var bounds := BoxShape3D.new()
	bounds.size = size
	shape.shape = bounds
	body.position = at
	body.add_child(shape)
	parent.add_child(body)

func words(parent: Node3D, text_words: String, at: Vector3, size: int, colour: Color, pixel := 0.0022) -> Label3D:
	var label := Label3D.new()
	label.text = text_words
	label.font_size = size
	label.pixel_size = pixel
	label.modulate = colour
	label.outline_size = 0
	label.double_sided = false
	label.position = at
	label.font = preload("res://scripts/day/school_ui.gd").sign_font(700)
	label.visibility_range_end = SEEN_FROM
	parent.add_child(label)
	return label

# A panel with a title strip and words, facing out of its anchor.
func poster(parent: Node3D, title: String, at: Vector3, size: Vector2, head: Color, body_lines := 5) -> void:
	piece(parent, Vector3(size.x, size.y, 0.02), at, m("poster_paper", Color(0.95, 0.94, 0.88)))
	piece(parent, Vector3(size.x, 0.2, 0.022), at + Vector3(0, size.y * 0.5 - 0.12, 0.001), m("poster_head_%s" % head.to_html(), head))
	words(parent, title, at + Vector3(0, size.y * 0.5 - 0.12, 0.016), 26, Color(1, 1, 1), minf(0.0022, size.x * 0.9 / maxf(1.0, title.length() * 26 * 0.55)))
	for line in range(body_lines):
		piece(parent, Vector3(size.x * 0.78, 0.022, 0.024), at + Vector3(0, size.y * 0.5 - 0.36 - line * (size.y - 0.5) / maxf(1.0, body_lines), 0.0), m("poster_line", Color(0.4, 0.4, 0.43)))

# --- The room's walls ---

func _wall_of(local: Vector3) -> String:
	var dx := W * 0.5 - absf(local.x)
	var dz := D * 0.5 - absf(local.z)
	if dx < dz:
		return "right" if local.x > 0.0 else "left"
	return "back" if local.z > 0.0 else "front"

func _along_of(wall: String, local: Vector3) -> float:
	return local.x if wall in ["front", "back"] else local.z

func _find_openings(all_panes: Array, taken: Array) -> void:
	var center: Vector3 = room.center
	for pane in all_panes:
		var at: Vector3 = pane[0]
		if absf(at.y - (center.y + 1.9)) > 0.6:
			continue
		var local := to_local(at)
		if absf(local.x) > W * 0.5 + 0.4 or absf(local.z) > D * 0.5 + 0.4:
			continue
		var size: Vector3 = pane[1]
		var wall := _wall_of(local)
		var along := _along_of(wall, local)
		var length := maxf(size.x, size.z)
		openings[wall].append([along - length * 0.5 - 0.3, along + length * 0.5 + 0.3])
		windows.append([wall, along, length])
	var door := world.find_child("ClassroomDoor%d" % room.number, true, false) as Node3D
	if door != null:
		var local := to_local(door.global_position)
		door_wall = _wall_of(local)
		door_along = _along_of(door_wall, local)
		openings[door_wall].append([door_along - 1.0, door_along + 1.0])
		low[door_wall].append([door_along - 1.2, door_along + 1.2])
	# What classroom_decor.gd hung: [world position, half width].
	for item in taken:
		var local := to_local(item[0])
		var wall := _wall_of(local)
		var along := _along_of(wall, local)
		openings[wall].append([along - item[1], along + item[1]])

func block_span(wall: String, from: float, to: float, on_floor := true) -> void:
	openings[wall].append([from, to])
	if on_floor:
		low[wall].append([from, to])

func is_free(wall: String, along: float, half: float, spans := openings) -> bool:
	var limit := (W if wall in ["front", "back"] else D) * 0.5 - 0.35
	if along - half < -limit or along + half > limit:
		return false
	for span in spans[wall]:
		if along + half > span[0] and along - half < span[1]:
			return false
	return true

# The first free place along one of `walls` for something `half` wide, tried from `tries`
# (fractions of the wall from -1 to 1); taken once used. Returns [wall, along] or [].
# `on_floor` false: it hangs on the wall; `under_windows`: it is low enough to stand below them.
func place(walls: Array, half: float, tries := [0.0, -0.5, 0.5, -0.75, 0.75, -0.25, 0.25, -0.9, 0.9], on_floor := true, under_windows := false) -> Array:
	for wall in walls:
		var limit := (W if wall in ["front", "back"] else D) * 0.5 - 0.35 - half
		for t in tries:
			var along: float = t * limit
			if is_free(wall, along, half, low if under_windows else openings) and (not on_floor or is_free(wall, along, half, low)):
				if under_windows:
					low[wall].append([along - half - 0.1, along + half + 0.1])
				else:
					block_span(wall, along - half - 0.1, along + half + 0.1, on_floor)
				return [wall, along]
	return []

# A node on a wall's inner face at `along`, `out` metres into the room: x along, z into the room.
func anchor(wall: String, along: float, out := 0.0) -> Node3D:
	var node := Node3D.new()
	match wall:
		"front":
			node.position = Vector3(along, 0, -D * 0.5 + WALL + out)
			node.rotation.y = 0.0
		"back":
			node.position = Vector3(along, 0, D * 0.5 - WALL - out)
			node.rotation.y = PI
		"left":
			node.position = Vector3(-W * 0.5 + WALL + out, 0, along)
			node.rotation.y = PI * 0.5
		"right":
			node.position = Vector3(W * 0.5 - WALL - out, 0, along)
			node.rotation.y = -PI * 0.5
	add_child(node)
	return node

func at_floor(local: Vector3, yaw := 0.0) -> Node3D:
	var node := Node3D.new()
	node.position = local
	node.rotation.y = yaw
	add_child(node)
	return node

# What tools/build_map.gd furnish_room already stood by the walls, kept clear of on the floor.
func _reserve_built() -> void:
	var front := -D * 0.5
	var back := D * 0.5
	# The bin in the front right corner (every room), the bookcase or coat rack by the front corners.
	low["front"].append([W * 0.5 - 2.6, W * 0.5])
	low["front"].append([-W * 0.5, -W * 0.5 + 2.6])
	low["left"].append([front, front + 2.8])
	low["right"].append([front, front + 2.8])
	# The room's hiding place (tools/hiding_builder.gd: a locker or a table in a back corner).
	var hide := world.find_child("Hide_%d" % room.number, true, false) as Node3D
	if hide != null:
		var local := to_local(hide.global_position)
		for wall in ["back", "front", "left", "right"]:
			var gap: float = (D * 0.5 - absf(local.z)) if wall in ["front", "back"] else (W * 0.5 - absf(local.x))
			var on_side: bool = (local.z > 0.0) == (wall == "back") if wall in ["front", "back"] else (local.x > 0.0) == (wall == "right")
			if on_side and gap < 2.6:
				var along := _along_of(wall, local)
				low[wall].append([along - 1.3, along + 1.3])
				openings[wall].append([along - 1.0, along + 1.0])
	match room.kind:
		"infirmary":
			low["left"].append([front, back])
		"music":
			# The platform runs along the front; the bookcase by the back left corner.
			low["left"].append([front, front + 3.6])
			low["right"].append([front, front + 3.6])
			low["left"].append([back - 3.2, back])
			low["back"].append([-W * 0.5, -W * 0.5 + 2.8])
		"staff":
			low["back"].append([-1.5, 1.5])

# Low counters and cabinets along the free stretches of the side and back walls, what each kind
# of room keeps on them on top: glassware in labs, paint and clay in the art room, and so on.
const COUNTER_ROOMS := {"lab": 12, "art": 10, "music": 3, "staff": 4, "infirmary": 3}
func _counters() -> void:
	if not COUNTER_ROOMS.has(room.kind):
		return
	var left_to_build: int = COUNTER_ROOMS[room.kind]
	var length := 1.8
	var made := 0
	for wall in ["left", "right", "back"]:
		var limit := (W if wall == "back" else D) * 0.5 - 0.4
		var along := -limit + length * 0.5
		while along + length * 0.5 <= limit and made < left_to_build:
			if is_free(wall, along, length * 0.5, low):
				low[wall].append([along - length * 0.5 - 0.05, along + length * 0.5 + 0.05])
				_counter(anchor(wall, along, 0.31), length, made)
				made += 1
				along += length + 0.1
			else:
				along += 0.3
	if made > 0:
		built.append("counters %d" % made)

func _counter(holder: Node3D, length: float, index: int) -> void:
	var tall := 0.88 if room.kind in ["lab", "art"] else 0.78
	var body_colour: Color = {"lab": Color(0.92, 0.93, 0.92), "art": Color(0.55, 0.38, 0.24), "music": Color(0.24, 0.17, 0.12), "staff": Color(0.55, 0.6, 0.64), "infirmary": Color(0.92, 0.93, 0.92)}[room.kind]
	var top_colour: Color = {"lab": Color(0.15, 0.17, 0.18), "art": Color(0.78, 0.7, 0.55), "music": Color(0.3, 0.22, 0.16), "staff": Color(0.5, 0.55, 0.6), "infirmary": Color(0.85, 0.87, 0.86)}[room.kind]
	piece(holder, Vector3(length, tall - 0.04, 0.6), Vector3(0, (tall - 0.04) * 0.5, 0), m("counter_" + room.kind, body_colour, 0.0, 0.3 if room.kind == "staff" else 0.0))
	piece(holder, Vector3(length + 0.04, 0.04, 0.64), Vector3(0, tall - 0.02, 0), m("counter_top_" + room.kind, top_colour))
	solid(holder, Vector3(length, tall, 0.6), Vector3(0, tall * 0.5, 0))
	# Doors or drawers on the front, a handle on each.
	var doors := 3 if room.kind != "staff" else 2
	for d in range(doors):
		var x := -length * 0.5 + length * (d + 0.5) / doors
		piece(holder, Vector3(length / doors - 0.05, tall - 0.16, 0.01), Vector3(x, (tall - 0.04) * 0.5, 0.301), m("counter_door_" + room.kind, body_colour.lightened(0.08), 0.0, 0.3 if room.kind == "staff" else 0.0))
		if room.kind == "staff":
			piece(holder, Vector3(length / doors - 0.05, 0.01, 0.012), Vector3(x, (tall - 0.04) * 0.5, 0.303), m("ink", Color(0.12, 0.12, 0.14)))
		piece(holder, Vector3(0.12, 0.02, 0.02), Vector3(x, tall - 0.18, 0.31), m("steel", Color(0.7, 0.7, 0.72), 0.0, 0.7))
	var top := tall
	match room.kind:
		"lab":
			var glass := m("lab_glass", Color(0.75, 0.9, 0.95), 0.05)
			match index % 3:
				0:
					# Beakers and flasks with coloured liquid.
					for i in range(5):
						var x := -0.7 + i * 0.35
						var liquid := m("liquid%d" % (i % 3), [Color(0.3, 0.6, 0.9), Color(0.9, 0.5, 0.2), Color(0.4, 0.8, 0.4)][i % 3], 0.2)
						if i % 2 == 0:
							tube(holder, 0.05, 0.14, Vector3(x, top + 0.07, 0), glass).transparency = 0.4
							tube(holder, 0.045, 0.07, Vector3(x, top + 0.04, 0), liquid)
						else:
							ball(holder, 0.07, Vector3(x, top + 0.07, 0), liquid)
							tube(holder, 0.018, 0.12, Vector3(x, top + 0.19, 0), glass).transparency = 0.4
				1:
					# Two microscopes.
					for x in [-0.45, 0.45]:
						var dark := m("microscope", Color(0.15, 0.16, 0.18), 0.0, 0.3)
						piece(holder, Vector3(0.18, 0.03, 0.22), Vector3(x, top + 0.015, 0), dark)
						piece(holder, Vector3(0.04, 0.26, 0.04), Vector3(x, top + 0.15, -0.07), dark)
						piece(holder, Vector3(0.12, 0.02, 0.12), Vector3(x, top + 0.12, 0.0), dark)
						tube(holder, 0.022, 0.18, Vector3(x, top + 0.26, -0.02), m("lab_white", Color(0.92, 0.93, 0.92)), -1.0, Vector3(0.4, 0, 0))
				2:
					# A rack of test tubes and a box of slides.
					piece(holder, Vector3(0.6, 0.06, 0.14), Vector3(-0.3, top + 0.1, 0), m("cabinet_wood", Color(0.5, 0.33, 0.2)))
					for i in range(6):
						tube(holder, 0.014, 0.16, Vector3(-0.55 + i * 0.1, top + 0.1, 0), m("liquid%d" % (i % 3), [Color(0.3, 0.6, 0.9), Color(0.9, 0.5, 0.2), Color(0.4, 0.8, 0.4)][i % 3], 0.2))
					piece(holder, Vector3(0.3, 0.08, 0.2), Vector3(0.5, top + 0.04, 0), m("slide_box", Color(0.2, 0.4, 0.65)))
		"art":
			match index % 3:
				0:
					for i in range(6):
						tube(holder, 0.06, 0.1, Vector3(-0.7 + i * 0.28, top + 0.05, (i % 2) * 0.12), m("jar%d" % (i % 4), [Color(0.85, 0.2, 0.2), Color(0.2, 0.45, 0.85), Color(0.95, 0.8, 0.2), Color(0.25, 0.65, 0.35)][i % 4]))
				1:
					# Clay pots drying, a stack of paper.
					for i in range(3):
						tube(holder, 0.09, 0.18 + i * 0.04, Vector3(-0.6 + i * 0.3, top + 0.09 + i * 0.02, 0), m("clay", Color(0.72, 0.45, 0.3)), 0.06 + i * 0.01)
					piece(holder, Vector3(0.5, 0.12, 0.36), Vector3(0.45, top + 0.06, 0), m("paper_stack", Color(0.97, 0.96, 0.92)))
				2:
					# Brushes standing in jars, rolled paper.
					for i in range(2):
						tube(holder, 0.06, 0.14, Vector3(-0.5 + i * 0.25, top + 0.07, 0), m("vase", Color(0.85, 0.88, 0.95)))
						for b in range(4):
							tube(holder, 0.006, 0.24, Vector3(-0.5 + i * 0.25 + (b - 1.5) * 0.015, top + 0.2, 0), m("brush", Color(0.75, 0.6, 0.35)), -1.0, Vector3(0, 0, (b - 1.5) * 0.08))
					for i in range(3):
						tube(holder, 0.04, 0.6, Vector3(0.45, top + 0.04 + i * 0.075, -0.1 + i * 0.05), m("roll%d" % i, [Color(0.95, 0.94, 0.88), Color(0.85, 0.9, 0.95), Color(0.95, 0.88, 0.75)][i]), -1.0, Vector3(0, 0, PI * 0.5))
		"music":
			# Instrument cases and a xylophone.
			if index % 2 == 0:
				piece(holder, Vector3(0.9, 0.06, 0.32), Vector3(-0.3, top + 0.03, 0), m("cabinet_wood", Color(0.5, 0.33, 0.2)))
				for k in range(9):
					piece(holder, Vector3(0.07, 0.025, 0.24 - k * 0.012), Vector3(-0.66 + k * 0.09, top + 0.075, 0), m("bar%d" % (k % 3), [Color(0.85, 0.25, 0.25), Color(0.95, 0.8, 0.2), Color(0.25, 0.5, 0.85)][k % 3]))
				tube(holder, 0.13, 0.06, Vector3(0.55, top + 0.03, 0), m("drum_skin", Color(0.95, 0.94, 0.9)))
			else:
				piece(holder, Vector3(1.0, 0.14, 0.38), Vector3(-0.2, top + 0.07, 0), m("case", Color(0.1, 0.1, 0.1)))
				piece(holder, Vector3(0.36, 0.3, 0.22), Vector3(0.6, top + 0.15, 0), m("case", Color(0.1, 0.1, 0.1)))
		"staff":
			for i in range(8):
				piece(holder, Vector3(0.07, 0.3, 0.26), Vector3(-0.7 + i * 0.08, top + 0.15, 0), m("binder%d" % (i % 4), [Color(0.16, 0.3, 0.55), Color(0.62, 0.16, 0.14), Color(0.2, 0.45, 0.28), Color(0.85, 0.7, 0.3)][i % 4]))
			piece(holder, Vector3(0.36, 0.08, 0.28), Vector3(0.45, top + 0.04, 0), m("paper_tray", Color(0.2, 0.2, 0.22)))
		"infirmary":
			for i in range(4):
				piece(holder, Vector3(0.22, 0.14, 0.16), Vector3(-0.6 + i * 0.3, top + 0.07, 0), m("medicine%d" % (i % 3), [Color(0.95, 0.95, 0.92), Color(0.9, 0.5, 0.3), Color(0.4, 0.6, 0.85)][i % 3]))
			piece(holder, Vector3(0.36, 0.06, 0.26), Vector3(0.55, top + 0.03, 0), m("red_cross", Color(0.85, 0.1, 0.1), 0.2))

# --- Every room ---

func _curtains() -> void:
	var cloth := m("curtain_" + room.kind, {"staff": Color(0.82, 0.76, 0.62), "infirmary": Color(0.9, 0.93, 0.92), "music": Color(0.55, 0.18, 0.2)}.get(room.kind, Color(0.42, 0.62, 0.82)))
	var fold := m("curtain_fold_" + room.kind, (cloth.albedo_color as Color).darkened(0.18))
	var rail := m("curtain_rail", Color(0.75, 0.76, 0.78), 0.0, 0.6)
	# The board (and the infirmary's sign) cover the panes behind them on the teaching wall.
	var covered := 0.0
	if room.kind in ["classroom", "lecture", "computer"]:
		covered = minf(8.0, W - 2.0) * 0.5 + 0.3
	elif room.kind == "infirmary":
		covered = 2.6
	for window in windows:
		var length: float = window[2]
		if window[0] == "front" and absf(window[1]) - length * 0.5 < covered:
			continue
		var holder := anchor(window[0], window[1], 0.08)
		piece(holder, Vector3(length + 1.1, 0.04, 0.04), Vector3(0, 2.86, 0), rail)
		for side in [-1.0, 1.0]:
			# Gathered at the sides of the opening: three folds each.
			for f in range(3):
				var x: float = side * (length * 0.5 + 0.08 + f * 0.13)
				piece(holder, Vector3(0.14, 1.95, 0.03), Vector3(x, 1.86, 0.025 * (f % 2)), cloth if f % 2 == 0 else fold)
		built.append("curtains")

func _by_the_door() -> void:
	if door_wall == "":
		return
	for side: float in [1.0, -1.0]:
		var along: float = door_along + side * 1.35
		if not is_free(door_wall, along, 0.3):
			continue
		var holder := anchor(door_wall, along, 0.12)
		tube(holder, 0.085, 0.5, Vector3(0, 0.55, 0), m("extinguisher", Color(0.78, 0.08, 0.07), 0.0, 0.2))
		tube(holder, 0.03, 0.08, Vector3(0, 0.84, 0), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
		piece(holder, Vector3(0.06, 0.03, 0.18), Vector3(0.05, 0.88, 0.04), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
		piece(holder, Vector3(0.36, 0.22, 0.015), Vector3(0, 1.35, -0.1), m("fire_sign", Color(0.8, 0.1, 0.08)))
		words(holder, "BÌNH CHỮA CHÁY", Vector3(0, 1.35, -0.09), 22, Color(1, 1, 1), 0.0011)
		block_span(door_wall, along - 0.3, along + 0.3)
		built.append("extinguisher")
		break

# --- Classrooms ---

func _classroom(teacher: Array) -> void:
	var board_w := minf(8.0, W - 2.0)
	block_span("front", -board_w * 0.5 - 0.4, board_w * 0.5 + 0.4)
	_teacher_desk(teacher)
	if room.kind != "computer":
		_register(board_w)
	_book_corner()
	_cleaning_corner()
	_speaker()
	_plant()

func _teacher_desk(teacher: Array) -> void:
	if teacher.is_empty():
		return
	var local := to_local(teacher[0][0])
	var desk := at_floor(Vector3(local.x, 0, local.z))
	var top := 0.8
	# Flowers in a vase, books, the class logbook, the chalk box.
	tube(desk, 0.06, 0.2, Vector3(-0.45, top + 0.1, 0.0), m("vase", Color(0.85, 0.88, 0.95)), 0.045)
	for i in range(6):
		var angle := TAU * i / 6.0
		tube(desk, 0.006, 0.18, Vector3(-0.45 + cos(angle) * 0.02, top + 0.27, sin(angle) * 0.02), m("stem", Color(0.2, 0.5, 0.22)))
		ball(desk, 0.035, Vector3(-0.45 + cos(angle) * 0.06, top + 0.37 + (i % 2) * 0.03, sin(angle) * 0.06), m("flower%d" % (i % 3), [Color(0.9, 0.2, 0.25), Color(0.98, 0.82, 0.2), Color(0.95, 0.95, 0.92)][i % 3]))
	for i in range(3):
		piece(desk, Vector3(0.24, 0.04, 0.32), Vector3(0.35, top + 0.02 + i * 0.04, 0.02), m("book%d" % i, [Color(0.62, 0.16, 0.14), Color(0.16, 0.3, 0.55), Color(0.2, 0.45, 0.28)][i]), 0.08 * i)
	piece(desk, Vector3(0.32, 0.03, 0.24), Vector3(0.0, top + 0.015, 0.05), m("logbook", Color(0.12, 0.28, 0.55)))
	piece(desk, Vector3(0.12, 0.05, 0.08), Vector3(0.12, top + 0.025, -0.15), m("chalk_box", Color(0.95, 0.95, 0.92)))
	built.append("teacher_desk")

# The register in chalk at the board's corner: how many in class, how many away.
func _register(board_w: float) -> void:
	var board := anchor("front", 0.0, 0.11)
	var away := 1 if room.number == 103 else 0
	var label := words(board, "Sĩ số: 32\nVắng: %d" % away, Vector3(board_w * 0.5 - 0.95, 2.3, 0.0), 40, CHALK, 0.0048)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	words(board, "Trực nhật: Tổ %d" % (1 + room.number % 4), Vector3(board_w * 0.5 - 1.15, 1.45, 0.0), 30, CHALK, 0.0052)
	built.append("register")

func _book_corner() -> void:
	var spot := place(["back", "left", "right"], 0.95, [-0.6, 0.6, -0.3, 0.3, 0.0, -0.85, 0.85])
	if spot.is_empty():
		return
	var holder := anchor(spot[0], spot[1], 0.24)
	var wood := m("cabinet_wood", Color(0.5, 0.33, 0.2))
	piece(holder, Vector3(1.8, 1.0, 0.46), Vector3(0, 0.5, 0), wood)
	solid(holder, Vector3(1.8, 1.0, 0.46), Vector3(0, 0.5, 0))
	for door in range(3):
		piece(holder, Vector3(0.56, 0.88, 0.01), Vector3(-0.6 + door * 0.6, 0.5, 0.235), m("cabinet_door", Color(0.58, 0.4, 0.25)))
		piece(holder, Vector3(0.02, 0.12, 0.02), Vector3(-0.6 + door * 0.6 + 0.22, 0.55, 0.25), m("steel", Color(0.7, 0.7, 0.72), 0.0, 0.7))
	# Books standing on top, a globe, and the corner's sign over it.
	for i in range(10):
		piece(holder, Vector3(0.05, 0.26 + (i % 3) * 0.03, 0.2), Vector3(-0.8 + i * 0.065, 1.13 + (i % 3) * 0.015, 0), m("spine%d" % (i % 5), BOOK_COLOURS[i % 5]))
	tube(holder, 0.05, 0.12, Vector3(0.6, 1.06, 0), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
	ball(holder, 0.14, Vector3(0.6, 1.26, 0), m("globe", Color(0.25, 0.5, 0.75)))
	piece(holder, Vector3(1.6, 0.3, 0.02), Vector3(0, 1.75, -0.2), m("corner_sign", Color(0.16, 0.36, 0.6)))
	words(holder, "GÓC THƯ VIỆN LỚP", Vector3(0, 1.75, -0.185), 30, Color(1, 1, 1), 0.0018)
	built.append("book_corner")

func _cleaning_corner() -> void:
	if door_wall == "":
		return
	var along := door_along + (1.35 if not is_free(door_wall, door_along - 1.4, 0.4) else -1.35)
	if not is_free(door_wall, along, 0.4):
		along = door_along - 2.2 if is_free(door_wall, door_along - 2.2, 0.4) else door_along + 2.2
	if not is_free(door_wall, along, 0.4):
		return
	block_span(door_wall, along - 0.45, along + 0.45)
	var holder := anchor(door_wall, along, 0.15)
	# Two brooms against the wall, a dustpan, a bucket, the bin.
	for i in range(2):
		var x := -0.25 + i * 0.16
		tube(holder, 0.014, 1.2, Vector3(x, 0.75, 0.02), m("broom_handle", Color(0.75, 0.6, 0.35)), -1.0, Vector3(-0.12, 0, 0.05))
		piece(holder, Vector3(0.22, 0.2, 0.05), Vector3(x + 0.02, 0.1, 0.1), m("broom_head", Color(0.7, 0.58, 0.3)))
	piece(holder, Vector3(0.26, 0.02, 0.22), Vector3(0.12, 0.01, 0.2), m("dustpan", Color(0.2, 0.45, 0.7)))
	tube(holder, 0.13, 0.28, Vector3(0.3, 0.14, 0.25), m("bucket", Color(0.18, 0.5, 0.78)), 0.15)
	model("res://assets/kenney_furniture/trashcan.glb", holder.position + holder.basis * Vector3(0.65, 0, 0.25), 0.55, holder.rotation.y)
	built.append("cleaning")

func _speaker() -> void:
	var spot := place(["front", "left", "right"], 0.2, [0.95, -0.95, 0.9, -0.9], false)
	if spot.is_empty():
		return
	var holder := anchor(spot[0], spot[1], 0.1)
	piece(holder, Vector3(0.3, 0.42, 0.2), Vector3(0, 3.05, 0), m("speaker", Color(0.92, 0.92, 0.9)))
	piece(holder, Vector3(0.24, 0.3, 0.01), Vector3(0, 3.03, 0.1), m("speaker_grille", Color(0.25, 0.25, 0.27)))
	built.append("speaker")

func _plant() -> void:
	var spot := place(["front", "back"], 0.35, [-0.95, 0.95, -0.9, 0.9, -0.8, 0.8], true, true)
	if spot.is_empty():
		return
	var holder := anchor(spot[0], spot[1], 0.4)
	tube(holder, 0.2, 0.4, Vector3(0, 0.2, 0), m("plant_pot", Color(0.62, 0.32, 0.2)), 0.24)
	solid(holder, Vector3(0.45, 0.8, 0.45), Vector3(0, 0.4, 0))
	for i in range(7):
		var angle := TAU * i / 7.0
		ball(holder, 0.16, Vector3(cos(angle) * 0.14, 0.62 + (i % 3) * 0.12, sin(angle) * 0.14), m("leaf%d" % (i % 2), [Color(0.2, 0.5, 0.22), Color(0.28, 0.58, 0.26)][i % 2]))
	built.append("plant")

func _air_conditioner() -> void:
	var spot := place(["left", "right", "back", "front"], 0.55, [0.0, 0.5, -0.5], false)
	if spot.is_empty():
		return
	var holder := anchor(spot[0], spot[1], 0.14)
	piece(holder, Vector3(1.0, 0.3, 0.24), Vector3(0, 3.0, 0), m("aircon", Color(0.95, 0.95, 0.94)))
	piece(holder, Vector3(0.9, 0.04, 0.02), Vector3(0, 2.88, 0.12), m("aircon_vent", Color(0.6, 0.62, 0.64)))
	piece(holder, Vector3(0.06, 0.03, 0.01), Vector3(0.4, 3.08, 0.125), m("led_green", Color(0.2, 0.9, 0.4), 1.5))
	built.append("aircon")

func _lecture() -> void:
	var board_w := minf(8.0, W - 2.0)
	var front := anchor("front", 0.0, 0.0)
	# A screen let down over the board's left half, the projector on the ceiling before it.
	piece(front, Vector3(0.08, 0.08, 2.9), Vector3(-board_w * 0.25, 3.3, 0.45), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6), PI * 0.5)
	piece(front, Vector3(2.8, 1.7, 0.02), Vector3(-board_w * 0.25, 2.35, 0.45), m("screen", Color(0.96, 0.96, 0.97), 0.08))
	piece(front, Vector3(2.9, 0.06, 0.05), Vector3(-board_w * 0.25, 1.48, 0.45), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
	var projector := at_floor(Vector3(-board_w * 0.25, 0, -D * 0.5 + 4.5))
	tube(projector, 0.02, 0.45, Vector3(0, 3.28, 0), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
	piece(projector, Vector3(0.38, 0.12, 0.3), Vector3(0, 3.0, 0), m("projector", Color(0.9, 0.9, 0.9)))
	tube(projector, 0.04, 0.02, Vector3(0, 3.0, -0.16), m("lens", Color(0.2, 0.3, 0.45), 0.6), -1.0, Vector3(PI * 0.5, 0, 0))
	# The podium on the other side of the teacher's desk, a speaker on a stand in each front corner.
	var podium := at_floor(Vector3(board_w * 0.3, 0, -D * 0.5 + 2.0), PI)
	piece(podium, Vector3(0.7, 1.1, 0.5), Vector3(0, 0.55, 0), m("podium", Color(0.42, 0.26, 0.16)))
	solid(podium, Vector3(0.7, 1.1, 0.5), Vector3(0, 0.55, 0))
	piece(podium, Vector3(0.6, 0.3, 0.01), Vector3(0, 0.75, -0.255), m("podium_plate", Color(0.75, 0.62, 0.35)))
	var plate := words(podium, "NEH", Vector3(0, 0.75, -0.262), 48, Color(0.3, 0.18, 0.1), 0.003)
	plate.rotation.y = PI
	for side in [-1.0, 1.0]:
		var stand := at_floor(Vector3(side * (W * 0.5 - 1.0), 0, -D * 0.5 + 1.2))
		tube(stand, 0.02, 1.5, Vector3(0, 0.75, 0), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
		piece(stand, Vector3(0.32, 0.5, 0.28), Vector3(0, 1.7, 0), m("pa_box", Color(0.12, 0.12, 0.13)))
		solid(stand, Vector3(0.4, 1.95, 0.4), Vector3(0, 0.98, 0))
	built.append("lecture")

func _computer() -> void:
	_air_conditioner()
	var spot := place(["back", "left", "right"], 0.35, [0.9, -0.9, 0.8, -0.8])
	if not spot.is_empty():
		var rack := anchor(spot[0], spot[1], 0.35)
		piece(rack, Vector3(0.6, 1.9, 0.6), Vector3(0, 0.95, 0), m("rack", Color(0.1, 0.1, 0.11), 0.0, 0.3))
		solid(rack, Vector3(0.6, 1.9, 0.6), Vector3(0, 0.95, 0))
		for i in range(6):
			piece(rack, Vector3(0.5, 0.06, 0.01), Vector3(0, 0.5 + i * 0.22, 0.305), m("rack_unit", Color(0.22, 0.22, 0.24)))
			piece(rack, Vector3(0.025, 0.02, 0.01), Vector3(0.18, 0.5 + i * 0.22, 0.312), m("led_green", Color(0.2, 0.9, 0.4), 1.5) if i % 2 == 0 else m("led_amber", Color(1.0, 0.7, 0.2), 1.5))
	spot = place(["left", "right", "back"], 0.45, [0.0, -0.5, 0.5, -0.75, 0.75, -0.25, 0.25], false)
	if not spot.is_empty():
		poster(anchor(spot[0], spot[1], 0.02), "NỘI QUY PHÒNG MÁY", Vector3(0, 1.75, 0), Vector2(0.85, 1.15), Color(0.16, 0.36, 0.6))
	built.append("computer")

# --- Art room ---

func _art() -> void:
	var wood := m("easel_wood", Color(0.62, 0.45, 0.28))
	# The still life on a draped stand before the teacher's desk: a cube, a cone, a sphere, a vase.
	var stand := at_floor(Vector3(0, 0, -D * 0.5 + 3.4))
	piece(stand, Vector3(1.0, 0.8, 0.8), Vector3(0, 0.4, 0), m("drape", Color(0.75, 0.2, 0.2)))
	solid(stand, Vector3(1.0, 0.8, 0.8), Vector3(0, 0.4, 0))
	var plaster := m("plaster", Color(0.96, 0.95, 0.92))
	piece(stand, Vector3(0.22, 0.22, 0.22), Vector3(-0.25, 0.91, 0.05), plaster, 0.4)
	tube(stand, 0.12, 0.34, Vector3(0.05, 0.97, -0.12), plaster, 0.0)
	ball(stand, 0.11, Vector3(0.3, 0.91, 0.12), plaster)
	tube(stand, 0.06, 0.26, Vector3(0.32, 0.93, -0.18), m("vase_green", Color(0.25, 0.5, 0.42)), 0.04)
	# Six easels in an arc round it, each with a canvas half done.
	for i in range(6):
		var angle := PI * (0.2 + 0.6 * i / 5.0)
		var stand_at := Vector3(-cos(angle) * 2.6, 0, -D * 0.5 + 3.4 + sin(angle) * 2.6)
		var easel := at_floor(stand_at, atan2(stand_at.x, stand_at.z - (-D * 0.5 + 3.4)))
		for side in [-1.0, 1.0]:
			piece(easel, Vector3(0.04, 1.6, 0.04), Vector3(side * 0.28, 0.8, 0), wood, 0.0).rotation.z = side * 0.08
		# The painter stands on local +Z, looking past the canvas at the still life; the back leg
		# reaches towards it.
		piece(easel, Vector3(0.04, 1.5, 0.04), Vector3(0, 0.72, -0.34), wood).rotation.x = -0.4
		piece(easel, Vector3(0.7, 0.04, 0.08), Vector3(0, 0.78, 0.03), wood)
		piece(easel, Vector3(0.62, 0.5, 0.03), Vector3(0, 1.08, 0.02), m("canvas", Color(0.97, 0.96, 0.92)))
		piece(easel, Vector3(0.3, 0.2, 0.01), Vector3(-0.08 + (i % 3) * 0.05, 1.05, 0.04), m("paint%d" % (i % 4), [Color(0.3, 0.5, 0.75), Color(0.85, 0.55, 0.2), Color(0.35, 0.6, 0.3), Color(0.75, 0.3, 0.35)][i % 4]))
		solid(easel, Vector3(0.7, 1.4, 0.5), Vector3(0, 0.7, -0.12))
	# Pupils' pictures framed along the walls, the exhibition's banner over the back wall.
	var colours := [Color(0.85, 0.6, 0.25), Color(0.3, 0.55, 0.75), Color(0.45, 0.65, 0.35), Color(0.75, 0.35, 0.4), Color(0.55, 0.45, 0.7)]
	var hung := 0
	for wall in ["left", "right", "back"]:
		for t in [-0.7, -0.35, 0.0, 0.35, 0.7]:
			var limit := (W if wall in ["front", "back"] else D) * 0.5 - 1.0
			if not is_free(wall, t * limit, 0.6):
				continue
			block_span(wall, t * limit - 0.6, t * limit + 0.6, false)
			var frame := anchor(wall, t * limit, 0.02)
			piece(frame, Vector3(1.15, 0.88, 0.03), Vector3(0, 1.8, 0), m("frame", Color(0.25, 0.18, 0.12)))
			piece(frame, Vector3(1.03, 0.76, 0.035), Vector3(0, 1.8, 0.002), m("frame_paper", Color(0.96, 0.95, 0.9)))
			piece(frame, Vector3(1.03, 0.3, 0.04), Vector3(0, 1.57, 0.003), m("pic%d" % (hung % 5), colours[hung % 5]))
			piece(frame, Vector3(0.5, 0.22, 0.04), Vector3(-0.2 + (hung % 2) * 0.4, 1.78, 0.004), m("pic%d" % ((hung + 3) % 5), colours[(hung + 3) % 5]))
			ball(frame, 0.11, Vector3(0.3 - (hung % 3) * 0.2, 1.98, 0.02), m("pic%d" % ((hung + 2) % 5), colours[(hung + 2) % 5]))
			hung += 1
	var spot := place(["back", "left", "right"], 0.9)
	if not spot.is_empty():
		var shelf := anchor(spot[0], spot[1], 0.2)
		piece(shelf, Vector3(1.8, 1.4, 0.38), Vector3(0, 0.7, 0), m("cabinet_wood", Color(0.5, 0.33, 0.2)))
		solid(shelf, Vector3(1.8, 1.4, 0.38), Vector3(0, 0.7, 0))
		for level in range(3):
			for j in range(8):
				tube(shelf, 0.05, 0.12, Vector3(-0.75 + j * 0.21, 0.36 + level * 0.42, 0.1), m("jar%d" % ((j + level) % 4), [Color(0.85, 0.2, 0.2), Color(0.2, 0.45, 0.85), Color(0.95, 0.8, 0.2), Color(0.25, 0.65, 0.35)][(j + level) % 4]))
		piece(shelf, Vector3(1.7, 0.3, 0.02), Vector3(0, 2.25, -0.18), m("corner_sign", Color(0.16, 0.36, 0.6)))
		words(shelf, "TRIỂN LÃM TRANH HỌC SINH", Vector3(0, 2.25, -0.165), 28, Color(1, 1, 1), 0.0016)
	built.append("art")

# --- Music room ---

func _music() -> void:
	var stage := 0.2
	var steel := m("steel", Color(0.7, 0.7, 0.72), 0.0, 0.7)
	# The upright piano at the stage's left, its bench before it.
	var piano := at_floor(Vector3(-W * 0.5 + 2.4, stage, -D * 0.5 + 1.15))
	piece(piano, Vector3(1.5, 1.25, 0.6), Vector3(0, 0.625, 0), m("piano", Color(0.06, 0.05, 0.05), 0.0, 0.2))
	solid(piano, Vector3(1.5, 1.25, 0.6), Vector3(0, 0.625, 0))
	piece(piano, Vector3(1.4, 0.04, 0.2), Vector3(0, 0.72, 0.38), m("piano_keys", Color(0.96, 0.96, 0.94)))
	for k in range(20):
		if k % 7 in [2, 6]:
			continue
		piece(piano, Vector3(0.025, 0.03, 0.11), Vector3(-0.66 + k * 0.069, 0.755, 0.33), m("piano", Color(0.06, 0.05, 0.05), 0.0, 0.2))
	piece(piano, Vector3(0.8, 0.45, 0.35), Vector3(0, 0.23, 1.0), m("piano", Color(0.06, 0.05, 0.05), 0.0, 0.2))
	# The drum kit on a rug at the stage's right.
	var kit := at_floor(Vector3(W * 0.5 - 3.0, stage, -D * 0.5 + 1.8), PI)
	rug(kit.position, Vector2(2.2, 1.8), Color(0.45, 0.15, 0.15), Color(0.2, 0.08, 0.08))
	var shell := m("drum_shell", Color(0.7, 0.12, 0.15), 0.0, 0.3)
	var skin := m("drum_skin", Color(0.95, 0.94, 0.9))
	tube(kit, 0.28, 0.4, Vector3(0, 0.3, 0), shell, -1.0, Vector3(PI * 0.5, 0, 0))
	tube(kit, 0.27, 0.41, Vector3(0, 0.3, 0), skin, -1.0, Vector3(PI * 0.5, 0, 0)).scale = Vector3(1, 0.98, 1)
	for drum in [[-0.4, 0.62, 0.3, 0.16], [0.18, 0.75, 0.0, 0.13], [-0.18, 0.75, 0.0, 0.13], [0.55, 0.5, 0.25, 0.2]]:
		tube(kit, drum[3], 0.18, Vector3(drum[0], drum[1], drum[2]), shell)
		tube(kit, drum[3] - 0.01, 0.185, Vector3(drum[0], drum[1], drum[2]), skin)
		tube(kit, 0.012, drum[1] - 0.1, Vector3(drum[0], (drum[1] - 0.1) * 0.5, drum[2]), steel)
	for cymbal in [[-0.65, 1.15, -0.1], [0.75, 1.05, -0.05]]:
		tube(kit, 0.012, cymbal[1], Vector3(cymbal[0], cymbal[1] * 0.5, cymbal[2]), steel)
		tube(kit, 0.22, 0.01, Vector3(cymbal[0], cymbal[1], cymbal[2]), m("brass", Color(0.8, 0.65, 0.3), 0.0, 0.8), 0.04)
	tube(kit, 0.18, 0.45, Vector3(0, 0.22, 0.6), m("stool", Color(0.1, 0.1, 0.1)), 0.16)
	solid(kit, Vector3(1.8, 1.2, 1.4), Vector3(0, 0.6, 0.2))
	# Two guitars on stands and three music stands before the stage.
	for i in range(2):
		var guitar := at_floor(Vector3(-0.9 + i * 0.6, stage, -D * 0.5 + 1.0), 0.0)
		var body_mat := m("guitar%d" % i, [Color(0.78, 0.5, 0.22), Color(0.15, 0.15, 0.18)][i])
		tube(guitar, 0.19, 0.08, Vector3(0, 0.32, 0), body_mat, -1.0, Vector3(PI * 0.5, 0, 0))
		tube(guitar, 0.15, 0.08, Vector3(0, 0.58, 0), body_mat, -1.0, Vector3(PI * 0.5, 0, 0))
		tube(guitar, 0.05, 0.085, Vector3(0, 0.45, 0.005), m("soundhole", Color(0.05, 0.04, 0.03)), -1.0, Vector3(PI * 0.5, 0, 0))
		piece(guitar, Vector3(0.05, 0.55, 0.03), Vector3(0, 0.98, 0), m("neck", Color(0.3, 0.2, 0.12)))
		piece(guitar, Vector3(0.3, 0.02, 0.2), Vector3(0, 0.12, 0.05), steel)
	for i in range(3):
		var music := at_floor(Vector3(-1.2 + i * 1.2, 0, -D * 0.5 + 4.0), PI)
		tube(music, 0.012, 1.1, Vector3(0, 0.55, 0), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
		piece(music, Vector3(0.48, 0.34, 0.01), Vector3(0, 1.15, 0.02), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6)).rotation.x = -0.3
		piece(music, Vector3(0.4, 0.28, 0.005), Vector3(0, 1.16, 0.03), m("sheet", Color(0.97, 0.97, 0.94))).rotation.x = -0.3
	# The stave board and the room's sign over the stage.
	var spot := place(["front", "left", "right"], 1.3, [0.0, -0.3, 0.3, -0.6, 0.6], false)
	if not spot.is_empty():
		var board := anchor(spot[0], spot[1], 0.02)
		piece(board, Vector3(2.6, 1.2, 0.03), Vector3(0, 2.0, 0), m("whiteboard", Color(0.96, 0.97, 0.97)))
		piece(board, Vector3(2.7, 1.3, 0.025), Vector3(0, 2.0, -0.005), m("steel", Color(0.7, 0.7, 0.72), 0.0, 0.7))
		for stave in range(2):
			for line in range(5):
				piece(board, Vector3(2.3, 0.008, 0.035), Vector3(0, 2.38 - stave * 0.55 - line * 0.05, 0), m("ink", Color(0.12, 0.12, 0.14)))
		for note in range(6):
			ball(board, 0.025, Vector3(-0.9 + note * 0.36, 2.2 + (note % 4) * 0.025, 0.02), m("ink", Color(0.12, 0.12, 0.14)))
		words(board, "♪ PHÒNG ÂM NHẠC ♪", Vector3(0, 2.85, 0.02), 40, Color(0.55, 0.18, 0.2), 0.0024)
	# Foam panels on the back wall where it is free.
	var foam := m("foam", Color(0.16, 0.16, 0.2))
	for t in [-0.6, -0.3, 0.0, 0.3, 0.6]:
		var along: float = t * (W * 0.5 - 1.0)
		if not is_free("back", along, 0.5):
			continue
		var panel := anchor("back", along, 0.03)
		for row in range(3):
			for col in range(2):
				piece(panel, Vector3(0.46, 0.46, 0.06), Vector3(-0.24 + col * 0.48, 1.4 + row * 0.48, 0), foam)
	built.append("music")

# --- Labs ---

func _lab() -> void:
	var white := m("lab_white", Color(0.92, 0.93, 0.92))
	var steel := m("steel", Color(0.7, 0.7, 0.72), 0.0, 0.7)
	# The fume hood against a side wall near the front.
	var spot := place(["right", "left"], 0.7, [-0.55, -0.35, 0.0])
	if not spot.is_empty():
		var hood := anchor(spot[0], spot[1], 0.42)
		piece(hood, Vector3(1.3, 0.9, 0.8), Vector3(0, 0.45, 0), white)
		piece(hood, Vector3(1.3, 0.05, 0.82), Vector3(0, 0.92, 0), m("lab_top", Color(0.15, 0.17, 0.18)))
		piece(hood, Vector3(1.3, 1.0, 0.1), Vector3(0, 1.45, -0.35), white)
		piece(hood, Vector3(1.3, 0.35, 0.8), Vector3(0, 2.1, 0), white)
		piece(hood, Vector3(1.2, 0.8, 0.02), Vector3(0, 1.4, 0.38), m("hood_glass", Color(0.7, 0.85, 0.9, 1.0), 0.05)).transparency = 0.6
		for side in [-1.0, 1.0]:
			piece(hood, Vector3(0.05, 1.2, 0.8), Vector3(side * 0.625, 1.5, 0), white)
		piece(hood, Vector3(0.5, 0.06, 0.02), Vector3(0, 2.15, 0.41), m("lab_sign", Color(0.95, 0.7, 0.1)))
		solid(hood, Vector3(1.3, 2.3, 0.8), Vector3(0, 1.15, 0))
	# The sink counter along the back wall.
	spot = place(["back", "left", "right"], 1.1, [0.0, 0.4, -0.4, 0.7, -0.7])
	if not spot.is_empty():
		var counter := anchor(spot[0], spot[1], 0.32)
		piece(counter, Vector3(2.2, 0.86, 0.6), Vector3(0, 0.43, 0), white)
		piece(counter, Vector3(2.25, 0.05, 0.64), Vector3(0, 0.885, 0), m("lab_top", Color(0.15, 0.17, 0.18)))
		solid(counter, Vector3(2.2, 0.9, 0.6), Vector3(0, 0.45, 0))
		for side in [-0.55, 0.55]:
			piece(counter, Vector3(0.45, 0.02, 0.36), Vector3(side, 0.9, 0.04), steel)
			tube(counter, 0.015, 0.3, Vector3(side, 1.05, -0.2), steel)
			piece(counter, Vector3(0.03, 0.03, 0.16), Vector3(side, 1.19, -0.13), steel)
		piece(counter, Vector3(0.3, 0.4, 0.12), Vector3(0, 1.5, -0.25), m("eyewash", Color(0.15, 0.6, 0.3)))
		words(counter, "RỬA MẮT", Vector3(0, 1.5, -0.185), 24, Color(1, 1, 1), 0.0012)
	# The chemicals cabinet: glass doors, bottles of every colour, a warning sign.
	spot = place(["left", "right", "back"], 0.6, [0.4, 0.6, 0.2, -0.2])
	if not spot.is_empty():
		var cabinet := anchor(spot[0], spot[1], 0.26)
		piece(cabinet, Vector3(1.2, 1.9, 0.48), Vector3(0, 0.95, 0), m("cabinet_wood", Color(0.5, 0.33, 0.2)))
		solid(cabinet, Vector3(1.2, 1.9, 0.48), Vector3(0, 0.95, 0))
		for level in range(4):
			for j in range(6):
				var colour: Color = [Color(0.85, 0.2, 0.2), Color(0.2, 0.45, 0.85), Color(0.95, 0.8, 0.2), Color(0.25, 0.7, 0.4), Color(0.6, 0.3, 0.7), Color(0.9, 0.9, 0.85)][(j + level) % 6]
				tube(cabinet, 0.045, 0.2, Vector3(-0.45 + j * 0.18, 0.35 + level * 0.42, 0.12), m("bottle_%s" % colour.to_html(), colour, 0.05), 0.03)
		var glass := piece(cabinet, Vector3(1.14, 1.8, 0.02), Vector3(0, 0.95, 0.25), m("hood_glass", Color(0.7, 0.85, 0.9, 1.0), 0.05))
		glass.transparency = 0.7
		piece(cabinet, Vector3(0.3, 0.3, 0.01), Vector3(0, 2.1, 0.0), m("warning", Color(0.98, 0.78, 0.1)))
		words(cabinet, "⚠", Vector3(0, 2.1, 0.01), 64, Color(0.1, 0.1, 0.1), 0.003)
	# The periodic table and the safety rules where the walls are free.
	spot = place(["front", "left", "right", "back"], 0.95, [0.0, -0.5, 0.5, -0.8, 0.8], false)
	if not spot.is_empty():
		var table := anchor(spot[0], spot[1], 0.02)
		piece(table, Vector3(1.8, 1.05, 0.02), Vector3(0, 1.9, 0), m("poster_paper", Color(0.95, 0.94, 0.88)))
		words(table, "BẢNG TUẦN HOÀN", Vector3(0, 2.34, 0.012), 28, Color(0.16, 0.36, 0.6), 0.0019)
		var groups := [Color(0.95, 0.55, 0.5), Color(0.98, 0.8, 0.45), Color(0.6, 0.8, 0.95), Color(0.65, 0.88, 0.6), Color(0.85, 0.7, 0.95)]
		for row in range(7):
			for col in range(18):
				if row == 0 and col > 0 and col < 17: continue
				if row in [1, 2] and col > 1 and col < 12: continue
				piece(table, Vector3(0.08, 0.1, 0.01), Vector3(-0.79 + col * 0.093, 2.2 - row * 0.115, 0.012), m("element%d" % (col % 5), groups[[0, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4][col]]))
	spot = place(["left", "right", "back", "front"], 0.45, [0.0, -0.5, 0.5, -0.75, 0.75, -0.25, 0.25], false)
	if not spot.is_empty():
		poster(anchor(spot[0], spot[1], 0.02), "AN TOÀN PHÒNG THÍ NGHIỆM", Vector3(0, 1.75, 0), Vector2(0.85, 1.15), Color(0.78, 0.2, 0.1))
	# White coats on hooks by the door.
	if door_wall != "" and is_free(door_wall, door_along + 1.6, 0.45):
		block_span(door_wall, door_along + 1.1, door_along + 2.1)
		var hooks := anchor(door_wall, door_along + 1.6, 0.04)
		piece(hooks, Vector3(0.9, 0.06, 0.04), Vector3(0, 1.85, 0), m("cabinet_wood", Color(0.5, 0.33, 0.2)))
		for i in range(3):
			piece(hooks, Vector3(0.26, 0.95, 0.1), Vector3(-0.3 + i * 0.3, 1.35, 0.06), white)
	built.append("lab")

# --- Staff room ---

func _staff() -> void:
	_air_conditioner()
	# The meeting table between the desks and the bench, chairs round it.
	var table := at_floor(Vector3(0, 0, 2.2 if D >= 16.0 else 1.0))
	piece(table, Vector3(3.6, 0.05, 1.2), Vector3(0, 0.76, 0), m("table_top", Color(0.55, 0.38, 0.24)))
	for corner in [Vector3(-1.65, 0, -0.5), Vector3(1.65, 0, -0.5), Vector3(-1.65, 0, 0.5), Vector3(1.65, 0, 0.5)]:
		piece(table, Vector3(0.06, 0.74, 0.06), corner + Vector3(0, 0.37, 0), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
	piece(table, Vector3(1.2, 0.02, 0.4), Vector3(0, 0.79, 0), m("table_runner", Color(0.2, 0.42, 0.36)))
	tube(table, 0.07, 0.18, Vector3(0, 0.88, 0), m("vase", Color(0.85, 0.88, 0.95)), 0.05)
	for i in range(3):
		ball(table, 0.05, Vector3(-0.03 + i * 0.03, 1.02, 0.01 * i), m("flower%d" % i, [Color(0.9, 0.2, 0.25), Color(0.98, 0.82, 0.2), Color(0.95, 0.95, 0.92)][i]))
	solid(table, Vector3(3.6, 0.8, 1.2), Vector3(0, 0.4, 0))
	for i in range(6):
		var x := -1.2 + (i % 3) * 1.2
		var side := -1.0 if i < 3 else 1.0
		_chair(at_floor(table.position + Vector3(x, 0, side * 0.85), 0.0 if side > 0.0 else PI))
	# Lockers along a free wall, the week's duty board, a water dispenser by the door.
	var spot := place(["back", "left", "right"], 1.5, [0.5, -0.5, 0.0, 0.8, -0.8])
	if not spot.is_empty():
		var lockers := anchor(spot[0], spot[1], 0.24)
		piece(lockers, Vector3(3.0, 1.85, 0.46), Vector3(0, 0.925, 0), m("locker", Color(0.55, 0.6, 0.64), 0.0, 0.4))
		solid(lockers, Vector3(3.0, 1.85, 0.46), Vector3(0, 0.925, 0))
		for i in range(12):
			var col := i % 6
			var row := i / 6
			piece(lockers, Vector3(0.46, 0.86, 0.01), Vector3(-1.25 + col * 0.5, 0.48 + row * 0.9, 0.235), m("locker_door", Color(0.62, 0.67, 0.71), 0.0, 0.4))
			piece(lockers, Vector3(0.12, 0.05, 0.01), Vector3(-1.25 + col * 0.5, 0.75 + row * 0.9, 0.242), m("locker_tag", Color(0.95, 0.95, 0.92)))
			piece(lockers, Vector3(0.02, 0.1, 0.02), Vector3(-1.07 + col * 0.5, 0.5 + row * 0.9, 0.25), m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6))
	spot = place(["front", "left", "right", "back"], 1.1, [0.0, -0.5, 0.5], false)
	if not spot.is_empty():
		var board := anchor(spot[0], spot[1], 0.02)
		piece(board, Vector3(2.2, 1.2, 0.03), Vector3(0, 1.8, 0), m("whiteboard", Color(0.96, 0.97, 0.97)))
		piece(board, Vector3(2.3, 1.3, 0.025), Vector3(0, 1.8, -0.005), m("steel", Color(0.7, 0.7, 0.72), 0.0, 0.7))
		words(board, "LỊCH CÔNG TÁC TUẦN", Vector3(0, 2.28, 0.02), 32, Color(0.16, 0.36, 0.6), 0.0022)
		for row in range(6):
			piece(board, Vector3(2.0, 0.008, 0.035), Vector3(0, 2.12 - row * 0.16, 0), m("ink", Color(0.12, 0.12, 0.14)))
		for col in range(4):
			piece(board, Vector3(0.008, 0.85, 0.035), Vector3(-0.6 + col * 0.45, 1.72, 0), m("ink", Color(0.12, 0.12, 0.14)))
	if door_wall != "" and is_free(door_wall, door_along - 1.5, 0.25):
		block_span(door_wall, door_along - 1.8, door_along - 1.2)
		var water := anchor(door_wall, door_along - 1.5, 0.22)
		piece(water, Vector3(0.32, 1.0, 0.32), Vector3(0, 0.5, 0), m("lab_white", Color(0.92, 0.93, 0.92)))
		tube(water, 0.13, 0.42, Vector3(0, 1.21, 0), m("water_bottle", Color(0.55, 0.78, 0.95), 0.05))
		piece(water, Vector3(0.04, 0.04, 0.05), Vector3(-0.06, 0.8, 0.17), m("led_amber", Color(1.0, 0.3, 0.2), 1.5))
		piece(water, Vector3(0.04, 0.04, 0.05), Vector3(0.06, 0.8, 0.17), m("tap_blue", Color(0.2, 0.4, 0.9)))
		solid(water, Vector3(0.32, 1.4, 0.32), Vector3(0, 0.7, 0))
	built.append("staff")

# A plain office chair: steel legs, a padded seat and back; its back on local +Z.
func _chair(holder: Node3D) -> void:
	var steel := m("steel_dark", Color(0.18, 0.18, 0.2), 0.0, 0.6)
	var pad := m("chair_pad", Color(0.16, 0.24, 0.36))
	for corner in [Vector2(-0.19, -0.19), Vector2(0.19, -0.19), Vector2(-0.19, 0.19), Vector2(0.19, 0.19)]:
		piece(holder, Vector3(0.03, 0.45, 0.03), Vector3(corner.x, 0.225, corner.y), steel)
	piece(holder, Vector3(0.44, 0.06, 0.44), Vector3(0, 0.48, 0), pad)
	for side in [-0.19, 0.19]:
		piece(holder, Vector3(0.03, 0.42, 0.03), Vector3(side, 0.72, 0.2), steel)
	piece(holder, Vector3(0.44, 0.3, 0.05), Vector3(0, 0.8, 0.21), pad)

# --- Infirmary ---

func _infirmary() -> void:
	_air_conditioner()
	var rail := m("curtain_rail", Color(0.75, 0.76, 0.78), 0.0, 0.6)
	var screen := m("bed_curtain", Color(0.7, 0.85, 0.82))
	# A curtain between each pair of beds (beds lie along x by the left wall, 4.5 m apart).
	for row in range(2):
		var z := -D * 0.5 + 3.0 + row * 4.5 + 2.25
		var hold := at_floor(Vector3(-W * 0.5 + 3.0, 0, z))
		piece(hold, Vector3(3.2, 0.04, 0.04), Vector3(0, 2.3, 0), rail)
		for f in range(8):
			piece(hold, Vector3(0.4, 1.7, 0.03), Vector3(-1.4 + f * 0.4, 1.35, 0.03 * (f % 2)), screen)
	# Pillows and folded blankets on the beds.
	for row in range(3):
		var bed := at_floor(Vector3(-W * 0.5 + 3.0, 0, -D * 0.5 + 3.0 + row * 4.5))
		piece(bed, Vector3(0.45, 0.1, 0.75), Vector3(-1.0, 0.86, 0), m("pillow", Color(0.97, 0.97, 0.95)))
		piece(bed, Vector3(0.6, 0.08, 0.9), Vector3(0.75, 0.85, 0), m("blanket", Color(0.45, 0.62, 0.8)))
	# The medicine cabinet with its red cross, the scale, a health poster.
	var spot := place(["right", "back", "left"], 0.55, [0.0, 0.3, -0.3, 0.6], false)
	if not spot.is_empty():
		var cabinet := anchor(spot[0], spot[1], 0.16)
		piece(cabinet, Vector3(1.0, 1.1, 0.3), Vector3(0, 1.6, 0), m("lab_white", Color(0.92, 0.93, 0.92)))
		for level in range(3):
			for j in range(5):
				piece(cabinet, Vector3(0.1, 0.18, 0.08), Vector3(-0.36 + j * 0.18, 1.2 + level * 0.32, 0.06), m("medicine%d" % ((j + level) % 3), [Color(0.95, 0.95, 0.92), Color(0.9, 0.5, 0.3), Color(0.4, 0.6, 0.85)][(j + level) % 3]))
		var glass := piece(cabinet, Vector3(0.96, 1.04, 0.02), Vector3(0, 1.6, 0.16), m("hood_glass", Color(0.7, 0.85, 0.9, 1.0), 0.05))
		glass.transparency = 0.7
		var red := m("red_cross", Color(0.85, 0.1, 0.1), 0.2)
		piece(cabinet, Vector3(0.36, 0.1, 0.02), Vector3(0, 2.35, 0), red)
		piece(cabinet, Vector3(0.1, 0.36, 0.02), Vector3(0, 2.35, 0), red)
	spot = place(["right", "back", "left", "front"], 0.45, [0.0, -0.5, 0.5, -0.75, 0.75, -0.25, 0.25], false)
	if not spot.is_empty():
		poster(anchor(spot[0], spot[1], 0.02), "RỬA TAY ĐÚNG CÁCH", Vector3(0, 1.7, 0), Vector2(0.85, 1.15), Color(0.2, 0.55, 0.45), 6)
	low["right"].append([-D * 0.5 + 5.4, -D * 0.5 + 6.6])
	var scale := at_floor(Vector3(W * 0.5 - 1.2, 0, -D * 0.5 + 6.0))
	piece(scale, Vector3(0.36, 0.06, 0.42), Vector3(0, 0.03, 0), m("lab_white", Color(0.92, 0.93, 0.92)))
	tube(scale, 0.025, 1.4, Vector3(0, 0.75, -0.18), m("steel", Color(0.7, 0.7, 0.72), 0.0, 0.7))
	piece(scale, Vector3(0.25, 0.2, 0.06), Vector3(0, 1.4, -0.16), m("lab_white", Color(0.92, 0.93, 0.92)))
	solid(scale, Vector3(0.4, 1.5, 0.45), Vector3(0, 0.75, 0))
	built.append("infirmary")
