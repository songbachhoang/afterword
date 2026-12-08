# Roadmap: 13 posts, October 29 – November 10, 2026

One post a day on TikTok, Threads and LinkedIn. Each post shows something working on the
real Kobo, with a short product note in `docs/product/`. All ten apps of the first stretch
are built up front, then tested on the device day by day while filming. The repo stays
private until we decide to open it.

## Already built
- [x] **Afterword hub**, **UI kit**, **board kit**, per-app self-tests (`scripts/screenshots.sh <app>`).
- [x] **Afterword chess**: ~2,200 Elo in Lua on a 1 GHz e-reader.
- [x] **Reading planner**: shelves with a 3-book Now limit, time left at your pace, finish-by
      dates as minutes a day, and a nudge when the Kobo wakes.
- [x] **Dropbox inbox**: Dropbox for the Libra 2 (needs the Dropbox app; see docs/dropbox-setup.md).

## The posts
| # | Date | App | Status |
|---|---|---|---|
| 1 | Thu Oct 29 | Chess: a 2,200 Elo engine on an e-reader | built |
| 2 | Fri Oct 30 | Reading planner: deadlines and a wake-up nudge | built |
| 3 | Sat Oct 31 | Dropbox inbox: the feature Kobo left out of the Libra 2 | built; test with real Dropbox |
| 4 | Sun Nov 1 | Sudoku: five difficulties, graded by technique; tap a cell, pick numbers; one = answer, several = pencil marks | built |
| 5 | Mon Nov 2 | Xiangqi (Chinese chess) with a learn mode ("I built the teacher I needed") | built |
| 6 | Tue Nov 3 | Gomoku with tap-to-zoom | built |
| 7 | Wed Nov 4 | Othello | built |
| 8 | Thu Nov 5 | Heads up: Kobo on your forehead, page buttons for correct / pass | built |
| 9 | Fri Nov 6 | Guess the link: clue decks, and new decks written by Claude | built |
| 10 | Sat Nov 7 | Texas Hold'em vs three bot personalities | built |
| 11 | Sun Nov 8 | Family calendar: any iCal feed (Google, iCloud, Outlook), today / tomorrow / 7 / 30 days, works offline | built |
| 12 | Mon Nov 9 | Top 3 today: three slots, tick by tapping, unfinished ones carry over, today's events underneath | built |
| 13 | Tue Nov 10 | Today on the sleep screen: tonight's reading, Top 3 and the calendar, redrawn as the Kobo sleeps; tomorrow after 6 pm | built |

## Launch: from download to first app
- [x] **Double-click installer** (Mac, Windows, Linux) in `Afterword-for-Kobo.zip`: copies, verifies, adds the home-screen shortcut, keeps KOReader out of the Kobo library, ejects. Windows not yet run on a real PC.
- [x] **The store:** your shelf in the launcher; every app with a page, a screenshot and one-tap **get**.
- [x] **Phone setup:** calendar addresses, the Claude key and the Dropbox sign-in pasted on the phone, served by the Kobo on home Wi-Fi.
- [x] **Request an app:** a GitHub issue form, votes by 👍, the five most-wanted on the Kobo.
- [ ] On the real Kobo: the store, phone setup with a real calendar, the sleep screen, Dropbox.
- [ ] Afterword's own Dropbox app, so linking needs no developer console (create it once; `DROPBOX_APP_KEY` in `afterword/config.lua`).
- [x] Go public (v1.1.0, Dec 8).
- [ ] Film the launch post.

## Each day
1. Install on the Kobo: `scripts/install.sh <kobo-ip>` over Wi-Fi (or no address, over USB).
2. Play it on the device; fix what feels wrong.
3. Film (overhead shot, soft side light, front light off), plus crisp screenshots from
   `scripts/screenshots.sh <app>`.
4. Post the TikTok, Threads and LinkedIn versions; write the product note.

## Decisions to make
| By | Decision |
|---|---|
| Oct 29 | Create the Dropbox app (for post 3) |
| Nov 5 | A Claude API key with a spending limit (Guess the link's Claude decks) |
| Dec 8 | Gone public with v1.1.0 (v1.0.0 was the private preview): repo public, `koreader-plugin` topic, `app-request` label. Still to do: upload `docs/images/social.png` as the social preview (Settings → General) |
| Nov 7 | Family calendar: decided — secret iCal address in `afterword-calendars.txt` (Google's sign-in for TVs and e-readers doesn't allow Calendar or Tasks); to-do: Afterword's own Top 3 |
| Dec 8 | Claude Code yes button (was post 14): cancelled |

## Limits that shape the list
- No background work or notifications: syncing happens when the Kobo wakes or the app opens.
- 16 gray levels, and every screen update is a visible refresh: turn-based beats real-time,
  and "animations" become single reveals.
- API keys and tokens sit unencrypted on the device: use limited, revocable ones.

## Later
Ask Claude while reading, Jieqi (hidden-piece xiangqi), Go, solitaire, smart home, morning brief;
reading tools: vocabulary flashcards, highlights → Notion, importing Kobo reading positions,
a Sunday review, a reading dashboard.
