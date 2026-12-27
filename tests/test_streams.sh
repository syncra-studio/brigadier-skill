#!/usr/bin/env bash
# Streams: a brigadier (the boss) starts others with `brig delegate` and exchanges messages with them.
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

stream_tests() { # stream_tests <backend>
  local kind="$1" S B st
  echo "== streams on $kind"
  new_env "$kind"
  RID="$(run_id_of "$(brig init boss-run)")"; export BRIG_RUN="$RID"; R="$BRIG_HOME/runs/$RID"
  echo 'BRIG_DEFAULT_EFFORT=medium' >"$R/config.env"
  printf 'Build the importer.\n' >"$E_DIR/brief.md"
  fake_mode successor ack
  out="$(brig delegate "Data Import" "$E_DIR/brief.md" 2>&1)"
  expect_has "delegate starts a stream" "$out" "stream:data-import started"
  S="$(cat "$R/streams/data-import")"; B="$(basename "$S")"
  check "with a run of its own" test -f "$S/run.env" -a -f "$S/decisions.md" -a -f "$S/open.md" -a "$S" != "$R"
  check "whose goal is the brief" cmp -s "$E_DIR/brief.md" "$S/goal.md"
  expect_has "the boss's run settings" "$(cat "$S/config.env")" "BRIG_DEFAULT_EFFORT=medium"
  expect_has "and a brigadier told to resume it" "$(cat "$S/rebirth.sh")" "resume\\ $B"
  check "which confirms" wait_for 15 test -f "$S/rebirth.ack"
  expect_has "status lists the stream" "$(brig status 2>&1)" "stream:data-import  open  run $B"
  expect_has "screen reads its terminal" "$(brig screen stream:data-import 2>&1)" "fake brigadier resuming"
  expect_has "the boss keeps waiting while a stream is open" "$(brig wait 1 2>&1)" "HEARTBEAT"
  expect_has "and can't finish" "$(brig finish 2>&1)" "streams still open: data-import"

  brig --run "$B" send boss "Which date format?" >/dev/null 2>&1
  expect_has "a stream's message wakes the boss" "$(brig wait 5 2>&1)" "MESSAGE stream:data-import :: Which date format?"
  check "and is kept in msgs/" test -f "$R/msgs/from-data-import-0001.md"
  expect_has "it is reported once" "$(brig wait 1 2>&1)" "HEARTBEAT"
  expect_has "a stream without workers waits for the answer" "$(brig --run "$B" wait 1 2>&1)" "HEARTBEAT"
  printf 'ISO,\nsee D4\n' | brig send stream:data-import - >/dev/null 2>&1
  expect_has "and gets it" "$(brig --run "$B" wait 5 2>&1)" "MESSAGE boss :: ISO, see D4"
  expect_has "after which it has nothing to wait for" "$(brig --run "$B" wait 1 2>&1)" "NO_LIVE_WORKERS"

  fake_mode w01 ask; brig --run "$B" spawn w01 "$E_DIR/task.md" >/dev/null 2>&1
  expect_has "a stream with live workers isn't closed" "$(brig kill stream:data-import 2>&1)" "still has live workers (w01"
  brig --run "$B" kill w01 >/dev/null 2>&1
  out="$(brig --run "$B" finish "importer done" 2>&1)"
  expect_has "finish tells the boss" "$(brig wait 5 2>&1)" "MESSAGE stream:data-import :: Finished: importer done Report: $S/REPORT.md"
  st="$(brig status 2>&1)"
  expect_has "the stream shows as finished" "$st" "stream:data-import  finished"
  expect_has "its terminal stays for the boss to close" "$(brig screen stream:data-import 2>&1)" "fake brigadier"
  brig kill stream:data-import >/dev/null 2>&1
  expect_has "the boss is done too" "$(brig wait 1 2>&1)" "NO_LIVE_WORKERS"
  expect_not "and may finish" "$(brig finish 2>&1)" "still open"
  unset BRIG_RUN
}
stream_tests cmux
stream_tests tmux-bg
stream_tests wmux
stream_tests wmux-ow

echo "== stream limits"
new_env cmux
RID="$(run_id_of "$(brig init limits)")"; export BRIG_RUN="$RID"; R="$BRIG_HOME/runs/$RID"
fake_mode successor ack
deleg() { brig delegate "$1" "$E_DIR/task.md" 2>&1; }
deleg one >/dev/null; S="$(cat "$R/streams/one")"; B="$(basename "$S")"
expect_has "a name is used once" "$(deleg One)" "exists already"
expect_has "boss is no stream name" "$(deleg boss)" "pick a name"
expect_has "BRIG_MAX_STREAMS caps them" "$(BRIG_MAX_STREAMS=1 deleg two)" "already 1 open streams"
expect_has "a stream starts none itself" "$(brig --run "$B" delegate two "$E_DIR/task.md" 2>&1)" "a stream doesn't start streams"
expect_has "nor does a worker" "$(BRIG_WORKER=w01 deleg two)" "workers don't start streams"
expect_has "a missing brief is an error" "$(brig delegate two "$E_DIR/nope.md" 2>&1)" "no such brief"
expect_has "a run without a boss can't write to one" "$(brig send boss hi 2>&1)" "this run has no boss"
expect_has "an unknown stream is an error" "$(brig send stream:nope hi 2>&1)" "unknown stream: nope"
expect_has "an empty message too" "$(printf '' | brig send stream:one - 2>&1)" "empty message"
printf '{"projects":{}}\n' >"$CLAUDE_CONFIG_DIR/.claude.json"
expect_has "an untrusted folder is refused up front" "$(deleg two)" "hasn't trusted"
check "and leaves nothing behind" test ! -e "$R/streams/two"
wait_for 15 test -f "$S/rebirth.ack"
s="$(cat "$S/rebirth.surface")"; kill "$(cat "$FAKE_TERM_DIR/s/$s/pid")" 2>/dev/null; cmux close-surface --surface "$s" >/dev/null 2>&1
expect_has "a stream whose terminal is gone is reported" "$(brig wait 5 2>&1)" "GONE stream:one"
expect_has "once" "$(brig wait 1 2>&1)" "NO_LIVE_WORKERS"
BRIG_RUN="$B" brig ack >/dev/null 2>&1
expect_has "and is open again when a brigadier picks it up" "$(brig status 2>&1)" "stream:one  open"
unset BRIG_RUN

summary
