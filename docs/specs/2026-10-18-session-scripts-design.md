# Session scripts — worktree sessions for any space

**Status:** shipped · **Date:** 2026-10-18 · **Project 2 of 3** (bead wb-5jy;
see Scope in `2026-10-16-launcher-design.md`)

## Why

`new-session` and `end-session` live in `~/scripts` and only know one space. They find the repo by
trying two fixed paths, know one domain (`acme`) and one bead prefix (`acme-app-`), fix the project
folder in code, and carry that space's setup (`.env.local` link, `npm install`), its GitHub account
and its predeploy gate inline. A personal repo cannot get a worktree session at all, and the
launcher's `worktrees = true` only works for the one space the scripts were written for.

The goal: **any space with `worktrees = true` gets isolated worktree sessions**, and everything
specific to one space lives in that machine's private config, not in code.

What the user said:
- Worktree sessions are wanted for Acme **and some personal repos** in the coming months.
- Sessions are **started from the launcher**; `end-session` is still **typed by hand** (or run by
  Claude at the end of the work). Acme's protocol also tells people to type `new-session <id>`.
- Space-specific steps are **commands named in `spaces.toml`**, not scripts inside each repo and not
  fixed declarative fields.

## What you get

Two commands move into this repo, `bin/new-session` and `bin/end-session`. `install.sh` links them
into `~/.local/bin` like the other `bin/*` files. Both stay bash, as they are today.

### `new-session`

```
new-session <bead-id> [--space <key>] [--no-launch] [--safe]
new-session <space-key> [topic words…]  [--no-launch] [--safe]
```

| Shape | Branch | Worktree |
|---|---|---|
| bead id | `fix/<slug of title>` for a bug, `feat/<slug of title>` otherwise | `<dir>/<key>-<slug>` |
| space key, no topic | `explore/<YYYY-MM-DD-HHMMSS>` | same rule |
| space key + topic | `explore/<slug of topic>` | same rule |

`<dir>` is `$WB_WORKTREES_DIR`, default `~/.worktrees` (where existing worktrees already are). The
slug rules are today's: lowercase, non-alphanumerics to `-`, dashes collapsed, cut at 40 characters.

**Dropped:** the explicit form (`new-session acme feat/x --bead <id>`), `--type` and `--slug`. The
launcher never uses them.

**Which space.** A first argument that is a space key picks that space. Otherwise it is a bead id:
`--space <key>` names the space (the launcher always passes it); without it, `new-session` asks each
worktree space's bead store (`bd show <id> --json`, bounded by `WB_BD_TIMEOUT`) and takes the first,
in config order, that has the bead. Only a space's own store counts (a `.beads` between its root and
its repo top), because bd itself walks further up into stores that aren't the space's; `--space`
naming a space without one is an error. No bead-prefix configuration. Neither found: one error line
listing the space keys.

**Steps, in order:**
1. **Repo and project folder.** The repo is the git repo containing the space's `root`
   (`git rev-parse --show-toplevel`); the project folder is where `root` sits inside it
   (`--show-prefix`, empty at the repo top). `root` not in a git repo: error, nothing created.
2. **Pre-checks.** The worktree path already exists, or the branch is checked out in another
   worktree: error, exit 1, nothing created. One exception (wb-vz7): in bead shape without
   `--force`, a path that is a linked worktree on the bead's own branch is that bead's, left by an
   earlier session that opened no pull request. It is no refusal but a resume, like a pull
   request's (step 3b): the same guards (no Claude session open in it, no other bead in progress
   there) and the same skipped steps.
3. **Base.** If the repo has an `origin` remote: switch gh to `gh_account` if set (below), `git fetch
   origin`, best-effort `git pull --ff-only` of the main checkout (a failure is a note, as today),
   and branch from `origin/<default>`. When that pull moves the workbench's own checkout (the one
   `new-session` runs from), it runs `install.sh --no-schedule` quietly so pulled commands are
   linked; a pull that moves nothing installs nothing, and a failed install is a note. **No `origin`:** no fetch; branch from local `<default>`.
   `<default>` is the **default branch**, found the same way by both scripts: `origin/HEAD`'s target
   when there is an `origin` that sets it, else `main` if that branch exists, else `master` if it
   exists, else the main checkout's current branch.
