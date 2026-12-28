#!/usr/bin/env bash

# Synopsis:
# Test bin/run-program.sh by running the programs in program-tests with a
# stand-in for the caller on the other end of the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

set -uo pipefail

# bin/run-program.sh sends this line before the program starts.
launched=$'@launched\ttests.results_per_test\tprograms.stdout\tprograms.stdout_per_line\n'
exit_code=0

# Runs the program, answers each call with the next argument (or "ok" once
# they run out), and compares the calls, the output and the exit code.
function check {
    local name="${1}" expected_calls="${2}" expected_output="${3}" expected_exit_code="${4}"
    shift 4
    local work_dir line calls="" output actual_exit_code
    work_dir="$(mktemp -d)"
    cp -r "program-tests/${PROGRAM:-maze}" "${work_dir}/program"
    mkfifo "${work_dir}/calls" "${work_dir}/replies"

    INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
        bin/run-program.sh "${work_dir}/program" > "${work_dir}/output" 2>&1 &
    local pid=$!

    exec 3< "${work_dir}/calls" 4> "${work_dir}/replies"
    while IFS= read -r line <&3; do
        calls+="${line}"$'\n'
    [[ "${line}" == @* ]] && continue
        printf '%b\n' "${1:-ok}" >&4
        shift || true
    done
    exec 3<&- 4>&-

    wait "${pid}"
    actual_exit_code=$?
    output="$(cat "${work_dir}/output")"

    if [[ "${calls}" == "${expected_calls}" && "${output}" == "${expected_output}" && "${actual_exit_code}" == "${expected_exit_code}" ]]; then
        echo "${name}: passed"
    else
        echo "${name}: failed"
        echo "calls: expected $(printf '%q' "${expected_calls}"), got $(printf '%q' "${calls}")"
        echo "output: expected $(printf '%q' "${expected_output}"), got $(printf '%q' "${output}")"
        echo "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
        exit_code=1
    fi
}

check "calls carry their lines and replies reach the program" \
    "${launched}"$'program_started\t0\nmove\t5\ncan_move\t6\nturn_left\t7\n@stdout_written\t10\tfinished\\n\n' "finished" 0 \
    'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
    "${launched}"$'program_started\t0\nmove\t5\ncan_move\t6\nturn_right\t9\n@stdout_written\t10\tfinished\\n\n' "finished" 0 \
    'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
    "${launched}"$'program_started\t0\nmove\t5\n' "" 1 \
    'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
    "${launched}"$'program_started\t0\nmove\t5\n' "" 0 \
    'ok' 'done'

PROGRAM=prints check "each print sends its text with the line that printed it" \
    "${launched}"$'program_started\t0\n@stdout_written\t10\ta\n@stdout_written\t5\thi\\tx\\n\n@stdout_written\t11\tx\\n\nmove\t12\n@stdout_written\t13\tb c\\n\n' \
    $'ahi\tx\nx\nb c\noops' 0

# A program with a syntax error never opens the pipes, so nothing serves them.
work_dir="$(mktemp -d)"
cp -r program-tests/syntax-error "${work_dir}/program"
output="$(INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
    bin/run-program.sh "${work_dir}/program" 2>&1)"
actual_exit_code=$?
if [[ "${output}" == *"Parse Error"*"(res://main.gd:6)"* && "${output}" != *"started"* && "${actual_exit_code}" == 1 ]]; then
    echo "a syntax error names its line and runs nothing: passed"
else
    echo "a syntax error names its line and runs nothing: failed"
    echo "output: $(printf '%q' "${output}")"
    echo "exit code: expected 1, got ${actual_exit_code}"
    exit_code=1
fi

exit ${exit_code}
