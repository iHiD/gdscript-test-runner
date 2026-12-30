extends SceneTree

# Synopsis:
# Check that main.gd compiles, with bin/check.gd.

# Arguments:
# Godot's user arguments: the path of main.gd, inside the project folder, the path of the file to write the events to,
# and the path of the file to write the error messages to.

# Output:
# Writes 0 to the file named in EXIT_CODE_FILE if main.gd compiles, and 1 otherwise, then kills its own process.
# Godot takes about 0.1 s to shut down after quit(), and the build has nothing left to do.

# Example:
# EXIT_CODE_FILE=/tmp/exit-code godot --headless --path program -s bin/build.gd -- program/main.gd /tmp/events /tmp/messages

const Check := preload("check.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_finish(0 if Check.check(args[0], args[1], args[2]) else 1)


func _finish(code: int) -> void:
	var file := FileAccess.open(OS.get_environment("EXIT_CODE_FILE"), FileAccess.WRITE)
	file.store_string(str(code))
	file.close()
	OS.kill(OS.get_process_id())
