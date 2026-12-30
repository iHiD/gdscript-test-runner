#!/usr/bin/env bash

# Synopsis:
# Prepare a GDScript program once, before it runs: check that main.gd compiles, with bin/build.gd.

# Arguments:
# $1: path to the folder that holds main.gd

# Output:
# If main.gd doesn't compile, the script sends the runner's features and one @error_raised for each error on the calls pipe,
# prints each error to stderr as `main.gd:<line>: <message>`, and exits with 1.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if (( $# != 1 )) || [[ -z "$1" ]]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/"
    exit 1
fi

bin_dir=$(cd "$(dirname "$0")" && pwd)
program_dir="${1%/}"

export XDG_CONFIG_HOME=/tmp/config
export XDG_DATA_HOME=/tmp/local/share
export XDG_CACHE_HOME=/tmp/cache
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME"

# A failed build runs no program, so the build sends the features itself.
source "${bin_dir}/features.sh"

events=$(mktemp)
messages=$(mktemp)
EXIT_CODE_FILE=$(mktemp)
export EXIT_CODE_FILE

# bin/build.gd writes its exit code to EXIT_CODE_FILE and kills its own process, which saves Godot's shutdown.
# It runs in the background so that Bash prints no "Killed" line.
godot --headless --no-header --path "$program_dir" -s "${bin_dir}/build.gd" -- "${program_dir}/main.gd" "$events" "$messages" > /dev/null 2>&1 &
wait $! 2>/dev/null
exit_code=$?
if [[ -s "$EXIT_CODE_FILE" ]]; then
    exit_code=$(<"$EXIT_CODE_FILE")
fi

if (( exit_code != 0 )); then
    cat "$messages" >&2
    if [[ -n "${INTEROP_CALLS:-}" ]]; then
        { (IFS=$'\t'; printf '@launched\t%s\n' "${features[*]}"); cat "$events"; } > "${INTEROP_CALLS}"
    fi
fi
rm "$events" "$messages" "$EXIT_CODE_FILE"
exit "$exit_code"
