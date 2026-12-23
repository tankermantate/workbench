# Grooming that challenges the plan

Bead: wb-kvx.39. Status: approved by the owner 2026-12-23. Changes the
[planning rituals](2026-10-23-planning-rituals-design.md).

## Why

Grooming takes the goals as given and sorts beads under them. It never says that a goal is wrong,
that the numbers point somewhere else, or that work under way should stop. The owner wants a review
that is ruthless about the most important problem, looks for better ways, and stops spending time
and tokens on assumptions that no longer hold.

A space can already hand the judge live numbers (a `run:` line in `sources.md`). Nothing yet tells
the judge what to do with them.

## What the owner sees

The review opens with this, before any bead:

    WHAT HURTS MOST   Late orders: 14% on time over 8 weeks, 55 past due (scoreboard)
    YOUR GOALS        1 Orders ship on time      holds      14%, and it is the worst number
                      2 Invoices match the books no number  nothing measures it
                      3 Self-serve sign-up       doubtful   no sign-up asked for help in 60 days
    STOP OR SHRINK    acme-31 Redesign the sign-up page (NOW): serves goal 3, which looks solved
    A BETTER WAY      Half the late orders wait on one supplier. Ask for weekly dates before
                      building the planner. Cheapest test: one phone call.

Then the review goes on as it does today: due soon, the sprint, proposals, and so on.

## The design

1. **What hurts most.** The judge names one problem, with its figure and where the figure came from.
   "Unknown" is never evidence. With no numbers, it uses what the owner has heard (4), says the
   evidence is thin, and names the one number that would help most.
2. **Each goal is tested.** Holds, doubtful, contradicted, or no number, each with its evidence.
3. **Stop or shrink.** At most five beads in the sprint, claimed, or at P0/P1 that don't serve the
   biggest problem or rest on something no longer true. Each says which, and what to do: icebox,
   lower the priority, close, or re-check a named fact. Obligations with a date and protected work
   are not listed just for being off the main problem.
4. **What the owner has heard.** A new private plan file, `evidence.md`, with two dated lists:
   *Heard* (pain from conversations, team chat, using the product) and *Decided* (challenges the
   owner turned down, and why). The review asks once, before showing the judge's answer, "What have
   you heard or felt since last time?" and writes the reply down. The judge reads the file, and may
   raise a turned-down challenge again only with new evidence.
5. **A better way.** At most one: a cheaper or different route to the biggest problem, with the
   cheapest test of it. None is a fine answer.

**What stays the owner's.** Every challenge is a proposal. Grooming never edits a goal, and the
unattended sprint still follows the goals as written: a challenge changes what is asked, not what is
applied. A bead under *Stop or shrink* is not iceboxed unattended in the same run. In the review, a
goal changes in `goals.md` only on the owner's yes.

## What changes

- `prompts/groom.txt`: the five rules, a `challenge` section in `decisions.json`, and the block at
  the top of `summary.md`.
- `lib/wb_groom.py`: checks `challenge` (known beads, at most five, evidence names a source) and
  turns icebox, priority and close items into ordinary numbered proposals, so `wb-groom apply` works
  on them. A bad or missing `challenge` is reported in the summary and never blocks the rest.
- `prompts/review.txt`: asks what the owner has heard, opens with the block, records decisions.
- `prompts/strategy.txt` and `lib/plan-templates/`: know about `evidence.md`.
- The rituals spec, README and tests.

## Approaches

- **A. Teach the existing judge and review (picked).** One judge run, as now. The review and the
  undo record already exist. The cost: one judge both ranks and challenges, so it may go easy on
  its own ranking.
- **B. A second judge that only challenges.** More independent, but roughly twice the usage, and two
  answers to reconcile. Worth adding if A's challenges turn out soft.
- **C. One monthly review across all spaces.** Answers "which program deserves the time", which A
  does not. It needs trustworthy answers per space first; it stays with wb-kvx.3.

## Not in this

Ranking spaces against each other, new data sources, reading team chat automatically, and showing
the biggest problem on the work screen.

## How we'll know it works

Three reviews in, at least one goal, sprint choice or stopped bead has changed because of a
challenge. If none has, the challenges are too soft: go to B. If the owner turns most of them down,
they are noise: tighten the evidence rule.
