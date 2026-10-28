--[[--
Learn mode for Cờ tướng: one short lesson per piece, then the river and palace, the flying
general, check and checkmate. Each lesson is a small position with a try-it step.

Fields:
  title   Vietnamese name · English name
  fen     the position (Fairy-Stockfish xiangqi FEN; pieces not needed for the lesson are
          left out, generals included)
  focus   the piece the lesson is about ("b3"): selected at the start, its targets marked
  text    the explanation, a few sentences
  task    what to do, shown on the prompt
  goal    { to = "c4" } that point; { mate = true } a checkmate; { any = true } any legal move
  done    shown once the task is solved
--]]

return {
    {
        title = "Tướng · general",
        fen = "9/9/9/9/9/9/9/9/3pK4/9 w - - 0 1",
        focus = "e2",
        text = "The general (Tướng) moves one point up, down or sideways, and never leaves "
            .. "the palace, the 3×3 box with the diagonal cross. If your general is trapped, "
            .. "you lose.",
        task = "Capture the soldier with your general.",
        goal = { to = "d2" },
        done = "Right. The general only ever steps one point.",
    },
    {
        title = "Sĩ · advisor",
        fen = "9/9/9/9/9/9/9/5p3/4A4/9 w - - 0 1",
        focus = "e2",
        text = "The advisor (Sĩ) moves one point diagonally and also stays in the palace, so "
            .. "it can only stand on 5 points. Its job is to guard the general.",
        task = "Capture the soldier with your advisor.",
        goal = { to = "f3" },
        done = "Right. Advisors move along the palace's diagonal lines.",
    },
    {
        title = "Tượng · elephant",
        fen = "9/9/9/9/9/2n6/5N3/4B4/9/9 w - - 0 1",
        focus = "e3",
        text = "The elephant (Tượng) moves exactly two points diagonally. If the point in "
            .. "between (the elephant's eye) is taken, that way is blocked: your horse on f4 "
            .. "blocks g5. Elephants never cross the river.",
        task = "Capture the black horse.",
        goal = { to = "c5" },
        done = "Right. The elephant defends its own half only.",
    },
    {
        title = "Mã · horse",
        fen = "9/9/9/9/4P4/4N4/2r6/9/9/9 w - - 0 1",
        focus = "e5",
        text = "The horse (Mã) moves one point straight, then one diagonally outward: 8 points "
            .. "when free. A piece right next to it blocks that direction (the hobbled leg): "
            .. "your soldier on e6 stops d7 and f7.",
        task = "Capture the black chariot.",
        goal = { to = "c4" },
        done = "Right. Always check the point next to the horse first.",
    },
    {
        title = "Xe · chariot",
        fen = "9/9/1n7/9/9/9/9/1R2P4/9/9 w - - 0 1",
        focus = "b3",
        text = "The chariot (Xe) moves any number of points in a straight line, like a rook in "
            .. "chess, until a piece is in the way. It is the strongest piece.",
        task = "Capture the black horse.",
        goal = { to = "b8" },
        done = "Right. Keep your chariots on open files.",
    },
    {
        title = "Pháo · cannon",
        fen = "9/1r7/9/1p7/9/9/9/1C2n4/9/9 w - - 0 1",
        focus = "b3",
        text = "The cannon (Pháo) moves like a chariot but captures only by jumping over "
            .. "exactly one piece of either colour, the screen. It can't take the horse on e3: "
            .. "there is nothing in between.",
        task = "Jump the soldier and capture the chariot.",
        goal = { to = "b9" },
        done = "Right. A cannon needs a screen to capture.",
    },
    {
        title = "Binh · soldier",
        fen = "9/9/9/9/6Pn1/9/2P6/9/9/9 w - - 0 1",
        focus = "g6",
        text = "The soldier (Binh, or Tốt) moves one point forward. After crossing the river it "
            .. "may also move sideways, but never back. Compare the soldiers on c4 and g6.",
        task = "Capture the horse sideways.",
        goal = { to = "h6" },
        done = "Right. Soldiers are worth much more across the river.",
    },
    {
        title = "Sông & cung · river and palace",
        fen = "rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR w - - 0 1",
        text = "Pieces stand on the points. The river (sông) splits the board: elephants stay "
            .. "home, soldiers grow stronger across it. Each palace (cung) is the box with the "
            .. "cross; generals and advisors never leave it.",
        task = "Tap any red piece to see its moves, then play one.",
        goal = { any = true },
        done = "Red always moves first. A favourite opening is the central cannon, P2-5.",
    },
    {
        title = "Lộ mặt tướng · flying general",
        fen = "3k5/9/9/9/9/9/9/9/9/4K4 w - - 0 1",
        focus = "e1",
        text = "The two generals may never face each other on one file with nothing between "
            .. "them, so your general can't step to d1 here. A lone piece between the "
            .. "generals may not leave the file.",
        task = "Move your general (d1 is not allowed).",
        goal = { any = true },
        done = "Right. Your general controls its whole file this way.",
    },
    {
        title = "Chiếu · check",
        fen = "5k3/9/9/R3r4/9/9/9/2N4C1/9/4K4 w - - 0 1",
        text = "Check (chiếu): the black chariot attacks your general. You must answer at once: "
            .. "step aside, block the line, or capture the attacker. Only those moves are "
            .. "allowed, and all of them are marked.",
        task = "Get out of check.",
        goal = { any = true },
        show_all = true,
        done = "Right. Capturing the attacker is often best.",
    },
    {
        title = "Chiếu bí · checkmate",
        fen = "3k5/R8/9/9/9/9/9/9/9/1R2K4 w - - 0 1",
        text = "Checkmate (chiếu bí) wins: the general is attacked and can't escape. A side "
            .. "with no legal move at all also loses; there is no stalemate draw. Your chariot "
            .. "guards rank 9 and your general the e-file.",
        task = "Checkmate in one move.",
        goal = { mate = true },
        done = "Checkmate! You know all the rules now. Try a game at easy.",
    },
}
