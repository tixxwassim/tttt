class_name Interactable
extends Node3D
## Base class for anything the player can use. The player scans the
## "interactable" group and calls these four methods (the Vehicle implements
## the same four methods by duck typing).

var interact_range: float = 2.7


func _enter_tree() -> void:
	add_to_group("interactable")


func interact_point() -> Vector3:
	return global_position


func get_range() -> float:
	return interact_range


func get_prompt() -> String:
	return ""


func interact(_player: Node) -> void:
	pass
