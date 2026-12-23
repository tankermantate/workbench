# workbench

A start screen for every Terminal window. Open a window or a tab and you're in it: every space's
backlog, a choice of existing work or something new, and Claude Code starting in the right folder,
on the right account, already briefed.

```
Terminal opens
  → Space?  each space, with its bead counts         (esc: plain shell)
  → Work?   ✦ something new | that space's beads     (type to search)
  → Claude starts there, with an opening prompt
```

New to workbench? [Getting started](docs/getting-started.md) walks you through the whole loop:
install, plan in the Claude Desktop app, groom the backlog, then build the top task.

## What you need

workbench is a launcher around tools you install and sign in to yourself. It holds no keys and
calls no AI service directly: every Claude session it starts is your own `claude`, on your own
account, using your own plan or API credits.

| You need | Why | Get it |
|---|---|---|
| macOS, with zsh as your shell | The launcher is a zsh script; tab handling uses Apple Terminal (other terminals: see `[launcher].terminals`). | zsh is the macOS default. |
| [Claude Code](https://docs.claude.com/en/docs/claude-code), signed in | Every session the launcher starts is `claude`. | Install it, run `claude` once and log in. |
| [bd (beads)](https://github.com/gastownhall/beads) | The issue tracker: each space's backlog, the beads you pick, the beads sessions close. | `wb-setup` installs it (`brew install beads`) and runs `bd init` in the projects you choose. beads shares anonymous usage metrics; `bd metrics off` stops that. |
| `python3` 3.11 or later | The helper commands are Python. | `brew install python` if `python3 --version` is older (`wb-setup` offers it). |
| `git` | Worktree sessions, and fetching before they start. | Comes with the Xcode command line tools. |
| [fzf](https://github.com/junegunn/fzf) (optional) | Searchable screens. Without it, the launcher shows a numbered menu. | `brew install fzf` |
| [gh](https://cli.github.com) (optional) | For `wb-ship` (pull requests), if a space sets `gh_account`, and to recognise branches squash-merged by a pull request. | `brew install gh` |

## Set up

Install Claude Code and sign in first (run `claude` once). Then, about ten minutes:

```bash
git clone https://github.com/tankermantate/workbench.git ~/dev/workbench
~/dev/workbench/bin/wb-setup
```

`wb-setup` walks you through the rest, asking before each change:

1. **Tools.** It checks python 3.11+, git, Claude Code and beads, and offers to install beads,
   fzf or a newer python with Homebrew.
2. **Commands.** It runs `install.sh`, which links the commands into `~/.local/bin` and, if you
   say yes, schedules the background jobs (see [What runs on its own](#what-runs-on-its-own)).
3. **Spaces.** It asks for your project folders, one at a time, and writes
   `~/.config/workbench/spaces.toml`. A space is a project folder (or a folder of projects) the
   launcher offers. For a git repository it asks whether each task should get its own
   [worktree](#worktree-sessions); for a folder with no backlog it offers `bd init`, which adds a
   `.beads` folder, notes telling Claude about it and git hooks, and commits them. It also offers
   a **Demo** space with three sample tasks to try the launcher on (in
   `~/.local/share/workbench/demo`; delete its `[[space]]` and that folder to remove it).
4. **Terminal.** It adds the launcher line to the end of `~/.zshrc` (and `~/.local/bin` to your
   `PATH` if it isn't there).
5. **Claude Desktop.** When this version has `wb-mcp`, it offers to connect the Claude Desktop
   app, so you can plan with your tasks in a chat.

It ends by running `wb-doctor`. Then open a new Terminal window: the launcher appears. Pick a
space, then a bead or `✦ something new`, and Claude starts in that folder. Run `wb-setup` again
to add projects (it never overwrites `spaces.toml`, and skips what's done); edit `spaces.toml`
by hand for everything else: `spaces.example.toml` documents every key.

**`wb-doctor`** checks the setup any time: one line per check, `!!` for what to fix and how,
`--` for optional things. If the launcher doesn't appear, run it, or `launch`.

Optional, once the basics work: a status line showing the session's bead and space, and a bell on
the tab that needs you (see [While you work](#while-you-work)); planning rituals (see
[Planning rituals](#planning-rituals)).

<details>
<summary>Setting up by hand instead</summary>

Run `./install.sh` (or `./install.sh --no-schedule`) in the clone and add the `source …/workbench.zsh`
line it prints to the end of `~/.zshrc`. Copy `spaces.example.toml` to
`~/.config/workbench/spaces.toml`; the least that works is a name and a folder per space:

```toml
[[space]]
name  = "My app"
root  = "~/dev/my-app"
beads = true
```

Then run `bd init` in each space's folder, and `wb-doctor` to check.
</details>

### What runs on its own

`./install.sh` adds two macOS launch agents (skip both with `--no-schedule`):

- **A session snapshot every 10 minutes** (`wb-restore save`), so you can bring your sessions back
  after a restart. It only reads which sessions are open: no Claude usage.
- **Weekly grooming, Saturdays at 06:00** (`wb-groom run --all`). For each space that has a plan
  (you create one with `wb-groom strategy <space>`), it runs `claude -p` once to judge that space's
  backlog. **This uses your Claude account's usage**, on that space's Claude profile. With no plans
  set up, it grooms nothing and uses nothing.

The launcher also looks for **a new version**, at most once a day: in the background it asks the
repo you cloned from (GitHub) for its release tags (`git ls-remote`), with a 5-second timeout,
and says nothing if that fails. Nothing about you or your spaces is sent. When a newer release
is out, its first screen says `workbench 0.2 available: wb-update`. Turn the look off with
`update_check = false` under `[launcher]` in `spaces.toml`.

### Updating

`wb-update` brings you to the latest version: it pulls (fast-forward only), re-runs
`install.sh` (keeping the schedule if you installed it) and shows what changed since your
version, from `CHANGELOG.md`. It refuses, changing nothing, when your checkout has local
changes or isn't on a branch. `wb-update --version` prints the installed version.

## Daily use

- **New window or tab:** the launcher opens by itself. Pick a space, then a bead or
  `✦ something new`.
- **esc:** a plain shell, in the folder the tab opened in (q in the numbered menu).
- **`launch`:** brings the launcher back from any shell. **`launch <bead-id>`** (the full id, like
  `acme-a2`) skips the screens and starts the session on that bead, or resumes it where it's claimed.
- **`wb-open <bead-id>`:** a new Terminal tab already in a session on that bead, while the session
  you're in carries on. Say "open acme-a2" to a session and it runs it. The first time, macOS asks
  to let Terminal control System Events. Turn Terminal on under Privacy & Security >
  Accessibility, or `wb-open` will tell you to.
- **The first screen** is a table of your spaces: how many Claude tabs are waiting for you, how
  many tasks are flagged for you to decide, what's planned this week and up next, and what's in
  progress (with how many have sat untouched over a week). A group's spaces sit under one
  heading; folders with no task list are listed together at the end. Grooming's news (a run to
  review, a strategy session due) has its own rows under PLANNING; choosing one opens that space.
- **`wb-next`:** what's ready after a bead closes: the ready beads in its epic, then the space's
  other ready beads, each by full id. A session runs it when its bead closes and shows you the
  list; say "open <id>" to start one in a new tab.
- **`✦ more: …`** (the last row of the first screen) holds the commands about workbench as a whole:
  `New space`, `All open tabs`, `Clean up finished work` (`wb-tidy`), `Check my setup`
  (`wb-doctor`), `Update workbench` (`wb-update`) and `Sync the roadmap page` (`wb-roadmap sync`),
  each described by what it does for you. esc or `← back` returns to your spaces.
- **`New space`** starts a project in a new folder, sized to what it is. *An idea or notes* gets
  git and a backlog in one of your glob spaces (or its own space when you have none), with no
  branches. *A tool for me* gets its own space under `~/dev`, a branch per task, and a CLAUDE.md
  that tells Claude how work is done there: commit when a bead closes, then fast-forward `main` on
  this Mac, or push and open a pull request once the repository has an `origin`. It asks for the
  name and, when your spaces use more than one, the Claude account; then Claude starts in the new
  project to shape it into its first epic. *Something to ship* is a tool, then a private GitHub
  repo for it (asked first). `wb-new-space` runs the same questions from any shell
  (`--json` to make one without asking). An existing folder is `wb-setup`'s job.
- **`✦ publish to GitHub`** (on the work screen of a space with branches whose repository has no
  `origin` yet) makes a private GitHub repository for it with `gh repo create --private --source .
  --push`, under the space's `gh_account` when it sets one, after showing `owner/name` and asking.
  From then on the space's CLAUDE.md process pushes each branch and opens a pull request instead
  of merging on this Mac. It refuses, saying why, when the folder is on a task branch, has no
  commits, sits inside another repository or gh isn't logged in. `wb-publish <folder>` does the
  same from any shell (`--check` to see what it would make).
- **A bead already claimed in a worktree:** the launcher offers to resume it there
  (`claude --continue`).
- **Labels the work screen reads:** `wave:1` and `wave:2` put a bead under *this week* and *up
  next*; `icebox` puts it in a last section, *someday*, and out of the open count, whatever its
  wave. A claimed bead untouched for over 7 days shows `untouched 23d`, so a forgotten session
  stands out.
- **The goal, above the list:** in a space with a plan, the month's goal from its `goals.md` (the
  `Done when:` line, else each goal's name), then when the goals were set, the last grooming and
  the next one. `wb-groom goal <space>` prints the same.
- **Rows:** each row is a bead's priority (`P0` most urgent, in bold, to `P4`), its title, then its
  epic, dim; the id and the rest are in the detail pane.
- **Blocked beads:** a bead with an open blocker (`bd dep add`, or `add_dependency` from Claude)
  is marked `⊘` (a claimed one keeps `◐`) and ends with what it waits on (`waits on Setup`, or
  `waits on 2 tasks`). Its detail pane lists each open blocker under `blocked by:`, and the beads
  waiting on it under `blocks:`.
- **To decide, then start here:** every bead flagged `attention` (due soon, or neglected and
  protected) comes first, under *to decide*, ending with what to decide; a long backlog then has
  *start here*, its top three ready beads and why each was picked (a fresh claim, this week / up
  next, a "Done when" line, what it unblocks). Each bead shows once: the sections after skip the
  ones already shown. The header line counts open beads and those added and done in the last 30
  days.

It stays closed inside Claude, in a nested shell, in an IDE's terminal (only Apple Terminal and
terminals listed in `[launcher].terminals` count), and when `WORKBENCH_NO_LAUNCH=1` is set.

## Worktree sessions

A space with `worktrees = true` gives each piece of work its own git worktree and branch, in
`~/.worktrees/` (`WB_WORKTREES_DIR` overrides). The launcher does this for you; the commands also work by hand:

```bash
new-session <bead-id>              # worktree named after the bead; claims it in bd
new-session <space-key> [topic]    # no bead: worktree named after the topic
wb-ship [<worktree>]               # push, open the pull request, wait for CI, report (never merges)
end-session [<worktree>]           # remove it by hand (the launcher does it when Claude exits)
```

`new-session` fetches, branches from the default branch, points the worktree at the space's bead
store, runs the space's `on_create` hook, claims the bead and starts Claude. It first refuses a bead
someone else is already building, before making anything: one in progress in another worktree that
still exists, one an open pull request names (on a GitHub origin, when `gh` is logged in; a cloud
run claims a bead that way, and bd can't see it), or one the space's `claim_check` refuses. `--force` starts anyway. When the pull request is the bead's
(its id in the title, or after `Closes`/`Fixes`/`Resolves`) and its branch is in a worktree on this Mac
that no other bead is in progress in, `new-session` carries on there instead (continuing its
conversation if it has one); with none here, it says how to check that branch out. A pull request
that only mentions the bead ("blocked by acme-a2") just refuses, as `--force` can override. A
claim that fails stops the session too, since no one else could see it was building the bead.

When Claude exits in a session the launcher started, the launcher runs `end-session --if-merged`
on the worktree, so you don't have to: a branch that is merged, with its bead closed, goes (worktree
and branch); anything else stays, with one line saying why (`kept acme-fix-login: 'feat/fix-login'
is not merged into main yet.`), so a pull request waiting to merge keeps its folder and its
conversation. Worktrees whose pull request merges after you've left show up on the launcher's first
screen as `✦ 2 finished worktrees, tidy?`, which runs `wb-tidy`.

`end-session` refuses while the worktree has uncommitted or unpushed work, while the space's
`before_end` hook fails, while a Claude session is open in it (the launcher removes it when that
session exits), or when no space in your config claims the repo (`--no-space` goes ahead
anyway). `--force` skips those checks and keeps the branch. A merged branch is deleted; an
unmerged one is kept. A branch squash-merged through a pull request counts as merged when `gh`
says the pull request's head is the worktree's HEAD, so a squash merge needs no `--force`. Either way it appends a note to the session's bead saying what happened,
without closing it: merged isn't the same as done.

`wb-ship` is the step between: with the work committed, it pushes the branch (never forced),
opens a pull request into the default branch (or reuses the open one), waits up to nine
minutes for its CI checks, and reports: the checks, and what GitHub says of the pull request (its
labels, such as a repo's own risk tiers, its review decision, whether auto-merge is on, and who
merged it once it's merged). It never merges. Merging is GitHub's and the repo's: required checks,
the repo's own auto-merge workflow for what it calls low risk, and you on GitHub for the rest, so
every merge and who made it is on GitHub's record. Run it again later and it notes the merge on
the session's bead, once; it notes the pull request when it opens. A worktree session's opening
prompt tells Claude to use it and never to merge.

With `.workbench/review.toml` on the repo's default branch, `wb-ship` first runs the file's `gate`
command (a failure pushes nothing), and while CI runs a fresh read-only Claude session reviews
the change and posts its findings on the pull request as a comment. The review decides nothing.
Exit codes: 0 reported (green, merged, or nothing to ship), 1 refused, red or a failed gate,
2 usage, 11 checks or the review still running. It needs [gh](https://cli.github.com), logged in.

## While you work

A session the launcher (or `new-session`) starts knows which bead it's on:

- **Your status line can show it.** `wb-statusline-bead` reads the status line's JSON on stdin and
  prints `◆ x1y <title>`, `✓ x1y done · close this session`, `◇ no bead`, or nothing outside a
  workbench session. Call it from your own status line script:

  ```bash
  input=$(cat)
  bead=$(printf '%s' "$input" | wb-statusline-bead)
  printf '%s %s\n' "$bead" "$the_rest_of_your_line"
  ```

  With no status line of your own, point `statusLine` in your Claude settings at
  `wb-statusline-bead` directly.
- **It can show which space you're in, too.** `wb-statusline-space` reads the same JSON and prints
  the space's name as the launcher shows it (`Acme`), `Acme ⑂ worktree` in one of its worktrees,
  or `(folder)` where no space claims the folder. It goes by the folder Claude started in, so a
  tool's `cd` doesn't move it, and it finds a worktree's space the way `end-session` does. Put it
  first on the line when you work across several spaces:

  ```bash
  space=$(printf '%s' "$input" | wb-statusline-space)
  ```

  Give a space a `color` and it's easy to spot in a row of terminal tabs. `--json` hands back
  the parts (`label`, `space`, `worktree`, `color`, `emoji`), so your script can title the tab
  with the colour's circle first:

  ```bash
  sp=$(printf '%s' "$input" | wb-statusline-space --json)
  tab="$(jq -r '"\(.emoji) \(.label)" | ltrimstr(" ")' <<< "$sp") · $task"   # 🟣 Acme · x1y fix
  printf '\033]1;%s\007' "$tab" > /dev/tty
  ```
- **Claude gets the goal back after compaction or resume:** the bead's title, description and
  acceptance criteria.
- **`✦ something new` picks up its bead.** The first bead Claude claims in the session becomes the
  session's bead. Before filing it, Claude offers a light spec: a few done-when checks (the bead's
  acceptance criteria, which the work screen's picks rank on) and a line or two of approach. Say
  skip and it files the bead without them.
- **Claiming a second bead asks first.** Claude asks whether to continue in this session or start
  fresh. Start fresh puts the bead back to open, for you to start from the launcher in a new tab.
- **Closing the bead ends the session's job.** Claude finishes the close-out (commit, and in a
  worktree space ship), then tells you to `/exit` and start the next bead fresh. The launcher
  removes the worktree at `/exit` once its work is merged.
- **`wb-tabs`** shows every open terminal tab, grouped by what it needs from you: waiting on you
  (`blocked` on a prompt, or `your turn` with its bead still open, each with its goal and next
  step), working, and nothing pending. Plain shells and sessions with no bead are labelled, not
  dropped. It only reads, in about a second; a bead store that doesn't answer within 2s
  (`WB_TABS_BD_TIMEOUT`) says so on its rows. The launcher has it too, as
  `All open tabs` under `✦ more: …`, where it's a list: Enter or a double-click goes to that tab (Apple Terminal), and esc brings you back. The first screen also shows a yellow
  `N tabs` under WAITING ON YOU on each space, and `N tabs waiting for you` on `✦ more: …`.
- **A bell on the tab that needs you:** add `"preferredNotifChannel": "terminal_bell"` to
  `settings.json` in each Claude config dir. Claude Code then rings the terminal bell when a session
  finishes or pauses for permission while you're away, and Apple Terminal shows it on that tab.
- **Restarting without losing your tabs.** `wb-restore save` records every open Claude session
  (its folder, account and session id, and its space and bead); `install.sh` also runs it every 10
  minutes, so a crash is covered too. After the restart, the first new tab asks
  `11 sessions were open before the restart. Bring them back? [Y/n]` (answer no and it doesn't ask
  again until the next restart), or run `wb-restore` yourself: it takes the newest snapshot from before the boot, leaves out sessions still open and
  folders that are gone, lets you untick any you're done with, then opens one Terminal window per
  session. Each new window resumes its session (`claude --resume`) on the same account and bead,
  instead of showing the launcher. Allow Terminal under System Settings > Privacy & Security >
  Automation the first time. Snapshots older than 7 days are pruned; they live in
  `~/.local/state/workbench/restore/`.
- **When to restart.** Once the Mac has been on 30 days or swap reaches half of its memory, which
  is when it starts to grind, the launcher's screens say so in yellow: `Time to restart: this Mac
  is using 16 GB of swap on 32 GB of memory. Your tabs reopen afterwards.` Until then they say
  nothing. `wb-health` prints the numbers any time: `up 19 days · swap 16 GB on 32 GB RAM`.
- **Tidying finished worktrees.** `wb-tidy` lists every worktree with whether it's finished:
  merged into the default branch (squash merges too, through `gh`), nothing uncommitted, no Claude session open in it, and its bead
  closed. It offers only those, all ticked; Enter runs `end-session` on each, one at a time,
  stopping at the first refusal. Anything else is listed with why it stays. A worktree no bead
  names stays too; `wb-tidy --no-bead` offers those as well, when merged and clean. The
  launcher's first screen shows `✦ N finished worktrees, tidy?` when there are any (`wb-tidy
  --count`, read in the background with the other counts); choosing it runs `wb-tidy`.
- **`wb-focus`** prints this session's bead. Inside Claude, `wb-focus <id>` moves the session to
  another bead, and `wb-focus --clear` drops it.

After pulling a new workbench, rerun `./install.sh` so new commands like these are linked onto your PATH.

All of this comes from hooks passed with `claude --settings` at launch. A `claude` you start by
hand is unchanged, and nothing is written into your repos or `~/.claude`. Those hooks, and the
record of which session is on which bead, live in `~/.cache/workbench/`.

## Planning rituals

Three rituals keep a space's backlog pointed at what matters. A space takes part once it has a
**plan directory**, `~/.config/workbench/plans/<space>/` (`$WB_PLANS_DIR`), which is private and never
in this repo: `goals.md` (3-5 goals, a `date: YYYY-MM-DD` line, optional `sprint: now=5 next=8`),
`protected.md` (a `labels:` line plus words for judgement), `calendar.md` (dated obligations),
`evidence.md` (what you have heard hurts, and the challenges you turned down; the review writes it with you) and
`sources.md` (what else to read; a `run: <script>` line names a script in the space root that grooming runs first, as you, with a bare `bd` read-only, and hands its output to the judge: name only a script you trust).

| When | What | Who |
|---|---|---|
| Saturday 06:00 | **Grooming**: a read-only Claude judges the backlog against the plan. `wb-groom` applies what policy allows (sprint labels, icebox of unprotected beads, `attention` flags) and leaves the rest as proposals. A run that fails (an expired Claude login, say) posts a macOS notification saying why. | launchd, unattended (`wb-groom run --all`, log in `~/.local/state/workbench/groom/launchd.log`) |
| Any time you want it | **Groom now**: a space with a current plan has `✦ groom now` on its work screen. It says what it will do and waits for Enter, grooms the space in that tab (usually 2 to 5 minutes; ctrl-c stops it with nothing changed) and goes straight into the review. | you, with Claude |
| Next time you open the launcher | **Review**: screen 1 has a PLANNING row, `✦ Review Saturday's grooming of Acme` (`(partial)` when the judge did not show it read the whole backlog, so nothing was applied unattended; `(4 earlier not reviewed yet)` when older runs are still to review too; or `Grooming of Acme didn't run on Oct 24: see launchd.log` when a Saturday run left nothing to review, `Grooming of Acme failed on Saturday: see its summary` when the newest run stopped with nothing applied, `…: Claude's login expired, log in again` when the fix is a fresh login on the space's Claude account); the work screen has `✦ review Saturday's grooming`. Claude asks what you have heard or felt since last time, then opens with **the challenge**: what hurts most and the evidence for it, whether each goal still holds, what to stop or shrink, and a better way. Then it walks the rest with you and applies what you accept. Goals change only on your yes. | you, with Claude |
| A new space's first plan | **Start a plan**: a beads space with no plan and no grooming runs has `✦ start a plan` on its work screen (screen 1 says nothing). It is the strategy session below, drafting from the backlog. | you, with Claude |
| Monthly, or when the plan is 30+ days old | **Strategy**: screen 1 shows `strategy due`; Claude prepares from the month's closes and what you reversed, and rewrites the plan with you. | you, with Claude |

A plan whose `goals.md` has no date or is over 45 days old, or that has no `protected.md`, counts as missing or stale and fails closed: grooming still runs, but
applies nothing and its summary leads with "strategy session needed".

Each run is a folder, `~/.local/state/workbench/groom/<space>/<YYYYMMDD-HHMM>/` (`$WB_GROOM_DIR`), holding
`summary.md` (read this first), the judge's `decisions.json`, and a record of every change
(`before.jsonl`, `applied.jsonl`). Finishing a review writes a `reviewed` file there.

```bash
wb-groom strategy <space>     # start a space: makes the plan dir from templates, prints its path
wb-groom run <space>          # groom one space now (or --all)
wb-groom undo <run dir> [id]  # put beads back exactly as they were; refuses one changed since
wb-groom apply <run dir> <space root> --plan <plan dir> --proposal <n>   # one proposal (review does this)
```

Fresh template plans carry `date: YYYY-MM-DD` on purpose: until the first strategy session sets a
real date, the plan counts as missing.

## Plan in Claude Desktop

Talk your plans through in the Claude Desktop app, against your real beads: ask what's in an epic,
split it into tasks, sharpen a description, and the changes are in the launcher next time you open it.

```bash
wb-mcp connect      # quit Claude Desktop first; then open it again
wb-mcp check        # which spaces Desktop can see, and whether it's connected
wb-mcp disconnect   # take it out again
```

Desktop sees only the spaces of the account it's signed in as: a space belongs to the account its
`claude_config` is logged in to (`~/.claude.json` without one). Sign Desktop in to another account
and it sees that account's spaces instead. Claude can file, refine and link beads there; it can't
close, claim or defer them, can't change grooming's labels (`wave:1`, `wave:2`, `icebox`,
`attention`), and can't lower a protected bead's priority.

Claude can also start a new project there, as `New space` does in the launcher: tell it the
name and whether it's an idea or a tool. It goes in `~/dev` (or your area, for an idea) on the
account Desktop is signed in as, never at a path the chat picks; when workbench can't tell which
`claude_config` that account is, it refuses and points you to the terminal.

An idea carries over between a chat and Claude Code through its epic: the why in its
description, decisions in its design, open questions in its notes. Ask a chat to pick up an idea
and it reads them, with what Claude Code shipped since; before it ends, it records what you
decided or left open. A Claude Code session on a bead in that epic gets the same thinking when it
starts, and is asked to write back what changed. Spec:
`docs/specs/2026-11-17-plan-in-claude-design.md`.

## The roadmap page, on the web and the phone

A page in your own Claude account shows each space's open beads and takes changes: a title, a
priority, a note, a new task. They wait on the page until you sync, because only a Claude Code
session on your Mac can reach it.

```bash
wb-roadmap sync [SPACE]   # a Claude session: publish the page the first time, apply its changes, refresh it
wb-roadmap url            # the page's link for this account
```

The launcher has it under `✦ more: …` as `Sync the roadmap page`. The page shows the spaces of the
account the session runs as (`SPACE` picks a space's `claude_config`). Changes from the page keep
the same rules as Claude Desktop. A bead that changed on the Mac since the page last synced keeps
the Mac's version, and the page says the change wasn't applied. The page holds a copy of the tasks
it shows, as files anyone who can open the page can read, so keep it shared with no one: a sync
stops when the page is shared. Spec:
`docs/specs/2026-11-27-roadmap-view-design.md`.

## Configuration

Everything about your machine lives in `~/.config/workbench/spaces.toml` (or `$WORKBENCH_CONFIG`),
never in this repo. `spaces.example.toml` documents every key. In short:

| Key | Meaning |
|---|---|
| `name`, `root` | A space and its folder. `glob` instead of `root` makes one space per folder. |
| `beads` | `true`, `false` or `"if-present"`. |
| `worktrees`, `space_key` | Sessions get their own worktree; `new-session <key>` names the space. |
| `claude_config` | A non-default Claude profile (`CLAUDE_CONFIG_DIR`) for this space. |
| `protocol` | A file every session in this space reads first. |
| `safe` | Ask before every action. Otherwise sessions start in Claude Code's auto mode: routine actions run unprompted, risky ones are still stopped. |
| `color` | `red`, `orange`, `yellow`, `green`, `blue`, `purple` or `brown`: the space's colour in tab titles and the status line (see `wb-statusline-space`). |
| `folder_colors` | A glob space only: colours for some of its folders, like `{ alpha = "red" }`; the rest keep its `color`. |
| `[launcher]` `update_check` | `false`: never look for a new version (see [What runs on its own](#what-runs-on-its-own)). |
| `judge_env` | Variables the grooming judge needs beyond its allowlist (a proxy, Bedrock), with their values. |
| `gh_account` | The `gh` account to switch to before fetching, and the one `end-session` and `wb-tidy` ask GitHub as whether a pull request squash-merged a branch. |
| `on_create`, `before_end` | Hooks: one-line shell commands, run in the worktree with `WB_SPACE`, `WB_WORKTREE`, `WB_PROJECT`, `WB_SOURCE`, `WB_BRANCH`, `WB_BEAD` set, and `WB_SHA` for `before_end`. Keep private setup scripts in `~/.config/workbench/hooks/`. |
| `claim_check` | Hook run by `new-session` before it makes anything for a bead, in the main checkout's project folder, with `WB_SPACE`, `WB_WORKTREE` (not made yet), `WB_SOURCE`, `WB_BRANCH`, `WB_BEAD` set. Any exit but 0 refuses the bead (`--force` skips it), so a "couldn't check" refuses too. For a repo's own rule about who is building what. |
| `close_cmd` | The command a session runs to close its bead once the pull request merges, when the repo has its own (say one that checks the merge and reports), like `'scripts/close {id} --pr {pr} --reason "<what shipped>" --apply'`. `wb-ship` prints it with `{id}` and `{pr}` filled in, and the folder to run it from, in place of `bd close`; the session hook counts it as a close. One line, with `{id}` as a word of its own; spaces sharing a root must share it. |
| `after_end` | Hook run by `end-session` right after the worktree is removed, on every path including `--force`, in the main checkout's project folder (the worktree is gone), with the same variables. For cleanup outside the folder. A failure or a 60 s hang only warns. |

**Long commands run in the background.** Sessions the launcher starts run `wb-ship` as a background
command: it waits minutes for CI, which in the foreground holds the session and can hit Claude's
10-minute command limit. To add your own long commands (a slow test gate, say), list their names, one
per line, in `~/.config/workbench/background-commands` (next to `spaces.toml`; `#` starts a comment).
A call is only moved to the background; it still goes through your permission rules and hooks.

## Tell us how it's going

workbench has no telemetry and collects nothing about you, so the only way we learn what works is
when you say. Three short forms, all public issues (leave out private names):

- [Tell us your setup](https://github.com/tankermantate/workbench/issues/new?template=setup.yml): a two-minute, opt-in note on how you use it.
  Every question is optional, and one box offers a short interview.
- [Something's broken](https://github.com/tankermantate/workbench/issues/new?template=bug.yml): paste `wb-doctor`'s output and `wb-update --version`.
- [An idea or a missing piece](https://github.com/tankermantate/workbench/issues/new?template=idea.yml).

## Development

```bash
tests/run.sh             # every test; plain bash, with fake bd, gh and claude
scripts/check-leaks.sh   # before any push: no private names in files, history or the bead db
```

Changes go through pull requests: work on a branch (the launcher gives each session its own
worktree), push it and open a pull request. GitHub runs `tests/run.sh` on macOS for every pull
request, and `main` only takes a merge with green tests.

Each pull request says what changed for users in its own `changes/<YYYY-MM-DD>-<slug>.md` (one
bullet, in `CHANGELOG.md`'s voice) and never edits `CHANGELOG.md`, so parallel pull requests don't
conflict. Releasing: in a pull request, run `scripts/release X.Y`, which bumps `VERSION` and folds
the fragments into a `## X.Y — <date>` section at the top of `CHANGELOG.md` (a test keeps the two
in step). Once it's merged, tag the merge and push the tag: `git tag vX.Y <sha> && git push origin vX.Y`. Within a day every
launcher on an older version shows the notice.

Designs and plans are in `docs/specs/` and `docs/plans/`.

## License

MIT. See `LICENSE`.