3b. **Held elsewhere?** Bead shape only, unless `--force` (which says on stderr that it didn't
   check). Added by wb-03x: bd's `--claim` re-claims an in-progress bead for the same assignee
   (checked on bd 1.1.0), and every session on the Mac is the owner's, so the claim is no fence;
   and a cloud run claims by opening a pull request, which bd can't see. Refused with exit 1,
   before anything is made, naming the holder and `new-session <id> --force`, when:
   - the bead is `in_progress` and claimed in another worktree (`worktree_of`: the `wb_worktree`
     link, else the last claim note) that still exists, unless that is the worktree a resume
     (below) carries on in: opening a bead again after a resume resumes again (wb-cq1). One that's
     gone is a session that ended with the work unfinished, so carrying on is allowed. In progress
     with no worktree recorded only notes it;
   - an open pull request names the bead id (not a child `<id>.N` or a longer id) in its title or
     body, other than one on this branch. Only for a GitHub origin (`WB_PR_CHECK=1` forces it, `0`
     skips it). `gh` is optional: when it is missing or `gh auth status` fails, the check is
     skipped with a note. A logged-in `gh` whose `gh pr list` fails or takes over 20 s
     (`WB_GH_TIMEOUT`) refuses too. A pull request is the bead's own when the id is in its title
     or follows a closing keyword in its body (`Closes`, `Fixes`, `Resolves` and their tenses, an
     optional colon). One that only mentions it in the body ("blocked by <id>") may be another
     bead's, so it refuses as above, `--force` and all, and is never resumed in (wb-cq1). When
     exactly one of the bead's own pull requests has its branch checked out in a linked worktree
     here (`git worktree list`; never the main checkout, and never for a pull request from a fork,
     whose branch is not the local one of that name), that is no refusal but a resume (wb-1dr):
     the session carries on in that worktree, on that branch, saying so, unless a Claude session is
     open in it now (`lib/wb_live.py sessions-in`; one that can't be told refuses too), since a
     second one would share its conversation, or another bead is in progress there
     (`wb-backlog claimed <store> <worktree> --in-progress`; a store bd can't read refuses too):
     then the worktree is that bead's. Two such worktrees refuse, naming both. With none, the
     refusal says how to check the branch out, not `--force`, which would make an empty worktree
     from the default branch beside the work: `git fetch` and `git worktree add`; switching the
     main checkout off the branch first when it is there; `git fetch origin pull/<N>/head:pr-<N>`
     for a fork's. A resume's later refusals (the `claim_check`, the store check, a failed claim)
     never offer `--force` or `end-session --force` either: the worktree is the pull request's,
     with its work, and is left as it was;
   - the space's `claim_check` hook (below) exits non-zero.
4. **Create** the worktree on the new branch. A resume skips this, and step 6: the worktree was set
   up when it was made. The beads link and the claim (naming the resumed worktree's branch and
   worktree) still run, so the next open finds it claimed there. With `--no-launch` a resume adds
   a `WORKTREE_RESUMED=1` line before `WORKTREE_DIR=`; the launcher then starts Claude with
   `--continue` when the folder has a conversation (as for a claimed bead), else on the bead's
   opening prompt. Launched by `new-session` itself, it adds `--continue` the same way.
5. **Beads link.** If the space has a bead store (the nearest `.beads` from `root` up to the repo
   top that holds bd's `config.yaml` or `metadata.json`; a `.beads` without them, such as old exports
   left in a subfolder, is skipped, as bd skips it), the worktree gets the matching `.beads` folder (mode 700, created if git
   didn't check one out) with a `redirect` file pointing back at the real store, using bd's relative
   path convention. Without it, bd in the worktree sees no database. Then `bd where --json` in the
   project folder must name that store (wb-zj2). bd 1.1.0 follows the redirect, the subfolder case
   included, but a bd reading the worktree's own copy of the tracked `.beads` would put the
   session's bead writes in a store nobody else sees. A different store, or no answer (bd missing,
   failing, slow past `WB_BD_TIMEOUT`, no JSON), stops `new-session` with exit 1 before
   `on_create` and the claim; the worktree stays and the message gives `end-session --force <path>`.
   `WB_SKIP_STORE_CHECK=1` skips the check.
6. **`on_create`**, if set (below).
7. **Claim**, bead shape only: `bd update <id> --claim --append-notes "Branch: <branch> (worktree at
   <path>)" --set-metadata "wb_worktree=<path>"`. Append, not replace: `--notes` would erase the
   bead's existing notes. The metadata link is what survives a later session that does replace them
   (`bd update --notes`), so readers (`lib/wb_session.py` `worktree_of`: the launcher's resume offer,
   `end-session`, `wb-tidy`) take it first and fall back to the last claim note, for beads claimed
   before it existed. A failed claim stops the session (exit 1; the worktree stays and the message
   gives `end-session --force <path>`): a session on a bead it couldn't claim is one no other
   session can see (wb-03x).
8. **Banner**: space, worktree, branch, project folder, bead.
9. **`--no-launch`**: the last line is `WORKTREE_DIR=<worktree>/<project folder>`, and it exits 0.
   That is the launcher's contract today.
10. **Otherwise launch Claude** in the worktree's project folder: `CLAUDE_CONFIG_DIR` set from the
    space's `claude_config` for that one command (removed when unset), and
    `--permission-mode auto`, or `--permission-mode manual` when the space is `safe` or `--safe` was given. Inside a
    Claude session, or without a terminal, it prints the `cd` + `claude` line to run instead and
    exits 0 (today's nested-session guard).

### `end-session`

```
end-session [<worktree-path>] [--force | --if-merged] [--no-space] [--base=<branch>]
```

Kept from today: default target is the current worktree; it refuses the main checkout and anything
that isn't a registered worktree; it refuses a dirty tree, and with an `origin` it refuses commits
that aren't pushed; all of that is skipped when nothing is at risk (every commit already on the base
branch); `--force` bypasses the checks and keeps the branch; a branch merged into the base (local or
`origin/`) is deleted after the worktree is removed, otherwise kept with the command to delete it.

Changed:
- **Main checkout** comes from the worktree itself (`git rev-parse --git-common-dir`), not from fixed
  paths.
- **Which space**: a space with `worktrees = true` whose repo is this worktree's repo — the one
  whose key starts the worktree's folder name (`<key>-<slug>`, as `new-session` names it), else the
  first such space in `spaces.toml`. Spaces without `worktrees = true` never count, so one on the
  same repo can't hide another space's `before_end`.
- **It fails closed**, because `before_end` replaces a check that used to be hard-coded:
  - **The config can't be read** (`wb-spaces` exits non-zero: no file, an invalid file, or a broken
    `python3`): `end-session` refuses with the reason, unless `--force` is given.
  - **No space matches** (for example the space's root folder moved, so `wb-spaces` skipped it): it
    refuses, because a lookup that misses would otherwise skip that space's gate. `--no-space` (or
    `--force`) goes ahead, printing `end-session: no space in spaces.toml claims <repo>; no
    before_end check ran.` on stderr.
- **`--base`** defaults to the repo's default branch, found exactly as `new-session` finds it, so a
  `master` repo's branches are recognised as merged.
- **Squash merges** never put the branch's commits on the base, so ancestry alone calls them
  unmerged forever. A `before_end` that checks a marker for the worktree's SHA then refuses
  forever, and GitHub may have deleted the remote branch, which fails the push check. So, with
  an `origin` and commits beyond the base, it asks `gh` (`lib/wb_merged.py`, shared with
  `wb-tidy`, as the space's `gh_account` through a token for the call, bounded by
  `WB_GH_TIMEOUT`). If there's a merged pull request from the branch into `<base>` whose head
  is exactly the worktree's HEAD, the work is on the base: the push check and `before_end` are
  skipped as for "nothing at risk", and the branch is deleted with the note `squash-merged into
  <base> by PR #N`. Any commit beyond that PR's head, or `gh` failing, leaves the checks as
  before.
- **No `origin`**: no fetch and no unpushed check, and it says so in one line. "Nothing at risk"
  means every commit is on local `<base>`. An unmerged branch is kept, so no work is lost.
- **Its bead** is the one `new-session` step 7 linked to this worktree (its `wb_worktree` metadata,
  else its claim note), closed or not, found with `wb-backlog claimed`. It is passed to `before_end` as `WB_BEAD`, and after
  removal a note is appended to it: merged into `<base>` at `<sha>` and deleted, kept unmerged, or
  forced. The bead is never closed: merged isn't the same as done. No bead found is a line of
  output, not a refusal.
- **Stashes** made on the branch outlive the worktree (`refs/stash` belongs to the repo), so a
  line says how many are kept.
- **`before_end`** replaces the hard-coded predeploy gate (below).
- **`--if-merged`** (wb-kvx.22) is what the launcher runs when Claude exits in a worktree session.
  Plain `end-session` removes a clean, pushed, unmerged worktree (keeping only the branch), which at
  exit would take the folder and conversation of a session whose pull request is waiting on the
  owner's yes. So `--if-merged` removes it only when the branch is merged (nothing beyond the base,
  or the squash-merged pull request above) **and** the bead claimed in it is closed: a fresh
  worktree with no commits also reads as merged, and only the closed bead says the work is done.
  Uncommitted changes, an unmerged branch, no bead, or an open bead each keep everything and exit 1
  with one line, `end-session: kept <folder>: <why>`. The local checks (uncommitted, the bead) come
  before any fetch or `gh` call, since most exits are mid-work. It prints no progress lines (only the verdict
  and a stash note), and can't be combined with `--force`.
