extends Control
# Ghi chú: the quests the player has taken on, as a notes app keeps a list. Main quests (a yellow
# "?", the same mark the person giving it wears) above side quests (blue), then what is done.
# One quest at most is followed: its goal is the one on the main screen, with the compass and the
# route. Tapping a quest's button follows it; tapping the followed one stops following.
# The scene hands the list in with set_quests() and hears `track_requested(id)` ("" = none).
const Kit := preload("res://scripts/home/phone/phone_kit.gd")
const Marker := preload("res://scripts/quest_marker.gd")
const PAGE := Color(0.99, 0.97, 0.9)
const PAPER_LINE := Color(0.9, 0.86, 0.74)
const TOP_SPACE := 54
signal track_requested(id: String)
signal opened
var list_box: VBoxContainer
var count_label: Label
var quests: Array = []
var done: Array = []
var tracked := ""
var _shown_key := ""

func build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var paper := Panel.new()
	paper.add_theme_stylebox_override("panel", Kit.box(PAGE))
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(paper)
	var title := Kit.text("Nhiệm vụ", 30, Kit.INK, self, true)
	title.position = Vector2(20, TOP_SPACE + 22)
	count_label = Kit.text("", 13, Kit.GREY, self)
	count_label.position = Vector2(22, TOP_SPACE + 62)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(12, TOP_SPACE + 88)
	scroll.size = Vector2(376, 680)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	list_box = VBoxContainer.new()
	list_box.custom_minimum_size.x = 370
	list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(list_box)
	visibility_changed.connect(func():
		if visible:
			opened.emit())

# `items`: {id, kind ("main" or "side"), title, text}; `finished`: the same, for what is done.
func set_quests(items: Array, followed: String, finished: Array = []) -> void:
	var key := "%s|%s|%s" % [JSON.stringify(items), followed, JSON.stringify(finished)]
	if key == _shown_key:
		return
	_shown_key = key
	quests = items
	done = finished
	tracked = followed
	_refresh()

func _refresh() -> void:
	if list_box == null:
		return
	for child in list_box.get_children():
		child.queue_free()
	var mains := quests.filter(func(q: Dictionary) -> bool: return q.kind == "main")
	var sides := quests.filter(func(q: Dictionary) -> bool: return q.kind != "main")
	count_label.text = "%d nhiệm vụ đang nhận · theo dõi tối đa 1" % quests.size()
	_section("NHIỆM VỤ CHÍNH", mains, "Chưa có nhiệm vụ chính.")
	_section("NHIỆM VỤ PHỤ", sides, "Chưa nhận nhiệm vụ phụ nào. Tìm người có dấu ? xanh trên đầu.")
	if not done.is_empty():
		_heading("ĐÃ XONG")
		for item in done:
			var row := _card(item, false)
			row.modulate.a = 0.55
			list_box.add_child(row)

func _heading(words: String) -> void:
	var label := Kit.text(words, 12, Kit.GREY, list_box, true)
	label.custom_minimum_size.y = 26
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM

func _section(words: String, items: Array, empty: String) -> void:
	_heading(words)
	if items.is_empty():
		Kit.wrapped(empty, 13, Kit.GREY, list_box, 360)
		return
	for item in items:
		list_box.add_child(_card(item, true))

func _card(item: Dictionary, can_follow: bool) -> Control:
	var following: bool = can_follow and item.id == tracked
	var colour: Color = Marker.MAIN if item.kind == "main" else Marker.SIDE
	var card := PanelContainer.new()
	var style := Kit.box(Color(1, 1, 1, 0.85) if not following else colour.lerp(Color.WHITE, 0.82), 12, 1 if not following else 2, PAPER_LINE if not following else colour)
	style.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var mark := Kit.avatar(colour, "?" if not item.get("done", false) else "✓", 30)
	mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(mark)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	Kit.wrapped(item.title, 16, Kit.INK, column, 230, true)
	if str(item.get("text", "")) != "":
		Kit.wrapped(item.text, 13, Color(0.32, 0.32, 0.35), column, 230)
	if can_follow:
		var button := Button.new()
		button.text = "Đang theo dõi ✓" if following else "Theo dõi"
		button.custom_minimum_size = Vector2(0, 30)
		button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		button.add_theme_font_size_override("font_size", 13)
		var face := Kit.box(colour if following else Color(0.94, 0.92, 0.86), 15)
		face.content_margin_left = 14
		face.content_margin_right = 14
		for state in ["normal", "hover", "pressed", "focus"]:
			button.add_theme_stylebox_override(state, face)
		button.add_theme_color_override("font_color", Color.WHITE if following else Kit.INK)
		button.add_theme_color_override("font_hover_color", Color.WHITE if following else Kit.INK)
		button.pressed.connect(func(): track_requested.emit("" if following else str(item.id)))
		column.add_child(button)
	return card
