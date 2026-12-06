- A new session won't start on a bead someone is already building. `new-session` (and the
  launcher) now refuses, before making anything, a bead that is in progress in another worktree
  that still exists, or one an open pull request names (on GitHub), which is how a cloud run
  claims a bead. A space can add its own check with `claim_check` in `spaces.toml`. `--force`
  starts anyway. A claim that fails now stops the session too, instead of only warning.
