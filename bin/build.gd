extends SceneTree

# Synopsis:
# Check that main.gd compiles, with bin/check.gd, then write a copy of main.gd that reports each line it runs, with bin/trace.gd.
# Each Godot launch takes about 0.15 s, so both steps share one.

# Arguments:
# Godot's user arguments: the path of main.gd, inside the project folder, the path of the file to write the events to,
# the path of the file to write the error messages to, and the path to write the traced copy to.

# Output:
# Writes an exit code to the file named in EXIT_CODE_FILE, then kills its own process:
# 1 if main.gd doesn't compile, 2 if the traced copy doesn't load, and 0 otherwise.
# Godot takes about 0.1 s to shut down after quit(), and the build has nothing left to do.

# Example:
# EXIT_CODE_FILE=/tmp/exit-code godot --headless --path program -s bin/build.gd -- program/main.gd /tmp/events /tmp/messages program/.worlds-traced/main.gd

const Check := preload("check.gd")
const Trace := preload("trace.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not Check.check(args[0], args[1], args[2]):
		_finish(1)
	elif not Trace.write_traced(args[0], args[3]):
		_finish(2)
	else:
		_finish(0)


func _finish(code: int) -> void:
	var file := FileAccess.open(OS.get_environment("EXIT_CODE_FILE"), FileAccess.WRITE)
	file.store_string(str(code))
	file.close()
	OS.kill(OS.get_process_id())
