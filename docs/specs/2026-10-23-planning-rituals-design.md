# Planning rituals: monthly strategy, weekly grooming, review in the launcher

**Status:** shipped (main 06b449d); the launchd install and claude auth under launchd not yet checked live · **Date:** 2026-10-23 · bead wb-7vd.6 (epic wb-7vd: workbench
through the whole life of the work, not just the start)

## Why

A busy space's backlog stops telling you what matters. In the largest space on this Mac, 2026-10-23:
362 live beads, 244 created and 170 closed in 30 days, 164 of 282 non-icebox beads at P2, a NOW
list (`wave:1`) whose 8 beads were last touched a month ago, and 32 deferred beads past their
date and visible nowhere. The start-here picks (wb-7vd.5) rank what the backlog says; nothing
keeps what the backlog says true.

What the user said:
- **High judgement, not rules.** Work on the most important problems, eradicate what impedes the
  work, make the product more useful to the business; and **surface good ideas** buried in the
  backlog as candidates for new work.
- It is **automating the standard planning rituals** (PDLC/SDLC: strategic planning,
  prioritization, grooming). **Strategy monthly, with the user; grooming weekly**, by itself.
- It acts, then leaves **a summary to review, in the launcher, when a terminal opens**.
- **What would destroy trust:** shelving or demoting anything touching **money, legal,
  compliance, customer satisfaction or production**, or a call that makes the user miss a
  compliance or legal matter.
- It must **work in the abstract**, for any space and domain: a production business app today, a
  household finance plan next, others as they grow.

A read-only dry run of the grooming prompt (2026-10-23, two very different spaces) found: hard
dates (a payment window, a promised delivery, a login expiry, tax deadlines) were the strongest
signal in both and had no home in the backlog; a stale NOW list; ~10 merge/close candidates;
effort drifting from the plan's stated order (routed to strategy, correctly). It also found the
prompt alone did not keep a run read-only (one run ran `git log`), which shapes the safety design
below.

## The three rituals

| Ritual | Cadence | Who | Produces |
|---|---|---|---|
| **Strategy** | monthly | user + Claude, in a session | the space's plan: goals, protected areas, calendar, sources |
| **Grooming** | weekly | Claude, unattended | a run: applied changes, proposals, candidates, a summary |
| **Review** | after each grooming run | user + Claude, in a session | accepted / reversed changes, approved proposals, new beads |

The start-here picks and the NOW/NEXT sections on the work screen are where the result shows up
day to day.

## The plan (one per space, private)

Everything domain-specific lives in a private **plan directory** per space, under
`~/.config/workbench/plans/<space>/`, never in this repo. A space takes part when its plan
directory exists (no new `spaces.toml` field needed; the builder may add one if cleaner). Five
inputs, all plain markdown so the user can edit them by hand:

1. **`goals.md`** — 3-5 current goals in the user's words, the date set, and what's explicitly
   not a goal this month. Example (made up): *"Acme: 1. Invoices match the books. 2. Every order
   ships by its promised date. …"*
2. **`protected.md`** — the protected areas and how to recognise them: labels that mark them for
   certain (e.g. `ws:money`), plus words for judgement ("anything a customer would notice").
3. **`calendar.md`** — dated obligations: payments, filings, renewals, promised dates, with what
   they touch. Grooming reads it and also adds dates it finds in beads (as proposals).
4. **`sources.md`** — what else to read: docs in the repo (the space's `protocol` file is read by
   default), and anything outside it. A source grooming can't read is reported, not skipped silently.
5. **`evidence.md`** (added 2026-12-23) — what the user has heard or felt that no number shows
   (*Heard*), and the challenges they turned down and why (*Decided*). The review writes it with
   them. Optional: a plan without it is still a plan.

A **missing or stale plan fails closed**: with no `goals.md`, or one older than 45 days, grooming
still runs but applies nothing, infers goals (marked INFERRED), and its summary leads with
"strategy session needed".

## Grooming (weekly, unattended)

### Two halves: Claude judges, workbench applies

Claude never writes to the bead store. Each run has two halves:

