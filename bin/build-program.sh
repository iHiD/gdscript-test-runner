#!/usr/bin/env bash

# Synopsis:
# Prepare a GDScript program once, before it runs: write a copy of main.gd that reports each line it runs.

# Arguments:
# $1: path to the folder that holds main.gd

# Output:
# The copy goes in the folder's .worlds-traced folder, with copies of the folder's other files.
# bin/run-program.sh runs that copy when it is there.
# If the copy fails to load, the folder is removed and the program runs as it is.
# The script always exits with 0, so the program still runs and reports its own errors.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if (( $# != 1 )) || [[ -z "$1" ]]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/"
    exit 1
fi

bin_dir=$(cd "$(dirname "$0")" && pwd)
program_dir="${1%/}"
traced_dir="${program_dir}/.worlds-traced"

export XDG_CONFIG_HOME=/tmp/config
export XDG_DATA_HOME=/tmp/local/share
export XDG_CACHE_HOME=/tmp/cache
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME"

mkdir -p "$traced_dir"
find "$program_dir" -maxdepth 1 -type f -exec cp {} "$traced_dir/" \;
if ! godot --headless --no-header --path "$program_dir" -s "${bin_dir}/trace.gd" -- "${program_dir}/main.gd" "${traced_dir}/main.gd" > /dev/null 2>&1; then
    rm -r "$traced_dir"
fi
exit 0
