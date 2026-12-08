local _ = require("gettext")
return {
    fullname = _("Afterword"),
    description = _("Games and reading tools for e-ink: chess, xiangqi, sudoku, a reading planner, and more."),
    -- Must match the release tag (v1.1.1): KOReader's AppStore plugin compares them to offer updates.
    version = "1.1.1",
}
