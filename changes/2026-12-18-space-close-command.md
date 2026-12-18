- A space can name its own close command (`close_cmd` in spaces.toml, with `{id}` and `{pr}`):
  when a pull request merges, `wb-ship` prints that command, filled in and with the folder to run
  it from, instead of `bd close`, and the session hook counts it as the bead's close.
