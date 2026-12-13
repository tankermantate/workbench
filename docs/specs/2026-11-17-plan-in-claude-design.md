# Plan in Claude: the Desktop connection (wb-mcp)

Vision gap 1 (`docs/vision.md`): plan against your real tasks in a Claude chat, not only from the
terminal. The first version is the Claude Desktop app.

## What was checked first (2026-11-17)

- `beads-mcp` 1.3.4 works with bd 1.1.0 and routes each call by `workspace_root`. But it takes any
  path and exposes close, reopen and admin repair, with no allowlist or rule hook, so it can't keep
  Claude inside workbench's rules or inside one persona. **Workbench doesn't use it.**
- Claude Desktop keeps one MCP config per Mac user (`claude_desktop_config.json` in
  `~/Library/Application Support/Claude/`), not one per signed-in account. Its `config.json` records
  the account it is signed in as (`lastKnownAccountUuid`).
- Claude Code records the account a config is signed in to in `<CLAUDE_CONFIG_DIR>/.claude.json`
  (`oauthAccount.accountUuid`), or `~/.claude.json` without one. That is how a space's
  `claude_config` names its persona.
- bd resolves a parent from another store as "not found", but `bd dep add` accepts any id, including
  one from another store. So workbench checks every id itself.

## Design

`bin/wb-mcp`, stdlib python, one file:

- `wb-mcp serve`: an MCP server on stdio (newline-delimited JSON-RPC). It answers `initialize`
  (echoing the client's protocol version, offering tools), `ping`, `tools/list` and `tools/call`;
  it sends no reply to notifications and returns -32601 for other methods. A refusal is a tool result
  with `isError`, so Claude can read why.
- `wb-mcp connect`: adds a `workbench` entry to Desktop's `mcpServers`, keeping everything else in
  that file. It keeps a backup (`.wb-backup`), writes atomically, refuses while Desktop is running
  (Desktop writes the file back from memory), and does nothing when the entry is already there. The
  entry names an absolute python 3.11+ and puts bd's folder on `PATH`, because Desktop starts servers
  with a bare `PATH`, where `python3` is macOS's 3.9 and bd isn't found. `WORKBENCH_CONFIG` and
  `WB_PLANS_DIR` are carried over when set.
- `wb-mcp check`: whether it's connected, the persona, and which spaces it would see.
- `wb-mcp disconnect`: removes the entry.

### One persona

On every tool call (Desktop can switch account while running), the server reads Desktop's account
and keeps the spaces whose `claude_config` account matches and that have a bead store (`beads` not
`false`, and a `.beads` store in the space's root or a folder above it, up to its git repo's top,
the way bd itself finds one; bd then runs in that folder). If Desktop's account can't be read, or no space matches, every tool
refuses and says how to fix it. A space is named by its label, never by a path.

`create_space` is the one exception: it needs Desktop's account but not a visible space, since a
persona must be able to make its first one (checked 2026-12-04: the signed-in persona's only space
had no bead store yet, so every other tool refused).

### Tools

| Tool | Does |
|---|---|
| `list_spaces` | the persona's spaces: plan state, protected labels, and `protected.md` itself, so Claude can apply its judgement part |
| `list_beads` | a space's open beads (`include_closed` for all), or an epic's children (`parent`) |
| `show_bead` | one bead in full |
| `create_bead` | title, description, acceptance, design, type, priority, labels, parent |
| `update_bead` | the same fields, plus appended notes |
| `add_dependency` | one bead waits on another in the same space |
| `create_space` | a new project (`kind` idea or tool, `name`, `area` for an idea), made by `wb-new-space --json` (wb-kvx.24.2) |
| `pick_up_idea` | an idea's epic (from the epic or any bead in it): why, decisions, open questions and notes, everything under it (subtasks too) with closed ones' close reasons (wb-kvx.24.3, .6) |
| `write_back_idea` | records what changed in that epic: `decisions` added to design and `open_questions` appended to notes, each dated; `why` rewrites the description |

### The rules it keeps

- Nothing closes, claims, defers or reopens a bead, and there's no status field at all. Those happen
  in the terminal, where the session that did the work closes it. A closed bead can't be edited.
- `wave:1`, `wave:2`, `icebox` and `attention` belong to grooming and the review: Claude can't add or
  remove them.
- **Protected work**: a bead is protected if it has a label from the plan's `protected.md`, or if the
  space's plan is missing or stale (grooming's own `plan_state`, so the two can't drift). On a
  protected bead, priority can only go up and protected labels can't come off. The judgement half of
  `protected.md` is up to Claude, which gets the text and is told to apply it.
- Every id (the bead, a parent, a dependency) must be this space's own bead, checked by `bd show` in
  the space's root, with the returned id matching exactly.

### Making a space from a chat (wb-kvx.24.2)

The first tool that makes folders and edits `spaces.toml`, so it has rules of its own. It runs
`wb-new-space --json` (the launcher's `+ new space` core, spec `2026-11-21-new-space-design.md`),
so every name check and the fail-closed config write are the terminal's own.

- **Where folders go.** The chat gives a name, never a path: the folder is `~/dev/<name>`, or
  `<area>/<name>` for an idea in an area. The name rules are `wb-new-space`'s (no `/`, no leading
  `.`, no taken label, no existing folder). Any argument besides `kind`, `name` and `area` is
  refused.
- **Which persona.** The new space is on Desktop's account, so the chat that made it can see it.
  Its `claude_config` is the one config `spaces.toml` already names (or the default
  `~/.claude.json`) signed in as that account; workbench never goes looking for config folders
  elsewhere. An idea can only go in an area whose `claude_config` is on that account (a folder takes
  its area's account); with one such area it goes there, as in the launcher.
- **Refuse when unsure.** Desktop's account unknown; no config on that account (the space would
  land on another persona, invisible to the chat); two or more configs on it (which one?); an area
  of another account; several areas and none named; a name or kind `wb-new-space` refuses. Each
  says how to go on, usually `wb-new-space` in the terminal, which asks.
- **Read back.** After making it, the space must be among the persona's visible spaces, or the call
  fails, naming the folder. A failed run's leftovers (its folder and the steps done, a timeout
  included) are reported, never removed, and no removal command goes to the chat: removing files is
  the user's call, in the terminal. Paths in its replies show the home folder as `~`.
