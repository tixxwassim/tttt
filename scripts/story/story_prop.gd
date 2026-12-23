class_name StoryProp
extends Interactable
## Generic story interactable (light switch, wardrobe, desk, generator...). When used it emits
## GameState.prop_used(event); story_director.gd decides what happens.

var prompt_key: String = ""
var event: String = ""
var point: Vector3 = Vector3.ZERO     # local offset of the interaction point
var enabled: bool = true
var one_shot: bool = false


func setup(d: Dictionary) -> void:
	prompt_key = str(d.get("prompt", ""))
	event = str(d.get("event", ""))
	point = d.get("point", Vector3.ZERO)
	one_shot = bool(d.get("one_shot", false))
	interact_range = float(d.get("range", 2.6))


func interact_point() -> Vector3:
	return global_transform * point


func get_prompt() -> String:
	return Loc.t(prompt_key) if enabled else ""


func interact(_p: Node) -> void:
	if not enabled:
		return
	if one_shot:
		enabled = false
	GameState.prop_used.emit(event)
