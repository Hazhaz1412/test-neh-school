extends Node3D
# Tuyến 01, the town's public bus: two buses on one loop over the wide roads (never the alleys),
# keeping right like the rest of the traffic, slowing for corners, pulling in at six stops, and
# braking (with a honk if it takes too long) for whatever stands in their lane.
# At a stop E boards the bus waiting there (vé 1$). On board the camera rides behind the bus, the
# clock runs, E rings the bell to get off at the next stop, or steps off at once while it waits.
const BUS := "res://assets/vehicles/town_bus/town_bus.glb"
const HORN := "res://assets/audio/town_horn.wav"
const LINE := "Tuyến 01"
# The loop, road by road: each runs from where it meets the one before to where it meets the next.
const LOOP := ["Đường Cổ Đằng", "Đường Bến Trầu", "Phố Lò Than", "Phố Chợ", "Phố Hàng Cau", "Đường Gò Sậy"]
# A name and a point near the road; kept a few metres off the shops' own doors.
const STOPS := [
	["Bưu Điện · Hẻm 5", Vector2(-150, 2)],
	["Ship Siêu Siêu Tốc · Hẻm 27", Vector2(-22, 0)],
	["Cà Phê Bến Sông", Vector2(58, -64)],
	["Lò Than · Hẻm 12", Vector2(-4, -93)],
	["Phố Chợ · Hẻm 8", Vector2(-84, -58)],
	["Chợ Bến Trầu", Vector2(-82, 66)],
	["Hàng Cau · Hẻm 40", Vector2(-168, 86)],
	["Đường Gò Sậy", Vector2(-228, 46)],
]
const CORNER := 9.0
const STEP := 2.0
const KEEP_RIGHT := 1.6
const CRUISE := 9.0
const TURN_SPEED := 3.4
const ACCEL := 1.4
const BRAKE := 3.0
const DWELL := 9.0
# A bus waits for Peter while he stands at its stop, but not for ever.
const DWELL_MAX := 24.0
const HOLD_REACH := 6.0
const LOOK_AHEAD := 18.0
const FARE := 1
const BUSES := 2
const ORANGE := Color(0.96, 0.55, 0.12)
var world: Node3D
var loop := PackedVector2Array()
var along := PackedFloat32Array()
var length := 0.0
var stops: Array = []
var buses: Array = []
var half_length := 5.0
var aboard := -1
var ring := false
var camera: Camera3D
var orbit := 0.0
var _clock := 0.0
var _saved_layer := 0
var _saved_mask := 0

func setup(town: Node3D) -> void:
	world = town
	name = "TownBus"
	if not _build_loop():
		return
	_build_stops()
	var scene: PackedScene = load(BUS)
	for i in range(BUSES):
		var node: Node3D = scene.instantiate()
		add_child(node)
		var body := _add_body(node)
		var horn := AudioStreamPlayer3D.new()
		horn.stream = load(HORN)
		horn.volume_db = -2.0
		horn.max_distance = 70.0
		node.add_child(horn)
		# Spread round the loop, each waiting at a stop.
		var first: int = (i * stops.size()) / BUSES
		buses.append({"node": node, "body": body, "horn": horn, "at": stops[first].at, "speed": 0.0, "wait": DWELL * (0.4 + 0.3 * i), "held": 0.0, "here": first, "next": first, "blocked": 0.0, "honked": 0.0})
		_place(buses[i])
	camera = Camera3D.new()
	camera.top_level = true
	camera.fov = 70.0
	camera.far = 1100.0
	add_child(camera)

# ---- The loop ----