1. **Judge** — `claude -p` with the space's Claude account, the grooming prompt
   (`prompts/groom.txt`), the plan, and a **tool allowlist enforced by Claude Code settings**, not
   by the prompt: read-only bd (`list`, `show`, `ready`, `dep tree`, `children`), Read inside the
   space root and the plan directory, Write only to the run directory. No git, no network, no edits.
   The run uses the space's config only for its account and auth; it **ignores that config's own
   settings and permission rules** (they could widen the allowlist). If the run can't be started
   that narrowly, it doesn't start (*my call*).
   It writes `decisions.json` (structured, below) and `summary.md` (for the human).
   It reads the backlog from `<run dir>/judge/backlog.tsv`, which `wb-groom` writes from the same
   `bd list` snapshot apply checks against: every live bead on one line (id, status, priority,
   updated, labels, title), then `# end <marker> <N> beads`, with a fresh random marker per run.
   `bd list --json` itself is too long to read in a big space (1.08 MB, 413 beads, in the largest
   on 2026-11-04: the judge saw about a quarter of it); `bd show` gives the detail. The judge echoes
   the marker and N as `decisions.backlog`; `wb-groom` keeps them in `inputs.json`, where the judge
   can't write. A run is **partial** when they are missing or wrong, or when a sprint section it sets
   leaves out an unclaimed bead now in that wave (named in none of now, next, leaving). A partial
   run applies nothing unattended (every op becomes a proposal, reason `backlog not fully read`),
   writes `partial` in the run dir (the reasons), and its summary leads with `partial grooming:`.
   A wave bead named in none of now, next, leaving is not judged, not removed: it keeps its wave
   and apply says `<id>: not judged …; keeps wave:N` (a removal on no reason once nearly dropped a
   sprint bead the judge never read). Workbench's part of the summary opens with how many live
   beads the judge read, from its own marker check: `The judge read all N live beads …`, or that
   it did not show it had.
   As built (checked by hand with claude 2.1.309 on a throwaway store; comment in
   `lib/wb_groom.py`): `claude -p --setting-sources "" --strict-mcp-config --permission-mode
   dontAsk --tools Bash,Read,Write --no-session-persistence --output-format json --settings
   <inline JSON> --allowedTools <rules> --add-dir <run dir>/judge <plan dir> -- "<prompt>"`, run in the
   space root with `CLAUDE_CONFIG_DIR` set to the space's `claude_config` or unset. `""` is
   accepted, and a project `.claude/settings.json` hook that runs under `--setting-sources project`
   did not run. The
   rules allow one Bash command, `<run dir>/bd-readonly` (written by `wb-groom` where the judge
   can't write; `lib/wb_judge_bd.py`): it takes only `list [-n N] [--all] [--json]`, `show ID…`,
   `ready`, `dep tree ID`, `children ID`, refuses every other flag (bd's global flags would let
   `--profile` write into the space's tree, or `--db`/`-C`/`--global` read another store), and
   execs `bd --readonly --sandbox …` in the space root with a fixed environment, so nothing the
   judge puts in front of the call reaches bd. Then `Read(//<root>/**)`,
   `Read(//<plan>/**)`, and Read and `Edit(…/**)` (that is the rule that lets Write in; a
   `Write(...)` rule grants nothing) only on `<run dir>/judge/`, so the judge can't touch the run
   record (`inputs.json`, `before.jsonl`, `reviewed`). Once it has exited, `wb-groom` moves its
   `summary.md`, and its `decisions.json` if it finished, up into the run dir. The settings deny
   `Bash(git:*)` (Claude Code auto-allows read-only commands like `git log` even under dontAsk),
   NotebookEdit, WebFetch and WebSearch, but not Edit, which would block Write too; and, though
   dontAsk already refused each of them in a probe, `curl`, `wget`, `gh`, `ssh`, `scp`, `sftp`,
   `rsync`, `nc`, `ncat`, `telnet`, `ftp`, `dig`, `nslookup`, `host`, `ping`, `whois`,
   `traceroute`, `env` and `printenv`. The judge's environment is an allowlist (PATH, HOME, USER,
   LOGNAME, SHELL, LANG, LC_*, TMPDIR, the Anthropic auth variables, the space's
   CLAUDE_CONFIG_DIR): no caller token reaches it. A space whose account needs more (a proxy,
   Bedrock) sets them, with values, in its `judge_env` in `spaces.toml`; they go over the caller's,
   never to `bd-readonly`, and `inputs.json` records their names only. Values, not names to pass
   through: the launchd run has no shell environment, and the profile's `settings.json` `env` is
   dropped with every settings source. `wb-spaces` refuses `PATH` (it picks the claude that runs)
   and `CLAUDE_CONFIG_DIR` (`claude_config` names the account).
2. **Apply** — `wb-groom apply` (python, in this repo) validates `decisions.json` and applies only
   what policy allows, through bd. **A bead is protected if any of these hold**: it carries a
   protected label from `protected.md` (checked by `apply` itself); the judge says it is protected;
   the judge says it is unsure. Only a bead with no protected label that the judge positively calls
   unprotected is treated as unprotected (*my call*, from "when unsure, treat it as protected").
   A decision naming a bead `apply` can't find or read is dropped and reported.

### What it may change by itself

- **NOW and NEXT**: sets the `wave:1` / `wave:2` labels to a fixed-size sprint (default 5 and 8, per
  space in the plan). Beads leaving the sprint lose the wave label. This is "re-ranking".
  A **protected** bead leaving NOW/NEXT is a proposal: it keeps its label until review, so the
  sprint can run over size by those beads. **Claimed** beads keep whatever wave they have and don't
  count toward the size (they're work in hand). (*My calls.*)
- **Icebox** a non-protected bead that no longer earns its place.
- **A note on every bead it changes**: `groomed <date>: <change> — <why, tied to a goal>`.

### What it only proposes (applied in review)

- Any change to a **protected** bead other than *adding* it to NOW/NEXT.
- **Priority changes**, all of them (*my call*: unattended raises would inflate priority, and the
  sprint labels already carry "do this now").
- Merges, closes, un-deferring, new dependencies, dates for the calendar.
- **Candidates**: new beads it thinks should exist, or buried ones worth reviving.
- **The challenge** (added 2026-12-23, wb-kvx.39): what hurts most, whether each goal still holds, up
  to five beads to stop or shrink, and a better way, each with its evidence. The review opens with
  it. The sprint still follows the goals as written, a bead it would stop is not iceboxed unattended
  in the same run, and a goal changes only on the user's yes. Its icebox, priority and close items
  are numbered proposals after all the others; a claimed bead or a `recheck` is talked through. A
  bad or missing challenge is said in the summary and blocks nothing. Design:
  [Grooming that challenges the plan](2026-12-23-grooming-that-challenges-design.md).

### What it never touches

Claimed (in-progress) beads — it lists claims untouched 14+ days under **Release?** — except for
the `attention` flag, which it adds and removes on a claimed bead like any other (changed
2026-10-24: a stale claim on money or legal work would otherwise never reach start-here). That
write bumps the bead's `updated_at`, so a claim's idle days (the judge's CLAIMS input, and
`wb-backlog`'s idle tag and `claimed` tie-break) walk back through grooming's own run records to the
last touch before it (`lib/wb_touched.py`; bd's `started_at` won't do: it is the first claim ever,
kept across a release and re-claim). Closed beads.
Anything outside the space's bead store. Code and git.

### The run record and undo

`apply` runs bd with auto-push off (bd's `--sandbox` flag disables Dolt auto-push; builder to
confirm it has no other effect), so applied changes stay local until the user syncs.

Each run lives in `~/.local/state/workbench/groom/<space>/<run-id>/` (`-02`, `-03` … for a second run
in the same minute): `inputs.json` (plan file hashes, plan state, the backlog's marker and count, the
judge's argv), `judge/backlog.tsv`, `partial` (a partial run's reasons), `judge.json` and
`judge.err` (the judge's output), `decisions.json`, `summary.md`, `apply.log`, `proposals.json`, and
`before.jsonl` — each touched bead's labels, priority, status and notes **before**
the change, written and synced to disk before the first bd write. If `before.jsonl` can't be
written, the run applies nothing. After its writes `apply` reads each bead back and records it in
`applied.jsonl` (with that `updated_at`). `wb-groom undo <run> [<bead>]` restores labels, priority,
status and notes exactly from `before.jsonl` (it appends no note) and records each bead in
`undone.jsonl`; it refuses, naming the bead, when the bead no longer matches its `applied.jsonl`
line, i.e. someone changed it since the run. When the restore goes through but `undone.jsonl`
can't be written, it says the bead was restored but not recorded and exits 8; a second undo then
refuses that bead as changed, rather than write it again.

### Shared stores

A space's bead store may sync to a shared remote, so applied changes reach anyone else who reads
it. Grooming doesn't sync or push; the change goes out with the user's next sync. The summary says
so when the space has a remote: `This store syncs to a shared remote: changes go out with your next
sync`, when one of the root's git remotes has `refs/dolt/data` (`git ls-remote`, 5 s in all; ssh
in batch mode unless the repo sets `core.sshCommand`). When a remote can't be checked it says
`Could not check whether this store syncs to a shared remote`. bd writes pass `--sandbox`, which turns Dolt auto-push off.

### Schedule

A launchd agent (`~/Library/LaunchAgents/workbench.groom.plist`, label `workbench.groom`, written and
loaded by `install.sh` unless it gets `--no-schedule`; a re-run replaces it; output goes to `<groom dir>/launchd.log`) runs
`wb-groom run --all` weekly, Saturday 06:00 (*my call*). A Mac asleep then runs it at wake. One run
per space per week; a run that times out (default 20 min, `WB_GROOM_TIMEOUT`) applies nothing, as does
one whose judge fails or leaves no `decisions.json`; its summary says why (quoting the judge's
error from `judge.json`, and saying to log in again on the space's Claude account when that error
is an expired login). A run holds
`<groom dir>/<space>/.lock`; a second run for that space exits 9 (`a grooming run is in progress`).
`--all` grooms every space with a plan directory and goes on past a failed one.
**Groom now** (added 2026-12-22, wb-kvx.38): the work screen of a space whose bead store reads and
whose plan is ok or due has `✦ groom now`, after the review and strategy rows. A missing or stale plan
would apply nothing, so there the strategy row is the way in. It asks first (the run takes minutes,
spends Claude usage and may relabel beads), runs `wb-groom run <space>` in the tab, then opens the
review of that run; when the run fails or another holds the lock it shows why and goes back to the
work screen. Ctrl-c kills the judge, which has its own process group and would otherwise work on
unseen, and exits 130; a run stopped before the judge answered is marked reviewed, so it is neither
offered for review nor reported as failed. `--all` stops there too. A missing or stale
plan still runs the judge, and its summary leads with `strategy session needed`. The summary ends
with `N earlier runs not yet reviewed` when any run dir that has something to review lacks a
`reviewed` file (review writes it).
Cost seen in the dry run: ~6 min / ~160k tokens for a 400-bead space, ~2 min for a 50-bead one.

### `decisions.json` (shape, as `prompts/groom.txt` teaches it and `wb-groom` reads it)

```json
{"goals": [{"text": "...", "inferred": true}],
 "sprint": {"now": [{"id": "acme-12", "why": "...", "protected": false}], "next": [...],
            "leaving": [{"id": "acme-4", "why": "...", "protected": false}]},
 "changes": [{"id": "acme-40", "kind": "icebox|priority|merge|close|undefer|dep|date",
              "to": "...", "why": "...", "protected": false}],
 "attention": {"add": [{"id": "acme-7", "why": "due Nov 2 · money"}],
               "remove": [{"id": "acme-3", "why": "..."}]},
 "release": [{"id": "...", "idle_days": 30}],
 "candidates": [{"title": "...", "why": "...", "from": ["acme-7"]}],
 "questions": ["..."], "process_notes": ["..."],
 "challenge": {"hurts": {"what": "...", "figure": "...", "source": "..."}, "number_needed": "...",
               "goals": [{"goal": "...", "verdict": "holds|doubtful|contradicted|no number", "evidence": "..."}],
               "stop": [{"id": "acme-31", "do": "icebox|priority|close|recheck", "to": "", "why": "...", "source": "..."}],
               "better": {"what": "...", "test": "..."}}}
```

`protected` is optional everywhere; left out it means unsure, which counts as protected. Only
`false` lets a bead leave the sprint, move from NOW to NEXT, or be iceboxed unattended.
`sprint.leaving` names beads that have a wave label now and are in neither list; only a bead
named there loses its wave (one named nowhere is not judged and keeps it).

## Review (in the launcher)

- Since wb-4j1.1 screen 1 says these as PLANNING rows in plain words (`✦ Review Saturday's grooming
  of Acme (partial; 4 earlier not reviewed yet)`, `✦ Acme is due a strategy session`, `✦ Grooming of
  Acme didn't run on Oct 24: see launchd.log`, `✦ Grooming of Acme failed on Saturday: see its
  summary`), from `wb-ui`'s `ritual_lines`; the wording below is the original's.
- Screen 1 adds to the space's line: `groomed Sat · review` while a run is unreviewed, and
  `strategy due` once goals are 30+ days old. (Both dim, after the counts.) Before both,
  `grooming missed Oct 24, see launchd.log` when a Saturday run left no run dir, so no summary
  could say why: it failed before making one (groom dir not writable, a bad label) or wb-groom never
  started (agent unloaded, repo moved, python gone). Those failures leave nowhere to write, so the
  check is for the gap: with the agent installed, a space that has a plan dir and earlier runs, and
  a newest run dated before the last Saturday before today (Saturday itself never counts: its run
  may still be to come). A held lock is not a miss: the run holding it makes its own run dir.
- A run that stopped with nothing applied (its `summary.md` is written but there is no
  `decisions.json`: the judge failed, timed out or left none, or bd couldn't be read) has nothing
  to review. It is never the run `review` names nor counted as waiting. While it is the newest run,
  screen 1 says `grooming failed Sat, see summary` in place of `groomed Sat · review`, or
  `grooming failed Sat: Claude login expired, log in again` when `judge.json` reports an expired
  login (the fix is a fresh login on the space's Claude account). A later run supersedes it.
- A run that fails doesn't wait for the launcher to be opened (wb-5gf): when it stops with nothing
  applied, or apply stops partway, `wb-groom run` posts a macOS notification titled
  `workbench: grooming failed in <space>` with the summary's first line, or, for an expired login,
  `Claude login expired: log in again on the space's Claude account, then wb-groom run <space>`.
  It goes through `osascript` (`WB_OSASCRIPT`), the text passed as arguments, and is fail-silent:
  a notification that can't be posted never changes the run's exit or its summary. A run that
  applied posts nothing.
- A partial run (above) is still to review, flagged: screen 1 says `groomed Sat · partial · review`
  and its row `✦ review Saturday's grooming (partial: not the whole backlog)`.
- Earlier runs still to review are counted after it: `groomed Sat · review · 4 earlier unreviewed`,
  and `✦ review Saturday's grooming (4 earlier unreviewed)` (after `partial: …`, with `; `, when
  both). Not "waiting": the same line carries the open tabs' `N waiting on you`.
- The work screen gets a row at the top: `✦ review Saturday's grooming` (and `✦ strategy session`
  when due). Choosing it starts Claude in the space with `prompts/review.txt` and the run directory.
  When `wb-groom strategy` can't make the plan directory, the launcher shows its reason, waits for
  Enter and goes back to the work screen: nothing started, so there's nothing to leave a shell for.
- The user's yes in the review conversation is enough for Claude to apply any item, protected ones
  included (user's call, 2026-10-23); `wb-groom` doesn't ask again on the terminal.
- Claude first asks what the user has heard or felt since last time and writes it in `evidence.md`,
  then opens with the challenge (above), then walks the summary in this order: what's due soon (calendar), the new sprint, proposals on
  protected beads, other proposals, release?, candidates, questions. The user accepts, reverses or
  edits each; Claude applies through `wb-groom` (`undo`, `apply --proposal <n>`) so every change
  still goes through the policy and the run record. A proposal whose write failed can be applied
  again once the cause is fixed; one that went through is refused a second time, and so is one
  whose read-back failed too, since it may have written. Candidates the
  user accepts become beads.
- The launcher asks `wb-groom status <space>` for all of this (a few seconds at most; a failure or a
  slow answer adds nothing to the screens). `review` names the newest run without a `reviewed` file
  that did not fail and, when more are waiting, how many; `failed` names the newest run when it failed
  (with `login` for an expired login); `missed` names the Saturday with no run; `strategy due` appears when the plan is due or stale, or missing in a
  space that has runs. A space whose plan is missing and that has never been groomed (no plan dir, or
  one just started from the templates) gets `strategy new` instead: screen 1 says nothing, and the
  work screen of a space whose bead store reads offers **✦ start a plan**, the strategy session, drafting from the
  backlog since there are no inferred goals yet (wb-kvx.19: a new space's first plan needs no
  terminal command).
- Finishing the review marks the run reviewed (`wb-groom reviewed <run>`, a `reviewed` file with the date). An unreviewed run doesn't block the next one; the
  next summary says how many runs are waiting.

## Nothing critical out of sight

The user: *"My goal is to not have blinders on to critical work. If there is work that demands
attention that is falling outside of the 3 slots, then we need to adjust the design."* So the
work screen gets a place for critical work that isn't bounded by the three picks:

- **Grooming flags what demands attention** with a `attention` label and a note saying why:
  something due within 14 days on the calendar or in a bead, a protected bead that has been
  neglected, a blocker in front of either; claimed beads included. Adding the label is applied
  unattended (it only ever raises), and removing it is too, once the reason is gone (closed, date
  passed, done). The user can add or remove it by hand.
- **Start-here shows those first, uncapped**: under `── start here ──`, every `attention` bead,
  most urgent first, each with its reason dim (`due Nov 2 · money`). Past five, the fifth row is
  followed by `+N more need attention` and the rest are in the search (`attention`). Then the three
  picks as now.
- **The picks hold at most one fresh claim**, so the other two come from NOW and the ranking: in a
  space with many claims, the sprint grooming set still reaches start-here (*my call*; this changes
  wb-7vd.5's resume-first rule).
- Screen 1 counts them under TO DECIDE (wb-4j1.1; it was `! 3 need attention` on the space's line) when any are flagged, so it shows before
  the space is opened.

## Strategy (monthly, with the user)

Offered by the launcher when due (above), or any time with `wb-groom strategy <space>`, which
also **starts a space**: it creates the plan directory the first time (*my call*; spaces without one
show nothing new on screen 1). It copies `lib/plan-templates/` (made-up Acme examples), whose
`date: YYYY-MM-DD` is no date, so the plan counts as missing, and grooming applies nothing, until the session sets one. Claude
starts prepared: the last month's closes by area, the 30-day flow, the reviewed runs' questions and
process notes, what the challenges said, what's been reversed in review (where grooming's judgement was off), and the
calendar ahead. With the user it rewrites `goals.md`, `protected.md` and `calendar.md` (drafting
them from the inferred goals the first time). The date in `goals.md` resets the "strategy due" clock.

The session ends by putting the plan on the beads (added 2026-12-22, wb-kvx.37): on the user's yes
Claude labels the agreed NOW and NEXT beads `wave:1` and `wave:2`, each with a note saying why, and
takes those labels off the rest. Until then a new plan reached the work screen only at the next
Saturday's grooming, so the day it was set the screen still showed the old order, or none.

## Goals, non-goals, anti-goals

- **Goals:** a backlog whose NOW is right every Monday; nothing dated is missed; good buried ideas
  get a hearing; the same process in every space, with only the plan differing.
- **Non-goals:** writing code or opening PRs; closing or creating beads unattended; cloud runs
  (the stores are local, and the plan is private); spaces without a plan.
- **Anti-goals (a failure even if it works):** a protected bead demoted or shelved without the user;
  a change that can't be undone exactly; a change the user only learns of from someone else; a
  summary too long to review in ten minutes.

## Left to the builder

File layout inside the plan and run directories; the exact allowlist syntax; whether participation
is a `spaces.toml` field; how `wb-groom` reports progress; test seams (follow the existing ones:
fake `bd`, fake `claude`, `WORKBENCH_CONFIG`, a state-dir variable). Keep private names out of the
repo and of workbench's own beads (`scripts/check-leaks.sh`).

## Related

- The launcher hid every deferred bead, including those past their defer date, so they showed
  nowhere; it now lists past-due deferrals in their sections, tagged with the date (launcher spec).
- wb-7vd.5's start-here: changed by "Nothing critical out of sight" above.
