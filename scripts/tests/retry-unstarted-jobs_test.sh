#!/usr/bin/env bash
# Tests for scripts/retry-unstarted-jobs.sh. `gh` and `sleep` are stubbed. The gh stub
# plays one workflow run (id 7) whose attempts are fixture files:
#
#   ${STUB_BIN}/jobs.N        attempt N's jobs that did not pass, one TSV row each
#                             (id, conclusion, runner id, name); empty = all passed
#   ${STUB_BIN}/annotation.ID what GitHub annotated on job ID
#   ${STUB_BIN}/attempt       the current attempt; a rerun moves it on after one poll
#                             that still answers with the finished attempt
set -euo pipefail
# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
trap cleanup_temp EXIT

SCRIPT="${REPO_ROOT}/scripts/retry-unstarted-jobs.sh"
NOT_ACQUIRED="The job was not acquired by Runner of type hosted even after multiple attempts"
SUPERSEDED="Canceling since a higher priority waiting request for CI-refs/pull/3/merge exists"

stub_github() { # stub_github [EVENT] [NEWEST_RUN_ID]
    echo 1 >"${STUB_BIN}/attempt"
    stub_command sleep ':'
    # shellcheck disable=SC2016 # expanded by the stub, not here
    stub_command gh 'EVENT='"${1:-push}"' NEWEST='"${2:-7}"' DIR='"'${STUB_BIN}'"'
attempt=$(cat "${DIR}/attempt")
case "$*" in
    *"--method POST"*"/actions/runs/7/rerun-failed-jobs"*) : >"${DIR}/stale"; : >"${DIR}/pending" ;;
    *"/attempts/"*"/jobs"*)
        path="$*"; path="${path#*/attempts/}"
        cat "${DIR}/jobs.${path%%/*}" ;;
    *"/check-runs/"*"/annotations"*)
        path="$*"; path="${path#*/check-runs/}"
        if grep -qF "was not acquired by Runner" "${DIR}/annotation.${path%%/*}"; then echo 1; else echo 0; fi ;;
    *"/actions/workflows/9/runs"*"branch=fix%2Fa"*) echo "${NEWEST}" ;;
    *"/actions/runs/7 "*)
        status=completed
        if [ -e "${DIR}/stale" ]; then rm "${DIR}/stale"
        elif [ -e "${DIR}/pending" ]; then
            rm "${DIR}/pending"; attempt=$((attempt + 1)); echo "${attempt}" >"${DIR}/attempt"
            status=in_progress
        fi
        printf "%s\t%s\t%s\t9\tfix%%2Fa\n" "${attempt}" "${status}" "${EVENT}" ;;
    *) echo "unexpected gh call: $*" >&2; exit 3 ;;
esac'
}

job() { # job ATTEMPT ID CONCLUSION RUNNER_ID [ANNOTATION] — a job that did not pass
    printf '%s\t%s\t%s\tJob %s\n' "$2" "$3" "$4" "$2" >>"${STUB_BIN}/jobs.$1"
    echo "${5:-}" >"${STUB_BIN}/annotation.$2"
}

passed() { : >"${STUB_BIN}/jobs.$1"; } # passed ATTEMPT

assert_reruns() { # assert_reruns COUNT
    local count
    count=$(grep -c -- 'rerun-failed-jobs' "${STUB_BIN}/gh.log" || true)
    [ "${count}" = "$1" ] || _fail "expected $1 rerun(s), got ${count}"
}

case_failed_check() {
    stub_github
    job 1 11 failure 5
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 0
}

case_failed_check_beside_unstarted() {
    stub_github
    job 1 11 cancelled 0 "${NOT_ACQUIRED}"
    job 1 12 failure 5
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 0
}

case_superseded_by_push() {
    stub_github
    job 1 11 cancelled 0 "${SUPERSEDED}"
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 0
}

case_cancelled_while_running() {
    stub_github
    job 1 11 cancelled 5 "${NOT_ACQUIRED}"
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 0
}

case_everything_passed() {
    stub_github
    passed 1
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 0
}

