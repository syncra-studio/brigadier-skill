#!/usr/bin/env bash
# What a run keeps and who leads it: decisions and open items, the ledger log, the coverage check,
# run ownership across a rebirth, per-run worker settings and streams. On the fake cmux.
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

echo "== decisions.md and open.md"
new_env cmux
RID="$(run_id_of "$(brig init records)")"; export BRIG_RUN="$RID"; R="$BRIG_HOME/runs/$RID"
D="$(cat "$R/decisions.md")"; O="$(cat "$R/open.md")"
expect_has "init creates decisions.md" "$D" "# Decisions · records"
expect_has "with the format of the user's decisions" "$D" "\`D<n> · <MM-DD HH:MM> · user · \"<their words>\""
expect_has "and of the brigadier's own" "$D" "by brigadier · not yet shown"
expect_has "init creates open.md" "$O" "question | waiting | promise"

echo "== log"
expect_not "no ledger before the first line" "$(ls "$R")" "ledger.md"
out="$(brig log first line)"
check "log stamps the local date and time" grep -Eq '^- [0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} first line$' <<<"$out"
expect_has "and starts a Timeline" "$(cat "$R/ledger.md")" "## Timeline"
printf '# Ledger\n\n## Timeline\n- unfinished' >"$R/ledger.md"
# shellcheck disable=SC2016 # literal text
printf 'two\r\nlines with $(x) and `y`\n' | brig log - >/dev/null
# shellcheck disable=SC2016 # literal text
check "log - reads stdin onto one line of its own" grep -Eq '^- [0-9-]+ [0-9:]+ two lines with \$\(x\) and `y` ?$' "$R/ledger.md"
check "without touching the unfinished line" grep -qx -- '- unfinished' "$R/ledger.md"
check "and one Timeline heading" test "$(grep -c '^## Timeline' "$R/ledger.md")" -eq 1
expect_has "log refuses empty text" "$(brig log '  ' 2>&1)" "empty text"

echo "== check-doc"
cat >>"$R/decisions.md" <<'EOF'
D1 · 01-02 10:00 · user · "use sqlite" · answers: "SQLite" · storage
- D2 · 01-02 10:01 · user · "dark theme" · ui
D3 · 01-02 10:02 · by brigadier · not yet shown · light theme · why: contrast · supersedes D2 · ui
D12 · 01-02 10:03 · user · "ship on friday" · release
EOF
printf 'Step 1 (D1,D2): build. AD3 and D34x are not ids; D9 is unknown.\n' >"$E_DIR/plan.md"
out="$(brig check-doc "$E_DIR/plan.md")"
expect_has "a decision no line cites is listed" "$out" "  D3 · 01-02 10:02"
expect_has "D12 isn't hidden by D1" "$out" "  D12 · 01-02 10:03"
expect_not "a cited one isn't listed" "$out" "  D1 · "
expect_not "nor is a superseded one" "$out" "  D2 · "
expect_has "a superseded or unknown id is flagged" "$out" "cited but not a current decision: D2(superseded) D9"
expect_has "and the coverage counted" "$out" "1 of 3 current decisions cited"
printf 'D1, D3; D12.' >"$E_DIR/full.md"
out="$(brig check-doc "$E_DIR/full.md" --decisions "$R/decisions.md")"
expect_has "full coverage" "$out" "3 of 3 current decisions cited"
expect_not "lists nothing" "$out" "never cited"
expect_has "a missing document is an error" "$(brig check-doc "$E_DIR/nope.md" 2>&1)" "no such file"
expect_has "a missing decisions file too" "$(brig check-doc "$E_DIR/full.md" --decisions "$E_DIR/nope" 2>&1)" "no decisions file"

echo "== plan review against the decisions"
: >"$FAKE_LOG"
brig review plan "$E_DIR/plan.md" >/dev/null 2>&1
expect_has "a plan review gets the run's decisions" "$(cat "$FAKE_LOG")" "must carry out are in $R/decisions.md"
expect_has "and still ends with a verdict" "$(cat "$FAKE_LOG")" "End with one verdict line"
printf 'D1 · 01-02 10:00 · user · "x" · y\n' >"$E_DIR/other.md"; : >"$FAKE_LOG"
brig review plan "$E_DIR/plan.md" --decisions "$E_DIR/other.md" >/dev/null 2>&1
expect_has "--decisions names another file" "$(cat "$FAKE_LOG")" "must carry out are in $E_DIR/other.md"
expect_has "a code review takes no --decisions" "$(brig review code --uncommitted --decisions "$E_DIR/other.md" 2>&1)" "for plan reviews"
RID="$(run_id_of "$(brig init bare)")"; : >"$FAKE_LOG"
BRIG_RUN="$RID" brig review plan "$E_DIR/plan.md" >/dev/null 2>&1
expect_not "a run without decisions asks nothing extra" "$(cat "$FAKE_LOG")" "must carry out"
unset BRIG_RUN

