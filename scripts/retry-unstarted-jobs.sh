#!/usr/bin/env bash
# Reruns the jobs of a workflow run that GitHub cancelled before giving them a runner,
# and watches until they start. Run by .github/workflows/retry-unstarted-jobs.yml from
# a checkout of the default branch, so a pull request cannot change it.
#
#   scripts/retry-unstarted-jobs.sh [--dry-run] RUN_ID
#
# GitHub cancels a job it finds no hosted runner for within 15 minutes; macOS runners
# run short most often. A run is rerun only when every job that did not pass is one of
# those, told by GitHub's own annotation: one failed check and the run is left alone,
# so a rerun never turns a failed or flaky check green. A job cancelled by a newer push
# also never started, but carries another annotation and is left alone too. So is a
# pull request run that already has a newer one, which a rerun would cancel.
# After MAX_ATTEMPTS attempts, the first included, it gives up.
#
# --dry-run says whether the run would be rerun and writes nothing.
#
# `gh` comes from the caller's PATH, authenticated (actions: write, checks: read), with
# GH_REPO or a git remote naming the repository. Git work tree: not required.
#
# Errors (each followed by Expected:/Actual:/Next: lines, exit 1):
#   ERR_RETRY_USAGE      wrong arguments
#   ERR_RETRY_GH_FAILED  a GitHub API call failed (a read is tried 3 times first)
#   ERR_RETRY_NO_RUNNER  no attempt got a runner
set -euo pipefail

USAGE='usage: scripts/retry-unstarted-jobs.sh [--dry-run] RUN_ID'
readonly MAX_ATTEMPTS=5
readonly POLL_SECONDS=30
REPO='repos/{owner}/{repo}'

fail() { # fail <code> <what failed> <expected> <actual> <next>
    echo "$1: $2" >&2
    echo "Expected: $3" >&2
    echo "Actual: $4" >&2
    echo "Next: $5" >&2
    exit 1
}

DRY_RUN=0
if [ "${1:-}" = "--dry-run" ]; then
    DRY_RUN=1
    shift
fi
[ $# -eq 1 ] || fail ERR_RETRY_USAGE "expected one run id" "1 argument" "$# argument(s)" "${USAGE}"
case "$1" in
    '' | *[!0-9]*) fail ERR_RETRY_USAGE "run id is not a number" "digits only" "'$1'" "${USAGE}" ;;
esac
RUN_ID="$1"

gh_failed() { # gh_failed PATH
    fail ERR_RETRY_GH_FAILED "GitHub API call failed: $1" "gh api to succeed" "gh exited non-zero (its message is above)" \
        "check \`gh auth status\`, GH_REPO, the run id, and the token's actions: write and checks: read"
}

# read_api PATH JQ — a read is retried, so one network error does not end an hour's watch.
read_api() {
    local try
    for try in 1 2 3; do
        if gh api "$1" --jq "$2"; then return 0; fi
        [ "${try}" = 3 ] || sleep 5
    done
    gh_failed "$1"
}

# wait_for_attempt AFTER — returns once an attempt later than AFTER has finished, and
# sets ATTEMPT, EVENT, WORKFLOW_ID, and BRANCH (URL-encoded).
wait_for_attempt() {
    local row status
    while :; do
        row=$(read_api "${REPO}/actions/runs/${RUN_ID}" \
            '[.run_attempt, .status, .event, .workflow_id, (.head_branch // "" | @uri)] | @tsv')
        IFS=$'\t' read -r ATTEMPT status EVENT WORKFLOW_ID BRANCH <<<"${row}"
        if [ "${ATTEMPT}" -gt "$1" ] && [ "${status}" = completed ]; then return 0; fi
        sleep "${POLL_SECONDS}"
    done
}

# find_unstarted — sets UNSTARTED to the names of ATTEMPT's jobs that never got a
# runner, or to nothing when any job failed to pass for another reason.
find_unstarted() {
    local rows id conclusion runner name matches
    UNSTARTED=""
    rows=$(read_api "${REPO}/actions/runs/${RUN_ID}/attempts/${ATTEMPT}/jobs?per_page=100" \
        '.jobs[] | select(.conclusion | IN("success", "skipped", "neutral") | not)
            | [.id, (.conclusion // "none"), (.runner_id // 0), .name] | @tsv')
    [ -n "${rows}" ] || return 0
    while IFS=$'\t' read -r id conclusion runner name; do
        matches=0
        if [ "${conclusion}" = cancelled ] && [ "${runner}" = 0 ]; then
            matches=$(read_api "${REPO}/check-runs/${id}/annotations" \
                '[.[] | select(.message | contains("was not acquired by Runner"))] | length')
        fi
        if [ "${matches}" = 0 ]; then
            UNSTARTED=""
            return 0
        fi
        UNSTARTED="${UNSTARTED:+${UNSTARTED}, }${name}"
    done <<<"${rows}"
}

superseded() {
    local newest
    [ "${EVENT}" = pull_request ] || return 1
    newest=$(read_api "${REPO}/actions/workflows/${WORKFLOW_ID}/runs?event=pull_request&branch=${BRANCH}&per_page=1" \
        '.workflow_runs[0].id // empty') || exit 1 # errexit is off inside an `if`
    [ -n "${newest}" ] && [ "${newest}" != "${RUN_ID}" ]
}

ATTEMPT=0
while :; do
    wait_for_attempt "${ATTEMPT}"
    find_unstarted
    if [ -z "${UNSTARTED}" ]; then
        echo "Attempt ${ATTEMPT}: not held up by missing runners alone; nothing to rerun"
        exit 0
    fi
    if superseded; then
        echo "Attempt ${ATTEMPT}: ${UNSTARTED} never got a runner, but the pull request has a newer run; leaving it"
        exit 0
    fi
    if [ "${DRY_RUN}" = 1 ]; then
        echo "Attempt ${ATTEMPT}: ${UNSTARTED} never got a runner; would be rerun"
        exit 0
    fi
    if [ "${ATTEMPT}" -ge "${MAX_ATTEMPTS}" ]; then
        fail ERR_RETRY_NO_RUNNER "GitHub gave no runner in ${ATTEMPT} attempts" \
            "a runner for: ${UNSTARTED}" "every attempt was cancelled before it started; no check failed" \
            "wait a while, then \`gh run rerun ${RUN_ID} --failed\`"
    fi
    echo "Attempt ${ATTEMPT}: ${UNSTARTED} never got a runner; rerunning"
    gh api --method POST "${REPO}/actions/runs/${RUN_ID}/rerun-failed-jobs" >/dev/null ||
        gh_failed "${REPO}/actions/runs/${RUN_ID}/rerun-failed-jobs"
done
