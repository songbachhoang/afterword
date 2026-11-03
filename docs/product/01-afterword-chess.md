# Product notes 01: Afterword chess

## Problem
E-readers spend most of their life asleep in a bag. A good offline game gives a reason to
pick one up between chapters, but e-ink punishes the usual design: every screen update is
a visible refresh, there are 16 shades of gray, and the processor is a 1 GHz chip from 2021.

## Who it's for
Readers who already carry a Kobo and like a short, thoughtful game: a real opponent, no
account, no ads, no network.

## Constraints that drove decisions
| Constraint | Decision |
|---|---|
| Each refresh is visible and costs battery | Refresh only the rectangle that changed; full refresh every 10 moves to clear ghosting |
| No animation, no live timers | Static "thinking…" line; no clocks on screen |
| Slow CPU, single thread | Search in 120 ms slices inside a coroutine, so taps are never blocked |
| Touch targets on a 300 PPI screen | Squares ~12 mm, chips and buttons at least 9 mm tall |
| Grayscale only | White pieces are white-filled outlines, so they read on gray squares |
| One-handed reading posture | Page buttons browse moves and undo |

## Interface
Borrowed from the television fuzzy finder: a `>` prompt, a results list with a cursor and a
count (`3 / 9`), and a preview that shows only the highlighted item. Typing `nf3` or `o-o`
plays the move if it matches exactly one.

## Measures
- Engine strength about 2,200–2,400 Elo (40-game estimates against strength-limited Stockfish).
- Hard level: 3 s target, 3–4 s in practice on a Libra 2. Medium answers almost at once.
- Correctness: 26/26 perft counts exact, 16.5 million positions.

## What I learned
- The biggest speed-up was a two-line LuaJIT setting (2.3×), not an algorithm.
- Adding evaluation terms made the engine weaker: more knowledge, fewer positions searched.
- The hardest part of installing was copying files: Finder silently skipped 8 of 1,050.

## Next
- Measure battery use per game on the device.
- An easier "easy" level that makes human-like mistakes instead of just searching shallow.
- Puzzles and game review (roadmap 6 and 7).
