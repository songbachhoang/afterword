# Kobo Native Apps — Project Spec (v2, 2026-10-22)

v2 adds what was found when v1 was checked against the KOReader source (Oct 22, 2026),
Kobo and project docs, and GitHub. The changes are listed at the end.
**Verify** marks things that can only be confirmed on the device.

## 1. Goal
Build native, offline apps for a Kobo e-reader as KOReader plugins:
1. A vocabulary flashcard trainer (French first) fed by words looked up while reading.
2. A games hub. Cờ tướng (Xiangqi) is the one game with no existing KOReader plugin,
   so build it first. For sudoku, chess and caro (gomoku), try the existing plugins
   first and build only if they fall short (section 8).

The priority is apps that are fun, safe and used daily. Keep the scope small: ship one plugin fully before starting the next.

## 2. Device
- Target: Kobo Libra 2. **Verify** the model and firmware in Settings → Device information.
- **Firmware must be 4.x.** NickelMenu does not support Kobo firmware 5.x or 6.0
  (its README: "Firmware 5.x is not supported yet"). The Libra 2 is still on the 4.x
  branch; its latest release is 4.38.23648 (March 2026).
  - Do not join the 5.x accessibility preview or the 6.0 beta. The 6.0 beta wiped
    reading stats, My Words and sideloaded books on some models. Kobo warns that rolling
    back firmware can delete that content for good.
- If it turns out to be a Clara BW: check its firmware first. On 5.x/6.0 NickelMenu won't
  load, and no working 5.x launcher was found. KOReader ships a separate
  `koreader-kobov5-*.zip` build, but how to launch it is unresolved. It also has
  no page buttons, so drop the page-button features.
- Libra 2 specs: 7" E Ink Afterword 1200, 1264×1680, 300 PPI, 1 GHz CPU, 512 MB RAM,
  physical page-turn buttons, auto-rotate (G-sensor). KOReader lists it as model `Kobo_io`,
  in its Mk7 class (the older NXP generation, with mature support).
- Screen geometry: the short side is 1264 px ≈ 107 mm. A 9 mm tap target is ≈ 106 px,
  so at most ~11 targets fit across the short side.
- Grayscale only. Design every visual for 16 gray levels.

## 3. Platform decision
- Apps run as KOReader plugins written in Lua (KOReader runs on LuaJIT).
- Rejected alternatives:
  - NickelHook / Qt plugins inside Nickel: break on firmware updates and need
    reverse-engineered symbols. Too risky.
  - Standalone Go/Rust + FBInk binaries: we would have to build our own UI and
    refresh handling. Too much work.
  - Browser web apps: old WebKit, needs Wi-Fi, no offline use.
- Install: NiLuJe's One-Click Package from MobileRead (KOReader + NickelMenu in one file drop).
  On macOS the device's `.kobo` folder is hidden in Finder (Cmd+Shift+. shows it).
- After any Kobo firmware update, check that the NickelMenu entry is still there, and
  reinstall if it isn't.
- Launch from NickelMenu → KOReader → plugin menu entry (Tools → More tools).

## 4. Safety rules (non-negotiable)
- Never modify firmware or Nickel's system files.
- Never write to `/mnt/onboard/.kobo/KoboReader.sqlite`. Copy it into the plugin's
  data folder and read only the copy.
  - Copy `KoboReader.sqlite-wal` and `KoboReader.sqlite-shm` with it if they exist.
    Otherwise recent changes may be missing from the copy.
  - Nickel is not running while KOReader is: KOReader's Kobo launcher runs `sync` and then
    `killall -TERM nickel` on start, and restarts Nickel on exit. So the copy is taken
    from a closed database.
- All plugin data lives in one folder under KOReader's settings directory:
  `DataStorage:getSettingsDir() .. "/<plugin name>/"`.
- Uninstalling = deleting the plugin folder **and** that data folder. Every plugin has
  a "Delete my data" menu item that removes its data folder. Nothing else on the device changes.
- Never install Kobo beta firmware on the device used for this project (see section 2).
- Back up `.kobo/` before the first run of anything that reads it.

## 5. Dev workflow
- Fast loop on desktop: run the KOReader emulator on Linux/macOS (`./kodev run` from the
  KOReader source tree; `doc/Building.md` covers both). Do most UI work here.