- The tool's description tells Claude to agree the name and kind with the user first, and its
  result says what's next: the project's epic, filed with `create_bead`, then building from the
  launcher.

### Carrying an idea between a chat and Claude Code (wb-kvx.24.3)

An idea's thinking lives in its epic bead, which both sides already share: description = why,
design = decisions, notes = dated open questions (notes also hold other dated lines: claim notes,
grooming's). A repo doc wouldn't do: the chat can't read files.

- **Chat picks up.** `pick_up_idea` takes the epic or any bead in it and walks up to the nearest
  epic, each step this space's own bead (no epic: refused, saying how to file one). It returns the
  three fields whole, and everything under the epic (children, their subtasks, each with its
  parent), closed ones with their close reasons: what Claude Code sessions shipped, in their words.
  `bd list --parent` gives direct children only, so it is one `bd list --all` of the store, walked
  down from the epic (wb-kvx.24.6).
- **Chat writes back.** `write_back_idea` adds decisions to the design as dated lines (`- <day>:
  …`), keeping what is there: bd has no append for design, and a chat must not replace decisions a
  session recorded. The epic is read one bd call before the update; a Claude Code edit landing in
  between would be lost (bd has no compare-and-set), accepted. Claude Code's own write-back is
  told to read the design just before rewriting it, not at session start. Open questions are appended to notes (`<day>: …`). `why` replaces the
  description, only when the user agreed one. A closed epic is refused; nothing else changes.
- **Claude Code picks up and writes back** in `wb-session-hook` (spec
  `2026-10-21-session-bead-design.md`): session start gives Claude the bead's epic, and close-out
  asks for the write-back first.
- The server's instructions tell Claude to pick up before shaping an idea and write back before
  the conversation ends. No hook can make either side write when it stops: a chat has no end event,
  and a Claude Code session can exit without closing its bead. So both are told up front, and Code
  again at close-out.

## Not in this version

- The other Claude surfaces (claude.ai on the web, mobile). They can't reach a local stdio server,
  and putting tasks on a hosted server breaks "your data stays with you". A published roadmap
  artifact (wb-kvx.2) is the planned next step.
- A view across personas.
- Taking over an existing folder from a chat (stays `wb-setup`'s job), or publishing a space to
  GitHub (wb-kvx.24.4).
- Choosing the persona by hand. It always follows Desktop's sign-in, so a space whose
  `claude_config` was never logged in is invisible until it is.
