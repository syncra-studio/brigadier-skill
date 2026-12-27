# Brigadier

**Hand Claude Code a goal before bed. Wake up to commits, verified phases and a report.**

[![CI](https://github.com/syncra-studio/brigadier-skill/actions/workflows/ci.yml/badge.svg)](https://github.com/syncra-studio/brigadier-skill/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![skills.sh](https://img.shields.io/badge/skills.sh-brigadier-black)](https://skills.sh)

Brigadier is a Claude Code skill that keeps work moving while you sleep. It runs a crew of Claude Code workers (plus Codex workers, if you have Codex) in your terminal and answers their questions from your plan. If you stay around, it asks you the big questions instead. It swaps each worker for a fresh session before its context fills, reviews every phase, and leaves you a morning report.

**Runs in any terminal.** Uses cmux or tmux if you have them, and starts tmux in the background if you don't.

![Brigadier running a crew of workers on a small two-phase goal (real run, sped up)](docs/demo.gif)

## Install

Two steps on macOS, Linux or Windows.

**1. Install the skill**, with [skills.sh](https://skills.sh):

```sh
npx skills add syncra-studio/brigadier-skill -g -a claude-code
```

Or as a Claude Code plugin:

```text
/plugin marketplace add syncra-studio/brigadier-skill
/plugin install brigadier-skill@brigadier-skill
```

Pick one of the two. Either way you get the `/brigadier` command (as a plugin it's also `/brigadier-skill:brigadier`).

**2. In Claude Code, run `/brigadier setup`.** That's the only setup step. On Windows, run it in a wmux tab; if you don't have wmux yet, setup tells you which one to get (see [Windows](#faq)). It checks `git`, `jq`, `claude`, your terminal (cmux or tmux; wmux on Windows) and the optional `codex`. Then it creates a commented-out `~/.brigadier/config.env`, fixes Windows line endings in the skill's files, and finishes by running `/brigadier doctor`. Anything missing comes back as one exact command for your system (`brew install …`, `sudo apt install …`, `winget install …`). Setup runs those commands only when you say yes; a `sudo` command that would need your password is left for you to type. It's safe to run again at any time.

## 60-second quick start

1. In Claude Code, run **`/brigadier setup`** (see Install) and read its notes about auto mode and any old state directory. Later, `/brigadier doctor` re-checks the machine; it never edits your Claude settings.
2. Try a tiny goal in a scratch repo:
   ```text
   /brigadier In this repo, add hello.txt containing "hi" and commit it. One phase only; stop after it.
   ```
3. Watch a worker open in a new tab (cmux, wmux), a new window (tmux), or a background tmux session. The brigadier tells you the `tmux attach -t brigadier-<slug>` line to watch it, and `Ctrl-b d` leaves without stopping anything.
4. When it's done, read `~/.brigadier/runs/<run-id>/REPORT.md`. To continue a run later, use `/brigadier resume`: with one unfinished run in this repo it picks that one up, otherwise it lists the runs and asks.

Then give it a real night's work. Good goals look like this:

```text
/brigadier Implement phases 2-4 of docs/PLAN.md. Stop after Phase 4 or at 07:30.

Rules:
- Work on main in small commits. Never push.
- Each phase starts with an outline; wait for "Go ahead." before building.
- Don't add dependencies the plan doesn't name.

Done when (per phase): the phase's "done when" list in docs/PLAN.md passes, with the commands shown in the report.
```

## How it works

```mermaid
flowchart LR
  you([You, before bed]) -->|/brigadier goal| B[Brigadier session]
  B -->|brig spawn| W1[Worker w01<br/>Claude Code]
  B -->|brig spawn| W2[Worker w02<br/>Claude Code or Codex]
  W1 -. hooks: turn end, context %, prompts .-> S[(run state<br/>~/.brigadier)]
  W2 -. hooks .-> S
  S -->|brig wait wakes it| B
  B -->|answers, handoffs,<br/>reviews| W1
  B -->|REPORT.md| you2([You, in the morning])
```

- **One brigadier, a few workers.** Your session becomes the brigadier. It doesn't write code. Each worker is a full, separate Claude Code (or Codex) session in its own terminal tab or window, with its own context window.
- **It waits cheaply.** `brig wait` blocks in the background until something needs attention, so the brigadier spends almost nothing while workers work.
- **It answers for you, within limits.** Questions and outline approvals get answers from your plan, CLAUDE.md and the goal's rules. Every answer is logged in the run's `decisions.md` and shows up in the report under "Decided on your behalf". Pushes, payments, sign-ups, credentials and messages to people are never approved; they're listed under "Waiting on you" (`open.md`).
- **It asks you when you're there.** Say in the goal that you're staying, or just write to it: questions of product or technical direction then come to you, one at a time with a recommendation, while other work goes on. When you come back after a while, it first tells you what it decided and what it needs. Otherwise it never asks.
- **Your decisions stay word for word.** They get ids (`D1`, `D2`, …), briefs cite them, plan reviews check against them, and `brig check-doc` lists the ones a plan forgot.
- **Fresh sessions, not compaction.** When a worker's context passes the threshold, it writes a handoff and a successor picks up from it. The brigadier does the same for itself. Only one session leads a run at a time.
- **Every phase is verified.** A fresh worker reviews the phase's diff (Codex if installed, otherwise a read-only Claude session), checks every "done when" item for real, and fixes what it finds.
- **Big goals can split into streams.** One brigadier, the boss, starts up to three others with `brig delegate`, each with a run and workers of its own. They message each other through files, so it works in every terminal below, and only the boss talks to you.

| Event from `brig wait` | What the brigadier does |
|---|---|
| `TURN_END wN status=working` | reads the question or outline, reviews plans, answers |
| `TURN_END wN status=done` | checks the report against "done when", closes the worker, verifies the phase |
| `CTX_HIGH` / `COMPACTING` | asks for a handoff, starts a successor with `--continues` |
| `NEEDS_INPUT` | answers a permission prompt with `brig key` if its rules allow, otherwise denies |
| `TRUST_PROMPT` | a worker waits at Claude Code's "trust this folder" dialog: accepts it with `brig trust` for the run's own repo, otherwise closes the worker and lists the folder under "Waiting on you" |
| `INTERRUPTED` / `STALL` / `GONE` | checks the screen, nudges, or replaces the worker |
| `MESSAGE` | reads a message from one of its streams, or from its boss, and answers |
| `RATE_LIMIT` | stops spawning Claude workers, moves bounded work to Codex if available, sleeps until the reset |
| `REBIRTH_DUE` | hands the run to a fresh brigadier session, which confirms before the old one exits |

## Terminals

| You run Claude Code in… | Brigadier uses | Workers appear as |
|---|---|---|
| [cmux](https://cmux.com) | cmux | tabs in your workspace |
| tmux | tmux (attached) | windows in your session (`Ctrl-b w` to pick one) |
| Terminal.app, iTerm, Ghostty, VS Code, an SSH shell… | tmux (background) | windows in a detached session `brigadier-<slug>` (`tmux attach -t brigadier-<slug>`) |
| Windows: [amirlehmam/wmux](https://github.com/amirlehmam/wmux) (recommended) | wmux | tabs in your workspace |
| Windows: [openwong2kim/wmux](https://github.com/openwong2kim/wmux) (fallback) | wmux-ow | tabs in your workspace |

No tmux? `/brigadier setup` prints the one-line install for your system (`brew install tmux`, `sudo apt install tmux`, …). Zellij, WezTerm and kitty backends are welcome as contributions; each is one small file (see [CONTRIBUTING.md](CONTRIBUTING.md)).

## Configuration

All settings live in one file, `~/.brigadier/config.env`. `/brigadier setup` creates it from [`config.example.env`](skills/brigadier/config.example.env) with every setting commented out; uncomment what you want to change. A run can override settings in `<run>/config.env`, and environment variables override both. A run may tighten `BRIG_MAX_EFFORT`, `BRIG_ALLOWED_MODELS` and `BRIG_XHIGH_MODELS` but never loosen them. `/brigadier doctor` checks the file, and `/brigadier config` shows the effective values and where each one came from.

| Setting | Default | What it does |
|---|---|---|
| `BRIG_HOME` | `~/.brigadier` | state and config directory; set in the environment, with an old-directory fallback (see FAQ) |
| `BRIG_BACKEND` | `auto` | `cmux`, `tmux`, `wmux`, `wmux-ow`, or auto-detect |
| `BRIG_DEFAULT_MODEL` | `opus` | model for workers; the reborn brigadier uses the value from this file or the environment (a model named in the goal covers the workers only, and keeps Codex workers out unless the goal names Codex) |
| `BRIG_CHORE_MODEL` | `sonnet` | model suggested for mechanical chores |
| `BRIG_LOOKUP_MODEL` | `haiku` | model of the subagents workers hand long code look-ups to; the chore model if the allowlist excludes it |
| `BRIG_BRIGADIER_MODEL` | — | model of the reborn brigadier and of streams; empty means your own `BRIG_DEFAULT_MODEL` |
| `BRIG_ALLOWED_MODELS` | `*` | allowlist, e.g. `"opus sonnet"`; enforced for workers and their subagents |
| `BRIG_DEFAULT_EFFORT` / `BRIG_MAX_EFFORT` | `high` / `high` | effort for workers, and the ceiling nothing may exceed (Claude and Codex) |
| `BRIG_XHIGH_MODELS` | — | models whose Claude workers may run at `xhigh` above that ceiling, e.g. `opus`; only in a run whose own `config.env` names them too |
| `BRIG_MAX_WORKERS` | `3` | most workers at once, per run |
| `BRIG_MAX_STREAMS` | `3` | most streams one run may have open |
| `BRIG_WORKER_ENV` / `BRIG_WORKER_NICE` | — | extra environment (`NAME=value …`) and CPU priority (nice level 0 to 19) for workers |
| `BRIG_CTX_PCT` / `BRIG_CTX_TOKENS` | `70` / `300000` | hand a worker off at whichever comes first (`brig spawn --ctx-tokens` sets it for one worker) |
| `BRIG_SELF_TOKENS` | `150000` | the brigadier's own handoff point |
| `BRIG_STALL_MIN`, `BRIG_IDLE_SEC`, `BRIG_RATE_PCT` | `30`, `120`, `95` | watchdog thresholds |
| `BRIG_CODEX` | `auto` | use Codex when it's on PATH; `off` to never use it |
| `BRIG_REVIEWER` | `auto` | `codex`, `claude`, or `off` |
| `BRIG_PERMISSION_MODE` | `bypassPermissions` | permission mode of Claude workers and of the reborn brigadier (see Safety) |
| `BRIG_CODEX_SANDBOX` | `workspace-write` | Codex workers: `workspace-write` (sandboxed, network on) or `bypass` (see Safety) |
| `BRIG_CLAUDE_CONFIG_DIR` | — | run new workers under another Claude Code config dir, such as a second account; the brigadier stays on its own |

## Safety & cost

Read this before your first night.

- **Claude workers run unattended with permissions bypassed by default** (`--permission-mode bypassPermissions`). So does the fresh brigadier session a rebirth or a stream starts, whatever mode you started the first one in, because nobody is there to approve its prompts. That's what lets work continue while you sleep, and it means a Claude worker can run any command your user account can. Run Brigadier on repos and machines where that's acceptable. To be stricter, set `BRIG_PERMISSION_MODE` to `acceptEdits`, `auto`, `dontAsk` or `manual`. Workers get permission to read their run and write their own control files; other prompts reach the brigadier, which approves only what its rules allow. With openwong2kim/wmux, approvals need you in the worker tab (see Windows below).
- **Check the brigadier’s auto mode.** Interactive [Claude Code 2.1.283+ starts in auto by default](https://code.claude.com/docs/en/permission-modes#which-mode-a-session-starts-in); its classifier can block `brig` calls overnight. Doctor warns unless settings show another starting mode, and only reads Claude settings. Leave auto with Shift+Tab before starting, or launch `claude --permission-mode default` or `acceptEdits`. The [skill grant](https://code.claude.com/docs/en/skills#pre-approve-tools-for-a-skill) covers the exact bundled `brig` command for its invoking turn; a new user message clears that grant, and background wake-ups may also need a persistent rule. To keep it allowed for a whole session in auto, add the narrow Bash rule doctor prints to `permissions.allow` yourself. The quoted `bash "<skill>/scripts/brig" --run <id> …` form is required; no environment prefix. This rule was tested with Claude 2.1.301 on macOS; if it still blocks a call, leave auto. Rebirth settings include it for the new brigadier.
- **Folder trust stays yours.** A worker in a folder Claude Code hasn't trusted yet stops at its "trust this folder" dialog. `brig spawn` warns about that up front (it reads Claude Code's `.claude.json` and never writes it), and the brigadier accepts the dialog only for the run's own repo or a worktree or subfolder of it.
- **Codex workers run in Codex's sandbox by default** (`BRIG_CODEX_SANDBOX=workspace-write`). They can write the repo, its git dirs and their own control dir, with network on and no prompts. `BRIG_CODEX_SANDBOX=bypass` runs them without the sandbox. Messages to a Codex worker are accepted only from `brig send`, which signs each one with a per-worker token; anything else dropped in its inbox is refused and reported. `/brigadier doctor` prints both settings.
- **Its rules forbid pushing, publishing, deploying, spending money, signing up for anything or contacting anyone on your behalf.** Workers stub those and the report lists them under "Waiting on you". The worker protocol also bans killing processes by name and deleting other runs' scratch files. These are instructions the sessions follow, not a sandbox: with permissions bypassed, nothing technically stops a worker that ignores them.
- **It uses your own subscription quota.** Every worker is a normal Claude Code (or Codex) session on your account, so a night of work uses your plan's limits like a day of work would. When the 5-hour window passes `BRIG_RATE_PCT` (95%), the brigadier stops starting Claude workers and waits for the reset. If you also run the Brigadier app at the same time, both share that one subscription's 5-hour window.
- **It drives your own, unmodified `claude` and `codex` binaries in your own terminal.** No tokens are shared or proxied, there's no API intermediary, and nothing is sent anywhere except by those official CLIs. Run state stays in `~/.brigadier/` on your machine.
- **Keep the machine awake.** A sleeping laptop stops the run. On macOS, `caffeinate -dimsu` in a spare tab works.

## FAQ

**Do I need Codex?** No. Everything works with Claude Code alone. If `codex` is installed, Brigadier also uses it as a second reviewer and for bounded tasks, which helps when Claude's 5-hour window runs out.

**Which plan or model do I need?** Any Claude Code setup works. Workers use `opus` by default. If your plan doesn't include it, set `BRIG_DEFAULT_MODEL=sonnet`.

**How is this different from subagents?** Subagents live inside one session and return when the session's turn ends. Brigadier workers are separate full sessions, each with its own context window. They run for hours, get replaced before their context fills, and leave a paper trail (task, report, handoff) for every step.

**Can I watch or step in?** Yes. Open any worker's tab or window and read along. To change direction, tell the brigadier session; it speaks to the workers. `/brigadier resume` picks a run up again after a restart.

**Can I run two at once?** Yes, in different repos or tabs. Each brigadier session is bound to its own run. If you open a run that another open session took over in a rebirth, `brig use <run-id>` refuses; `--take` moves the run to you.

**Does it work on Linux, WSL or a remote server?** Yes, through tmux. CI runs on Ubuntu and macOS. WSL should work the same way, but it isn't tested yet.

**Does it run in Antigravity?** You can start it from the Antigravity CLI (`agy`) if the skill is installed there; the playbook has a section for it. Workers are still Claude Code or Codex sessions, and the brigadier isn't swapped for a fresh one there, because agy doesn't report its context use. This path has no automated test yet.

**Windows?** Yes, with Git for Windows and wmux. Claude Code runs its shell commands through Git Bash, and Brigadier needs that Bash; `winget install --id Git.Git -e --source winget` installs it. Workers open as wmux tabs, so start Claude Code inside wmux:
- [amirlehmam/wmux](https://github.com/amirlehmam/wmux) is the recommended one. Download the setup `.exe` from its [releases](https://github.com/amirlehmam/wmux/releases/latest) (Brigadier is tested against 2.24.0).
- [openwong2kim/wmux](https://github.com/openwong2kim/wmux) works as the fallback: `winget install --id openwong2kim.wmux -e --source winget` (tested on a real PC with 4.3.0; newer releases read from source up to 4.5.0). Brigadier drives it through its RPC pipe with PowerShell. Tabs keep wmux's own titles there, and only tabs in your current workspace are tracked. At a worker’s own permission dialog, wmux 4.3.0 permits only Escape (deny): Brigadier cannot approve it, so with non-bypass workers every approval waits for you in the pane.

Then run `/brigadier setup` in a wmux tab. It finds `jq` and the other tools winget installed even before a restart, and tells you when wmux or Claude Code needs one. Brigadier picks the right wmux by itself; `BRIG_BACKEND=wmux` or `wmux-ow` forces one. The Windows support has run on a real PC with openwong2kim/wmux 4.3.0; amirlehmam/wmux is tested only with a fake so far, so please report what you run into. The Codex worker and its 5-hour-window display also passed the second real-PC test.

**Where does state live, and how do I uninstall?** Runs live in `~/.brigadier/runs/`. `BRIG_HOME` overrides that location. If only the old `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/brigadier` exists, Brigadier keeps using it; doctor prints the exact `mv` command to move it to `~/.brigadier` when no run is active. Nothing moves automatically, and config, runs and bindings keep working after the move. State belongs outside Claude’s protected config directory so non-bypass workers can write their own status and report without prompts. Remove the skill with `npx skills remove -g brigadier`, or with `/plugin uninstall brigadier-skill@brigadier-skill`. Then delete `~/.brigadier/` if you want the run history gone.

**Does it work inside the Brigadier app?** No, on purpose. The app has its own Overnight mode, and the skill stops with a one-line pointer to it.

---

Brigadier has a big sibling: the [Brigadier app](https://github.com/syncra-studio/brigadier).

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md) · [MIT License](LICENSE)
