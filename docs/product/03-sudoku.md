# Product notes 03: Sudoku with five difficulties and hints that explain

## Problem
Most sudoku apps sort their puzzles by how many numbers they start with, or by how long a
solver takes. Neither is the thing a player feels. A grid with few clues can still fall to
simple moves; a grid with many clues can need a technique you have never heard of. "Hard"
should mean harder *reasoning*, not fewer numbers.

On an e-reader there is a second problem: every tap costs a full-screen refresh, so a drafting
flow that makes you switch in and out of a "pencil mode" wastes a tap and a flash each time.

## Who it's for
People who read on a Kobo and want a quiet puzzle on the same device — from a gentle warm-up
to a puzzle that needs real technique — without a phone and without an account.

## Decisions
| Problem | Decision |
|---|---|
| "Hard" meaning "fewer clues" | Difficulty is **graded by the hardest technique a puzzle needs**, found by solving it the way a person would |
| Three tiers aren't enough range | **Five tiers** — gentle, easy, medium, hard, expert — each a genuine step up, not a relabel |
| Two "singles-only" tiers would feel the same | gentle and easy both need only singles, but **gentle is roomy and easy is lean** (≈50 vs ≈38 clues) |
| Separating hard from expert | Both need the level-3 moves (hidden pairs, naked triples, X-wing, Y-wing); **expert leans on them (3+ such steps), hard uses them sparingly** |
| A puzzle that needs a guess | The generator **refuses any clue removal that would need a technique above the tier**, and a solver double-checks the solution is unique — so every puzzle is solvable by logic alone |
| A "pencil mode" button costs a tap and a flash | **No mode**: tap a cell, tap numbers. One number is the answer (big); two or more are pencil marks (small, placed 1–9 in the cell). The count decides |
| Getting stuck with no way forward | **Hints explain the next step in words** ("5 fits nowhere else in the centre box"), one part per tap, and point at a wrong answer before its logic misleads you |
| Typing on e-ink | Page buttons jump to the next empty cell; the number pad sits under the grid |

## Measures
- **Logic tests** (`tests/test_sudoku.lua`): the solver matches known solutions, including
  Inkala's "world's hardest" puzzle. For each of the five tiers, ten generated puzzles are
  checked to have exactly one solution, to grade to their tier and nothing harder, to *need*
  their top technique (one level down cannot finish them), to have every grader step agree
  with the real solution, and to be solvable by hints alone.
- **On-device suite** (`scripts/screenshots.sh sudoku`): a full play-through in real KOReader
  — answers and pencil marks from the pad, a multi-part hint, check, undo, page buttons,
  resume after closing, finishing a grid — plus the two ends of the range, a roomy gentle
  puzzle and a lean expert one.
- Generation times: gentle/easy about 1 ms, medium ≈60 ms, hard ≈130 ms, expert ≈750 ms on a
  laptop (a few seconds on the Kobo, shown behind a "making an expert puzzle…" status).

## What the grading taught
Hard and expert puzzles end up with almost the same number of clues (~28). The difference a
player feels isn't density at all — it's *how many times* they have to reach for an advanced
technique. Grading by the moves a puzzle demands, rather than by what it looks like, is what
makes the five tiers line up with effort instead of appearance.

## Not yet
- Speed of expert generation on the 1 GHz chip, measured on the device.
- A per-tier best-time record and a daily puzzle.
