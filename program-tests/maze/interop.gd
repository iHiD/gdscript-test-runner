extends SceneTree

# FileAccess refuses to open a named pipe, so a shell passes the lines on.
# One cat sends everything Godot writes to the calls pipe, and another sends every reply back.
# Events need no reply, so they pass through with the calls and stay in order.
const RELAY := """
cat <"$INTEROP_REPLIES" &
cat >"$INTEROP_CALLS"
kill $! 2>/dev/null
"""

# A runner turns on what it supports by listing it, such as "programs.stdout_per_line programs.structured_errors".
static var _features := OS.get_environment("WORLDS_FEATURES").split(" ", false)
static var _relay: FileAccess
static var _events := PackedStringArray()

# Counts everything the program sends, so the line tracer can tell whether anything happened since a line started.
static var _sent := 0


# A script error ends only the function it happened in, and Godot carries on with the caller.
# This stops the program at the first one, as other languages do.
# A logger can't reach this script's static functions, so it calls them through these.
class Hooks:
	extends Logger

	var printed: Callable
	var failed: Callable

	func _log_message(message: String, error: bool) -> void:
		if not error:
			printed.call(message)

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			failed.call(rationale if rationale != "" else code, script_backtraces)


static func _printed(message: String) -> void:
	if "programs.stdout_per_line" not in _features:
		_sent += 1
		return
	var frames := _main_frames(Engine.capture_script_backtraces(false))
	if frames:
		_send(["@stdout_written", str(frames[0][0]), _escape(message)])


static func _failed(message: String, backtraces: Array[ScriptBacktrace]) -> void:
	if "programs.structured_errors" in _features:
		var frames := _main_frames(backtraces)
		_send(["@error_raised", "runtime", str(frames[0][0]) if frames else "", "", _escape(message), "file", "main.gd"])
		for frame in frames:
			_send(["@error_frame_added", str(frame[0]), "main.gd", frame[1]])
	_stop(1)


# The line and function of each frame in main.gd, most recent first.
static func _main_frames(backtraces: Array[ScriptBacktrace]) -> Array:
	var frames := []
	for backtrace in backtraces:
		for i in backtrace.get_frame_count():
			if backtrace.get_frame_file(i).ends_with("/main.gd"):
				frames.append([backtrace.get_frame_line(i), backtrace.get_frame_function(i)])
	return frames


static func _escape(text: String) -> String:
	return text.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r")


# Events wait here and go out with the next call, which saves a write for each one.
static func _send(fields: PackedStringArray) -> void:
	_events.append("\t".join(fields))
	_sent += 1


static func _flush() -> void:
	if _relay and not _events.is_empty():
		_events.append("")
		_relay.store_string("\n".join(_events))
		_relay.flush()
		_events.clear()


# GDScript has no call that ends a program at once: quit() waits for the current function to return.
# So the exit code goes into the file named by the test runner's script, and the process kills itself.
static func _stop(code: int) -> void:
	_flush()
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
	var fields: PackedStringArray = [name, str(_caller_line())]
	for arg in args:
		fields.append(str(arg))
	_send(fields)
	_flush()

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


# The test runner's line tracer puts calls to these in front of the statements of a copy of main.gd.
# Each call passes the line and the variables in scope there, and the tracer sends what changed since the last line of the same function.

const _LINE_LIMIT := 10000
const _VALUE_LIMIT := 200

static var _tracing := true
static var _lines_started := 0

# For each depth of the stack, counted by _depth() from inside each _trace_ function: the line that started last, the values it saw, and the count of events sent when it started.
static var _frame_lines := PackedInt32Array()
static var _frame_values := []
static var _frame_sent := PackedInt32Array()


static func _depth() -> int:
	var backtraces := Engine.capture_script_backtraces(false)
	var depth: int = backtraces[0].get_frame_count() if backtraces else 0
	if _frame_lines.size() <= depth:
		_frame_lines.resize(depth + 1)
		_frame_values.resize(depth + 1)
		_frame_sent.resize(depth + 1)
	return depth


# Strings are shown in quotes, and everything else as print() shows it.
static func _show(value: Variant) -> String:
	var text := var_to_str(value) if value is String or value is StringName else str(value)
	if text.length() > _VALUE_LIMIT:
		text = text.left(_VALUE_LIMIT) + "…"
	return _escape(text)


