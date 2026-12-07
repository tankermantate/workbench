- A bead in a worktree space now closes after its pull request merges, not before, so work that
  never merged no longer looks shipped. The session's opening prompt and the close-out steps say
  so; `wb-ship` ends a merged report with the `bd close` to run, says to leave the bead in progress
  while the pull request is open, and warns when the bead is already closed. `wb-tidy` flags a
  worktree whose bead is closed while its branch isn't merged (`bd reopen` it) and one whose branch
  merged while its bead is still open (close it).