- Device loop: enable KOReader's SSH server (Settings → Network → SSH server; port 2222 by default).
  - Login is as `root` with a key. Put your public key in
    `/mnt/onboard/.adds/koreader/settings/SSH/authorized_keys`. Leave "Login without
    password" off.
  - Deploy with:
    `scp -P 2222 -r <name>.koplugin root@<KOBO_IP>:/mnt/onboard/.adds/koreader/plugins/`
    KOReader bundles `sftp-server`, so modern `scp` should work. If it fails with
    "Connection closed", add `-O` (legacy protocol).
  - Then restart KOReader.
- Plugin structure: `<name>.koplugin/_meta.lua` + `main.lua`, extending `WidgetContainer`
  with `is_doc_only = false` (so it shows in the file browser, not just inside a book),
  added to the menu via `self.ui.menu:registerToMainMenu(self)` and `addToMainMenu(menu_items)`
  with `sorting_hint = "more_tools"`. `plugins/hello.koplugin` in the KOReader tree is the template.

## 6. E-ink UI rules (all plugins)
- No animations and no live timers. Every screen update costs a visible redraw.
- Use partial refresh for small changes, such as a move or a card flip.
- Do a full refresh every ~10 moves or cards, and on demand, to clear ghosting
  (the faint leftover images e-ink leaves behind).
- High contrast, big tap targets (at least ~9 mm ≈ 106 px), no thin gray text.
- Page-turn buttons are a primary input: use KOReader's `PgFwd` / `PgBack` key groups
  (`RPgFwd`/`LPgFwd`, `RPgBack`/`LPgBack`). KOReader swaps them when the screen rotates,
  so test both orientations, or lock each app to portrait.
- Every app saves state on every change and resumes exactly where you left off.

## 7. Plugin 1 — Vocabulary flashcards (build first)

