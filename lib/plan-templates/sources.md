# Sources (Acme: an example; replace with your own)

What else grooming should read besides the beads and this space's protocol file. A source it
cannot read is reported in the summary, not skipped silently.

- docs/ROADMAP.md in the repo
- ~/Documents/acme/ops-notes.md

A script in the repo can be a source too: a line `run: scripts/overview.sh` (on its own, or as a
list item) is run first, as you, with a bare bd read-only, and the judge reads its output. Name
only a script you trust; it must print something and exit 0.
