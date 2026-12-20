extends Node
# Side quests given by people in the street (nhiệm vụ phụ): whoever has one wears a blue "?"
# (quest_marker.gd). Talking to them offers it; taken, it goes into the phone's Ghi chú and is
# followed at once (town_world.gd quest_lines), and the "?" moves to whoever it leads to next.
# Small everyday errands, no part of the case. The lines are drafts until the story is written.
# Each step is one of:
#   {"to": cast id or "giver", "label", "lines"}  talk to someone (the last step pays);
#   {"find": place id, "side", "label", "found"}   pick something up lying in the street.
# Progress lives in the save (night_gear.gd) under "side_quests": {id: step index, or -1 = done}.
const Person := preload("res://scripts/town/town_person.gd")
const Marker := preload("res://scripts/quest_marker.gd")
const DONE := -1
const QUESTS := {
	"letter": {
		"title": "Lá thư gửi nhầm",
		"giver": "hoa",
		"offer": [["Cô Hoa", "Cậu ơi, có lá thư gửi nhầm sang bưu điện, đề tên Anh Phúc ở quán phở. Cô không rời quầy được, cậu đưa hộ cô nhé?"]],
		"steps": [
			{"to": "phuc", "label": "Đưa thư cho Anh Phúc", "goal": "Đưa lá thư cho Anh Phúc · Quán phở",
				"lines": [["Anh Phúc", "Thư của anh à? Ờ đúng rồi, gửi nhầm hoài. Cảm ơn em, cầm chút tiền uống nước nhé."]]}],
		"reward": 5},
	"bananas": {
		"title": "Nải chuối cho Bác Lực",
		"giver": "mai",
		"offer": [["Chị Mai", "Em ơi, Bác Lực ở quán trà đá đặt nải chuối mà chị chưa mang qua được. Em tiện đường mang giúp chị nha?"]],
		"steps": [
			{"to": "luc", "label": "Đưa nải chuối cho Bác Lực", "goal": "Mang nải chuối tới quán trà đá của Bác Lực",
				"lines": [["Bác Lực", "Chuối của chị Mai đây à. Cảm ơn cháu. Tiền công đây, ngồi làm ly trà đá đã."]]}],
		"reward": 3},
	"keys": {
		"title": "Chùm chìa khóa bị rơi",
		"giver": "kid",
		"offer": [["Cô Năm", "Con ơi, cô làm rơi chùm chìa khóa nhà đâu đó quanh chợ Bến Trầu. Mắt cô kém, tìm hoài không thấy. Con tìm giúp cô với!"]],
		"steps": [
			{"find": "market", "side": -4.5, "label": "Nhặt chùm chìa khóa", "goal": "Tìm chùm chìa khóa quanh Chợ Bến Trầu",
				"found": "Nhặt được chùm chìa khóa có móc hình con cá."},
			{"to": "giver", "label": "Trả chìa khóa cho Cô Năm", "goal": "Mang chùm chìa khóa về cho Cô Năm · trước tiệm Bà Sáu",
				"lines": [["Cô Năm", "Đúng nó rồi! Cô cảm ơn con nhiều lắm. Cầm ít tiền mua nước uống nhé."]]}],
		"reward": 4},
}
# The one giver who is not in town_story.gd's cast.
const KID := {"name": "Cô Năm", "look": "Female_Adult_05", "place": "shop", "side": 2.6}
var world: Node3D
var story: Node
var entries := {}       # quest id -> its interaction in world.interactions
var kid: Node3D
var items := {}         # quest id -> the thing lying in the street

func setup(town: Node3D) -> void:
	world = town
	story = town.story
	name = "SideQuests"
	kid = _spawn_kid()
	refresh()

func _spawn_kid() -> Node3D:
	var lot: Dictionary = world.plan.place_lot(KID.place)
	if lot.is_empty():
		return null
	var normal: Vector2 = lot.normal
	var along := Vector2(-normal.y, normal.x)
	var at: Vector2 = lot.front - normal * 0.9 + along * KID.side
	var body: Node3D = Person.new()
	body.look = KID.look
	body.height = 1.58
	body.motion = "idle"
	world.add_child(body)
	body.global_position = Vector3(at.x, world.plan.ground(at), at.y)
	body.rotation.y = atan2(-normal.x, -normal.y)
	body.add_to_group("quest_npc")
	return body

func progress() -> Dictionary:
	if not story.gear.has("side_quests") or not story.gear.side_quests is Dictionary:
		story.gear.side_quests = {}
	return story.gear.side_quests

# Not taken yet (-2), on step n, or DONE.
func state(id: String) -> int:
	return int(progress().get(id, -2))

func person(who: String, quest: Dictionary) -> Node3D:
	if who == "giver":
		who = quest.giver
	if who == "kid":
		return kid
	return story.people.get(who)

func _spot(quest_id: String, step: Dictionary) -> Vector3:
	if step.has("find"):
		return _item(quest_id, step).global_position
	var body := person(step.to, QUESTS[quest_id])
	return body.global_position if body != null else Vector3.ZERO

