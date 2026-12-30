extends RefCounted

# Synopsis:
# Write a copy of main.gd with a call to the world's line tracer in front of each statement.
# Every call goes on the line of its statement, so every line keeps its number.
# bin/build.gd calls write_traced(), so the tracer needs no Godot launch of its own.

# Arguments:
# The path of main.gd, then the path to write the copy to.
# The copy has to be inside the project folder, next to the world's files, so that it can be loaded to check it.

# Output:
# Returns true if the copy loads without errors, and false otherwise.

# Example:
# preload("trace.gd").write_traced("/solution/main.gd", "/solution/.worlds-traced/main.gd")

# The calls look like this, for line 7 of a function with the variables `steps` and `i`:
#   _trace_line(7, ["steps", "i"], [steps, i]); move()
# `elif` and `while` take the call in their condition, as `while _trace_condition(...) and steps < 3:`.
# A loop's body starts with a call that sends the loop's own line again, with the loop's variable.
# A function's first statement sends its parameters, and the first blank line after a function sends the changes of its last line.

const IDENTIFIER := "[A-Za-z_][A-Za-z_0-9]*"

var _lines: PackedStringArray
var _masked: PackedStringArray
var _starts: Array = []
var _closed: Array = []
var _ends: PackedInt32Array
# Text to put into each line, as [column, order, text]. Text put at the same column goes in the order it was added.
var _inserts := {}
var _order := 0

var _members: Array = []
var _static_members: Array = []

var _first_word := RegEx.create_from_string("^(" + IDENTIFIER + ")")
var _var_name := RegEx.create_from_string("^(?:@" + IDENTIFIER + "(?:\\([^)]*\\))?\\s+)*(static\\s+)?var\\s+(" + IDENTIFIER + ")")
var _declared := RegEx.create_from_string("^\\s*(?:var|const)\\s+(" + IDENTIFIER + ")")
var _binding := RegEx.create_from_string("\\bvar\\s+(" + IDENTIFIER + ")")
var _word_func := RegEx.create_from_string("\\bfunc\\b")


static func write_traced(main_path: String, copy_path: String) -> bool:
	var source := FileAccess.get_file_as_string(main_path)
	var file := FileAccess.open(copy_path, FileAccess.WRITE)
	file.store_string(new().rewrite(source))
	file.close()

	var errors := Errors.new()
	OS.add_logger(errors)
	var script: Script = load(ProjectSettings.localize_path(copy_path))
	OS.remove_logger(errors)
	return script != null and errors.count == 0


class Errors:
	extends Logger

	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1


func rewrite(source: String) -> String:
	_lines = source.split("\n")
	_scan()
	_find_members()
	_walk()
	for index in _inserts:
		var line: String = _lines[index]
		var inserts: Array = _inserts[index]
		inserts.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] > b[1]))
		for insert in inserts:
			line = line.insert(insert[0], insert[2])
		_lines[index] = line
	return "\n".join(_lines)


# Masks strings and comments so that brackets, colons and words can be found without reading them,
# and works out which lines start a statement and where each statement ends.
func _scan() -> void:
	_masked = PackedStringArray()
	_starts = []
	_closed = []
	var depth := 0
	var quote := ""
	var continued := false
	for line in _lines:
		_starts.append(depth == 0 and quote == "" and not continued)
		continued = false
		var masked := ""
		var i := 0
		while i < line.length():
			var c := line[i]
			if quote != "":
				if c == "\\":
					masked += "xx"
					i += 2
				elif line.substr(i, quote.length()) == quote:
					masked += quote
					i += quote.length()
					quote = ""
				else:
					masked += "x"
					i += 1
				continue
			if c == "#":
				masked += " ".repeat(line.length() - i)
				break
			if c == "\"" or c == "'":
				quote = c.repeat(3) if line.substr(i, 3) == c.repeat(3) else c
				masked += quote
				i += quote.length()
				continue
			if c in "([{":
				depth += 1
			elif c in ")]}":
				depth = max(0, depth - 1)
			elif c == "\\" and line.substr(i + 1).strip_edges() == "":
				continued = true
			masked += c
			i += 1
		if quote.length() == 1:
			quote = ""
		_masked.append(masked.left(line.length()))
		if masked.strip_edges() == "" and _starts[-1]:
			_starts[-1] = false
		_closed.append(depth == 0 and quote == "" and not continued)
	# A statement runs on until a line ends outside brackets and strings, with no backslash.
	_ends = PackedInt32Array()
	_ends.resize(_lines.size())
	for index in _lines.size():
		var last := index
		while last + 1 < _lines.size() and not _closed[last]:
			last += 1
		_ends[index] = last