static func _changed(old: Dictionary, name: String, value: Variant) -> bool:
	if not old.has(name):
		return true
	var before: Variant = old[name]
	var now: Variant = _copy(value)
	return typeof(before) != typeof(now) or before != now


# What the tracer keeps of a value to compare it with later.
# It keeps no object or function, so that nothing lives longer than the program would let it.
static func _copy(value: Variant) -> Variant:
	if value is Array or value is Dictionary:
		return str(value)
	if value is Object or value is Callable:
		return [str(value)]
	return value


# Sends the changes that the frame's last line made to the first `count` names, then starts `line`.
# A line that starts again with nothing sent in between, such as a loop that fits on one line, is sent once.
static func _step(depth: int, line: int, names: Array, values: Array, count: int) -> Dictionary:
	var old: Dictionary = _frame_values[depth] if _frame_values[depth] else {}
	var quiet := _frame_lines[depth] == line and _frame_sent[depth] == _sent
	var last := str(_frame_lines[depth])
	for i in count:
		if _changed(old, names[i], values[i]):
			_send(["@variable_changed", last, names[i], _show(values[i])])
	if not quiet:
		_lines_started += 1
		if _lines_started > _LINE_LIMIT:
			_tracing = false
			_send(["@lines_stopped", str(line)])
			return {}
		_send(["@line_started", str(line)])
	var seen := {}
	for i in names.size():
		seen[names[i]] = _copy(values[i])
	_frame_lines[depth] = line
	_frame_values[depth] = seen
	return old


# A statement is about to run.
static func _trace_line(line: int, names: Array, values: Array) -> void:
	if _tracing:
		var depth := _depth()
		_step(depth, line, names, values, names.size())
		_frame_sent[depth] = _sent


# A condition of `elif` or `while` is about to run. It is true, so `_trace_condition(...) and condition` keeps the condition's value.
static func _trace_condition(line: int, names: Array, values: Array) -> bool:
	if _tracing:
		var depth := _depth()
		_step(depth, line, names, values, names.size())
		_frame_sent[depth] = _sent
	return true


# A function's first statement is about to run. Its parameters are the last `parameter_count` names, and count as set on that line.
static func _trace_function(line: int, names: Array, values: Array, parameter_count: int) -> void:
	if not _tracing:
		return
	var depth := _depth()
	_frame_lines[depth] = 0
	_frame_values[depth] = {}
	_step(depth, line, names, values, 0)
	if not _tracing:
		return
	for i in range(names.size() - parameter_count, names.size()):
		_send(["@variable_changed", str(line), names[i], _show(values[i])])
	_frame_sent[depth] = _sent


# A loop's body is about to run again. The last `loop_count` names are the loop's variables, which its own line sets.
static func _trace_loop(line: int, names: Array, values: Array, loop_count: int) -> void:
	if not _tracing:
		return
	var depth := _depth()
	var old := _step(depth, line, names, values, names.size() - loop_count)
	if not _tracing:
		return
	for i in range(names.size() - loop_count, names.size()):
		if _changed(old, names[i], values[i]):
			_send(["@variable_changed", str(line), names[i], _show(values[i])])
	_frame_sent[depth] = _sent


# A function is about to fall off its end, so the changes its last line made are sent now.
static func _trace_end(names: Array, values: Array) -> void:
	if not _tracing:
		return
	var depth := _depth()
	var old: Dictionary = _frame_values[depth] if _frame_values[depth] else {}
	var last := str(_frame_lines[depth])
	for i in names.size():
		if _changed(old, names[i], values[i]):
			_send(["@variable_changed", last, names[i], _show(values[i])])


func _initialize() -> void:
	var hooks := Hooks.new()
	hooks.printed = _printed
	hooks.failed = _failed
	OS.add_logger(hooks)

	_relay = OS.execute_with_pipe("/bin/sh", ["-c", RELAY])["stdio"]
	exec_interop("program_started")

	if not has_method("run"):
		printerr("main.gd has no run() function.")
		_stop(1)
	call("run")
	_flush()
	_frame_values.clear()
	quit()
