extends "maze.gd"


func pick(arr, i):
	return arr[i]


func run():
	move()
	print("before")
	var a = pick([1, 2], 5)
	move()