echo "== send - (a message from stdin)"
new_env cmux
RID="$(run_id_of "$(brig init stdin)")"; export BRIG_RUN="$RID"; R="$BRIG_HOME/runs/$RID"
fake_mode w01 ask; brig spawn w01 "$E_DIR/task.md" >/dev/null 2>&1
# shellcheck disable=SC2016 # literal text
printf 'keep `this`\nand $(that)\n' | brig send w01 - >/dev/null
# shellcheck disable=SC2016
check "stdin is kept word for word in msgs/" test "$(cat "$R/msgs/w01-msg-1.md")" == "$(printf 'keep `this`\nand $(that)')"
expect_has "and the worker is told to read it" "$(cat "$FAKE_TERM_DIR/log")" "Read $R/msgs/w01-msg-1.md and proceed"
echo again | brig send w01 - >/dev/null
check "the next one gets its own file" test "$(cat "$R/msgs/w01-msg-2.md")" == again
expect_has "empty stdin is refused" "$(printf '' | brig send w01 - 2>&1)" "empty message"
brig kill w01 >/dev/null; unset BRIG_RUN

echo "== one leader per run"
new_env cmux
RID="$(run_id_of "$(brig init owner)")"; export BRIG_RUN="$RID"; R="$BRIG_HOME/runs/$RID"
fake_mode w01 ask; brig spawn w01 "$E_DIR/task.md" >/dev/null 2>&1
check "a new run has no owner: any session may act" test ! -e "$R/owner"
old() { CLAUDE_CODE_SESSION_ID=old-session brig "$@"; }
new() { env -u CMUX_SURFACE_ID CLAUDE_CODE_SESSION_ID=new-session bash "$SKILL/scripts/brig" "$@"; }
old wait 5 >/dev/null 2>&1
(old wait 60 >"$E_DIR/old-wait" 2>&1) & wp=$!
export FAKE_SUCCESSOR_ID=new-session; fake_mode successor ack
out="$(CMUX_SURFACE_ID="" BRIG_REBIRTH_TIMEOUT=20 old rebirth 2>&1)"
expect_has "a rebirth hands the run over" "$out" "REBIRTH_OK"
expect_has "to the session that acked" "$(cat "$R/owner")" "session=new-session"
expect_has "and names its terminal" "$(cat "$R/owner")" "surface=$(cat "$R/rebirth.surface")"
wait "$wp"
expect_has "the old session's wait ends" "$(cat "$E_DIR/old-wait")" "so this one must stop"
for c in "send w01 hi" "spawn w09 $E_DIR/task.md" "kill w01" "log x" "finish x" "wait 1" "rebirth" "handoff w01"; do
  # shellcheck disable=SC2086 # words
  expect_has "the old session can't ${c%% *}" "$(old $c 2>&1)" "another session has led this run"
done
expect_has "but can still look" "$(old status 2>&1)" "w01"
expect_has "the new session acts" "$(new send w01 hi 2>&1)" "sent to w01"
expect_has "so does a shell outside Claude Code" "$(brig send w01 hi 2>&1)" "sent to w01"
expect_has "and a worker is never refused" "$(BRIG_WORKER=w01 old log from-worker 2>&1)" "from-worker"
expect_has "the leader's tab keeps the run after /clear" "$(CMUX_SURFACE_ID="$(cat "$R/rebirth.surface")" CLAUDE_CODE_SESSION_ID=cleared brig log cleared 2>&1)" "cleared"

echo "== the next rebirth, and taking a run over"
token="$(sed -n 's/.*BRIG_SUCCESSOR=//p' "$R/rebirth.sh" | tail -1)"
check "the successor's pass is spent once it acked" test ! -e "$R/rebirth.next"
echo "$token" >"$R/rebirth.next"
expect_has "a successor may act before its ack" "$(BRIG_SUCCESSOR="$token" CLAUDE_CODE_SESSION_ID=third brig log third 2>&1)" "third"
expect_has "with the current pass only" "$(BRIG_SUCCESSOR=stale CLAUDE_CODE_SESSION_ID=third brig log third 2>&1)" "another session"
expect_has "use is refused while the leader's terminal is open" "$(old use "$RID" 2>&1)" "brig use $RID --take"
expect_has "still led by the new session" "$(cat "$R/owner")" "session=new-session"
old use "$RID" --take >/dev/null 2>&1
expect_has "--take moves the run" "$(cat "$R/owner")" "session=old-session"
expect_has "and the other session is out" "$(new send w01 hi 2>&1)" "another session"
printf 'session=dead\nat=01-01 00:00\nsurface=gone-tab\n' >"$R/owner"
expect_has "a run whose leader's terminal is gone is taken over by use" "$(old use "$RID" 2>&1)" "$R"
expect_has "and gets the new owner" "$(cat "$R/owner")" "session=old-session"
brig kill successor >/dev/null; brig kill w01 >/dev/null
unset BRIG_RUN FAKE_SUCCESSOR_ID

