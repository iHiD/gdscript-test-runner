extends SceneTree

# FileAccess refuses to open a named pipe, so a shell passes the lines on.
# It sends each line it reads from Godot to the calls pipe, and sends the reply back.
const RELAY := """
exec 3>"$INTEROP_CALLS" 4<"$INTEROP_REPLIES"
while IFS= read -r call; do
	printf '%s\\n' "$call" >&3
	IFS= read -r reply <&4
	printf '%s\\n' "$reply"
done
"""

static var _relay: FileAccess


# A script error ends only the function it happened in, and Godot carries on with the caller.
# This stops the program at the first one, as other languages do.
class ScriptErrors:
	extends Logger

	var stop: Callable

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			stop.call(1)


# GDScript has no call that ends a program at once: quit() waits for the current function to return.
# So the exit code goes into the file named by the test runner's script, and the process kills itself.
static func _stop(code: int) -> void:
	var path := OS.get_environment("EXIT_CODE_FILE")
	if path != "":
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_string(str(code))
			file.close()
	OS.kill(OS.get_process_id())


static func _caller_line() -> int:
	for frame in get_stack():
		if frame["source"].ends_with("/main.gd"):
			return frame["line"]
	return 0


func exec_interop(name: String, args: Array = []) -> String:
	var fields: Array[String] = [name, str(_caller_line())]
	for arg in args:
		fields.append(str(arg))
	_relay.store_line("\t".join(fields))
	_relay.flush()

	var reply := _relay.get_line()
	var status := reply.get_slice("\t", 0)
	if status == "done":
		_stop(0)
	if status != "ok":
		_stop(1)
	return reply.substr(status.length() + 1)


# A whole number comes back as an int, and any other number as a float.
func to_number(reply: String) -> Variant:
	return reply.to_int() if reply.is_valid_int() else reply.to_float()


func _initialize() -> void:
	var errors := ScriptErrors.new()
	errors.stop = _stop
	OS.add_logger(errors)

	_relay = OS.execute_with_pipe("/bin/sh", ["-c", RELAY])["stdio"]
	exec_interop("program_started")

	if not has_method("run"):
		printerr("main.gd has no run() function.")
		_stop(1)
	call("run")
	quit()
