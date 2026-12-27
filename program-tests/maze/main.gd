extends "maze.gd"


func run():
	move()
	if can_move():
		turn_left()
	else:
		turn_right()
	print("finished")
