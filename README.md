# Afterword

**The apps your Kobo left out.** Twelve apps for e-ink, from a reading planner and a family
calendar to a 2,200 Elo chess engine and party games, running inside
[KOReader](https://github.com/koreader/koreader). Pick the ones you want from a small store on
the Kobo, set them up from your phone, and ask for the next one. Tested daily on a Kobo Libra 2.

[Install](#install) · [Request an app](https://github.com/songbachhoang/afterword/issues/new?template=app-request.yml) · [Release notes](docs/releases/v1.1.1.md)

![Afterword on e-ink: the store, reading planner, family calendar, Today sleep screen, chess, sudoku, gomoku and phone setup](docs/images/hero.png)

<sub>Screenshots from KOReader running Afterword's self-tests; every screen is the real plugin.</sub>

## What's in it

| | App | What it does |
|---|---|---|
| 📖 | **Reading planner** | Shelves with a three-book limit, time left at your own pace, finish-by dates turned into minutes a day, and a one-line nudge when the Kobo wakes. |
| 📥 | **Dropbox inbox** | Drop a book into Dropbox from your phone; it lands on the Kobo's Next shelf. Works on models where Kobo doesn't offer Dropbox, like the Libra 2. |
| ♟ | **Chess** | A pure-Lua engine at about 2,200 Elo, measured against Stockfish. Tap a piece or type `nf3`. |
| 帥 | **Xiangqi** | Chinese chess, with an 11-lesson learn mode: every piece, the river and palace, the flying general, check and mate. |
| 🔢 | **Sudoku** | Tap a cell, pick numbers around the grid: one number is the answer, several become pencil marks. Hints explain the next step in words. |
| ⚫ | **Gomoku · Othello** | Five in a row with tap-to-zoom (and an optional no-blocked-fives rule), and Othello. |
| 🃏 | **Texas Hold'em** | Against three bots with their own personalities. Play money only. |
| 📅 | **Family calendar** | Your family's calendars (Google, iCloud, Outlook) for today, tomorrow, the next 7 or 30 days. Repeating events, time zones, and an offline copy for when Wi-Fi is off. |
| 🌙 | **Today on the sleep screen** | The page the Kobo shows while asleep: today's reading, your Top 3 and the calendar. After 6 pm it looks at tomorrow. Redrawn as the Kobo goes to sleep. |
| ✅ | **Top 3 today** | Three things that would make today a good day. Tap the box to tick one off; unfinished ones carry over, with today's events underneath. |
| 🎉 | **Heads up · Guess the link** | Party games: the Kobo on your forehead, page buttons for correct and pass; clue decks, plus new ones written by Claude. |

Every screen follows the fast, minimal style of the
[television](https://github.com/alexpasmantier/television) fuzzy finder: a `>` prompt, a main
panel, a results panel and one hint bar. Taps redraw only what changed, with a full refresh
every few moves to clear ghosting, and the computer thinks in short slices so taps never wait.

## Reading planner

- **Shelves:** now (at most 3), next, someday, let go, done. Books on the device are found and
  placed automatically: half-read books on next, finished ones on done.
- **Time left at your pace:** KOReader's reading statistics give seconds per page for each book.
- **Finish by a date:** pick this week, 2 weeks, end of month or next month; the planner turns it
  into minutes a day and shows tonight's plan first. Tap it to start reading.
- **Wake-up nudge:** when the Kobo wakes, one line says tonight's plan, or that a date needs moving.
- **Dropbox inbox:** books dropped into a Dropbox app folder arrive on the Kobo and land on next.
  Setup: [docs/dropbox-setup.md](docs/dropbox-setup.md).

## Afterword chess

- **Engine:** iterative deepening alpha-beta with a transposition table, null-move pruning,
  late move reductions and quiescence search; PeSTO evaluation tables. One Lua file, no
  dependencies beyond LuaJIT. Details and measurements: [docs/engine.md](docs/engine.md).
- **Strength:** about 2,200–2,400 Elo against Stockfish's strength-limited mode, also at a
  speed that stands in for the Kobo. These are 40-game estimates; see the caveats in the engine notes.
- **Interface:** tap a piece and its moves appear as chips; tap the prompt and type `nf3`,
  `exd5` or `o-o` to find a move. Page buttons browse moves and undo.
- Play as white or black, or two players. Four strengths, from instant to 10 seconds a move.
  The game saves after every move.

The other board games share the same kits: xiangqi's move generator matches Fairy-Stockfish
and Othello's matches Edax (move counts to depth 11), and every game has its own self-test.

## Install

You need a Kobo on firmware 4.x (Settings → Device information → Software version) and its
USB cable. You don't need KOReader yet: the installer adds it.

1. Download **`Afterword-for-Kobo.zip`** from [Releases](https://github.com/songbachhoang/afterword/releases/latest) and unzip it.
2. Plug in the Kobo and tap Connect.
3. Double-click **Install Afterword** (`.command` on a Mac, `.bat` on Windows,
   `install-afterword-linux.sh` on Linux). It adds whatever is missing:
   [KOReader](https://github.com/koreader/koreader), [NickelMenu](https://github.com/pgaskin/NickelMenu)
   (the home-screen menu that opens it) and Afterword. It checks every file, keeps KOReader's
   files out of the Kobo library, and ejects the Kobo.
4. Unplug. If NickelMenu was just added, the Kobo shows an update screen and restarts once.
   Then tap **More** at the bottom right of the home screen → **Afterword**. The store opens:
   tap **get** on the apps you want.

Undo: a file named `uninstall` in `.adds/nm/` removes NickelMenu; deleting `.adds/koreader`
removes KOReader and Afterword. Kobo firmware 5.x isn't supported by NickelMenu yet; there,
follow [KOReader's guide](https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices).

Other ways in:

- **From the Kobo:** install the [AppStore plugin](https://github.com/omer-faruq/appstore.koplugin),
  search for Afterword and tap Install. AppStore also offers each new release as an update.
- **By hand:** copy the `afterword.koplugin` folder from the zip into `.adds/koreader/plugins/`
  on the Kobo. Never drag a whole `.adds` folder: that can replace KOReader.
- **From a clone:** `scripts/install.sh` copies over USB, or `scripts/install.sh <kobo-ip>`
  over Wi-Fi with KOReader's SSH server on ([docs/kobo-setup.md](docs/kobo-setup.md)).

## The store, phone setup and requests

- **The store.** Every app ships inside the plugin (under 1 MB), so **get** puts an app on
  your shelf at once, with no download and no Wi-Fi. Each app has a page with a screenshot and
  what it needs. Taking an app off the shelf keeps its saved games.
- **Set up from your phone.** Calendar addresses, a Claude key and the Dropbox sign-in are long
  strings no one wants to type on e-ink. The Kobo shows a QR code; your phone opens a small page
  the Kobo serves on your home Wi-Fi, you paste, and it's saved on the Kobo. The page needs a
  random address from the QR code, refuses after 20 wrong tries, and closes after five minutes
  or when you leave the screen. It is plain HTTP on your own network, so use it at home.
- **Request an app.** Scan the code on the Kobo (or use the link above) to ask for an app, or to
  vote with a 👍 on someone else's. The Kobo shows the five most-wanted.

To release: set `version` in `plugins/afterword.koplugin/_meta.lua`, write
`docs/releases/v<version>.md`, commit, and push the matching tag (`v1.1.0`). CI runs the
tests and publishes `afterword.koplugin.zip` with those notes.

## Development

```
plugins/afterword.koplugin/   the plugin; one menu entry (Tools → Afterword) opens the launcher
  afterword/hub.lua           television-style launcher (your shelf); afterword/apps.lua lists every app
  afterword/shop/             the store, app pages and request an app; afterword/shelf.lua is your shelf
  afterword/phone/            phone setup: the QR screen, the small page the Kobo serves, its forms
  afterword/shots/            one screenshot per app for the store (scripts/shop-shots.sh)
  afterword/ui/               shared kits: drawing (kit), screen layout (screen),
                          boards on squares or intersections (board), background work (thinker)
  afterword/games/            chess, sudoku, xiangqi, caro (gomoku), othello, holdem
  afterword/party/            heads up, guess the link
  afterword/planner/          reading planner and Dropbox inbox; afterword/net/ holds the Dropbox client
  afterword/store.lua         saved state, one file per app in settings/afterword/
  afterword/dev/              self-test and board gallery, never installed or packaged
tests/                    unit tests: move generation (perft), notation, planner rules, each game
tools/                    UCI front end, Stockfish match runner, fake Dropbox for tests
installer/                the double-click installers in Afterword-for-Kobo.zip
scripts/                  test, install, package and screenshot scripts
docs/                     engine notes, Kobo setup, roadmap, product notes
```

- `scripts/test.sh` runs the checks that need no KOReader (also run on every push by GitHub Actions).
- `scripts/screenshots.sh [app,...]` runs the real KOReader for macOS without a window, drives
  each app's self-test and saves a screenshot after each step. `scripts/hero.sh` builds the
  README images from them.
- `tools/engine/match.py` plays the engine against Stockfish and estimates its Elo
  (`pip install -r tools/engine/requirements.txt`, plus `luajit` and `stockfish`).

## How it was made

Afterword is built by a product manager, Song Bach, with Claude Code (Anthropic's coding agent)
writing most of the code. The engine's strength, the move generators and every app are
checked by tests rather than taken on trust: perft counts against reference engines, Elo
matches against Stockfish, and a self-test per app that drives the real KOReader and saves
screenshots. Daily progress: [docs/roadmap.md](docs/roadmap.md).

## Credits and license

- Evaluation tables from Ronald Friederich's PeSTO.
- Chess glyphs from GNU FreeFont's FreeSerif, which ships with KOReader.
- Interface ideas from television by Alexandre Pasmantier.
- KOReader, which Afterword runs inside, and its AppStore plugin by omer-faruq for installs.
- NickelMenu by Patrick Gaskin, which the installer adds to open KOReader from the home screen.
  The installer zip ships unchanged copies of KOReader (AGPL-3.0) and NickelMenu (MIT); see
  `kobo-files/THIRD-PARTY.txt` inside it.

Licensed under the GNU AGPL v3, the same license as KOReader. See [LICENSE](LICENSE).

Not affiliated with Rakuten Kobo or the KOReader project.
