extends Node
# Đêm 2's phone (Tab), the same phone as by day: the group's chat in Tili, where the others,
# waiting outside the school, text Peter as the night goes (cement_night.group_text), and Ghi chú
# with tonight's goal. Single player only: cement_night is never played online.
const Phone := preload("res://scripts/home/home_phone.gd")
const Notes := preload("res://scripts/home/phone/phone_notes.gd")
const GROUP := "nhom"
var night: Node
var phone: Control
var notes: Control

func setup(cement: Node) -> void:
	night = cement
	name = "NightPhone"
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	phone = Phone.new()
	layer.add_child(phone)
	phone.date_text = "Đêm 2 · Trường THPT NEH"
	phone.dismiss_requested.connect(toggle)
	notes = Notes.new()
	phone.install_app("notes", notes)
	notes.build()
	notes.track_requested.connect(func(_id: String) -> void: _fill_notes())
	notes.opened.connect(_fill_notes)
	phone.add_thread(GROUP, "Nhóm 4 đứa", "4 thành viên", Color(0.36, 0.52, 0.62), "N")

func _process(_delta: float) -> void:
	if phone == null:
		return
	phone.clock_label.text = night.clock_text()
	if phone.is_open() and phone.app == "notes":
		_fill_notes()

func _fill_notes() -> void:
	var text: String = night.goal()
	var help: String = night.hint_text()
	if help != "":
		text += "\n" + help
	notes.set_quests([{"id": "night", "kind": "main", "title": "Đêm 2 · Trường THPT NEH", "text": text}], "night")

func is_open() -> bool:
	return phone != null and phone.is_open()

func toggle() -> void:
	if not is_open() and (night.ui_open() or night.locks_player()):
		return
	phone.toggle()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if is_open() else Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_TAB:
		toggle()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE and is_open():
		toggle()
		get_viewport().set_input_as_handled()

# A message from someone in the group, buzzing in the pocket (a banner while the phone is away).
func text(sender: String, words: String) -> void:
	phone.receive(GROUP, "%s: %s" % [sender, words])