func _build_loop() -> bool:
	var roads: Array = []
	for road_name in LOOP:
		var road: Dictionary = world.plan.road_named(road_name)
		if road.is_empty():
			push_warning("town_bus: no road %s" % road_name)
			return false
		roads.append(road)
	var count := roads.size()
	var meets: Array[Vector2] = []
	for i in range(count):
		meets.append(_meet(roads[i], roads[(i + 1) % count]))
	var centre := PackedVector2Array()
	for i in range(count):
		var road: Dictionary = roads[i]
		var from: Vector2 = meets[(i + count - 1) % count]
		var to: Vector2 = meets[i]
		var first: int = world.plan._closest_index(road, from)
		var last: int = world.plan._closest_index(road, to)
		var step := 1 if last >= first else -1
		var j := first
		while j != last + step:
			var p: Vector2 = road.path[j]
			if p.distance_to(from) > CORNER and p.distance_to(to) > CORNER:
				centre.append(p)
			j += step
		# Round the corner onto the next road: a curve from CORNER before the meeting point to CORNER after.
		var next_road: Dictionary = roads[(i + 1) % count]
		var after: Vector2 = meets[(i + 1) % count]
		var back := _towards(road, to, from)
		var out := _towards(next_road, to, after)
		var a := to + back * CORNER
		var b := to + out * CORNER
		for k in range(1, 10):
			var t := k / 10.0
			centre.append(a.lerp(to, t).lerp(to.lerp(b, t), t))
	centre = _resample(centre)
	var total := centre.size()
	for k in range(total):
		var tangent := (centre[(k + 3) % total] - centre[(k + total - 3) % total]).normalized()
		loop.append(centre[k] + Vector2(-tangent.y, tangent.x) * KEEP_RIGHT)
	loop.append(loop[0])
	along.resize(loop.size())
	along[0] = 0.0
	for k in range(1, loop.size()):
		along[k] = along[k - 1] + loop[k - 1].distance_to(loop[k])
	length = along[-1]
	return length > 50.0

# Where two roads meet: the closest pair of their points.
func _meet(a: Dictionary, b: Dictionary) -> Vector2:
	var best := INF
	var spot := Vector2.ZERO
	var ap: PackedVector2Array = a.path
	var bp: PackedVector2Array = b.path
	for i in range(ap.size()):
		for j in range(bp.size()):
			var gap := ap[i].distance_squared_to(bp[j])
			if gap < best:
				best = gap
				spot = ap[i].lerp(bp[j], 0.5)
	return spot

# The direction along `road` at `at`, the way that leads towards `goal`.
func _towards(road: Dictionary, at: Vector2, goal: Vector2) -> Vector2:
	var path: PackedVector2Array = road.path
	var i: int = world.plan._closest_index(road, at)
	var a := path[maxi(i - 3, 0)]
	var b := path[mini(i + 3, path.size() - 1)]
	var dir := (b - a).normalized()
	if dir.dot(goal - at) < 0.0:
		dir = -dir
	return dir

# Even STEP-metre spacing round the closed loop.
static func _resample(points: PackedVector2Array) -> PackedVector2Array:
	var even := PackedVector2Array([points[0]])
	var carry := 0.0
	var count := points.size()
	for i in range(count):
		var a := points[i]
		var b := points[(i + 1) % count]
		var piece := a.distance_to(b)
		var t := STEP - carry
		while t <= piece:
			even.append(a.lerp(b, t / piece))
			t += STEP
		carry = piece - (t - STEP)
	if even[-1].distance_to(even[0]) < STEP * 0.5:
		even.remove_at(even.size() - 1)
	return even

func point(distance: float) -> Vector2:
	var d := fposmod(distance, length)
	var i := clampi(along.bsearch(d) - 1, 0, loop.size() - 2)
	return loop[i].lerp(loop[i + 1], clampf(inverse_lerp(along[i], along[i + 1], d), 0.0, 1.0))

func heading(distance: float) -> Vector2:
	return (point(distance + 2.0) - point(distance - 2.0)).normalized()

# ---- Stops ----

