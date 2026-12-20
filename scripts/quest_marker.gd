extends Label3D
# The "?" over the head of someone with a quest for the player: yellow for the main quest, blue
# for a side quest. It always faces the camera, bobs a little and shows through nothing (no depth
# test off: a wall still hides it), and keeps its size readable from across the street.
const MAIN := Color(1.0, 0.8, 0.16)
const SIDE := Color(0.3, 0.68, 1.0)
const BOB := 0.07
var kind := "main":
	set(value):
		kind = value
		modulate = MAIN if value == "main" else SIDE
var base_height := 2.1
# Who it floats over; it follows them (it is not their child, so their scale does not touch it).
var target: Node3D
var _clock := 0.0

func _init() -> void:
	text = "?"
	font = preload("res://scripts/day/school_ui.gd").sign_font(800)
	font_size = 120
	pixel_size = 0.0042
	outline_size = 26
	outline_modulate = Color(0.08, 0.06, 0.02, 0.9)
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	fixed_size = false
	shaded = false
	double_sided = true
	no_depth_test = false
	modulate = MAIN
	visibility_range_end = 60.0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _process(delta: float) -> void:
	_clock += delta
	if target == null or not is_instance_valid(target):
		return
	visible = target.is_visible_in_tree()
	global_position = target.global_position + Vector3(0, base_height + sin(_clock * 2.6) * BOB, 0)

# How high over someone's feet the mark floats: over the head, lower for those sitting.
static func head_height(person: Node) -> float:
	var tall: float = person.get("height") if person.get("height") != null else 1.7
	var sitting: bool = str(person.get("motion")) in ["sit", "fold"]
	return tall * (0.78 if sitting else 1.0) + 0.42