- **A live session keeps it** (wb-0im). Without `--force`, `end-session` refuses while a Claude
  session is open in the worktree (`lib/wb_live.py sessions-in`, the same test `wb-tidy` uses: `ps` and
  Claude's `sessions/<pid>.json`), saying the launcher removes it when that session ends. Removing
  the folder under a running session (Claude running `end-session` on its own worktree, or a second
  tab on the same worktree exiting) left that tab, and every tab Terminal opened from it, in a
  deleted folder, where each bash helper printed `getcwd` errors. When it can't tell (`ps` fails, or a
  live `claude` has no pid file in a known config dir) it refuses too, and `--force` overrides. The
  launcher, for its part, moves to `~` when it starts in a folder that no longer exists.

## Configuration

Three new optional fields (a fourth, `after_end`, and a fifth, `claim_check`, since) on a `[[space]]`, used only with `worktrees = true`. A personal repo
leaves all three out.

| Field | When | On failure |
|---|---|---|
| `gh_account` | before `git fetch`: if `gh auth status --active` shows another account, `gh auth switch --user <it>` | a warning (gh missing or the switch failed); the fetch is still tried, as today |
| `on_create` | `new-session` step 6, in the new worktree's project folder | `new-session` stops with exit 1 and the hook's output. The worktree stays; the message gives `end-session --force <path>` to remove it. The bead is not claimed. |
| `before_end` | `end-session`, only when something is at risk and `--force` wasn't given, in the worktree's project folder | `end-session` refuses with exit 1, shows the hook's output, keeps the worktree |
| `claim_check` | `new-session`, bead shape only, after the fetch and before anything is made (step 3b), in the main checkout's project folder (`WB_SOURCE`), with `WB_SPACE`, `WB_WORKTREE` (the path it will have), `WB_SOURCE`, `WB_BRANCH`, `WB_BEAD`. Bounded at 120 s (`WB_CLAIM_CHECK_TIMEOUT`). Added by wb-03x | fail-closed: any exit but 0 (a can't-tell included) refuses the bead with exit 1 and nothing made; `--force` skips it |
| `after_end` | `end-session`, right after `git worktree remove`, on every path (`--force` and nothing-at-risk included), in the main checkout's project folder (`WB_SOURCE`), since the worktree is gone. For cleanup that lives outside the folder, such as local databases keyed on the worktree's path. Added by wb-9bo | fail-open: a warning, and `end-session` still exits 0. A hook still running after 60 s (`WB_AFTER_END_TIMEOUT`) is killed, with the same warning |