func _build_stops() -> void:
	for entry in STOPS:
		var best := 0
		for k in range(loop.size() - 1):
			if loop[k].distance_squared_to(entry[1]) < loop[best].distance_squared_to(entry[1]):
				best = k
		var at: float = along[best]
		var near: Dictionary = world.plan.nearest(loop[best])
		var road: Dictionary = world.plan.roads[near.road] if not near.is_empty() else {"width": 7.0, "walk": 2.0}
		var tangent := heading(at)
		var side := Vector2(-tangent.y, tangent.x)
		# On the pavement, just in from the kerb.
		var out: float = road.width * 0.5 + clampf(road.walk * 0.4, 0.5, 1.2)
		var spot: Vector2 = point(at) + side * (out - KEEP_RIGHT)
		stops.append({"name": entry[0], "at": at, "sign": Vector3(spot.x, world.plan.ground(spot), spot.y)})
	stops.sort_custom(func(a, b): return a.at < b.at)
	for i in range(stops.size()):
		var stop: Dictionary = stops[i]
		var tangent := heading(stop.at)
		_build_stop(stop.sign, atan2(-tangent.y, tangent.x), stop.name)
		world.add_interaction(stop.sign, "Trạm xe buýt %s" % stop.name, board.bind(i))
		stop.entry = world.interactions[-1]

# A solid box round the bus, so nobody walks or rides through it.
func _add_body(node: Node3D) -> AnimatableBody3D:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		var local: AABB = node.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		box = local if first else box.merge(local)
		first = false
	var body := AnimatableBody3D.new()
	var shape := CollisionShape3D.new()
	var cube := BoxShape3D.new()
	cube.size = box.size if not first else Vector3(2.5, 3.0, 10.0)
	shape.shape = cube
	shape.position = box.get_center() if not first else Vector3(0, 1.5, 0)
	body.add_child(shape)
	node.add_child(body)
	half_length = cube.size.z * 0.5
	return body

func _build_stop(at: Vector3, yaw: float, title: String) -> void:
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.45, 0.47, 0.5)
	var orange := StandardMaterial3D.new()
	orange.albedo_color = ORANGE.darkened(0.15)
	var pole := MeshInstance3D.new()
	var rod := CylinderMesh.new()
	rod.top_radius = 0.05
	rod.bottom_radius = 0.05
	rod.height = 2.15
	pole.mesh = rod
	pole.material_override = grey
	add_child(pole)
	pole.global_position = at + Vector3(0, 1.075, 0)
	var plate := MeshInstance3D.new()
	var board_mesh := BoxMesh.new()
	board_mesh.size = Vector3(1.15, 0.62, 0.04)
	plate.mesh = board_mesh
	plate.material_override = orange
	add_child(plate)
	plate.global_position = at + Vector3(0, 2.46, 0)
	plate.rotation.y = yaw
	for face in [0.0, PI]:
		var label := Label3D.new()
		label.text = "TRẠM XE BUÝT\n%s\n%s" % [LINE.to_upper(), title]
		label.font_size = 30
		label.pixel_size = 0.0036
		label.outline_size = 0
		label.double_sided = false
		label.width = 300.0
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
		label.global_position = at + Vector3(0, 2.46, 0) + Vector3(sin(yaw + face), 0, cos(yaw + face)) * 0.025
		label.rotation.y = yaw + face
	# A bench beside the pole.
	var bench := MeshInstance3D.new()
	var seat := BoxMesh.new()
	seat.size = Vector3(1.6, 0.08, 0.45)
	bench.mesh = seat
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.45, 0.32, 0.2)
	bench.material_override = wood
	add_child(bench)
	var along_road := Vector3(cos(yaw), 0, -sin(yaw))
	bench.global_position = at + along_road * 1.3 + Vector3(0, 0.45, 0)
	bench.rotation.y = yaw
	for end in [-0.7, 0.7]:
		var leg := MeshInstance3D.new()
		var post := BoxMesh.new()
		post.size = Vector3(0.06, 0.45, 0.4)
		leg.mesh = post
		leg.material_override = grey
		add_child(leg)
		leg.global_position = at + along_road * (1.3 + end) + Vector3(0, 0.22, 0)
		leg.rotation.y = yaw

