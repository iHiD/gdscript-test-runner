#!/usr/bin/env bash

# Synopsis:
# Run a GDScript program once.
# The program is the script main.gd in the passed-in folder, and it extends SceneTree or MainLoop.

# Arguments:
# $1: path to the folder that holds main.gd

# Output:
# The program's output goes to stdout and stderr, and the script exits with the program's exit code.
# GDScript has no call that ends a program at once, because quit() waits for the current function to return.
# A program that has to stop at once writes its exit code to the file named in EXIT_CODE_FILE and kills its own process.
# The script then exits with that code.

# Example:
# ./bin/run-program.sh path/to/program/folder/

if (( $# != 1 )) || [[ -z "$1" ]]; then
    echo "usage: ./bin/run-program.sh path/to/program/folder/"
    exit 1
fi

features=(tests.results_per_test programs.stdout)

# bin/build-program.sh writes a copy of the program that reports each line it runs.
program_dir="${1%/}"
if [[ -f "${program_dir}/.worlds-traced/main.gd" ]]; then
    program_dir="${program_dir}/.worlds-traced"
    features+=(programs.executed_lines)
fi

# The world's interop.gd reads this to know what to send.
export WORLDS_FEATURES="${features[*]}"

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    (IFS=$'\t'; printf '@launched\t%s\n' "${features[*]}") >&9
fi

# Create Godot directories
export XDG_CONFIG_HOME=/tmp/config
export XDG_DATA_HOME=/tmp/local/share
export XDG_CACHE_HOME=/tmp/cache

mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME"

EXIT_CODE_FILE=$(mktemp)
export EXIT_CODE_FILE

# The program runs in the background so that Bash prints no "Killed" line when the program kills itself.
godot --headless --no-header --path "$program_dir" -s main.gd <&0 &
wait $! 2>/dev/null
exit_code=$?

if [[ -s "$EXIT_CODE_FILE" ]]; then
    exit_code=$(<"$EXIT_CODE_FILE")
fi
rm "$EXIT_CODE_FILE"

exit "$exit_code"
