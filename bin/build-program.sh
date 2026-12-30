#!/usr/bin/env bash

# Synopsis:
# Prepare a GDScript program once, before it runs: write a copy of main.gd that reports each line it runs, with bin/build.gd.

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
EXIT_CODE_FILE=$(mktemp)
export EXIT_CODE_FILE

# bin/build.gd writes its exit code to EXIT_CODE_FILE and kills its own process, which saves Godot's shutdown.
# It runs in the background so that Bash prints no "Killed" line.
godot --headless --no-header --path "$program_dir" -s "${bin_dir}/build.gd" -- "${program_dir}/main.gd" "${traced_dir}/main.gd" > /dev/null 2>&1 &
wait $! 2>/dev/null
if [[ "$(<"$EXIT_CODE_FILE")" != 0 ]]; then
    rm -r "$traced_dir"
fi
rm "$EXIT_CODE_FILE"
exit 0