# ---- Driving ----

func _place(bus: Dictionary) -> void:
	var here := point(bus.at)
	var ahead := point(bus.at + 3.0) - point(bus.at - 3.0)
	var node: Node3D = bus.node
	node.position = Vector3(here.x, world.plan.ground(here), here.y)
	node.rotation.y = atan2(ahead.x, ahead.y)

func _physics_process(delta: float) -> void:
	if world == null or buses.is_empty():
		return
	for i in range(buses.size()):
		_drive(i, delta)
	var blockers := PackedVector2Array()
	for bus in buses:
		for off in [-half_length, 0.0, half_length]:
			blockers.append(point(bus.at + off))
	if world.traffic != null and "blockers" in world.traffic:
		world.traffic.blockers = blockers
	if aboard >= 0:
		_ride(delta)

func _drive(i: int, delta: float) -> void:
	var bus: Dictionary = buses[i]
	bus.honked = maxf(bus.honked - delta, 0.0)
	if bus.wait > 0.0:
		bus.wait -= delta
		bus.held += delta
		if aboard != i and bus.held < DWELL_MAX and _peter_at(bus.here):
			bus.wait = maxf(bus.wait, 1.0)
		if bus.wait <= 0.0:
			bus.here = -1
			bus.next = (bus.next + 1) % stops.size()
		return
	var to_stop: float = fposmod(stops[bus.next].at - bus.at, length)
	var limit := minf(CRUISE, sqrt(2.0 * BRAKE * 0.8 * to_stop) + 0.3)
	limit = minf(limit, _corner_limit(bus.at))
	var gap := _gap_ahead(i)
	if gap.distance < INF:
		limit = minf(limit, sqrt(2.0 * BRAKE * maxf(gap.distance - 2.0, 0.0)))
		bus.blocked += delta
		if gap.peter and bus.speed < 0.6 and bus.blocked > 1.2 and bus.honked <= 0.0:
			bus.horn.play()
			bus.honked = 6.0
	else:
		bus.blocked = 0.0
	bus.speed = move_toward(bus.speed, limit, (ACCEL if limit > bus.speed else BRAKE * 1.8) * delta)
	var step := minf(bus.speed * delta, to_stop)
	bus.at = fposmod(bus.at + step, length)
	_place(bus)
	if to_stop - step < 0.05:
		bus.speed = 0.0
		bus.wait = DWELL
		bus.held = 0.0
		bus.here = bus.next
		if aboard == i and ring:
			alight.call_deferred()

# Slow enough now to take every bend within reach at TURN_SPEED.
func _corner_limit(at: float) -> float:
	var limit := CRUISE
	var s := 0.0
	while s <= 30.0:
		var bend := absf(heading(at + s).angle_to(heading(at + s + 8.0)))
		var turn := lerpf(CRUISE, TURN_SPEED, clampf(bend / 0.9, 0.0, 1.0))
		limit = minf(limit, sqrt(turn * turn + 2.0 * BRAKE * s))
		s += 4.0
	return limit

# The nearest thing in the lane ahead of bus `i`: Peter, the other bus, the shuttle, a van.
func _gap_ahead(i: int) -> Dictionary:
	var bus: Dictionary = buses[i]
	var forward := heading(bus.at)
	var front := point(bus.at) + forward * half_length
	var found := {"distance": INF, "peter": false}
	var things: Array = []
	if aboard < 0 and world.player != null:
		things.append([Vector2(world.player.global_position.x, world.player.global_position.z), true])
	for j in range(buses.size()):
		if j != i:
			for off in [-half_length, 0.0, half_length]:
				things.append([point(buses[j].at + off), false])
	if world.shuttle != null and world.shuttle.bus != null:
		var shuttle: Node3D = world.shuttle.bus
		var facing := Vector2(sin(shuttle.rotation.y), cos(shuttle.rotation.y))
		var middle := Vector2(shuttle.global_position.x, shuttle.global_position.z)
		for off in [-4.5, 0.0, 4.5]:
			things.append([middle + facing * off, false])
	if world.traffic != null:
		for van in world.traffic.vans:
			if van.node.visible:
				things.append([Vector2(van.node.global_position.x, van.node.global_position.z), false])
	for thing in things:
		var rel: Vector2 = thing[0] - front
		var ahead := rel.dot(forward)
		if ahead > -1.0 and ahead < LOOK_AHEAD and absf(rel.cross(forward)) < 2.3 and ahead < found.distance:
			found = {"distance": maxf(ahead, 0.0), "peter": thing[1]}
	return found