case_rerun_until_a_runner() {
    stub_github
    job 1 11 cancelled 0 "${NOT_ACQUIRED}"
    job 1 12 cancelled 0 "${NOT_ACQUIRED}"
    job 2 21 cancelled 0 "${NOT_ACQUIRED}"
    passed 3
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 2
    assert_stdout_contains "Attempt 1: Job 11, Job 12 never got a runner; rerunning"
}

case_failure_after_rerun() {
    stub_github
    job 1 11 cancelled 0 "${NOT_ACQUIRED}"
    job 2 21 failure 5
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 1
}

case_gives_up() {
    local n
    stub_github
    for n in 1 2 3 4 5; do job "${n}" "${n}1" cancelled 0 "${NOT_ACQUIRED}"; done
    capture "${SCRIPT}" 7
    assert_exit 1
    assert_reruns 4
    grep -q '^ERR_RETRY_NO_RUNNER: ' <<<"$(head -n 1 "${CASE_DIR}/stderr")" || _fail "first stderr line is not the code"
    assert_stderr_contains "gh run rerun 7 --failed"
}

case_old_pull_request_run() {
    stub_github pull_request 8
    job 1 11 cancelled 0 "${NOT_ACQUIRED}"
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 0
}

case_newer_run_lookup_fails() {
    stub_github pull_request 7
    mv "${STUB_BIN}/gh" "${STUB_BIN}/gh-ok"
    # shellcheck disable=SC2016 # expanded by the stub, not here
    stub_command gh 'case "$*" in *"/actions/workflows/"*) exit 1 ;; esac
exec "'"${STUB_BIN}"'/gh-ok" "$@"'
    job 1 11 cancelled 0 "${NOT_ACQUIRED}"
    capture "${SCRIPT}" 7
    assert_exit 1
    assert_reruns 0
    assert_stderr_contains "ERR_RETRY_GH_FAILED: "
}

case_newest_pull_request_run() {
    stub_github pull_request 7
    job 1 11 cancelled 0 "${NOT_ACQUIRED}"
    passed 2
    capture "${SCRIPT}" 7
    assert_exit 0
    assert_reruns 1
}

case_dry_run() {
    stub_github
    job 1 11 cancelled 0 "${NOT_ACQUIRED}"
    capture "${SCRIPT}" --dry-run 7
    assert_exit 0
    assert_reruns 0
    assert_stdout_contains "would be rerun"
}

case_gh_fails() {
    stub_command sleep ':'
    stub_command gh 'exit 1'
    capture "${SCRIPT}" 7
    assert_exit 1
    assert_stderr_contains "ERR_RETRY_GH_FAILED: "
    [ "$(grep -c . "${STUB_BIN}/gh.log")" = 3 ] || _fail "a failed read was not tried 3 times"
}

case_usage() {
    stub_github
    capture "${SCRIPT}"
    assert_exit 1
    assert_stderr_contains "ERR_RETRY_USAGE: "
    capture "${SCRIPT}" --dry-rnu 7
    assert_exit 1
    capture "${SCRIPT}" seven
    assert_exit 1
    [ ! -e "${STUB_BIN}/gh.log" ] || _fail "gh was called despite a usage error"
}

run_case "a failed check is never rerun" case_failed_check
run_case "a failed check beside an unstarted job is never rerun" case_failed_check_beside_unstarted
run_case "a run cancelled by a newer push is not rerun" case_superseded_by_push
run_case "a job cancelled while running is not rerun" case_cancelled_while_running
run_case "a passing run is left alone" case_everything_passed
run_case "unstarted jobs are rerun until they get a runner" case_rerun_until_a_runner
run_case "a check that fails after a rerun is not rerun again" case_failure_after_rerun
run_case "gives up after the last attempt and names the next command" case_gives_up
run_case "an old pull request run does not cancel the newer one" case_old_pull_request_run
run_case "an unanswered newer-run lookup never leads to a rerun" case_newer_run_lookup_fails
run_case "the newest pull request run is rerun" case_newest_pull_request_run
run_case "--dry-run only reports" case_dry_run
run_case "a failing gh is retried, then reported" case_gh_fails
run_case "rejects bad arguments before calling gh" case_usage
finish