func _text(index: int) -> String:
	var parts := PackedStringArray()
	for i in range(index, _ends[index] + 1):
		parts.append(_masked[i])
	return "\n".join(parts).strip_edges()


func _indent(index: int) -> String:
	var line: String = _lines[index]
	return line.left(line.length() - line.strip_edges(true, false).length())


func _find_members() -> void:
	for index in _lines.size():
		if _starts[index] and _indent(index) == "":
			var found := _var_name.search(_text(index))
			if found:
				_members.append(found.get_string(2))
				if found.get_string(1) != "":
					_static_members.append(found.get_string(2))


# The place of a character in the statement that starts on `index`, as [line, column], from its place in _text().
func _place(index: int, offset: int) -> Array:
	var line := index
	var column := offset + _indent(index).length()
	while column > _masked[line].length() and line < _ends[index]:
		column -= _masked[line].length() + 1
		line += 1
	return [line, column]


func _insert(place: Array, text: String) -> void:
	if not _inserts.has(place[0]):
		_inserts[place[0]] = []
	_inserts[place[0]].append([place[1], _order, text])
	_order += 1


# The first colon outside brackets at or after `from`, which ends a block's header.
func _header_colon(text: String, from: int = 0) -> int:
	var depth := 0
	for i in range(from, text.length()):
		var c := text[i]
		if c in "([{":
			depth += 1
		elif c in ")]}":
			depth -= 1
		elif c == ":" and depth == 0:
			return i
	return -1


func _split_outside_brackets(text: String, separator: String) -> PackedStringArray:
	var parts := PackedStringArray()
	var depth := 0
	var start := 0
	for i in text.length():
		var c := text[i]
		if c in "([{":
			depth += 1
		elif c in ")]}":
			depth -= 1
		elif c == separator and depth == 0:
			parts.append(text.substr(start, i - start))
			start = i + 1
	parts.append(text.substr(start))
	return parts


func _parameters(text: String) -> Array:
	var names: Array = []
	var open := text.find("(")
	var depth := 0
	var close := -1
	for i in range(open, text.length()):
		if text[i] in "([{":
			depth += 1
		elif text[i] in ")]}":
			depth -= 1
			if depth == 0:
				close = i
				break
	for part in _split_outside_brackets(text.substr(open + 1, close - open - 1), ","):
		var found := _first_word.search(part.strip_edges())
		if found:
			names.append(found.get_string(1))
	return names


func _call(function: String, line: int, names: Array, extra: String = "") -> String:
	var quoted := PackedStringArray()
	for name in names:
		quoted.append("\"" + name + "\"")
	return "%s(%d, [%s], [%s]%s)" % [function, line + 1, ", ".join(quoted), ", ".join(names), extra]


# The variables in scope inside the innermost block: the script's own members, then the function's locals.
# A local hides a member of the same name, and the names of `last` go at the end.
func _scope(blocks: Array, last: Array = []) -> Array:
	var function_at := 0
	for i in blocks.size():
		if blocks[i]["kind"] == "func":
			function_at = i
	var names: Array = []
	names.append_array(_static_members if blocks[function_at]["static"] else _members)
	for i in range(function_at, blocks.size()):
		names.append_array(blocks[i]["locals"])
	names.append_array(last)
	var unique: Array = []
	for i in range(names.size() - 1, -1, -1):
		if names[i] not in unique:
			unique.push_front(names[i])
	return unique