func _peter_at(stop: int) -> bool:
	if stop < 0 or world.player == null:
		return false
	var p: Vector3 = world.player.global_position
	return Vector2(p.x - stops[stop].sign.x, p.z - stops[stop].sign.z).length() < HOLD_REACH

# The bus standing at `stop`, or -1.
func bus_at(stop: int) -> int:
	for i in range(buses.size()):
		if buses[i].here == stop and buses[i].wait > 0.0:
			return i
	return -1

# Roughly how long until a bus pulls in at `stop`, in seconds.
func eta(stop: int) -> float:
	var best := INF
	for bus in buses:
		var gap: float = fposmod(stops[stop].at - bus.at, length)
		var stops_between := 0
		for other in stops:
			var d: float = fposmod(other.at - bus.at, length)
			if d > 0.5 and d < gap - 0.5:
				stops_between += 1
		best = minf(best, gap / (CRUISE * 0.7) + stops_between * DWELL + maxf(bus.wait, 0.0))
	return best

func _process(_delta: float) -> void:
	if world == null or buses.is_empty():
		return
	for i in range(stops.size()):
		var stop: Dictionary = stops[i]
		var here := bus_at(i)
		if here >= 0:
			stop.entry.label = "Lên xe buýt %s · vé %d$ · trạm kế %s" % [LINE, FARE, stops[(i + 1) % stops.size()].name]
		else:
			stop.entry.label = "Trạm %s · %s · xe tới sau ~%d giây" % [stop.name, LINE, ceili(eta(i))]
	if aboard >= 0:
		var bus: Dictionary = buses[aboard]
		var next_name: String = stops[bus.next].name
		var text := "%s · trạm kế: %s\n" % [LINE, next_name]
		if bus.wait > 0.0 and bus.here >= 0:
			text += "E · Xuống ở %s" % stops[bus.here].name
		elif ring:
			text += "Đã bấm chuông · xuống ở %s" % next_name
		else:
			text += "E · Bấm chuông xuống ở %s · chuột: nhìn quanh" % next_name
		world.hud.prompt.text = text

# ---- Riding ----

func board(stop: int) -> void:
	if aboard >= 0 or world.ending or world.story.talking_now():
		return
	var i := bus_at(stop)
	if i < 0:
		world.hud.show_hint("Xe buýt %s chưa tới trạm %s · đợi khoảng %d giây" % [LINE, stops[stop].name, ceili(eta(stop))], 3.5)
		return
	if int(world.story.gear.money) < FARE:
		world.hud.show_hint("Không đủ %d$ tiền vé xe buýt" % FARE, 3.0)
		return
	world.story.pay(-FARE)
	var player: CharacterBody3D = world.player
	if player.riding():
		player.speed = 0.0
		player._park()
	world.phone.lower()
	player.velocity = Vector3.ZERO
	player.enabled = false
	player.visible = false
	_saved_layer = player.collision_layer
	_saved_mask = player.collision_mask
	player.collision_layer = 0
	player.collision_mask = 0
	player.process_mode = Node.PROCESS_MODE_DISABLED
	aboard = i
	ring = false
	orbit = 0.0
	_clock = 0.0
	buses[i].wait = maxf(buses[i].wait, 2.0)
	_aim_camera(1.0)
	camera.make_current()
	world.hud.show_hint("Lên xe %s · vé %d$ · E: bấm chuông xuống" % [LINE, FARE], 4.0)

