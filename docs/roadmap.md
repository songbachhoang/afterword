# Roadmap: 30 days of e-ink, November 2026

One post a day, November 1–30. Each day ships something playable on the Kobo, plus a short
product note in `docs/product/`. Big builds take two days. The repo stays private until we
decide to open it.

Size: **S** about a day, **M** 2–3 days of work, **L** about a week. M and L builds start
before their post day.

## Prep: October 29–31
- [x] Turn the plugin into one **Carta hub**: one menu entry (Tools → Carta) with sections
      for Board games, Cards & casino, Party, My day, Home. Code moves under `carta/` module
      names so nothing collides with other plugins.
- [x] **UI kit** from the chess screen: panels, `>` prompt, chips, hint bar, partial refresh,
      time-sliced thinking, self-test screenshots.
- [x] **Board kit**: square and intersection boards, discs with text (for Chinese characters),
      tap-tap input, cursor via page buttons, undo, save/resume, an engine runner.
- [ ] A post template: photo of the real device, one number, one lesson, one question.

Found while building the kits: cờ tướng cells come out at 8.5 mm on the Libra 2 (goal 9 mm;
day 3 should shrink the results panel), and caro cells at 5.6 mm (day 2 needs the zoom).

## Built early: reading (October 28)
- [x] **Reading planner + Dropbox inbox.** Shelves with a 3-book Now limit, time left at your
      pace, finish-by dates as minutes a day, and Dropbox for the Libra 2. Candidate for a
      headline post; details in docs/product/02-reading-planner.md.

## Week 1: Cờ (November 1–7)
- [x] **1. Sun Nov 1: Carta chess.** ~2,200 Elo in Lua on a 1 GHz e-reader (already built)
- [ ] **2. Mon Nov 2: Cờ caro.** 15×15 gomoku. Cells are ~7 mm, so tapping zooms into a region first (M)
- [ ] **3. Tue Nov 3: Cờ tướng, the board.** Full rules, two players, Chinese characters or Vietnamese letters (M)
- [ ] **4. Wed Nov 4: Cờ tướng, the engine.** Carta's search adapted to Xiangqi (L, with day 3)
- [ ] **5. Thu Nov 5: Cờ úp.** Hidden-piece Xiangqi: pieces start face down (M, reuses day 3–4)
- [ ] **6. Fri Nov 6: Cờ gánh.** The Vietnamese capture-by-flanking game (S)
- [ ] **7. Sat Nov 7: Cờ vây 9×9.** Go with a Monte Carlo tree search bot (L)

## Week 2: Cards & casino, no real money (November 8–14)
- [ ] **8. Sun Nov 8: Card kit + Klondike solitaire.** Black suits filled ♠♣, red suits outlined ♡♢ (S)
- [ ] **9. Mon Nov 9: Tiến lên miền Nam** vs three bots (M)
- [ ] **10. Tue Nov 10: Texas Hold'em, the table.** Rules, betting rounds, showdown (M)
- [ ] **11. Wed Nov 11: Texas Hold'em, the bots.** Three personalities, Monte Carlo odds (L, with day 10)
- [ ] **12. Thu Nov 12: Blackjack and Xì dách**, with a basic-strategy coach (S)
- [ ] **13. Fri Nov 13: Roulette** that shows the house edge as you play (S)
- [ ] **14. Sat Nov 14: Bầu cua cá cọp.** Tết dice game, dice faces ⚀–⚅ (S)

## Week 3: Party games, pass the Kobo (November 15–21)
Every game has a no-alcohol mode, and decks in English and Vietnamese.
- [ ] **15. Sun Nov 15: Party kit + Never have I ever.** Players, turns, big-text cards (S)
- [ ] **16. Mon Nov 16: Truth or dare / Uống hay nói thật** (S)
- [ ] **17. Tue Nov 17: Kings Cup** with editable rules (S)
- [ ] **18. Wed Nov 18: Most likely to**, with pass-around voting (S)
- [ ] **19. Thu Nov 19: Spin the bottle / random picker.** An e-ink "spin" in one refresh (S)
- [ ] **20. Fri Nov 20: Heads up.** Hold the Kobo to your forehead; e-ink is readable at any angle (S)
- [ ] **21. Sat Nov 21: Party night.** Play-test with friends, fix what broke, post what we learned

## Week 4: My day and my home (November 22–28)
- [ ] **22. Sun Nov 22: Net kit.** Wi-Fi on demand, HTTPS + JSON, token storage, offline queue (M)
- [ ] **23. Mon Nov 23: Calendar.** Today and week view, readable offline (M)
- [ ] **24. Tue Nov 24: To-do list** with two-way sync; tick items off offline, sync later (M/L)
- [ ] **25. Wed Nov 25: Sleep-screen agenda.** Today's events and top 3 to-dos as the sleep image (M)
- [ ] **26. Thu Nov 26: Morning brief EPUB.** Calendar, to-dos and weather as one short book (M)
- [ ] **27. Fri Nov 27: Smart home.** Lights and scenes from the Kobo (M)
- [ ] **28. Sat Nov 28: Sleep-screen home status.** Temperature, doors, energy (S)

## Finale (November 29–30)
- [ ] **29. Sun Nov 29: Carta launcher.** A television-style home for all of it (M)
- [ ] **30. Mon Nov 30: Month recap.** The numbers, what worked, and what I'd suggest to Kobo

## Decisions to make before each week
| By | Decision |
|---|---|
| Oct 31 | Where to post (LinkedIn for the PM angle, plus X or Threads?) and when the repo goes public |
| Nov 14 | Tone of the party decks; how drinking games sit alongside a job search at a reading company |
| Nov 21 | Calendar service (Google, iCloud, Outlook) and to-do service (Todoist, Notion, Google Tasks) |
| Nov 21 | Smart home platform (Home Assistant, Philips Hue bridge, other) |

## Limits that shape the list
- No background work or notifications: syncing happens when the Kobo wakes or the app opens.
- 16 gray levels, and every screen update is a visible refresh: turn-based beats real-time,
  and "animations" become single reveals.
- Apple Reminders, Google Home and Apple Home have no API a Kobo can call directly.
- API keys and tokens sit unencrypted on the device: use limited, revocable ones.

## Later
Reading tools from the first draft: vocabulary flashcards, highlights → Notion, "explain this"
with Claude, importing Kobo reading positions, a reading dashboard.
