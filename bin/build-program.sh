#!/usr/bin/env bash

# Synopsis:
# Prepare a GDScript program once, before it runs: check that main.gd compiles.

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
errors=$(godot --headless --no-header --path "$program_dir" -s "${bin_dir}/check.gd" -- "${program_dir}/main.gd" "$events" 2> /dev/null)
exit_code=$?
if (( exit_code != 0 )); then
    echo "$errors" >&2
    if [[ -n "${INTEROP_CALLS:-}" ]]; then
        { (IFS=$'\t'; printf '@launched\t%s\n' "${features[*]}"); cat "$events"; } > "${INTEROP_CALLS}"
    fi
fi
rm "$events"
exit "$exit_code"
