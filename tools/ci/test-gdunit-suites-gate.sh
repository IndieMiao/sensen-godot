#!/usr/bin/env bash
# Negative controls for tools/ci/gdunit_suites.sh (C-448). Runs the real script and the
# real tools/run_tests.sh --ci-headless in a throwaway project against a fake Godot whose
# behaviour is chosen by the suite name, so no import or real Godot is needed (~20s).
# A passing suite must pass; a failing, summary-less, skipping or hanging suite must fail
# the run, later suites must still run, and a killed hang must leave no process behind.
set -euo pipefail
src=$(cd "$(dirname "$0")/../.." && pwd)
project=$(mktemp -d)
trap 'rm -rf "$project"' EXIT
mkdir -p "$project/tools/ci" "$project/bin"
cp "$src/tools/run_tests.sh" "$project/tools/"
cp "$src/tools/ci/gdunit_suites.sh" "$project/tools/ci/"
for suite in ok ok_too fails no_summary skipped hang stubborn; do
  mkdir -p "$project/tests/$suite"
  printf 'extends GdUnitTestSuite\n' >"$project/tests/$suite/test_$suite.gd"
done
mkdir -p "$project/tests/empty"

# The fake Godot answers like gdUnit's command tool for the suite after -a.
cat >"$project/bin/godot" <<'EOF'
#!/usr/bin/env bash
suite=
while (($#)); do [[ $1 == -a ]] && suite=$2; shift; done
summary() { echo "Overall Summary: $1 test cases | 0 errors | $2 failures | 0 flaky | $3 skipped | 0 orphans |"; }
case ${suite##*/} in
  ok | ok_too) summary 3 0 0 ;;
  fails) summary 3 1 0; exit 100 ;;
  no_summary) echo "no summary"; exit 0 ;;
  skipped) summary 3 0 1 ;;
  hang) echo $$ >"$FAKE_PIDS/hang"; exec sleep 300 ;;
  stubborn) echo $$ >"$FAKE_PIDS/stubborn"; trap '' TERM; exec sleep 300 ;;
  *) echo "unexpected suite $suite"; exit 2 ;;
esac
EOF
chmod +x "$project/bin/godot"
export GODOT_BIN=$project/bin/godot FAKE_PIDS=$project
unset GITHUB_STEP_SUMMARY GDUNIT_SUITE_TIMEOUT GDUNIT_SUITES_TOTAL_TIMEOUT GDUNIT_SUITES_REPORT
cd "$project"

fails=0
run() { # run <want exit> <label> [env...] -- suites...
  local want=$1 label=$2 rc=0
  shift 2
  local envs=()
  while [[ $1 != -- ]]; do envs+=("$1"); shift; done
  shift
  env ${envs[@]+"${envs[@]}"} GDUNIT_SUITES_REPORT="$project/report.md" \
    tools/ci/gdunit_suites.sh "$@" >"$project/out.log" 2>&1 || rc=$?
  if [[ $rc != "$want" ]]; then
    cat "$project/out.log" >&2
    echo "FAIL: $label exited $rc, want $want" >&2
    fails=$((fails + 1))
    return 1
  fi
}
expect() { # expect <label> <file> <fixed string>
  if ! grep -Fq -- "$3" "$2"; then
    cat "$2" >&2
    echo "FAIL: $1: missing \"$3\"" >&2
    fails=$((fails + 1))
  fi
}
gone() { # gone <label> <pid file>
  local pid
  pid=$(cat "$2")
  if kill -0 "$pid" 2>/dev/null; then
    echo "FAIL: $1: fake Godot $pid still running" >&2
    kill -KILL "$pid" 2>/dev/null || true
    fails=$((fails + 1))
  fi
}

# Passing suites pass, with the report written.
if run 0 'two passing suites' -- res://tests/ok res://tests/ok_too; then
  expect 'passing report' report.md '| res://tests/ok | PASS |'
  expect 'passing report' report.md '| res://tests/ok_too | PASS |'
  expect 'passing cases' report.md '| 3 |'
  expect 'passing log' out.log 'gdunit_suites: all 2 suites passed'
  echo "ok: two passing suites pass"
fi

# Every kind of failure fails the run, and every suite after it still runs.
# gdUnit's own failure status passes through; a missing or skipping summary is run_tests.sh's 1.
for bad in fails no_summary skipped; do
  want_exit=1
  [[ $bad == fails ]] && want_exit=100
  if run 1 "$bad" -- res://tests/ok "res://tests/$bad" res://tests/ok_too; then
    expect "$bad report" report.md "| res://tests/$bad | FAIL (exit $want_exit) |"
    expect "$bad still runs later" report.md '| res://tests/ok_too | PASS |'
    expect "$bad tail" out.log "res://tests/$bad: FAIL (exit $want_exit)"
    echo "ok: $bad fails the run, later suites still run"
  fi
done

# A hang is killed at the per-suite limit and reported as TIMEOUT; so is one ignoring TERM.
for hang in hang stubborn; do
  if run 1 "$hang" GDUNIT_SUITE_TIMEOUT=2 -- "res://tests/$hang" res://tests/ok; then
    expect "$hang report" report.md "| res://tests/$hang | TIMEOUT (2s) |"
    expect "$hang still runs later" report.md '| res://tests/ok | PASS |'
    expect "$hang tail" out.log "res://tests/$hang: TIMEOUT after 2s"
    gone "$hang" "$project/$hang"
    echo "ok: $hang is killed and fails the run"
  fi
done

# The total budget clips the running suite and leaves the rest NOT RUN (a failure).
if run 1 'total budget' GDUNIT_SUITE_TIMEOUT=60 GDUNIT_SUITES_TOTAL_TIMEOUT=2 -- \
    res://tests/hang res://tests/ok; then
  expect 'budget report' report.md '| res://tests/hang | TIMEOUT (2s) |'
  expect 'budget report' report.md '| res://tests/ok | NOT RUN | 0 | - |'
  expect 'budget tail' out.log 'res://tests/ok: NOT RUN (时限用完)'
  expect 'budget annotation' out.log '::error title=gdUnit suites 时限用完::'
  gone 'total budget' "$project/hang"
  echo "ok: the total budget is enforced and named"
fi

# Bad arguments and settings stop before anything runs.
for args in 'res://tests/empty' 'res://tests/missing' 'res://tests/ok/sub' 'tests/ok' 'res://tests/../ok' ''; do
  # shellcheck disable=SC2086
  if run 1 "suite argument '$args'" -- $args; then
    if [[ -e report.md ]] && grep -q PASS report.md; then
      echo "FAIL: suite argument '$args' ran a suite" >&2
      fails=$((fails + 1))
    fi
  fi
  rm -f report.md
done
echo "ok: bad suite arguments stop before running"
for value in 0 -1 5s 1.5 x 1000000; do
  for name in GDUNIT_SUITE_TIMEOUT GDUNIT_SUITES_TOTAL_TIMEOUT; do
    if run 1 "$name='$value'" "$name=$value" -- res://tests/ok; then
      expect "$name='$value'" out.log "$name=$value must be a positive whole number"
    fi
    rm -f report.md
  done
done
echo "ok: bad settings stop before running"

if ((fails)); then
  echo "gdunit_suites gate: $fails failed" >&2
  exit 1
fi
echo "gdunit_suites gate: all controls behaved"
