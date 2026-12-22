# Launcher — a start screen for every Terminal window

**Status:** shipped · **Date:** 2026-10-16 · **Project 1 of 3** (see Scope)

## Why

Starting work today means remembering four things in order: which alias moves you to which repo
(`acme`), how to see the backlog (`bd ready`, `./scripts/program-overview.sh`), how to start an
isolated session (`new-session <id>`), and the opening prompt to paste. Personal projects have none
of that: no session helper, and bead stores that the installed bd cannot read. So the normal path is
to open Terminal and improvise.

The goal: **open Terminal, and you are already in it.** The backlog is on screen without asking.
You choose a space, then choose existing work or something new, and Claude starts in the right
place, on the right account, already briefed.

## The flow

```
Terminal opens
  → summary of every space (counts only)
  → Space?   Acme | <each personal project> | … | q = plain shell
  → Work?    ✦ something new | <beads in that space, NOW → NEXT → rest, type to filter>
  → Claude starts in that space, with an opening prompt
```

**Space first, then new or existing.** That order is a requirement from the user: name the place
you are working before deciding what to do in it.

### Screen 1: spaces

```
 Acme       NOW 9 · NEXT 16 · unrouted 6 · 2 claimed
 Personal  notes 1 · lens 0 · 8 projects with no beads

 Space?  ›  Acme
            notes
            helper
            …
            [q] just give me a shell
```

