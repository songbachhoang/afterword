# Product notes 04: The family calendar, Top 3 today and the Today sleep screen

## Problem
A family's week lives in a shared calendar on everyone's phone: school runs, swim class, the
dentist, a weekend away. To check it you pick up the phone, and the phone has everything else
on it too. The Kobo is already on the bedside table and the kitchen counter, its screen is
easy to glance at, and it never buzzes. It can't show the calendar.

The obvious route, signing in to Google on the Kobo, is closed: Google's sign-in for devices
without a browser (TVs, e-readers) does not allow Calendar or Tasks at all. And typing a
password on e-ink is miserable anyway.

## Who it's for
Parents who read on a Kobo and want "what's on today and tomorrow" without unlocking a phone,
and anyone who wants three things to do today written somewhere calm.

## Decisions
| Problem | Decision |
|---|---|
| Google sign-in can't reach Calendar on a device like this | Use the calendar's **secret iCal address**, which Google, iCloud and Outlook all offer. Read-only, no account on the Kobo |
| Typing a long secret address on e-ink | It goes in **`afterword-calendars.txt` at the top of the Kobo's drive**, edited on a computer over USB. The first open writes the file with instructions inside |
| A pasted wrong link fails quietly | The config names the fix: a Google "embed" link, a missing `https://`, a web page instead of a feed, a 404 after the secret was reset — each says what to do |
| Kobos have no time-zone database | Afterword carries the **daylight-saving rules for the common zones** itself (North America, Europe, Australia, New Zealand) and reads each event's zone |
| Calendar apps write repeating events, not dates | **Repeat rules are expanded on the Kobo**: daily to yearly, "2nd Tuesday", "last Friday", skipped dates, one moved or cancelled occurrence |
| Wi-Fi is usually off | An **offline copy**: the last good download stays, the prompt says how old it is, and a failed refresh names the calendar and the reason without losing events |
| A month of events doesn't fit | **Views as chips** — today, tomorrow, 7 days, 30 days — and a tap on the agenda turns the page. A heading never ends a page; a page that starts mid-day repeats the day |
| A to-do app wants to be everything | **Top 3**: three slots, no lists, no due dates. Tap the box to tick; tap the text to edit. Unfinished items carry over to the next day, marked so you notice |
| Plans and events live apart | Top 3 shows **today's calendar events underneath**, from the offline copy |

## Measures
- **Engine tests** (`tests/test_calendar.lua`, 54 checks): dates across 4,000 years against
  the C library, daylight-saving changes in Toronto, London and Sydney, and a family calendar
  with every repeat-rule case above.
- **App tests** (`tests/test_agenda.lua`, `tests/test_top3.lua`): config mistakes and their
  messages, the Kobo clock, views and grouping (a trip that began yesterday, a party that
  ends after midnight), downloads against a fake server, the offline copy, re-expanding a
  month later without a network; Top 3 carrying over, a skipped day, a clock reset to 2012.
- **On-device suites** (`scripts/screenshots.sh calendar,top3`): first open, a good and a bad
  calendar, every view, paging, offline refresh; writing, ticking, and the next morning.

## Today on the sleep screen
A Kobo spends most of its life asleep, showing one picture. That picture is the calmest
dashboard in the house, so Afterword puts the day on it.

| Problem | Decision |
|---|---|
| KOReader gives plugins no warning before it sleeps | Afterword **wraps KOReader's sleep-screen setup** and draws the page just before it appears |
| Drawing a full-screen picture at every sleep is slow | The page has a **key made of everything drawn**; the picture is drawn only when the key changes (a tick, a new event, the evening switch) |
| At night, "today" is the wrong question | **From 6 pm the page looks at tomorrow**: tomorrow's date and events, tonight's reading, and the Top 3 items still to do ("carries to tomorrow") |
| A busy day doesn't fit | Sections give way in order, and a cut list ends with **"+ 3 more"**, never silently |
| Changing someone's sleep screen | It uses KOReader's own "custom image" mode, and **"stop using it" puts back the sleep screen that was there before** |
| An unset clock (a flat battery restarts in 2012) | The page says so instead of showing 2012's date |

Measures: `tests/test_today.lua` (sections, the evening switch, the redraw key);
`scripts/screenshots.sh calendar,top3,today` checks the switch on and off, no redraw when nothing
changed, a redraw from KOReader's own sleep-screen setup after a tick, and saves the morning and
evening pictures.