echo "== worker settings"
new_env cmux
RID="$(run_id_of "$(brig init settings)")"; export BRIG_RUN="$RID"; R="$BRIG_HOME/runs/$RID"
launch() { cat "$R/workers/$1/launch.sh"; }
cat >"$R/config.env" <<'EOF'
BRIG_WORKER_ENV="JOBS=3 GLOB=*;x"
BRIG_WORKER_NICE=5
BRIG_MAX_WORKERS=20
EOF
fake_mode w01 ctx
brig spawn w01 "$E_DIR/task.md" --ctx-tokens 150000 >/dev/null 2>&1
brig spawn c01 "$E_DIR/task.md" --agent codex >/dev/null 2>&1
expect_has "BRIG_WORKER_ENV reaches a worker" "$(launch w01)" "export JOBS=3"
expect_has "quoted, never expanded" "$(launch w01)" 'export GLOB=\*\;x'
expect_has "BRIG_WORKER_NICE lowers its priority" "$(launch w01)" "exec nice -n 5 claude "
expect_has "Codex workers get both" "$(launch c01)" "export JOBS=3"
expect_has "nice too" "$(launch c01)" "exec nice -n 5 bash"
expect_has "a waiting worker isn't compacted" "$(jq -c .idleCompaction "$R/workers/w01/settings.json")" "false"
expect_has "a worker's own token limit counts" "$(BRIG_CTX_PCT=99 brig wait 20 2>&1)" "limits 99% / 150k"
expect_has "--ctx-tokens wants a number" "$(brig spawn w02 "$E_DIR/task.md" --ctx-tokens many 2>&1)" "needs a number"
expect_has "a bad BRIG_WORKER_ENV is refused" "$(BRIG_WORKER_ENV='rm x' brig spawn w02 "$E_DIR/task.md" 2>&1)" "is not NAME=value"
expect_has "a bad BRIG_WORKER_NICE too" "$(BRIG_WORKER_NICE=-5 brig spawn w02 "$E_DIR/task.md" 2>&1)" "must be 0 to 19"
check "and no worker is left behind" test ! -e "$R/workers/w02"
expect_has "workers hand long look-ups to BRIG_LOOKUP_MODEL" "$(cat "$R/workers/w01/task.md")" "on \`haiku\`"
BRIG_ALLOWED_MODELS="opus sonnet" brig spawn w03 "$E_DIR/task.md" >/dev/null 2>&1
expect_has "or to the chore model when that isn't allowed" "$(cat "$R/workers/w03/task.md")" "on \`sonnet\`"

echo "== xhigh needs the user's config and the run's"
sx() { brig spawn "$@" 2>&1; }
expect_has "off by default" "$(sx x1 "$E_DIR/task.md" --effort xhigh)" "above BRIG_MAX_EFFORT"
echo 'BRIG_XHIGH_MODELS=opus' >>"$R/config.env"
expect_has "a run can't switch it on by itself" "$(sx x1 "$E_DIR/task.md" --effort xhigh)" "above BRIG_MAX_EFFORT"
expect_has "and config says so" "$(brig config | grep BRIG_XHIGH_MODELS)" "the run's value is ignored"
echo 'BRIG_XHIGH_MODELS=opus' >"$BRIG_HOME/config.env"
expect_has "both together allow it" "$(sx x1 "$E_DIR/task.md" --effort xhigh)" "spawned x1 [claude opus effort=xhigh]"
expect_has "not for another model" "$(sx x2 "$E_DIR/task.md" --effort xhigh --model sonnet)" "above BRIG_MAX_EFFORT"
expect_has "nor for Codex" "$(sx x2 "$E_DIR/task.md" --effort xhigh --agent codex)" "above BRIG_MAX_EFFORT"
expect_has "nor for reviews" "$(brig review code --uncommitted --effort xhigh 2>&1)" "above BRIG_MAX_EFFORT"
expect_has "and never max" "$(sx x2 "$E_DIR/task.md" --effort max)" "above BRIG_MAX_EFFORT"
sed -i.bak '/XHIGH/d' "$R/config.env"
expect_has "the user's config alone doesn't" "$(sx x2 "$E_DIR/task.md" --effort xhigh)" "above BRIG_MAX_EFFORT"

echo "== the brigadier's own model and account"
fake_mode successor ack
BRIG_CLAUDE_CONFIG_DIR="$E_DIR/second" BRIG_BRIGADIER_MODEL=sonnet BRIG_REBIRTH_TIMEOUT=20 brig rebirth >/dev/null 2>&1
expect_has "BRIG_BRIGADIER_MODEL picks the reborn brigadier's model" "$(cat "$R/rebirth.sh")" "--model sonnet"
expect_not "BRIG_CLAUDE_CONFIG_DIR is for workers only" "$(cat "$R/rebirth.sh")" "CLAUDE_CONFIG_DIR"
BRIG_CLAUDE_CONFIG_DIR="$E_DIR/second" brig spawn w04 "$E_DIR/task.md" >/dev/null 2>&1
expect_has "which do get it" "$(launch w04)" "export CLAUDE_CONFIG_DIR=$E_DIR/second"
expect_has "a brigadier model outside the allowed list is refused" "$(BRIG_ALLOWED_MODELS=opus BRIG_BRIGADIER_MODEL=sonnet brig rebirth 2>&1)" "the brigadier's model sonnet is not in BRIG_ALLOWED_MODELS"
for w in w01 w03 w04 c01 x1 successor; do brig kill "$w" >/dev/null 2>&1; done
unset BRIG_RUN

summary
