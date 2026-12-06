#!/usr/bin/env bash
# C-470: run the workspace typecheck and server tests in the background while the Godot
# steps (build, test, lint, dynamic_farm) run, and report them in the deps and e2e steps.
#
#   tools/ci/server_checks.sh start                (last command of the install step)
#   tools/ci/server_checks.sh wait typecheck       (deps step: pnpm -r typecheck)
#   tools/ci/server_checks.sh wait server-tests    (e2e step: pnpm -r test)
#
# start launches one detached chain, in the same order and with the same gating as the
# former serial deps → e2e steps: `pnpm -r typecheck`, then `pnpm -r test` only if the
# typecheck passed and SKIP_E2E is not "true" (the e2e step is skipped in both cases).
# Its output never goes to the install step; each phase writes <phase>.log, its exit
# status <phase>.rc and its own run time <phase>.secs under SERVER_CHECKS_DIR
# (default $RUNNER_TEMP/server-checks).
#
# wait blocks until that phase has finished, prints its complete output, adds
# "<phase>: <run time>s (exit N)" (the same line tools/ci/timed.sh writes) and
# "<phase> wait: <wait time>s" to $GITHUB_STEP_SUMMARY, and exits with the phase's own
# status, so the deps and e2e steps still pass or fail on exactly their own command.
# A phase that will not run (typecheck failed, SKIP_E2E) or a chain that ended without
# writing a result fails the wait with a message. Cancelling the job ends the chain
# with the job's other processes. Negative controls: tools/ci/test-server-checks.sh.
#
# SERVER_CHECKS_TYPECHECK / SERVER_CHECKS_TEST override the two commands (tests only).
set -euo pipefail
self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
cd "$(dirname "$self")/../.."
dir=${SERVER_CHECKS_DIR:-${RUNNER_TEMP:?RUNNER_TEMP or SERVER_CHECKS_DIR is required}/server-checks}
poll=${SERVER_CHECKS_POLL:-2}

# run <phase> <command...>: run a phase, keep its output, status and run time.
run_phase() {
  local phase=$1 start=$SECONDS rc=0
  shift
  "$@" >"$dir/$phase.log" 2>&1 </dev/null || rc=$?
  echo $((SECONDS - start)) >"$dir/$phase.secs"
  echo "$rc" >"$dir/$phase.rc.tmp" && mv "$dir/$phase.rc.tmp" "$dir/$phase.rc"
  return "$rc"
}

chain() {
  # shellcheck disable=SC2086 # the overrides are whole commands, split on purpose
  if run_phase typecheck ${SERVER_CHECKS_TYPECHECK:-pnpm -r typecheck}; then
    if [[ ${SKIP_E2E:-} == true ]]; then
      echo "server-tests not run: skip_e2e" >"$dir/server-tests.skipped"
    else
      # shellcheck disable=SC2086
      run_phase server-tests ${SERVER_CHECKS_TEST:-pnpm -r test} || true
    fi
  else
    echo "server-tests not run: typecheck failed" >"$dir/server-tests.skipped"
  fi
}

case ${1:-} in
  start)
    [[ ! -e $dir ]] || { echo "server_checks: $dir already exists; start runs once per job" >&2; exit 1; }
    mkdir -p "$dir"
    # Detached from the step: no inherited stdin/stdout/stderr, so the install step ends now
    # and the chain keeps running in the following steps.
    nohup "$self" __chain >"$dir/chain.log" 2>&1 </dev/null &
    echo $! >"$dir/chain.pid"
    echo "server_checks: typecheck and server tests started in the background (pid $!)"
    ;;
  __chain)
    chain
    ;;
  wait)
    phase=${2:-}
    case $phase in typecheck | server-tests) ;; *) echo "server_checks: wait typecheck|server-tests" >&2; exit 2 ;; esac
    [[ -f $dir/chain.pid ]] || { echo "server_checks: never started (no $dir/chain.pid)" >&2; exit 1; }
    pid=$(cat "$dir/chain.pid")
    start=$SECONDS
    while [[ ! -f $dir/$phase.rc && ! -f $dir/$phase.skipped ]]; do
      if ! kill -0 "$pid" 2>/dev/null; then
        # The chain writes the result before it ends; look once more, then give up.
        [[ -f $dir/$phase.rc || -f $dir/$phase.skipped ]] && break
        cat "$dir/chain.log" >&2 || true
        echo "server_checks: background run ended without a $phase result" >&2
        exit 1
      fi
      sleep "$poll"
    done
    waited=$((SECONDS - start))
    if [[ -f $dir/$phase.skipped ]]; then
      cat "$dir/$phase.skipped" >&2
      exit 1
    fi
    cat "$dir/$phase.log"
    rc=$(cat "$dir/$phase.rc")
    printf '%s: %ss (exit %s)\n%s wait: %ss\n' "$phase" "$(cat "$dir/$phase.secs")" "$rc" "$phase" "$waited" |
      tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
    exit "$rc"
    ;;
  *)
    echo "usage: $0 start | wait typecheck|server-tests" >&2
    exit 2
    ;;
esac