func _walk() -> void:
	var blocks: Array = [{"indent": -1, "kind": "class", "locals": []}]
	for index in _lines.size():
		if not _starts[index]:
			continue
		var indent := _indent(index).length()
		while blocks[-1]["indent"] >= indent:
			_close(blocks.pop_back(), index)
		var text := _text(index)
		var top: Dictionary = blocks[-1]
		for block in blocks:
			if block["kind"] == "func":
				block["last"] = _ends[index]
		var kind: String = top["kind"]
		if kind == "skip":
			continue
		if kind == "class":
			_class_statement(blocks, index, text)
			continue

		var function: Dictionary = {}
		for block in blocks:
			if block["kind"] == "func":
				function = block
		if indent == function.get("body_length", indent):
			function["body_indent"] = _indent(index)
			function["body_length"] = indent
			function["last_word"] = ""
		var found := _first_word.search(text)
		var word := found.get_string(1) if found else ""
		if indent == function["body_length"]:
			function["last_word"] = word
		if text.begins_with("@"):
			continue
		var names := _scope(blocks)
		var start := [index, indent]

		if kind == "match":
			var bindings: Array = []
			for binding in _binding.search_all(text.substr(0, max(_header_colon(text), 0))):
				bindings.append(binding.get_string(1))
			blocks.append({"indent": indent, "kind": "pattern", "locals": bindings})
			_inline_body(index, text, _header_colon(text), _call("_trace_line", index, _scope(blocks)))
			continue

		var first: bool = function["first"]
		function["first"] = false
		if top.get("loop", -1) >= 0:
			_insert(start, _call("_trace_loop", top["loop"], _scope(blocks, top["locals"]), ", %d" % top["locals"].size()) + "; ")
			top["loop"] = -1
		if first:
			_insert(start, _call("_trace_function", index, names, ", %d" % function["locals"].size()) + "; ")

		match word:
			"elif":
				_insert(_place(index, 4), " " + _call("_trace_condition", index, names) + " and")
				blocks.append({"indent": indent, "kind": "block", "locals": []})
			"else":
				blocks.append({"indent": indent, "kind": "block", "locals": []})
				_inline_body(index, text, _header_colon(text), _call("_trace_line", index, names))
			"while":
				_insert(_place(index, 5), " " + _call("_trace_condition", index, names) + " and")
				blocks.append({"indent": indent, "kind": "block", "locals": []})
			"for":
				if not first:
					_insert(start, _call("_trace_line", index, names) + "; ")
				var in_at := text.find(" in ")
				var loop_names: Array = []
				for part in text.substr(3, in_at - 3).split(","):
					var name := _first_word.search(part.strip_edges())
					if name:
						loop_names.append(name.get_string(1))
				var block := {"indent": indent, "kind": "block", "locals": loop_names, "loop": index}
				blocks.append(block)
				var colon := _header_colon(text, in_at)
				if _inline_body(index, text, colon, _call("_trace_loop", index, _scope(blocks, loop_names), ", %d" % loop_names.size())):
					block["loop"] = -1
			"match":
				if not first:
					_insert(start, _call("_trace_line", index, names) + "; ")
				blocks.append({"indent": indent, "kind": "match", "locals": []})
			_:
				if not first:
					_insert(start, _call("_trace_line", index, names) + "; ")
				for part in _split_outside_brackets(text, ";"):
					var declared := _declared.search(part)
					if declared:
						top["locals"].append(declared.get_string(1))
				if text.ends_with(":"):
					# A lambda's body has its own variables, so it isn't traced.
					var lambda := word != "if" and _word_func.search(text) != null
					blocks.append({"indent": indent, "kind": "skip" if lambda else "block", "locals": []})
	while blocks.size() > 1:
		_close(blocks.pop_back(), _lines.size())


func _class_statement(blocks: Array, index: int, text: String) -> void:
	var is_static := text.begins_with("static ")
	var rest := text.substr(7).strip_edges() if is_static else text
	if rest.begins_with("func ") or rest.begins_with("func("):
		var parameters := _parameters(text)
		var colon := _header_colon(text, text.find(")") + 1)
		var block := {"indent": _indent(index).length(), "kind": "func", "locals": parameters, "static": is_static, "first": true, "last": _ends[index]}
		if _inline_body(index, text, colon, _call("_trace_function", index, _scope([block]), ", %d" % parameters.size())):
			return
		blocks.append(block)
	elif text.ends_with(":"):
		blocks.append({"indent": _indent(index).length(), "kind": "skip", "locals": []})


# Puts a call after a header's colon when the block's body is on the same line. Returns whether it did.
func _inline_body(index: int, text: String, colon: int, call: String) -> bool:
	if colon < 0 or text.substr(colon + 1).strip_edges() == "":
		return false
	_insert(_place(index, colon + 1), " " + call + ";")
	return true


# Sends the changes of a function's last line from the first blank line after it.
func _close(block: Dictionary, next: int) -> void:
	if block["kind"] != "func" or not block.has("body_indent") or block["last_word"] == "return":
		return
	var names := _scope([block])
	var quoted := PackedStringArray()
	for name in names:
		quoted.append("\"" + name + "\"")
	var call: String = "%s_trace_end([%s], [%s])" % [block["body_indent"], ", ".join(quoted), ", ".join(names)]
	for index in range(block["last"] + 1, min(next, _lines.size())):
		if _lines[index].strip_edges() == "":
			_lines[index] = call
			return
	if next >= _lines.size():
		_lines.append(call)
