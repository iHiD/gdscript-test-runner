extends SceneTree

# Synopsis:
# Check that main.gd compiles, and write an @error_raised event for each error Godot finds in it.

# Arguments:
# Godot's user arguments: the path of main.gd, inside the project folder, then the path of the file to write the events to.

# Output:
# Exits with 0 if main.gd compiles, and with 1 otherwise.
# For each error it also prints `main.gd:<line>: <message>`.

# Example:
# godot --headless --path program -s bin/check.gd -- program/main.gd events.txt

# Godot calls every error in a script a "Parse Error", whether the parser or the analyser found it.
# If the parser fails, Godot reports its first error and doesn't analyse the script.
# So the check loads a copy of main.gd with one more function, which always fails to analyse.
# If that function's error is among the errors, the parser succeeded and every other error is a compile error.
# If it isn't, the one error is a syntax error.
const SENTINEL := "\n\nfunc _worlds_check() -> void:\n\t_worlds_check_has_no_such_function()\n"


class Errors:
	extends Logger

	var found := []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT and file.ends_with("/.worlds-check.gd"):
			found.append([line, rationale if rationale != "" else code])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var source := FileAccess.get_file_as_string(args[0])
	var line_count := source.split("\n").size()
	var copy_path: String = args[0].get_base_dir().path_join(".worlds-check.gd")
	var copy := FileAccess.open(copy_path, FileAccess.WRITE)
	copy.store_string(source + SENTINEL)
	copy.close()

	var errors := Errors.new()
	OS.add_logger(errors)
	load(ProjectSettings.localize_path(copy_path))
	OS.remove_logger(errors)
	DirAccess.remove_absolute(copy_path)

	var parsed := false
	var lines_seen := {}
	var found := []
	for error in errors.found:
		if error[0] > line_count:
			parsed = true
		elif error[0] > 0 and not lines_seen.has(error[0]):
			# Godot can report one mistake twice in other words, so each line keeps its first error.
			lines_seen[error[0]] = true
			found.append(error)
	if found.is_empty() and not errors.found.is_empty() and not parsed:
		found.append(errors.found[0])

	var events := PackedStringArray()
	for error in found:
		var message: String = error[1].trim_prefix("Parse Error: ").trim_prefix("Compile Error: ")
		print("main.gd:%d: %s" % [error[0], message])
		var kind := "compile" if parsed else "syntax"
		events.append("\t".join(["@error_raised", kind, str(error[0]) if error[0] > 0 else "", "", _escape(message), "file", "main.gd"]))
	var file := FileAccess.open(args[1], FileAccess.WRITE)
	for event in events:
		file.store_line(event)
	file.close()
	quit(1 if found else 0)


static func _escape(text: String) -> String:
	return text.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r")
