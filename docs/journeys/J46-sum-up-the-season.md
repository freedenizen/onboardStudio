# J46 Sum up the season
*Source: #355 — at the end of a year the driver had the logbook's rows and no page that said what
happened: how many days and laps, how far, which bests fell, which corner improved most, what is
still planned.*

1. **Window ▸ Logbook**, switch the toolbar's view to **Season**; pick the **Year** (newest first)
   and, with more than one car, the **Car**.
2. The page: track days, sessions, laps and kilometres; personal bests set; the best at each
   circuit with its date, car and visits (track days, #426), starred when it was a new personal
   best; a chart of every circuit's best lap of each track day, the visits evenly spaced and each
   under its own date (#790); the most improved and the most
   costly corner against the track day before; and the plans still open at the circuits visited.
3. **Export as PDF…** writes the page for printing; **Export Card…** writes a 1080 × 1920 picture
   of the title and the headline lines, the Social template's shape, to post.
4. The page follows the sidebar (#758): a year there is the page's year, a car its car, a circuit
   limits the page to that circuit — *Season 2026 at Sonoma Raceway*, in the heading, the PDF and
   the card — and a track day to the day's circuit in its year. **All Sessions** is the whole year.
   With a year or a car chosen in the sidebar, the page's **Year** and **Car** pop-ups choose there
   too.

Tests: `SeasonUITests.testTheSeasonPageSumsTheYearAndExportsACard`,
`SeasonUITests.testTheSeasonFollowsTheSidebar`. Model: `SeasonSummaryTests`.
