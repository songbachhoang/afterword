# Product notes 04: The family calendar and Top 3 today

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
