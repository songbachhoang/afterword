-- luacheck: no max line length
--[[--
Every Afterword app, in launcher order. `module` is the screen to open.

For the store: `pitch` is the one line under the name, `about` the app page's paragraph,
`needs` what the app needs beyond the Kobo, and `setup` the phone-setup form it offers
(afterword/phone/forms.lua). Each app's screenshot is afterword/shots/<id>.png.
--]]

local _ = require("gettext")

return {
    sections = {
        { id = "reading", title = _("reading") },
        { id = "puzzles", title = _("puzzles & board games") },
        { id = "cards", title = _("cards & party") },
        { id = "day", title = _("my day") },
    },
    apps = {
        { id = "planner", section = "reading", title = _("Reading planner"), module = "afterword/planner/screen",
          pitch = _("what to read tonight, and by when"),
          about = _("Shelves with a three-book limit, time left at your own pace, and finish-by dates turned into minutes a day. Books dropped into Dropbox land on your Next shelf."),
          needs = _("nothing · Dropbox inbox: a Dropbox account"), setup = "dropbox" },

        { id = "chess", section = "puzzles", title = _("Chess"), module = "afterword/games/chess/screen",
          pitch = _("a 2,200 Elo engine, four strengths"),
          about = _("Tap a piece and its moves appear, or type a move like nf3. Four strengths, from instant to ten seconds a move. The game saves after every move."),
          needs = _("nothing") },
        { id = "sudoku", section = "puzzles", title = _("Sudoku"), module = "afterword/games/sudoku/screen",
          pitch = _("five levels, hints in plain words"),
          about = _("Tap a cell, pick numbers around the grid: one number is the answer, several become pencil marks. Hints explain the next step in words."),
          needs = _("nothing") },
        { id = "xiangqi", section = "puzzles", title = _("Xiangqi"), module = "afterword/games/xiangqi/screen",
          pitch = _("Chinese chess, with 11 lessons"),
          about = _("Play the computer, or learn from scratch: every piece, the river and palace, the flying general, check and mate."),
          needs = _("nothing") },
        { id = "caro", section = "puzzles", title = _("Gomoku"), module = "afterword/games/caro/screen",
          pitch = _("five in a row, X against O"),
          about = _("Get five in a row before the computer does. Tap to zoom into the board, and turn on the no-blocked-fives rule for a harder game."),
          needs = _("nothing") },
        { id = "othello", section = "puzzles", title = _("Othello"), module = "afterword/games/othello/screen",
          pitch = _("flip discs, three levels"),
          about = _("The classic disc-flipping game against the computer, with dots showing where you can play, at three levels."),
          needs = _("nothing") },

        { id = "holdem", section = "cards", title = _("Texas Hold'em"), module = "afterword/games/holdem/screen",
          pitch = _("three bots, three personalities"),
          about = _("No-limit Hold'em against three bots that play differently. Play money only."),
          needs = _("nothing") },
        { id = "headsup", section = "cards", title = _("Heads up"), module = "afterword/party/headsup/screen",
          pitch = _("the Kobo on your forehead"),
          about = _("Hold the Kobo to your forehead while friends give clues. Page buttons for correct and pass."),
          needs = _("friends") },
        { id = "guess", section = "cards", title = _("Guess the link"), module = "afterword/party/guess/screen",
          pitch = _("five clues, hardest first, for teams"),
          about = _("Clues appear one at a time, hardest first: guess early for more points. Comes with decks; Claude can write new ones on any topic."),
          needs = _("nothing · new decks: a Claude API key"), setup = "claude" },

        { id = "calendar", section = "day", title = _("Family calendar"), module = "afterword/day/calendar_screen",
          pitch = _("everyone's calendars, offline too"),
          about = _("Your family's calendars from Google, iCloud or Outlook: today, tomorrow, the next 7 or 30 days. Keeps a copy for when Wi-Fi is off."),
          needs = _("Wi-Fi now and then · each calendar's secret iCal address"), setup = "calendar" },
        { id = "top3", section = "day", title = _("Top 3 today"), module = "afterword/day/top3_screen",
          pitch = _("three things that make today good"),
          about = _("Three slots, ticked by tapping. Unfinished ones carry over to tomorrow, with today's events underneath."),
          needs = _("nothing") },
        { id = "today", section = "day", title = _("Today on the sleep screen"), module = "afterword/day/today_screen",
          pitch = _("your day, shown while the Kobo sleeps"),
          about = _("The sleep screen becomes tonight's reading, your Top 3 and the calendar, redrawn each time the Kobo sleeps. After 6 pm it looks at tomorrow."),
          needs = _("nothing · best with the calendar and Top 3") },
    },
    -- Where to ask for a new app (the GitHub issue form) and where the most-wanted list comes from.
    REPO = "songbachhoang/afterword",
}
