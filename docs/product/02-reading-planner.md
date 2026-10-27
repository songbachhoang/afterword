# Product notes 02: Reading planner with a Dropbox inbox

## Problem
"I always have many things to read." The device agreed: 2,335 items in the library, 2,248
never opened, 28 books "in progress" at once (most under 10%, some untouched for months),
and no tool that answers "what should I read tonight, and will I finish it?".

Getting books onto a Libra 2 is its own chore: Kobo's Dropbox and Google Drive features are
gated to certain models, and the Libra 2 isn't one of them.

## Who it's for
Readers with more books than evenings, who read on a Kobo and keep books in Dropbox.

## Decisions
| Problem | Decision |
|---|---|
| Too many books "in progress" | A **Now** shelf that holds at most 3; the limit is the feature |
| Percentages don't plan anything | **Time left at your own pace**, from KOReader's page timings (72 s/page, not a guess) |
| Goals without a plan | **Finish by** a date → minutes a day; tonight's total shown first |
| Typing dates on e-ink | Four presets (this week, 2 weeks, end of month, next month) instead of a date picker |
| No notifications on e-ink | Tonight's plan is the first line of the planner; tap it to start reading |
| Dropbox missing on the Libra 2 | A Dropbox inbox inside KOReader, not a firmware patch (patches break the safety rules and vanish on updates) |
| Security of a token on the device | PKCE (no app secret), app-folder access only, read-only scopes, revocable |
| Kobo clock resets to 2012 when the battery dies | The planner says the clock looks wrong instead of computing nonsense dates |

## Measures
- 33 rules checks (shelves, time maths, presets, file-name titles) and 13 end-to-end checks
  in real KOReader against a fake Dropbox that verifies PKCE, tokens and headers.
- Edge cases covered: expired access token mid-sync, paged folder listings, Vietnamese file
  names, non-book files, partial downloads, re-syncs, and data resets (no duplicate downloads).

## Not yet
- Tested against the real Dropbox only after the Dropbox app exists (see dropbox-setup.md).
- Speed on the Kobo itself (scanning about 140 books on a 1 GHz chip).
- Reading positions from Kobo's own reader (roadmap 16), a Sunday review, a sleep-screen card.