Hooks are strings run with `sh -c`, so `~/…` and `$VAR` work. They come from the user's own
private config and are trusted like `~/.zshrc`. **A hook is one line:** `wb-spaces` rejects a hook
containing a newline (exit 4), because its TSV output would turn the newline into a space and
quietly run a different command. Anything longer goes in a script the hook names. Variables set for
every hook:

| Variable | Value |
|---|---|
| `WB_SPACE` | the space key |
| `WB_WORKTREE` | the worktree's top folder |
| `WB_PROJECT` | the project folder inside the worktree. In `end-session` both this and `WB_WORKTREE` are physical paths (`pwd -P`), worked out before removal, so `after_end` gets them though the folders are gone |
| `WB_SOURCE` | the project folder in the main checkout (where untracked files such as `.env.local` live) |
| `WB_BRANCH` | the branch |
| `WB_BEAD` | the bead id; empty for exploratory sessions. In `before_end`, the bead linked to the worktree (step 7), or empty if none is |
| `WB_SHA` | `before_end` only: the worktree's `HEAD` |

Other config changes:
- **`session_cmd` becomes optional.** Default: workbench's own `new-session` by absolute path
  (`$WORKBENCH_HOME/bin/new-session`), not a `PATH` lookup, so a stale `new-session` earlier on
  `PATH` can't be picked up instead. The launcher's tests
  keep using it to plug in a fake. The launcher now passes `--space <key>` with a bead id, so any
  `session_cmd` must accept it.
