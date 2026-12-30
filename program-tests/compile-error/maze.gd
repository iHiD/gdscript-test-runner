extends "interop.gd"


func move() -> void:
	exec_interop("move", [])


func turn_left() -> void:
	exec_interop("turn_left", [])


func turn_right() -> void:
	exec_interop("turn_right", [])


func can_move() -> bool:
	return exec_interop("can_move", []) == "true"
