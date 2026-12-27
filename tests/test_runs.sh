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

summary
