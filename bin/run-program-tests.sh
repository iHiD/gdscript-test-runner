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
launched=$'@launched\ttests.results_per_test\tprograms.stdout\tprograms.stdout_per_line\tprograms.structured_errors\n'
exit_code=0

# Runs the program, answers each call with the next argument (or "ok" once
# they run out), and compares the calls, the output and the exit code.
# With BUILD=1, bin/build-program.sh prepares the program first.
function check {
    local name="${1}" expected_calls="${2}" expected_output="${3}" expected_exit_code="${4}"
    shift 4
    local work_dir line calls="" output actual_exit_code
    work_dir="$(mktemp -d)"
    cp -r "program-tests/${PROGRAM:-maze}" "${work_dir}/program"
    mkfifo "${work_dir}/calls" "${work_dir}/replies"
    if [[ "${BUILD:-}" == 1 ]]; then
        bin/build-program.sh "${work_dir}/program"
    fi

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

# bin/build-program.sh writes a copy of the program that reports each line it runs.
traced="${launched%$'\n'}"$'\tprograms.executed_lines\n'

BUILD=1 check "a traced program reports each line before it runs" \
    "${traced}"$'program_started\t0\n@line_started\t5\nmove\t5\n@line_started\t6\ncan_move\t6\n@line_started\t7\nturn_left\t7\n@line_started\t10\n@stdout_written\t10\tfinished\\n\n' "finished" 0 \
    'ok' 'ok' 'ok\ttrue' 'ok'

BUILD=1 PROGRAM=variables check "a traced program reports what each line changed, and loops and calls in order" \
    "${traced}"$'program_started\t0\n@line_started\t12\n@line_started\t5\n@variable_changed\t5\tsteps\t2\n@variable_changed\t5\ti\t0\n@line_started\t6\nmove\t6\n@line_started\t5\n@variable_changed\t5\ti\t1\n@line_started\t6\nmove\t6\n@line_started\t7\n@variable_changed\t7\tdone\t"walked"\n@line_started\t8\n@variable_changed\t12\tresult\t"walked"\n@line_started\t13\n@variable_changed\t13\tnames\t[]\n@line_started\t14\n@variable_changed\t14\tnames\t["a"]\n@line_started\t15\n@variable_changed\t15\tnames\t["a", "b"]\n' "" 0

PROGRAM=runtime-error check "a runtime error sends its line, message and frames" \
    "${launched}"$'program_started\t0\nmove\t9\n@stdout_written\t10\tbefore\\n\n@error_raised\truntime\t5\t\tInvalid access of index \'5\' on a base object of type: \'Array\'.\tfile\tmain.gd\n@error_frame_added\t5\tmain.gd\tpick\n@error_frame_added\t11\tmain.gd\trun\n' "before"$'\n'"SCRIPT ERROR: Invalid access of index '5' on a base object of type: 'Array'."$'\n'"          at: pick (res://main.gd:5)"$'\n'"          GDScript backtrace (most recent call first):"$'\n'"              [0] pick (res://main.gd:5)"$'\n'"              [1] run (res://main.gd:11)"$'\n'"              [2] _initialize (res://interop.gd:271)" 1

# Runs bin/build-program.sh on a program, and compares what it sends on the calls pipe, its output and its exit code.
function check_build {
    local name="${1}" program="${2}" expected_events="${3}" expected_output="${4}" expected_exit_code="${5}"
    local work_dir events output actual_exit_code
    work_dir="$(mktemp -d)"
    cp -r "program-tests/${program}" "${work_dir}/program"
    touch "${work_dir}/calls"
    output="$(INTEROP_CALLS="${work_dir}/calls" bin/build-program.sh "${work_dir}/program" 2>&1)"
    actual_exit_code=$?
    events="$(cat "${work_dir}/calls")"
    if [[ "${events}" == "${expected_events}" && "${output}" == "${expected_output}" && "${actual_exit_code}" == "${expected_exit_code}" ]]; then
        echo "${name}: passed"
    else
        echo "${name}: failed"
        echo "events: expected $(printf '%q' "${expected_events}"), got $(printf '%q' "${events}")"
        echo "output: expected $(printf '%q' "${expected_output}"), got $(printf '%q' "${output}")"
        echo "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
        exit_code=1
    fi
}

check_build "the build sends a syntax error with its line" syntax-error \
    "${launched}"$'@error_raised\tsyntax\t6\t\tExpected closing ")" after call arguments.\tfile\tmain.gd' \
    'main.gd:6: Expected closing ")" after call arguments.' 1

check_build "the build sends each compile error with its line" compile-error \
    "${launched}"$'@error_raised\tcompile\t5\t\tFunction "jump()" not found in base self.\tfile\tmain.gd\n@error_raised\tcompile\t6\t\tCannot assign a value of type "String" as "int".\tfile\tmain.gd' \
    $'main.gd:5: Function "jump()" not found in base self.\nmain.gd:6: Cannot assign a value of type "String" as "int".' 1

check_build "the build passes a program that compiles" maze "" "" 0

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