### Important pre-check
KOReader already has a built-in Vocabulary Builder for words looked up *inside KOReader*.
It is **not** SM-2: it has two buttons (Got it / Forgot) and a fixed ladder of intervals
(5 min, 30 min, 12 h, 1 d, 2 d, 4 d, 7 d, 15 d, then 60 days doubling).
Its data is in `settings/vocabulary_builder.sqlite3`.
- Find out where Bach actually reads: in Nickel (Kobo's normal reader) or in KOReader.
- If he reads in KOReader: try the existing Vocabulary Builder first. Build only if its
  two-button scheduler or its controls fall short.
- If he reads in Nickel: build the importer below. This is the real gap, because Nickel
  saves lookups but never does anything with them.
- Design choice for session one: a standalone SM-2 app (this spec's default), or an
  importer that writes Nickel's words into the Vocabulary Builder's database. The importer
  is less code, but it keeps the two-button scheduler and depends on an internal schema
  that can change between KOReader releases.

### Device prerequisites (Nickel reading)
- Nickel only saves words when **My Words** is on: More → Beta Features → My Words
  (added in firmware 4.26, still listed in 4.44). Saved words show under More → Activity.
- **Verify:** is a looked-up word saved automatically, or only after tapping save?
- **Verify:** `WordList` is up to date when KOReader starts. One tool reports it only
  updates after a reboot or USB eject. Test: look up a new word in Nickel, launch
  KOReader, import, and check the word is there.

### Data source (Nickel reading)
- Copy of `KoboReader.sqlite` (plus `-wal` / `-shm`, see section 4).
- Table `WordList`: looked-up words (expected columns Text, VolumeId, DictSuffix, DateCreated).
  **Verify** the schema on the device with `.schema WordList`.
  `DictSuffix` records which dictionary was used, which tells you the word's language.
- Table `Bookmark`: highlights and their text. `WordList` stores no sentence, so a card gets
  a context sentence only when Bach also highlighted that passage. Most cards will
  have none.
- Table `content`: book titles (expected join: `content.ContentID = WordList.VolumeId`;
  **verify**).
- Import is incremental: only words newer than the last import, and no duplicates
  (dedupe on the word text, since a repeat lookup may change its DateCreated).

### Study mode
- Spaced repetition scheduler: SM-2.
  - Ease factor (EF) starts at 2.5 and never goes below 1.3.
  - Intervals: 1 day, 6 days, then previous interval × EF.
  - Ratings map to SM-2 grades: Again = 1, Hard = 3, Good = 4, Easy = 5.
    EF' = EF + (0.1 − (5 − q) × (0.08 + (5 − q) × 0.02)), so Hard lowers EF by 0.14,
    Good keeps it, and Easy raises it by 0.1.
  - Again (grade below 3): reset the repetition count, next interval 1 day, EF unchanged.
    The card is shown once more at the end of the current session.
- Card front: the word, plus the book it came from.
  Card back: the definition, plus a context sentence when one exists. A card with no
  sentence must still look complete.
- Rating buttons on screen: Again / Hard / Good / Easy.
- Page buttons: front side, forward = flip. Back side, forward = Good, back = Again.
- Definitions: look them up through KOReader's own dictionary system (StarDict format).
  Look each word up at import and store the definition on the card, so reviews never wait
  on a lookup. Offer a re-lookup on demand.
  Both dictionaries below are in KOReader's built-in dictionary download menu:
  - French-Vietnamese dictionary, Open Vietnamese Dictionary Project: 47,454 entries.
  - Wiktionary Tiếng Pháp-Tiếng Việt: 50,429 entries; GPLv3+ and CC BY-SA 4.0.
  - Fallback: French→English, also in that menu (FreeDict and Wiktionary).
  Personal use is fine under both licenses. Check OVDP's license before redistributing anything.
- Session screen at the end: cards reviewed, due tomorrow, current streak.

### Storage
- A dedicated SQLite file in the plugin data folder (for example `<settings>/kobovocab/vocab.sqlite3`),
  opened with KOReader's bundled `lua-ljsqlite3` (`require("lua-ljsqlite3/init")`, as the
  statistics and vocabbuilder plugins do). Tables: cards, reviews, import_state.
  The copy of Nickel's database lives in the same folder.

### Done when
- With My Words on, words looked up in Nickel appear as cards after one tap on "Import".
- A 20-card review is fully playable using only the page buttons.
- Cards without a context sentence look complete.
- Progress survives a reboot.
- "Delete my data" leaves nothing of the plugin's data on the device.

## 8. Plugin 2 — Games hub

### Cờ tướng (first game)
- Board: 9×10 grid, pieces sit on the intersections, with the river and both palaces drawn.
  In portrait the point spacing is ≈ 1264 / 9.5 ≈ 133 px ≈ 11 mm, above the 9 mm minimum.
- Full rules:
  - General and advisors stay inside the palace.
  - Elephants move two diagonally, are blocked if the middle point is occupied,
    and cannot cross the river.
  - Horses are blocked if the adjacent orthogonal point is occupied ("hobbled leg").
  - Chariots move like a chess rook.
  - Cannons move like a rook but capture only by jumping exactly one piece.
  - Soldiers move forward one; after crossing the river they can also move sideways.
  - The two generals may never face each other on an open file ("flying general").
  - A side with no legal moves loses, whether it is in check or not.
  - Perpetual-check rules: skip for v1. To stop endless games, call a draw when the
    same position appears for the third time. This is a simplification, not the official rule.
- Move generation is tested with perft counts from the starting position (expected
  44 / 1,920 / 79,666 at depths 1–3; **verify** against a published xiangqi perft table).
- Piece labels, toggled in settings:
  - Chinese characters. Red and black use different characters, which also helps tell
    the sides apart in grayscale:
    red 帥 仕 相 俥 傌 炮 兵, black 將 士 象 車 馬 砲 卒.
  - Vietnamese letters. **Decide in session one** between two sets:
    - v1's letters: T (Tướng), S (Sĩ), V (Tượng/Voi), M (Mã), X (Xe), P (Pháo), C (Chốt).
    - What is believed to be the common Vietnamese notation: Tg (Tướng), S (Sĩ),
      T (Tượng), M (Mã), X (Xe), P (Pháo), B (Binh/Tốt). This was not confirmed by a source.
    The two sets use T for different pieces, so pick one and don't mix them.
  - KOReader bundles Noto Sans CJK SC as its CJK fallback font (confirmed in the source).
    **Verify** that the characters render well at piece size on the device. Letters are the fallback.
- Telling the sides apart in grayscale: red = white disc with a thick black ring;
  black = solid black disc with white text.
- Modes: vs. computer (Easy / Normal) and two players on one device.
- Computer opponent: negamax with alpha-beta pruning and iterative deepening.
  - Easy: depth 2. Normal: up to depth 4.
  - Evaluation: material plus position bonuses.
  - Cap each move at about 3 seconds and play the best move from the deepest search
    that finished. **Measure** nodes per second on the device first. If depth 4 doesn't
    fit, Normal becomes depth 3.
  - Keep the UI responsive: run the search in time-sliced steps (a coroutine resumed from
    `UIManager` scheduling) or in a subprocess (`ffiutil.runInSubProcess`, which KOReader
    already uses). Show a static "Thinking…" message.
- Input: tap a piece, then tap its destination. Legal targets are marked;
  the last move is marked. Page buttons can move a cursor as an alternative.
- Undo (in vs-computer mode, undo reverts two plies), new game, save/resume.

### Sudoku, chess, caro: adopt first
Existing KOReader plugins (found Oct 2026):
- Sudoku: `omer-faruq/sudoku.koplugin` (GPL-3), `Borisvl/sudokuplus.koplugin` (Aug 2026,
  built for e-ink, rates puzzles by solving technique). Kobo's own Beta Features also
  list Sudoku for the Libra 2.
- Chess: `KitanaCode/boardgames.koplugin` (MIT, 6 games including chess),
  `bateast/kochess`, `t2ym5u/chess.koplugin` (GPL-3).
- Caro/gomoku: `t2ym5u/gomoku.koplugin` (GPL-3).

Try them on the device. Build or fork only when one fails the requirements below.
A fork of GPL-3 code stays GPL-3, which is fine for personal use.

#### Sudoku requirements
- Generator that guarantees a unique solution.
  Difficulty is set by the solving techniques a puzzle needs. The number of given cells
  is only a rough guide (Easy ~40, Medium ~32, Hard ~26).
- Pencil notes, erase, hint, check (marks wrong entries).
- No running clock on screen. Show the time only when the puzzle is solved.

#### Chess requirements
- Full rules including castling, en passant and promotion; computer at depth 3.

#### Caro requirements
- 15×15 board, five in a row wins, heuristic computer opponent.
- A 15×15 board gives cells of ≈ 84 px ≈ 7.1 mm, below the 9 mm minimum in either
  orientation. So the page-button cursor is required (not optional), or tapping
  zooms in on a region first.
- Optional setting: the Vietnamese rule that a five blocked at both ends doesn't win (chặn hai đầu).

## 9. Out of scope (for now)
- Calendar sync. Kobo cannot send notifications and the phone does this better.
  Revisit only as one page of a daily-brief EPUB.
- Anything inside Nickel's own interface. Cloud sync. Server components.
  Send-to-Kobo and highlights → Notion are a separate, later project.

## 10. Open questions for session one
1. Exact model and firmware version. It must be 4.x (section 2).
2. Where Bach reads: Nickel or KOReader? This decides the flashcard data source.
3. Is My Words on? Is a lookup saved automatically, or does it need a tap?
4. Standalone SM-2 app, or an importer into the built-in Vocabulary Builder? (section 7)
5. Which Vietnamese letter set for the pieces?
6. Are the existing sudoku, chess and caro plugins good enough?
7. Verify on the device: `.schema WordList`, the `content` join, whether `-wal`/`-shm`
   files exist, CJK rendering at piece size, and search speed (nodes per second).

Answered since v1:
- French→Vietnamese dictionary: two options in KOReader's dictionary download menu (section 7).
- SSH port: 2222 by default. Key login via `settings/SSH/authorized_keys`.
- CJK font: Noto Sans CJK SC is bundled (rendering still needs a device check).

## Changes from v1
- Firmware must be 4.x: NickelMenu does not support 5.x/6.0. The Clara BW fallback now
  depends on its firmware.
- Games hub: cờ tướng is the only game with no existing plugin. Sudoku, chess and caro
  now try existing plugins first.
- Caro: the 15×15 board breaks the 9 mm rule, so cursor input is required.
- Flashcards: My Words must be on, and `WordList` may update late. Context sentences
  only exist for highlighted passages.
- The dictionary question is answered: two French→Vietnamese StarDict dictionaries are
  in KOReader's download menu.
- Uninstall also deletes the data folder, and each plugin has "Delete my data".
- SM-2 details added: EF floor of 1.3, grade mapping, what Again does.
- The built-in Vocabulary Builder is described accurately (not SM-2), and a design
  choice was added.
- Database copy includes the `-wal`/`-shm` files. Nickel is closed while KOReader runs.
- SSH: key-based login, menu location, `scp -O` fallback.
- Plugin details: `is_doc_only = false`, `sorting_hint = "more_tools"`.
- Cờ tướng: draw on threefold repetition, perft tests, iterative deepening with
  best-so-far at the time cap, different Chinese characters for red and black,
  letter set to decide.
- Sudoku difficulty is set by solving technique, not just the number of given cells.
