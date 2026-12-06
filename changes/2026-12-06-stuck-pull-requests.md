- `wb-ship` says when a pull request conflicts with main instead of waiting on checks that will
  never run: before pushing it names the files and the fix (merge `origin/main` in, never
  rebase), exit 12. After CI it also says when auto-merge is off or GitHub has the pull request
  blocked.

- Workbench's own repo keeps its pull requests merging: every 15 minutes and on each push to main,
  a sweep turns auto-merge on for any open pull request that lacks it, and labels one that
  conflicts with main `conflicts-with-main`, with a comment saying how to fix it. The label comes
  off once it merges cleanly.
