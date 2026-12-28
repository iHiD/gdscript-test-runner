extends "maze.gd"


func greet(name):
	print("hi\t", name)
	return name


func run():
	printraw("a")
	print(greet("x"))
	move()
	prints("b", "c")
	printerr("oops")
