# Grooming That Challenges: Implementation Plan

**Goal:** the judge tests the goals against evidence and says what to stop; the review opens with it.

**Architecture:** a new optional `challenge` object in `decisions.json`. `lib/wb_groom.py` checks it and
turns its stop items into ordinary numbered proposals; the prompts do the judging and the talking.

**Spec:** `docs/specs/2026-12-23-grooming-that-challenges-design.md`. **Run inline**, one session.

## Global constraints

- A bad or missing `challenge` is reported in the summary and never blocks the rest of a run.
- Every challenge is a proposal; nothing from it is applied unattended, and a bead under stop is not
  iceboxed unattended in the same run.
- At most five stop items. Goals are never edited by grooming.
- Existing proposal numbers do not move: stop proposals come last.
- Made-up names only (Acme); failing test first; bash 3.2, python 3.11+.

## The shape

    "challenge": {
      "hurts": {"what": "", "figure": "", "source": ""},
      "number_needed": "",
      "goals": [{"goal": "", "verdict": "holds|doubtful|contradicted|no number", "evidence": ""}],
      "stop": [{"id": "", "do": "icebox|priority|close|recheck", "to": "", "why": "", "source": ""}],
      "better": {"what": "", "test": ""}}

## Task 1: the policy (`lib/wb_groom.py`, `bin/wb-groom`, `tests/test_wb_groom.sh`)

- [ ] `challenge_stops(decisions, beads) -> (stops, problems)`: the valid stop items and what was wrong.
      Valid: a live bead in a wave, claimed, or P0/P1; a known `do`; `to` 0-4 for priority; a `why`
      and a `source`. Problems also cover `hurts` without a source, a figure of "unknown", and an
      unknown verdict.
- [ ] `plan_ops`: an unattended icebox of a stop bead becomes a proposal, reason `challenged`; then
      icebox, priority and close stops are proposed with reason `challenge`, skipping one already
      proposed. A claimed bead or a `recheck` makes no proposal: the review talks it through.
- [ ] `wb-groom run`: no `challenge` at all is said in the summary. `evidence.md` joins `PLAN_FILES`.

## Task 2: the prompts and the plan file (`prompts/*.txt`, `lib/plan-templates/evidence.md`)

- [ ] `groom.txt`: reads `evidence.md`, how to challenge, the shape above, the block first in the summary.
- [ ] `review.txt`: asks what the owner has heard before showing the judge's answer, writes it down, opens
      with the block, records what was turned down. Works when the plan has no `evidence.md` yet.
- [ ] `strategy.txt`: reads `evidence.md` when preparing.

## Task 3: docs, changes fragment, full suite, leak check, pull request

## Review focus (each has a test in Task 1)

1. A stop item for a bead closed or unknown: dropped and said, the rest kept.
2. The same bead in `changes` and in `stop`: one proposal, not two.
3. `challenge` of the wrong type: reported, sprint still applied.
4. A sixth stop item: dropped, said.
5. A partial run or stale plan: stops are proposals as ever.
