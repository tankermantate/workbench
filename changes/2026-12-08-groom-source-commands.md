- Grooming can read a script's output: a `run: <script>` line in a plan's `sources.md` is run
  before the judge, in the space root, with `bd` read-only, a fixed environment and a timeout,
  and its output goes to the judge. One that fails, times out or prints nothing is named in the
  run's summary. The judge itself still runs only its read-only bd.