- **Space keys.** Each worktree space needs a unique key. A `root` space must set `space_key`. In a
  `glob` space each folder's key is its folder name, unless the space sets `space_key` (then all its
  folders would share one key, which is an error). Duplicate keys are a config error (exit 4).
- `wb-spaces` prints three more columns at the end of each row: `gh_account`, `on_create`,
  `before_end` (`-` when unset). Existing columns keep their positions. `after_end` (wb-9bo) is a 14th
  column after them, and `claim_check` (wb-03x) a 15th.

### This machine's Acme space, after cutover

The private hook `~/.config/workbench/hooks/acme-setup` holds today's `setup_acme`: symlink
`$WB_SOURCE/.env.local` into `$WB_PROJECT`, then `npm install --no-audit --no-fund --silent` there
(a real `node_modules`, because Turbopack rejects a symlinked one). The space gains:

```toml
gh_account = "<the GitHub account that can see the repo>"
on_create  = "~/.config/workbench/hooks/acme-setup"
before_end = 'test -f ~/.local/state/acme-predeploy/$WB_SHA || { echo "predeploy has not passed for $WB_SHA; run: acme-predeploy"; exit 1; }'
```

`acme-predeploy` itself stays in `~/scripts`; only the check of its marker moves into config.

## Failure behaviour

| Situation | Result |
|---|---|
| unknown space key or bead in no store | one error line listing the space keys; exit 2; nothing created |
| `root` not in a git repo | error; exit 2; nothing created |
| worktree path exists / branch checked out elsewhere | error; exit 1; nothing created |
| `git fetch` fails | error; exit 1; nothing created |
| bd in the worktree uses another store, or can't say which | exit 1; worktree kept; message names `end-session --force <path>`; `on_create` not run; bead not claimed |
| `on_create` fails | exit 1; worktree kept; message names `end-session --force <path>`; bead not claimed |
| claim fails | exit 1; worktree kept; message names `end-session --force <path>` |
| bead held elsewhere (in progress in another live worktree, named by an open pull request, refused by `claim_check`), or open pull requests can't be listed | exit 1 before anything is made; message names the holder and `new-session <id> --force` |
| Ctrl-C during `new-session` from the launcher | the launcher's existing message (half-made worktree, `git worktree list`) |
| `before_end` fails | `end-session` refuses; worktree kept |
| `end-session` can't read the config | refuses with the reason; `--force` overrides |
| `end-session` while a Claude session is open in the worktree, or can't tell | refuses; worktree kept; `--force` overrides |
| `end-session` on a worktree no space claims | refuses; `--no-space` (or `--force`) goes ahead and says on stderr that no `before_end` ran |
| `end-session` finds no bead, or can't write its note | a line saying so; the session still ends |

## Testing

Plain bash under `tests/`, like the rest, with the same `lib.sh`. Throwaway repos with a bare
`origin`, `WB_WORKTREES_DIR` and `WORKBENCH_CONFIG` pointing into the test's temp folder, and fakes
for `bd` and `gh`. Nothing touches `~/.worktrees` or the real config.

- `test_end_session.sh`: the ten cases of today's `~/scripts/test-end-session.sh` (the acme predeploy
  cases become a `before_end` hook), plus: no-`origin` repo, `before_end` sees the right `WB_*`
  values, a worktree no space claims (refused; allowed with `--no-space`), the bead found from its claim note and noted on removal, stashes mentioned, an unreadable config (refused,
  and allowed with `--force`), a `master` repo (base found, merged branch deleted).
- `test_new_session.sh`: bead shape (branch from title, bug → `fix/`), space + topic, space with no
  topic, `--space`, finding the space from the stores, unknown id, a repo with no `origin`, a project
  folder below the repo top, the beads redirect, `on_create` variables and failure, the gh switch
  (and gh missing), `--append-notes` claim, `--no-launch` last line, `safe`/`--safe`, the nested
  guard.
- `test_wb_spaces.sh`: the new columns, optional `session_cmd` (default is the absolute workbench
  path), glob keys from folder names, duplicate keys rejected, a hook with a newline rejected.
- The launcher's existing tests keep passing, with the fake `new-session` accepting `--space`.

## Cutover: one sitting, straight after the merge (with the user's OK at that point)

**Why one sitting:** the Acme space today sets `session_cmd = "new-session"`, which reaches
`~/scripts/new-session` through `~/.local/bin`. That old script rejects unknown flags, so once the
merged launcher passes `--space`, every Acme bead picked in the launcher fails until these steps are
done. Run them together, right after merging, before opening a new Terminal window:

