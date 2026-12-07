- Opening a bead carries on in an open pull request's worktree only when that pull request is the
  bead's (its id in the title, or after `Closes`/`Fixes`/`Resolves`) and no other bead is in
  progress there; a pull request that only mentions the bead ("blocked by") refuses as it used to.
  A failure while carrying on there no longer suggests `end-session --force` on a worktree full of
  work, opening the bead again after a resume resumes again, and the checkout hint is right for a
  branch in the main checkout and for a pull request from a fork.
