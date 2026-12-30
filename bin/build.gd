extends SceneTree

# Synopsis:
# Write a copy of main.gd that reports each line it runs, with bin/trace.gd.

# Arguments:
# Godot's user arguments: the path of main.gd, then the path to write the copy to.

# Output:
# Writes 0 to the file named in EXIT_CODE_FILE if the copy loads without errors, and 1 otherwise, then kills its own process.
# Godot takes about 0.1 s to shut down after quit(), and the build has nothing left to do.

# Example:
# EXIT_CODE_FILE=/tmp/exit-code godot --headless --path program -s bin/build.gd -- program/main.gd program/.worlds-traced/main.gd

const Trace := preload("trace.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_finish(0 if Trace.write_traced(args[0], args[1]) else 1)


func _finish(code: int) -> void:
	var file := FileAccess.open(OS.get_environment("EXIT_CODE_FILE"), FileAccess.WRITE)
	file.store_string(str(code))
	file.close()
	OS.kill(OS.get_process_id())