1. In the Acme space: **delete `session_cmd`** (otherwise the explicit name still wins over the new
   default), and add `gh_account`, `on_create` and `before_end`. Write
   `~/.config/workbench/hooks/acme-setup`.
2. `~/.local/bin/new-session` and `end-session` are links to `~/scripts`; `install.sh` skips files it
   didn't create. Remove those two links, then rerun `./install.sh`.
3. Check: `new-session --help` and `end-session --help` come from workbench, and a launcher pick of
   an Acme bead reaches `npm install`.

Afterwards:
- Existing worktrees in `~/.worktrees` keep working: the new `end-session` finds their space by
  repo.
- `~/scripts/new-session`, `end-session` and `test-end-session.sh` stay until the user deletes them.

## Acceptance

1. An Acme bead started from the launcher behaves as today: worktree, `.env.local` link,
   `npm install`, claim note, Claude on the Acme account.
2. `end-session` on an Acme worktree with unmerged work still refuses until predeploy has passed.
3. A personal repo with `worktrees = true` and no hooks gets a worktree session from the launcher,
   and `end-session` removes it.
4. `scripts/check-leaks.sh` finds no new private names in code or tests.

## Scope

**In:** the above.

**Out:** the second laptop and its accounts (Project 3); moving `acme-predeploy` into workbench;
hooks inside repos; any new way of starting sessions beyond the launcher and the two command forms.

## Considered, not adopted: bd worktree and Claude Code's worktree hooks (2026-10-25)

Worktree plumbing is now offered by bd and by Claude Code itself, so we tested whether either could
replace the hand-written parts of `new-session` and `end-session` (wb-s3f.6). Neither does yet.
Tested against bd 1.1.0 and the 1.3.2 release binary, and Claude Code 2.1.310.

**`bd worktree create` / `remove`.** It does share the bead store when the store sits at the repo's
top, which is the hand-written redirect's job. But:
- When the space's store is in a subfolder of the repo (a project folder inside a larger repo,
  which `new-session` supports), bd in the new worktree resolves to the worktree's own copy of the
  tracked `.beads` files: an empty store that sees none of the beads. Still so in 1.3.2. The redirect
  stays. (`bd worktree` writes its redirect at the repo top, which a subfolder store never reads.
  `new-session`'s redirect sits beside the subfolder store, and bd 1.1.0 follows it: rechecked
  2026-12-03, reads and writes both reaching the main store. Step 5's `bd where` check guards that.)
- `create` takes no base: it branches from the current `HEAD`, not from `origin/<default>` after a
  fetch, and has no form for reusing a branch an earlier `end-session` kept.
- A worktree inside the repo adds its path to the tracked `.gitignore`, which dirties the main
  checkout. (`new-session` puts worktrees outside the repo, so this only matters if we moved them.)
- The global `-C` is ignored by `worktree create` (gastownhall/beads#6948; still so in 1.3.2).
- `remove` adds nothing `end-session` lacks, and refuses a branch with no upstream, which is every
  branch in a space with no remote (1.3.2 offers `--merged-into <ref>` instead).

**Claude Code's `WorktreeCreate` / `WorktreeRemove` hooks**, held in each space's
`CLAUDE_CONFIG_DIR` settings, with the launcher running `claude --worktree <bead-id>`. A live run
showed that creation works. A hook passed with `--settings` fires for `--worktree`, gets the bead id
as `name` and the launcher's `WB_*` variables, and the session runs in the path the hook prints,
outside the repo. That run was nested in another Claude session; dotted bead ids were not tried.
Three costs stop it:
- The hook replaces worktree creation everywhere Claude makes one: subagents with
  `isolation: worktree`, workflows, background sessions, `EnterWorktree`. It would have to tell
  those apart from a bead session and create them too.
- Claude never runs `WorktreeRemove` for a hook-made subagent or workflow worktree, and its cleanup
  sweep skips worktrees it didn't make with git, so those would pile up for us to sweep.
- On exit, Claude checks a hook-made worktree only for changed or untracked files. `WorktreeRemove`
  (here, `end-session`) becomes the only guard on committed-but-unpushed work. It can refuse, but
  the reason goes to Claude's debug log, not to the person at the terminal.

What we would gain is Claude's own worktree flow and Agent view for workbench sessions. That is not
worth giving up a visible, fail-closed close-out.

**Reopen when** bd resolves a subfolder store from a worktree and `create` takes a base ref, or
Claude Code gets a post-create hook that adds to its git worktree instead of replacing it.