func _ride(delta: float) -> void:
	var bus: Dictionary = buses[aboard]
	var node: Node3D = bus.node
	world.player.global_position = node.global_position + Vector3(0, 0.6, 0)
	_aim_camera(1.0 - exp(-6.0 * delta))
	_clock += delta
	if _clock >= world.job.seconds_per_minute():
		_clock = 0.0
		world.spend(1)

func _aim_camera(weight: float) -> void:
	var node: Node3D = buses[aboard].node
	var turn := node.global_transform.basis
	var behind := turn * Vector3(sin(orbit), 0, -cos(orbit)).normalized()
	var wanted := node.global_position + behind * 13.0 + Vector3(0, 5.5, 0)
	camera.global_position = camera.global_position.lerp(wanted, weight)
	camera.look_at(node.global_position + Vector3(0, 2.0, 0) - behind * 3.0, Vector3.UP)

func alight() -> void:
	if aboard < 0:
		return
	var bus: Dictionary = buses[aboard]
	var stop: int = bus.here
	if stop < 0:
		return
	aboard = -1
	ring = false
	var player: CharacterBody3D = world.player
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.collision_layer = _saved_layer
	player.collision_mask = _saved_mask
	player.visible = true
	var forward := heading(stops[stop].at)
	var pole: Vector3 = stops[stop].sign
	var off := Vector2(pole.x, pole.z) - forward * 1.2
	player.global_position = Vector3(off.x, world.plan.ground(off) + 0.1, off.y)
	player.velocity = Vector3.ZERO
	# Facing the way the bus goes, to watch it leave.
	player.look_yaw = atan2(forward.x, forward.y) + PI
	player.look_pitch = -0.05
	player.camera.make_current()
	player.enabled = not world.ending
	world.hud.show_hint("Xuống xe ở trạm %s · %s" % [stops[stop].name, world.clock_text()], 4.0)

func _unhandled_input(event: InputEvent) -> void:
	if aboard < 0:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		orbit = clampf(orbit - event.relative.x * 0.004, -2.8, 2.8)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		if world.phone.is_open() or world.story.talking_now():
			return
		var bus: Dictionary = buses[aboard]
		if bus.wait > 0.0 and bus.here >= 0:
			alight()
		elif not ring:
			ring = true
			world.hud.show_hint("Đã bấm chuông · xuống ở %s" % stops[bus.next].name, 2.5)
		get_viewport().set_input_as_handled()

# ---- The paper map (town_hud.gd) ----

func draw_on_map(canvas: Control, centre: Vector2) -> void:
	if loop.size() < 2:
		return
	var line := PackedVector2Array()
	for k in range(0, loop.size(), 3):
		line.append(canvas.to_map(loop[k], centre))
	line.append(canvas.to_map(loop[0], centre))
	canvas.draw_polyline(line, Color(ORANGE, 0.6), 2.5, true)
	for stop in stops:
		var spot: Vector2 = canvas.to_map(Vector2(stop.sign.x, stop.sign.z), centre)
		canvas.draw_rect(Rect2(spot - Vector2(4, 4), Vector2(8, 8)), Color(0.98, 0.95, 0.88))
		canvas.draw_rect(Rect2(spot - Vector2(4, 4), Vector2(8, 8)), ORANGE.darkened(0.25), false, 2.0)
	var font := canvas.get_theme_default_font()
	for bus in buses:
		var at: Vector2 = canvas.to_map(point(bus.at), centre)
		canvas.draw_circle(at, 7.0, ORANGE)
		canvas.draw_arc(at, 7.0, 0.0, TAU, 20, Color(0.30, 0.16, 0.04), 1.5)
		canvas.draw_string(font, at + Vector2(-20, -10), "BUÝT", HORIZONTAL_ALIGNMENT_CENTER, 40, 11, Color(0.42, 0.20, 0.02))
