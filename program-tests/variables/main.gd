extends "maze.gd"


func walk(steps):
	for i in range(steps):
		move()
	var done = "walked"
	return done


func run():
	var result = walk(2)
	var names = []
	names.append("a")
	names.append("b")
