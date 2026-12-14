#!/usr/bin/env bash
# Run every tests/dynamic_farm/test_*.gd as a headless --script, each under its
# own timeout, against the repository's fixed r4 parcel fixtures. Needs an
# already imported project (CI: the build step's `run_tests.sh --ci-import`).
#
#   tools/ci/dynamic_farm_tests.sh            # all test files
#   tools/ci/dynamic_farm_tests.sh test_walk  # only the named files
#
# A file passes only if Godot exits 0 within the limit, prints no SCRIPT ERROR
# and prints exactly one summary line with a known prefix (SUMMARY_* below)
# reporting a non-zero check count with no failures. A hang is killed and
# reported as TIMEOUT (a failure). Anything that cannot run here is reported in
# its own "Skipped" section and never counts as a pass. With CI=1 (or true) the
# loopback TLS fixture for test_read_retries_https.gd must start, otherwise
# that file FAILs; locally it is skipped.
#
# Env (each a positive whole number of seconds or files):
#   DYNAMIC_FARM_TIMEOUT        per file (default 180).
#   DYNAMIC_FARM_TOTAL_TIMEOUT  wall clock for all files together (default 1080, below
#                               the CI step's 20 minutes). Each file's limit is clipped
#                               to what is left; files not started when it runs out are
#                               NOT RUN failures, so the report is always written, and
#                               the summary says "时限用完" with the killed and not-run files.
#   DYNAMIC_FARM_JOBS           files run side by side (C-446; default 3 on Linux, 1
#                               elsewhere). Most files wait on frames, so their times
#                               barely change side by side. With more than one, every
#                               worker gets its own user:// (XDG_DATA_HOME, Linux only),
#                               seeded with a copy of the project's current one, so files
#                               never share or race on saved state. 1 runs one file
#                               after another exactly as before.
#   DYNAMIC_FARM_VERBOSE=1      also print the full output of passing files (by default a
#                               passing file is one line; failures always print in full).
#   DYNAMIC_FARM_REPORT         optional path for the Markdown report (it is also
#                               appended to $GITHUB_STEP_SUMMARY when set).
#   DYNAMIC_FARM_CORE_DIR       optional (C-792): crash stacks. Lifts the core size limit and,
#                               when a file's Godot leaves a core (it died on a signal, e.g.
#                               the abort at exit in C-781), moves it here as <file>.core, has
#                               gdb write <file>.stack.txt next to it (exe taken from the core's
#                               own mappings) and prints that stack in the log after the file's
#                               output. The core is found by the Godot's PID where the kernel's
#                               core_pattern puts it: a file pattern naming the PID (%p, or
#                               core_uses_pid) or Ubuntu's apport (/var/lib/apport/coredump).
#                               Passing files print and gate exactly as without it. Linux only.
#                               Without gdb (C-794) the core is still saved and the note says
#                               "no gdb, stack not printed (没有 gdb，未打栈)".
#   DYNAMIC_FARM_CORE_KEEP      cores kept in DYNAMIC_FARM_CORE_DIR per run (C-794; default 2, 0
#                               keeps none; a Godot core is ~160 MB). Later crashes keep only
#                               their stack text.
# Negative controls for this script: tools/ci/test-dynamic-farm-gate.sh.
#
# Adding a test (C-339): nothing in this script changes. Put test_<name>.gd in
# tests/dynamic_farm (every test_*.gd there runs) and, if its summary prefix is
# new, add one file for it under tools/ci/dynamic_farm_summaries/ (see SUMMARY_*
# below). Separate files, so cards adding tests side by side do not conflict.
set -uo pipefail
cd "$(dirname "$0")/../.."
GODOT_BIN=${GODOT_BIN:-$(command -v godot || true)}
limit=${DYNAMIC_FARM_TIMEOUT:-180}
total_limit=${DYNAMIC_FARM_TOTAL_TIMEOUT:-1080}
if [[ $(uname -s) == Linux ]]; then default_jobs=3; else default_jobs=1; fi
jobs=${DYNAMIC_FARM_JOBS:-$default_jobs}
verbose=0
[[ ${DYNAMIC_FARM_VERBOSE:-} == 1 ]] && verbose=1
for setting in "DYNAMIC_FARM_TIMEOUT=$limit" "DYNAMIC_FARM_TOTAL_TIMEOUT=$total_limit" "DYNAMIC_FARM_JOBS=$jobs"; do
  if [[ ! ${setting#*=} =~ ^[1-9][0-9]{0,5}$ ]]; then
    echo "dynamic_farm: $setting must be a positive whole number" >&2
    exit 1
  fi
done
core_keep=${DYNAMIC_FARM_CORE_KEEP:-2}
if [[ ! $core_keep =~ ^(0|[1-9][0-9]{0,5})$ ]]; then
  echo "dynamic_farm: DYNAMIC_FARM_CORE_KEEP=$core_keep must be a whole number (0 or more)" >&2
  exit 1
fi
run_start=$(date +%s)
deadline=$((run_start + total_limit))
ci_mode=0
case ${CI:-} in 1 | true | TRUE | True) ci_mode=1 ;; esac
dir=tests/dynamic_farm
fixtures=$dir/fixtures/r4
# The same offline settings as tools/run_tests.sh; Net never boots headless anyway.
export SENSEN_LANGUAGE=en SENSEN_OFFLINE=1

# The only accepted summary lines, matched against the whole (ANSI-stripped) line.
# Each known prefix is its own one-line file (C-339: no shared list for every new
# test to edit and collide on), in the directory of its form:
#   dynamic_farm_summaries/checks/  "<PREFIX>[ key=value...] checks=N failures=M"
#   dynamic_farm_summaries/ratio/   "<PREFIX> passed/total"
# A new test file adds a file named after its prefix (lower case, spaces as _)
# holding just the prefix, e.g. checks/parcel_fishing = "PARCEL_FISHING";
# without it the test fails with "no known summary line". An unreadable or
# malformed prefix file stops the run.
summaries=tools/ci/dynamic_farm_summaries
SUMMARY_CHECKS=()
SUMMARY_RATIO=()
for form in checks ratio; do
  for file in "$summaries/$form"/*; do
    [[ -f $file ]] || continue
    prefix=
    lines=0
    while IFS= read -r line || [[ -n $line ]]; do prefix=$line; lines=$((lines + 1)); done <"$file"
    # Capitals, digits, _ and single inner spaces (no ERE metacharacters) for the regex.
    if ((lines != 1)) || [[ ! $prefix =~ ^[[:upper:][:digit:]_]+( [[:upper:][:digit:]_]+)*$ ]]; then
      echo "dynamic_farm: $file must hold one summary prefix line (A-Z, 0-9, _, single spaces)" >&2
      exit 1
    fi
    if [[ $form == checks ]]; then SUMMARY_CHECKS+=("$prefix"); else SUMMARY_RATIO+=("$prefix"); fi
  done
done
if ((${#SUMMARY_CHECKS[@]} == 0 || ${#SUMMARY_RATIO[@]} == 0)); then
  echo "dynamic_farm: no summary prefixes in $summaries/checks or $summaries/ratio" >&2
  exit 1
fi
summary_checks_re="^($(IFS='|'; echo "${SUMMARY_CHECKS[*]}"))( [a-z_]+=[^ ]*)* checks=([0-9]+) failures=([0-9]+)\$"
summary_ratio_re="^($(IFS='|'; echo "${SUMMARY_RATIO[*]}")) ([0-9]+)/([0-9]+)\$"

work=$(mktemp -d)
mkdir -p "$work/claim" "$work/res" "$work/pids" "$work/kept"
worker_pids=()
# Stops the workers, then whatever they left running: each worker keeps the PID of its
# current timed Godot (GNU timeout passes the TERM on) and of a TLS fixture in $work/pids.
cleanup() {
  local pid file
  for pid in ${worker_pids[@]+"${worker_pids[@]}"}; do kill "$pid" 2>/dev/null; done
  for file in "$work"/pids/*; do
    [[ -f $file ]] || continue
    read -r pid <"$file" && [[ -n $pid ]] && kill "$pid" 2>/dev/null
  done
  wait 2>/dev/null
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# C-792: where the kernel writes a core (core_from), when DYNAMIC_FARM_CORE_DIR asks for them.
core_dir=${DYNAMIC_FARM_CORE_DIR:-}
core_from=
if [[ -n $core_dir ]]; then
  mkdir -p "$core_dir" && core_dir=$(cd "$core_dir" && pwd) || exit 1
  ulimit -c unlimited 2>/dev/null || ulimit -c "$(ulimit -H -c)" 2>/dev/null
  # DYNAMIC_FARM_CORE_PATTERN stands in for the kernel's pattern in the gate controls only.
  pattern=${DYNAMIC_FARM_CORE_PATTERN-$(cat /proc/sys/kernel/core_pattern 2>/dev/null)}
  case $pattern in
    '|'*/apport*) core_from=/var/lib/apport/coredump ;; # Ubuntu's default handler
    '|'* | '') ;;
    *)
      # A relative pattern is in the crashing process's directory: the root (--path .).
      from=.
      [[ $pattern == */* ]] && from=${pattern%/*}
      [[ $from == /* ]] || from=$PWD/${from#.}
      if [[ $from != *%* ]] && [[ $pattern == *%p* || $(cat /proc/sys/kernel/core_uses_pid 2>/dev/null) == 1 ]]; then
        core_from=${from%/}
      fi
      ;;
  esac
  if [[ -z $core_from ]]; then
    echo "dynamic_farm: core_pattern '$pattern' names no PID file or apport; a crash is reported without its stack" >&2
  fi
fi

if [[ -z $GODOT_BIN || ! -x $GODOT_BIN ]]; then
  echo "dynamic_farm: GODOT_BIN is not an executable Godot" >&2
  exit 1
fi
# Pinned inputs: a changed or missing fixture is a failure, not a smaller run.
if ! (cd "$fixtures" && sha256sum --check --strict --quiet SHA256SUMS); then
  echo "dynamic_farm: fixture checksum mismatch in $fixtures" >&2
  exit 1
fi
parcels=()
while read -r _ name; do parcels+=("$fixtures/${name#\*}"); done < "$fixtures/SHA256SUMS"

# Start the loopback TLS fixture for test_read_retries_https.gd in $1 (a worker's own
# directory). Prints its Godot user args (origin, trusted CA, unrelated CA) or returns 1.
start_https_fixture() {
  local tls=$1/tls port_file=$1/tls/port
  mkdir -p "$tls"
  local cert
  for cert in trusted other; do
    openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=dynamic-farm-$cert" \
      -addext "subjectAltName=IP:127.0.0.1" -addext "basicConstraints=critical,CA:TRUE" \
      -keyout "$tls/$cert.key" -out "$tls/$cert.pem" >>"$tls/openssl.log" 2>&1 || return 1
  done
  python3 -I "$dir/retry_https_fixture.py" --cert "$tls/trusted.pem" --key "$tls/trusted.key" \
    --port-file "$port_file" --journal "$tls/journal.jsonl" >"$tls/server.log" 2>&1 &
  fixture_pid=$!
  echo "$fixture_pid" >"$work/pids/fixture.$worker"
  for _ in $(seq 50); do
    [[ -s $port_file ]] && break
    kill -0 "$fixture_pid" 2>/dev/null || return 1
    sleep 0.1
  done
  [[ -s $port_file ]] || return 1
  printf '%s\n' "https://127.0.0.1:$(cat "$port_file")" "$tls/trusted.pem" "$tls/other.pem"
}

#   limited SECONDS COMMAND...: COMMAND under a time limit, as `timeout --kill-after=10`:
# TERM at the limit and exit 124, KILL 10 s later and exit 137. GNU timeout when
# there is one, else Homebrew's gtimeout, else perl (macOS ships neither timeout).
limited() {
  if command -v timeout >/dev/null; then timeout --kill-after=10 "$@"; return; fi
  if command -v gtimeout >/dev/null; then gtimeout --kill-after=10 "$@"; return; fi
  perl -MPOSIX=WNOHANG -MTime::HiRes=sleep,time -e '
    my ($limit, @cmd) = @ARGV;
    defined(my $pid = fork) or die "fork: $!\n";
    if (!$pid) { exec { $cmd[0] } @cmd; exit 127 }
    my ($end, $termed) = (time + $limit, 0);
    while (waitpid($pid, WNOHANG) == 0) {
      if (time >= $end) {
        if ($termed) { kill "KILL", $pid; waitpid($pid, 0); exit 137 }
        kill "TERM", $pid; $termed = 1; $end = time + 10;
      }
      sleep 0.1;
    }
    exit 124 if $termed;
    exit(($? & 127) ? 128 + ($? & 127) : $? >> 8);' "$@"
}

stop_https_fixture() {
  if [[ -n $fixture_pid ]]; then
    kill "$fixture_pid" 2>/dev/null; wait "$fixture_pid" 2>/dev/null; fixture_pid=
    rm -f "$work/pids/fixture.$worker"
  fi
}

#   collect_crash NAME RC: if the file's Godot (PID in $wdir/pid) left a core, moves it to
# $core_dir/NAME.core (kept only within DYNAMIC_FARM_CORE_KEEP), writes NAME.stack.txt with
# gdb (when there is one) and appends the stack to $wdir/crash.
# Prints the report note: the stack or core it saved, or a signal exit without a core.
collect_crash() {
  local name=$1 rc=$2 pid= file found= size= tries signal= exe dest=$core_dir/$1.core stack=$core_dir/$1.stack.txt
  : >"$wdir/crash"
  ((rc > 128 && rc <= 192)) && signal=$(kill -l $((rc - 128)) 2>/dev/null)
  read -r pid <"$wdir/pid" 2>/dev/null
  # A file pattern's core is written before the exit is seen; apport (a pipe handler) may
  # still be writing it: after a signal exit wait up to 10 s for a file whose size holds.
  local waits=1
  [[ $core_from == /var/lib/apport/coredump && -n $signal ]] && waits=20
  [[ -n $pid && -n $core_from ]] || waits=0
  for ((tries = 0; tries < waits; tries++)); do
    for file in "$core_from"/*; do
      [[ -f $file && $file -nt $wdir/pid ]] || continue
      if [[ $core_from == /var/lib/apport/coredump ]]; then
        [[ ${file##*/} =~ \.$pid\.[0-9]+$ ]] && found=$file
      elif [[ ${file##*/} =~ (^|\.)$pid(\.|$) ]]; then
        found=$file
      fi
    done
    ((waits == 1)) && break
    if [[ -n $found ]]; then
      [[ $size == $(wc -c <"$found") ]] && break
      size=$(wc -c <"$found")
    fi
    sleep 0.5
  done
  [[ -n $found && $waits != 1 && $size != $(wc -c <"$found") ]] && found=
  if [[ -z $found ]]; then
    [[ -n $signal && $rc != 137 ]] && echo "signal SIG$signal, no core file (PID ${pid:-?})"
    return
  fi
  # apport's directory is root's: copy its file.
  mv -f "$found" "$dest" 2>/dev/null || cp "$found" "$dest" || return
  # C-794: the first DYNAMIC_FARM_CORE_KEEP cores of the run stay (a slot each; mkdir is atomic
  # across workers). A later one is read for its stack, then removed.
  local slot kept= not_kept="core not kept (DYNAMIC_FARM_CORE_KEEP=$core_keep reached)"
  for ((slot = 1; slot <= core_keep; slot++)); do
    mkdir "$work/kept/$slot" 2>/dev/null && { kept=1; break; }
  done
  if ! gdb --version >/dev/null 2>&1; then # none, or one that does not run
    if [[ -n $kept ]]; then
      echo "core saved as $dest; no gdb, stack not printed (没有 gdb，未打栈)"
    else
      rm -f "$dest"
      echo "$not_kept; no gdb, stack not printed (没有 gdb，未打栈)"
    fi
    return
  fi
  # The executable is the core's lowest mapped file; gdb needs it for the stack's names.
  # Its mappings go in too: a stripped Godot's frames are bare addresses, resolved later
  # against debug symbols from these load addresses.
  local maps
  maps=$(limited 60 gdb -batch -nx -iex 'set debuginfod enabled off' -c "$dest" -ex 'info proc mappings' 2>/dev/null |
    awk '$1 ~ /^0x/ && $NF ~ /^\// { if (exe == "") exe = $NF; if ($NF == exe) print }')
  exe=$(awk 'NR == 1 { print $NF }' <<<"$maps")
  [[ -n $exe && -f $exe ]] || exe=$GODOT_BIN
  {
    limited 120 gdb -batch -nx -iex 'set debuginfod enabled off' -ex 'set pagination off' \
      -iex 'set print thread-events off' -ex 'echo \n--- crashing thread ---\n' -ex 'bt' \
      -ex 'echo \n--- all threads ---\n' -ex 'thread apply all bt' "$exe" "$dest" 2>&1
    [[ -n $maps ]] && printf '\n--- %s mapped at (start end size offset file) ---\n%s\n' "$exe" "$maps"
  } >"$stack"
  local core_note=$dest
  [[ -n $kept ]] || { rm -f "$dest"; core_note="not kept"; }
  {
    echo "::group::$name.gd crash stack (gdb, $exe; core: $core_note)"
    cat "$stack"
    echo "::endgroup::"
  } >"$wdir/crash"
  if [[ -n $kept ]]; then
    echo "core dumped: stack in the log, saved as $stack with the core"
  else
    echo "core dumped: stack in the log, saved as $stack; $not_kept"
  fi
}

# Output of files finishing side by side must not interleave: one block at a time.
print_block() {
  until mkdir "$work/print.lock" 2>/dev/null; do sleep 0.1; done
  cat "$1"
  rmdir "$work/print.lock"
}

#   run_one NAME INDEX: runs one file and leaves its result in $work/res/INDEX.*:
# .row (its report row), .skip (its Skipped rows, if any) and .outcome, one line:
# pass CHECKS | fail | skip | budget (killed at the end of the total budget) | not_run.
run_one() {
  local name=$1 out=$work/res/$2 log=$wdir/$1.log block=$wdir/block args=() rc summary checks failures note= file_limit outcome
  : >"$out.skip"
  if [[ ! -f $dir/$name.gd ]]; then
    echo "| $name.gd | FAIL | – | – | file not found |" >"$out.row"; echo fail >"$out.outcome"
    echo "FAIL $name.gd: file not found" >"$block"; print_block "$block"
    return
  fi
  if [[ $name == test_parcel_farming_server ]]; then
    # Its arguments are a running C-31 server and the parcel owner's token (file header).
    echo "| $name.gd | needs a running C-31 server and the parcel owner's token; run by hand |" >"$out.skip"
    echo "| $name.gd | SKIPPED | – | – | see Skipped |" >"$out.row"; echo skip >"$out.outcome"
    return
  fi
  local remaining=$((deadline - $(date +%s)))
  if ((remaining < 1)); then
    echo "| $name.gd | NOT RUN | – | – | total budget ${total_limit}s used up (时限用完) |" >"$out.row"
    echo not_run >"$out.outcome"
    echo "NOT RUN $name.gd: 时限用完, the ${total_limit}s total budget is used up" >"$block"; print_block "$block"
    return
  fi
  if [[ $name == test_read_retries_https ]]; then
    # Not in a subshell: the fixture's PID must stay in fixture_pid for cleanup.
    if ! start_https_fixture "$wdir" >"$wdir/https_args"; then
      {
        echo "::group::$name.gd (loopback TLS fixture did not start)"
        cat "$wdir/tls/openssl.log" "$wdir/tls/server.log" 2>/dev/null
        echo "::endgroup::"
      } >"$block"
      print_block "$block"
      stop_https_fixture
      if ((ci_mode)); then
        echo "| $name.gd | FAIL | – | – | loopback TLS fixture could not start (openssl/python3); required with CI=1 |" >"$out.row"
        echo fail >"$out.outcome"
      else
        echo "| $name.gd | loopback TLS fixture could not start (openssl/python3) |" >"$out.skip"
        echo "| $name.gd | SKIPPED | – | – | see Skipped |" >"$out.row"; echo skip >"$out.outcome"
      fi
      return
    fi
    while IFS= read -r line; do args+=("$line"); done <"$wdir/https_args" # no mapfile in macOS's bash 3.2
  else
    args=("${parcels[@]}")
  fi
  # Clip this file's limit to what is left of the total budget (at least 1 s).
  remaining=$((deadline - $(date +%s)))
  file_limit=$((limit < remaining ? limit : remaining > 0 ? remaining : 1))
  local start=$SECONDS launch=()
  # C-792: a shell that writes its PID and becomes the Godot, whose core is named by that PID.
  if [[ -n $core_dir ]]; then
    rm -f "$wdir/pid"
    launch=(bash -c 'echo $$ >"$0"; exec "$@"' "$wdir/pid")
  fi
  # In the background only so cleanup can stop it (its PID is in $work/pids).
  limited "$file_limit" ${launch[@]+"${launch[@]}"} "$GODOT_BIN" --headless --path . \
    --script "res://$dir/$name.gd" -- "${args[@]}" >"$log" 2>&1 &
  local child=$!
  echo "$child" >"$work/pids/godot.$worker"
  wait "$child"
  rc=$?
  rm -f "$work/pids/godot.$worker"
  local seconds=$((SECONDS - start))
  [[ $name == test_read_retries_https ]] && stop_https_fixture
  # C-792: a core this Godot left (only looked for when it failed): stack and note.
  local crash=
  rm -f "$wdir/crash"
  [[ -n $core_dir && $rc != 0 ]] && crash=$(collect_crash "$name" "$rc")
  # Exactly one line in a known summary form (see SUMMARY_*); other "a/b" or
  # "checks=" output before or after it is never read as the summary.
  local count=0
  checks=
  failures=
  while IFS= read -r summary; do
    count=$((count + 1))
    if [[ $summary =~ checks=([0-9]+)\ failures=([0-9]+)$ ]]; then
      checks=${BASH_REMATCH[1]}; failures=${BASH_REMATCH[2]}
    elif [[ $summary =~ ([0-9]+)/([0-9]+)$ ]]; then
      checks=${BASH_REMATCH[2]}; failures=$((BASH_REMATCH[2] - BASH_REMATCH[1]))
    fi
  done < <(LC_ALL=C sed -E $'s/\033\\[[0-9;]*m//g; s/[[:space:]]+$//' "$log" |
    grep -E -e "$summary_checks_re" -e "$summary_ratio_re")
  local result=PASS
  outcome=fail
  if [[ $rc == 124 || $rc == 137 ]]; then
    result=TIMEOUT; note="killed after ${file_limit}s"
    if ((file_limit < limit)); then
      note+=" (rest of the ${total_limit}s total budget, 时限用完)"; outcome=budget
    fi
  elif [[ $rc != 0 ]]; then
    result=FAIL; note="exit $rc"
  elif grep -q 'SCRIPT ERROR' "$log"; then
    result=FAIL; note="SCRIPT ERROR in log"
  elif ((count == 0)); then
    result=FAIL; note="no known summary line (add a new test's prefix as a file in $summaries/checks or ratio)"
  elif ((count > 1)); then
    result=FAIL; note="$count summary lines, expected exactly one"
  elif [[ $checks == 0 ]]; then
    result=FAIL; note="0 checks ran"
  elif ((failures < 0)); then
    result=FAIL; note="summary reports more passed than total"
  elif [[ $failures != 0 ]]; then
    result=FAIL; note="$failures failures"
  fi
  [[ -n $crash ]] && note="${note:+$note; }$crash"
  # A test that skips part of its cases (e.g. no real parcels) says SKIP.
  while IFS= read -r line; do
    echo "| $name.gd (part) | ${line//|//} |" >>"$out.skip"
    note="${note:+$note; }partial skip"
  done < <(grep -E '(^| )SKIP ' "$log")
  [[ $result == PASS ]] && outcome="pass $checks"
  echo "$outcome" >"$out.outcome"
  echo "| $name.gd | $result | ${checks:-?} | $seconds | $note |" >"$out.row"
  if [[ $result == PASS ]] && ((!verbose)); then
    echo "PASS $name.gd (exit 0, ${seconds}s, $checks checks${note:+; $note})" >"$block"
  else
    {
      echo "::group::$name.gd (exit $rc, ${seconds}s)"
      cat "$log"
      echo "::endgroup::"
      [[ -s $wdir/crash ]] && cat "$wdir/crash"
      [[ $result == PASS ]] || echo "$result $name.gd: $note"
    } >"$block"
  fi
  print_block "$block"
}

#   worker K: takes the next file nobody has taken (mkdir is atomic) until none are left.
worker() {
  worker=$1
  wdir=$work/w$1
  fixture_pid=
  mkdir -p "$wdir"
  if ((jobs > 1)); then
    # Its own user://: Godot puts it under $XDG_DATA_HOME (an absolute path) on Linux.
    local from=${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/$app
    export XDG_DATA_HOME=$wdir/data
    mkdir -p "$XDG_DATA_HOME/godot/app_userdata"
    if [[ -n $app && -d $from ]]; then cp -R "$from" "$XDG_DATA_HOME/godot/app_userdata/"; fi
  fi
  local i
  for ((i = 0; i < ${#selected[@]}; i++)); do
    mkdir "$work/claim/$i" 2>/dev/null || continue
    run_one "${selected[i]%.gd}" "$i"
  done
}

selected=("$@")
if [[ ${#selected[@]} == 0 ]]; then
  for path in "$dir"/test_*.gd; do selected+=("$(basename "$path" .gd)"); done
fi
# The user:// directory name (application/config/name) each worker's copy starts from.
app=
[[ -f project.godot ]] && app=$(sed -n 's/^config\/name="\(.*\)"$/\1/p' project.godot | head -n 1)
((jobs > ${#selected[@]})) && jobs=${#selected[@]}
((jobs < 1)) && jobs=1
echo "dynamic_farm: ${#selected[@]} files, $jobs at a time; ${limit}s per file, ${total_limit}s in total"
for ((k = 1; k <= jobs; k++)); do
  worker "$k" &
  worker_pids+=($!)
done
wait
worker_pids=()
used=$(($(date +%s) - run_start))

rows=()      # | file | result | checks | seconds | note |
skipped=()   # | file or variant | reason |
failed=0
passed=0
total_checks=0
budget_killed=()
not_run=()
failed_files=()
for ((i = 0; i < ${#selected[@]}; i++)); do
  name=${selected[i]%.gd}
  if [[ ! -f $work/res/$i.outcome ]]; then
    # A worker died without a result (it should not); never a pass.
    rows+=("| $name.gd | FAIL | – | – | no result (the worker stopped) |"); failed=$((failed + 1))
    failed_files+=("$name.gd"); continue
  fi
  read -r outcome checks <"$work/res/$i.outcome"
  rows+=("$(cat "$work/res/$i.row")")
  while IFS= read -r line; do skipped+=("$line"); done <"$work/res/$i.skip"
  case $outcome in
    pass) passed=$((passed + 1)); total_checks=$((total_checks + checks)) ;;
    skip) ;;
    budget) failed=$((failed + 1)); budget_killed+=("$name.gd") ;;
    not_run) failed=$((failed + 1)); not_run+=("$name.gd") ;;
    *) failed=$((failed + 1)); failed_files+=("$name.gd") ;;
  esac
done
# Variants that exist in the test code but have no input in the repository.
skipped+=("| test_mesh_edges.gd --legacy | compares against res://old_farm_mesh.gd, which is not in the repository; the default mode runs above |")

time_up=$((${#budget_killed[@]} + ${#not_run[@]}))
report=$work/report.md
{
  echo "## dynamic_farm tests"
  echo
  echo "Fixtures: ${#parcels[@]} r4 parcels in \`$fixtures\` (checksums verified). Timeout ${limit}s per file, ${total_limit}s in total, $jobs files at a time; ${used}s used."
  echo
  if ((time_up)); then
    echo "**时限用完: the ${total_limit}s total budget ran out.** Killed at the budget: ${budget_killed[*]:-none}. Not run: ${not_run[*]:-none}."
    echo
  fi
  echo "| file | result | checks | s | note |"
  echo "| --- | --- | --- | --- | --- |"
  printf '%s\n' "${rows[@]}"
  echo
  echo "### Skipped (not counted as passed)"
  echo
  echo "| file | reason |"
  echo "| --- | --- |"
  printf '%s\n' "${skipped[@]}"
  echo
  echo "dynamic_farm: $passed passed, $failed failed, $(( ${#rows[@]} - passed - failed )) skipped files; $total_checks checks in passing files"
} >"$report"
cat "$report"
[[ -n ${GITHUB_STEP_SUMMARY:-} ]] && cat "$report" >>"$GITHUB_STEP_SUMMARY"
[[ -n ${DYNAMIC_FARM_REPORT:-} ]] && cp "$report" "$DYNAMIC_FARM_REPORT"
# The last lines of the step: why it failed, without reading the table.
if ((time_up)); then
  echo "::error title=dynamic_farm 时限用完::the ${total_limit}s total budget ran out after ${used}s; killed: ${budget_killed[*]:-none}; not run: ${not_run[*]:-none}"
  echo "dynamic_farm FAILED: 时限用完 (total budget ${total_limit}s used up after ${used}s)"
  for file in ${budget_killed[@]+"${budget_killed[@]}"}; do echo "  killed at the budget: $file"; done
  for file in ${not_run[@]+"${not_run[@]}"}; do echo "  not run: $file"; done
fi
if ((${#failed_files[@]})); then
  echo "::error title=dynamic_farm failed::${failed_files[*]}"
  echo "dynamic_farm FAILED files:"
  for file in "${failed_files[@]}"; do echo "  $file"; done
fi
# C-792: the cores and stacks this run saved (their stacks are printed with the files above).
if [[ -n $core_dir ]]; then
  for file in "$core_dir"/*.core "$core_dir"/*.stack.txt; do
    [[ -f $file ]] && echo "dynamic_farm crash file: $file ($(wc -c <"$file") bytes)"
  done
fi
[[ $failed == 0 && $passed -gt 0 ]]
