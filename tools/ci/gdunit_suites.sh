#!/usr/bin/env bash
# Run gdUnit suites one after another through tools/run_tests.sh --ci-headless, each
# under its own timeout (C-448). Needs an already imported project (CI: the build
# step's `run_tests.sh --ci-import`).
#
#   tools/ci/gdunit_suites.sh res://tests/assembly res://tests/net ...
#
# The suite list comes from the caller (the trusted workflow names it), not from this
# script. A suite passes only if run_tests.sh exits 0 within its limit: that already
# requires gdUnit's final "Overall Summary" with at least one case and 0 errors,
# failures, skips and orphans, and no autoload failure. A hang is killed and reported
# as TIMEOUT. Every suite runs even after a failure, so one report shows them all; any
# FAIL, TIMEOUT or NOT RUN makes the script exit 1.
#
# Env (positive whole seconds):
#   GDUNIT_SUITE_TIMEOUT        per suite (default 300).
#   GDUNIT_SUITES_TOTAL_TIMEOUT wall clock for all suites together (default 480, below
#                               the CI step's 10 minutes). Each suite's limit is clipped
#                               to what is left; suites not started when it runs out are
#                               NOT RUN, so the report is always written.
#   GDUNIT_SUITES_REPORT        optional path for the Markdown report (it is also
#                               appended to $GITHUB_STEP_SUMMARY when set).
# Negative controls for this script: tools/ci/test-gdunit-suites-gate.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
limit=${GDUNIT_SUITE_TIMEOUT:-300}
total_limit=${GDUNIT_SUITES_TOTAL_TIMEOUT:-480}
for setting in "GDUNIT_SUITE_TIMEOUT=$limit" "GDUNIT_SUITES_TOTAL_TIMEOUT=$total_limit"; do
  if [[ ! ${setting#*=} =~ ^[1-9][0-9]{0,5}$ ]]; then
    echo "gdunit_suites: $setting must be a positive whole number" >&2
    exit 1
  fi
done
if (($# == 0)); then
  echo "gdunit_suites: name at least one suite, e.g. res://tests/net" >&2
  exit 1
fi
# A suite is a directory directly under res://tests holding at least one test_*.gd.
# A renamed or emptied directory fails here instead of quietly running nothing.
for suite in "$@"; do
  if [[ ! $suite =~ ^res://tests/[a-z0-9_]+$ ]]; then
    echo "gdunit_suites: $suite is not a res://tests/<name> suite" >&2
    exit 1
  fi
  dir=${suite#res://}
  if [[ ! -d $dir ]] || [[ -z $(find "$dir" -name 'test_*.gd' -print -quit) ]]; then
    echo "gdunit_suites: $suite has no test_*.gd files" >&2
    exit 1
  fi
done
if command -v timeout >/dev/null; then
  timeout_bin=timeout
elif command -v gtimeout >/dev/null; then
  timeout_bin=gtimeout
else
  echo "gdunit_suites: needs GNU timeout (coreutils)" >&2
  exit 1
fi

deadline=$(($(date +%s) + total_limit))
rows=()
failed=()
not_run=()
for suite in "$@"; do
  left=$((deadline - $(date +%s)))
  if ((left <= 0)); then
    rows+=("| $suite | NOT RUN | 0 | - |")
    not_run+=("$suite")
    continue
  fi
  suite_limit=$((left < limit ? left : limit))
  log=$(mktemp)
  echo "::group::gdUnit $suite (limit ${suite_limit}s)"
  start=$(date +%s)
  # GNU timeout puts itself and the suite in a new process group (its own PID) and signals
  # the whole group at the limit. It returns as soon as run_tests.sh ends, so anything in the
  # group that outlived it (a Godot ignoring TERM) is killed afterwards.
  ( echo "$BASHPID" >"$log.pgid"
    exec "$timeout_bin" --kill-after=10 "$suite_limit" tools/run_tests.sh --ci-headless "$suite" ) 2>&1 |
    tee "$log"
  rc=${PIPESTATUS[0]}
  kill -KILL -- "-$(cat "$log.pgid")" 2>/dev/null || true
  took=$(($(date +%s) - start))
  echo "::endgroup::"
  cases=$(LC_ALL=C sed -E $'s/\033\\[[0-9;]*m//g' "$log" |
    sed -nE 's/^Overall Summary: ([0-9]+) test cases .*/\1/p' | tail -n 1)
  rm -f "$log" "$log.pgid"
  if ((rc == 0)); then
    result=PASS
  elif ((rc == 124 || rc == 137)); then
    result="TIMEOUT (${suite_limit}s)"
    failed+=("$suite: TIMEOUT after ${suite_limit}s")
  else
    result="FAIL (exit $rc)"
    failed+=("$suite: FAIL (exit $rc)")
  fi
  rows+=("| $suite | $result | $took | ${cases:--} |")
  echo "$result $suite (${took}s, ${cases:-no} cases)"
done
used=$((total_limit - (deadline - $(date +%s))))

report="### gdUnit suites

${used}s used of the ${total_limit}s total; ${limit}s per suite.

| Suite | Result | Seconds | Cases |
| --- | --- | --- | --- |"
for row in "${rows[@]}"; do report+=$'\n'"$row"; done
echo
echo "$report"
[[ -n ${GDUNIT_SUITES_REPORT:-} ]] && printf '%s\n' "$report" >"$GDUNIT_SUITES_REPORT"
[[ -n ${GITHUB_STEP_SUMMARY:-} ]] && printf '%s\n\n' "$report" >>"$GITHUB_STEP_SUMMARY"

if ((${#failed[@]} + ${#not_run[@]} == 0)); then
  echo "gdunit_suites: all $# suites passed"
  exit 0
fi
if ((${#not_run[@]})); then
  echo "::error title=gdUnit suites 时限用完::the ${total_limit}s total ran out; not run: ${not_run[*]}"
fi
echo "gdunit_suites FAILED:"
for line in ${failed[@]+"${failed[@]}"}; do echo "  $line"; done
for suite in ${not_run[@]+"${not_run[@]}"}; do echo "  $suite: NOT RUN (时限用完)"; done
exit 1