- **In plain words** (wb-4j1.1, design: the epic wb-4j1's canvas). The screen is a table:

  ```
  Which space? ›
     SPACE            WAITING ON YOU  TO DECIDE  THIS WEEK  UP NEXT  IN PROGRESS
     Acme             6 tabs          14         7          8        10 (2 untouched)
     SIDE
       beta           —               —          —          —        —  21 to do, unplanned
     NO TASK LIST
     Side › gamma
     PLANNING
     ✦ Review Saturday's grooming of Acme (5 earlier not reviewed yet)
     ✦ Acme is due a strategy session
     ✦ more: open tabs, new space, setup, update          7 tabs waiting for you
     [q] just give me a shell
  ```

  The heading row is fzf's `--header-lines=1`, so it stays put and can't be chosen; fzf's own
  counter is off (`--info=hidden`). Columns: Claude tabs waiting for you (`wb-tabs --waiting`,
  yellow), beads flagged `attention` (red), `wave:1`, `wave:2`, claims with those untouched over 7
  days. A space without waves says how many are open instead; an empty one says `nothing to do`.
  The counts come from `wb-backlog summary --tsv`, so the layout is wb-ui's alone.
- A group's spaces sit under one heading, by name; spaces with no store (or `beads = false`) come
  together under `NO TASK LIST` at the end, named in full and still selectable, because "something
  new" works anywhere. Until a space's counts land it shows `…` where they go.
- A store bd can't read says so in place of the columns: `can't read its tasks`, `its tasks didn't
  load in time`, `bd isn't installed`. It stays selectable.
- Grooming's news is a `PLANNING` row per thing to do, keyed to its space, so choosing one opens
  that space's work screen, where the review and strategy rows start the session.
- Headings are `sep` rows: choosing one shows screen 1 again. The restart line shows only when a
  restart is due (`wb-health --notice`).
- `✦ more: …` (`✦ more…` until wb-4j1.1), after the spaces, opens a submenu of workbench-wide commands (`New space`,
  `All open tabs`, clean up, check my setup, update, sync the roadmap page); esc or `← back` comes
  back here. It starts nothing unless `New space` or the sync does, so it doesn't change the
  space-first order. `All open tabs` shows
  `wb-tabs` and comes back to the submenu. Specs: `2026-11-05-tabs-view-design.md`,
  `2026-11-21-new-space-design.md` (which moved `✦ open tabs` there).

### Screen 2: work

```
 Acme ›
   goal: every order ships by its promised date, and nobody has to ask.
   goals set Mon 2 Nov · groomed Sat 14 Nov · next grooming Sat 21 Nov
   type to search titles and descriptions · enter: start a session · ctrl-r: re-read · esc: plain shell
   ○ to do · ◐ in progress · ⊘ blocked · ! to decide
         412 open tasks · last 30 days: 244 added, 170 done
         ✦ something new
 ── to decide · 1 ──
         ! P1  Sign off the 2027 store terms                       Store terms           draft is ready for your approval
 ── start here ──
         ◐ P2  Reconcile the mill's July statement                 Bookkeeping           in progress
         ○ P1  Supplier invoices arrive without a purchase order…  Getting paid          this week · shape first
         ○ P1  Customer portal must show the promised delivery…    Customer portal       up next · unblocks 2
 ── this week · 6 ──
         ○ P0  Close November's books                              Bookkeeping
 ── up next · 15 ──
         ⊘ P2  Turn on refund webhooks                             Getting paid          waits on Deploy the API
 ── everything else · 310 ──
         ◐ P2  Import supplier refs                                                      untouched 23d
         …
 ── someday · 80 ──
         ○ P4  OCR the paper invoices
```

- **Plain words, titles first** (changed 2026-12-05, wb-4j1.2; canvas frame "A space's work"): the
  sections read *to decide*, *start here*, *this week* (`wave:1`), *up next* (`wave:2`),
  *everything else* and *someday* (`icebox`), each with its count. A row is its mark, its title
  (cut to 50 with `…` where epics need a column after it), its epic, dim, then its tags, dim: no
  short id (the preview leads with it, and a search shows it). **Each bead shows once:** the flagged and the picks are
  left out of the sections after them. The open count and the 30-day flow are the list's first
  line, which fzf holds as its header (`--header-lines=1`, re-read on every reload); the keys and
  the marks' legend are fzf's `--header`, not a footer, which older fzf rejects. The numbered menu
  shows the same lines.
- **Rank and goal** (added 2026-12-22, wb-kvx.37): each row's `P<n>` comes before its title, P0 in
  bold. From wb-4j1.2 until then priority showed only through the order, with P0 tagged `urgent`:
  in a space with no waves that left no rank to read, and the tag sat at the row's end, which a
  half-width pane cuts off. Above the keys, `wb-groom goal <space>` gives the month's goal
  (goals.md's `Done when` paragraph, else each goal's name; at most three lines) and one line of
  dates: goals set, last finished grooming, next one when the schedule is installed. A plan that is
  missing, undated or unreadable adds nothing. It is in fzf's `--header`, read once when the screen
  opens, so ctrl-r doesn't re-read it; the numbered menu prints it before the list.
- **Groom now** (added 2026-12-22, wb-kvx.38): `✦ groom now` grooms the space in this tab and opens
  the review; see the planning-rituals spec for when it shows and what stopping it does.
- **Each row names its epic** (added 2026-10-22; after the title since 2026-12-05): a dim column
  of fixed width (20) holds the bead's direct parent's title, a leading "EPIC:" dropped and a long
  one cut with `…`. Urgency stays the order; the column is so the most urgent work in one epic can
  be found without scrolling the whole list. A space with no epics gets no column, and titles pad
  to the longest (at most 50), so the column lines up.
- **Type to search** every live bead in the space by short id, title, parent's title and description, ignoring case. A word
  of 1-2 letters matches only whole or as a plural ("po": "PO", "POs"); a longer word matches from
  the start of a word ("fab": "fabric"). A count line comes first, then the beads matching every
  word, then (below a divider) those matching some. Within each, beads with more of the words in
  the title come first, then the order above. Matched words are highlighted in the list and the
  preview. While searching (since 2026-12-06, wb-bui) every row leads with its short id, dim and
  in a column, so a match on the id shows why. A query that is a bead's id, full (`wb-alz.6`, as
  `wb-next` prints it) or short (`alz.6`), shows just that bead, its id highlighted: as words it
  would be the space's prefix and a digit, which half the backlog matches. Words never match the
  full id, for the same reason. A short id that is also one word (`fix`, or an epic's `kvx`;
  since 2026-12-06, wb-50p) leads with that bead, then, below a divider, the other beads it
  matches (the word in their text, the epic's children by their ids): typing it hides none of
  them. The preview of a bead found by its id highlights the id, not the query's pieces. wb-ui does the matching (`lib/wb_search.py`, shared with the preview), because fzf can
  only search what it shows. The space screen uses fzf's exact, case-insensitive match.
- **The preview pane** shows the highlighted bead's description, its parent epic and its labels,
  then (added 2026-11-17) `blocked by:` with each open blocker (id, title, status) and `blocks:`
  with the beads waiting on it, each line left out when empty. Status `blocked` with no blocker
  recorded says so.
- **In-progress beads are marked `◐`.** They are probably another session's, so a glance prevents
  a second session on the same bead.
  - Selecting one in a worktree space doesn't call `new-session`, which refuses with
    `worktree path already exists`.
  - If that bead's worktree exists, the launcher offers **resume there**: `cd` into it, then start
    Claude with `--continue`. When Claude has no conversation for that folder on the space's
    account (`<config>/projects/<real path, non-alphanumerics as ->/*.jsonl`), `--continue` would
    only fail, so it starts a fresh session on the bead with the work-on-bead prompt and says so.
  - If it doesn't, the claim is stale, and the launcher shows that rather than guessing.
- **Blocked beads are marked `⊘`** (added 2026-11-17) and end their row with a dim `waits on
  <its blocker's title>`, or `waits on N tasks` for several (until 2026-12-05, `blocked by 4, 1`). A blocker is open if bd returned it and it isn't closed: bd leaves closed
  beads out of a list, and a deferral not yet due is hidden from the screen but still blocks. A
  claimed bead keeps `◐`, which the handoff reads, and still gets the tag.
- **Order:** `wave:1`, then `wave:2`, then everything else, then the icebox; priority within
  each. A space that doesn't use waves is sorted by priority alone, with the icebox still last.
- **The icebox** (added 2026-10-22): a bead labelled `icebox` goes in the last section whatever its
  wave, and screen 1 leaves it out of its counts (wb-4j1.1; it was `open 263 · icebox 80 · claimed 14`). Shelved ideas stay searchable without padding the backlog.
- **Idle claims** (added 2026-10-22): an in-progress bead not updated for more than 7 days ends its
  row with a dim `untouched 23d` (`idle 23d` until 2026-12-05), and screen 1 says `14 (6 untouched)` under IN PROGRESS (`claimed 14 (6 idle)` until wb-4j1.1). These are likely forgotten
  sessions; nothing is changed for you.
- **Start here** (added 2026-10-23): with more than three live beads outside the icebox, the screen
  opens with up to three picks, so a long backlog says where to begin. Only ready beads are picked:
  no icebox, no epics, nothing with status `blocked` or an open `blocks` dependency (open as for
  the `⊘` mark, so a deferred blocker counts). Ranked by: a
  claim touched in the last 7 days (finish what's in hand), then NOW, NEXT, the rest; priority; a
  done line (acceptance criteria, or a line starting "Done when"); then how many beads it would
  unblock. Each pick ends with why, dim, in the screen's words (`in progress`, `this week`, `up
  next`; the row already leads with its priority); one without a done line says `shape first`. The picks are not listed again
  in their own sections (since 2026-12-05), and aren't shown while searching. Fixed rules, so the same
  backlog always gives the same picks.
  Beads labelled `attention` (planning rituals) come first, under their own `to decide · N`
  divider, even in a backlog of three or fewer: every one (since 2026-12-05; once five, then a
  count), by priority then id, marked `!` and ending with what to decide, dim. They are never also
  picks, and are not listed again in their section, so none can be capped out of sight.
- **The 30-day flow** (added 2026-10-23; on the header line since 2026-12-05): one line counts beads
  added and done in the last 30 days. Closed beads need a second bd read, run alongside the
  first (about 0.8s more on a 400-bead store); if it fails, the line is left out, never guessed.
- **Closed beads are hidden, and so are deferred ones until their defer date passes** (changed
  2026-10-23). bd keeps a past-due deferral deferred, and out of `bd ready`, so the launcher brings
  it back itself: listed in its section like an open bead, counted, eligible as a pick, ending with
  a dim `deferred until <date>`. A deferral with no date, or one that can't be read, stays hidden.

### Handoff

| Choice | Worktree space (Acme) | Plain space (personal project) |
|---|---|---|
| Existing bead | `new-session <id> --no-launch`, then `cd` into the worktree it printed, then `claude --permission-mode auto "<work-on-bead prompt>"` | `cd <project> && claude --permission-mode auto "<work-on-bead prompt>"` |
| ✦ something new | `new-session <space> --no-launch` (exploratory worktree, timestamp slug), then the same `cd` + `claude` | `cd <project> && claude --permission-mode auto "<shape-it prompt>"` |

- **Every launch is in auto mode, Acme and personal alike.** Routine actions run unprompted and
  Claude Code's classifier still stops risky ones (deploys, force pushes, sends). That matches
  `new-session`'s default. A space can set `safe = true` to be asked before every action
  (`--permission-mode manual`). Launches skipped every prompt (`--dangerously-skip-permissions`)
  until wb-ky8.
- **The launcher, not `new-session`, starts Claude.** `new-session` ends in `exec claude`, which
  leaves the parent shell wherever it started. Running `--no-launch` and then launching Claude
  itself is what puts the shell in the worktree when Claude exits. This needs one small addition
  to `new-session`: with `--no-launch`, print the worktree's project directory as its last line, in
  a parseable form (`WORKTREE_DIR=<path>`).

- **Opening prompts are text files** (`prompts/work-on-bead.txt`, `prompts/something-new.txt`), with
  `{id}`, `{space}` and `{protocol}` placeholders. Edit wording without touching code.
- **The work-on-bead prompt** replaces the paste-this text in Acme's `PROGRAM_PROTOCOL.md`: read the
  space's protocol doc if one is configured, `bd show <id>` in full, re-verify the load-bearing figure,
  then build; before closing, check the bead's acceptance criteria, if it has any, and say which
  were met.
- **The something-new prompt** says: help the user shape the idea; once it has a shape, offer a
  light spec (two to five done-when checks, and a few lines of approach if one came up) and skip it
  if the user declines or the idea is small; file a bead, with the checks in `--acceptance` and
  the approach in `--design`, under a parent epic if the space has epics, and only then start
  building. If the space has no bead store, `bd init` first. The checks are the done line the
  picks rank on, so a bead shaped this way doesn't show `shape first`.
- **After Claude exits you land in a normal shell** in the session's directory. You don't drop
  back into the launcher. In a worktree session the launcher first runs `end-session --if-merged`
  on the worktree (wb-kvx.22; Claude can't, since it would remove the folder Claude runs in): merged
  work with its bead closed is removed and the shell moves to the space's root; anything else stays,
  with one line saying why. Not for review and strategy sessions, which run in the main checkout.
- **Worktrees that finish after their session left** (the pull request merged later) show on the
  first screen as `✦ N finished worktrees, tidy?`, after `✦ open tabs`, only when N > 0. N is
  `wb-tidy --count`, read in the background with the spaces' counts (10 s cap; can't tell means no
  row). Choosing it runs `wb-tidy`, which lists them and asks again, then comes back to screen 1.

## Configuration: per machine, never in the repo

`~/.config/workbench/spaces.toml` lists this machine's spaces. The repo ships only
`spaces.example.toml`, with placeholder names. **This is what makes a public repo safe:** no space
names, paths, accounts or employers appear in code.

```toml
[[space]]
name          = "Acme"
root          = "~/dev/acme/acme-app"
beads         = true
worktrees     = true          # launch through new-session
session_cmd   = "new-session" # must accept: <bead-id> | <space-key>, --no-launch
space_key     = "acme"         # what new-session calls this domain
claude_config = "~/.claude-acme"
protocol      = "docs/PROGRAM_PROTOCOL.md"

[[space]]
name          = "Personal"
glob          = "~/dev/personal/*"   # one entry per matching directory
beads         = "if-present"
worktrees     = false
# no claude_config: the default profile
```

- **A glob space** expands into one entry per directory on screen 1, sorted, with project folders
  shown under their group name.
- **`claude_config` is optional**, and only set for a non-default profile. When present, it sets
  `CLAUDE_CONFIG_DIR` for the launched session. When absent, the variable is **left unset**: Claude
  then reads its main config from `~/.claude.json`, whereas `CLAUDE_CONFIG_DIR=~/.claude` would read
  `~/.claude/.claude.json`. On this Mac those differ (88 KB vs 343 B, measured 2026-10-16), so
  pointing the default profile at `~/.claude` would silently swap the account's settings. The Acme
  `claude()` shell function already sets the variable by path; setting it explicitly keeps the
  launcher independent of that function.
- **No config file** prints one line saying where to create it and exits to the shell. No crash, no
  auto-generated file.

## Components

| Unit | Does | Depends on |
|---|---|---|
| `launch` (zsh function in `shell/workbench.zsh`) | Draws the two screens, runs the handoff, and `cd`s the shell. It holds no bead logic. It is a **function, not a `bin/` script**: a child process can't change the parent shell's folder, and landing in the session's folder after Claude exits depends on that. | `wb-spaces`, `wb-backlog`, fzf (numbered-menu fallback) |
| `bin/wb-spaces` | Reads `spaces.toml`, expands globs, prints one line per space. | python3 ≥ 3.11 (stdlib `tomllib`; this Mac has 3.14, the second laptop is unchecked) |
| `bin/wb-backlog <space>` | Prints the space's live beads as tab-separated `id, status, priority, wave, title, parent, worktree, parent's title, days idle, start-here rank and why`; with `--flow FILE`, the 30-day line; with `--summary`, one count line. | `bd` |
| `prompts/*.txt` | Opening prompts. | — |
| `shell/workbench.zsh` | Sourced from `~/.zshrc`. Defines `launch` and registers a **run-once `precmd` hook** that decides whether to call it at the first prompt. Running at the first prompt, not partway through `.zshrc`, means everything `.zshrc` defines later (the `claude()` function, aliases, `PATH`) already exists. | — |
| `install.sh` | Links `bin/*` into `~/.local/bin`, prints the one line to add to `~/.zshrc`. Idempotent. Never edits `~/.zshrc` itself. | — |

**One change outside the repo:** with `--no-launch`, `~/scripts/new-session` also prints
`WORKTREE_DIR=<path>` as its last line. That is the only edit to a script every Acme session depends
on. It is additive, and today's `--no-launch` output is otherwise unchanged.

### Reading beads

- **One call per space:** `bd list -n 0 --json` from the space's root. It carries `labels`, `parent`
  and `status`, as Acme's `program-overview.sh` already relies on.
- **Speed (measured 2026-10-16):**
  - **Read times:** an Acme `bd list -n 0 --json` (355 live issues) takes 0.5–0.9 s, a personal
    store about 0.4 s, and a folder with no store 0.06 s.
  - **Screen 1 draws the space list at once**, and the counts fill in as the reads finish, all
    spaces read **in parallel**. The start screen never waits on bd before you can choose.
- **Timeout of 10 seconds per read** (`WB_BD_TIMEOUT`). macOS has no `timeout` command, so
  `wb-backlog` (Python) bounds the read itself. It was 3 seconds until 2026-10-22, when the biggest
  store (1,235 beads) took 1.5–1.9 s alone and about 3 s alongside every other space, so screen 1
  showed it as `(bd unavailable)`. The counts fill in after the screen draws, so a longer limit
  costs nothing unless bd truly hangs.
- **Reads don't disturb running sessions.** Measured on a live store: 40 `bd list` reads running
  alongside 15 `bd update` writes caused zero write failures. So no cache is needed.
- **Empty results.** bd allows one writer at a time, and a locked store has been seen to return
  **empty with exit 0** instead of erroring.
  - So an empty result is retried once.
  - If it's still empty, the space shows `0 open (r to re-check)` rather than a confident `0`.
  - Pressing `r` on screen 2 re-reads.
- **Unreadable stores show `(no readable beads)`** and remain usable for something new. That covers
  `notes`, `atlas` and `done`, which are pre-1.0 JSONL stores. Reviving them is Project 3.

## Auto-start rules (`shell/workbench.zsh`)

`launch` runs at the first prompt only when ALL of these hold:

- the shell is interactive and stdin/stdout are a TTY
- not inside Claude (`CLAUDECODE` unset)
- not VS Code's or another IDE's terminal (`TERM_PROGRAM` is `Apple_Terminal`, or another terminal
  listed in config)
- `WORKBENCH_NO_LAUNCH` is unset (escape hatch: `WORKBENCH_NO_LAUNCH=1` in the environment)
- not a nested shell (`SHLVL` is 1)

**Windows vs tabs.** Apple Terminal opens new tabs in the current tab's folder, which is often a
worktree. The launcher opens there too (changed 2026-10-19, wb-dh5: a repo used to keep it closed,
but tabs are the usual way in). So:

- **every new window and tab** shows the launcher
- **`q`** gives a plain shell in the folder the tab opened in
- **typing `launch`** brings the start screen up from anywhere, any time
- **`launch <bead-id>`** (the full id, like `acme-a2`) skips both screens and starts the session on
  that bead, as picking it on screen 2 would: an open bead goes through the space's session command,
  a claimed one resumes its worktree (never a second one), a closed one refuses. `wb-backlog locate`
  finds the space: it asks the stores seen with that prefix, and any whose prefix it has never seen
  (every store read, screen 1's counts included, remembers its prefix in
  `~/.cache/workbench/bead-prefixes.json`), else every store at once. An id no space has, or more than one has, refuses and leaves a normal prompt (wb-alz.1).

### Opening a bead in a new tab (`wb-open`)

`wb-open <bead-id>` opens a new Terminal tab already in a session on that bead. A session runs it
when you say "open <bead-id>" (its bead's context names the command), or you type
`! wb-open <bead-id>`. The session you ask from is untouched. It checks the bead first, with the
same `wb-backlog locate` as `launch <bead-id>`, so an unknown, ambiguous or closed bead refuses in
the asking session before any tab opens. Then it writes the bead to
`~/.local/state/workbench/open/queue/` (`WB_OPEN_DIR`), pending, and asks for a tab. Terminal answers
with the new tab's tty, and the bead is addressed to that tab alone: its first prompt claims it
(`wb-open claim $TTY`, an atomic rename) and runs `launch <bead-id>`, before any `wb-restore` ticket
and the launcher. A tab on another tty never takes it, so a tab you open while a permission dialog is
up can't take the bead or expire it, and after a restart wb-open's tab starts its bead rather than
resuming a restored session. While a bead is still pending a new tab waits up to 3 seconds for it, in
case it is the one Terminal is about to name. `wb-open` waits up to 10 seconds (`WB_OPEN_WAIT`) for
its tab to take the bead; if it doesn't, `wb-open` takes it back, says to run `launch <bead-id>` in
that tab and exits 1, instead of reporting a session that never started. A ticket no tab took within
60 seconds is dropped, because macOS reuses tty names and a later tab must not start on it by
surprise. With `WORKBENCH_NO_LAUNCH` set, no new tab would run the launcher, so `wb-open` refuses.

Terminal's scripting makes only windows (`do script`), so the tab is System Events pressing Cmd-T
once Terminal is frontmost. That needs Accessibility for Terminal, once, and Automation for
Terminal to control System Events. Without either, `wb-open` says which setting to turn on, takes
its bead back off the queue and exits 1. With no Terminal window open it opens a window and says
so. It refuses outside Apple Terminal (`TERM_PROGRAM`) or without `osascript`, and says to run
`launch <bead-id>` in a new tab instead. `install.sh` links it like every other command. There is
nothing more to set up, because the permissions are macOS's to grant.

Why not a link: the spike on 2026-12-04 (wb-alz.2) option-clicked links printed in a Claude Code
session in Apple Terminal. Claude Code handles the click and opens only http(s) links. A
`workbench://` URL with a registered handler did nothing, bare or as a markdown link. A `file://`
link was revealed in Finder, whether to a `.command` file or to a document type the handler owned.
A local `http://127.0.0.1` listener would work, but every click would go through a browser tab
first, and any web page could reach it. Spike aside: LaunchServices ignores a handler app kept in a
temp folder; one in `~/Applications` registers.

### What's next: `wb-next`

`wb-next [<bead-id>]` prints what is ready to pick up after a bead closes, the same way in every
session. When a session's bead closes, the session hook tells Claude to run it and put the output
in its reply. First the ready beads in the bead's epic (its direct parent, as in the session's
close-out), with how many of the epic's beads are done, then the epic's waiting beads (each with
what it waits on) and those in another session, then the space's other ready beads, at most five,
with how many more `bd ready` would show:

```
Next in epic acme-ep: Invoice sync (2 of 8 done)
  acme-ep.4  NOW P3  Match by supplier ref
  acme-ep.3  P1  Flag invoices with no PO
  waiting:   acme-ep.5  P0  Waits on ep.3 (on acme-ep.3)
  in another session:  acme-ep.6  Someone has it
Ready elsewhere in this space:
  acme-o2  P0  Other urgent work
To start one in a new tab, say "open <id>" (that runs wb-open <id>).
```

Ready means open, not an epic, not in the icebox, not deferred (by status or a defer date still
ahead) and no blocker still open anywhere in the store: one definition (`wb_session.ready`), which
the session hook's close-out list uses too, so the two never disagree. Waiting beads are shown only in the epic,
and never offered to open. Order is the work screen's: NOW, NEXT, the rest, priority within. Every
row has the full id, because `wb-open` takes nothing shorter. Without an id it reads the session's
bead (`CLAUDE_CODE_SESSION_ID`, as `wb-focus` does), else `WB_BEAD`, else shows only the space. It
reads the store with one `bd list --all` and never `bd show`: it runs just after a close, and
`bd show` would move `.beads/last-touched`, the target of the next bare `bd close`.

Rows are ids to ask for, not links, for the reason above (wb-alz.2's spike).

**`q`, Esc or Ctrl-C on either screen leaves you at a normal prompt.** It is never stuck, and it
never exits the window.

## Failure behaviour

**The launcher must never stand between you and a shell.**

| Situation | Behaviour |
|---|---|
| fzf missing | numbered menu plus a one-time hint `brew install fzf` |
| bd missing | spaces still listed, counts show `(bd not installed)` |
| one space's bd fails or times out | that space shows `(bd unavailable)`; the others are unaffected |
| config missing or invalid | one-line message naming the file, then a shell |
| `new-session` fails | its own error is shown, then you are at a shell in `$HOME` |
| any unexpected error in `launch` | trapped: message, then a shell |

## Testing

- **`wb-backlog` and `wb-spaces` run against a fake `bd` on `PATH`**, in the style of the
  `program-overview.sh` tests (2026-10-15). Cases: normal JSON, `[]`, a non-zero exit, junk output,
  a hang past the timeout, a store with no `.beads`, ordering by wave, and in-progress marking.
  Plain bash test script, no framework.
- **`workbench.zsh`** gets each guard checked by running `zsh -i` with the relevant variable set.
- **A `◐` bead** checks both paths: its worktree exists (offer resume) and it doesn't (stale claim).
- **`launch` handoff** runs with `WORKBENCH_DRY_RUN=1`, so it prints the command it would run
  instead of running it. Tests drive fzf via `--filter`, or the fallback menu via stdin.
- **Acceptance is done by Tommy, by hand, in a real Terminal window, before anything is
  published:**
  1. A new window shows the summary.
  2. Acme → a NOW bead → an Acme worktree session starts on the Acme account, already briefed.
  3. Acme → something new → an exploratory worktree.
  4. A personal project → something new → Claude starts in that folder on the personal account.
  5. `q` gives a plain shell.
  6. VS Code's terminal and a new tab inside a worktree do not launch it.
  7. After Claude exits, the shell is in the session's folder (or, in a worktree session whose
     work is merged and bead closed, in the space's root, the worktree gone).

## Publishing

- **The repo stays local** until acceptance passes. Then it is pushed to a **public**
  `tankermantate/workbench`. Public is deliberate: the second laptop can install it without
  signing in to a personal account.
- **Before the first push:** a check that no tracked file contains a real space name, path or email.
  It greps for the names in this machine's `spaces.toml` and every `user.email` git has here (global
  and repo-local), matching whole words. A GitHub noreply address is not a term: it is public by design.
- **Commit authorship is public too.** The repo sets a repo-local `user.email` to the GitHub noreply
  address, and the commits were rewritten to it. The global address is still personal, and bd had
  copied it into older beads as their owner; those were rewritten and the bead history flattened.

## Scope

**In (Project 1):** everything above.

**Out, and filed as separate beads:**
- **Project 2:** move `new-session` and `end-session` into workbench, with Acme's setup steps as a
  hook named in private config, so worktree sessions work for any space.
- **Project 3:** install on the second laptop; revive or retire the pre-1.0 personal bead stores.
- **Not planned:** a persistent side panel during a session, tmux, or any UI beyond the start screen.
