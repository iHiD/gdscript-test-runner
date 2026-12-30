extends RefCounted

# Synopsis:
# Check that main.gd compiles, and write an @error_raised event for each error Godot finds in it.
# bin/build.gd calls check(), so the check needs no Godot launch of its own.

# Arguments:
# The path of main.gd, inside the project folder, the path of the file to write the events to,
# and the path of the file to write the error messages to.

# Output:
# Returns true if main.gd compiles, and false otherwise.
# For each error it also writes the line `main.gd:<line>: <message>` to the messages file.

# Example:
# preload("check.gd").check("/solution/main.gd", "/tmp/events", "/tmp/messages")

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


static func check(main_path: String, events_path: String, messages_path: String) -> bool:
	var source := FileAccess.get_file_as_string(main_path)
	var line_count := source.split("\n").size()
	var copy_path := main_path.get_base_dir().path_join(".worlds-check.gd")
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

	var events := FileAccess.open(events_path, FileAccess.WRITE)
	var messages := FileAccess.open(messages_path, FileAccess.WRITE)
	for error in found:
		var message: String = error[1].trim_prefix("Parse Error: ").trim_prefix("Compile Error: ")
		messages.store_line("main.gd:%d: %s" % [error[0], message])
		var kind := "compile" if parsed else "syntax"
		events.store_line("\t".join(["@error_raised", kind, str(error[0]) if error[0] > 0 else "", "", _escape(message), "file", "main.gd"]))
	events.close()
	messages.close()
	return found.is_empty()


static func _escape(text: String) -> String:
	return text.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r")