# Keeps each quest's interaction where its next step is, with the right words.
func refresh() -> void:
	for id in QUESTS:
		var quest: Dictionary = QUESTS[id]
		var at := state(id)
		var entry: Dictionary = entries.get(id, {})
		if at == DONE or person(quest.giver, quest) == null:
			if items.has(id):
				items[id].visible = false
			if not entry.is_empty():
				world.interactions.erase(entry)
				entries.erase(id)
			continue
		var where: Vector3
		var label: String
		if at < 0:
			where = person(quest.giver, quest).global_position
			label = "Nói chuyện · %s (nhiệm vụ phụ)" % _name(quest.giver)
		else:
			var step: Dictionary = quest.steps[at]
			where = _spot(id, step)
			label = step.label
		if items.has(id) and (at < 0 or not quest.steps[at].has("find")):
			items[id].visible = false
		if entry.is_empty():
			world.add_interaction(where, label, act.bind(id), true)
			entries[id] = world.interactions.back()
		else:
			entry.position = where
			entry.label = label

func _name(who: String) -> String:
	if who == "kid":
		return KID.name
	return story.CAST[who].name if story.CAST.has(who) else who

func act(id: String) -> void:
	var quest: Dictionary = QUESTS[id]
	var at := state(id)
	if at < 0:
		_open(quest.giver, quest)
		story._lines(quest.offer.slice(0, quest.offer.size() - 1), func():
			var last: Array = quest.offer.back()
			story.view.show_line(last[0], last[1], [{"text": "Nhận việc", "action": _accept.bind(id)}, {"text": "Để sau", "action": story.close}]))
		return
	var step: Dictionary = quest.steps[at]
	if step.has("find"):
		items[id].visible = false
		_advance(id)
		world.hud.show_hint(step.found, 5.0)
		return
	_open(step.to if step.to != "giver" else quest.giver, quest)
	story._lines(step.lines, func():
		story.close()
		_advance(id))

func _open(who: String, quest: Dictionary) -> void:
	if who == "giver":
		who = quest.giver
	if who == "kid":
		story.open_custom(KID.name, KID.look)
	else:
		story._open(who)

func _accept(id: String) -> void:
	story.close()
	progress()[id] = 0
	story.pay(0)
	refresh()
	world.hud.show_hint("Nhận nhiệm vụ phụ · %s · đã ghi vào Ghi chú (Tab)" % QUESTS[id].title, 6.0)

func _advance(id: String) -> void:
	var quest: Dictionary = QUESTS[id]
	var next := state(id) + 1
	if next >= quest.steps.size():
		progress()[id] = DONE
		story.pay(int(quest.reward))
		world.hud.show_hint("Xong nhiệm vụ phụ · %s · +%d$" % [quest.title, quest.reward], 6.0)
	else:
		progress()[id] = next
		story.pay(0)
	refresh()

# Something to pick up, lying by a place's front; made the first time it is wanted.
func _item(id: String, step: Dictionary) -> Node3D:
	if items.has(id):
		items[id].visible = true
		return items[id]
	var lot: Dictionary = world.plan.place_lot(step.find)
	var normal: Vector2 = lot.normal
	var along := Vector2(-normal.y, normal.x)
	var at: Vector2 = lot.front - normal * 1.2 + along * float(step.get("side", 0.0))
	var holder := Node3D.new()
	holder.name = "SideQuestItem_%s" % id
	world.add_child(holder)
	holder.global_position = Vector3(at.x, world.plan.ground(at), at.y)
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.86, 0.68, 0.3)
	brass.metallic = 0.8
	brass.roughness = 0.3
	brass.emission_enabled = true
	brass.emission = Color(0.9, 0.7, 0.3)
	brass.emission_energy_multiplier = 0.35
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.03
	torus.outer_radius = 0.045
	ring.mesh = torus
	ring.material_override = brass
	ring.position.y = 0.02
	holder.add_child(ring)
	for i in range(3):
		var key := MeshInstance3D.new()
		var blade := BoxMesh.new()
		blade.size = Vector3(0.016, 0.006, 0.09)
		key.mesh = blade
		key.material_override = brass
		key.position = Vector3(-0.02 + i * 0.02, 0.012, 0.08)
		key.rotation.y = -0.4 + i * 0.4
		holder.add_child(key)
	items[id] = holder
	return holder

# Quest lines for town_world.quest_lines(): one for each quest under way.
func lines() -> Array:
	var made: Array = []
	for id in QUESTS:
		var at := state(id)
		if at < 0:
			continue
		var step: Dictionary = QUESTS[id].steps[at]
		made.append({"id": "sq_" + id, "title": QUESTS[id].title, "kind": "side", "goal": {"text": step.goal, "position": _spot(id, step)}})
	return made

# Done ones, for Ghi chú's "Đã xong".
func finished() -> Array:
	var made: Array = []
	for id in QUESTS:
		if state(id) == DONE:
			made.append({"id": "sq_" + id, "kind": "side", "title": QUESTS[id].title, "text": "Đã nhận %d$" % QUESTS[id].reward, "done": true})
	return made

# Who wears a blue "?": the giver of a quest not taken yet, then whoever (or whatever) is next.
func marks() -> Array:
	var made: Array = []
	for id in QUESTS:
		var quest: Dictionary = QUESTS[id]
		var at := state(id)
		if at == DONE:
			continue
		if at < 0:
			var giver := person(quest.giver, quest)
			if giver != null:
				made.append({"node": giver, "kind": "side"})
			continue
		var step: Dictionary = quest.steps[at]
		if step.has("find"):
			made.append({"node": _item(id, step), "kind": "side", "height": 0.55})
		else:
			var body := person(step.to, quest)
			if body != null:
				made.append({"node": body, "kind": "side"})
	return made
