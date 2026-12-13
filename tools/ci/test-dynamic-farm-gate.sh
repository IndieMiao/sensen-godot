#!/usr/bin/env bash
# Negative controls for tools/ci/dynamic_farm_tests.sh. Runs a copy of the script in a
# throwaway tree with a fake Godot whose "test files" are shell snippets, so no real
# Godot, import or repository test is involved. Each case checks the report row and
# the exit status the CI step would see.
set -euo pipefail
src=$(cd "$(dirname "$0")/../.." && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
dir=$root/tests/dynamic_farm
mkdir -p "$root/tools/ci" "$dir/fixtures/r4" "$root/bin" "$root/no-openssl"
cp "$src/tools/ci/dynamic_farm_tests.sh" "$root/tools/ci/"
cp -R "$src/tools/ci/dynamic_farm_summaries" "$root/tools/ci/"
summaries=$root/tools/ci/dynamic_farm_summaries
cp "$src/tests/dynamic_farm/retry_https_fixture.py" "$dir/"
echo '{}' >"$dir/fixtures/r4/p-1.json"
(cd "$dir/fixtures/r4" && sha256sum p-1.json >SHA256SUMS)

# Fake Godot: run res://<file> (a shell snippet) with the arguments after "--".
cat >"$root/bin/godot" <<'EOF'
#!/usr/bin/env bash
script=
while (($#)); do
  case $1 in --script) script=${2#res://}; shift 2 ;; --) shift; break ;; *) shift ;; esac
done
exec bash "$script" "$@"
EOF
# An openssl that always fails, for the TLS fixture cases.
printf '#!/bin/sh\necho "fake openssl: unavailable" >&2\nexit 1\n' >"$root/no-openssl/openssl"
chmod +x "$root/bin/godot" "$root/no-openssl/openssl"

t() { printf '%s\n' "$2" >"$dir/$1.gd"; }
t test_ok 'echo "DYNAMIC_WALK_TESTS checks=3 failures=0"'
t test_ratio_ok 'echo "PREVIEW HOST 12/12"'
# C-63 #1: a zero-check summary followed by ordinary "a/b" or "checks=" output.
t test_zero_then_ratio 'echo "DYNAMIC_WALK_TESTS checks=0 failures=0"; echo "reachable 4/4"'
t test_zero_then_checks 'echo "DYNAMIC_PALETTE_TESTS checks=0 failures=0"; echo "OTHER checks=5 failures=0"'
t test_ratio_only_unknown 'echo "reachable 4/4"; echo "UNKNOWN_TESTS checks=4 failures=0"'
t test_two_summaries 'echo "DYNAMIC_WALK_TESTS checks=2 failures=0"; echo "PREVIEW HOST 2/2"'
t test_failures 'echo "DYNAMIC_EDGE_TESTS legacy=false checks=2 failures=1"'
t test_ratio_failures 'echo "DYNAMIC SELECTION 3/4"'
t test_ansi_ok 'printf "\033[1mDYNAMIC_CORE_GRASS_EDGE parcels=1 checks=5 failures=0\033[0m \n"'
# Gets the fixture's origin and two CA files; fails if they are not real.
t test_read_retries_https '[[ $1 == https://127.0.0.1:* && -s $2 && -s $3 ]] || exit 3
curl -sS --cacert "$2" "$1/parcel-catalog.json" -o /dev/null -w "%{http_code}\n" | grep -qx 404 || exit 4
echo "DYNAMIC HTTPS RETRIES 1/1"'
for name in hang_a hang_b hang_c; do t "test_$name" 'echo "started"; exec sleep 60'; done
t test_hang_d 'echo "started"; exec sleep 60'
# C-446: each parallel worker has its own user:// (XDG_DATA_HOME) seeded from the caller's.
for name in xdg_a xdg_b; do
  t "test_$name" 'own=$XDG_DATA_HOME/godot/app_userdata/GateApp
[[ $XDG_DATA_HOME != "$GATE_XDG" && -f $own/seed.txt ]] || exit 5
mkdir "$own/only_mine" || exit 6
sleep 1; echo "DYNAMIC_WALK_TESTS checks=1 failures=0"'
done
# Ignores TERM (inherited by sleep): only the KILL kill_after later ends it.
t test_hang_stubborn 'trap "" TERM; echo "started"; exec sleep 60'
t test_exit3 'echo "DYNAMIC_WALK_TESTS checks=1 failures=0"; exit 3'

pass=0
# Set by the caller (the CI step): the crash case below must then really get a core (and a
# stack when there is gdb; crash_tools only warns when it cannot install gdb, C-794).
want_stacks=${DYNAMIC_FARM_CORE_DIR:-}
have_gdb=
gdb --version >/dev/null 2>&1 && have_gdb=1
# path_without DIR NAME...: DIR gets a link to every executable on PATH except the NAMEs.
path_without() {
  local farm=$1 d f n skip path_dirs
  shift
  mkdir -p "$farm"
  IFS=: read -ra path_dirs <<<"$PATH"
  for d in "${path_dirs[@]}"; do
    for f in "$d"/*; do
      n=${f##*/}
      [[ -f $f && -x $f && ! -e $farm/$n ]] || continue
      for skip; do [[ $n == "$skip" ]] && continue 2; done
      ln -s "$f" "$farm/$n"
    done
  done
}
# run <expected exit> <env assignments...> -- <test names...>
run() {
  local want=$1 rc=0 envs=()
  shift
  while [[ $1 != -- ]]; do envs+=("$1"); shift; done
  shift
  env -u CI -u GITHUB_STEP_SUMMARY -u DYNAMIC_FARM_CORE_DIR -u DYNAMIC_FARM_CORE_KEEP GODOT_BIN="$root/bin/godot" DYNAMIC_FARM_REPORT="$root/report.md" \
    "${envs[@]}" "$root/tools/ci/dynamic_farm_tests.sh" "$@" >"$root/out.log" 2>&1 || rc=$?
  if [[ $rc != "$want" ]]; then
    cat "$root/out.log" >&2
    echo "FAIL: expected exit $want, got $rc for: ${envs[*]} $*" >&2
    exit 1
  fi
}
# row <file> <result> <note substring>
row() {
  if ! grep -F "| $1.gd | $2 |" "$root/report.md" | grep -Fq -- "$3"; then
    cat "$root/report.md" >&2
    echo "FAIL: expected row '$1.gd | $2' containing '$3'" >&2
    exit 1
  fi
  pass=$((pass + 1))
  echo "ok: $1.gd -> $2 ${3:+($3)}"
}

echo "== summary lines (known prefixes, exactly one)"
run 1 DYNAMIC_FARM_TIMEOUT=10 -- test_ok test_ratio_ok test_ansi_ok test_zero_then_ratio \
  test_zero_then_checks test_ratio_only_unknown test_two_summaries test_failures test_ratio_failures
row test_ok PASS ''
row test_ratio_ok PASS ''
row test_ansi_ok PASS ''
row test_zero_then_ratio FAIL '0 checks ran'
row test_zero_then_checks FAIL '0 checks ran'
row test_ratio_only_unknown FAIL 'no known summary line'
row test_two_summaries FAIL '2 summary lines'
row test_failures FAIL '1 failures'
row test_ratio_failures FAIL '1 failures'
run 0 DYNAMIC_FARM_TIMEOUT=10 -- test_ok test_ratio_ok
row test_ok PASS ''

# C-339: a new prefix is one new file in dynamic_farm_summaries/, the script is unchanged.
echo "== summary prefix files"
t test_new_checks 'echo "C339_NEW_TESTS checks=2 failures=0"'
t test_new_ratio 'echo "C339 NEW RATIO 2/2"'
run 1 DYNAMIC_FARM_TIMEOUT=10 -- test_new_checks test_new_ratio
row test_new_checks FAIL 'no known summary line'
row test_new_ratio FAIL 'no known summary line'
echo C339_NEW_TESTS >"$summaries/checks/c339_new_tests"
printf 'C339 NEW RATIO' >"$summaries/ratio/c339_new_ratio" # no final newline still counts
run 0 DYNAMIC_FARM_TIMEOUT=10 -- test_new_checks test_new_ratio
row test_new_checks PASS ''
row test_new_ratio PASS ''
# A prefix in the other form's directory does not match that form.
mv "$summaries/ratio/c339_new_ratio" "$summaries/checks/"
run 1 DYNAMIC_FARM_TIMEOUT=10 -- test_new_ratio
row test_new_ratio FAIL 'no known summary line'
rm "$summaries/checks/c339_new_ratio"
# Malformed prefix files stop the run before any test, with exit 1.
for bad in 'TWO\nLINES' 'lower_case' 'A|B' 'TRAILING ' 'DOUBLE  SPACE' ''; do
  printf "$bad" >"$summaries/checks/c339_bad"
  rm -f "$root/report.md"
  run 1 DYNAMIC_FARM_TIMEOUT=10 -- test_ok
  if [[ -e $root/report.md ]] || ! grep -Fq 'must hold one summary prefix line' "$root/out.log"; then
    cat "$root/out.log" >&2
    echo "FAIL: malformed prefix file '$bad' did not stop the run" >&2
    exit 1
  fi
  pass=$((pass + 1))
  echo "ok: malformed prefix file '$bad' stops the run"
done
rm "$summaries/checks/c339_bad"
mv "$summaries" "$root/summaries.off"
run 1 DYNAMIC_FARM_TIMEOUT=10 -- test_ok
grep -Fq 'no summary prefixes' "$root/out.log"
mv "$root/summaries.off" "$summaries"
pass=$((pass + 1))
echo "ok: no prefix files stops the run"

echo "== loopback TLS fixture"
run 1 CI=1 PATH="$root/no-openssl:$PATH" -- test_ok test_read_retries_https
row test_read_retries_https FAIL 'required with CI=1'
run 1 CI=true PATH="$root/no-openssl:$PATH" -- test_ok test_read_retries_https
row test_read_retries_https FAIL 'required with CI=1'
run 0 PATH="$root/no-openssl:$PATH" -- test_ok test_read_retries_https
row test_read_retries_https SKIPPED 'see Skipped'
grep -Fq '| test_read_retries_https.gd | loopback TLS fixture could not start' "$root/report.md"
# Positive control: real openssl and fixture under CI=1.
run 0 CI=1 -- test_read_retries_https
row test_read_retries_https PASS ''

# out <text>: the step's output holds this line (its last lines are the failure summary).
out() {
  if ! grep -Fxq -- "$1" "$root/out.log"; then
    cat "$root/out.log" >&2
    echo "FAIL: expected the output line '$1'" >&2
    exit 1
  fi
  pass=$((pass + 1))
  echo "ok: output says '$1'"
}
# outre <ERE>: as out, for a whole line matching the pattern.
outre() {
  if ! grep -Eq -- "$1" "$root/out.log"; then
    cat "$root/out.log" >&2
    echo "FAIL: expected an output line matching '$1'" >&2
    exit 1
  fi
  pass=$((pass + 1))
  echo "ok: output matches '$1'"
}

echo "== per-file and total time limits (one file at a time, as before C-446)"
start=$SECONDS
run 1 DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_TIMEOUT=3 DYNAMIC_FARM_TOTAL_TIMEOUT=8 -- test_hang_a test_hang_b test_hang_c test_ok
took=$((SECONDS - start))
row test_hang_a TIMEOUT 'killed after 3s'
row test_hang_b TIMEOUT 'killed after 3s'
row test_hang_c TIMEOUT '8s total budget'
row test_ok 'NOT RUN' 'total budget 8s used up'
grep -Fq 'dynamic_farm: 0 passed, 4 failed' "$root/report.md"
if ((took > 14)); then
  echo "FAIL: total budget 8s, run took ${took}s" >&2
  exit 1
fi
echo "ok: report written after ${took}s for an 8s budget"
# C-446: the failure summary says the budget ran out and names the killed and unrun files.
grep -Fq '**时限用完: the 8s total budget ran out.** Killed at the budget: test_hang_c.gd. Not run: test_ok.gd.' "$root/report.md"
out '  killed at the budget: test_hang_c.gd'
out '  not run: test_ok.gd'
outre '^dynamic_farm FAILED: 时限用完 \(total budget 8s used up after [0-9]+s\)$'
grep -Fq '::error title=dynamic_farm 时限用完::' "$root/out.log"
# Killed by the per-file limit only is a TIMEOUT failure, not 时限用完.
if grep -Fq -e 'killed at the budget: test_hang_a' -e 'killed at the budget: test_hang_b' "$root/out.log"; then
  echo "FAIL: a per-file timeout was reported as the total budget" >&2
  exit 1
fi
out 'dynamic_farm FAILED files:'
out '  test_hang_a.gd'

echo "== side by side (C-446): same results, gates unchanged"
start=$SECONDS
run 1 DYNAMIC_FARM_JOBS=3 DYNAMIC_FARM_TIMEOUT=3 DYNAMIC_FARM_TOTAL_TIMEOUT=60 -- \
  test_ok test_exit3 test_hang_a test_hang_stubborn test_ratio_ok test_failures test_zero_then_ratio
took=$((SECONDS - start))
row test_ok PASS ''
row test_exit3 FAIL 'exit 3'
row test_hang_a TIMEOUT 'killed after 3s'
row test_hang_stubborn TIMEOUT 'killed after 3s'
row test_ratio_ok PASS ''
row test_failures FAIL '1 failures'
row test_zero_then_ratio FAIL '0 checks ran'
grep -Fq 'dynamic_farm: 2 passed, 5 failed' "$root/report.md"
grep -Fq '60s in total, 3 files at a time' "$root/report.md"
if grep -Fq '时限用完' "$root/out.log"; then
  echo "FAIL: per-file timeouts within the budget were reported as 时限用完" >&2
  exit 1
fi
# One at a time this is 3 s + (3 s and 10 s to KILL) at least; side by side the hangs overlap.
if ((took > 18)); then
  echo "FAIL: three at a time took ${took}s" >&2
  exit 1
fi
echo "ok: three at a time in ${took}s"
# Rows keep the order of the files asked for, whatever finished first.
sed '/^### Skipped/q' "$root/report.md" | grep -E '^\| test_' | cut -d'|' -f2 | tr -d ' ' >"$root/order"
printf '%s.gd\n' test_ok test_exit3 test_hang_a test_hang_stubborn test_ratio_ok test_failures test_zero_then_ratio |
  diff - "$root/order"
pass=$((pass + 1))
echo "ok: report rows in the order asked for"
run 0 DYNAMIC_FARM_JOBS=4 DYNAMIC_FARM_TIMEOUT=10 -- test_ok test_ratio_ok test_ansi_ok
row test_ansi_ok PASS ''
# Passing files print one line each; failing ones print their whole output.
outre '^PASS test_ok\.gd \(exit 0, [0-9]+s, 3 checks\)$'
run 1 DYNAMIC_FARM_JOBS=2 DYNAMIC_FARM_TIMEOUT=10 -- test_ok test_exit3
outre '^::group::test_exit3\.gd \(exit 3, [0-9]+s\)$'
out 'FAIL test_exit3.gd: exit 3'
run 0 DYNAMIC_FARM_JOBS=2 DYNAMIC_FARM_VERBOSE=1 DYNAMIC_FARM_TIMEOUT=10 -- test_ok test_ratio_ok
outre '^::group::test_ok\.gd \(exit 0, [0-9]+s\)$'
out 'PREVIEW HOST 12/12'

echo "== side by side, total budget used up"
start=$SECONDS
run 1 DYNAMIC_FARM_JOBS=2 DYNAMIC_FARM_TIMEOUT=3 DYNAMIC_FARM_TOTAL_TIMEOUT=5 -- \
  test_hang_a test_hang_b test_hang_c test_hang_d test_ok
took=$((SECONDS - start))
row test_hang_a TIMEOUT 'killed after 3s'
row test_hang_b TIMEOUT 'killed after 3s'
row test_hang_c TIMEOUT '5s total budget'
row test_hang_d TIMEOUT '5s total budget'
row test_ok 'NOT RUN' 'total budget 5s used up'
grep -Fq '**时限用完: the 5s total budget ran out.** Killed at the budget: test_hang_c.gd test_hang_d.gd. Not run: test_ok.gd.' "$root/report.md"
out '  killed at the budget: test_hang_c.gd'
out '  killed at the budget: test_hang_d.gd'
out '  not run: test_ok.gd'
if ((took > 10)); then
  echo "FAIL: total budget 5s, run took ${took}s" >&2
  exit 1
fi
echo "ok: report written after ${took}s for a 5s budget"

echo "== side by side, each worker its own user://"
gate_xdg=$root/xdg
mkdir -p "$gate_xdg/godot/app_userdata/GateApp"
echo seeded >"$gate_xdg/godot/app_userdata/GateApp/seed.txt"
printf '[application]\n\nconfig/name="GateApp"\n' >"$root/project.godot"
run 0 DYNAMIC_FARM_JOBS=2 XDG_DATA_HOME="$gate_xdg" GATE_XDG="$gate_xdg" -- test_xdg_a test_xdg_b
row test_xdg_a PASS ''
row test_xdg_b PASS ''
if [[ -e $gate_xdg/godot/app_userdata/GateApp/only_mine ]]; then
  echo "FAIL: a worker wrote to the caller's user://" >&2
  exit 1
fi
echo "ok: the caller's user:// is untouched"
# One at a time keeps the caller's user:// (as before C-446): the workers' copy check fails.
run 1 DYNAMIC_FARM_JOBS=1 XDG_DATA_HOME="$gate_xdg" GATE_XDG="$gate_xdg" -- test_xdg_a
row test_xdg_a FAIL 'exit 5'
rm "$root/project.godot"

echo "== crash stacks (C-792)"
# A file that passes its checks, then aborts (as C-781's Godots did at exit). python3 is an
# ELF with libc's abort() in its stack; the shell wrapper execs it, so its PID is the core's.
t test_abort 'echo "DYNAMIC_WALK_TESTS checks=3 failures=0"; exec python3 -c "import os; os.abort()"'
t test_term 'echo "DYNAMIC_WALK_TESTS checks=3 failures=0"; kill -TERM $$'
cores=$root/cores
run 1 DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_CORE_DIR="$cores" DYNAMIC_FARM_TIMEOUT=30 -- test_ok test_abort test_term
row test_ok PASS ''
row test_term FAIL 'exit 143; signal SIGTERM, no core file (PID '
nogdb_note='no gdb, stack not printed (没有 gdb，未打栈)'
path_without "$root/no-gdb" gdb
if grep -Fq -e 'names no PID file or apport' -e 'exit 134; signal SIGABRT, no core file' "$root/out.log" "$root/report.md"; then
  # A caller that sets DYNAMIC_FARM_CORE_DIR (the workflow's dynamic_farm step, after its
  # crash_tools step set a core_pattern) needs a core; elsewhere it is skipped.
  if [[ -n $want_stacks ]]; then
    cat "$root/out.log" >&2
    echo "FAIL: DYNAMIC_FARM_CORE_DIR is set but no core was written here" >&2
    exit 1
  fi
  echo "skip: the abort case needs a core_pattern with %p (or apport)"
elif [[ -z $have_gdb ]]; then
  # C-794: crash_tools could not install gdb. The core is still saved; the stack checks skip.
  row test_abort FAIL "exit 134; core saved as $cores/test_abort.core; $nogdb_note"
  [[ -s $cores/test_abort.core && ! -e $cores/test_abort.stack.txt ]]
  echo "skip: no gdb here, the crash stack checks"
else
  row test_abort FAIL 'exit 134; core dumped: stack in the log, saved as '"$cores/test_abort.stack.txt"
  outre '^::group::test_abort\.gd crash stack \(gdb, /[^;]+; core: '"$cores"'/test_abort\.core\)$'
  # libc's abort() is in the crashing thread's stack, in the log and the saved stack text.
  outre '^#[0-9]+ +(0x[0-9a-f]+ in )?(__GI_)?abort \('
  grep -Eq '^#[0-9]+ +(0x[0-9a-f]+ in )?(__GI_)?abort \(' "$cores/test_abort.stack.txt"
  [[ -s $cores/test_abort.core ]]
  out 'FAIL test_abort.gd: exit 134; core dumped: stack in the log, saved as '"$cores/test_abort.stack.txt"' with the core'
  pass=$((pass + 1))
  echo "ok: core and stack saved in $cores"
  # The CI form (crash_tools: core_pattern=<dir>/core.%p), here with the pattern overridden:
  # the file "dumps" the core just saved as core.<its PID> into <dir> and dies on SIGABRT
  # without a kernel core; the core is found by PID, moved (not copied) and its stack printed.
  pat=$root/kernel-cores
  mkdir -p "$pat"
  cp "$cores/test_abort.core" "$root/abort.core"
  t test_abort_pattern 'echo "DYNAMIC_WALK_TESTS checks=3 failures=0"; cp "$GATE_CORE" "$GATE_PAT/core.$$"; ulimit -c 0; kill -ABRT $$'
  run 1 DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_CORE_DIR="$root/cores-ci" DYNAMIC_FARM_CORE_PATTERN="$pat/core.%p" \
    GATE_CORE="$root/abort.core" GATE_PAT="$pat" -- test_abort_pattern
  row test_abort_pattern FAIL 'exit 134; core dumped: stack in the log, saved as '"$root/cores-ci/test_abort_pattern.stack.txt"
  outre '^#[0-9]+ +(0x[0-9a-f]+ in )?(__GI_)?abort \('
  [[ -s $root/cores-ci/test_abort_pattern.core && -z $(ls -A "$pat") ]]
  pass=$((pass + 1))
  echo "ok: a core_pattern file named by PID is moved and its stack printed"
  # C-794: the same crash with no gdb on PATH keeps its core and says the stack is not printed.
  run 1 PATH="$root/no-gdb" DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_CORE_DIR="$root/cores-nogdb" DYNAMIC_FARM_TIMEOUT=30 -- test_abort
  row test_abort FAIL "exit 134; core saved as $root/cores-nogdb/test_abort.core; $nogdb_note"
  out "FAIL test_abort.gd: exit 134; core saved as $root/cores-nogdb/test_abort.core; $nogdb_note"
  [[ -s $root/cores-nogdb/test_abort.core && ! -e $root/cores-nogdb/test_abort.stack.txt ]]
fi
if [[ -s $cores/test_abort.core ]]; then
  # C-794: DYNAMIC_FARM_CORE_KEEP=1: the first crash keeps its core, the next only its stack text.
  t test_abort_b 'echo "DYNAMIC_WALK_TESTS checks=3 failures=0"; exec python3 -c "import os; os.abort()"'
  cap=$root/cores-cap
  run 1 DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_CORE_DIR="$cap" DYNAMIC_FARM_CORE_KEEP=1 DYNAMIC_FARM_TIMEOUT=30 -- test_abort test_abort_b
  if [[ -n $have_gdb ]]; then
    row test_abort FAIL "exit 134; core dumped: stack in the log, saved as $cap/test_abort.stack.txt with the core"
    row test_abort_b FAIL "exit 134; core dumped: stack in the log, saved as $cap/test_abort_b.stack.txt; core not kept (DYNAMIC_FARM_CORE_KEEP=1 reached)"
    outre '^::group::test_abort_b\.gd crash stack \(gdb, /[^;]+; core: not kept\)$'
    [[ -s $cap/test_abort_b.stack.txt ]]
  else
    row test_abort FAIL "exit 134; core saved as $cap/test_abort.core; $nogdb_note"
    row test_abort_b FAIL "exit 134; core not kept (DYNAMIC_FARM_CORE_KEEP=1 reached); $nogdb_note"
  fi
  [[ -s $cap/test_abort.core && ! -e $cap/test_abort_b.core ]]
  echo "ok: only DYNAMIC_FARM_CORE_KEEP cores are kept"
fi
# Passing, failing (no signal) and timed-out files print and gate exactly as without it.
# Times vary: seconds in the text and the table's numeric cells (twice: adjacent cells share a |).
norm() { sed -E 's/[0-9]+s\b/Ns/g; s/\| [0-9]+ \|/| N |/g; s/\| [0-9]+ \|/| N |/g' "$1"; }
run 1 DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_TIMEOUT=3 -- test_ok test_ratio_ok test_exit3 test_failures test_hang_a
norm "$root/out.log" >"$root/plain.log"
# A file pattern as in CI, whatever this host's core_pattern is (a pipe adds a warning line).
run 1 DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_TIMEOUT=3 DYNAMIC_FARM_CORE_DIR="$root/cores-empty" \
  DYNAMIC_FARM_CORE_PATTERN="$root/cores-empty/core.%p" -- test_ok test_ratio_ok test_exit3 test_failures test_hang_a
norm "$root/out.log" | diff "$root/plain.log" -
row test_exit3 FAIL 'exit 3 |'
row test_hang_a TIMEOUT 'killed after 3s |'
pass=$((pass + 1))
echo "ok: same output and exit with DYNAMIC_FARM_CORE_DIR when nothing dumps core"

echo "== core limit, no gdb (C-794), with stand-in cores on any host"
# Each file leaves a text "core" as core.<its PID> where the overridden pattern points and
# dies on SIGABRT without a kernel core; there is no gdb on PATH. A second later, so its
# time is past the PID file's where -nt compares whole seconds (macOS's bash 3.2).
for name in a b c; do
  t "test_fakecore_$name" 'echo "DYNAMIC_WALK_TESTS checks=3 failures=0"; sleep 1; echo core >"$GATE_PAT/core.$$"; ulimit -c 0; kill -ABRT $$'
done
fake=$root/fake-kernel
mkdir -p "$fake"
run 1 PATH="$root/no-gdb" DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_CORE_DIR="$root/cores-fake" DYNAMIC_FARM_CORE_KEEP=1 \
  DYNAMIC_FARM_CORE_PATTERN="$fake/core.%p" GATE_PAT="$fake" -- test_fakecore_a test_fakecore_b
row test_fakecore_a FAIL "exit 134; core saved as $root/cores-fake/test_fakecore_a.core; $nogdb_note"
row test_fakecore_b FAIL "exit 134; core not kept (DYNAMIC_FARM_CORE_KEEP=1 reached); $nogdb_note"
out "FAIL test_fakecore_b.gd: exit 134; core not kept (DYNAMIC_FARM_CORE_KEEP=1 reached); $nogdb_note"
[[ -s $root/cores-fake/test_fakecore_a.core && $(ls "$root/cores-fake") == test_fakecore_a.core && -z $(ls -A "$fake") ]]
# Side by side the limit still holds: three crashes, two cores kept (the default).
run 1 PATH="$root/no-gdb" DYNAMIC_FARM_JOBS=3 DYNAMIC_FARM_CORE_DIR="$root/cores-fake3" \
  DYNAMIC_FARM_CORE_PATTERN="$fake/core.%p" GATE_PAT="$fake" -- test_fakecore_a test_fakecore_b test_fakecore_c
kept=$(ls "$root/cores-fake3" | wc -l)
if ((kept != 2)) || [[ $(grep -Fc 'core not kept (DYNAMIC_FARM_CORE_KEEP=2 reached)' "$root/report.md") != 1 ]]; then
  cat "$root/out.log" >&2
  echo "FAIL: want 2 of 3 cores kept side by side, got $kept" >&2
  exit 1
fi
pass=$((pass + 1))
echo "ok: DYNAMIC_FARM_CORE_KEEP cores kept, the rest removed; without gdb the log says the stack is not printed"

echo "== settings must be positive whole numbers"
for bad in DYNAMIC_FARM_JOBS=0 DYNAMIC_FARM_JOBS=two DYNAMIC_FARM_TOTAL_TIMEOUT=-5 DYNAMIC_FARM_TOTAL_TIMEOUT=18m \
  DYNAMIC_FARM_TIMEOUT=1.5 DYNAMIC_FARM_TIMEOUT=x; do
  rm -f "$root/report.md"
  run 1 "$bad" -- test_ok
  if [[ -e $root/report.md ]] || ! grep -Fq "$bad must be a positive whole number" "$root/out.log"; then
    cat "$root/out.log" >&2
    echo "FAIL: '$bad' did not stop the run" >&2
    exit 1
  fi
  pass=$((pass + 1))
  echo "ok: '$bad' stops the run"
done
for bad in DYNAMIC_FARM_CORE_KEEP=-1 DYNAMIC_FARM_CORE_KEEP=two DYNAMIC_FARM_CORE_KEEP=1.5; do
  rm -f "$root/report.md"
  run 1 "$bad" -- test_ok
  if [[ -e $root/report.md ]] || ! grep -Fq "$bad must be a whole number (0 or more)" "$root/out.log"; then
    cat "$root/out.log" >&2
    echo "FAIL: '$bad' did not stop the run" >&2
    exit 1
  fi
  pass=$((pass + 1))
  echo "ok: '$bad' stops the run"
done
run 0 DYNAMIC_FARM_CORE_KEEP=0 DYNAMIC_FARM_TIMEOUT=10 -- test_ok

# C-207: macOS has no GNU timeout (and mac-mini no gtimeout); the script falls back to
# perl. A PATH with every tool but those two runs the same limits through it.
echo "== time limits without timeout or gtimeout (the perl fallback, as on macOS)"
nt=$root/no-timeout
path_without "$nt" timeout gtimeout
if PATH=$nt command -v timeout >/dev/null || PATH=$nt command -v gtimeout >/dev/null; then
  echo "FAIL: timeout still on the stripped PATH" >&2
  exit 1
fi
start=$SECONDS
run 1 PATH="$nt" DYNAMIC_FARM_JOBS=1 DYNAMIC_FARM_TIMEOUT=3 DYNAMIC_FARM_TOTAL_TIMEOUT=60 -- test_ok test_exit3 test_hang_a test_hang_stubborn
took=$((SECONDS - start))
row test_ok PASS ''
row test_exit3 FAIL 'exit 3'
row test_hang_a TIMEOUT 'killed after 3s'
row test_hang_stubborn TIMEOUT 'killed after 3s'
if ((took > 24)); then
  echo "FAIL: 3s + (3s and 10s to KILL) took ${took}s" >&2
  exit 1
fi
run 0 PATH="$nt" DYNAMIC_FARM_TIMEOUT=10 -- test_ok test_ratio_ok
row test_ratio_ok PASS ''

echo "dynamic_farm gate controls: $pass rows as expected"
