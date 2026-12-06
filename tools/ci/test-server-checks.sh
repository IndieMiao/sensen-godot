#!/usr/bin/env bash
# Negative controls for tools/ci/server_checks.sh (C-470). Replaces the two pnpm commands
# with shell snippets and checks what the deps (wait typecheck) and e2e (wait server-tests)
# steps would see: exit status, the phase's own output in the step log, the timed summary
# line, ordering and gating (typecheck before tests, no tests after a failed typecheck or
# with SKIP_E2E=true) and a chain that dies without a result. No pnpm, network or repository
# state is touched.
set -euo pipefail
src=$(cd "$(dirname "$0")/../.." && pwd)
script=$src/tools/ci/server_checks.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
pass=0

fail() { echo "FAIL: $*" >&2; exit 1; }

# case_start <name> <typecheck cmd> <test cmd> [SKIP_E2E]: start a chain in its own state dir.
case_start() {
  local name=$1
  mkdir -p "$root/$name"
  : >"$root/$name/summary"
  SERVER_CHECKS_DIR=$root/$name/state SERVER_CHECKS_TYPECHECK=$2 SERVER_CHECKS_TEST=$3 \
    SKIP_E2E=${4:-false} GITHUB_STEP_SUMMARY=$root/$name/summary "$script" start >"$root/$name/start.log" 2>&1 ||
    fail "$name: start failed: $(cat "$root/$name/start.log")"
}
# case_wait <name> <phase> <expected exit>: run a wait the way the step does.
case_wait() {
  local name=$1 phase=$2 want=$3 rc=0
  SERVER_CHECKS_DIR=$root/$name/state SERVER_CHECKS_POLL=0.1 GITHUB_STEP_SUMMARY=$root/$name/summary \
    timeout 60 "$script" wait "$phase" >"$root/$name/$phase.out" 2>&1 || rc=$?
  [[ $rc == "$want" ]] || { cat "$root/$name/$phase.out" >&2; fail "$name: wait $phase exit $rc, want $want"; }
}
has() { grep -qF -- "$3" "$root/$1/$2" || { cat "$root/$1/$2" >&2; fail "$1: $2 lacks: $3"; }; }
lacks() { ! grep -qF -- "$3" "$root/$1/$2" || { cat "$root/$1/$2" >&2; fail "$1: $2 must not contain: $3"; }; }

# Fake commands for the two phases.
bin=$root/bin
mkdir -p "$bin"
cat >"$bin/tc" <<'EOF'
#!/usr/bin/env bash
# fake typecheck: tc <exit> <seconds> <marker file>
sleep "$2"; echo "typecheck output line"; touch "$3"; exit "$1"
EOF
cat >"$bin/st" <<'EOF'
#!/usr/bin/env bash
# fake server tests: st <exit> <seconds> <typecheck marker> <own marker>
[[ -e $3 ]] || { echo "server tests started before typecheck finished" >&2; exit 99; }
touch "$4"; sleep "$2"; echo "server test output line" >&2; exit "$1"
EOF
chmod +x "$bin/tc" "$bin/st"

# 1. Both pass: start returns at once, waits print output and summary, exit 0.
n=pass
start=$SECONDS
case_start $n "$bin/tc 0 1 $root/$n/tc.done" "$bin/st 0 1 $root/$n/tc.done $root/$n/st.ran"
((SECONDS - start < 2)) || fail "$n: start blocked on the background chain"
case_wait $n typecheck 0
has $n typecheck.out "typecheck output line"
case_wait $n server-tests 0
has $n server-tests.out "server test output line"
has $n summary "typecheck: 1s (exit 0)"
has $n summary "server-tests: 1s (exit 0)"
has $n summary "typecheck wait: "
pass=$((pass + 1))

# 2. Typecheck fails: deps fails with its output; tests never run; waiting on them fails.
n=typecheck_fails
case_start $n "$bin/tc 3 0 $root/$n/tc.done" "$bin/st 0 0 $root/$n/tc.done $root/$n/st.ran"
case_wait $n typecheck 3
has $n typecheck.out "typecheck output line"
has $n summary "typecheck: 0s (exit 3)"
case_wait $n server-tests 1
has $n server-tests.out "typecheck failed"
[[ ! -e $root/$n/st.ran ]] || fail "$n: server tests ran after a failed typecheck"
pass=$((pass + 1))

# 3. Server tests fail: e2e fails with their output (stderr included); deps still passes.
n=tests_fail
case_start $n "$bin/tc 0 0 $root/$n/tc.done" "$bin/st 1 0 $root/$n/tc.done $root/$n/st.ran"
case_wait $n typecheck 0
case_wait $n server-tests 1
has $n server-tests.out "server test output line"
has $n summary "server-tests: 0s (exit 1)"
pass=$((pass + 1))

# 4. SKIP_E2E=true: typecheck still runs and reports; tests never start.
n=skip_e2e
case_start $n "$bin/tc 0 0 $root/$n/tc.done" "$bin/st 0 0 $root/$n/tc.done $root/$n/st.ran" true
case_wait $n typecheck 0
case_wait $n server-tests 1
has $n server-tests.out "skip_e2e"
[[ ! -e $root/$n/st.ran ]] || fail "$n: server tests ran with SKIP_E2E=true"
pass=$((pass + 1))

# 5. Waits in the step order even when the tests finish long after the typecheck, and the
#    e2e wait blocks until they do.
n=slow_tests
case_start $n "$bin/tc 0 0 $root/$n/tc.done" "$bin/st 0 2 $root/$n/tc.done $root/$n/st.ran"
case_wait $n typecheck 0
start=$SECONDS
case_wait $n server-tests 0
((SECONDS - start >= 1)) || fail "$n: e2e wait returned before the tests finished"
lacks $n server-tests.out "started before typecheck"
pass=$((pass + 1))

# 6. The chain dies without a result (killed): the wait fails instead of hanging or passing.
n=killed
case_start $n "sleep 3" "true" # the orphaned sleep ends by itself
kill "$(cat "$root/$n/state/chain.pid")"
case_wait $n typecheck 1
has $n typecheck.out "ended without a typecheck result"
pass=$((pass + 1))

# 7. Never started, unknown phase, and a second start in the same job.
n=misuse
mkdir -p "$root/$n"
rc=0; SERVER_CHECKS_DIR=$root/$n/state "$script" wait typecheck >/dev/null 2>&1 || rc=$?
[[ $rc == 1 ]] || fail "$n: wait without start exit $rc"
case_start $n "true" "true"
rc=0; SERVER_CHECKS_DIR=$root/$n/state "$script" wait lint >/dev/null 2>&1 || rc=$?
[[ $rc == 2 ]] || fail "$n: unknown phase exit $rc"
rc=0; SERVER_CHECKS_DIR=$root/$n/state "$script" start >/dev/null 2>&1 || rc=$?
[[ $rc == 1 ]] || fail "$n: second start exit $rc"
case_wait $n typecheck 0
case_wait $n server-tests 0
pass=$((pass + 1))

echo "server_checks: $pass cases passed"
