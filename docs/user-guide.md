# Onboard Studio User Guide

Onboard Studio keeps a logbook of your track days, turns the clip of a lap and the data recorded with it
into a video with gauges, a track map, lap timing and anything else you want drawn on top, and
then says where the time went and whether you are getting quicker. This guide follows a track day
round, from the files to the next visit:

| | What you do | Chapter |
| --- | --- | --- |
| 1 | Open the app and find your way | [Getting started](#1-getting-started) |
| 2 | Put a day's sessions, clips and car in the Logbook, in any order, and put mistakes right | [Your track days: the Logbook](#2-your-track-days-the-logbook) |
| 3 | Make a video with overlays | [Making a video](#3-making-a-video) |
| 4 | Find out where the time went, and what to try next time | [Being coached](#4-being-coached) |
| 5 | See whether you are getting quicker | [Your progress](#5-your-progress) |
| 6 | Before going back to a circuit: the plan and your goals | [Before you go back](#6-before-you-go-back) |
| 7 | The next day: bring it in, see how it went, make the new videos | [Coming back](#7-coming-back) |

[Command line](#8-command-line) and [Troubleshooting](#9-troubleshooting) close the guide. It
assumes nothing beyond having a clip from your camera and, ideally, a data log.

## 1. Getting started

![The Logbook at launch: track days, circuits, cars and years in the sidebar, a day's sessions in the table with its header above, the selected session's best lap, what times its laps and its laps with their sector times, with what can be done with it underneath, and the New Video menu in the toolbar](images/logbook.png)

**Launch Onboard Studio** and the **Logbook** opens: every track day you have driven, with its
sessions and clips, and the way into everything else. It is three columns, as Mail is — track
days, circuits and cars on the left, a day's sessions in the middle, the chosen session on the
right.

The first time, the Logbook shows a three-step tour of its sidebar, its sessions and the session's
detail (**Help ▸ Take the Tour** repeats it while the Logbook is in front). Each card sits beside
the part of the window it is about, with an arrow towards it — in an empty Logbook the sessions
card sits where the list will be — and leaves the Getting Started list and the empty Logbook's
buttons in view; **Skip** ends the tour on any card but the last, which has **Done** alone. The tour ends by itself
when you drop files on the window or begin a day. While no session is
chosen, the detail column holds the Logbook's **Getting Started**: add a track day's files, say
what was driven, line the clips up with the data, make a video of a session, be coached through a
lap, see how you are getting on — each ticked as you do it, with a button that does or shows it. **Choose the Newest Session with
Laps** and **Coach the Newest Session with Laps** act on the newest session that has a complete lap,
passing over a camera's own recording made with no logger running, and, of those, on the newest
whose GPS is good enough for advice corner by corner — any not rated **Poor**
([How good a session's GPS is](#how-good-a-sessions-gps-is), by your thresholds) — or on the newest
with a complete lap when none is; each button's help tag says so. They are dimmed until there is
one. Lining the clips up is ticked once every clip that goes with a session has a place in it, which
the clocks of the camera and the logger usually see to; **Line Up a Clip…** opens the newest that has
none ([Line a clip up with its data](#line-a-clip-up-with-its-data)). Making a video is ticked once one made from a session has been saved or
exported. Coaching is ticked once it has been opened on a session with a complete lap, with
**Coach…** in the Logbook or **Session ▸ Coach…** on a video with a data file; opened on a
session with none, it says *No Complete Laps* and the step stays. With every step done the list
says so in a last line and stays until you **Hide** it; **Help ▸ Show Getting Started** brings it
back, finished or not.

Untick *Open the Logbook at launch* in **Settings ▸ Logbook** to start on a blank video instead;
**Window ▸ Logbook** (⌃⌘L) brings it back. While it is open it is also listed by name at the foot
of the **Window** menu with the other open windows, so a video in front of it never hides it;
Coaching, Replay, Analysis and the app's other windows are listed there too while they are open. **Help ▸ Open the Sample Video** opens a short clip
with a synthetic log if you just want to poke around, and **Help ▸ Keyboard Shortcuts** lists every
key the app has ([The menu bar and the keyboard](#the-menu-bar-and-the-keyboard)).

**Coming back to it.** The Logbook opens where you left it: on the day, circuit, car or year
chosen in the sidebar, in the view it was showing (Sessions, Trends, Season or Analysis), with the
session that was selected selected again. That holds at every launch and when the window is closed
and opened again. Something that has since been removed gives way to All Sessions.

Videos follow the Mac's own setting, as documents do in Pages: with **System Settings ▸ Desktop &
Dock ▸ Close windows when quitting an application** turned off, the videos that were open when
you quit reopen at the next launch; with it on, which is how a Mac is set to begin with, they do
not, and are in **File ▸ Open Recent**. Either way a video with changes you have not saved asks
about them before the app quits.

### From a track day to a video

1. **Begin the day.** **New Track Day…** in the toolbar (⌥⌘N): the date, the circuit, the car.
   ([Starting a day](#starting-a-day))
2. **Add its files.** **Add Files…**, or drop the logger's files and the camera's clips on the
   Logbook — a whole day's folder too. Each session is read, its laps timed and its circuit
   recognised, and each clip is matched to the session it filmed by the camera's clock. The sheet
   says what happened to every file, and how the day went against your last visit.
   ([Adding a day's files](#adding-a-days-files))
3. **Say what was driven** if the sheet asks: on a first import there is no car to take it from.
4. **Choose a session** in the table. Its detail lists its laps with their sector times and
   speeds, the best of each marked, its clips, and at its foot what can be done with it.
5. **New Video** — the button at the foot of the detail, or the toolbar's menu, which names the
   session it will use — opens a video with the session's data, its clips and gauges already
   laid out, lined up as the Logbook has them.
   ([Making a video](#3-making-a-video))
6. **Play** (Space) and scrub the timeline to check that the gauges follow the picture; if they
   lead or lag, press **Sync**: it opens the clip in the Logbook, where you move it into place and
   the video follows ([A video follows the Logbook](#a-video-follows-the-logbook)).
7. **Export Video…** (**Video ▸ Export Video…**, **⌘E**, or **Export** in the toolbar). Pick a
   range — your best lap is one choice — and a preset (1080p, 4K, vertical…), and press Export. **Upload to YouTube…** appears when it is done.

Then **Coach…** on the same session says where the time went ([Being coached](#4-being-coached)).

### Starting from files instead

The Logbook toolbar's **New Video** menu offers a **Blank Video**, a video **from a
template** (gauges already laid out, which attach themselves to the clip and data files you add
next), **Open Video…** and the sample video. While a session is selected that menu's videos
are made from the session, and **New Video Without a Session** is the empty one. **File ▸ Open
Recent** has your recent videos. A new video opens with a welcome panel and, the first time, a
three-step tour (**Help ▸ Take the Tour** repeats it). Files can be dropped anywhere in the window.
A folder is not taken apart there — the status line says so: drop the files inside it, or enter
the folder in the Logbook, which is what takes a day's folder whole. A data file added to a video
goes into the Logbook as well, and a second one is asked about: another logger of the same session,
or a session of its own ([A second logger's file](#a-second-loggers-file)). Then, in the
video:

1. **Add the clip** (the big button, **⌘I**, or drop it in). If the file is the first chapter of
   a GoPro recording (`GX010037.MP4`, `GX020037.MP4`, …) Onboard Studio joins the following chapters
   so they play as one continuous clip. Add a second recording the same way and it gets its own
   lane, starting where the previous clip ends, with the pause between the two recordings kept
   (read from the camera's clock) so one data log stays lined up across both. Each recording has
   its own bar and its own row in the sidebar, so you can move, trim and rename it on its own. A
   file that is already in the video is not added twice. For a second camera to show picture-in-picture use **Video ▸ Add
   Camera…** (**⇧⌘I**), which opens a new lane.
2. **Add the data.** Either **Add Data File…** (**⇧⌘D**) with a RaceChrono export, GPX, FIT, CSV
   or similar, or, for a GoPro clip, select the clip and press **Use Embedded GPS** to use the
   GPS, accelerometer and gyro the camera recorded. A DJI or Garmin log next to the clip appears as
   **Use Sidecar Data**. A long log takes some seconds to read: while it does, a line across the
   foot of the timeline says *Reading* and the file's name, and the gauges fill in when it is done.
   A data file the video already has is not added twice either: the status line says *The
   video already has* and the file's name, and its input is chosen in the sidebar.
3. **Line the data up with the clip.** Onboard Studio does this by itself the moment a data file
   is added to a video that has a clip, and the status line says how. When the log has a clock
   (RaceChrono, GPX, FIT, DJI…) and the camera's clock puts the clip inside the log, the two
   clocks line them up, and the status line says which clock was used. If the camera's clock is
   wrong — a GoPro with no GPS fix whose clock was never set reads days off — the clocks put the
   clip outside the log, so Onboard Studio says how far apart they are and matches the clip's
   sound (or the movement in the picture) against the log's speed instead. You can run that match
   yourself: select the data input and press **Auto-Sync by Motion**, or use **Synchronize with
   Clip…** for the manual panel. Once the match is made the status line says one of these:
   - *Lined up the clip and the data by the clip's sound and the car's speed: a good match.* The
     match stands clear of every other place the log could go.
   - *…, but the match is weak: check it with Synchronize with Clip…* Another place along the log
     fits almost as well — the next lap, or a session that is not this clip's. Play a braking
     point and look.
   - *…: a good match, though the camera's clock puts the clip 2 hours after the log ends.* The
     match is good, and a clock someone sets — the file's creation time, a camera's own clock —
     disagrees with it: usually that clock is wrong.
   - *By the clip's GPS clock this file was recorded 2 hours before the clip: is it this clip's
     data?* A GoPro's GPS clock is right to the second, so when it puts the clip ten minutes or
     more from the log, the file is the one in doubt. Sound and movement alone cannot always tell
     two sessions of the same car at the same circuit apart — they can sound alike lap for lap —
     which is why the clock is asked. The sentence adds *which the Logbook has as a clip of …*
     when the Logbook keeps the clip with another session.
   - *This file was recorded 2 hours before the clip, which the Logbook has as a clip of …: is it
     this clip's data?* The clocks are far apart and the Logbook keeps the clip with another
     session, so the file is probably another session's.

   After either question the file is lined up for now, but never called a good match: **Edit ▸
   Undo Line Up Data from Another Session** takes the line-up back, and **Add Data File…** adds the
   right one.

   Adding a data file is one step of **Edit ▸ Undo**, *Undo Add Data*, with everything Onboard
   Studio does to it by itself once it has read it: the line-up, the laps, the sectors and the turn
   names of its session in the Logbook, the details it fills in, the gauges that take its
   channels. One Undo takes the file out with all of it, and **Edit ▸ Redo** puts it all back. A
   clip dropped with the file is part of the same step, except its crop to fill the frame, which
   comes after it as **Undo Fill the Frame**. The line-up that asks whether the file is the clip's
   stays a step of its own too, so that Undo can take back just that. If you change something else
   or save before the file has been read, what follows is a step of its own after all, named for
   what it did. **Auto-Sync by Motion** pressed later, or a definition applied by hand,
   is always a step of its own.
4. **Add gauges.** **Video ▸ Apply Template ▸ Classic Dash** gives a speedometer, tachometer,
   track map, g-force plot and lap timer at once; **Add Object** adds them one by one. Drag objects
   on the preview to move them, drag the handles to resize, and tune them in the inspector on the
   right.
5. **Play** (space) and scrub the timeline to check that the gauges follow the picture. If they
   lead or lag, open **Sync** and nudge — the panel sits under the preview, so the picture stays
   visible and scrubbable while you work.
6. **Export Video…** (**⌘E**, or **Export** in the toolbar). Pick a range first (whole video, a time span, your best lap or any run
   of laps), then a preset (1080p, 4K, vertical…), and press Export. **Upload to YouTube…** appears
   when it is done.

As soon as a video has a file in it, a bar above the preview says the next of these steps —
*Next step: Add gauges* — with the button that does it (*Apply the Classic Dash Template*), and
**Show All Steps** brings up the whole **Getting Started** checklist, first in the video's
inspector. Export is ticked once the video has been exported, and stays ticked: the
video remembers the export once it is saved, so opening it again does not ask for the export as
the next step. The bar's ✕ hides it
and the checklist, in videos and in the Logbook; **Help ▸ Show Getting Started** brings them
back. In a low window the bar cuts its words short; rest the pointer on them to read the rest.

**Gauges with nothing to draw.** A template lays out its gauges whole, whatever the data file has.
When the file has no channel for some of them — no RPM, gear or G from a camera's or a phone's GPS,
or a file whose engine channels are known only by numbers — the step before Export says so: *Give 3
gauges their data*, naming them. **Map Attributes…** opens the window where one of the file's
columns is said to be what a gauge reads ([Attributes](#attributes-what-your-channels-mean)); **Remove Them** takes those gauges out of
the video, and **Edit ▸ Undo** brings them back. A gauge you have hidden is not counted. Until one
or the other is done, the step stays ahead of Export, in the bar and in the checklist. When the gauge
waiting is a G plot and the file has the logger's own accelerometer axes, the step says to map those
axes rather than to name numbered channels.

A G plot with one of its two axes mapped draws, but not the car: until the other is mapped too, the
step before Export is *Give 1 G plot its other axis*, saying which — *G draws one axis only. In Map
Attributes, map the accelerometer axis along the car to Longitudinal G.* Its **Map Attributes…**
opens the window on that attribute's row. Such a plot is not offered for removal: it has something
to draw.

**This guide is in the app.** **Help ▸ Onboard Studio Help** (⌘?) opens it in Help Viewer, with
no network needed, and a button that offers help with one thing — *How to Install Gyroflow* —
opens it at that topic. Type in the Help menu's search field and the guide's topics are listed
under the menu commands it finds. **Supported Data Formats** and **YouTube Upload Setup** open
their pages on the web; **Developer Reference** holds the two that are for someone writing a
script or reading the file a video is kept in, not for making a video.

## 2. Your track days: the Logbook

The app keeps a **logbook** of your track days and the sessions driven on them — which file, where
and when it was driven, the car, every lap's time, the best, optimal and fastest rolling lap —
separately from any video, in one small file per day and per session beside the saved tracks,
and never uploaded. The car, the sessions and the clips can go in in whatever order suits you,
and everything in it can be put right afterwards.

### The window

The window shows it all in three columns, as Mail does: a sidebar of track days (under their year
when there is more than one, the year of the day you have chosen open; each is its date with the
circuit beneath, so two days on one date read apart), circuits (ending with **No circuit** when
some sessions name none), cars and years with how many sessions each; a table of sessions (a
personal-best star, the date and time it was driven, its number on the day, its best lap, then
circuit, car, laps, optimal and fastest rolling lap, so the window at its first size shows the best
lap without scrolling) sortable by any column and narrowed by the search field; and,
for the selected session, its numbers, every lap with the best marked, the notes, the videos made
from it and where the file is.

In the **PB** column a filled star marks a session that holds the personal best at its circuit now,
overall or in its car, and a hollow star one that was a personal best when it was driven and has
since been beaten; a session with neither has no star. The detail's **Car**, **Driver** and
**Configuration** fields say what was driven and where: a configuration is a layout of the
circuit, such as its club course, and each one counts as a circuit of its own
([Configurations](#configurations-a-circuits-layouts)). The column's heading and the field's name say
the same under the pointer.

**Session** is the session's number on its track day: 1 for the first driven, then 2, 3 and on, by
the date and time each began, as its file gives them — on a day put together from files of other
dates, that is the order the Date column sorts the day in too. A session whose file gives no time comes before the day's timed ones, in the
order it was added. The day's whole list is counted, whatever the search or the sidebar shows, and
every session counts, even one whose laps were all left out. Move a session to another day, or
remove one, and the numbers close up: they are always the day as it is now. The pop-up beside a
day's clips names the sessions by the same numbers, and the selected session's detail says *Session
3 of 9*. Sorting by the column sorts by day, then number, so a list of several days keeps each day
together.

The session stays beside **Trends** and the **Season** too, and the column says **No Session
Selected** when none is. A search that finds nothing says so, and the detail is of a session the
sidebar and the search let through: choose another day, or search it away, and the detail goes with
it. The toolbar follows the columns: the view, **New Track Day**, **Add Files** and **Export or
Import** over the sessions, **New Video** and the search field over the session, however wide you
drag it.

### Starting a day

A day begins before its files do. **New Track Day…** in the toolbar (or **File ▸ New Track Day…**,
⌥⌘N): the date, the circuit (search the catalogue, or keep a name as typed), the car, the driver,
the weather and the surface, and notes. **Create** puts the day under **Track Days** in the sidebar
and shows it above an empty table, with the car and driver as fields in its header and
**Conditions and Notes** folded under it. A day can stay empty until its files come.

The header's **Circuit** row says where the day was driven, and it can be set or corrected after
the day exists: search the catalogue, pick a name you typed before, or keep what you type. A session
whose trace is recognised nowhere and whose file names no track has no circuit: such sessions are
gathered in the sidebar under **No circuit** rather than each under a circuit named after its file,
show a dash in the table's **Circuit** column, and have no personal best or Trends until their day
is named. A session whose file gives no date shows the date of the day it is on. Naming the day names every session on
it that had none; a session that says where it was keeps its own. A session with no circuit that is
added to a named day, or lands on one by its date, takes that day's.

### Adding a day's files

**Add Files…**, or drop the logger's files and camera clips on the window — while they are over it
the window is outlined and says where they will go — and each goes on that day with its car, driver
and conditions to begin with; the sheet says what happened to each file in plain words. A file that
carries no date goes on the day its file is dated, not the day you added it.

A file that is not from that day is not put on it unasked. If a file is dated another day, or was
recorded at another circuit than the day's, the sheet adds the files that could be the day's and
then stops: it says how many are not from the day — naming the file when there is one — and lists
each first, with what is different, above the lines of the files it added. **Put on Their Own
Days**, the button Return presses here, files each where its own date and circuit say, as **Add Files…** does when no day
is chosen; **Add to This Day** puts them on the day you chose anyway, which is the answer when a
logger's or a camera's clock was wrong; **Leave Them Out** adds none of them. A file with no date of
its own goes on the day, and one in which no circuit was recognised takes the day's — its line says
so. A day whose circuit you typed, rather than chose from the catalogue, is compared by date alone.

**Put on Their Own Days** then asks about a file dated unlike the rest, as adding with no day chosen
does (below): when the files are another day's and one of them is dated a third day, the sheet stops
again — *1 of these 4 files is not from* the day the others went on — with **Add to That Day**,
**Put on Its Own Day** and **Leave It Out**. It asks that once. When nothing went on the day you
chose — the files went on their own days, or were all in the logbook already — the sheet's title
says **Add Files to Logbook** rather than naming it, and the report's first line says where the
sessions went.

The circuit is recognised, the date read from the file, and a file already in the logbook is
skipped, whatever it is called now. So is a session the logbook already has from another file:
RaceChrono exports one session as CSV v2, CSV v3 and `.rcz`, and a folder holding more than one of
them is still one session — the sheet's line names the file the logbook has it from. A video this
app exported from one of the sessions is left out, and the sheet says so: it is the finished
overlay, not a recording.

A RaceChrono session that was stopped after each outing and resumed for the next is one `.rcz`
archive, and one session in the logbook with the laps of every outing: the best lap is the day's,
and the distance is all of them together. The lap you were on each time you stopped the session was
never finished, and is listed as an unfinished lap. Timed from a start/finish line instead of the
file's own laps, it is the same: no lap runs from one outing into the next. An earlier version read
the first outing alone and listed the later laps as partial, with no sector times; a session added
by one keeps those laps, so choose **Remove from Logbook** and add its file again to have the whole
day.

RaceChrono's CSV export of such a session reads the same: the lap you were on at each stop is an
unfinished lap and the laps either side of it are whole. Laps are numbered on from the last outing's,
even if the export begins again. An earlier version timed that lap on through
the paddock to your next crossing of the line, and could take it for the best lap and every real one
for a partial. A session added by one keeps those laps too, until you remove it and add its file again.

**Add Files…** with no day chosen (or **File ▸ Add Files to Logbook…**) takes a whole day's folders
at once: each file goes on the day its date and circuit say, made if need be, and the sheet's line
says which. Files added with no day chosen take the car of an earlier session at the same circuit,
or the car of the day they go on when it names one.

One file dated away from the rest is asked about here too. When the other dated files are all from
one day and a file is dated another — a recording from a camera whose clock was wrong, most often —
the sheet adds the rest, then stops: *1 of these 12 files is not from* that day, and the file's name,
with its line first in the list and its own date in it. **Add to That Day**, the button Return
presses, puts it on the day the other files went on; **Put on Its Own Day** files it by its own date,
as before; **Leave It Out**, or Escape, adds nothing for it. Until you answer, nothing is in the logbook for that file and
no track day is made for it. It is asked only when there is one day it could belong to: folders
holding several days' files are filed day by day unasked, and so is a file dated a track day the
logbook already has. `onboard logbook add` cannot ask, and files each by its own date.

A recording added to a day although its clock says another — **Add to That Day** or **Add to This
Day** — still goes with a session of the day that its clock overlaps: a folder from another day put
on this one keeps each recording with its own session. One whose clock overlaps no session of the
day is taken to have been wrong, as you have said. If one session of the day has no clip yet, that
recording goes with that session, and its line says so: *its clock said another day,
so it goes with the one session of this day that had no clip*. If more than one session has none,
or every session has its clip already, it is kept on the day without a session — its line says how
many have none — and you assign it under **Clips** on the day. Either way it is not read as a session
of its own. A day with no session from a logger, filmed by a camera alone, still gets its sessions
from the recordings. Coaching, the **Data** view's picture and **Find Traffic in Clips** line such a
recording up with its session by its sound and movement, as they do a clip you give a session
yourself (see [the day's clips](#the-days-clips)).

### What the import says

While the files are read, the sheet says which one of how many it is on (*Reading 3 of 15*), with a
bar that fills; a camera's recording in several chapters counts as one. A recording during which no
logger session was running is read through for its own GPS, which takes a while for a long one: the
sheet says so (*no session was logged during GX010001.MP4, so its own GPS is read*) and the bar
only says it is busy. It does the same at the end, while files that waited for others of their date
are put on their days. Files already in the logbook are known at once, a recording by its first
part, so adding a day that is already in says *Nothing new was added* in about the time it takes to
list the files.

You need not wait for it. **Continue in Background** puts the sheet away and the files go on being
read: a bar along the foot of the Logbook's sessions says which file of how many, and **Show
Progress** there brings the sheet back. When the files are in, the sheet comes back by itself with
its report — or with its question, if some files are from another day — on the window you added
them from. If another sheet is open on that window just then, the report waits for it to go, and
the bar says *The files are in the logbook* with **Show Report**. Files added while others are
still being read wait their turn.

**Stopping the reading.** To stop or cancel adding files part of the way, press **Stop**, beside
**Continue in Background** on the sheet and in the Logbook's bar. It ends the reading
once the file in hand is read: what was added stays in the logbook, and the report comes up as usual,
its first line saying how many of the files were read before it stopped (*Stopped after 3 of 20
files.*) and ending with how to finish: add the same files again to add the rest, and what is in
already is not added twice. The files not reached are not listed. Stopped during the last file, the
reading has read them all, and the report says so (*Stopped after all 20 files were read: nothing
was skipped.*). **Edit ▸ Undo Add Files** still
takes back what was added. Files waiting their turn behind another import can
be stopped before any is read. While the first files go into an empty logbook, the Logbook's list
says they are being read — which file of how many — rather than that there are no track days.

When the files are in, its first line counts what was added: *9 sessions added, 3 of them from
camera recordings with no logger session, 9 clips added, 2 sessions already in the logbook*. The
sessions counted are the rows the Logbook then shows, so a recording that was read as a session of
its own (see [the day's clips](#the-days-clips)) is one of them, and its line in the list says so.
Clips added are counted apart from clips that were on their day already. A folder added a second
time says so in a sentence of its own: *Nothing new was added: 9 sessions and 7 clips were already in
the logbook.*, and the video window's status line says nothing new was added. A recording's line
names the session it goes with, with the time that session began, which is what tells two sessions
of one day apart, and ends with how the two are lined up:

- *lined up by the camera's clock (GoPro GPS clock)* — the clock is named, because they are not equally
  good: a GPS clock is right to the second, and a file's creation time is only as good as the time set
  on the camera. *By the file's date, as the camera kept no clock* is the least sure of them.
- *lined up by the clip's sound and movement* — for a recording already in the logbook whose clock did
  not place it (see [the day's clips](#the-days-clips)).
- *not lined up with it yet: its sound and movement are matched when you first watch it* — the camera's
  clock does not put the recording in the session. Nothing is matched while the files are added.
- *its own GPS is the session's data, so there is nothing to line up* — the recording was read as a
  session of its own.

A file that could not be read says why, in words: an empty clip file is said to
be empty, and to copy it from the camera's card again; a logger's file that is damaged or cut short
is said to be, and to export it again from the logger.

The sheet then says how the day went at each circuit: the day's best lap against
your last visit there (*1:42.31, 0.84 s quicker than your last visit (12 Oct) — a personal best*),
or that this was your first visit. An older day added after newer ones is compared with the visit
before it. Files that bring a day already in the logbook no complete lap — the rest of a stopped
reading that held only clips, or a damaged file read as a session with no laps — say nothing of
the day: its line was said when its laps went in. It says too which of your [goals](#goals) the new sessions reached, or how much closer
they came. **Show Trends** beside **Done** opens that circuit's Trends in the Logbook, the circuit
chosen in the sidebar. After a first session somewhere, or files from several circuits at once, it
is **Show Season** instead. Sessions that name no circuit are not counted as a visit anywhere, so
they get no line. A session whose file gives no date — a camera clip with no clock, read as a
session of its own — counts on the day it is on: in the circuit's visits and its last visit, in
Trends, in the Season and under its year in the sidebar. It is not a visit of its own on the day
you added it.

On a first import there is no earlier session and no day's car to take a car from, so the sheet
says no car is set for the new day (or *the 3 new days*) and asks what was driven: type it, or pick
one the logbook knows from the menu beside the field, and **Set Car** puts it on those days and
their sessions. A car typed there and not set is set when you close the sheet.

Beside each file that became a session is a **Map Attributes…** button, for a logger whose channels
have no names or the wrong ones ([Attributes](#attributes-what-your-channels-mean)). Set the car first,
and what you map is for every session in it.

### The day's clips

The camera's clips live on the day too. Each recording added — GoPro chapters joined — is listed
under **Clips** in the day's header with when it started and how long it ran, and is matched to the
session it goes with by the camera's clock (a GoPro's GPS clock, else the file's date)
against the log's; a clip that overlaps no session says so, and the pop-up beside it lets you say
whose it is. Once every clip has its session the list folds into one line — *Clips  9 clips, each
with its session* — so the day's sessions are in view under the header; click the line, the word
*Clips* as well as its arrow, to open it (with the keyboard, Tab to it and press Space). While a clip
is waiting for a session the list is open. Open, each clip's pop-up shows its session whole — the
time it began is what tells two apart — with the camera's times under the clip's name, and past a
handful of clips the list scrolls within itself, so the sessions under it stay in view. A clip with GPS in it and no session of its own is entered as a session as well — unless it is
too short to hold a lap: a recording of under 30 seconds that times no lap, such as a moment on
the grid or in the pit lane, stays a clip on the day, waiting for you to give it to a session, and
is not counted among the day's sessions. Its line in the report says so. A
session's detail lists its clips under **Clips**, and they go into a New Video with it.

A clip you give to a session yourself whose camera clock was wrong, or one that went with the day's
one session without a clip when you added it to a day its clock did not say, is lined up with that
session from the sound and the movement of its clip, matched against the log's speed — as a
video's **Auto-Sync by Motion** does — so **Coaching**'s **Watch**, the **Data** view's picture and **Find
Traffic in Clips** show it at the right moment. When you add its files again, their report says how
each recording is lined up ([What the import says](#what-the-import-says)). That happens in the background, once: while it
runs, **Watch** says it is lining the clip up with the session; once it is done, the corner plays.
The camera's own clock is left as it was. When the clip cannot be lined up with confidence —
a clip with little engine sound or movement, or one that is not of that session — **Watch** says so
rather than show it at the wrong moment: choose **Line Up…** there and move the clip into place
([Line a clip up with its data](#line-a-clip-up-with-its-data)). When the clip's file cannot be found, put it back and choose
**Try Again**. Giving the clip to another session, or to **Not assigned**, forgets where it was
lined up.

**A recording that became a session of its own.** A camera recording whose clock was wrong and
that was filed by its own date (**Put on Its Own Day**, or an earlier version's **Add to That
Day**) is a session of its own: a row in the table read from the camera's GPS, while the session it
filmed has no clip. To give it to its session:

1. If it is on another day, select its session and choose **Session ▸ Move to Day** with the day it
   was filmed on, or drag it onto that day in the sidebar. Its clip goes with it.
2. Under **Clips** in that day's header, choose the session it filmed in the clip's pop-up. The
   recording is then that session's clip, and is lined up with it as above.
3. The recording's own session is left behind with no clip. Select it and choose **Remove from
   Logbook** (⌘⌫): the clip stays on the day with the session you gave it.

Each step is one ⌘Z, and the day you moved it from stays, empty, until you remove it with the trash
button in its header.

### Line a clip up with its data

Under **Clips** in a session's detail, each clip says how it was lined up with the session: *Lined up
by the camera's clock (GoPro GPS clock)*, *Lined up by the file's date, as the camera kept no clock*,
*Lined up by the clip's sound and movement*, *Lined up by hand*, or *Not lined up with it yet*. To see
whether it is right, or to correct it, choose **Line Up…** beside the clip, or **Session ▸ Line Up Clip
with Data…**. The session's laps open under **Analysis**, on laps the clip shows, with the clip's
picture, the traces and the map in view together and the line-up controls under the picture.

1. Put the cursor on something you can see in both: a click on a trace, on the spot where the speed
   starts to fall for a braking point. While you line a clip up the cursor stays where you click
   rather than following the pointer, so the picture stands still while you reach for the buttons.
2. If the car in the picture has not got there yet, the picture is behind the data: press **Earlier**.
   If it is past it, press **Later**. Each row has **1 s**, **0.1 s** and **1 Frame**, a frame of that clip's
   own frame rate. The picture moves with each press, and so does the line that says where the clip
   starts: *Starts 1:40.000 into the session*.
3. Play it and look at another corner. **Done** puts the controls away.

There is nothing to save: each press is kept as you make it, and each is one step of **Edit ▸
Undo**: *Nudge Clip* for the steps, *Line Up Clip* for a match or a clip placed at the session's
start, *Clear Line-Up* for that. The same buttons are in the menu bar, under **Session ▸ Clip
Line-Up**. A clip the camera's clock had placed is *Lined up by hand* from the first press on, and
stays where you put it; **Clear Line-Up** takes your line-up away, and the line above the buttons
says what the clip goes back to, such as the camera's clock.

- **A clip that nothing has placed** has **Place at Session Start** in place of the steps: it starts the
  clip where the session starts, to move from there.
- **Match Sound and Movement** lines the clip up from its sound, or the movement in its picture, and the
  car's speed, whatever the camera's clock says, and says how good the match is. A weak match is
  applied with a warning: look at a braking point, and Undo takes it back. When nothing matches, the
  clip stays where it was. What it finds counts as set by hand, so the clock does not overrule it.
- **When the place at the cursor is not in the clip**, the picture says *The clip does not show this
  place.* When a move takes the clip off the laps on show, the laps change to ones it shows. Laps
  you tick that the clip does not show stay as you ticked them, so you can move the clip onto them.
- **When the clip's file is not where it was**, **1 Frame** and **Match Sound and Movement** are
  dimmed, as both are read from the file; the steps of a second and a tenth still work. Put the file
  back, and they are there again when you return to Onboard Studio.
- **A session with several clips** has a pop-up of them; each is lined up on its own. A recording of
  several chapters is one clip and moves whole.
- **A session with no clip** says so, and **Show the Day** goes to where one is given to it.

**Coaching**'s **Watch**, the **Data** view's picture, **Find Traffic in Clips** and the picture in
**Start/Finish and Sectors…** use the same line-up, and so does a video made from the session: move the
clip here and the video moves with it ([A video follows the Logbook](#a-video-follows-the-logbook)). A
video made before this version keeps the line-up it was saved with until you ask it to follow.

### Conditions and notes

Under **Conditions** in the detail, note the weather, the surface (dry, damp, wet, drying, greasy),
the air temperature, the tyres, what was changed on the car under **Changes**, and anything else
under **Notes**: pickers and the temperature are kept as soon as set, text on Return or when you
leave the field — choosing another session or day leaves it too, and what you typed is kept for the
one you typed it for, a step of **Edit ▸ Undo** like any other; the table's Conditions column shows "Sunny · Dry · 24 °C · RE-71RS · Base" with
only what you filled in, and the search finds it. Nothing is required.

The air is typed and shown in °C or °F, and a season's distance in kilometres or miles:
**Settings ▸ Units ▸ Temperature** and **▸ Distance**. Each starts as *Automatic*, which is your
Mac's region (the picker says which: *Automatic (°F)*), and changing either changes only how the
Logbook reads, not what it holds. A change shows at once in what is on screen — a session's
detail and its Grip line, the day's header, the car's card, the table and the Season — without
choosing another session. Short distances — a braking point, a GPS error — stay metres or
feet with the speed. A logbook exported as Markdown writes the air in your unit; as CSV it is
always °C, so a spreadsheet's column means one thing.

### The weather, looked up

A session added to the Logbook has its **weather**, **surface** and **air temperature** filled in
from the weather where and when it was driven, when you have not noted them yourself. Rain in every
hour of the session is *Rain*, in some of them *Mixed*, and otherwise the cloud says *Sunny*,
*Cloudy* or *Overcast*. The surface is a suggestion: *Wet* after rain during the session, *Damp*
after a little or after rain in the six hours before, else *Dry*. Under Conditions a line says which
fields were looked up; change any of them and it is yours. What you noted is never replaced.

The sessions already in the Logbook before this was added are offered once, above the table:
**Fill In Weather** fills in every one that has weather, surface or air empty, as one step of
**Edit ▸ Undo**; **Not Now** leaves them. **Fill In Weather** on a session's right-click menu or the
**Session** menu does the same for the sessions selected, whenever you like.

The weather is one of the two things the app looks up for you, the other being
[a circuit's aerial photo](#the-circuit-from-above). Here is exactly what leaves your Mac for it: the
circuit's position rounded to about 10 km, and the session's dates, sent to
[Open-Meteo](https://open-meteo.com/) (weather data by Open-Meteo.com, CC BY 4.0). Nothing about
you, the car, the laps or the files is sent. Turn it off in **Settings ▸ Logbook** with *Look up
the weather for sessions added to the logbook*; Fill In Weather still asks when you choose it.

### The circuit from above

A circuit the app knows gets an **aerial photo** the first time a session there is added to the Logbook, or
replayed, in the countries whose public mapping agency gives its photos away:
[the list](#where-the-photos-come-from) is below. [Replay](#replay-your-laps-in-3d) lays it under the road as its ground, and [the track's edges](#the-tracks-edges) are read off it. The photos
are taken from aircraft, and a pixel is about 60 cm, or more for a long circuit and where the agency has nothing finer. The circuit's card in the Logbook says whose you have, in
the words its licence asks for: *Aerial photo: USGS NAIP, 2022*, with the year it was taken in, or *Aerial
photo: LGL-BW (2026), dl-de/by-2-0, www.lgl-bw.de*, where the year is the one the app fetched it in.

What leaves your Mac is a box around the circuit, sent to the agency of the circuit's country and to nobody
else. It is the area your laps covered with 150 m added on every side, then rounded outward to about 100 m: the
area the track takes up, which says which circuit it is and not how you drove it. No lap times and no positions
along the laps are sent, and nothing about you, the car or the files. Three countries want
[a key of yours](#countries-that-want-a-key) with it, and get nothing until you have entered one. A large photo is asked for in several
pieces, which together are the same box. Austria, Japan and those three keep their photos cut up in squares, which
are about 100 m across for a short circuit and more for a longer one, up to a kilometre or two: those the box
touches are asked for by their numbers, a few at a time, and put together. The photo is then kept on your Mac, and Replay needs no connection for it. It is asked for again only when laps on another
configuration run out of it.

**Germany** has an agency for each state, and the app knows roughly where each state is and not its border. It
asks those the circuit may be in, the likeliest first, until one has the photo, so the box round a German circuit
may be shown to more than one state's agency. **Belgium** is the same with its two halves.

Turn it off in **Settings ▸ Logbook** with *Get aerial photos of circuits*; *Where the photos come from* under it
lists the agencies. **Get Aerial Photo** on the
circuit's card still gets one when you press it. That is also the way for a circuit whose sessions were
all in the Logbook before there were photos, and for one where the photo did not come. Switch the setting
back on, and the photos of circuits whose sessions you added while it was off are fetched too, as the
weather is.

Where the track is comes from your sessions there. The app reads the newest one with a complete lap, and goes on to
the next when that one has no GPS position, as a camera's recording has none when its GPS never got a fix. When none of them
can say, no photo is asked for and the card says why after you press the button: *No session here has a GPS position*,
which another session logged with GPS puts right, or *No session here could be read*, when the files are no longer
where they were.

Where the agency
has no photo the card says *No aerial photo for this area*, and the app asks again after 30 days. Where one of
several had none and another did not answer, the card names the one that did not, *No aerial photo yet: the mapping
agency of Saxony (GeoSN) did not answer*, and the app asks that one again the next time it opens. At a state's
border a photo that shows most of the place is kept meanwhile, and the app tries the other agency again a day later.

In Denmark, Finland and New Zealand the card says *Aerial photos of Denmark need a free key of your own* until there
is one, with the button **Enter Key…**; [below](#countries-that-want-a-key) is how to get one.

In a country with no open photos the card says so, *No open aerial photos for this country (United Kingdom)*, and
where a country has them for a part of it only, *No open aerial photo of this circuit*. Nothing is sent for
such a circuit by itself, and Replay goes on estimating how wide the road is, until you have its edges measured on
[a satellite picture](#circuits-nobody-has-an-open-photo-of) on an account of your own. Nor is anything sent for a place you named
yourself, for an autocross course, or for laps that were not driven near the circuit they are filed under.

#### Where the photos come from

| Circuits in | Who is asked | Address | Licence and credit |
|---|---|---|---|
| United States, the 48 states between Canada and Mexico | [US Geological Survey](https://apps.nationalmap.gov/basemap/) | `imagery.nationalmap.gov` | Public domain. Aerial photos: USGS, USDA, The National Map |
| Netherlands | [Kadaster (PDOK)](https://www.pdok.nl/) | `service.pdok.nl` | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). [Beeldmateriaal.nl](https://www.beeldmateriaal.nl/dataroom) |
| Spain | [Instituto Geográfico Nacional](https://www.ign.es/) | `www.ign.es` | CC BY 4.0. PNOA CC-BY 4.0 [scne.es](https://www.scne.es/) |
| France, with Corsica | [IGN](https://www.data.gouv.fr/datasets/bd-ortho-r) | `data.geopf.fr` | [Licence Ouverte 2.0](https://www.etalab.gouv.fr/wp-content/uploads/2018/11/open-licence.pdf). IGN – BD ORTHO |
| Portugal, the mainland | [Direção-Geral do Território](https://www.dgterritorio.gov.pt/) | `cartografia.dgterritorio.gov.pt` | CC BY 4.0. Fonte: Direção-Geral do Território (DGT) |
| Switzerland | [swisstopo](https://www.swisstopo.admin.ch/en/terms-of-use-free-geodata-and-geoservices) | `wms.geo.admin.ch` | Free geodata. ©swisstopo |
| Belgium, Flanders and Brussels | [Digitaal Vlaanderen](https://metadata.vlaanderen.be/srv/api/records/088a9e65-83c7-4154-8078-ac2309bf41a2) | `geo.api.vlaanderen.be` | Free reuse. Bron: Luchtopnamen Digitaal Vlaanderen |
| Belgium, Wallonia | [Service public de Wallonie](https://geodata.wallonie.be/id/dfc9f3a2-adff-4b7f-ab77-8a890c4cabbb) | `geoservices.wallonie.be` | CC BY 4.0. Source : Service public de Wallonie (SPW) - Orthophotos - Vues aériennes les plus récentes |
| Austria | [basemap.at](https://basemap.at/) | `mapsneu.wien.gv.at` | CC BY 4.0. Data source: [basemap.at](https://basemap.at/) |
| Czechia | [ČÚZK](https://geoportal.cuzk.gov.cz/Default.aspx?mode=TextMeta&text=ortofoto_info&side=ortofoto) | `ags.cuzk.gov.cz` | CC BY 4.0. © ČÚZK, Ortofoto České republiky |
| Slovenia | [Geodetska uprava](https://www.e-prostor.gov.si/dostopi/javni-dostop/) | `ipi.eprostor.gov.si` | CC BY 4.0. Geodetska uprava Republike Slovenije, ortofoto, stanje zbirke podatkov (the state of the collection) and the day the app fetched it |
| Estonia | [Land and Spatial Development Board](https://geoportaal.maaruum.ee/) | `teenus.maaamet.ee` | [Its open data licence](https://geoportaal.maaruum.ee/opendata-licence). Orthophoto, Republic of Estonia Land and Spatial Development Board |
| Canada, New Brunswick | [GeoNB](https://www.gnb.ca/en/campaign/geonb/data-catalogue/orthoimagery.html) | `geonb.snb.ca` | Contains information licensed under the [Open Government Licence – New Brunswick](https://www.gnb.ca/en/campaign/geonb/open-government-license.html) |
| Japan | [Geospatial Information Authority (国土地理院)](https://maps.gsi.go.jp/development/ichiran.html) | `cyberjapandata.gsi.go.jp` | [PDL1.0](https://www.gsi.go.jp/kikakuchousei/kikakuchousei40182.html). 地理院タイル（全国最新写真）を加工して作成 (made by processing GSI Tiles) |
| Denmark, with [a key](#countries-that-want-a-key) | [Datafordeleren](https://datafordeler.dk/dataoversigt/geodanmark-ortofoto/ortofoto-foraar-wmts/) | `wmts.datafordeler.dk` | CC BY 4.0. GeoDanmark-ortofoto, GeoDanmark and Klimadatastyrelsen |
| Finland, with a key | [National Land Survey](https://www.maanmittauslaitos.fi/en/opendata-licence-cc40) | `avoin-karttakuva.maanmittauslaitos.fi` | CC BY 4.0. Contains data from the National Land Survey of Finland Orthophoto and the day the app fetched it |
| New Zealand, with a key | [Toitū Te Whenua (LINZ)](https://www.linz.govt.nz/products-services/data/licensing-and-using-data/attributing-linz-basemaps-data) | `basemaps.linz.govt.nz` | CC BY 4.0. © LINZ CC BY 4.0 © Imagery Basemap contributors |
| Germany, Baden-Württemberg | [LGL](https://www.lgl-bw.de/) | `owsproxy.lgl-bw.de` | [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0). LGL-BW |
| Germany, Bavaria | [LDBV](https://www.geodaten.bayern.de/) | `geoservices.bayern.de` | CC BY 4.0. Bayerische Vermessungsverwaltung – www.geodaten.bayern.de |
| Germany, Berlin and Brandenburg | [LGB](https://geobasis-bb.de/) | `isk.geobasis-bb.de` | dl-de/by-2-0. © GeoBasis-DE/LGB; © Geoportal Berlin |
| Germany, Hesse | [HVBG](https://hvbg.hessen.de/) | `www.gds-srv.hessen.de` | Free, with no credit asked for |
| Germany, Lower Saxony | [LGLN](https://www.lgln.niedersachsen.de/) | `opendata.lgln.niedersachsen.de` | CC BY 4.0. LGLN |
| Germany, Mecklenburg-Western Pomerania | [LAiV](https://www.laiv-mv.de/) | `www.geodaten-mv.de` | CC BY 4.0. © GeoBasis-DE/M-V |
| Germany, North Rhine-Westphalia | [Geobasis NRW](https://www.bezreg-koeln.nrw.de/geobasis-nrw) | `www.wms.nrw.de` | [dl-de/zero-2-0](https://www.govdata.de/dl-de/zero-2-0), with no credit asked for |
| Germany, Rhineland-Palatinate | [LVermGeo](https://www.lvermgeo.rlp.de/) | `geo4.service24.rlp.de` | dl-de/by-2-0. ©GeoBasis-DE / LVermGeoRP |
| Germany, Saarland | [LVGL](https://www.shop.lvgl.saarland.de/index.php?Itemid=292) | `geoportal.saarland.de` | dl-de/by-2-0. © GeoBasis DE/LVGL-SL |
| Germany, Saxony | [GeoSN](https://www.landesvermessung.sachsen.de/allgemeine-nutzungsbedingungen-8954.html) | `geodienste.sachsen.de` | dl-de/by-2-0. Quelle: GeoSN |
| Germany, Thuringia | [TLBG](https://geoportal.thueringen.de/) | `www.geoproxy.geoportal-th.de` | CC BY 4.0. © GDI-Th |

Schleswig-Holstein, Hamburg, Bremen and Saxony-Anhalt are not in the list yet. A circuit there may still be asked
of a neighbouring state's agency, and the card then says *No aerial photo for this area*. The app shows the
photos as they come, joined where they came in pieces and faded out at the sides under Replay's road. Squares, as
Austria's and Japan's, are drawn on the flat map every web map uses, which stretches the ground from south to north,
so the app also redraws those to its own scale. Austria's photos have the year they were taken printed on them in
small pale figures, over and over: where one lies on the edge of the track, look at that stretch in **Track Edges…**.

#### Countries that want a key

Denmark, Finland and New Zealand give their photos to anybody, but want to know which key a request comes with. A key
is a line of letters and figures you get from the publisher, for nothing. The app cannot get one for you and creates
no account.

| For | What you need | Its pages are in | The key lasts | Good to know |
|---|---|---|---|---|
| Denmark | An account: your e-mail address, name and telephone number, or a MitID | Danish. Signing in is in English | Two years, then you renew it | It can take about 15 minutes before a new key works |
| Finland | An account, with your e-mail address | English or Finnish | Its page names no end | Its free photos have a pixel of about 1.2 m, half as fine as most, so look at the edges measured on one more closely |
| New Zealand | No account | English | 90 days | LINZ gives one that lasts to those who write and ask |

The steps below follow what each publisher's own pages said in December 2026, and a page may have changed since.

**Denmark: [Datafordeleren](https://portal.datafordeler.dk/)**

1. Press **Log ind med E-mail** (log in with e-mail). The other button is for MitID, the Danes' own national sign-in.
2. The next page is in English. The first time, press **Register**, beside *New user?*, and give your e-mail address, your
   name and a telephone number. The country code is Denmark's until you choose another. Tick that you agree to the
   terms and press **Register** again. Then sign in.
3. In Datafordeleren, which is in Danish, press **Opret** (create) to make an *IT-system*. That is its word for whatever
   will use the key. Give it any name, such as Onboard Studio.
4. Open the IT system and press **Opret** under *API-key*. The *OAuth Shared Secret* that may be offered beside it is
   something else and will not do.
5. Copy the key at once, as it may not be shown again, and [paste it in the app](#paste-the-key-in-the-app).
6. If **Check Key** says that the key was refused, wait a quarter of an hour and press it again.

**Finland: [the National Land Survey](https://www.maanmittauslaitos.fi/en/rajapinnat/api-avaimen-ohje)**

1. Open its page of instructions with the link above, in English. The app's own button opens the same page in
   Finnish.
2. Follow **Register in the My Account service**, give your **Email address** and press **Submit**. You are sent a link
   to register with. If the page comes up in Finnish, choose *en* at the top.
3. Go back to the instructions, follow **Log in to the service** with that address, and create a new API key there.
4. Copy the key and [paste it in the app](#paste-the-key-in-the-app). The survey's page speaks of a user name and a
   password: the app sends the key the way it is wanted, so there is nothing else to fill in.

**New Zealand: [LINZ Basemaps](https://basemaps.linz.govt.nz/)**

1. Open the map with the link above. There is nothing to sign up for.
2. Click the menu button **☰** at the top right.
3. Under **Individual API keys**, press the copy button beside **API Key**. The addresses below it, *WMTS* and *XYZ*, are
   not the key.
4. [Paste the key in the app](#paste-the-key-in-the-app). After 90 days it is refused: open the map again and copy the
   new one it has for you.

##### Paste the key in the app

1. Open **Settings ▸ Keys for Aerial Photos**, or press **Enter Key…** on the circuit's card or in **Track
   Edges…**, which takes you to the country's own field. **Get a free key from…** opens the publisher's page.
2. Paste the key and press Return, or **Check Key**. The app asks the publisher for one small thing, with no circuit in it, and
   says beside the field how the key stands.
3. A circuit of a session you have just added gets its photo by itself, if *Get aerial photos of circuits* is on. For
   one that was in the Logbook before, press **Get Aerial Photo** on its card.

What is sent is the box around the circuit, as for the other countries, **and your key**. Denmark's and Finland's
publishers can tie the two to your account with them, so to you; New Zealand's can tie your requests to one another,
and to you if the key is in your name. A key goes to its own publisher and to nobody else.

The key is kept in your Mac's keychain, and not in the app's settings, a video, a track file or a diagnostics
file. It is not shown again once it is entered: the field says *A key is entered*. Type another over it to replace it. **Remove Key** takes it
out of the keychain; Undo does not bring it back, though the publisher can give you another. Photos you have stay.

##### What Check Key says

This holds for the countries' keys and for [the satellite companies'](#circuits-nobody-has-an-open-photo-of).

| It says | What to do |
|---|---|
| *The key works.* | Nothing. The key is kept |
| *This key was refused.* | Copy the key again, all of it: part of one is refused too. Denmark's takes about 15 minutes to begin to work. New Zealand's has run out after 90 days, Denmark's after two years. A Mapbox or MapTiler key must have no restriction on it |
| *Your account has no requests left for now.* | The key is not at fault. Either your Mapbox account has no payment method: it can then get this answer from its first request, because the service the app asks is not open to it until you [add one](#circuits-nobody-has-an-open-photo-of). Or you have used what your Mapbox or MapTiler account allows; MapTiler's free plan starts again the next month |
| *No answer, so the key could not be checked.* | The publisher could not be reached, or something is wrong there. Check the connection and try again later |
| *The keychain did not give the key* | Unlock your keychain or let the app use the key, and press **Check Key** again |

When a publisher does not take the key, because it has run out or was mistyped, the card says so: *No aerial photo
yet: the National Land Survey of Finland refused your key*. **Change Key…** opens the field, and the photo is asked
for again as soon as the key is another, or **Check Key** finds that it works after all.

When your keychain is locked, or you do not let the app use the key, nobody is asked and the card says *the keychain
did not give your key for Finland*. Unlock it and press **Get Aerial Photo** or **Check Key**. A key you deleted in
Keychain Access counts as removed, and the card asks for one again.

#### Circuits nobody has an open photo of

Most of the world's circuits, the British ones among them, are in no country's open photos. [The track's
edges](#the-tracks-edges) can still be measured there, on a satellite picture from one of two companies, with an
account and a key of your own:

| Company | Asked at | What you need | What is free | Credit |
|---|---|---|---|---|
| Mapbox | `api.mapbox.com` | An account **with a payment method on it** | The first 750,000 tiles a month. More is billed | © Mapbox © OpenStreetMap © Maxar |
| MapTiler | `api.maptiler.com` | An account. No card | The Free plan: 100,000 requests a month, for personal and non-commercial use. It stops there and is not billed | © MapTiler © OpenStreetMap contributors |

**What it means.** It is for your own, non-commercial use, under the terms of your own account:
[Mapbox's](https://www.mapbox.com/legal/product-terms), [MapTiler's](https://www.maptiler.com/terms/cloud/). The
requests count against that account and what it allows you: some tens for most circuits, and **never more than 1,000**
each time you ask for a picture, where the app stops.

One of the two is enough. MapTiler asks less of you to begin with. As for the countries, the steps follow what each
company's own pages said in December 2026.

**MapTiler**

1. Open [API keys](https://cloud.maptiler.com/account/keys/). You are asked to sign in first, and the same page makes an
   account: **Sign in with email** or **Sign in with Google**. If you are asked for a plan,
   the [Free one](https://www.maptiler.com/cloud/pricing/) will do.
2. That plan has one key. If there is one in the list already, use it. If there is none, press **New key** and save it.
3. Leave **Allowed HTTP origins** and **Allowed User-Agent header** empty. They hold a key to one website or one app, and a
   key with either is refused here.
4. Copy the key and [paste it in the app](#paste-the-key-in-the-app), under **Keys for Satellite Pictures**.

When the month's requests are used up, MapTiler pauses your account until the next month, and the app says *Your account has no
requests left for now*. MapTiler may count one large tile as more than one request.

**Mapbox**

1. [Sign up](https://account.mapbox.com/auth/signup/) with **Continue with email**, or with Google, GitHub or X. With an
   e-mail address, open the message from Mapbox and confirm it within 24 hours.
2. Add a payment method, when you sign up or afterwards with **Add payment method** in Mapbox's console. The app asks
   Mapbox's *Raster Tiles API*, which an account made with **Start without a credit card** does not have. If you are asked what to do
   with your trial token, **Rotate token** gives you a new one, and the old one stops working.

   Without a payment method, [**Check Key**](#what-check-key-says) can say *Your account has no requests left for now. The key is
   not at fault*, though you have asked for nothing yet. It said so of such an account in December 2026.
3. Open [Access tokens](https://console.mapbox.com/account/access-tokens/) and copy the **Default public token**, at the top
   of the list. Every account has it, so there is nothing to create. It begins with `pk.`.
4. [Paste it in the app](#paste-the-key-in-the-app), under **Keys for Satellite Pictures**.

If you would rather have a token for this app alone, **Create a token** makes one and asks for your password. Give it no
URL restriction: that is for web pages, and Mapbox refuses such a token to an app. One that begins with `sk.` is a secret token, which this app has no use for.

**Then, in the app**

1. Enter a key in **Settings ▸ Keys for Satellite Pictures**, or press **Enter Key…** on the circuit's card. [**Check
   Key**](#what-check-key-says) works as it does for the countries' keys. With both entered,
   Mapbox, the first in the list, is asked first, and MapTiler only when Mapbox gave no picture.
2. Select the circuit in the Logbook, click **Track Edges…** and press **Get Satellite Picture**. The app measures the
   edges on it, keeps them, and shows them on the picture to be looked at and put right.

**The picture is not kept.** It is in memory while Track Edges… is open and is gone when you close it; it is never
written to your disk, and never drawn in an overlay or a video. So there is no photo of such a circuit under
Replay's road, though the road has its measured edges, and Track Edges… asks for the picture again each time you
want to see them on it. The app never asks for one by itself, whatever the settings say.

**Credit.** The company's logo and its credits are in two corners of the picture for as long as it is on screen, as its
terms ask. Each is a link.

**The edges are for you.** They stay in your own track library and your videos, with the company's credit.
**Export Track Definition…** leaves them out and says so, and they cannot be [contributed](tracks-and-sectors.md#contributing-a-circuit-584)
to the app.
Edges from an open photo that you put right over such a picture count as measured on it from then on.

**An open photo comes first.** Where a country's agency covers the circuit, it is asked before either company, and so is
one that wants a key you have not entered yet. The companies can be asked only once every agency there has said that it
has no photo of the circuit. A photo you have is never replaced by a picture of theirs.

**What is sent** is your key and the numbers of the squares of the map that lie round the circuit, the same area as
for a photo. The company can tie them to your account, so to you. The key goes to its own company and nobody else, and is
kept in the keychain as the others are.

When no picture comes, Track Edges… says why: the company has none of the circuit, it refused your key, it did not
answer, or your account has no requests left for now, which is no fault of the key's. It also says when no session at
the circuit has a GPS position or none could be read, as [the card does for a photo](#the-circuit-from-above).

### The setup sheet

**Setup** under Conditions says what the session's setup sheet notes (*Base · 30/28 psi cold · 6
more*); **Edit Setup…** opens it. Every value is optional: the tyre set; pressures at each corner,
cold, hot and how much was bled, in psi, bar or kPa from the pop-up beside **Tyres**; camber; toe in
mm, inches or degrees; ride height (inches with mph, millimetres otherwise); bump and rebound
clicks; the anti-roll bars and the wing. **Done** keeps it as one step of **Edit ▸ Undo**.

Setups are kept with the car. Name one and click **Save to Car**; **Saved Setups** loads it onto
another session, and **Delete Setup** in the same menu takes one away. Saving under a name the car
already has updates that setup. Tick **Start new sessions in the *car* with this setup** and it is
the car's *starting setup*: a session added in the car later, with no tyres or setup of its own,
starts with it, whether it comes from a file added to the Logbook, a video, or a car set in the
import report. A track day has a sheet too, and a session added to the day starts with the day's.
A setup written on the day after its sessions were brought in can go onto them as well: when the
day has sessions with no tyres or setup noted, its sheet offers **Also note it on the *N* sessions
of this day with no tyres or setup noted**, ticked to begin with and dimmed until the sheet notes
something. **Done** then notes the tyres and the setup's values on those sessions — not the weather
or the air, which are each session's own — in the same step of **Edit ▸ Undo** as the day's. A
session with tyres typed for it or a setup of its own, one in another car than the day's, or one
that started with its car's starting setup is left as it is, and a later change to the day's setup
does not reach the sessions that took it. Once they have it, **Trends ▸ Before and
after** can compare the days by their setups.
A session loaded from a saved setup keeps its values when the saved one changes or is deleted.

### How much of the car's grip was used

A session's details show **Grip**: how much of the car's grip its best lap used while braking and
turning, how much of the lap was near the limit, and how long it coasted. The grip is the most
combined G — braking, cornering and both at once — the car has shown in conditions like these: its
sessions on the same kind of surface, on the same tyres and in much the same air (within 8 °C, 14 °F) when
those were noted. It is a range, from the typical session to the best (*Against 1.02–1.15 G from 6
sessions, dry, RE-71RS*), and the best is what the lap is read against. With fewer than two
sessions alike the air and then the tyres are let go, but wet grip never stands for dry. When
braking stopped before turning — the combined G fell below half the limit between the two — the
row names the corners, by the circuit's turns and their names when you have set them with **Name
Turns…**. Name or move a turn later and the sessions at the circuit are read again from their files
by themselves, in the background, and their Grip rows take the new names a moment later; one whose
file has moved keeps the names it had until the file is found. Sessions entered before grip was
read are read when you next select them.

The best is what at least two sessions came near, not the most any one of them showed: a session
that reached more than a quarter above every other in some direction is not believed alone there,
and the next session's figure stands instead. A session's own figure leaves out the moments its two
sources of G disagree on by far — the logger's G against what the GPS says the car did, and the
GPS's against the logger's G on a lap read from the GPS — so a short run of readings no car makes,
from a logger knocked in its mount or a GPS that jumped, does not count. A direction the laps
seldom go needs some 30 m of driving that way before it has a figure of its own; with less it takes
its neighbours'. When the car's best is still two and a half times or more what a session reached, its Grip
line says so (*This session reached 0.50 G at most, far below the 1.40 G the car's other sessions
show: too far apart to say how much of the grip it used*) rather than give a share that would mean
nothing, and Trends leaves the session out.

**A session whose GPS gave too few positions a second has no grip figure.** Below the rate that
**Settings ▸ GPS Quality** rates poor (5 a second unless you changed it), the corners are found on a
path drawn through too few points, and the G is often worked out from those same positions, so
neither says anything of the car. Such a session's Grip line says so (*No figure: only 2 positions a
second, and grip is read from 5 or more…*), it does not count towards the car's grip, and Trends
leaves it out. Lower the threshold in Settings and it counts again. A session rated poor for
something else — a dropout, a few jumps — keeps its figure; its GPS line says what was wrong.

The car's grip is learned from each lap's G checked the way Coaching checks it (below): a lap whose
recorded G does not follow the car counts with the G the GPS says, so a logger that was off for a
few laps does not teach the car a limit it never had. Left and right are measured too: a logger that
counts a left turn as positive, as RaceChrono does, teaches the car the same grip as one that counts
a right turn positive, so a car's sessions from different loggers, or from the GPS alone, add up to
one limit with each side where it belongs. Sessions the Logbook read before it checked, or before
it left out readings no car makes, are read again from their files by themselves, a moment after
the Logbook opens; one whose file has moved
is left out of the car's grip until the file is found and it can be read again. A video saved by
an earlier build keeps the grip notes its Corner Callouts had.

Coaching reads the same grip corner by corner: a corner's detail shows **Grip used** (on average
and at its peak) and **Braking to turning** (the least combined G between peak braking and peak
cornering) for both laps, and a note says *Braking stopped before turning: combined G fell to
0.25 g (your session best kept 0.80 g)* when the lap let go of the grip there and the reference did not,
with *Keep a little brake on as you turn in…* added to what to try. **Trends** charts each session's
grip used and its share of the lap near the limit once two sessions at the circuit have been read,
each against the car's grip in that session's conditions, leaving out a session the car's grip is
far beyond and one whose GPS gave too few positions a second.

Coaching reads the G from the file's **Lateral G** and **Longitudinal G** when it has them, and from
the GPS when it does not. It first checks that the two follow the car: braking and cornering as the
GPS saw them on the same lap. Two attributes mapped the wrong way round, or to a channel that is not
acceleration, would put cornering where braking should be and read more than all of the grip; a
logger's own G can be off too, while it calibrates or after it is moved in the car. So when they do
not follow the car the lap's grip and braking are read from the GPS, both laps alike, and the window
says so ([What the analysis reads](#what-the-analysis-reads)). A logger that counts a left turn as
positive, as RaceChrono does, follows the car. A video saved by an earlier build reads its G
unchecked, as it did.

### The garage: your cars

The cars in the sidebar are the **garage**. Choose one and its card is above its sessions: how many
sessions, days and circuits it has and when, and **Notes** for its setup, tyres or anything else
worth keeping, and the [setups](#the-setup-sheet) saved with it are kept with it. A car with [performance runs](#performance-runs-060-the-quarter-mile-and-stops)
lists its best 0–60, quarter mile and 60–0 under **Bests**. **Grip** shows the grip it has shown
on a dry and on a wet surface, and its stepper scales it (*Adjusted to 105% of what it has shown*)
when you know the car has more than its sessions have shown — every session's grip use is read
against the scaled figure. **Map Attributes…** says once what the car's logger is wired to, for all its
sessions ([Attributes](#attributes-what-your-channels-mean)); the card counts what is mapped.
**Rename…** changes the name on every day and session at once; type another car's
name and the two become one car, with both cars' notes — how a misspelling is put right. A car is
added to the garage the first time its name is typed anywhere, and a name put right on the day or
the session leaves it again. A car with notes stays when nothing names it any more: it is listed
with no sessions, says so, and **Remove from Garage** takes it out. A car still named on a day or a
session cannot be removed. A video's **Details ▸ Car** offers the garage's cars from the menu
beside the field.

<!-- help-topic -->
### Attributes: what your channels mean

![The Attributes window: each attribute with the column it is read from, the unit it is read in and the unit it shows, for all sessions, a car or one session](images/attributes.png)

Your logger names its channels its own way. One car's ABS light is `canbus:analog_1`; the
front brake pressure is `brake_pressure_front` in a RaceChrono file and may be anything in another
logger's. **Attributes** are the app's names for what those numbers *mean* — Speed, Brake pressure
(front), Coolant temperature, ABS — and they are the same whatever file they came from. Saying which
column is which is *mapping* them, and what a logger is wired to belongs to the car: say it once for
the car, and every session in it is read that way, the ones you have and the ones to come.

Some files name their channels only by numbers, which nothing can draw from until you say what
each is: see [Channels with no names](#channels-with-no-names).

Choose a session and **Session ▸ Map Attributes…** (⌥⌘A) to open the **Attributes** window on its car,
or on the session itself when it names no car. The same command is under **More** at the foot of the
session's detail, on its right-click menu, and as a button beside each file a finished import added; a
car's card has one too. In a video, **Video ▸ Map Attributes…** has the key, and opens the window on the
car of the session the selected data file is. It stays on the session or the car you opened it on while
you look at others in the Logbook, and says which under its title.

One row per attribute, three columns:

| Column | What it sets |
| --- | --- |
| **From** | which column of the file feeds this attribute. Type to filter; the placeholder shows the column it is read from when you set none. |
| **Reads** | what the file's numbers are in. Usually the file says, and the app shows it; set it when the file is silent or wrong. This changes how numbers are *read*, never how they are shown. |
| **Shows** | what every object displays it in. Brake pressure logged in kPa, shown in bar. Only units it can actually convert to are offered. |

An attribute that is either on or off — ABS, traction control, pit limiter — has no unit to be
shown in. Its row asks for the level it counts as on at instead, because a logger usually records
these as a raw analog channel rather than a yes or no.

The sidebar chooses who the mapping is for:

- **All Sessions** — every session, and the videos made from them, unless a car or a session sets its
  own. **Settings ▸ Map Attributes…** opens the window here. Use it for what holds whatever you drive,
  such as showing brake pressure in bar.
- **This Car** — every session in the car. This is the one for what its logger is wired to. A session
  that names no car has none: give it one in its detail first.
- **This Session** — where one session is the exception: a sensor that was moved that day.

**A video follows its session.** A video made with **New Video** reads and shows its data as the Logbook
does, and so does a session's file you add to a video by hand. Map a column for the car, in this
window, and every session *and every video* of that car has it; a video of two sessions in two cars
reads each as its own car's. A video that is open changes at once. One that was closed takes the change
when you open it, and the status line names the attributes; nothing is written to its file until you
save. The video keeps a copy, so it plays and exports the same on a Mac without that Logbook.

**A video with a mapping of its own.** With such a video in front, its name heads a second group in the
sidebar:

- **This Video** — for the files of the video that do not follow the Logbook, where they differ from all
  sessions.
- **A data file**, by its name — where one of those files is the exception.

What you set is drawn at once, by the gauges and by whatever compares laps, such as a Corner Callout.

It is there for a video from an earlier version, which goes on drawing as it did; for a file that is no
session of the Logbook, or another export of one, whose columns have other names; for a second logger's
file in a video from an earlier version; and for any file added while something is set for **This Video**, by you or by
the template the video was made from: that is for every file of the video, so a new one reads it too.
The status line says so when the file is a session of the Logbook.

**Follow the Logbook's Mapping…**, in the data file's inspector and above the rows here, has a file
follow its session from then on. It is there when the Logbook has that very file as a session. When
following would change anything, you are asked first which mapping is right:

- **Keep This Video's Mapping** gives it to the session in the Logbook, over anything set there for the session
  itself, and the question names what it replaces. Coaching, the session's figures and every other video that
  follows the session have it too. It is not offered where the car, or all sessions, set something that the
  video leaves to the data: a session cannot take that back.
- **Use the Logbook's** changes how this video reads and shows the file.
- **Cancel**, or Escape, leaves everything as it is. Return chooses nothing here.

A personal best or a reference lap from *another* session is read with the Logbook's mapping of that
session from then on, too. If that would change it, you are asked even when the file itself reads the
same, and the question names the session.

**Edit ▸ Undo Follow the Logbook's Mapping**, in the video, has it read as before. What **Keep** gave
the session stays with the session, as the status line says: to take it back, choose **Session ▸ Map
Attributes…** in the Logbook and **Edit ▸ Undo Change Attribute Mapping** there, before you quit the
app.

**Relink…** a file that follows to another one, and it stops following the mapping. It is read exactly
as it was: the video keeps the mapping it had, for this file alone, and nothing set for **This Video**
or all sessions is added to it. Change it here, under the file's own name. Relink it to the session's file
again and it follows as before; where the two mappings have come apart since, it keeps its own, and **Follow
the Logbook's Mapping…** is offered.

**Which session a relinked file goes with** is told by what is in the file, not by its name:

- **The same drive**, be it the same file elsewhere or another export of it, stays with its session. The session's file
  and the new one are compared: the car is in the same place, within 5 m, all through the time that both have, so an
  export trimmed at its start is still that drive. Where they cannot be compared, as the session's file is gone or one
  of them has no clock or positions, the new one has to be as long, go as far and have the same lap times.
- **Another drive that the Logbook has** goes with that session from then on, and the status line names it.
- **Another drive that it does not have** goes with no session, and so does a file that nothing shows to be the same
  drive, as on a Mac whose Logbook lacks the session when the file it was is gone. The status line says which of the two
  it is, the inspector says under the file's name that it has no session, and nothing of it is written to the session
  that was there before. To keep it, choose **File ▸ Add Files to Logbook…**.
- **The file of another logger**, kept with a session and not one of its own, stays with that session whatever you
  relink it to, but stops following it when its contents are others.

Where the file lies in the video stays as you have it in each case, so line it up again if it is another drive.
**Edit ▸ Undo Relink Input** takes all of it back. A video you relinked with an earlier version keeps the session it has.

On a Mac without the session, its file is listed under the video's name, and what you change there is
the video's own copy. Once the Logbook has the session again, the Logbook's mapping is taken.

**Each level follows the one above it** unless you set something there, field by field: a session can
take its column from the car and show it in a unit of its own. Under each attribute's name the row says
what is in force and where it comes from — *wired_3 · kPa → bar · from this car*, *column from the data,
unit set here*.

**Moving a mapping up.** Found the right column for one session, and it is how the car is wired? The
**…** menu at the end of the row, or a right-click on it, has **Move to This Car** and **Move to All
Sessions**: what the row sets goes to the wider level, over what was there, and is cleared here, so this
session follows it and reads as it did. **Move to All Sessions** is dimmed where the car maps the
attribute differently, since the car's would then be in force. **Clear Mapping** empties the row, which
follows the level above again. **Edit ▸ Attribute Row** has the same for the row the keyboard is in.

**Every change can be undone**: **Edit ▸ Undo Change Attribute Mapping**, in this window, takes back the
last mapping you changed for all sessions, a car or a session, then the one before, whether or not the
Logbook's window is open. It undoes nothing else you did in the Logbook, whose window has its own
Undo, and leaves alone anything mapped or noted since. A change of which nothing is left, because the
row was changed again elsewhere or the session or car has gone, is passed over. That holds however you
opened the window: a column mapped for the car from a video is undone here, and **⌘Z** in the video's
window goes on undoing the video's own edits. A change to a level under the video's name is a step of the
video's Undo.

When a mapping changes, the sessions it reaches are read again in the background, for Coaching,
Analysis, Trends and each session's figures. A line at the foot of the window and of the Logbook's list
says how far that is. Lap times stay as they were. A session whose file is missing or cannot be read
keeps the figures it had, and the line says how many there are. A column you point an attribute at is
still listed under its own name as well, so an object's channel picker offers both *Brake pressure
(front)* and `brake_pressure_front (CAN bus)`, and objects already using the raw channel keep drawing. A
single object can differ again — see [Units on an object](#units-on-an-object).

**Which file the columns come from.** Opened from a session, it is that session's own file, at all three
levels, and the files of its other loggers that are lined up with it, whose columns have the file's name beside
them ([A session's other loggers](#a-sessions-other-loggers)). Opened from a car, it is the newest of the car's sessions whose file is there. Opened from
neither, the window stays with the session or car it was last opened on; with none remembered, it reads
the newest session's in the Logbook, or the data file of a video in front that has a mapping of its own.
At **This Car** and **All Sessions** the foot of the window names the file it reads. When the file is
not where it was, the window says so above the rows; there are no columns to choose from then, but you
can still type a column's name.

**From the keyboard.** The window is built to be used without the mouse. **⌘F** goes to the filter
field in the toolbar. Type part of an attribute's name, or of the column it comes from, and only
the matching rows stay. A filter searches every attribute, including ones this file does not
supply. **Return** moves to the first row's *From* field; type the column and press Return again.
**Tab** walks the table in reading order: along a row, then down to the next. As you type a
column, matching columns are offered below the field; pick one with ↓ and Return. **Escape**
abandons what you typed. **⌘1**, **⌘2** and **⌘3** switch between the attribute table, the import
report and [how the data is worked on](#smoothing-resampling-and-calculated-fields). Hover over a column title, a pop-up menu or a sidebar level for a short explanation; the **?**
at the foot opens this page.

The window remembers what it was opened on, which level and view it was showing, and whether every
attribute was listed, between launches. A car you rename in the Logbook stays on show under its new
name. When what you were mapping is not there any more — the session was taken out of the Logbook or
given another car, the car has gone, the video was closed, its file has begun to follow the Logbook — the
window says so and shows no rows until you choose a level in the sidebar.

<!-- help-topic -->
### Channels with no names

Some files carry channels with numbers for names. A RaceChrono `.rcz` archive can: it holds
RaceChrono's own number for each channel the car gave the logger, not a name. The app knows the
numbers of the usual ones — RPM, throttle, brake, brake pressures front and rear, gear, steering
angle, the car's speed, the coolant, oil, intake and air temperatures and the analog inputs — and
gives them the names RaceChrono's CSV export does. RPM, throttle, brake and gear fill their
attributes as soon as the file is added; the others are listed by name, such as
`brake_pressure_front`, to choose in the *From* menu. Both are as they are from the CSV.

A channel whose number the app does not know stays a number, `canbus:29001` or `obd:29001`, rather
than be given a name that may be wrong. Nothing can draw from a number, so a gauge that waits for
that channel shows nothing until you say which one it is.

A video saved before the app knew these names keeps the numbers it was made with, and draws as
it did. Add the data file again to have it read with the names.

The app says so where you will look. The next step above the preview says the gauges draw nothing
because the file's channels have only the logger's numbers, and its **Map Attributes…** opens the
Attributes window with the attributes those gauges wait for listed — *RPM on the video has no
data* under the attribute, wrapped onto a second line where the window is narrow — even while
*Show every attribute* is off, and the keyboard in the first one's *From* field, scrolled into view,
even when the window was already open with the keyboard somewhere else. A G plot that has one axis
and not the other keeps the missing one on the list. Above the rows, the window says how many channels have no name, as the data
file's inspector does; the **?** button beside it opens this page. In the *From* menu each numbered channel
shows its lowest and highest value in the file and how often it was sampled, such as
`canbus_29001 — 780 to 7,150 · 20 Hz`, and when the logger's number says more, that as well: *type
29033, front* is a channel at the front of the car, *number 2* the second of several alike. Choose
one and the attribute is mapped to it; once the gauges have their data, their rows are ordinary rows
again.

For the RPM, the throttle, the brake, the brake pressures and the gear, the *From* menu starts with
the numbered channels that behave like that attribute, under **Most Likely for RPM** (or the
attribute's name), best first, then the rest. The app judges how each channel moves with the car's
speed: the engine speed rises and falls with it and is at nought for a tenth of the time the car
moves at most; the throttle goes with the car gathering speed; a brake goes with it losing speed
and is off most of the lap; the gear is a small whole number that climbs with the speed. Each says
so beside its range, so that two or three can be told apart: `canbus_94569 — 0 to 9,000 · 20 Hz ·
type 29033, front · goes with the car slowing closely · at rest 70% of the time moving`, or for an engine speed *at
nought 2% of the time moving*. The columns offered as you type in the field come in the same order, the likeliest marked *most likely the RPM*. It only
orders the lists — nothing is mapped until you choose — and a file with no speed channel has no
such section.

**Lateral G** and **Longitudinal G** have a likely section too, of the file's accelerometer axes —
any channel in g that no attribute reads, whatever it is called. Each is read against what the GPS
says the car did: the axis along the car moves with the speed's rate of change, the one across it
with the speed times the rate the heading turns. The menu says how each follows the car, beside its
range — `y_acc — -1.4 to 1.3 · 25 Hz · follows the car's cornering closely` — and the axis gravity
is on, which sits near 1 g and barely moves, is offered for neither. Lateral G needs a heading as
well as a speed; the GPS gives both.

An axis can follow the car the wrong way round: a logger mounted facing backwards, or one that
counts a left turn as positive where the app counts a right one. It is still the right axis, so it
is offered, marked *reversed*, and choosing it from the likely section reads it with its sign
turned round. Every gauge, Coaching and the export then see the car the right way round, and the
row's summary says *reversed*. **Read Reversed** at the top of the same menu turns that on or off by
hand; choosing another column from the rest of the list reads it as it is.

A name that a file gives more than one column is listed once, with what the others are: RaceChrono's
CSV has three `speed` columns, shown as `speed — 3 columns: gps, calc, obd · the first is read`.
A mapping names a column, so the first of them is the one read.

Three ways to tell them apart:

- **Export the session from RaceChrono as CSV** and add that instead, or as well: the CSV carries
  the names, and the app treats the two files as one session.
- **Draw one.** Add a **Graph**, choose a numbered channel in its inspector and play a lap: RPM
  climbs and falls with the gears, the throttle sits at one end or the other, a brake pressure
  spikes before each corner.
- **Read its range.** The *From* menu shows each numbered channel's range beside its number;
  `onboard probe session.rcz` lists the same, with every other channel. A channel from a few
  hundred to several thousand may be the RPM, one from 0 to 100 a pedal.
- **Then check how it moves.** A range is not enough: a brake pressure in the logger's own numbers
  also runs into the thousands. The engine speed seldom reads nought while the car is moving, and
  rises with the speed through each gear; a brake pressure sits at nought for most of the lap and
  jumps before each corner. That is the test the menu's likely section makes for you.

The same archive holds the logger's accelerometer as **x_acc**, **y_acc** and **z_acc**: the
logger's own axes, not the car's. The G plot draws nothing from them until you map the axis that
points across the car to **Lateral G** and the one along it to **Longitudinal G**, which depends on
how the logger is mounted. The likely section of each one's *From* menu tells you which, read
against the GPS, and whether it is reversed. The window's notice says this too, and goes on saying
it until both are mapped.

### What the import read

The Attributes window's **Import** tab (⌘2) says what became of every column of the file, in the
attribute table's own words: of the session or the car's newest session when the window was opened from
the Logbook, named above the columns, and of the video's data file at the video's levels, where **Video
▸ Show Import Report…** opens it. It says which ones
became channels, which of three columns called `speed` kept the role, which sensor read the same
number all session (usually one that is not connected), and which units the app did not recognise.
It shows only the columns worth a look; *Show every column* gives the rest. A file where
everything read cleanly says so in one line. The filter field searches every column by name,
group or what it became. Select rows and press **⌘C** to copy them as text, for a message to
whoever wired the logger. When a session's file is missing or cannot be read, the tab says that instead;
for a video without a data file it offers **Add Data File…**.

A data file's inspector in a video counts the file's columns once, above **Map Attributes…**: *Of 31 columns, 4
need a look*, or *All 31 columns read cleanly*. Its **Channels** figure counts what the app made
of them, and says how many it worked out from the others when there are some — a distance from the
positions, say.

**How good the GPS is.** Above the columns, a GPS line rates the file's positions **Good**,
**Fair** or **Poor**, and says what it measured: how many positions arrived a second, the
logger's own accuracy, HDOP and satellites when the file records them, and how close a distance
read from it can be — *distances to about 1 m* from a 25 Hz logger, *about 15 m* from a phone
logging once a second. Under it, one sentence for each thing that counts against the data:

- fewer than 10 positions a second, and under 5 makes it poor;
- a stretch with no position while the car was moving (a *dropout*), poor from 3 seconds, long
  enough for a corner to pass inside it;
- a position further from the last than the car could have got to (a *jump*), poor from five;
- the logger's own accuracy worse than 2 m (poor beyond 5 m), HDOP above 1.5 (poor above 3),
  or fewer than 8 satellites (poor below 5);
- a lap about twice the usual length, because the car crossed the start/finish line without a
  position close enough to it to count. (Sectors are split by distance along the lap rather than
  by lines, so only the start/finish line can be missed this way.)

A logger that writes its position into every row, filled in between real fixes as RaceChrono's
CSV export does, would look faster than it is; when the file logs the GPS's own update rate, as
RaceChrono does, that is the rate shown. The same rate is a channel, **GPS rate**, that a gauge or
graph can show alongside **GPS accuracy**, satellites and HDOP; it reads zero through a dropout.

When the logger records lateral and longitudinal G, **Grip used** is a channel too: at every
moment, the share of the grip the car showed in that session that it is using, 0–100%, for a bar,
gauge or graph. It is read against the session's own grip, not the car's across the logbook, so a
video renders the same however many sessions the logbook gains. On a lap whose recorded G does not
follow the car it reads the G the GPS says, as Coaching does; a video saved by an earlier build
draws what it drew.

<!-- help-topic -->
### Smoothing, resampling and calculated fields

A logger that chatters, a file with no speed in it, a channel you would like to see worked out from two others:
the Attributes window's **Processing** view (⌘3) is where you say how a session's data is worked on as it is read.
Coaching, Analysis, Trends, Replay and each session's figures then all read it that way. Choose a session and
**Session ▸ Map Attributes…** (⌥⌘A), then **Processing** at the top of the window.

![The Attributes window's Processing view for one session: resampling comes from its car, smoothing is switched off for this session over the car's, and a calculated field replaces the car's of the same name](images/processing.png)

**Processing** is set for a car, in **This Car**, or for one session, in **This Session**:

| Setting | What it does | When nothing is set |
| --- | --- | --- |
| **Speed from GPS** | works the speed out from the positions, for a file that has none of its own | when the file has none |
| **Heading from GPS** | the same for the direction of travel | when the file has none |
| **Resampling** | reads the channels at one steady rate instead of the logger's own: 10, 25 or 50 Hz | as recorded |
| **Smoothing** | averages each channel over so many seconds. More calms a jumpy trace, and flattens its peaks too: a top speed or a peak G reads a little lower | off |

Under each one's name the row says what is in force and where it comes from: *0.5 s · from this car*, *Off · set
here, over 0.5 s from this car*, *As recorded · by default*. **Automatic** at the top of each menu follows the level
above, and says what that comes to. To have one session differ from its car, choose the value for it, **Off** and
**As recorded** included.

**Lap times do not move.** Lap, sector and run times are taken from the positions as they were recorded, whatever you
set here, and so are the map and the places of the corners. Speeds, corner speeds, grip and performance runs follow the
settings.

**Calculated fields** are channels of your own, worked out from the others. They are set at any of the three levels,
**All Sessions** too, and a session has those of every level. **Add Calculated Field…**, there or in the **Edit** menu,
asks for:

- a **Name**, which the channel goes by;
- an **Expression**, such as `speed * 3.6`;
- a **Unit**, if you want one.

**Insert Channel** lists the channels of the session's file and your other calculated fields, and writes the one you
choose at the end of the expression as it has to be written there: an attribute by its name (`speed`, `rpm`, `brakePressureFront`), any other column as
`aux:tyre_fl`, and one with a space or a dash in its name in brackets, `[aux:Oil temp]`. A column with a `]` in its
name, such as `Oil Temp [C]`, cannot be written in an expression, and the menu shows it dimmed: map it to an attribute
in the window's **Attributes** view, and use that. In an expression speed is in metres a second and altitude and distance are in metres, whatever they are shown in; pressures,
temperatures and columns that are no attribute are in the unit the file has them in. The expression can have:

| | |
| --- | --- |
| Sums | `+` `-` `*` `/` `%` and parentheses |
| Comparisons, which are 1 or 0 | `<` `<=` `>` `>=` `==` `!=`, with `&&`, `\|\|` and `!` |
| Functions | `abs` `sqrt` `floor` `ceil` `round` `min` `max` `pow(value, power)` `clamp(value, lowest, highest)` `if(condition, then, otherwise)` |

So `(aux:tyre_fl + aux:tyre_fr) / 2` is an average of two sensors, and `if(brake > 50, 1, 0)` is 1 while the brake is
past half way. The expression is checked as you type, and the sheet says what is wrong: a bracket that is missing, a
function or a channel that does not exist. A channel that exists and this file does not have is pointed out and allowed,
since another session's file can have it. One field can read another, whichever level that is set at. A field that reads
itself, or two that read each other, have nothing to start from unless the file has a column by that name, and are
pointed out too. A field's row goes on saying so: remove or rename one that another reads, and the other's row says what
it no longer finds.

**A field with the name of a column of the file takes that column's place**, wherever the column is shown or read. That
is how to correct one: `[aux:Oil temp] - 5`, named `Oil temp`. The sheet and the field's row say *Replaces the file's own
column of this name*.

**A field with the name of one from a wider level replaces it**, expression and unit, for that car or session. The sheet
says so before you add it, and its row says so after: *Replaces the one from this car: speed \* 3.6 (km/h)*. The fields
of wider levels are listed with where they come from and are changed there. Remove a field that replaces another, and
the other is in force again. Names are told apart by capitals too: `KPH` and `kph` are two channels.

Each change is a step of the window's Undo by its own name, such as **Edit ▸ Undo Change Smoothing**. The sessions it
reaches are read again in the background, and the line at the foot of the window says how far that is.

**Videos of the session follow.** A video you make of a session, or a file you add that is one, is worked on as its
session is here, and a change reaches it at once if it is open and else when you next open it. Select the data file in
the video: under **Processing** in the [inspector](#data), **Settings** says whose they are.

- **As in the Logbook** lists the settings and the calculated fields in force. **Edit in the Logbook…** opens this view
  on the session.
- **This Video's Own** is for a video that is to look different: smoother gauges for one film, say. It starts with what
  was in force, and you change it there, for that video alone.

Changing from one to the other is a step of the video's Undo. **One thing differs.** The Logbook leaves the positions as
they were recorded, so a video that follows it has the map and the lap times unmoved however much you smooth. A video's
own smoothing and resampling reach the positions too: the map's line is averaged with the rest, and lap times can move by
a few hundredths. The inspector says so when either is set.

The video keeps a copy of the settings, so it looks the same on a Mac without your Logbook, from the
[command line](#8-command-line), and after the session is deleted. The menu then reads *As Last in the Logbook*, as it does
for a file you relink to another recording.

**A video saved by an earlier version asks you once.** It opens as you left it, with settings of its own. When its data
file is one of the Logbook's sessions and is worked on another way than that session, a bar above the preview names what
differs, such as Smoothing or Calculated Fields:

- **Use the Logbook's**: the video follows the session from then on.
- **Save to the Session** gives the session this video's settings in the Logbook, in place of any it had of its own, and
  the video follows it. The car's settings then reach this session no more: what is off in the video is off for the
  session. Coaching, and every other video that follows the session, has them too. A calculated field of the car's or of
  all sessions comes with either answer, unless the video has one of the same name, and the bar names it. When such
  fields are all that differs, saving would change nothing you see, and only **Use the Logbook's** is offered.
- The **✕** keeps the video as it is.

If the video smooths or resamples its data, either answer can move the map's line and the lap times, as the positions are
as recorded from then on. The bar says so. **Edit ▸ Undo** in the video gives it its own settings back, and does not take
them from the session: that is undone in the **Attributes** window. Each data file is asked about once, a file you split as
one, and Undo does not bring the question back. Changing the file's smoothing, resampling or calculated fields in its
inspector is an answer too: they are this video's own. The menu under **Processing** is always there to change over.

### Runs and courses

An autocross, a hill climb or a stage is a session of **runs**, from a start line to a finish
line, rather than laps ([Runs](#runs-autocross-hill-climbs-and-stages)). A Racelogic VBO file that
recorded a start and a finish gate goes into the Logbook in runs as it is. Any other file you time in
runs yourself: choose its session, then **Start/Finish and Sectors…** under **Laps timed by** or in the
**Session** menu, and set the sheet to **Runs** ([Timing a session in runs](#timing-a-session-in-runs)). A
video of the session can be set to Runs too, and the session follows it. Such a session
lists **Runs**, with **DNF** beside one that never reached the finish, and its best and optimal
*run*; it has no fastest rolling lap.

Runs are kept on a **course**. A hill climb is the same road every visit, while an autocross car
park is a new layout every time the cones move, so a personal best is only worth comparing with
the same course. A session goes onto the course of an earlier one when its start and finish lines
are where that one's were and its runs followed the same path; otherwise it starts a new course,
named for its day, *Course of 13 Nov 2026*. When you move a session's start or finish and the new lines are
those of another course, the session joins that one. Otherwise a course only that session was driven on keeps its name.
The course is listed under **Circuits** in the sidebar
as the venue and the course (*Lot 4 – Course of 13 Nov 2026*), with its own personal best, Trends,
goals and card, apart from the venue's other courses.

Each run in a session's detail has its **cones** and a **DNF** box. A cone adds the day's
penalty to the run's time, and the run then shows the time that counts with the clock's time and
its cones beneath it; ticking DNF says it went off course, so it has no time to count, though it
crossed the finish. A run that never reached the finish is a DNF already. The best run is the
quickest that counts, so the personal best, Trends, goals and what the import says of a day compare
what counts; the optimal run stays the driving's own, the best sectors whatever was hit. A day with
runs on it has **Per cone** under its car and driver, 2 s to begin with, which every run on the
day counts at. Each change is one step of Edit ▸ Undo, and the Logbook's exports carry the cones
and the time that counts.

In a session's detail, **Course** names it: type a name and Return renames the course for every
session driven on it. The button beside it puts a wrong match right: **Same Course as ▸** another
course the logbook has (those at the same venue first), or **New Course** for a course of its own.
Each is one step of Edit ▸ Undo. **New Track Day Here…** on a course's card begins the day at its
venue.

#### Timing a session in runs

**Start/Finish and Sectors…** opens on a session in runs as on one in laps
([Start/finish and sectors](#startfinish-and-sectors)). **Laps** or **Runs**, beside its title, says which
the session is timed in. It opens on what the session has, and **Done** changes nothing until you change something.
Only a session that nothing has timed yet opens on **Runs**, when its file recorded a start and a finish gate.

Choosing **Runs** places both lines on the gates the file recorded, else where the driving suggests
them: the start where runs set off from a standstill, the finish where they ended. A suggested line is a few metres off the
real one at best, so check both on the map. Where no run sets off from a standstill the sheet says so, and you place both. There is a **Start** and a **Finish**:

- **Click the track** to place the one that is missing, the start first. With both there, a click moves the one you last
  clicked.
- Move the dot with the slider and choose **Place Start Here** or **Place Finish Here**. The slider goes along the
  best run and ten seconds either side of it, or along the whole drive where no run has a time.
- Drag a line to move it, or either end to turn it. The arrow keys move the one you last clicked, and **Space** goes to the other.
- Type it, under **Start Position** or **Finish Position**.
- **Suggest from the Data** puts both back where the driving suggests them.

A course that comes back to where it began has its start and its finish in one place. With only the start on the map, click it
to put the finish there too; with both, drag one onto the other. The sheet
then says that each run is a loop, from the line back to it.

The foot of the sheet says what that gives before you keep it: *This session: 3 → 4 runs, best 0:52.04 → 0:51.50. Run 3
is a DNF.* **Done** reads the file again with the lines. A start and a finish no run goes between cannot be kept. Each run
keeps the cones and the DNF you gave it, though it may have another number now; where a run is gone, the sheet says what
goes with it: *2 cones and 1 DNF you gave would be lost.* Lines that are another course's put the session on that one, and
otherwise the course keeps its name while this is the only session on it. Both lines are this session's alone: nothing else at the venue changes. Runs are not divided into sectors here. A
video that follows the session has its lines too. **Edit ▸ Undo** takes back each step while the sheet is open, and the whole of
it once you have pressed Done.

**Laps** has the session timed in laps again: by its file's laps, else by its circuit's line. Where there is neither, choose
what times them, or click the track; a line of its own begins where the start was. The session is then on no course, and its laps have none of its runs' cones.

### Performance runs: 0–60, the quarter mile and stops

A session's **Performance** section times every standing start and every stop in it, as a GPS
performance meter does. A session from a logger's file with no laps and no runs is measured as soon
as it is added: a drag strip, a test road, an airfield. Any other session is measured once you turn
on **Performance runs** beside the section's title. A track day is not measured unless asked,
because every pit exit is a standing start too; nor is a camera's recording that came in as a
session of its own, such as a clip of the paddock or of an out-lap cut short. A recording that was
measured by an earlier version keeps its numbers. Turning it on reads the session's file again; turning it on or off is one
step of Edit ▸ Undo.

Each launch from standing still is a **Start**, with a column for each measure it reached:

- **Speed times**: 0–30, 0–60, 0–100 and 60–130 mph, or 0–50, 0–100, 0–200 and 100–200 km/h. Each
  runs from standing still, with no rollout, as magazines quote them.
- **Distance times**: 60 ft, 330 ft, ⅛ mile, 1,000 ft and ¼ mile (18 m to 402 m in km/h). The
  eighth and the quarter come with their trap speed, the mean over the last 66 ft. They have a
  timeslip's **1-ft rollout**: the clock starts once the car has rolled a foot, which makes a
  quarter mile 0.2–0.3 s quicker than timing from the first movement.

A start that lifted early has the measures it reached and a dash for the rest. When the columns are
wider than the session's detail, the table scrolls sideways and the line under it says so; drag the
detail wider to see them all. Each **Stop** from
60 mph (100 km/h) to standing still is listed with its distance and time. A stop whose distance its
own speeds could not have covered is not one: that is a GPS receiver losing its fix — the speed
falls to nothing and the position turns up somewhere else — and it is left out, of a session
measured before this was checked too. The best of each measure is in the accent colour. The measures follow the speed unit in Settings; both sets are always
measured, so changing the unit shows the other without reading the file again.

A note beside a start says when its numbers should be read with care, rather than hiding it. A slope
of more than 1 % shows as *1.8 % downhill: quicker than on the level*. A log under 10 samples a
second shows as *5 Hz: times ±0.1 s*.

The same switch is in a video, under **Laps** in the data file's inspector, for a
[Stat Card](#stat-card-and-the-social-template)'s 0–60, quarter mile and braking rows. Set to
neither, it says what it does by itself.

Personal bests in a straight line are the car's, not the venue's, so they are kept per car, across
every session wherever it was driven. A car's card in the [garage](#the-garage-your-cars) lists them
under **Bests**, and **Trends** charts them ([Performance in Trends](#performance-in-trends)).

### Putting mistakes right

The day's car and driver are its sessions' too: change one in the header and every session that
took it from the day changes with it, so a typo is corrected once. A session driven in something
else has **Car** and **Driver** fields of its own in its detail, with the cars the logbook already
knows a click away, and keeps what you put there whatever the day says later. A day's circuit is
corrected in its header's **Circuit** row ([Starting a day](#starting-a-day)), a car's name with
**Rename…** in the [garage](#the-garage-your-cars).

**The date.** A day's date is in its header too, under its name: click it and choose another, or
type one, and the day moves to that date in the sidebar (*Undo Change Date* puts it back). That is
for a day begun with **New Track Day…** on the wrong date, and for a day made for a recording whose
camera had no clock. The day's sessions are counted on the day's date wherever days are counted —
the visits on a session's personal best, the date a personal best was set, the circuit's card, the
import's report, Trends and the Season — so one day is always one visit, in the order its sessions
were driven. The sessions' rows and their detail show that date too, each at the time of day its
own file gave, so a session has one date wherever you look; a session whose file gave no time shows
the day's date alone. The files themselves are not changed: put the day's date back and the rows
go back with it.

**Configuration.** A session filed under the wrong layout of its circuit is moved in its
**Configuration** field ([Configurations: a circuit's layouts](#configurations-a-circuits-layouts)).

Everything you change in the Logbook can be taken back: **Edit ▸ Undo** names what it will undo —
*Undo Remove 3 Sessions*, *Undo Move Session*, *Undo Change Car*, *Undo Add Files* — and **Redo**
does it again. So nothing asks before it removes: a session, a day or a car taken out by mistake is
one ⌘Z away. **Remove from Logbook** takes a session out, and the trash button in a day's header
takes the day and its sessions out; no file is touched.

Shift- or ⌘-click selects several sessions at once; the detail column then says how many, where and
when, and gives all of them a **Car**, moves them with **Move to Day**, or takes them out with
**Remove … Sessions**. Right-click a session, or several, for the same things and for what is done
with one session. **Move to Day** lists the day the session's own date and circuit say (made if
there is none), then the days at its circuit, then the others; the session takes its new day's car
and driver when it had its old day's, and the clips that are its picture go with it. Dragging
sessions from the table onto a day in the sidebar moves them too. Right-click a day in the sidebar
to remove it, or a car to rename or remove it.

A session's laps are written into the logbook when it is added, so a session added by a build
before a correction to how laps are read keeps the laps it was read with. When some of the sessions
in the table are such sessions, a line above the table says how many and offers **Read Them Again**
(**Read It Again** for one): the files are read once more, and the laps, the best, optimal and
fastest rolling lap and the best lap's corners become what the app reads now. The car, the driver,
the conditions, the notes and the day are left as they are. The first such correction is to a
RaceChrono session's first lap: read from a CSV it was called partial, and read from an `.rcz`
archive it ran from the start of the log, out-lap and all — so a best lap can change, and the count
of complete laps can go up by one. A session whose file is not where the logbook has it is named in
the line and left as it was; it is offered again once the file is back.

<!-- help-topic -->
### Configurations: a circuit's layouts

Most circuits run more than one layout — a long course and a club course, with or without a chicane
— and a lap of one says nothing about a lap of another. A session at a circuit timed in laps has a
**Configuration** field under its car and driver (a course timed in runs is a layout of its own
already, and has none): type the layout it drove, *Club Course*, or choose one already named there
from the menu beside the field; leave it empty for the circuit's usual layout. Each configuration is
a circuit of its own under **Circuits** — *Sonoma Raceway — Club Course* — with its own card,
personal best, Trends, goals and plan, and its own start/finish, sectors and turn names. Once a
configuration's turns are named, a file added at that circuit is filed under the configuration whose
turns it drives; one that matches none goes on the usual layout, for you to move. A file with no
laps of its own is timed by that configuration's start/finish line, and so is a session you move to
another configuration, if its circuit's line is what times it: its laps are read again, in the same
step of Undo. Where that configuration has no line, or the car did not come round to it, the session
keeps the laps it has. Sessions added before configurations existed are on the usual layout, as they
were.

<!-- help-topic -->
### Start/finish and sectors

**Laps timed by**, in a session's detail, says what its lap times come from: the file's laps, the
circuit's line, or a line of its own. **Start/Finish and Sectors…** under it changes that. It is also
in the **Session** menu and in the menu a right-click on the session opens. A session in runs says **Runs timed by**, and the
same command moves its start and finish ([Timing a session in runs](#timing-a-session-in-runs)).

![The Start/Finish and Sectors sheet on a session with a clip: the drive from above with the start/finish line on it and a tick where each sector begins, under it what the camera saw at the line with how the clip was lined up, the slider and Place Start/Finish Here, and beside them what times the laps, the sectors and the line's position](images/start-finish.png)

The sheet draws the whole drive from above, the best lap over it, and a tick where each of that lap's
sectors begins. **Laps timed by** offers what there is:

- **The File's Laps**: the ones your logger counted. A file that counted none but recorded a start
  gate has that gate's.
- **The Circuit's Line**: the start/finish kept for the circuit, or for the session's
  configuration. While this is chosen, a line you place or move is the circuit's, for every session
  there that is timed by it. If the circuit has another line now than the one that timed this
  session, the sheet says so and opens on the old one, with how far from it the circuit's is now. The
  session keeps its laps until you turn on **Use the circuit's line as it is now**; if you move the old
  one instead, that is where the circuit's line goes.
- **A Line of Its Own**: one you place for this session alone. The circuit's line stays where it is,
  and so do the other sessions there.

The choice always says whose line is on the map. While **The File's Laps** is chosen, or nothing yet,
the first line you place is the circuit's if there is none yet that times such sessions, and the
session's own if there is one. A configuration without a line goes by the usual layout's, so there too the
line you place is the session's own; choose **The Circuit's Line** to give the configuration its own. The
sheet says which it will be before you place it, and you can choose the other afterwards. There are four
ways to place one:

1. **Click the track** on the map.
2. Move the dot along the best lap with the slider and choose **Place Start/Finish Here**. The time
   and the speed at the dot are beside the slider.
3. **Suggest from the Data** finds the place where the laps come out most alike.
4. Type it, under **Position**: the latitude and longitude, the heading the car crosses it on, its
   half width, how far off that heading a crossing still counts, and how many crossings to ignore
   before the first lap, such as a warm-up lap's.

Drag the line to move it, or either end to turn it. With the map focused the arrow keys move it a
metre, or ten with Shift. **+** and **−** on the map, or a pinch, show it closer. The arrow on the line
is the way the car goes.

**With a clip of the session** the sheet also shows, under the map, what the camera saw at the place
you touched last: the dot as you move the slider, the line as you place or move it, or the gate you
click or go to with **Space**. It is the moment of the lap the slider goes along, and it follows the line a
metre at a time. The words beside it say which place it is, and how the clip was lined up: *At gate 2. Lined up by
the camera's clock (GoPro GPS clock).* The picture is as exact as that: at 150 km/h a tenth of a second
is 4 metres. So look at a braking point under **Line Up…** first if you mean to place a line by it
([Line a clip up with its data](#line-a-clip-up-with-its-data)). Where two cameras ran at once, **Picture
from** chooses between them. When there is no picture the sheet says why: the clip was not running
there, or does not have the best lap; the car does not come to the line; the clip is being lined up with
the session, or is not lined up yet; or its file is not where the Logbook has it, or cannot be read. Of a recording in several
files, one that is missing is named, and the moments in the others have their picture. A session
without a clip has the map alone.

**Sectors** says what divides a lap at this circuit, or at the session's configuration of it:

- **Equal Distances**: as many parts as you ask for, all of one length.
- **On the Straights**: the same, with each boundary moved to the nearest straight, so that no sector
  ends in a corner.
- **Gates I Place**: lines across the track, where you want them. They begin where the sectors were, so
  there is something to move. **Click the track** to add one, or move the dot and choose **Add Gate
  Here**; drag a gate, or an end of it, as you do the start/finish line. The arrow keys move the one you
  last clicked, and **Space** goes to the next. The gates are numbered in the order the car comes to
  them. The list says how far into the best lap each one is, or *Not crossed* for one that lap
  misses, which divides nothing, and has **Remove** for each. A gate on the start/finish line divides
  nothing either. So the circuit's card only says how many gates there are: *sectors: by 3 gates.*

The sectors are always the circuit's, whatever times this session, so changing them splits every
session there again. The sheet says how many before you press Done: *Also splits 4 other sessions here
into these sectors.* It never changes a lap time, a best lap or what times a session. At a circuit
the app does not know there is nothing to keep them for, and a lap is three equal parts.

The foot of the sheet says which laps the session has and, as the line moves, what would become of
them: *17 → 18 laps, best 1:59.00 → 1:58.40*. **Done** reads the file again with it. The lap table, the
best, optimal and rolling laps, the sectors and the corners are then all of the new laps, and so are the
Coaching, Analysis and Replay windows. A line that gives no whole lap cannot be kept. **Edit ▸ Undo**
takes back each change while the sheet is open, and the whole of it once you have pressed Done.

**Moving the circuit's line** times its other sessions again too. Before you press Done the sheet says
how many: *Also times 4 other sessions here again; 5 keep their file's laps; 1 keeps its laps, as its
file is not there.* Sessions timed by their file or by a line of their own stay as they are, and each
session goes on leaving out its own number of first crossings. If you have not timed a session
because its logger counts no laps, the circuit's first line times it. A configuration that went by the
usual layout's line gets one of its own when you move it from one of its sessions; the usual layout's
stays where it is. To keep the place you found for this session only, choose **A Line of Its Own**; to
give the circuit the line this session has, **Use This Line for the Circuit**.

The other sessions are read after the sheet has closed, while you go on working. The bar at the foot of
the list says how far that is, with **Stop**. If a best lap changed, or a session could not be read, the
bar then says how many, with **Show** and **Undo**. **Edit ▸ Undo Change Start/Finish** puts back the line
and every session's laps, also half-way. After **Undo** in the bar, the Edit menu has **Undo Put Back
Start/Finish**, for the line you had moved it to. If the line and the laps cannot be written, on a disk
that is full for example, neither goes back, and the bar says so with **Try Again**; the step stays in
the Edit menu too. **Redo** does nothing where what you changed was changed again meanwhile, and says so.

The line and the sectors are each put back only while they are as you left them in that step. If you
move the line, then change the sectors, and then take the move back from the bar, the line and the lap
times go back and the new sectors stay: the laps are read again to be split into them.

**Redo** goes by the same rule after a step that changed both, and the bar says what was not redone. If the
circuit's line was placed elsewhere meanwhile, from a video for example, only the sectors come again, and
the sessions keep the lap times they have. If the sectors were changed meanwhile, the line and its lap
times come again, split into the sectors there are now.

**Your goals stay on their turns.** At a circuit whose turns you have not named, a turn's number is its
place after the line. If you have a goal or a plan on a numbered turn and the line moves past one, the
turns keep the numbers they had, and the sheet says so. The same goes for each configuration that goes by
the usual layout's line, if the file of one of its sessions is there to be read. **Name Turns…** changes
them.

**On the circuit's card**, a line says whether a start/finish is kept and how the laps are split, and
**Start/Finish and Sectors…** beside it opens the sheet on one of the sessions there: one the circuit's
line times, or else one that has no laps yet, or else the one with the best lap.

**From the import report.** A file that came in with no laps has **Set Start/Finish…** beside it in the
report. It closes the report and opens the sheet on that session, ready for a click on the track. The
line you place is the circuit's if the circuit has none yet. If it has one, and that line gave this
session no laps, the line you place is for this session alone, so the others there are not touched.

#### A circuit's track definition

A circuit's track definition is what the Logbook keeps of the place itself: its start/finish, its
sectors, what its turns are called and where the track ends. The **More** button (three dots) on the
circuit's card hands it on, takes one from someone else, or goes back to the one the app came with. The
**File** menu has the same three, for the circuit whose card is showing.

- **Export Track Definition…** writes it to one file (`.onboardtrack`) to give to another driver. Your
  plan for next time stays with you, and so do edges measured on a company's satellite picture; the
  Logbook says so when it leaves edges out.
- **Import Track Definition…** reads such a file. The line, the sectors, the turns and the edges in it
  take the place of yours. What the file has none of stays as you have it: with no turns in it, yours
  keep their names. Your plan always stays, and so does the credit of whoever your definition is owed
  to, with the file's beside it. Edges that cannot be a circuit's are left out, and the app says so. A lap
  can have 12 sectors at most: a file that asks for more is not taken. If the file is for another circuit, or another of the
  circuit's configurations, the app says which and asks first: **Import** keeps it for that one, and
  **Cancel** changes nothing. A file for a place the app does not know is not taken.
- **Use the Built-In Line and Sectors** goes back to the ones that came with the app. At a circuit it
  came with none for, the item is **Remove Start/Finish and Sectors**: the sessions there keep the laps
  the line gave them, and the sectors are three equal parts again. A configuration goes by the usual
  layout's line then, if there is one. Turns, edges and your plan stay either way. **Start/Finish and
  Sectors…** on a session the removed line timed says that the circuit has none now; moving that line
  gives it one again.

Where any of these times or splits sessions again, the app says how many before it does it, as the
sheet does: *Times 4 sessions here again; 5 keep their file's laps.* Otherwise it is done at once, except that
**Remove** and a file for another circuit always ask, and there Return is **Cancel**. Each is one step of **Edit ▸ Undo**. The videos
that have their laps from these sessions follow; one with laps of its own stays as it is. A video with laps of its own can do the
same three from its inspector ([A file with laps of its own](#a-file-with-laps-of-its-own)).

**Sessions left as they were.** After Stop, with a file that was not there, or when an earlier version
saved the line or the sectors from a video, some sessions have laps or sectors from before, or no laps yet. The
Logbook says so above the list and offers **Time Them Again** (**Time Them** if none has laps, and **Time
It** for a single session), or **Read Sectors Again**, which leaves the laps alone. It never does either without being asked, and it does not
offer again a session that the line there is now gave no laps.

The laps you left out stay left out where the new laps cover the same moment, and the Coaching window
starts again from the session's best lap, because lap 7 is now another lap. So does another session
that was coached against one lap of this one: it is read against this one's best.

**A video you make now has the session's laps**: its line, its sectors and its turn names, and it follows
when you change them here ([The laps are the session's](#the-laps-are-the-sessions)). A video saved with an
earlier version keeps the laps it had, whatever you change here, until you choose **Use the Logbook's Laps and
Sectors…** in it. So do its personal best and Coaching's reference: each is a lap of its session's data file.

The sectors are the circuit's, for every session there, and are split the way the circuit has them now
whenever a session's laps are timed, or its sectors read again. At a circuit the app does not know, each lap is split into equal
parts.

**A file with sector gates of its own is the exception.** A Racelogic VBO can record where its sectors
end. At a circuit nobody has chosen the sectors of, and at a place the app does not know, a file you add
now is split by its own gates, in the Logbook and in a video alike. Choose the circuit's sectors, three
equal ones too, and the circuit's count: the sheet says that the session is read again with the others.
While a session is split by its file's gates, its sector times are not compared with those of sessions
split another way. A file with a gate that no lap comes by, as a logger can keep from its last track,
is split like any other. A session you added with an earlier version keeps the sectors it has. If you
had chosen three equal sectors with one, choose them again for them to count before a file's gates.

A session from an earlier version says what timed it as soon as the app has found that out from
its file. Where the file is not there, or nothing the app keeps gives those laps any more, it says
which, and the laps stay as they are.

<!-- help-topic -->
### Best lap, optimal lap and fastest rolling lap

A session's detail sums it up in its best lap, its optimal lap and its fastest rolling lap. Each
name has a help tag that says what it is (rest the pointer on it), and the round **?** button at the
end of the **Best lap** row opens the guide here.

- **Best lap**: the session's quickest complete lap, timed from the line to the line, as a timing
  screen shows it.
- **Optimal lap**: the best sector of each lap spliced together, a lap you have already driven in
  pieces. The row says which laps it is made of ("laps 4, 6 and 7"), and the sectors are the ones in
  the lap table under it ([A session's laps](#a-sessions-laps)).
- **Fastest rolling lap**: the quickest lap-length stretch of the session starting anywhere, not
  only at the timing line. The line often cuts your best run of corners in two, so the rolling lap
  is often quicker than any timed lap.

A session of runs on a point-to-point course has a **Best run** and an **Optimal run**, and no
rolling one ([Runs and courses](#runs-and-courses)). A lap you leave out is never any of the three
([Laps that don't count](#laps-that-dont-count)). **Trends** draws all three for every session at a
circuit ([Trends](#trends)), and **Coaching** can read a lap against any of them
([All corners](#all-corners)).

### A session's laps

The detail lists a session's laps as a timing screen does, one row a lap:

- **Time**, the best lap's in the accent colour.
- **Gap**, how far the lap was off the best, *partial* for a lap not driven from line to line, or
  why a lap you left out does not count (*left out: traffic*; see
  [Laps that don't count](#laps-that-dont-count)).
- **S1**, **S2**, **S3**, the lap's time in each sector.
- **Top** and **Min**, its top speed and its lowest, in the unit Settings ▸ Units ▸ Speed shows.
  They need a wider detail than the others: at its usual width a line under the laps says so, and
  dragging the detail's left edge brings them in.

At the width the Logbook first opens at, the table shows a lap's time, its gap and three sectors
whole. A table wider than the detail even without its speeds — more sectors, or a lap left out with
its reason — scrolls sideways, and the line under it says that instead.

The quickest of each column is in the accent colour, so you can see which lap had the best S3 and
whether S2 came down over the session. A sector the lap did not time is a dash: the recording ended
during it, or the lap ended in the pit lane. The out-lap has no sector times, because it did not
start at the line. The highest minimum is the one picked out, since it means the slowest corner was
taken quicker. An unfinished lap's speeds are never the best, and a lap you left out is never the
best time or the best sector.

The sectors are the ones the session's **Optimal lap** is made of. If the session was added from a
video, they are that video's until the Logbook reads its file again for new figures, and three equal
distances from then on. Otherwise they are the ones saved for the circuit's configuration when you
added the file, or three equal distances where none are. Files you added with an earlier version
stay at three equal distances, so at a circuit with other sectors saved, their sector times cannot
be compared with those of a new file. A session added before the Logbook kept sector times has them
read from its file the first time you choose it, with a line under the laps while that happens. If
the file has moved, the session's laps are listed without them. Runs on a point-to-point course keep
their list of cones and DNFs ([Runs and courses](#runs-and-courses)) and show no sector table.

### How good a session's GPS is

The Logbook's **GPS** column rates every session's positions: a seal for **Good**, a warning
triangle for **Fair**, a stop sign for **Poor**. Hover over it for what was measured and what
counts against it. Choosing the session shows the same under its numbers, beside **GPS**, as the
import report does ([How good the GPS is](#what-the-import-read)): positions a second, the logger's
accuracy, HDOP and satellites, how close a distance read from them can be, and a sentence for each
dropout, jump, poor figure or missed start/finish line. When you add files, a session whose GPS is
fair or poor says so in its line of the report (*added: Sonoma, 12 laps, best 1:56.88, GPS poor*).
A session added before the Logbook judged GPS shows a dash until you choose it, when its file is
read once; sort the column to bring the poor ones together.

**The thresholds are yours.** **Settings ▸ GPS Quality** sets what counts as good and poor:
positions a second (good from 10, poor below 5), how long a dropout makes the data poor (3 s), how
many jumps (5), the logger's accuracy (good within 2 m, poor beyond 5 m), HDOP (good up to 1.5,
poor above 3) and satellites (good from 8, poor below 5). Between good and poor is fair. A session
with fewer positions a second than the poor threshold is also left out of the car's grip
([How much of the car's grip was used](#how-much-of-the-cars-grip-was-used)). Changing
one re-rates every session in the Logbook and the import report at once, without reading a file
again; **Restore Default Thresholds** puts them back.

**What the Logbook's figures leave out.** A session's **top speed**, each lap's **Top** and **Min**,
and the **distance** it drove are read only where its GPS could be trusted. Left out are the
stretches where the file says the receiver had no proper fix — a camera that has lost the sky goes
on reporting speeds, often twice the car's — and five seconds either side of a position that jumped.
A distance the session worked out from its positions is measured round those stretches, with a
straight line across each, rather than counting every leap. A straight line the car could not have
covered at its top speed counts nothing: the receiver came back somewhere else, and nobody can say
how far the car went in between. A distance the logger recorded itself is used as it is. When anything was left out, the session's GPS line says so: *Top speed and
distance are read without the stretches where the GPS had no proper fix or a position jumped.*
The rating is not changed by it and the channels keep every reading. A video made since leaves
the same stretches out of the speed it shows
([Speed where the GPS was unsound](#speed-where-the-gps-was-unsound)). Sessions added before this was done are read again from
their files in the background when the Logbook opens, so the Season's distance comes right
without choosing each one; one whose file cannot be found keeps the figures it had.

**A camera's recording rated poor, with no logger file.** A camera's GPS is often poorer than a
logger's: it sits inside the car, behind glass. What you can do about such a session:

- **Add the logger's file**, if one was recording: **Add Files…** with the day chosen. The logger's
  session is added beside the camera's, with its own rating. Under **Clips** in the day's header,
  give the recording to the logger's session if its pop-up does not name it already, then remove
  the camera's own session (**Remove from Logbook**, ⌘⌫), as for
  [a recording that became a session of its own](#the-days-clips).
- **Leave it as it is.** Its top speed, its laps' **Top** and **Min** and its distance already leave
  out the stretches with no proper fix and the jumps (above). Its lap times, the corners and
  Coaching are read from the positions as they are, so a lap timed across a jump can be wrong:
  leave such a lap out ([Laps that don't count](#laps-that-dont-count)). The video is not affected.
- **Remove it** from the Logbook (**Remove from Logbook**, ⌘⌫) if it tells you nothing.

### What you can do with a session

What can be done with the session stays at the foot of its detail, in view however many laps are
listed above: three buttons for what a session is mostly for — **New Video**, **Coach…** and
**Compare With** — and **More** for the rest. The buttons move onto another row rather than shorten
when the detail is narrow
(drag its left edge to widen it; it stays as wide as you left it, whichever session you choose next
and the next time the app opens).

- **New Video** starts a video with that session's data file and its clips, laid out with the
  template the last New Video used (Classic Dash to begin with); the arrow on the button offers
  every template, or a blank video. The video is called after the session, as the Logbook lists
  it, and the time the session began, in your Mac's short time format — *Sonoma Raceway, Sep 22,
  2026, 3.15 PM*, not *Untitled* — in its window, the Window menu and the name Save suggests, so two
  sessions of one day make two names. The time's colon is a full stop, because a colon cannot stand
  in a file's name on a Mac. A second video from the same session is numbered; once saved, it is
  called by its file, and a video made before keeps its name. It opens with nothing selected, so the inspector shows the video's own page — what to
  do next, the output and its details — and not the data file's settings. A video not made from a
  session takes its name from its Details when they give the track or the day. When a file of a recording is not where the Logbook has it — moved,
  or on a disk that is not connected — the video is made without it, and the status line says which: the files after it
  are still at their own moments, in step with the data, and where the missing one was the video is black and silent, with its
  gauges going on. Where nothing says how long the missing file was, or a file lies between two that are missing, the ones with no known
  place are left out too, and named. A recording whose *first* file is missing is left out whole. Put the file back and choose
  **New Video** again for a video with all of it: one already made is not changed. The toolbar's **New Video** menu does the same while a session is selected,
  under a heading that names the session, so the two never disagree; its **New Video Without a
  Session** starts an empty video instead.
- **Coach…** and **Compare With ▸** read the session's laps and say where the time went
  ([Being coached](#4-being-coached)).
- **More ▸** holds the rest: **Add to Current Video** adds the session to the video in front;
  **Replay…** races its laps in 3D ([Replay](#replay-your-laps-in-3d)) and **Analyse Laps…** lays
  them over each other; **Map Attributes…** says which columns of its file mean what
  ([Attributes](#attributes-what-your-channels-mean)); **Export Telemetry…** and **Export Coaching Debrief…** write it out; **Show
  in Finder** shows its file.
- **Remove from Logbook** is on the session's right-click menu and in the **Session** menu (⌘⌫),
  not among these buttons ([Putting mistakes right](#putting-mistakes-right)).

### Laps that don't count

A lap behind traffic, under a yellow, with a point-by or an off is still a lap you drove, but its
time says nothing true about your driving — and a lap that cut a corner can be quicker than any
you really drove. Leave such a lap out and every figure the app reads from the session leaves it
out too. In a session's lap table, click a lap's number — or right-click its number or time — for
**Leave Lap 7 Out** with a reason — **Traffic**, **Flag**, **Off Track** or **Other** — and
**Count Lap 7** to put it back. A lap left out:

- keeps its time in the table, in grey, with the reason in the Gap column ("left out: off track");
- is never the session's **best lap** and is never part of the **optimal lap** or the **fastest
  rolling lap**, so those, the **personal best** at the circuit, **Trends**, **goals**, the
  **Season** and the circuit card all move to the laps that count;
- does not count towards **consistency**: the spread of flying laps in Trends and in Coaching;
- is not the lap Coaching reads by default, nor the best lap it compares with.

The figures are read again from the session's file when you leave a lap out, so the file must be
where the Logbook has it. Each change is one step of **Edit ▸ Undo** ("Undo Leave Lap 7 Out").
The **Optimal lap** row says which laps it is spliced from ("laps 4, 6 and 7"); a session added
before this shows that once a lap of it has been left out or its laps are read again.

The mark is kept with the session in the Logbook, so a video made from the session and the
Coaching window read the same laps as left out. A video counts every lap as it was driven: the
overlays' best lap, deltas, Timing Panel, Stat Card and Sector Times are unchanged by a lap left out.
Telemetry and another car's log only *suggest* traffic ([Traffic and flags](#traffic-and-flags));
a suggested lap counts until you leave it out. A whole lap is for a lap that should not count at
all; when only one corner was held up, mark the corner instead and the rest of the lap still counts.

### Videos and the Logbook

A video's first data file goes into the logbook as well (Settings ▸ Logbook turns this off):
the status bar says so, a clip beside it is entered with it when it is known to belong there
([A video follows the Logbook](#a-video-follows-the-logbook)), the same file is never entered twice, nor the same session from another
export of it, and the video's blank car and driver are filled from what the logbook knows. A
saved video is listed on its sessions under **Videos**, every file exported from it under
**Exports**, both as links. Remove a session's data file from a video, or relink it to another drive, and the video leaves
that session's list once you have saved and closed it; close it without saving, and it stays. A data file you have moved is found again through whichever side still
knows where it is, once, when the video opens.

<!-- help-topic -->
#### A second logger's file

A data file added to a video that has one already — or after
the first of several added at once — may be a second logger of the same drive, or another session
altogether, and the app does not guess. When the logbook does not know the file, a sheet asks what
it **Belongs to**, a row for each file:

- **This Session**: another logger of the drive already in the video — an ECU's or a CAN
  logger's file beside the GPS logger's. It joins the video and is kept with that session in the
  logbook, which still lists one session: its laps, best, distance, grip range and every count
  are its first file's. Lined up with it, the second file gives the session the channels the first
  lacks ([A session's other loggers](#a-sessions-other-loggers)), and lies beside the first in the
  video as the logbook has the two lined up.
- **New Session**: a session of its own — another car, another circuit, another run — entered as
  the first file was. The row shows the **Car** it will be filed under (the video's car, else
  the session's) and lets you type another or choose one the logbook knows; left blank, it is
  filed under no car.
- **Another Session in the Logbook**: kept with a session the logbook already has, chosen from a
  second pop-up that lists that day's sessions first.
- **Don’t Add**: that file is not added. **Cancel** adds none of them.

Files added together with them that need no question — the video's first, one the logbook
knows — wait for the sheet and go into the video with the answers, as one step of **Edit ▸
Undo**; **Cancel** adds those alone.

The sheet proposes *This Session* when the file's clock ran while the video's first file was
recording, and *New Session* when it did not, and says so under the file's name; a second logger's
clock is often wrong, so check it. *This Session* is offered only when the video's first data
file is in the logbook, or is about to be. A file the logbook already has is found again without a
question, as what it is there — a session's file, or another logger of a session, never the other
way round — and the status line says it is already in the logbook, unless it came from the Logbook
itself: a video made from a session, or **Add to Current Video**, says nothing of it. Keeping a file
with a session from the video's window is a step of the Logbook window's Undo too, once that window
has been open.

<!-- help-topic -->
#### A session's other loggers

A car often has two: the GPS logger that times the laps, and an ECU or CAN logger with the oil
pressure, the boost and the throttle. The Logbook reads both as one session.

**Add Logger File…** gives a session the second one's file: under **More** at the foot of its detail,
on its right-click menu, or in the **Session** menu. A file kept with the session from a video is there
too. The session lists them under **Other Loggers**, each with **Show in Finder** and **Remove from
Session**. A file that is the session's own, that is no data file, or that the Logbook has as another
session or with another one is not added, and an alert says why: an ECU's file that went into the
Logbook as a session of its own has to be removed there first.

**Lining it up.** The two clocks seldom agree, so the file has to be lined up with the session before
anything is read from it. That happens by itself as the file is added, when a channel both recorded —
the revs, else the speed, the throttle or the G — agrees so well, over at least half of the shorter
recording, that there is no doubt. The file's row says how it stands:

- *Lined up by RPM (match 0.98). The channels only it has are read with this session.*
- *Not lined up, so nothing is read from it.*, and why: the files share too little, or no match is
  clear enough. A file that was with the session before the Logbook read them says this too; it is
  not lined up until you ask.

**Line Up with…** on the row, or **Line Up *the file* with…** in the **Session** menu, lists the channels
both files recorded that can place one against the other. Choose one to line the file up by it; when
the match is not clear nothing changes, and the row says so. **Clear Line-Up**, in the same menu, stops
the file being read with the session. Adding a file, lining it up and clearing that are each a step of
**Edit ▸ Undo**.

**Lining it up by hand.** When no channel gives a clear match, or the two files have none in common,
choose **Line Up by Hand…** from the same menu. A sheet draws a **Channel** from each file, the one over
the other, along the session's time, each from its own lowest reading to its highest. Type the **Offset**
in seconds, or nudge the file with the buttons beside it, a second or a tenth earlier or later; ↑ and ↓
in the field move it a hundredth. The line moves as you type. The sheet says where the file then begins and ends against the
session, and how well the channel matches there, 1 being a perfect match. **Show** draws five minutes, a
minute or ten seconds in place of the whole session, and the slider beside it goes to another part.
**Line Up** keeps the offset, and the row says *Lined up by hand*. With no channel in common there is
nothing to draw, and the sheet says so; the offset can still be set. An offset that would leave the whole
file outside the session is not taken, as nothing would be read from it.

**What is read from it.** Coaching, Lap Analysis, Replay, a comparison of two cars and **Export
Telemetry…** get every channel that the session's own file does not have. Of a channel both have, the
session's own file is read. Everything the Logbook keeps of the session stays the own file's: its laps, times,
distance, top speed, corners and grip. A lap the second logger did not record from end to end is
compared without its channels. What its columns mean is set where the first file's is, for the session, its car or all
sessions ([Attributes](#attributes-what-your-channels-mean)): the **Attributes** window lists the columns of both,
the second file's with its name beside them.

**Videos of the session.** **New Video** brings every lined-up logger's file along with the session's own, lined up and
read as the session is here. When you line the file up another way, or undo that, a video of the session follows: at once if
it is open, else when you next open it. A video can have a line-up of its own instead ([Clips](#clips)). A file that is not
lined up is not brought along.

### The menu bar and the keyboard

Everything the Logbook does is in the menu bar too, with keys for the common things.
**Help ▸ Keyboard Shortcuts** opens a window listing every key the app has, the Logbook's and the
editor's, grouped by what they act on: videos, objects and the picture, playback and the
timeline, Coaching, the Logbook, and the other windows. Its lines wrap rather than cut, and the
window can be made wider or taller. The
**Session** menu, between View and Video, acts on the session whose detail is on show, as the
buttons at the foot of the detail do: **New Video from Session** (⇧⌘N, with the template the last
New Video used) or **New Video from Session with Template**, **Add to Current Video**,
**Line Up with *the first file*** (for the data file selected in the video in front: a session's
second logger, see [Clips](#clips)) or, for a session with other loggers, **Line Up *the file* with…**
([A session's other loggers](#a-sessions-other-loggers)), **Coach…** (⌃⌘C), **Replay…**, **Analyse Laps…**, **Line Up Clip with
Data…** ([Line a clip up with its data](#line-a-clip-up-with-its-data)), **Map Attributes…** (⌥⌘A,
[Attributes](#attributes-what-your-channels-mean)), **Add Logger File…**, **Compare With**, **Export Coaching Debrief…**, **Show in Finder**
(⇧⌘R), **Move to Day** and **Remove from Logbook** (⌘⌫ while the table of sessions has the keyboard;
in a text field ⌘⌫ deletes to the start of the line, as it does everywhere). With several sessions
selected, Move to Day and Remove act on all of them.

**View** switches between **Sessions**, **Trends**, **Season** and **Analysis** with ⌘1 to ⌘4,
shows and hides the sidebar (⌃⌘S) and the toolbar, and **Customize Toolbar…** sets the toolbar to
show its buttons' names under their icons, or leaves out the ones you never use. (Right-click the
toolbar for **Icon and Text** or **Icon Only** too.) The names need more room over the list, so with them
shown the window widens to keep every button over the list it acts on. **Edit ▸ Find Sessions**
(⌘F) puts the keyboard in the search field. **File ▸ Add Files to Logbook…** does what **Add
Files…** does, from any window: on the day chosen in the sidebar, else each file on its own day.
With no video in front, the video's own menus — Video, Arrange, Marker, Playback — are dimmed
and their keys are left alone, so Space, Delete and the letters do nothing unexpected in the
Logbook.

### A session's telemetry, for another app

**Export Telemetry…** on a session (in its detail, on its right-click menu and in the session
menu) writes the session, or one lap of it — the best lap to begin with — in an open format another
app reads: **CSV** with every channel the file has, each column named with its unit, the time from
the session's start, the time of day when the file knows its clock, and the lap; **GPX** with the
path, times, height and speed, a segment per lap; **KML** with a line per lap for Google Earth; or
**VBO** for Racelogic's Circuit Tools and other lap timers, with the start/finish line when the
session has one. What is written is the session as the app reads it, its trim, laps and line
included; the app's own readings — the delta to the best lap, the projected lap time, the GPS rate —
are left out. A file that never knew its clock is written without a date rather than with one made
up. From Terminal, `onboard export-data <file> --format gpx --lap best` does the same.

### Taking the logbook with you

The toolbar's **Export or Import** menu takes the logbook with you: **Export Logbook…** writes a
folder of one file per session (narrow the table first to export only a circuit, a car or a year),
**…with Data Files** copies the data files in beside them, **Export Sessions as CSV…** and **Export
Laps as CSV…** for a spreadsheet, **Export Logbook as Markdown…** for a coach; **Import Logbook
Export…** reads such a folder back, skipping what is already here and updating what is newer. The
same commands are in the File menu while the Logbook is in front. The command line has them too
([Command line](#8-command-line)).

## 3. Making a video

A *video* here is one video in the making: its clips, its data files, the overlays drawn over them
and how it exports. A *clip* is what a camera recorded. (Earlier versions called a video a
*project*; the files are the same, still ending in `.onboardproj`, and open as before.) The quickest
way to one is **New Video** on a session in the Logbook, which brings the session's data and clips
and lays them out with the template the last New Video used ([What you can do with a
session](#what-you-can-do-with-a-session)); [Starting from files
instead](#starting-from-files-instead) covers the rest. This chapter is the editor that opens.

### The editor window

![The editor: inputs and display objects on the left, the preview in the middle with the transport and timeline below it, and the video inspector on the right](images/editor.jpg)

- **Sidebar (left)**: inputs (clips, data files, images) and display objects, bottom of the list
  is drawn first. Click to select and edit; the eye toggles an object; right-click to remove.
  ⌘-click or ⇧-click adds objects to the selection, and ↑ and ↓ move through the list when it has
  the focus. Click empty space below the list, or choose **Edit ▸ Deselect All** (⇧⌘A), to select
  nothing.
  Removing a clip or data file keeps the objects that use it: they move to another file of the
  same kind, or wait for the next one you add, so replacing a log does not mean rebuilding the
  overlay.
- **Preview (centre)**: the composed frame at the playhead, exactly as it will export. Click an
  object to select it. A clip is not picked up by a click on the picture, since it lies under
  everything else: choose it in the sidebar first, and then it can be dragged on the preview like
  any other object. Selected objects show handles; the arrow keys nudge them one pixel of the exported frame, or ten with ⇧
  held (the step is set in **Settings ▸ Editing**). With nothing selected, ← and → step a frame
  instead; `,` and `.` always step a frame, whatever is selected. **J**, **K** and **L** play
  backward, stop and play forward, each further tap faster. **I** and **O** mark a range on the
  ruler, which **Export Video…** then offers as *In to out*; ⌥X clears it. **Playback ▸ Change Speed of
  In to Out** plays that range at 25%, 50%, 75%, 150% or 200% (or back at **Normal Speed**), and
  **Hold Frame** (⇧H) freezes the frame at the playhead for a second: picture, gauges, graphs and
  maps slow down and stand still together, with the sound muted meanwhile. Each shows as a band on
  a **Retime** lane under the ruler — "50%", "Hold 1 s" — which the timeline keeps at its length,
  so nothing else on it moves and the playhead crawls through a slowed band and pauses on a hold.
  Click one to go to it; right-click to change its speed or length, or to remove it. The export
  plays them too, and is longer by what they add. In the inspector, ↑ and ↓ raise
  and lower the number field you are in (⇧↑ and ⇧↓ select text there, as they do in any field).
- **Transport and timeline (below the preview)**: play, step, scrub. The timeline has a time
  ruler (click or drag it to scrub), a marker lane ([Markers](#markers)), a lane with one bar per clip, a lane
  for each data file showing where its laps fall ([Laps](#laps)), and the segment strip ([The timeline](#the-timeline)).
  The lane of a file that has nothing in the video, as it begins after the last clip has ended, is empty.
  Drag a clip bar to move it, drag its left or right edge to trim it (the head trim keeps the
  picture where it was), click it to select the clip. A click anywhere in the clip or data lanes
also puts the playhead where you clicked, as in any editor. The magnet button (N) snaps drags to other
  clips' edges and the playhead; zoom with ⌘= / ⌘− / ⇧Z, the slider next to the transport, or
  scroll sideways. The thin strip above the ruler shows the whole video with a window for the
  visible part; drag it to scroll.
- **Inspector (right)**: settings for the selected input or object; drag its left edge to widen it.
  With nothing selected it shows the Getting Started checklist first, then the video's output
  size and frame rate, its details, font and camera framing; **Video ▸ Show Video Details** (⌃⌘I)
  clears the selection to get there from anywhere. **View ▸ Hide Inspector** (⌥⌘I), or the
  inspector button, the last in the toolbar, puts it away for a bigger preview and
  timeline, and brings it back; the app remembers which you chose. The window fits displays 1024 points wide. What you type in a
  text field takes effect when you press Return or leave the field, so a whole name is one step
  of Edit ▸ Undo; Escape abandons what you typed. The Edit menu says what Undo and Redo will do —
  *Undo Change Sweep*, *Redo Rename Object*, *Undo Delete RPM* — before you choose them; a step on
  an object names it, and one on several counts them (*Undo Delete 3 Objects*).
- **Status line (bottom)**: what the app last did for you — chapters joined, data synced, a file
  refused — in up to four lines; rest the pointer on it for the whole of a longer one. What it
  says of a step the app took for you — a data file lined up, a gap left between recordings, a
  clip cropped to fill the frame — goes when **Edit ▸ Undo** takes that step back, and returns
  with Redo, unless you closed it; anything else it says, such as a file refused, stays through any
  Undo. Nothing it
  says is lost when the next message replaces it: the clock button at its right, or **View ▸ Show
  Activity** (⌥⌘L), lists everything the app has told you in this video, newest first, with
  **Copy All** for a bug report. Errors shown in an alert are listed there too.
- **Toolbar**, under the video's name: Add Clip, Add Data, Add Object, Layout, Sync, Export
  and Inspector (show or hide it). Rest the pointer on any button without a caption, here or
  under the preview, for its name and shortcut.
- **Saving**: a video changes on disk only when you save it (**File ▸ Save**, ⌘S). Until then
  the title bar shows *Edited*, and closing the window asks whether to save — **Don't Save** leaves
  the file as you last saved it, so you can try something and walk away from it. Your changes are
  still kept aside every few seconds in a copy beside the video (*Name (Autosaved)*): if the app
  quits unexpectedly, the video reopens with them, unsaved, in one window, with its title as it
  was and the status line saying it was brought back, and the copy goes away once you save or
  discard them. A video reopens with its playhead where you left it; moving the playhead is
  not an edit, so it never marks the video *Edited*, and the place is kept on this Mac, not in
  the video file.
- **VoiceOver**: every control is named, and each object on the preview is an element of its own
  that VoiceOver can select and move with its actions (Move Left, Right, Up, Down).

### Clips

**Trim, sync and speed** live in the input's *Synchronization* section: *start position in file*
skips into the recording, *offset in video* delays the clip on the video timeline, and *play
speed* slows or speeds it up. **Start After Previous Clip** chains a clip onto the one above it in
the list; **Start at 0** resets its offset; the arrow buttons reorder inputs.

A data file has the same section. Some loggers — RaceChrono among them — time every sample by
the clock, as seconds since 1970, so the file's *start position* is a ten-digit number. The
inspector says what it is: **Time range** shows when the log ran ("Mar 14, 2026, 10:12:30 AM –
10:34:05 AM") with its **Duration** beneath, and under the start position a line gives the time of
day it stands for and how far that is from the file's first sample — or, before anything is
synchronized, the first sample's own number, which is the one to start from.

#### A video follows the Logbook

A video made with **New Video** takes the line-up of its clips from the Logbook, so you line a clip up once
and Coaching, Analysis and every video of the session agree. Select the clip or the data file: its
*Synchronization* section says how the Logbook lined it up.

- **Line Up in Logbook…** opens the clip in the Logbook with the controls that move it
  ([Line a clip up with its data](#line-a-clip-up-with-its-data)). The video follows at once. The **Sync**
  button and **⌘Y** do the same when the video's data follows the Logbook, whatever other clips it has: a
  title, or a camera the Logbook does not have, is moved on the timeline or in its own *Synchronization*
  section.
- **When the line-up changed while the video was closed**, the video takes the new one as it opens, and the
  status line says which clip moved and by how much. That is not a step of Undo; nothing is written to the
  file until you save. When nothing changed, the video is not marked as edited.
- **On the timeline** the clips of one session move together, with their data: drag one and the others go
  with it. Trimming the start of a clip, or changing its speed, keeps the data in step too. To close the gap
  between two clips of a session, or between the halves of a clip you split, choose **Stop Following the
  Logbook** first.
- **Two clips that ran at the same time** start as picture in picture, the second in a corner. Clips that ran
  one after the other each fill the frame, as far apart as they were filmed.
- **A clip the Logbook has not lined up yet** is in the video where it was put, and says so. Line it up in
  the Logbook and it moves into place.
- **Stop Following the Logbook** keeps everything where it is and gives the video a line-up of its own, set
  with **Sync** as described under [Starting from files instead](#starting-from-files-instead).
- **Follow the Logbook's Line-Up…** is there for a clip the Logbook has with the session of the video's
  data, such as in a video from an earlier version. When following would move anything you
  see now, you are asked first which line-up is right. **Keep This Video's Line-Up** gives it to the Logbook, so Coaching, the Analysis picture and every
  other video that follows the session show it too. **Use the Logbook's** moves the clips and the data here. **Cancel** leaves everything as it is. A video
  that has one recording in two places, such as a split clip with a part moved, has no single line-up to
  give, so only the Logbook's is offered.
- **A clip you add by hand** beside a session's data joins the session in the Logbook, and follows it, when
  the camera's own clock or a convincing match of its sound and movement puts it there. Otherwise it stays
  with this video and is lined up with **Sync**. If you line the data up yourself while the Logbook is
  looking, the video keeps what you did. If another clip was lined up with the data before it, the
  new one keeps a line-up of its own, and the status line says so. **Settings ▸ Logbook** has the switch
  that keeps sessions and clips out of the Logbook.
- **What the data's columns mean** comes from the Logbook too, from the session's car
  ([Attributes](#attributes-what-your-channels-mean)). A video can follow the one and not the other.
- **On a Mac without that Logbook** the video plays and exports with the line-up it was saved with.

**A second logger.** An ECU or CAN logger's file has RPM, throttle and pressures but often no GPS,
and its clock seldom agrees with the GPS logger's. Added to the video, it is asked about: answer
**This Session**, and the logbook keeps it with the session rather than counting the drive twice
([A second logger's file](#a-second-loggers-file)). A video made with **New Video** has the file of every logger that is
lined up with the session already.

The file then lies beside the first as the Logbook has the two lined up, and moves with it. **Line-Up**, in the second
file's *Synchronization* section, says whose the line-up is, and the line under it how it was reached:

- **As in the Logbook**: *Lined up with “gps” by RPM (match 0.98) in the Logbook, and moves with it.* **Line Up in
  Logbook…** shows the session, where you line the file up by another channel or by hand
  ([A session's other loggers](#a-sessions-other-loggers)). Every video of the session follows, and the status line says how
  far the file moved. While the Logbook has not lined it up, the file is where you put it in this video, and placing it
  gives the video a line-up of its own. If its line-up is cleared there, the file stays where it was.
- **This Video's Own** is for a video that is to say so itself. The file stays where it is; the fields and
  **Line Up with** below are there to move it, and nothing in the Logbook does.

Changing from one to the other is a step of **Edit ▸ Undo**. The file's columns and its **Processing** follow the session
too, each with its own way out, as for the first file. On a Mac without that Logbook the menu reads *As Last in the
Logbook*, and the file is where it was saved.

**A video saved by an earlier version asks you once.** It opens as you left it, and the file reads *This Video's Own*. When
the Logbook has the two lined up another way, a bar above the preview says how, and by how many seconds that differs:

- **Use the Logbook's**: the file moves there, and follows the session from then on.
- **Save to the Session** lines the two up in the Logbook as they are in this video, in place of the line-up there. Nothing
  moves here, and the file follows the session. Coaching, and every other video that follows the session, has it too.
- The **✕** keeps the video as it is.

When the session has the file and nobody has lined it up there, the bar offers what you did in this video:
**Save to the Session**, and the Logbook reads the file with the session. It does not ask about a file that you never placed
in the video either. Nor is saving offered when the file plays at another speed than the first, or when none of it would
fall within the session.

**Edit ▸ Undo** in the video puts the file back, and does not take the line-up from the session: **Edit ▸ Undo** in the
Logbook does that, until you quit. Each file is asked about once, one you split as one, and Undo does not bring the question
back. Moving the file against the first one is an answer too: its line-up is this video's own. The **Line-Up** menu is always
there to change over. The columns and the **Processing** of the second file stay the video's own whatever you answer, and you
change them in its inspector.

**Line Up with *the first file*** is for a file with this video's own line-up, and for a second file that is a session of its
own. It is a menu of the channels both files recorded, RPM first, then speed, throttle and G, then any your
logger named itself, each named as everywhere else in the app (*front_brake (CAN bus)*). It is in
three places: the second file's *Synchronization* section in the inspector, the file's right-click
menu in the sidebar (beside **Remove**), and the **Session** menu for the data file selected. For the
video's first file, for one that is lined up in the Logbook, or with no second file to line up, the
Session menu's item is dimmed and its help tag says why. Only channels that can place one file against the other are offered. One that
barely changes, only counts up (a fragment number, an elapsed time) or steps between a few states
(a GPS fix type, a satellite count) reads alike wherever the file is slid to, so it is left out; so
are the clock, the lap and the position, what Onboard Studio works out itself (the lap delta, the
projected lap, the grip used) and what describes the GPS receiver rather than the car (its
accuracy, its rate). Choose one and the file slides along until that channel
reads as it does in the first, as one step of **Edit ▸ Undo**; the status line says where it now
begins against the first and how well the two matched.

A match is trusted only when the two files share at least 20 seconds of that channel where they
meet, and the channel then reads closely alike in both — or clearly better there than at any other
placement. A second or two of revs is one rise or fall, which fits any other rise or fall, so a
short overlap is never trusted however good it looks. When the match is not trusted, nothing moves
and the status line says why — too little data in common, or no clear match — try another channel,
or set the offset by hand.

**A clip of several files.** The *Files* section lists the files that make up one continuous clip: the
recording's chapters, or any files you want played back to back. You can see the join without
opening the inspector: the sidebar row says how many files the input is (`3840×2160, 1428 s ·
2 files`) and lists them when the input is selected, and the timeline bar draws a line at each
seam, with a break where the camera was stopped between files. Chapters are joined silently
when you add or drop the first one, and further recordings added with **Add Clip** join the
sequence too (the status line says so; undo or remove a file to split it),
**Add Files…** appends files, **Add Following Chapters** finds the camera's numbered
continuations, and the arrows reorder. Under each file after the first are its own *In* and *Out*
trim (seconds inside that file; 0 = whole file), and below them a *Gap before* it (black) and a
*Speed* (2 = twice as fast, on top of the input's own play speed). Trim, sync, picture settings and the
data alignment all treat the sequence as a single clip, and its files may have different orientations.

**A camera that is not the frame's shape fills it.** A 4:3 recording in a 16:9 video would
play with a black bar either side, the gauges half on the picture and half on a bar. So a clip
added to play across the whole frame is cropped to the frame's shape as it comes in — an eighth
off the top and the bottom of a 4:3 picture — and the status line says so. It is an ordinary
crop: **Edit ▸ Undo Fill the Frame** puts the bars back at once, **Reset Crop** does it later
(select the clip in the sidebar: it is in the inspector's **Crop** section), and
**Crop on Preview** moves the crop up or down to choose what is kept. A clip is left whole when
filling would cut away more than half of it (a phone held upright), when it plays in a part of the
frame (picture-in-picture, the band of **Social (9:16)**), and when a clip already in the video
plays with bars, so one video's recordings stay framed alike. Opening a video you saved
before changes nothing: it keeps the framing it has.

Two settings shape the picture, and they answer different questions:

- **Crop** (this clip: select it in the sidebar, and it is the inspector's **Crop** section) is
  for what should never show: a visor edge, the bonnet, the mount. Cut any edge back with **Top**,
  **Bottom**, **Left** and **Right**, turn the picture with **Rotation** and flip it; **Reset Crop**
  shows the whole picture again, upright.
  **Reset Crop** is also in the inspector of the **Camera** object that shows the clip — whose
  **Crop** section says what the crop is now, has **Crop on Preview**, and **Show Crop Settings**
  for every edge — and in the bar above the preview while you crop on it. All three are the same
  button: they reset this one clip's own picture, and each is one step of Undo, *Undo Reset Crop*.
  The bar's other tool, **Frame**, is the video's and not the clip's: there the button reads
  **Reset Frame** and shows the whole shot of every clip again, leaving each clip's crop as it
  is.
  To crop by eye, choose **Crop on Preview** (or **View ▸ Crop Picture**, ⇧C): the preview shows
  the whole picture with the crop over it, the cut-away parts dimmed. Drag an edge or a corner in,
  or inside to move it; **Shape** holds it to 16:9, 9:16, 4:3, Square or the picture's own shape;
  the bar also turns and flips it. **Done** keeps it as one step of Undo, **Cancel** puts it back.
  Then colour, sharpness, chroma key, and **Lens** for fisheye or 360° footage (unwrap into a flat,
  pannable view). **Audio**: include, mute, volume, balance, channel selection.
- **Frame (all clips)**, in the video inspector, chooses which part of the shot the finished
  video shows: **Zoom** in, then move the window with **Horizontal** and **Vertical** (an offset
  from the centre, as a percentage of the frame). It applies to every clip at once, so every
  chapter and every camera stays framed alike without touching each one. When zoomed in, drag
  the picture itself in the preview to move the frame (the cursor becomes a hand).

  To frame it by eye, choose **View ▸ Frame Picture** (⇧T), the crop button at the left end of the
  transport, or **Frame on Preview** in the Frame section. The preview shows the whole shot with
  the overlays put away and the frame drawn over it, the rest dimmed: drag a corner in to zoom (or
  pinch, ⌥-scroll, or press **+** and **−**), drag inside it or press the arrow keys to move it.
  **Done** (Return) keeps it as one step of Undo; **Cancel** (Escape) puts it back as it was;
  **Reset Frame** shows the whole shot. **Trim** cuts
  the same amount from every clip's edges before zooming, on top of each clip's own crop.
  **Reset Frame** shows the whole shot again.

![Frame Picture: the whole camera shot with the frame drawn over it, handles at its corners, and Crop, Frame, Reset Frame, Cancel and Done above the preview](images/frame-picture.jpg)

**Multiple cameras.** Add each camera as its own clip, line them up in the clip lanes (or
with the sync fields), then arrange them with **Layout** (picture-in-picture, split, quad) and
switch between them over time with timeline segments ([The timeline](#the-timeline)).

### Stabilisation

**Stabilisation** (in the clip's inspector) steadies a shaky picture, such as from a helmet mount.
There are three ways, under **Steady**; each leaves the recording, its sync and its telemetry as they
were, and each can be undone.

#### From camera motion data

This uses the orientation the camera recorded with the clip — GoPro HERO8 and later record it
with every clip. Set **Steady** to
**From camera motion data**: each frame is moved so the camera seems to follow a smooth path, so
the shake goes but turning your head or the car still comes through. **Smoothing** sets how long
the steadied view takes to follow (towards *Follow* keeps more movement, towards *Float* smooths
more); **Zoom** enlarges the picture just enough to hide the edges the moves bring into view, and
also limits how far a frame can move. Everything else — sync, the embedded GPS and telemetry, the
chapters — is unaffected, because the clip file itself is not changed.

A clip recorded with HyperSmooth is already steadied by the camera and cannot yet be steadied
further here; a clip with no motion record (most cameras other than GoPro) says so in the
inspector.

#### From the picture

For a camera that records no motion data — most action cameras other than GoPro, phones, a dash cam
— choose **Steady ▸ From the picture ▸ Measure Motion**. Onboard Studio follows how the picture moves
from frame to frame (about thirty times a second), once per clip, and steadies it from that with the
same **Smoothing** and **Zoom**. It keeps the measurement, so the clip is not measured again unless
the file changes. It works best on a picture with plenty in it; blur, darkness or a plain sky make it
weaker, and it cannot tell turning from moving sideways, so prefer motion data when the camera
records it.

<!-- help-topic -->
#### With Gyroflow

[Gyroflow](https://gyroflow.xyz) is a free app that steadies clips from the camera's gyroscope,
corrects the lens and the rolling shutter, and handles footage recorded with HyperSmooth. Onboard
Studio can run it for you and show its steadied copy in place of the recording.

**Installing Gyroflow** (once):

1. Either, in Terminal: `brew install --cask gyroflow` (needs [Homebrew](https://brew.sh)), or
   download the macOS version from [gyroflow.xyz/download](https://gyroflow.xyz/download) and drag
   **Gyroflow** into your **Applications** folder.
2. Open Gyroflow once from Applications so macOS lets it run, then quit it. Onboard Studio finds it
   in Applications (or your own Applications folder) by itself; there is nothing to set up.

**Using it:** select the clip, then **Stabilisation ▸ Steady ▸ With Gyroflow ▸ Stabilise with
Gyroflow**. A progress bar follows the render — it takes a while, several times the length of the
clip for 2.7K or larger — and **Cancel** stops it. Gyroflow writes a steadied copy of each file of
the clip beside the recording (`GX010037-gyroflow.mp4`), at the recording's own size; when the
folder cannot be written to, the copies go into Onboard Studio's Application Support folder. The
recording itself is never changed.

Only the **picture** is taken from Gyroflow's copy. Gyroflow's files lose the GPS and motion data a
GoPro records (GoPro Player's stabilised export does too), so the embedded telemetry, the camera's
clock for syncing and the chapters all keep coming from the recording — and the copy has exactly the
recording's frames and length, so the sync you set still holds. If a copy goes missing, the
recording is shown again until you choose **Stabilise Again**. Gyroflow runs as a separate program:
it is licensed under the GPL, and is not part of Onboard Studio.

### Data

Every data input shows its format, channels and laps. Its *Attributes* section says what is mapped,
which session of the Logbook the mapping comes from, and how the import went, in a line, and **Map
Attributes…** opens the window where a misdetected column is fixed and every column's fate is listed
([Attributes](#attributes-what-your-channels-mean)). *Processing* offers resampling, smoothing,
speed/heading from GPS and calculated fields (`kph = speed * 3.6`): the session's in the Logbook, or for this
video alone, as **Settings** there says ([Smoothing, resampling and calculated
fields](#smoothing-resampling-and-calculated-fields)). *Laps* come from the file when it
has them, or from a start/finish line you pick on the map.

#### Speed where the GPS was unsound

A camera that has lost the sky goes on reporting speeds, often twice the car's, and a position
that jumps throws the speed with it. *Unsound GPS* in a data input's inspector decides what the
video shows there. With **Leave out speed where the GPS was unsound** on, as it is in every
video made since this version, those readings are not drawn — the stretches are the ones
[the Logbook's figures leave out](#how-good-a-sessions-gps-is). A stretch no longer than
**Bridge up to** (3 s at first) runs straight from the speed just before it to the speed just
after. A longer one shows no reading:

- a **dial** has no needle (or no arc) and its value reads `--`;
- **text** and a **bar**'s value read `--`, and the bar is left empty;
- the **Timing Panel**'s speed reads `-`, and its marker against the other lap is hidden;
- a **graph**'s line breaks, with no dot at the playhead and `--` for its value;
- a **track map** coloured by speed leaves those stretches uncoloured;
- an **indicator** that watches speed stays off.

The same goes for the speed against the best lap and for a calculated field worked out from
speed. A **Stat Card**'s top speed, of the session or of a lap, is the highest sound reading, as
in the Logbook. The data file itself keeps every reading: exporting telemetry, **Line Up with…**,
coaching and the import report read it as the file has it. A video saved by an earlier
version shows every reading, as it did, with the switch off; turn it on to leave them out.
The section says how many such stretches the file has. Each change is undoable.

A file that is not a logger's — a note, a picture, a clip with no GPS in it — is not added: the
status line says it is not a data file the app reads, names the first of the ones it does and
how many more there are, and **Help ▸ Supported Data Formats** lists them all (the supported files
are also below). The report of **Add Files to Logbook…** says the same of each file it did not
read.

A data file is read from disk once. A large log takes a few seconds to read the first time — when
it is added to the logbook, say; making a video from that session, opening **Coach…** or
**Replay…** on it, or adding the same file to a second video then starts without that wait,
each with its own settings. Change the file on disk and it is read afresh the next time it is
opened. What was read is let go after ten minutes unused, or sooner when the Mac is short of
memory.

Supported files: RaceChrono (CSV v2/v3 and `.rcz` archives), RaceRender CSV, GPX, TCX, Garmin FIT,
NMEA, Racelogic VBO, DJI SRT, GoPro GPMF (inside the clip) and generic CSV/TSV from most logging
apps. Details and column names are in [formats.md](formats.md).

#### Gauges that read the wrong column

**A gauge that reads past its scale says so.** When a dial or a bar spends more than a twentieth of
the session above the top of its scale, or below the bottom, its inspector says what it reads,
the range of that and its scale — *This dial reads RPM from canbus_29001, which runs from 0 to
11,200: above its scale of 0 to 8,000 for 50% of the session* — with **Map Attributes…** to choose
another column. The next step above the preview says *Check what 1 gauge reads* before it
suggests the export, with **Map Attributes…** and **Select Gauge**. Usually it means the gauge reads
the wrong column; if the column is right, widen the scale in the inspector and the words go.
Nothing about the gauge changes on its own: the video draws what it drew before.

**So does an RPM that rests while the car moves.** An engine keeps turning while the car moves, so a
dial, a gauge or a bar that reads the RPM and sits at the bottom of its scale for more than a fifth
of the time the car is moving — above 5 m/s, about 18 km/h — reads the wrong column, even if it
never leaves its scale: a brake pressure on a tachometer sits at nought down every straight. Its
inspector says so under *Rests While the Car Moves* — *at the bottom of its scale (0) for 64% of
the time the car is moving* — and the next step says it *sits at the bottom of its scale while the
car moves*. Only the RPM is held to this: a throttle, a brake or a clutch rests at nought as a
matter of course, and nothing is judged while the car stands.

#### The circuit and its corners

**A file that knows where the line is.** Racelogic VBO files record the start/finish line, and
any sector gates, as actual geometry — the only format that does. Add one and the line and sectors
come with it rather than being guessed from the trace, until you choose the circuit's own in the
Logbook ([Start/finish and sectors](#startfinish-and-sectors)). Opening a video you saved with an
earlier version never changes its line, whatever the file says.

**The circuit.** Onboard Studio recognises where you were driving from the GPS trace, against a
bundled list of 1,290 motorsport venues — nothing is fetched and nothing is sent anywhere for it
(what the app does look up is a session's weather and a circuit's aerial photo; see *The weather, looked
up* and *The circuit from above*). The
*Track* section names it. Where it guessed wrong or found nothing, choose the right one on the session in the
Logbook. For a file with laps of its own the section says how sure it is, and lets you search for another there;
*Not This Circuit* clears it.

**Corners.** The map numbers the corners when **Corner numbers** is ticked in its inspector's
*Outline* section; they are found from your own driving. Out of the box it
counts them 1, 2, 3 — which is not what your circuit calls them: Sonoma runs 1, 2, 3, **3a**, 4,
**4a**, and letter suffixes are normal everywhere. No public source publishes corner numbering, so
type the real names once, in the Logbook, with **Session ▸ Name Turns…** or the button on the circuit's
card ([The circuit's turns](#the-circuits-turns)), and they stay with the track.

Each number is written beside the line, on the outside of its bend where there is room, and never
over another number: two turns close together — a turn you added between two others — have their
numbers set apart, and a sector's number is kept clear too. Where a map is too small to fit a number
clear of the line, it goes where it at least clears the other numbers; no number is ever left off.
Make the map, or its **Label size**, bigger to give them room. A video saved before this keeps
its numbers centred on each corner, on the line, as it drew them.

Each name stays on its own turn. A lap does not always find the same corners — a kink near the line
counts on one lap and not the next — and a name is kept where the turn is, not as "the fourth
corner", so a lap with an extra kink does not move 3a onto turn 4. And a kink only a few of the
session's laps find is not a corner at all: the corners are the ones most of your laps agree on,
so your best lap having one kink more than the rest does not give the map, the sectors or Coaching
a corner the circuit does not have — and your best lap smoothing a gentle bend that the rest turn
through does not take one away. (With fewer than three laps there is nothing to agree, and
every corner counts. A video made before this keeps the corners it had.) A corner you leave
blank among named ones is not numbered on the map, and Coaching and Trends call it by the turns
either side of it, such as *3a–4*. Clear a name to take it off a turn.

A circuit with more than one layout keeps each one's settings apart: the session's **Configuration**
says which it drove, and has the start/finish, sectors and turn names of that one
([Configuration](#configurations-a-circuits-layouts) in the Logbook).

**Where they are set.** In the Logbook, once for the place: the line and the sectors with
**Start/Finish and Sectors…** ([Start/finish and sectors](#startfinish-and-sectors)), the turns with **Name Turns…**.
Every session there has them, and so has every video of those sessions: its *Track* and *Corners* sections only show
the circuit, the configuration and the names ([The laps are the session's](#the-laps-are-the-sessions)). So you set a
venue up once rather than once a session. A video with [laps of its own](#a-file-with-laps-of-its-own), as every one
from an earlier version has, keeps the ones it has and sets them in its inspector.

**What times a session in the Logbook.** The laps your logger counted, when the file has them. A
file with none but with a start gate of its own, as a Racelogic VBO can have, is timed by that gate.
Any other, such as a phone's log, or one you never drove a whole lap from the gate in, is timed by
the circuit's start/finish line: the one saved for the
[configuration](#configurations-a-circuits-layouts) you drove, when the turns or the line itself
show which that was. The laps are split into the sectors saved for the circuit; where nobody has
chosen any, by the sector gates in the file, else into three equal ones. It is the same whether you add
the file to the Logbook or to a video.

The session remembers the line and the sectors, and Coaching, Analysis and Replay go on using them
if you save others for the circuit. A session added with an earlier version learns its line the next time the Logbook reads its file for new figures. If the circuit's line was moved
before that, the Logbook keeps the lap times and figures it has, but those windows can no longer
find the laps in the file, and say so.

**Some circuits come set up.** Onboard Studio ships with the start/finish line — and at a few, the
sectors — of over a hundred European circuits, from [LapViz](https://github.com/lapviz/LapViz.Telemetry),
and with any circuit a driver has contributed. A file added at one of them starts with that line
as if you had saved it yourself, and the Track section says where the settings came from. At a
circuit with several layouts — Silverstone's Grand Prix, International and National — choose the
one you drove in **Configuration** and its line comes with it. Your own settings always come
first: they take the place of these, and **Use the Built-In Line and Sectors**, on the circuit's card, brings
the line and the sectors back. They name no turns; name those on the circuit's card. To share a circuit you have set up, see
[Contributing a circuit](tracks-and-sectors.md#contributing-a-circuit-584).

### Overlays

![A tachometer selected on the preview with handles around it, its label, position, size and scale in the inspector](images/inspector-gauge.jpg)

Speedometer, tachometer, custom gauge (the *Gauge Designer*: needle styles, sweep, ticks, colour
zones, face images), bar/level, 2D graph (against time, distance, the lap with a best-lap ghost, or another channel — see below),
g-force plot, track map (with a second vehicle and the lap coloured by any channel — see below), steering wheel, gear, lap counter, timers
(current/last/best lap, session, video time, time of day, delta to best), a **timing panel** (best,
previous and current lap with lap numbers plus speed-vs-best and time-vs-best lanes), a **stat card**
(the headline numbers — see below), **indicator
lights** (ABS, traction/stability, brake, warning triangle or text, lit when a channel crosses a
threshold, with hold time, flash and glow), text data with formatting and warning zones, shapes, text, images (data-driven rotation, opacity, flashing) and **Script** objects
that draw with JavaScript ([scripting.md](scripting.md)).

**Add Object** puts a new object where it covers nothing already on the frame. It tries its
usual place first; then, for a second of a kind, the place in line with the first — a **Brake
Bar** added after a **Throttle Bar** sits under it with a gap; then a small move from its usual
place, no further than its own size; then the standard places along the edges of the frame — the
foot, the top, the sides — so a **Brake Bar** added to the **Classic Dash** goes to the foot of the
frame rather than over the tachometer. When the frame is full it takes its usual place, a step on
from the last one added. A clip is not in the way: the overlays are drawn over it. Objects
already in the video never move.

Wherever the inspector asks for a channel it lists the file's channels by the attribute they are —
*Lateral G*, *Brake pressure (front)* — and a channel the file named itself by that name, with
where it came from: `analog_1 (CAN bus)`. Hover over a control whose one-word label does not say
enough, such as a needle's *Tail* or *Hub*, for a short explanation.

#### The track map's outline

The *Outline* section of a **Track Map**'s inspector says what the map is drawn from and what is
marked on it. **Draw from** chooses the line: **The track only** (every lap, but only where the car
drove the circuit, leaving out the pit lane, its entry and exit and the paddock; a session with too
few laps to tell them apart is drawn whole), **Reference lap only** (the lap sectors and deltas are
measured against: a crisper line) or **Whole session** (every position in the file). **Colour by
sector** gives each sector its own colour, **Sector boundary ticks** marks where one sector ends and
the next begins, and **Corner numbers** writes each turn's name beside it
(*Corners* under [The circuit and its corners](#the-circuit-and-its-corners) says where the names come from).
With ticks or numbers on, **Labels** and **Label size** set their colour and size.

#### A track map drawn as a road

A **Track Map** can draw the track as a road of its true width, with the car's dot on it, in place of the
single line: switch on **Road at its real width** in the **Road** section of its inspector. It is off until you
do, on every map.

The road is the tarmac between the circuit's [measured edges](#the-tracks-edges), which the Logbook reads off
the circuit's aerial photo. No photo is drawn: only where the edges are. A video takes a copy of them when
you add a data file driven at the circuit or choose the file's circuit, so its video looks the same on another
Mac, with no network and with nothing in that Mac's Logbook. A camera's own telemetry (**Use Embedded GPS**)
takes nothing of its circuit when it is added, so its edges are offered instead: click **Use the Circuit's
Edges** in the same section.

Where there are no edges to use, the switch is off and the line under it says why: the data file has no circuit,
the circuit's edges have not been measured, or the file has no complete lap to lay them along. To get them,
select the circuit in the Logbook and click **Track Edges…**. A file timed in runs draws its line, as its course
is not the circuit.

**Only measured edges are road.** Along a stretch where one side or the other is not known the map draws its
line. The one exception is a gap of up to 20 m between two measured places, which is joined up. The way through
the pit lane and the paddock is a line too, from where the car left the road to where it came back; a car that
only ran wide gets none. The section says how much of the lap has both edges. A
stretch the measuring was not sure of is drawn as road like the rest, as nobody watching the video could act on
the doubt; the section says there are some, and **Track Edges…** in the Logbook is where to look at them.

**Tarmac** sets the road's colour. On a small map a road 12 m wide would be thinner than the line it replaces,
so it is never drawn narrower than **Least width**, which is on the same scale as **Line width**. Raise it for a
map that is small in the picture, or set it to 0 for the true width at any size.

The map's other settings work on the road:

- **Line** colour and **Line width** are the two edges, and the line where there is no road. **Colour by
  sector** colours the edges and leaves the tarmac alone.
- The lap being driven, coloured by a [channel](#a-track-map-coloured-by-a-channel) or by time gained and
  lost, is a line on the tarmac along the way the car went. So are the reference lap, the other laps and the
  brake marks from the map's Coaching section. A corner the map follows shows that corner's road, close enough
  to see how much of it was used.
- **Sector boundary ticks** go from edge to edge, and **Corner numbers** stand clear of the road.

When the circuit's edges change in the Logbook — measured again, put right by hand or removed — what a video does
depends on where it has its laps from. The data file's **Laps** section says which: **Laps timed by** and **Edit in
Logbook…** are there for a file that has its session's.

- **A video that has its laps from the Logbook takes the new edges by itself**, at once or when you next open it, and the
  status line says so: *This video followed the Logbook, where the track's edges changed.* It is not a step of Undo in
  the video. To have the old edges back, choose **Edit ▸ Undo** in the Logbook, and the video follows that too.
- **Any other video keeps the edges it has**: one saved by an earlier version, or one whose session nothing times yet.
  The **Road** section, and the data file's **Track** section, say that they differ and offer **Use the Circuit's
  Edges**, or **Remove This Video's Edges** where the Logbook has none. Either is one step, and **Edit ▸ Undo** takes it
  back. **Import Track Definition…** in a file with laps of its own changes that video's edges when the file you choose
  has some, and otherwise leaves them.

A video saved before there were track edges has none and draws what it always drew, until you take the circuit's the
same way.

#### A track map saved with an Apple Maps picture

A **Track Map** draws the circuit on its own, over the video or its panel. Earlier versions could put
a picture from Apple Maps behind it: a street map or a satellite picture. New Track Maps no longer
offer one, because Apple's terms for Maps pictures do not expressly allow them in a published video.
That is our reading of the terms, not legal advice.

A video saved with a picture still opens, plays and exports as it was saved. Select its Track Map,
and **Map Background** in the inspector says which picture it has. **Remove Background** takes it
away; **Edit ▸ Undo Remove Map Background** brings it back. The section is not there on a map without
a picture. A template you saved with such a map, or a copy of the map, brings the picture along, and
it can be removed there in the same way. An object style does not: a map given another's style keeps
the picture it has, or stays without one.

The picture is kept on this Mac while it is in use. One that no video has used for 30 days is
deleted, and fetched from Apple Maps again if you open a video that needs it. Fetching needs a
network connection; without one the map draws without its picture until it can be fetched.

#### A track map coloured by a channel

A **Track Map** can paint the lap being driven by any channel the file has: **Lap Colour ▸ Colour
by** in its inspector. Speed shows where you were slow and fast all the way round, the brake
pressure where the brakes went on, the throttle where you were flat, lateral G how hard you were
cornering. The line goes from the session's lowest value to its highest across the whole session,
so a colour means the same speed on every lap: a lap that never reaches red never reached the speed
the others did. The slow out-lap and the pit lane do not stretch the scale. As each new lap starts,
the map paints that lap; outside a lap the outline stays its own colour.

A **legend** along the map's foot names the channel and its range in the unit the object shows it
in, such as *Speed 61–182 km/h*; the circuit is drawn above it, and **Legend** hides it on a small
map. Colouring by time gained and lost (in the map's Coaching section) paints the same line, so
choosing one turns the other off.

The colours are the same on every map: blue, green, yellow and red, lowest to highest, unless you
change them in **Settings ▸ Maps**. **Restore Default Colours** puts them back.

Every slider in the inspector has a box beside it holding its exact value, in the unit shown after
it: a crop of `12` %, a smoothing of `1.5` s, a lens yaw of `-90` °. Type a value and press Return
or Tab to set it — anything past the end of the slider stops at that end — or press ↑ and ↓ in the
box to step it. Typing a value is one step to undo, as a drag of the slider is.

#### Graphs: what is coming, and one channel against another

A graph against **Time** or **Distance** shows the current moment in the **middle** of its window,
marked by a line, so the braking point you are about to reach is on the right while the corner you
have just left is on the left — the data is all loaded, so the future is known. **Now at** slides it
anywhere from the left edge (all of the window still to come) to the right edge (all of it past, as
a strip-chart recorder draws); type a percentage in its box to place it exactly, or click **Middle**
to put it back in the centre. **Line at now** turns the line off. Graphs in videos saved before
this keep drawing at the right edge, as they did.

**Horizontal axis ▸ Another channel (X-Y)** plots each series against a channel you choose instead
of time: longitudinal against lateral G for a G-G diagram, throttle against speed, brake pressure
against speed. The last *Trail* seconds are drawn as a line that fades out behind a dot at the
current moment, and the horizontal range fits the trail unless you set *Horizontal min* and *max*.
A series on its own scale keeps it here too.

**Throttle and brake.** **Add Object ▸ Throttle Bar** and **▸ Brake Bar** add the two a driver
looks for first, each called by its name in the sidebar; **Bar** is the plain one, for any other
channel. A brake is recorded differently by every logger — a pedal position in one, a line
pressure in another, a switch in a third — so the brake bar reads the file's brake channel when
it has one, else its brake pressure (front, then rear), else a column the logger named for the
brake (not a brake temperature or the brake bias), and takes its scale and its unit from the
file: 0–100 % for a position, the pressure's own range and unit, off and on for a switch. A channel
the file gives no unit shows none. A bar you saved before keeps the caption it has. The inspector's
channel picker changes which it reads.
When the file has none of them the step before Export says the bar has nothing to draw
([Getting started](#1-getting-started)).

Switching a bar between **Horizontal** and **Vertical** turns its frame with it, about its centre,
so a long thin bar becomes a tall thin one rather than a stub in a wide box; a frame you had
already shaped for the new direction is left as it is.

#### Stat card and the Social template

A **Stat Card** (Add Object ▸ Stat Card) puts the session's headline numbers on one card, for a clip
you share: a title — `{track} · {date}` at first, filled from the video's details — then the best
lap and its number, top speed, the optimal lap (best sectors spliced together, when the data has
sectors) and how many laps were completed. Switch *Counts* to **The lap at the playhead** and the
card follows whichever lap is playing instead: its time, how far off the best it is (or *Best lap*),
and its top speed. Each number can be turned off; top speed is in the card's own speed unit, and
leaves out the readings where the GPS was unsound
([Speed where the GPS was unsound](#speed-where-the-gps-was-unsound)).

The card can also show a straight-line session's **0–60 time**, **Quarter mile** (with its trap
speed) and **60–0 braking distance**, from its
[performance runs](#performance-runs-060-the-quarter-mile-and-stops): 0–100 km/h, 402 m and 100–0
km/h when the card reads km/h. Counting the whole session, they are its best. Counting the lap at
the playhead, they are the start or the stop playing, and the best between them. They are off
until you turn them on, and the inspector says so if the card's data file is not measured.

**New from Template ▸ Social (9:16)** lays a video out for a phone: 1080 × 1920, the whole
16:9 picture as a band across the middle rather than cropped to a sliver, a lap-following stat card
above it, and the lap timer, speedometer and track map below.

To share one lap without re-laying your video, put the playhead in it and choose **Video ▸
Export Lap as Vertical Video…** (⇧⌘E), or right-click a marker in the sidebar and choose **Export as
Vertical Video…** — a range marker exports its own range, a point marker the lap it falls in. The
sheet shows the stretch it will export; **Export…** writes `<video> – Lap 7 (vertical).mp4` at
1080 × 1920, laid out by the Social template, with your video's channels, units, font, frame rate
and codec. The video itself is left exactly as it was. When it finishes, **Reveal in Finder** or
**Upload to YouTube…** from the same sheet.

#### Deleting an object

Select it and press ⌫, or choose **Edit ▸ Delete** or **Video ▸ Delete Selected Object**; with
several selected, all of them go. It is one step of **Edit ▸ Undo** (*Undo Delete Speedometer*). A
locked object is not deleted until it is unlocked, and while a picture tool is on (Crop, Frame)
nothing is. While you are typing in a field of the inspector, **Edit ▸ Delete** deletes the text
selected in it, not the object.

#### Copying, pasting and duplicating objects

Select one or more objects, in the sidebar or on the picture, and choose **Edit ▸ Copy** (⌘C) or
**Edit ▸ Cut** (⌘X); **Edit ▸ Paste** (⌘V) adds them to the video in front, on top of the others
and selected. **Edit ▸ Duplicate** (⌘D) copies and pastes in one step and leaves what you had
copied where it was. Each is one step of **Edit ▸ Undo** (*Undo Paste RPM*, *Undo Duplicate 3
Objects*).

A copy draws exactly as the original does: its kind and every setting, its name, opacity, font
and units. It comes unlocked, so it can be moved straight away. It goes where the original was,
or a little down and to the right when something is already there, so pasting twice leaves a
cascade rather than a stack; several objects keep their arrangement, and objects grouped together
come as a group of their own. Cut takes what Delete would: a locked object stays, and is not cut.
The clip's picture is not copied — it is the camera's place in the frame — and while a picture
tool is on (Crop, Frame) none of these is.

In the same video, a copy reads the same data as its original and shows in the same segments.
Pasted into **another video**, it reads that video's data instead, as a template's objects do:
a light, a steering wheel, a G plot or a bar whose channel the other file has not got takes the
one that file has for the same thing, with its scale fitted to it; an image comes with its file.
Segments belong to their video, so a copy shows wherever the other video shows it. While you
are typing in a field of the inspector, Cut, Copy and Paste are the field's, for its text.

To give one object another's look without copying it, use **Video ▸ Copy Object Style**
([Locking and grouping](#locking-and-grouping) ends with how).

#### In front and behind

The sidebar lists objects front first: the one at the top is drawn over everything below it.
Select objects and choose **Arrange ▸ Bring Forward** (⌥⇧⌘F) or **Send Backward** (⌥⇧⌘B) to move
them one place, or **Bring to Front** (⇧⌘F) and **Send to Back** (⇧⌘B) to move them all the way;
the same commands are on each object's right-click menu. Or drag a row up or down the sidebar. A
group moves as one, and each change is one step of Undo.

#### Locking and grouping

A finished object can be **locked** (**Video ▸ Lock**, ⌘L, the padlock beside it in the
sidebar, or *Locked* in its inspector): it still draws and still edits in the inspector, but a
click on the preview goes straight through it to whatever is behind — the clip, usually — and
the arrow keys and the delete key leave it alone. It is outlined in dashes. ⌘L again unlocks it.

⌘-click or ⇧-click objects in the sidebar (or ⇧-click them on the preview) to select several;
dragging or nudging any of them moves them all. **Video ▸ Group** (⌥⌘G) keeps them together:
a click on any member on the preview selects the whole group, which moves, resizes from one box
and nudges as one, and locks as one. Clicking a member in the sidebar selects just that object,
to edit it on its own. **Ungroup** (⇧⌥⌘G) separates them again. As in Keynote, locked objects
are unlocked before they are grouped, and a group that deleting leaves with one member stops being
a group.

Every object has a position and size in percent of the frame, opacity, mirror and an RGB mask.
Copy/paste a style between objects (**Video ▸ Copy Object Style**, ⌥⌘C and ⌥⌘V) or save it as
an `.onboardstyle` file; **Edit ▸ Copy** copies the object itself (see
[Copying, pasting and duplicating objects](#copying-pasting-and-duplicating-objects)). Save a whole layout as a template to reuse it on the next session (see
*Your own templates* below).

#### Your own templates

**Video ▸ Save as Template…** saves the layout — objects, fonts, segments, output size and
export settings, but not the clips, data files or the video's details — under a name, with a
picture of what is being saved. Saving under a name you already use says so and offers **Replace**.

Your templates sit beside the built-in ones in the **Templates** window (**Window ▸ Templates**,
or **Templates…** in the Logbook's New Video menu), in **File ▸ New from Template** and in the
Logbook's New Video menus, each card with a picture of its layout — a map in it drawn on a
made-up circuit, since a template has no data; click a card to start a video with that layout. Right-click
one of yours to **Rename…**, **Duplicate**, **Show in Finder**, **Export…** it to share, or
**Delete…** it (it goes to the Trash). **File ▸ Import Template…** adds a template someone sent
you, and so does double-clicking an `.onboardtemplate` file in the Finder; it keeps the file's
name. **Video ▸ Apply Template** puts any template's layout onto the video you are in.

#### See-through overlays

Every colour in the inspectors has an opacity, every object has its own **Opacity**, and the
video inspector's **Overlay opacity** fades all gauges, maps and readouts together. For the look
of manufacturer track apps start from **Video ▸ Apply Template ▸ Glass Cockpit**: a band that
fades from clear to dark behind the instruments (any **Shape** can take a *Gradient fill*), ring
gauges with glass faces, a g-force trail, plain lap text without boxes, and a **Steering Wheel**:
a translucent rim whose yellow top-centre marker turns with the steering angle. The wheel is meant
to be wide and to hang below the frame so only its upper arc shows. It binds itself to your
logger's steering channel (any channel whose name starts with "steer", or `SWA`) and picks the
scale from its values: degrees, radians, or a −1…1 channel; **Invert direction** covers loggers
that count a right turn as negative.

**Cockpit with Graph** adds your inputs to that look. It keeps the wheel, the fade and the dials,
with the tachometer turning yellow from 6,500 rpm and red from 7,200. Across the top runs the
best / previous / current lap strip with the speed and time differences to your best lap. On the
left, the g-force trail sits beside brake and throttle bars, each with its light above it (ABS
over brake, traction over throttle). On the right, a graph traces brake and throttle over ten
seconds with now in the middle, so you see the braking point coming as well as the one just
gone. The lights find your logger's ABS and stability channels as the Indicator templates do.
The bars and graph read the **Brake** and **Throttle** attributes; if your logger only records
brake pressure, point the Brake attribute at that column in **Attributes**, or pick the channel
and range in the bar's inspector.

#### Deltas to your best lap

No script or pre-processing is needed for delta readouts. Whenever the data has laps, Onboard Studio
adds two channels that any object can use (bars, graphs, text, gauges, indicator lights, scripts):
**`lapDelta`**, the seconds you are behind (+) or ahead of (−) the session's best lap at the same
spot on the track, and **`speedDelta`**, your speed minus the best lap's speed there. Both compare
by distance travelled since the start of the lap, and the best lap is the quickest full lap of the
whole session, so the first lap already has a delta and the best lap reads zero. **Add Object ▸
Delta Bar ▸ Time** and **▸ Speed** are ± bars that grow left or right of a zero mark in
green or red; any bar becomes one with **Fill from zero**. The Delta timer and the Timing Panel
can compare with the *session best lap* (the default), the *best lap so far* (what a live lap
timer shows) or the *previous lap*.

A Timer set to **Best lap** shows the **Session best lap** from the first frame, with its number,
so a video of your best lap reads that lap's own time throughout. Choose **Best lap so far** under
it for what a live timing screen shows: the quickest lap finished before each moment, which on the
best lap itself is still an earlier lap until that lap ends. A timer in a video saved by an
earlier build keeps showing the best lap so far.

A Timer set to **Projected lap** shows what the lap in progress will come to if the rest of it goes
as the lap it compares with did: that lap's time plus the delta now, as a lap time (`1:32.45`),
green while it is on course to beat it and red while it is not. On the best lap it reads the best
lap's time throughout, and as a lap finishes it arrives at that lap's own time. The same number
against the session's best lap is the **`projectedLap`** channel, for a graph or a digital readout.

#### Indicator lights and your logger

Every logger names its ABS / stability / brake channels differently (a RaceChrono CAN export may
put them in `analog_1` / `analog_2`, an AiM or MoTeC file in `ABS Active` or `DSC`, a switch in
`brake_switch`). **Add Object ▸ Light** offers the three, **ABS**, **Traction** and **Brake**. The
ABS and Traction templates start unbound and look through the data
input for a channel whose name mentions ABS, DSC, TCS, ESC, ESP, traction or stability; the Brake
template uses the `brake` channel when the file has one. When nothing matches the inspector says
so: pick the channel yourself. Under **Threshold** the inspector shows the channel's range in this
file ("In this file: 512 … 2800") and **Suggest** puts the threshold half way for on/off flags or
a tenth of the way up for analogue levels behind a plain light. Any channel and any level work; the
condition can be ≥, ≤, = or ≠.

The timing panel's headings, lap numbers and comparison lap (best or previous) are settings too.

#### Video details and title cards

The video inspector's **Details** say what the video is of: **Track**, **Car**, **Driver**,
**Event**, **Session** and **Date**, plus any detail of your own — *Add Detail…* and call it
*Tyres*, *Class* or *Setup*. Adding a data file fills in whatever it knows and nothing you have
typed: a RaceChrono export names its track and driver, and most loggers say which day they
recorded; a file that does not name its track takes the circuit it was recognised as.
**Fill In from Data** does the same later, for a video started before details existed.

Any **Text** object shows a detail by naming it in braces — `{track} · {date}`, `{car} on
{tyres}` — and **Insert Detail** in its inspector adds one without typing, each item saying what
it stands for now. **Add Object ▸ Title Card** starts with `{track} · {date}`. A detail with
nothing entered stays in its braces, so a title card asks for what is missing rather than
quietly leaving a gap. `{pb}`, `{pbDate}`, `{pbCar}`, `{trackDays}` and `{visits}` come from the logbook ([Personal bests](#personal-bests)), and
Insert Detail lists them under **From the Logbook**. Details belong to the video, not to templates: a template with a title
card picks up each video's own track and day.

#### Fonts

Every object that draws text has a **Font** section in its inspector: a font, a typeface within it
(*Bold*, *Condensed Medium*, …) and, for objects without a size of their own, a **Text size** from
50 % to 200 %. The font reaches all of the object's text at once — a gauge's tick labels and
readout, a timer's caption and time, a map's corner labels. Numbers stay one width in any font, so
a changing readout does not shuffle sideways.

To set one font for the whole video, choose **Video ▸ Show Video Details** and use the video
inspector's **Font** section. Objects follow it until they choose their own: their pop-up reads
*Video Font (Futura Bold)*, and choosing it again goes back to following. *Built-In* is how the
app drew before fonts could be chosen — labels in Helvetica Neue, numbers in Menlo — and is what a
video saved before this keeps.

A video opened on a Mac without its font says so under the pop-up and draws that text in the
built-in fonts rather than a substitute, until the font is installed. Copy and paste a style
(**Video ▸ Copy Object Style**) and the font goes with it.

#### Units on an object

An object shows its channel in whatever the attribute's *Shows* unit says, and a **Unit** picker
on the object overrides it for that one object — a second brake bar in psi beside one in bar, an
altitude readout in feet in a video working in metres. *Automatic* follows the attribute, and
the caption says what that currently amounts to. Only units the channel can actually be converted
into are offered, so a temperature gauge is never asked whether it would like to be in bar.

Speed keeps its own picker (mph, km/h, m/s), which is what videos saved before attributes existed
already use. Speed is labelled km/h on the gauges and readouts of a new video, as everywhere else
in the app; a video saved by an earlier build goes on labelling it kph, as it did.

With nothing chosen anywhere — the object, the video and **Settings ▸ Units ▸ Speed** all on
*Automatic* — speed is shown in the unit the data file recorded it in when that is mph or km/h. A
file that records metres per second, as RaceChrono's CSV does, is shown in your region's road unit
instead: mph in the United States and the United Kingdom, km/h everywhere else. The caption under
the picker says which it is and why. The Logbook, Trends, Coaching and Replay have no one file to
ask, so they show the unit chosen in Settings, and your region's when that is *Automatic*. Choose
m/s at any level and you still get it. A video saved before this keeps what it showed: its
speedometer goes on reading m/s, and its coaching notes km/h and metres, until you choose a unit.

A gauge or bar **added** while a data file is loaded takes its scale and unit label from what that
channel actually reads, rather than the template's 0–100 %. A brake pressure running to 1900 kPa
gets a 0–1900 kPa scale instead of a bar pinned at full all lap. Opening a saved video never
rescales anything: it renders the way you left it.

A speedometer's dial is fitted to the unit it shows as well as to the car: for a session that
reaches 130 mph it runs 0–160 in steps of 20 in miles per hour and 0–240 in kilometres per hour,
with a little room above the top speed either way. That happens when you add the speedometer, and
for a template's speedometer when its video first gets a data file, since a template is laid out
before any file is known. A dial whose scale you have set yourself is left as you set it, and so
is one in a video saved earlier: there the scale is still the 0–160 it was saved with, and
**Maximum** and the ticks in the inspector are where to change it.

The scale follows the unit when you change it, too — **Speed unit** on the object, or **Speed** in
the video's units — in the same step, so one Undo takes both back. A dial or a speed bar still
as its file fitted it becomes the one the new unit would have had from the start, and changing
back restores it exactly. One whose scale you set keeps the speeds it ran between, rounded outwards
to round labels (0–200 mph becomes 0–350 km/h), and its coloured zones move with it.

A dial also keeps up with a unit that changes without your touching the video: **Speed** in
**Settings ▸ Units**, for the dials left on *Automatic*, or a data file recorded in another unit.
Its scale knows which unit its numbers are in, so it is drawn with the same speeds at its ends and
round labels in whatever unit is shown, and the inspector's **Minimum**, **Maximum** and ticks
show the dial as it is drawn. Nothing in the video changes until you edit it; put the unit back
and the dial is exactly as it was. Type a number there and the scale is from then on in the unit
you typed it in.

A video saved by 0.37 or earlier is the exception, because opening a video never changes how
it renders: its dials keep the numbers they were saved with whatever the unit, as they always did,
until you change the unit or the scale of one in the inspector. From then on that dial follows too.

### The timeline

A segment starts at a video time and changes any object's visibility, position, size or opacity
from then on; anything not changed is inherited from the previous segment. Use them for camera
switches, hiding gauges during a pit stop, or moving a map when the picture-in-picture appears.
**Add Segment at Playhead** (**⌘K**) creates one; drag its left edge to move it (later segments
follow); the inspector shows which properties the segment overrides.

#### Markers

A marker is a named point — or a stretch — worth coming back to: a braking reference, an
incident, the start of a sector.

- **M** drops one at the playhead; **⌘M** drops one and asks for its name straight away, pausing
  playback so you can type. **⇧↑** and **⇧↓** walk to the previous and next marker.
- Markers appear in the lane above the clip bars and in a **Markers** list in the sidebar; click
  either to jump to one. Select one and the inspector gives it a name, a colour, a note and a
  *Length* — leave the length at 0 for a flag, or set it to draw a bar across a stretch.
- **Where a marker belongs matters.** With an input selected when you press M, the marker belongs
  to that input and is stored in *its* time, so re-syncing or re-speeding that input carries the
  marker along with it. With nothing selected it belongs to the timeline and stays at that
  timecode. The inspector says which kind you have.

#### Splitting and trimming

Select a clip on the timeline and **⌘\** cuts it at the playhead (**Video ▸ Split at
Playhead**). You get two independent halves that can be trimmed, moved and re-synced separately,
and the picture runs on unbroken across the join.

A split adds a second input *and* a second camera object, with a timeline segment that swaps them
over at the cut. That is because a segment can show and hide objects but cannot change which
input an object plays — so without the extra object the second half would sit on the timeline and
never appear. Both show up in the sidebar named after the original (`Camera 2`, and so on).

**⇧[** drops everything before the playhead (**Video ▸ Trim Start to Playhead**) and **⇧]**
everything after it (**Video ▸ Trim End to Playhead**). Everything here is non-destructive — the files are untouched and
**⌘Z** puts it all back.

**Data files split and trim the same way.** Select the data bar instead of a clip and the same
commands apply, with the trim shown in seconds of the file in the inspector's *Trim* section.
Trimming data is applied *before* laps are worked out, so trimming an out-lap away stops it being
counted and stops it competing for the best lap — rather than leaving it in place renumbered.
Splitting data duplicates the gauges reading it, for the same reason splitting a clip duplicates
the camera.

**A RaceChrono session's laps are the ones RaceChrono timed.** Lap 1 begins the first time the car
crosses the line and is a whole lap; the drive out of the pits before it is not a lap. The
session reads the same whether you add its `.rcz` archive or its CSV export. Videos saved
before this was put right keep the laps they had — the archive's lap 1 with the out-lap in it, the
CSV's lap 1 marked partial — so nothing in a finished video moves; add the data file again to
have it read afresh.

**A RaceChrono session that was resumed is read whole.** Stop a session in RaceChrono and resume
it later and the `.rcz` archive holds every stretch it ran for. All of them are read, as one
session: the laps of each outing, with the time in the paddock between them, and the lap being
driven at each stop as an unfinished lap. Distance carries on from one outing to the next. Set a
start/finish line and the laps are timed from it within each outing: the lap you were on at a stop
ends there, and the next begins the first time you cross the line after resuming. A video saved by
a version that read only the first outing keeps reading only that — its best lap and its lap count
are what its gauges show — so add the data file again to have the rest.

The CSV export of a resumed session has the same laps. A video saved by a version that timed a lap
from each stop to the first crossing after it keeps that lap, so add the data file again to have the
laps as they were driven.

There is no separate "split at marker" or "trim to marker": jump to the marker with **⇧↑** /
**⇧↓**, which puts the playhead on it, then split or trim. That is how Resolve works too, and one
command cannot disagree with another about where the cut goes.

#### Laps

Each data file gets a bar on the timeline with a divider at every lap, numbered where there is
room. The laps come from the file's own timing, so re-syncing the data slides its laps along with
it rather than leaving them behind.

Every data file has a lane of its own, in the order the files are listed on the left, with its name
at the right-hand end of its bar. With a second logger in the video — an ECU or CAN log of the same
drive (*A second logger* under [Clips](#clips)) — the two bars sit one above the other, each placed by
its own sync, so you can see where each begins and where their laps fall against the other's and
against the clip. Click a bar to select that file and see it in the inspector. The timeline grows by
a lane for each file up to three. With four or more, or in a window too short to leave the preview a
usable size, the lanes keep their height and scroll up and down.

**⌥↑** and **⌥↓** jump to the previous and next lap (**Marker ▸ Previous Lap** and **Marker ▸ Next
Lap**), reporting
the lap number and its time in the status line. Going back from mid-lap lands on the start of the
lap you are in, as previous-edit does in an editor; a second press goes to the one before.

Laps that fall past the end of the video cannot be reached — the timeline ends when the picture
does. The bar ends there too: a log that runs on after the camera stopped, or one chapter of a
longer recording, shows the part of the file that the picture covers, with its laps under the
times on the ruler.

#### The laps are the session's

A data file you add to a video becomes a session in the Logbook, and the video has that session's laps:
what times them, the circuit and its configuration, the sectors, and what the turns are called. So a
circuit is set up once, and every video of the session agrees with the Logbook on which lap was lap 7
and what it took. The same goes for a video you make from a session. With the inspector on the data
file, **Laps timed by** and **Split into** say what they are, and **Edit in Logbook…** opens
**Start/Finish and Sectors…** on the session, where they are changed
([Start/finish and sectors](#startfinish-and-sectors)).

**When you change them there, the video follows**, at once if it is open, else when you open it. The
status line says what changed: *This video followed the Logbook, where the sectors changed.* It is no
step of the video's Undo; undo it in the Logbook, and the video follows that too. If the laps are other
laps now, the one you coach, the one it is read against, the two of Compare Laps and the laps you export
are found again by when they were driven. Where a lap is not there any more, Coaching goes back to the lap
at the playhead and to the session's best, Compare Laps to the best lap, and the export to the laps that are
left, or the whole project. With no whole lap left, Compare Laps is turned off. A lap of *another* session that you picked by
its number keeps that number.

**A session nothing times yet** has no laps to give. The video then proposes a start/finish line from the
driving, for this video only, and you can set one in the inspector, with the controls of
[a file with laps of its own](#a-file-with-laps-of-its-own). Nothing of that is written to the
Logbook unless you ask for it. To keep what you set for the circuit, choose **Save Start/Finish, Sectors and Corner Names
for This Track**; or place a line in the Logbook, with **Edit in Logbook…** or from the circuit's card. Either way the
session has its laps then, and the video has them from it. At a place the app does not know there is nothing to save it
for, so place the line in the Logbook. Two of those controls are not there for such a session: **Use the Built-In Line and
Sectors**, or **Remove…**, is on the circuit's card alone, and so is **Import Track Definition…**, except that at a place the
app does not know the inspector has it, for this video only.

**Runs are the other way round.** Their start and finish are placed in the video
([Runs](#runs-autocross-hill-climbs-and-stages)) and kept on the session; another video of the session gets them.
A file with laps of its own changes nothing on its session when you open the video: only a start or a finish that you
change there goes to it.

**Some files have laps of their own**: every one in a video from an earlier version, and a few others.
[A file with laps of its own](#a-file-with-laps-of-its-own) says which, what you set in them, and how such a file is made
to follow its session.

#### Runs: autocross, hill climbs and stages

A circuit is timed in laps, from one line round to the same line. An autocross, a hill climb or a
rally stage is timed in **runs**, from a start line to a different finish line. Select the data
file and, under **Laps** in the inspector, set **Timing** to **Runs**. The app suggests both lines
from the driving: the start where runs set off from a standstill, the finish where they were last
at speed before the car stopped, and the status line says how many runs set off and how many
finished. Both are a few metres off the real lines at best — the start is where the car first
moved, the finish where it began to slow — so check them on the map. **Suggest Start and Finish
from the Data** asks again; **Use Current Preview Position as Start** and **…as Finish** move either
to the preview, or type where it is, which way it is crossed and how wide it is. With nothing that
sets off from a standstill to go on, both are put where the preview is. A Racelogic VBO file that
recorded a start and a finish gate is timed in runs between them as soon as it is added.
Set **Timing** back to **Laps** and the start stays as the start/finish line. The session in the Logbook then has the laps
it gives, and says so under **Laps timed by**: the circuit's line, or a line of its own. A line you set in
the video while a file is still being added is kept there and in the session, in place of the circuit's, as long as the car
crosses it.

Runs are told apart by the car **stopping** between them, as it does when it is staged at the start
and after it slows down past the finish, so a course may pass through either line on the way round:
a run lasts from its first crossing of the start to its last crossing of the finish before the car
next stops. Each line counts only the way the course crosses it, so the drive back down a hill climb
is not a run. A run that never reached the finish is listed as **DNF**.

The inspector lists every run with its time. On the timeline the driving between runs is shaded
and unnumbered, **⌥↑** and **⌥↓** go from run to run (*Run 2 — 0:51.97*), a Timer showing the
current lap reads **RUN**, and the export sheet offers **Runs** and **Every run, one file each**
(*Autocross – Run 2.mp4*), finished runs only unless you say otherwise. Compare Laps and the Coaching
window list runs too; the fastest rolling lap is not offered, because an open course has nothing to
roll into. **Timing ▸ Laps** goes back to laps, and Edit ▸ Undo undoes either choice. The session's
entry in the Logbook follows when you change either line, on its course ([Runs and courses](#runs-and-courses)). You can also
time the session in runs in the Logbook, with no video ([Timing a session in runs](#timing-a-session-in-runs)).
Opening an older video of the session, whose file has laps of its own, does not put back the lines that video has.

#### Sectors

A lap split into parts tells you *where* the time went, not just how much. Select the data file
and open **Sectors** in the inspector. A video that has its laps from the Logbook is split as the session is
there, by the circuit's sectors, and the inspector says how; **Edit in Logbook…** changes it
([Start/finish and sectors](#startfinish-and-sectors)). There are three ways to split a lap, in the Logbook's
sheet and, for a [file with laps of its own](#a-file-with-laps-of-its-own), in the inspector:

- **Equal distances** (the default) cuts the fastest lap's distance into three. It needs no setup
  and works anywhere — a circuit, an autocross, a hill climb.
- **On the straights** puts each boundary on the nearest straight instead, so a sector never cuts
  a corner in half. The corners are found from your own driving; nothing here knows the venue.
- **Gates I place** uses lines you add, crossed in the order you drive them: on the sheet's map, or in the inspector
  at the preview position.

The inspector then lists each sector's best time and the lap it came from, and the **theoretical
lap** — every sector's best added together, the lap you have already driven in pieces.

Add a **Sector Times** object to put them on the video. Finished sectors show their time and how
it compares; the sector you are in counts up in the highlight colour; the ones ahead stay blank.
**Compare with** chooses the yardstick: the best that sector was driven all session, the same
sector on your best lap, or on the lap before. Crossing the line holds the finished lap up for a few
seconds, which is the only moment its last sector can be read.

No source of sector definitions exists that this app could ship — circuits do not publish them in
any readable form, and the one dataset that has them is licensed so it cannot be used here. That
is why sectors are derived from your driving or drawn by you.

#### A file with laps of its own

These have laps of their own:

- every data file in a video saved with an earlier version, which opens as you left it until you ask for the
  session's;
- another logger's file for the same session, and another app's export of a session the Logbook has;
- a file added while **Settings ▸ Logbook** keeps added files out of the Logbook;
- a data file you relink to a different file: it keeps the laps' line, the sectors and the turns it had, and says that
  it no longer has them from the Logbook.

**What you set in it.** Under **Laps** the start/finish line: tick **Detect laps from a start/finish line** and drag the line
on the track map, choose **Use Current Preview Position as Start/Finish**, or type where it is; **Suggest a Start/Finish
from the Data** proposes one from the driving. Without a line the laps are the file's. Under **Sectors** how each lap is split, under **Track** the circuit and the
**Configuration**, which brings the start/finish, sectors and turn names kept for the one you choose, and under **Corners**
the turn names. All of it is this video's alone, and each is a step of its Undo.

**To keep it for the circuit**, choose **Save Start/Finish, Sectors and Corner Names for This Track** under **Track**. It
does what setting them in the Logbook does: the sessions there are timed and split again, and the videos that have their
laps from them follow. So the app asks first: *Save these for Thunderhill Raceway Park? Times 4 sessions here again; 5 keep
their file's laps. Videos that follow them change too.* **Save** does it and **Cancel** changes nothing. Where no session
is timed or split again, as when only the names are new, it is done at once. What the video has none of stays as the circuit
has it: turns with no names, and three equal sectors, which leave the circuit's own. So do the plan and the track's edges.
From a file timed in runs only the turn names are saved, as the start and the finish belong to the session's course.

**Undo is in the Logbook**, as it is the circuit that changed: **Edit ▸ Undo Save Start/Finish, Sectors and Turns** there,
or **Undo** in the line at the foot of its list, which says what was saved and what came of it. It waits for you if the
Logbook was closed. The video's status line says how far the sessions have come, and you can close the video meanwhile.

**Import Track Definition…** reads a file another driver gave you, for this video and for the circuit. If it times or
splits sessions again, the app asks first: **Import** gives it to the circuit and to this video, **For This Video Only**
leaves the circuit as it is, and **Cancel** changes nothing. Where no session is timed or split again, both have it at
once. A file for another circuit than the video's is always asked about: **Import** and **For This Video Only** both move
this video's file to that circuit, and the question says so. The video's part is a step of its own Undo, and the circuit's one of the Logbook's. For a place the app does
not know it is for this video only. **Export Track Definition…** writes such a file
([A circuit's track definition](#a-circuits-track-definition)). **Use the Built-In Line and Sectors**, or **Remove Start/Finish and Sectors**
where the app came with none, does what it does on the circuit's card: the turns, the edges and your plan stay, and this
video keeps what it has.

**To have such a file follow its session**, choose **Use the Logbook's Laps and Sectors…** under **Laps** in the
inspector. It is there when the file is the very one the Logbook has the session from and the Logbook says what times
that session: so for a video from an earlier version, and for a file you relinked and have relinked back. The app reads
the file both ways and tells you what the video would show otherwise before it does anything: how many laps there are
and what times them, the best lap, whether a start and finish of runs that you set in the video go, whether what was
recorded after a pause is read too, which numbers the laps you coach, compare or export would have, how each lap is
divided, the circuit, the corners and their names, the track's edges, and the laps of other sessions that it is read
against. What stays the same is not mentioned, and with nothing to mention it just begins to follow. **Use the Logbook's** does it,
and **Cancel** leaves the video as it is.

Afterwards the video follows the Logbook as a new one does. **Edit ▸ Undo Use the Logbook's Laps** gives back all that
it had. Turn names you typed in the video go, if the circuit does not have them. Where the video and the session are at
the same circuit and configuration, the question says how to keep them: choose **Save Start/Finish, Sectors and Corner
Names for This Track** first. That saves the start/finish and sectors of the video for the circuit as well.

Opening a video you saved with an earlier version never applies what the circuit has: it renders the way you left it,
whatever the app has learned since.

### Comparing two laps

![Two laps side by side, each with its lap timer and speed, and the delta between them in red](images/compare-laps.jpg)

**Video ▸ Compare Laps…** plays two laps side by side, kept level by distance, so the same corner
arrives in both pictures at the same moment and you can see where one lap gained on the other. Pick
the **lap** to play and the lap to **compare with** — any complete lap of any data file in the
video, with the camera that filmed it: two laps of one session, or today's best against last
month's, or against another driver's. The sheet starts on the session's best lap against its next
best, as the Logbook reads them: never the out lap or in lap, nor a lap you left out. Choose **Side
by side** or **Stacked**, then **Compare**.

The video is laid out for the comparison: each lap's picture with its lap timer and speed, and
between them a **delta** — how far ahead (−, green) or behind (+, red) the lap playing is at that
point round the track. The compared lap is slowed down or sped up moment by moment to stay level,
matched by how much of the lap each has covered, so two sessions whose GPS disagree about the lap's
length still meet at the line. The export range becomes the lap, so **Export Video…** writes just it, and
the preview opens on the lap's first frame, both timers at the start of the two laps you chose.

Everything in the layout is an ordinary object you can move, restyle or add to. An object's
**Shows the compared lap** (in its inspector, while comparing) switches it to the other lap; a
Timer's *Compare with* ▸ **Compared lap** measures against it. **Undo** restores the layout you
had. **Video ▸ Stop Comparing Laps** removes the compared lap and keeps this layout, and the
status line says so: the objects you had before come back by undoing past Compare Laps, or with a
template. **Edit ▸ Undo Stop Comparing Laps** takes that line away with the step.

### Exporting and sharing

![The Export Video sheet: what to export, the preset, size and frame rate, codec, video bitrate, audio and its channels, and the 360° tag](images/export.jpg)

*Export* renders through the same pipeline as the preview, so what you see is what you get.
Presets cover 720p to 4K and vertical video; codecs are H.264, HEVC, HEVC with alpha and ProRes
4444 (the last two for transparent overlay-only output to composite elsewhere). *Background* can be
the clips, a key colour or transparent. *360°* tags a full equirectangular frame as spherical video.

While it writes, the sheet says how far it has got: *Exporting… 210 of 600 frames*, beside the bar.
When the file is written the buttons change: **Done** closes the sheet and is what Return presses,
**Reveal in Finder** shows the file, **Upload to YouTube…** sends it, and **Export Again…** writes
another with the settings as they now are.

*Range*, the first thing in the sheet, exports the whole video, a time span, the range marked
with I and O, or a run of laps. **Laps** starts on your best lap: the **From** and **To** menus list
every lap with its time, the best one marked, so one lap is a single choice. Moving one end past the
other brings the other with it. The file is named after the video: its file once it is saved,
otherwise the name its window shows — for a video made from a Logbook session, the session and
the time it began, as in `Sonoma Raceway, Sep 22, 2026, 3.15 PM.mp4`. One lap says which,
`… – Lap 7.mp4` (the best lap by its number too), and a run of laps says which,
`… – Laps 3–5.mp4`; the whole video, a time span and in to out are the video's name alone.
Closed and opened again while the video's window is open, the sheet shows the range you chose
last, where it still exists; a range marked with I and O since then comes first. **Cancel** stops an
export and says *Export cancelled.*

**Every lap, one file each** (in *Range*) writes each lap as its own video, into a folder you
choose, named for the video and the lap: `Sonoma – Lap 7.mp4`. *Complete laps only* (on at first)
leaves out the out-lap and the in-lap, which begin or end in the pits rather than at the line;
*Skip slow laps* leaves out cool-down and traffic laps, those slower than your best by more than the
percentage you set. The sheet says which files it will write before you start, and one progress bar
covers them all. From the command line: `onboard render --project X --laps each --out <folder>`,
with `--include-partial-laps` and `--skip-slower-than 10`.

**Every corner, one file each** writes a video per corner of one lap: the **Lap** you choose there, and until
you do the lap being compared, else the first. What it is **Compared with** is chosen there too, for
the [whole video](#what-the-video-compares-with). Each is from two seconds before the brake point to
two seconds after the corner, named *Video – Turn 4*; a corner that is not in the video has none, and the sheet
says so where that leaves nothing to write; **Only corners that lost time** keeps the
corners where time went against the reference, biggest loss first. With a Compare Laps layout and
a Corner Callout in the video that is a corner-by-corner debrief, one file per corner, from one
Export. On the command line: `onboard render --project X --out folder --corners all|opportunities`.

Two options make a corner's video teach more. **Slow the braking zone** plays each corner from its
brake point to its slowest point at 50% (or 25% or 75%), and **Hold where the reference braked**
freezes the whole frame for a second (or half a second up to three) when your lap reaches the spot
where the reference lap braked: the sight picture of where to brake. The picture and every gauge,
graph and map slow down and stand still together, and the sound is muted while they do. Both are on
for a new Every Corner export; one saved without them plays at speed. The sheet's sentence about
the files says what they will do. On the command line, add `--slow-braking 0.5` and
`--hold-reference 1` to `--corners`.

A **coaching debrief** — the corners that cost the most, as one short video between a title card
and a card of what to try next time — is under [A debrief to watch](#a-debrief-to-watch).

**Upload to YouTube** signs in with a short code and uploads with automatic resume; it needs a
one-time Google API setup described in [youtube.md](youtube.md).

## 4. Being coached

The **Coaching** window reads one lap against a reference and says where the time went: the corners
that cost the most, what happened in which phase, and what to try next time. Open it with **Session
▸ Coach…** (⌃⌘C): on the session chosen in the Logbook, with no video needed, or from a video, on
the session its data is from.

What you choose here belongs to the session: the lap, what it is compared with, how the two are lined
up, and the corners marked as traffic are the same whether you came from the Logbook or from a video of
it, and nothing you choose changes a finished video. A video keeps a comparison of its own, which it
draws ([What the video compares with](#what-the-video-compares-with)). **Edit ▸ Undo**, with the Coaching
window in front, takes back what was chosen in it. When a video's data file has no session in the
Logbook, the choices are kept in the video, and are steps of the video's Undo.

### From the Logbook

A session in the **Logbook** is coached without a video: select it and **Coach…**. The window reads
its file and offers the same lap and reference choices (the logbook's other sessions at the circuit
among them), keeps the choices with the session, and writes the coaching sheet from **File ▸ Export
Coaching Sheet**. The plan for next time is made and changed here as beside a video. While a video
of the session is open the window has its picture: **Show Me** moves the video to the corner, and a
corner's detail has **Compare in Video**. Show Me needs a clip in the video: with none the corner's detail opens all the
same, and says that the video has no clip, with **Add Clip…** beside it. With none open **Make a Video** stands there instead: it
opens a video from the session, and the window finds it and goes on where it was. It finds one you
open yourself too, so there is never a second video to make. Beside **Coach…**, **Compare With ▸**
lists the logbook's other sessions at the circuit and opens the window with the one you choose as
the reference. Two come first: **Personal Best Here** — or **Next Best Here**, when the session you
are on holds the personal best itself — and **Last Visit**, the quickest session of the day you were
there before this one, never another session of the same day. Sessions of one day carry their time
of day, so they can be told apart. **Export Coaching Debrief…** (once the session has a clip) opens
a video laid out for a debrief with the sheet up.

### The walkthrough

The window opens on a **walkthrough** that takes you through the lap one step at a time. First the lap, in
a sentence: how far behind it finished and against what (**Change…** chooses the lap, what it is
compared with and how the two are lined up). Then its three biggest losses, one corner per step:
what happened, the whole of what to try next time, **Watch**, the corner on the map with both
lines (a scale bar in its corner, in feet or metres with the app's unit), the speed through the
corner — this lap against the one it is compared with, speed in the app's unit up the side and the
distance from the apex along the bottom, before it negative, the brake points as circles and the
slowest points as squares as on the map — where the time went phase by phase,
and **Add to the plan for next time**, on to begin with. **Watch**
plays the corner in the window, from a moment before the brakes go on to a moment after the exit:
this lap's, then the same corner on the lap it is compared with, when that lap was filmed too (not
the spliced optimal lap, nor a lap from another session in the Logbook). From a video it plays
the video's own picture, overlays and all; from the Logbook, the clips of the session's day,
lined up as the session's detail says, by the clocks, by the clip's sound and movement or by hand
(see [Line a clip up with its data](#line-a-clip-up-with-its-data)). When no clip covers the corner it says so; when one does and its
file has been moved, or is on a disk that is not connected, it says that, and **Try Again** looks for it once you have put it back. When a later file of a recording in several is the one missing, **Watch**
plays what is in the others and names the file that the rest of the corner, or all of it, is in. When one of the files
cannot be read, it says that the clip's picture cannot be read. Last, the **Plan for Next Time**:
the corners you chose, as things to try in the analysis's own words, which you can
edit before **Save Plan**. Once it is saved the page says the walk is over and where the plan now
is, and **Start Over** (Return) takes the place of **Save Plan**, back to the lap; change a note, or
undo the save, and **Save Plan** is back, with the plan the circuit has shown below yours. **Next** (Return) and **Back** (⌘[) move between the steps. The plan is
kept for the circuit, in place of the one that was there, so it is there when you prepare to go back
and on the Season page. It needs no video, only a circuit the app knows, and **Undo Make Plan**
takes it back ([A plan for next session](#a-plan-for-next-session)). **All Corners**, beside **Walkthrough** in the toolbar, shows the whole analysis at
once, as described below, and the window opens next time on whichever you used last. **Coach…** and **Compare With** in the
Logbook start the walkthrough again at the lap, even with the window open on a corner. The sentence
about the lap names the other lap once: against another session's lap it reads *against
Thunderhill, 23 Aug 2026, lap 3 (1:43.20)*, and against the session's best lap *against your session
best (Lap 4, 1:41.80)*. *Your session best* is the quickest lap of the session being coached, not of
the day: the Logbook's star marks the day's best, and **Personal best here** under **Logbook** is
the circuit's.

### All corners

In All Corners, choose the **Lap** (it starts on the lap at the playhead) and what it is **Compared
with**: the **session best lap**; the **fastest rolling lap**, often quicker than any timed lap; the
**optimal lap (spliced)**, the best sector of each lap joined into one (the three are explained
under [Best lap, optimal lap and fastest rolling
lap](#best-lap-optimal-lap-and-fastest-rolling-lap), and each has that sentence as its help tag in
the menu); **another lap**; or, when the logbook has other sessions at this circuit, a **Logbook**
session — **Personal best here** (**Next best here** when the session being coached holds the best
itself), **Last visit** (the visit before this session's day), or any by date and car — read in on
demand without adding its file to a video. A friend's or an instructor's session is compared with
the same way once it is in the Logbook: the two lines are matched by position, so a different line
through a corner still meets the same corner. (Coaching a data file that has no session in the
Logbook offers the laps of the video's **other data files** too.) Two laps of one session are
matched metre for metre, which is right when they follow the same line; when you drove a corner two
different ways on purpose, turn on **Line up by position** and they are matched by where the car was
instead (undoable, kept with the session).

The headline says how far behind the lap finished: the difference of the two lap times printed
beside it, so *Lap 2 (1:56.90) against your session best (Lap 4, 1:56.88): 0.02 s behind* adds up
however the laps are lined up. A video saved by an earlier build keeps the gap it gave, which was
read where the reference lap ended on the track and could come out a few hundredths short when your
lap ran a few metres longer. Below it the **top three opportunities** are
cards, their advice in full: which turn, how much time and in which phase (braking, entry, apex or exit), what happened
("Braked 22 m earlier than your session best", "Minimum speed 4 km/h lower, 12 m later", "Coasted
0.49 s longer") and what to try next time, phrased as something to try and see. A corner you drive
differently every lap is told so, and asked for the same brake point first. **Show Me** puts the
playhead where that corner's braking began on the lap being read, so the preview shows it; a video
with no clip yet has nothing to show, and the corner's detail says so and offers **Add Clip…**.

**As close as the GPS allows.** Coaching says a distance only as closely as the session's
positions can place it ([How good the GPS is](#what-the-import-read)). From a logger that gives
10 or more good positions a second the notes are to the metre. From a phone logging once a second
they read "Braked ≈ 25 m earlier than your session best", with a line saying distances are to the
nearest 25 m and why. A brake point, slowest point or throttle pick-up closer to the reference's
than that is not called earlier or later at all. A corner a GPS dropout runs through, on your lap
or the reference, gets no brake-point note ("No brake point: the GPS dropped out through this
corner"); its time lost is still counted. A video saved by an earlier build keeps its notes, and
its Corner Callouts, to the metre.

**When the GPS is poor.** On a session whose GPS is rated **Poor**
([How good a session's GPS is](#how-good-a-sessions-gps-is)), however the window was opened, the
walkthrough's first page and All Corners say so above the corners in the Logbook's own words — *GPS:
Poor*, then what counts against it, such as *Only 4 positions a second; corner-level advice needs
10 or more.* The notes still follow: read where each corner's brake point and turn-in fall as rough.
A session rated Good or Fair, or one whose GPS was never judged, shows no such line.

Every corner is in the table below. In a window with no room for all of it, the opportunities and the plan scroll,
and the table keeps some of its corners on show. It sorts by any column: time lost, the phase, and how the
brake point, minimum speed and where it fell, exit speed and throttle pick-up compare with the
reference, plus whether the corner is consistent across your flying laps (the spread of brake
points in brackets). Selecting a row moves the playhead to that corner's turn-in and opens the
corner's **detail** beside the table: the time lost in each phase as bars, both laps' readings
side by side (brake point, peak braking, where the brakes came off, trail braking, entry and
minimum and exit speed, where the slowest point fell, throttle pick-up, full throttle, coasting,
peak lateral G, time in corner) with where each reading came from, and the two lines through the
corner drawn from GPS with the brake points and slowest points marked. **Compare in Video**, beside
the corner's name, lays the video out as Compare Laps does, with both laps' pictures, over that corner only: the
playhead goes to the brake point and the export range is the corner, so one export is the corner's video.
It is offered when the reference is a real lap with a camera; the rolling and spliced laps are
data only.

**The road in the picture.** Where the circuit has [edges](#the-tracks-edges), the two lines are drawn
on the road between them, here and in the walkthrough. The edges are where they were measured or where you
put them. [Replay](#replay-your-laps-in-3d) widens its road where your laps together drove beyond an edge;
this picture does not, so here a line can cross one. A stretch still to be checked in
**Track Edges…** is dashed, and an edge that is not known is not drawn; the line under the picture says so.
At a circuit with no edges the picture is the lines alone.

How far to trust it: GPS puts a lap within about a metre of another lap of the session, but one to three
metres from the true ground, and the edges are measured from a photo. So believe the difference between the
two lines, and take from the road only roughly how much of it was left. A line that runs a metre over the
edge need not mean that you did. Where the session's own GPS is coarser than that, the line under the picture
says by how much. On a session whose GPS is rated **Poor** the road is left out and the lines stand alone.

### Traffic and flags

A corner where another car held you up, or that you drove under a yellow flag, says nothing
about how you drive, so mark it and the coaching leaves it out. On the corner's step of the
walkthrough choose **Leave This Corner Out ▸ Held Up by Traffic** or **Under a Flag**; in All
Corners right-click its row (**Mark Turn 4 as Traffic**, **Mark Turn 4 as a Flag**, **Clear
Traffic Mark**), or use the mark at the top of the corner's detail. A marked corner:

- is never an opportunity, gets no advice, and is listed under the walkthrough's first step as
  left out; the table reads *traffic* or *flag* in its Phase column;
- still counts in the lap's total, which says how much of it was traffic ("2.40 s behind, 1.80 s
  of it held up by traffic");
- is left out of that corner's consistency — the rest of the lap still counts, and a lap slowed
  past the flying-lap limit only by its marked corners counts too, though its lap time is left
  out of the lap-time spread;
- makes a lap a poor default: with no lap chosen the window reads the quickest lap no mark
  touches;
- reads "Turn 4: held up by traffic" on a Corner Callout, and is skipped by the Coaching Debrief
  and by **Only corners that lost time** when exporting one file per corner.

The mark covers the stretch of the session the corner was read over, so it applies whatever the lap
is compared with; when the compared lap is from the same session and was held up there itself, the
corner is left out too, and its detail says so. Marks are kept with the session, and each one is an
undo step. A video made from the
session leaves the same corners out. One that is open follows when you mark another; one that was closed takes
the marks when you open it, and the status line says so. It keeps a copy, so it plays and exports the same on
a Mac without that Logbook. A session with no marks reads exactly as it did. `onboard coach --traffic 312.5-330,1204-1215:flag`
does the same from the command line, in seconds of the data file.

**A video saved by an earlier version asks you once.** It opens as you left it, with the marks it was saved with, or none.
When a corner is marked in it or on its session and not in the other, a bar above the preview says how many each has, and
in which file where the video has several:

- **Use the Session's** has the video leave out the corners marked on the session, and follow what is marked there from then
  on. **Edit ▸ Undo Use the Session's Marks** in the video gives it its own again.
- **Save to the Session** gives the session the video's marks, in place of its own if it has any, and any laps left out in the
  video, which its best lap and other figures are then read without. When nobody has coached the session yet, it takes the
  video's lap and comparison too. The video follows the session from then on, as every video of it that follows does. It looks
  the same as before, unless its data file is split: a corner marked in one part is then left out in the other as well.
- The **✕** leaves both as they are.

After **Save to the Session** there are two ways back. **Edit ▸ Undo Save Traffic Marks** in the Logbook gives the session back
what it had, and the videos that follow it change with it, this one too. A corner marked in Coaching since stays marked. If
everything the save marked has been cleared in Coaching since, and it replaced nothing, Undo changes nothing.
**Edit ▸ Undo Save Traffic Marks to the Session** in the
video gives the video its own marks again, and the session keeps what it took. The video's own marks are then only in its
Undo: once it is saved and closed, the session has them and the video follows.

With no corner marked in either, or the same ones in both, the bar comes up only for laps left out in the video that count in
the session. It offers **Save to the Session** for those. Otherwise it waits until a corner is marked. Laps left out need the
session's data file: when the Logbook cannot read it, nothing is saved, and the status line says why.

Undo does not bring the bar back, and once the video is saved it is not asked when you open it again. Until the video follows
its session, that is said under the mark in a corner's detail in Coaching, and under **Compared With** in the inspector of a
Corner Callout or anything else that draws the comparison, with the same two buttons, so changing your mind later is one click.

**A whole lap that doesn't count.** When the lap as a whole should not count — spent behind a car,
under a full-course yellow, or with an off or a cut — choose it in **Lap** and set the picker beside
it from **Counts** to **Left Out: Traffic**, **Flag**, **Off Track** or **Other** (in the
walkthrough, under **Change…**). The walkthrough's first step then says the lap is left out, the
lap menus read "left out (traffic)", and the session's best, optimal and rolling laps and its
consistency are read without it, in the Logbook too ([Laps that don't count](#laps-that-dont-count)).
When the telemetry suggests traffic on the lap, the first step offers **Leave Lap 7 Out** beside the
suggestion, and the Lap menu reads "possibly traffic" on every lap it suggests traffic on. Once a
lap is left out, a line across the top of the window says so — *Lap 7 is left out (traffic)* and
what that means — with **Put Lap 7 Back** beside it; the line stays until you dismiss it or count
the lap again, there, from the lap's menu or with **Edit ▸ Undo**. For a
video, the mark is kept with the session in the Logbook when the video's data file was entered
there, and in the video otherwise.

**Suggestions from the telemetry.** The window also points at corners that may have been traffic,
so you know which ones to check in the clip. A corner is suggested on a lap when you lifted for
20 m or more where most of your other laps were flat out (or, without a throttle channel, slowed
where they did not), or when it took far longer than it does on your quicker laps — from its
braking to the next corner's, so a slow run out behind another car counts. The walkthrough's
first step lists them ("Possibly traffic in Turn 3 and Turn 9. Check the clip before you trust
their notes."), and the corner's step and its detail in All Corners say what the telemetry saw,
with **Mark as Traffic** and **Not Traffic**; in the table a suggested corner has a small car
beside its number, and right-clicking it offers **Dismiss Traffic Suggestion**. A suggestion is
only a question: the same lift is a car in the way or a mistake, so nothing changes until you
mark the corner. **Not Traffic** is remembered and not suggested again; both answers are undo
steps (**Undo Mark Traffic**, **Undo Dismiss Traffic Suggestion**). Laps more than half as slow
again as your best, such as a cool-down lap, are left out, and a session needs three laps for
anything to be usual.

**Another car's log.** When the Logbook holds another car's session at the same circuit from the
same time — a friend's logger in your run group — the window reads the two together and knows the
gap between you at every moment. A corner you spent within 1.5 s behind the other car is
suggested the same way, naming it: "You were 0.80 s behind the GR86". It is still a question, not a
mark, because following a friend can be deliberate; this works with any number of laps. The other
session needs a position and a time of day, which every GPS logger records. Reading the day's other
sessions for this takes a moment each: while it does, *Reading the laps…* says how many of them have
been read.

**From the clips.** When the session has onboard clips — a video's camera, or the clips the
Logbook matched to the session — a bar under the coaching says the clips have not been read for
traffic, with **Find Traffic in Clips**. It reads one picture a second, on your Mac, for a car close
ahead on the road (about a second and a half for each minute of a clip on Apple silicon), shows its
progress while you go on reading, and keeps what it found, so a clip is only read once. A corner
with a car ahead in at least half of its pictures, and in two of them in a row, is suggested:
"The clip shows a car close ahead through 80 % of the corner". Like the others it is a question
to check in the clip, not a mark: the pit lane, the paddock and the queue before a session are
left out because they are not on a lap, but a car you are happily following looks the same as one
in your way. It is made for a camera looking forward through the windscreen; one on the roof or
facing backwards finds little.

### A plan for next session

**Plan for Next Time.** Under the opportunities, **Make a Plan** writes up to three things to try next
time, one per corner that cost the most, in the window's own words; edit any line to say it your
way (Return or leaving the field keeps it), **Add to Plan** adds a line for the lap as a whole,
the minus removes one, **Start Over** puts a plan from the current opportunities in place of this one.

The plan belongs to the circuit, and there is one for each circuit and layout. It is the same plan
whichever session there you are being coached on, with a video or without, and the circuit's card in
the Logbook shows it before you go back and changes it too. So the next time you are there, the
Coaching window opens with what you planned to try last time; the line under it says when it was
made, from which lap, and which circuit it is kept for. Every step is one undo (*Undo Make Plan*,
*Undo Edit Plan*, *Undo Remove from Plan*), in the Coaching window or in the Logbook, whichever you
are in. A video does not hold the plan: making one changes nothing in the video.

When the app does not know the circuit there is nothing to keep a plan for, and the window says where to
choose it: for a session in the Logbook, on its track day; for a data file that is only in a video,
under **Track** in the file's inspector. A video saved by an earlier version can have a plan of its
own. While its circuit is not known the window shows that plan under the same words.

**A video saved by an earlier version asks you once.** When the plan in it is not with its circuit, a bar above the preview
says when the plan was made, what the circuit has, and what the plan says:

- **Save to the Circuit** makes it the circuit's plan, in place of an older one if there is one. Coaching and the circuit's
  card in the Logbook have it from then on. **Edit ▸ Undo Save Plan to the Circuit** gives the circuit back what it had.
- The **✕** leaves it out. The circuit stays as it is, and the plan stays in the video's file. While the circuit has no
  plan, or an older one, Coaching's plan section says that the open video has a plan of its own, with a **Save to the
  Circuit** of its own, so changing your mind later is one click.

It does not ask when the circuit's plan is as new or newer, and not until the circuit is known. Neither answer changes the
picture. Undo does not bring the bar back, and once the video is saved it is not asked when you open it again.

### On paper

**On paper.** While the Coaching window is in front with a lap read, **File ▸ Export Coaching
Sheet as PDF…** writes the debrief on one page — the track and the day, the headline, the circuit
with every corner numbered, the top opportunities with their evidence and what to try, every
corner's numbers, and the circuit's plan for next time — black on white, for printing or handing to an
instructor. The plan is the one the circuit has now: from a video saved by an earlier version, a sheet
can have another plan than it had then, or none, and has the video's own only while its circuit is not
known. **File ▸ Export Coaching Sheet as Markdown…** writes the same as text for a message or
a notes app. Files are named for the track and the lap (`Sonoma – Lap 2 coaching sheet.pdf`).
`onboard coach … --markdown` prints the Markdown from the command line.

### What the analysis reads

When the data file has no brake or throttle channel (a GoPro, a phone), the brake and throttle
points are worked out from speed and the notes say so (*No pedal channels: brake and throttle
points worked out from speed*). When **Lateral G** and **Longitudinal G** did not follow the car's
motion from the GPS on the laps read, the window says so and that grip and braking are read from the
GPS. If you mapped them yourself it asks you to check them, with **Map Attributes…** under it, which
opens on the session's car, or on the video's file;
otherwise it says a logger's own G can be off while it calibrates or after it is moved. The coaching
sheet and `onboard coach` say the same. Under the headline the window says how the two laps were laid over
each other — by distance travelled, or by where the car was on the track — and, when that match is
rough, that small gaps may not be real. Notes are in mph and feet when the
app's speed unit is mph — chosen in Settings, or your region's when Settings say *Automatic* — and
in km/h and metres otherwise. The lap and reference you chose are kept with the session; changing them is undoable. The method, its thresholds and the research behind it are in
[coaching.md](coaching.md); `onboard coach` does the same from the command line ([Command line](#8-command-line)).

### In the video

**In the video.** Add a **Corner Callout** object (toolbar ▸ Add Object ▸ Corner Callout) and the
rendered lap carries its own debrief: as the car approaches each corner the card appears with that
corner's headline ("Turn 4: 0.31 s lost on entry"), the evidence and what to try, stays through
the corner and a moment after, and is blank on the straights. It reads the lap being driven
against the lap the video compares with (the session's best lap until you choose another), so a
rendered session comments on every lap, not only the one the window shows. The inspector sets how
early it appears and how long it stays, whether to show the evidence and the suggestion, whether to
keep quiet on corners where no time was lost, and the colours. Notes follow the object's speed unit.

The **Track Map** has a Coaching section too, all off until you turn them on: the **reference
lap's line** drawn dashed beside the outline, so a different line through a corner shows; the lap
being driven **coloured by time gained and lost** against the reference (red where the gap grew,
green where it closed, the plain outline where it held); **brake points and slowest points** as a
circle and a square for both laps; **Follow the corner in play**, which frames the map on the
corner from its brake point to its exit and shows the whole circuit on the straights; and **Every
lap's line, the quickest brighter**, which draws every other complete lap of the session faintly
under the outline with the quickest of them at full strength — the spread of lines through each
corner, and the one that worked, seen rather than inferred. They read the same reference as the
callout. The Coaching window's corner detail draws the other laps' lines through the corner too.

A lap-axis **Graph** can draw the lap the video compares with as its ghost instead of the session's best
lap (Ghost ▸ Coaching reference): the fastest rolling lap, the spliced optimal lap or another
driver's lap behind the live trace. A channel that lap does not carry draws no ghost.

#### What the video compares with

A video has a comparison of its own. Select anything that draws it — a Corner Callout, a Track Map with one of its
Coaching options on, a Graph with the coaching reference as its ghost, or a Script that reads it — and the inspector has
**Compared With**, with the same choices as [Coaching](#all-corners) and **Line up by position**. It is one choice for
the whole video, wherever you make it: every callout, map and ghost, the debrief and the corner clips. It is undoable and
saved with the video.

A new video of a session in the Logbook begins with the lap and the comparison you last chose for that session in Coaching —
or with the session's best lap, where the Logbook cannot say what timed that session's laps.
From then on it is the video's: another lap tried in Coaching changes no video, even with the video open beside it. The
corners you mark there as [traffic or driven under a flag](#traffic-and-flags) are the session's, and the video leaves them
out as well. A video saved by an earlier version keeps its own until you say otherwise, under **Compared With** too.

With two data files in a video, only one file's laps have a comparison to choose; the other's are read against their own
best lap. The inspector of an object on the other file says so, and **Compare This File's Laps** changes over.

**Compare Laps** can put the **fastest rolling lap** or the **optimal lap (spliced)** beside a lap
as a picture: choose it where the compared lap is chosen, or press Compare in Video in the Coaching
window with that reference. The picture is cut from the laps it came from, kept level with the lap
playing, so it jumps at each join; its readouts show the lap it is in at that moment. This is the
lap you have already driven in pieces, watched as one.

### A debrief to watch

**Export Coaching Debrief…** (Video menu) writes the session as one short video to watch
before the next one: a title card with the track, the day, the best lap, the optimal lap and the
fastest rolling lap; then the corners that cost the most in the **Lap** you choose in the sheet, against
what it is **Compared with** there, which is the [whole video's](#what-the-video-compares-with) (three at first; **Corners** sets how many), biggest loss first, each in your video's own
layout from two seconds before the brake point to two seconds after the corner; then a closing
card, *Next session, try…*, with one thing to try per corner from the Coaching window's notes. The
sheet lists the pieces and the running time before you start; one progress bar covers them all,
and the pieces are joined into `<video> – Coaching Debrief.mp4` in the video's size and codec.
**Video ▸ Apply Template ▸ Coaching Debrief** gives the corners a Corner Callout, a track map that
follows the corner with the reference line and both brake points, the lap timer, the delta and the
speed; a Compare Laps layout gives them both laps' pictures. **Read the notes aloud** has the
system voice read the title card, each corner's headline and what to try over its picture, and the
plan on the closing card; the cards stay up as long as the words take and the clips' own sound
comes down while the voice speaks. The video itself is not changed. From the command line:
`onboard render --project X --out debrief.mp4 --debrief` (`--narrate` for the voice).

For a video of every corner instead, slowed through the braking zone and holding the sight picture
where the reference braked, use **Every corner, one file each** in the export sheet
([Exporting and sharing](#exporting-and-sharing)).

### Replay: your laps in 3D

![The Replay window: the circuit as a road over its elevation, three laps as coloured lines with a car each, the standings and the scrubber below, the lap list on the left](images/replay.jpg)

Select a session in the **Logbook** and **Replay…** (or **Window ▸ Replay**, ⌃⌘R, for the
video in front; or **Replay**, beside the view picker in the Coaching window's toolbar). The
circuit is drawn as a road
with kerbs over the elevation your logger recorded, from the session's own GPS; a logger without altitude
gets a flat one. Where the circuit has [track edges](#the-tracks-edges), the road is drawn at them, whether they
were measured from its aerial photo or on a satellite picture, put right by hand in **Track Edges…**, or brought
by a file you imported (**Import Track Definition…**); it changes while the window is open if you put them right.
Everywhere else its edges are an estimate, not a
survey: it is about 12 m wide unless your laps used more, and it is placed by how a lap is driven, with
your best lap at the outside edge into and out of each corner and at the inside edge at its apex. Every
complete lap of the session helps to place it, shown or not. The session's three quickest laps
start together, each painted on the tarmac in its own colour with a car and its name; the list
on the left offers every complete lap and, under their own headings, the logbook's other
sessions at the circuit — tick one and its lap joins the race. Each session's best lap is in the
accent colour, as in the Logbook's laps table, and a star marks the quickest of all the laps in the
list; a lap you left out is never the best.

**Play** (Space) and the cars go. The standings at the bottom left give each car's place and gap
to the leader; click a car to follow it. The HUD reads the followed car's speed, lap time and
gap; the map at the top right shows where everyone is. The cameras in the toolbar: **Chase**
behind the car, **Trackside** from a post beside the track, **Above** straight down, **In Car**,
and **Free** (drag to orbit, scroll or pinch to zoom; keys 1–5). The view travels from one camera to
the next; with **Reduce motion** on in the Mac's Accessibility settings it cuts straight to it. Beside them, **Go to Turn ▸**
jumps to just before a corner and **Speed** slows or quickens the replay; the scrubber and ← →
step through the lap. Rest the pointer on any of them for what it does.

At a circuit that has [an aerial photo](#the-circuit-from-above) the ground is that photo, with the
circuit's runoff, paddock and access roads where they are. Its hills are the road's own: the ground is as
high as the nearest road, since your logger measured nothing beside it, so a bank or a cutting is not
there. A photo that arrives while the window is open appears by itself. **Aerial Photo**, the last button
in the toolbar, turns it off and on, and the window remembers which; under the map a line says whose photo
it is. Your line and the photo can be a few metres apart, which is your logger's GPS.

### Laps as data: the Analysis window

Select a session in the **Logbook** and **Analyse Laps…** (also on the row's right-click menu and
in the session menu), or choose **Window ▸ Analysis** for the video in front. The session's
quickest lap is the **reference** and its next quickest is laid over it; tick up to four laps in the
list, from this session, the video's other data files or the Logbook's other sessions at the
circuit, and **Make Reference** on a lap's right-click menu reads the others against it.

Every panel is drawn against distance into the reference lap, a slightly longer or shorter lap
stretched to it so a corner is in the same place on each. **Delta-T** is how far each lap is behind
the reference (above the line slower, below quicker); **Speed** is in the app's speed unit; under
it are the channels from **Panels ▸ Add Trace**: throttle and brake to begin with, and any channel
the logger recorded, such as RPM, steering or an oil pressure. The distance along the bottom of each
is in feet or metres with the app's unit, marked at round numbers of it, and a panel for a channel
that none of the laps shown recorded says so in place of its lines. Each panel's distance axis is
titled *Distance into the lap*, with the unit. In the list of laps each
session is headed by its date and the time it began, so the sessions of one day can be told apart.
Move the pointer over a trace and a
cursor moves on all of them, each lap's car moves on the **track map** and in the **friction
circle** (lateral against longitudinal G, rings every 0.5 G), and the line above reads each lap's
time there, its gap to the reference and its speed. Click a corner on the map, or choose one from
**Go to Corner**, and the traces zoom to it, from the braking into it to the drive out; **Whole
Lap** shows the whole lap again. **Panels** also hides delta-T, speed, the map or the friction
circle and makes the traces taller or shorter; the window opens laid out the same way next time.

The friction circle's **dashed line** is the car's grip: the most it has shown in conditions like
the reference lap's, from the Logbook, adjusted as on the car's card (see *How much of the car's
grip was used*). A lap's points short of the line in one direction are grip left there, such as
corner exits well inside it while braking reaches it. The line under the circle says what it is; for
a session the Logbook does not hold, it is the most that session itself reached, leaving out the
readings its two sources of G disagree on by far. VoiceOver reads
each lap's share of it. The points are drawn as the logger recorded them, so a logger that counts a
left turn as positive puts right-hand corners on the left; the dashed line is drawn the same way
round as the reference lap, and each lap's share is read the right way round whichever way its
logger counts.

When a lap has a clip, **Picture** above the map shows it at the cursor: in a video, the video's
own picture with its overlays, from where the data's sync puts it; for a Logbook session, the day's
clip that shows the lap, where it is
[lined up](#line-a-clip-up-with-its-data). **Play** runs it from the cursor and the cursor follows
round every trace; **Pause** stops it. With more than one chosen lap filmed, the pop-up beside Play
chooses whose picture; **Panels ▸ Picture** hides it. A chosen lap of a Logbook session with no
picture says why under it, or where the picture would be when no chosen lap has one: its clip is
still being lined up from its sound and movement, could not be lined up, could not be found
where it was, or is in several files of which one cannot be read, or of which the one with the lap could not be found, which it
names; its session has no clip; or none of its session's clips
covers the lap. Where only part of the lap is in a missing file, the picture is shown for the rest, and at a place in
that part the file's name is in the picture's place. Where more than one file of a recording is missing, one between them has no picture either: nothing
says any more where in the recording it was. A clip of one file that is there but damaged shows an empty picture, and nothing says so. Once a file is back
where it was, open the view again and the picture is there. The picture, the map and the friction circle
are one column that scrolls when the window is shorter than the three, as the traces beside them
do.

The same view is in two more places. In the **Coaching** window, **Data** beside *Walkthrough* and
*All Corners* starts on the lap being coached against Coaching's reference lap — a lap of another
session, ticked as the reference, when that is what Coaching is reading against, as after **Compare
With**. In the **Logbook**,
**Analysis** beside Sessions, Trends and Season (**View ▸ Analysis**, ⌘4) shows the session
selected under Sessions. Where the view is narrower than the lap list and the charts side by side —
the Logbook's middle column, or a small Coaching window — the list of laps is above the charts
instead of beside them; drag the line between them to give either more room.

## 5. Your progress

Nothing has to be set up: these read the Logbook as it is. A figure of lap times — the best over
so many sessions, in Trends, in the import report and on a circuit's card — counts the *timed*
sessions, those with a complete lap; a camera's own recording with no laps is not one. The count
beside a circuit in the sidebar is every session there, timed or not. They are views of the
Logbook: **View ▸ Sessions**, **Trends** and **Season** (⌘1, ⌘2, ⌘3), or the switch in its toolbar,
whose fourth view, **Analysis** (⌘4), is the selected session's laps.

### Personal bests

The **PB** column, the table's first so a narrow table keeps it in view, marks every session that
set a personal best at its circuit when it was driven, overall or in its car: a filled yellow star
on the session that holds it now, a hollow star on one that has since been beaten, so a run of
improving sessions reads as progress and one star still says which is the best. A selected
session's **Personal best here** says the best at that circuit, when, in what, and how many visits
you have had — track days, however many sessions each.

In a video, a Text object or Title Card can show `{pb}`, `{pbDate}`, `{pbCar}`, `{trackDays}`
(how many track days) and `{visits}` (how many sessions) for the circuit its data is at — **Insert
Detail ▸ From the Logbook** offers them — (in the video's car when the logbook has one there), and
a Timer's *Delta* or *Projected lap* can **Compare with ▸ Personal best (logbook)** — the gap to
your personal best lap at the same distance, that session read on demand, the session best when the
logbook has nothing to offer.

### Trends

![Trends for one circuit: the best, optimal and rolling lap of every session from March to October with two goals as dashed lines, the spread of each session's flying laps, how much of the car's grip was used, and the latest day's best lap against the day before, corner by corner](images/trends.png)

**Trends** (with a circuit chosen in the sidebar) answers whether you are getting quicker: a chart
of the best, optimal and fastest rolling lap of every session (rest the pointer on **Best**,
**Optimal** or **Rolling** in its legend for what each is) with a sentence on how far the best
moved from your first day there to your last, narrowed to one car when you have more than one there;
each session's spread of flying laps as consistency. Both charts space the sessions evenly in the
order you drove them, grouped by track day with the date under each day and a dashed line between
days, so six sessions in one day read as clearly as visits months apart. A lap-time
[goal](#goals) is drawn as a dashed line on the lap chart, a consistency goal on the consistency
chart. Click a point to open that session.

A session's spread needs three flying laps — complete laps that count, within 10% of its best. A
session with fewer has no bar: a small hollow mark sits at the foot of the chart in its place (its
help tag, and VoiceOver, say why), and the line under the chart says how many sessions have none
and why.

Below the charts, corner by corner, the best lap of your latest track day against the best of the
track day before and against your personal best — brake point, minimum speed and time in the
corner. Minimum speed is in the app's speed unit, and brake points are in feet when that is mph
and in metres otherwise, as Coaching gives them; the line under the table names both. With one
track day there is nothing to compare: the table holds that day's own readings, and the line under
it says what each column measures — how far before the apex the braking began, the slowest speed,
and the time from turning in to the end of the corner. A line
above the table names the laps it reads, and a comparison's columns appear only when there is one
to make: none against the personal best when the latest day set it. Sessions entered before
corners were kept offer **Read Their Corners**, as do sessions whose corners were measured before
a correction to how the app measures them — braking that belongs to the next corner (#438), and a
kink few of the session's laps find no longer counted as a corner (#585), a bend most of them turn
through counted though the best lap smoothed it (#598) — so a fixed reading
reaches sessions already in the logbook. A session this version has read is not offered again, even
when it has no corners to show: a recording with no complete lap has none to find.

Every chart on the page is laid out the same way: its sessions in the order they were driven, one
date under each track day and a dashed line between one day and the next. That goes for the grip
chart too, whose points of one day share that day's date.

#### Did a change help: filters and Before and After

When the sessions at the circuit noted different **Tyres**, [setups](#the-setup-sheet), surfaces or
weather, a pop-up for each sits under the summary — *Every Set*, *Every Setup*, *Every Surface*,
*Any Weather* — and choosing one narrows every chart and table to the sessions driven that way;
**Show All** puts the rest back.

**Before and after**, below the corners, compares two ways of driving the sessions that are left.
It compares nothing until you choose: **Compare by** offers each thing they differ by — the tyre
set, the setup, the surface, the weather, or any one value of the setup sheet, such as *Cold
Pressure, Rear Left* — and **Nothing** to put it away again. **Before** and **After** then start on
the last two values you drove. It reads the two sides as a sentence (*Soft rear: each
session's best averaged 0.20 s quicker than Base (1 session against 2)*), then a table of sessions,
each session's best averaged, the best, the optimal and the lap spread, then which sectors and
which corners were quicker and slower, with each corner's minimum speed and time against the
other side — a gain in one corner is often given back in another. It warns when the difference
may not be the change: one session on a side, or every session of one side on another surface,
tyre set or in other weather.

### Performance in Trends

When any session in the logbook has [performance runs](#performance-runs-060-the-quarter-mile-and-stops),
**Trends** has a **Performance** section: it is below the lap charts with a circuit chosen, and on its
own without one, since a drag strip or a test road is seldom a circuit the logbook knows. A sentence
says how far each car's 0–60 (0–100 km/h) has come from its first measured session to its best.
**Personal bests by car** lists each car's best 0–60, quarter mile with its trap speed, and 60–0
(100–0) stopping distance, with the day each was set; click one to open that session. Below it, with
two measured sessions or more, a chart of the 0–60 and one of the quarter mile have a line per car,
grouped by track day like the lap charts, so a new tyre, a tune or a better launch shows as a step.
Choose a car in the sidebar to see only its sessions.

### Car against car

With two cars at the circuit, **Car against car** at the foot of Trends reads each car's best lap
against the other's: which is quicker and by how much, both speed traces over distance, and a
sentence per corner naming the car — where one brakes later, carries more speed through the apex
or leaves faster.

### The season

![The Season for 2026: track days, sessions, laps and distance, the best at each circuit, every circuit's best lap by visit, the most improved and most costly corner, a goal reached, and the plan still open](images/season.png)

**Season** sums a year up — pick the year and, with more than one car, the car: track days,
sessions, laps and the distance driven (each session's distance read where its GPS could be
trusted — [what the Logbook's figures leave out](#how-good-a-sessions-gps-is)); personal bests set; the best at each circuit with its date, car and
visits (track days), starred when it was new; a chart of every circuit's best of each track day,
the visits evenly spaced in the order you made them, each under its own date; the
most improved and the most costly corner against the track day before; the goals reached that year;
and the plans still open at the circuits you visited. **Export as PDF…** for paper (the goals
reached are in it too), **Export Card…** for a 1080 × 1920 picture to post.

The Season follows the Logbook's sidebar. Choose a year there and the page is that year; a car,
and it is that car's (its **Car** pop-up says so); a circuit, and the page is that circuit alone —
its days, sessions and laps, its best, its laps by visit and its goals reached — with the heading
saying so, *Season 2026 at Sonoma Raceway*, as the PDF and the card exported from it do. A track
day limits it to the day's circuit in the day's year, whichever layout each session drove. **All
Sessions** is the whole year again. The page's own pop-ups work the other way too: with a year or a
car chosen in the sidebar, another year or car chosen on the page is chosen in the sidebar as well.

## 6. Before you go back

Before you go back to a circuit, choose it under **Circuits** in the Logbook's sidebar. Its card,
above its sessions, gathers what to take with you.

### The circuit's card

![A circuit's card in the Logbook: six visits and the personal best with Name Turns, Track Edges and New Track Day Here under them, how the last visit went, its turns, its start/finish line and sectors with Start/Finish and Sectors beside them, a plan for next time with an experiment for each of two corners, and a lap-time goal still to reach and one reached](images/circuit-card.png)

The card says how many visits you have made, your personal best there (when, and in what car) and
how your last visit went against it. Under **Plan for Next Time** is the plan you made in the
Coaching window for that circuit ([A plan for next session](#a-plan-for-next-session)) — each line
can be changed right there, **Add to Plan** adds one and the minus removes one. A line is shown in
full, on as many rows as it needs. The card's buttons sit beside the circuit's name where there is
room and under it in a narrow window, so their names are never cut short. With no plan
yet, **Start a Plan** begins one from **Where the Last Visit Lost Time** — the corners where your
last visit's best session was slowest against your best lap, with how much and whether you braked
earlier or were slower at the apex — and **Make a Plan in Coaching…** opens Coaching on that session
to write one from its laps; the plan saved there is on the card at once. Each change, the one made
in Coaching too, is one step of the Logbook's Edit ▸ Undo.

**New Track Day Here…** begins the next day at the circuit, and that day shows the same card until
its first session arrives. A plan is kept with a circuit the catalogue knows; for a circuit named by
hand the card says so.

### The circuit's turns

Out of the box the app counts a circuit's corners 1, 2, 3…, which is rarely what the circuit calls
them. **Name Turns…** — on the card, or **Session ▸ Name Turns…** in the menu bar, which names the
turns of the circuit whose card is showing, else of the circuit the session on show was driven at
— draws the circuit from your best lap there, with each corner
numbered on the map and a field for each beside it; the field you are typing in lights its corner.
The list is headed for its two halves: on the left the corners *found on the lap*, on the right
*the circuit's turn* for each.
Type what the circuit calls each turn — *3a*, *Carousel*. After the one turn the circuit numbers its
own way, **Number the Following Turns from Here** (also on a field's right-click menu) calls the
turns after it 4, 5, 6…. Leave a kink blank: it is not one of the circuit's turns, the map does not
number it, and Coaching and Trends call it by the turns either side.

**Done** keeps the names for the circuit — for that configuration of it, if it has more than one
([Configuration](#configurations-a-circuits-layouts)) — and the sessions there are read again with
them, so Trends, goals, plans, Coaching and each session's **Grip** row call the turns by their
names, and a video at the circuit starts with them. Each name stays on its turn on every lap and
every visit, even one that finds a kink the best lap did not. **Edit ▸ Undo Name Turns** puts them
back. Names are kept for a circuit the catalogue knows, as a plan is.

Under the circuit's last visit the card says what its turns are: how many the laps find and how
many are named (*12 turns found on the laps; 4 named, the rest numbered.*), or, once you have set
them, *12 turns, set by hand and all named.* A turn that keeps only its number — the count the
sheet types in for you, or a number you typed — is numbered, not named. The line changes as soon as
you click **Done**, and back with **Edit ▸ Undo Name Turns**.

#### Adding and moving turns

The laps cannot find every turn a circuit numbers — a fast kink is barely a bend — and the place
they find a long bend's apex is not always where the circuit's map puts it. In **Name Turns…**,
**click the track line** to add a turn there: while the pointer is close enough to the line for a
click to add one, a dashed ring with a plus shows on the line where the turn will go, and with no
ring a click adds nothing. The turn is named after the turn before it (*3a* after *3*), and its
field is marked **Added**. **Drag a turn** along the line to move it, or select it and
use the **arrow keys** (Shift moves it ten times as far); **Add Turn** adds one halfway to the next.
**Right-click** a turn you added to remove it. **Zoom In** and **Zoom Out** at the map's corner, or a
pinch, bring a turn close enough to place precisely. While the sheet is open, Edit ▸ Undo takes back
each change, and **Done** is still one step: **Edit ▸ Undo Name Turns**.

Once you have added or moved a turn, the list *is* the circuit's turns — the sheet says *Every
session here is measured at these turns.* Each is measured on every lap like a corner the app
found: the speed at its apex where you put it, the time through it, the brake point. A kink one lap
happens to find is no longer a turn, so every session at the circuit has the same turns to compare
in Coaching, Trends and goals, and on a new video's track map. Until you add or move one, corners
are found on each session's laps as before. A turn left blank is not one of the circuit's turns.

A video that has its laps from the Logbook has the circuit's turns, and takes them again when they are set or renamed
there; the status line says so. A video saved by an earlier version, or one whose session nothing times yet, keeps the
turns it has, so it draws what it always drew. When the circuit's turns have changed since, its **Track Map** inspector
(and the data file's **Corners**) says so and offers **Use the Circuit's Turns**, which gives the
video the circuit's list in one step; **Edit ▸ Undo Use the Circuit's Turns** puts its own back.

### The track's edges

A lap says where the car went and not where the road ends, so on its own [Replay](#replay-your-laps-in-3d)
guesses how wide the track is. Where a circuit has an [aerial photo](#the-circuit-from-above), the app reads
the two edges of the tarmac off it, along your best lap there, and Replay draws its road at them. So does
[Coaching](#4-being-coached), behind the lines through a corner, and a video's Track Map can be
[drawn as the road](#a-track-map-drawn-as-a-road) between them. The app measures them by itself
when the photo comes, or when you add a session at a circuit that has one, and it happens on your Mac: nothing
is sent for it. The card says so: *Track edges measured from the aerial photo; 3 stretches to check.*

**Stretches to check** are where the photo could mislead: a shadow or a tree over the edge, a paddock or
another road joining the track. There the edge carries on from what is sure on either side, and it is worth a
look. So is a place where the photo seems to have the edge well inside where you drove. The edge is where the tarmac ends, so a painted kerb is outside it. Click **Track Edges…** on the card,
or choose **Session ▸ Track Edges…**, which shows the photo with your best lap there and both edges. An edge
that is sure is a whole line, a stretch to check is dashed, and where the app has no edge at all Replay's
estimate is dotted. The sheet says how many stretches there are to check, as the card does, and whether part of
the edges is not measured. **Next** and **Previous** go from one of these places to the next.

**Where you drove is track.** The laps of every session you have at the circuit say where the tarmac certainly
is, and an edge is not drawn inside them: where the photo has one there it is moved out to the laps, and is one
to check. What a wheel on the kerb and the accuracy of the GPS and the photo explain is left as the photo has it. A
lap that ran off by itself moves nothing, and nor do the laps in and out of the pits. With more than 12 sessions at
the circuit, the 12 newest are read, and the one with your best lap if it is older.

The session with your best lap is the one the edges are measured along. While its file cannot be read, because it
is on a drive that is not connected, the app waits with measuring them by itself.

**A session whose GPS is rated [Poor](#how-good-a-sessions-gps-is) does not count** while there is another at
the circuit, as its laps can be metres off the track. If your best lap there is in such a session, Track Edges…
shows your best lap of the others, measures along that one, and says so: *with your best lap here on 3 May 2026,
not counting sessions whose GPS is poor.* If the GPS was poor in every session, the edges are measured along your
best lap of them all, the one Track Edges… shows, and the other sessions do not count. An edge the photo
shows clearly then stays where it is, even inside the laps, so the edges are worth a closer look.

- **Drag an edge** to where the tarmac ends. The edge follows for about 24 m either way, so one drag puts a
  stretch right, and a stretch you have moved is no longer one to check. Where the app had no edge, only the
  part you drag becomes one: the rest stays dotted, and the sheet goes on saying that part of the edges is not
  measured.
- **Looks Right** keeps the selected stretch as it is drawn.
- **From the keyboard**, ← and → go along the edge, ten places at a time with Shift, and ↑ and ↓ move it out
  and in by 0.25 m, or 1 m with Shift. **Left Edge** and **Right Edge** choose which one.
- **Zoom In** and **Zoom Out** at the photo's corner, or a pinch, bring the track closer; drag anywhere off
  the edges to move about.
- **Measure Again** reads the edges off the photo once more, with the laps of every session you have there by
  now. It asks first when you have put some right by hand, as those are replaced.
- **Remove Edges** takes them off the circuit: Replay goes back to its estimate, and Coaching to the lines
  alone. A video keeps the copy it has until you take that away too. The app does not measure
  them again until you ask it to.

**Edit ▸ Undo** takes back each change while the sheet is open. **Done** keeps them all, and is one step in the
Logbook: **Edit ▸ Undo Edit Track Edges**.

Click **Cancel**, or **Done**, while the edges are being measured again, and that measuring is dropped.

Some things the app will not do by itself. Edges you have put right are never replaced, and edges it has
already measured are not measured again because you came back for another day. Where a photo does not show the
track clearly, or was taken before the circuit was built, it keeps no edges rather than guess. **Track Edges…**
then says why, and you can drag Replay's estimate to where the tarmac ends: the parts you drag are kept. Each
[configuration](#configurations-a-circuits-layouts) has edges of its own, measured from the sessions driven on it.

**Track Edges…** is there for every circuit the app knows with a lap of yours. Where the country's photos want
[a key](#countries-that-want-a-key) and there is none, it says so and has the button to enter one, and where nobody has
an open photo it can measure on [a satellite picture](#circuits-nobody-has-an-open-photo-of) on your own account. Edges remember whose photo they were measured
on, with the credit its licence asks for, and are kept with the circuit, so **Export Track Definition…** hands them on with
its turns, all but those measured on a satellite picture.

### Goals

**Goals** are on the same card. **Add Goal…** sets what you are aiming for at the circuit: a **lap
time**, **consistency** (your flying laps within so many seconds of each other in one session), or
**a corner** — the time through it, or the speed at its apex, on a session's best lap — in any car
or one, and by a date if you like. Each goal says how far there is to go (*Best 1:42.31 — 2.31 s to
go*) or the day it was reached; the minus removes it, and Edit ▸ Undo brings it back.

A goal is followed wherever the circuit's laps are: a lap-time goal is a dashed line on the
circuit's **Trends** chart and a consistency goal on its consistency chart; when you add a day's
files, the report says which goals the new sessions reached, or how much closer they came; and the
**Season** lists the goals reached that year, on the page and in its PDF.

## 7. Coming back

Back from the next day, the same steps close the loop:

1. **Begin the day** with **New Track Day Here…** on the circuit's card, which names the circuit for
   you — or skip it, and **Add Files…** with no day chosen puts each file on the day its date and
   circuit say, with the car of your last session there.
2. **Add the day's files.** The sheet says how the day went against your last visit — *0.84 s
   quicker than your last visit (12 Oct) — a personal best* — and which goals the new sessions
   reached or how much closer they came ([What the import says](#what-the-import-says)).
3. **Show Trends**, beside Done, opens the circuit's Trends with the new day on it: its best,
   optimal and rolling lap among the others and, corner by corner, its best lap against the day
   before and your personal best — so the corners in your plan can be checked
   ([Trends](#trends)).
4. **Coach…** the new session, or **Compare With ▸** to read it against the last visit or your
   personal best there. The walkthrough's **Plan for Next Time** becomes the plan for the visit after
   ([Being coached](#4-being-coached)).
5. **New Video** lays the session out with the template you used last time; export the best lap,
   every lap, every corner or a debrief ([Making a video](#3-making-a-video)).

At the end of the year, the **Season** sums it up ([The season](#the-season)).

## 8. Command line

`onboard` does the same work without the app: `probe` inspects a data file, `coach` reads one
lap against another and says where the time went, `render` exports a video, `sync` finds the
data/clip offset from motion, `logbook` keeps the logbook of track days, `upload` sends a file to
YouTube and `bench` measures speed. See
[testing.md](testing.md).

Each release publishes it as `onboard-cli-<version>-macos.tar.gz`. Unpack it and run `onboard` from
the folder it makes. Keep that folder whole: beside `onboard` are the circuit catalogue and the
other files it reads, and it looks for them next to itself. To have it on your `PATH`, link to it
rather than moving it:

```sh
tar -xzf onboard-cli-vX.Y.Z-macos.tar.gz
ln -s "$PWD/onboard-cli-vX.Y.Z-macos/onboard" /usr/local/bin/onboard
onboard probe session.csv
```

`onboard` is signed and notarized like the app, so macOS runs a downloaded copy without asking.
The first time, macOS checks it with Apple, which needs a network connection.

The archives of 0.37.0 and earlier held `onboard` alone, and it stopped on every file with *unable
to find bundle*; it was also unsigned, so macOS stopped a copy downloaded with a browser. Build it
from source for those versions (`swift build -c release --product onboard` and run it from
`.build/release`).

`onboard coach session.csv` reads the quickest lap that is not the best against the best lap:
the top three corners by time lost, each with what happened ("Braked 22 m earlier than your best
lap", "Coasted 0.49 s longer") and what to try, then every corner in a table with its brake point,
minimum speed, exit speed and throttle against the reference, and whether the corner is driven
consistently across the session. `--lap 5` picks the lap; `--reference rolling` compares with the
fastest rolling lap (the quickest lap-length stretch starting anywhere, which often beats the best
timed lap), `--reference optimal` with the best sectors spliced together, `--reference lap:6` with
another lap; `--units imperial` writes the notes in mph and feet; `--json` prints everything as
data. A video works too: `onboard coach my.onboardproj` reads its first data input, with the
sectors, corner names and traffic marks the video has. `--traffic 312.5-330,1204-1215:flag` marks
stretches as held up by traffic (or `:flag`) in seconds of the data file, and the corners they cover
are left out of the coaching ([Traffic and flags](#traffic-and-flags)); `--suggest-traffic` lists
every corner of the session the telemetry suggests was traffic, with its stretch of the data file,
to check against the clip. `--other-car friend.csv=GR86` reads another car's log from the same
session as well, lists the stretches spent within 1.5 s behind it, and suggests the corners they
cover; repeat it for more cars. `--detect-traffic` reads a video's onboard clips for a car close
ahead (any file not read before) and suggests the corners with one. `onboard traffic GX010037.MP4`
reads clips on their own and lists the stretches of each with a car close ahead, in the file's
seconds; `--again` reads a file afresh. `--leave-out 5,9:flag` leaves laps out of the best, optimal
and rolling laps and the consistency ([Laps that don't count](#laps-that-dont-count)), with
`:traffic` (the default), `:flag`, `:offtrack` or `:other`; without either, a video is read with the marks in its file.
A data file that is a session in your Logbook is read through that session's attribute mapping, or its
car's, as the Coaching window reads it. The method is in [coaching.md](coaching.md).

A video that follows the Logbook's mapping, or how it works on the data, renders from the copy in its file, so `onboard` draws its data as
the app does. A lap of *another* session in it, such as a personal best, is read from the Logbook without what
you set for **All Sessions**, which is kept in the app's own settings.

**Performance runs.** `onboard probe drag.vbo --performance` lists every standing start: 0–30,
0–60, 0–100 and 60–130 mph, 0–50, 0–100, 0–200 and 100–200 km/h, then 60 ft, 330 ft, ⅛ mile,
1,000 ft and ¼ mile with trap speeds at the eighth and the quarter. Each stop is listed from 60 mph
and from 100 km/h, as distance and time. Distance times have a timeslip's 1-ft rollout and speed
times none. A slope over 1 % or a log under 10 Hz is noted beside the run. The method is in
[performance-runs.md](performance-runs.md).

**Runs.** `onboard probe autocross.vbo --suggest-runs` prints the start and finish the driving
suggests, as `--lap-line lat,lon,heading --finish-line lat,lon,heading`; given both, `probe` lists
the runs, each with its time or *DNF*.

**The logbook.** `onboard logbook new-day --date 2026-08-23 --circuit Sonoma --car Miata` begins a
day, `onboard logbook add <files or folders> --day <id or date>` puts files on it (`--car`,
`--driver`; without `--day`, each file goes on the day its date and circuit say; with it, every
file goes on that day and the line of one dated otherwise says so; a file with no laps of its own is
timed by its circuit's start/finish line, as in the app), `onboard logbook days` lists
the days and `onboard logbook list` the sessions with their day. `onboard logbook export
<folder|.csv|.md>` and `onboard logbook import` take it with you.

## 9. Troubleshooting

- **Reporting a problem.** **Help ▸ Export Diagnostics…** saves one zip for a bug report: the
  app's log since it started, everything it told you, the open video's settings and file paths,
  a description of each data file (channels, units, ranges, laps — not the data itself), which
  ffmpeg it found, and any crash report from the last two weeks. No clips or data go in, and the
  app sends nothing: you choose where it is saved and whom to give it to. After a crash, the app
  offers to make one when it next starts.

- **Something happened and the message is gone.** **View ▸ Show Activity** (⌥⌘L) lists every
  message and error since the video opened; **Copy All** puts them on the clipboard.

- **The gauges lead or lag the picture.** Open **Sync** and nudge while watching a braking point.
  The panel stays out of the way under the preview, so you can scrub, look and nudge in a loop (in a
  low window the picture is smaller while it is open); its
  speed is in the unit your speedometer shows, so the two read the same number;
  the **−1f / +1f** buttons move by a single frame, which is finer than a tenth of a second at
  every normal frame rate. You can move the clip against the data as well as the data against
  the clip. Or run Auto-Sync by Motion. GoPro creation times can be tens of
  seconds off, which is why the GPS clock is preferred when the clip has one.
- **The data was not synced from timestamps when I added it.** The status line (and **View ▸
  Show Activity**) says why. *The clip's file creation time puts it 1 day, 16 hours before the
  log starts* means the camera's clock is wrong; Onboard Studio has synced by motion instead. When it
  is the clip's *GoPro GPS clock* that disagrees, the status line says the file was probably
  recorded at another time than the clip instead. To
  get timestamp sync back, turn GPS on in the camera or let GoPro Quik set its clock. When the
  status line asks *is it this clip's data?*, the clip's GPS clock or the Logbook says the file
  was recorded at another time than the clip: the file is most likely the wrong one ([Starting from files instead](#starting-from-files-instead), step 3).
- **A GoPro clip appears upside down.** Onboard Studio honours the camera's orientation flag; select
  the clip and set **Rotation** to 180° in the inspector's **Crop** section if the camera was
  mounted inverted without setting it. Coaching's **Watch** and the **Data** view's picture play
  the recording as the camera wrote it, chapters joined, and leave a video's **Rotation** aside:
  a recording the camera marked as upside down plays upright there, and one it did not mark plays
  upside down there even when the video you make is upright.
- **Stabilisation does little, or nothing.** Choose the method the camera supports: *From camera
  motion data* needs a GoPro HERO8 or later recorded with HyperSmooth off; otherwise use *From the
  picture* or *With Gyroflow*. A shot that is mostly deliberate movement (looking around in the
  pits) has little shake to take out. More **Smoothing** steadies more; if edges show, raise **Zoom**.
- **Gyroflow is not found.** Install it into Applications (see *Stabilisation ▸ With Gyroflow*), open it
  once, then choose *With Gyroflow* again; the inspector checks each time it is shown.
- **The steadied picture disappeared.** A Gyroflow copy was moved or deleted, so the recording is
  shown; choose **Stabilise Again**.
- **A file will not open.** MTS, MKV and some AVI files need `ffmpeg` installed
  (`brew install ffmpeg`); Onboard Studio converts them on first use.
- **Missing media after moving files.** The sidebar marks the input; select it and press
  **Relink…**. A data file that is not found to be the drive that was there
  [leaves its session](#attributes-what-your-channels-mean).
- **An export is slow.** `onboard bench --export` reports the speed; on Apple silicon 4K HEVC
  runs at about twice real time. Large scripted objects cost the most.
- **A session went on the wrong day.** Select it (or several) and choose **Session ▸ Move to Day**,
  or drag it onto the day in the Logbook's sidebar; ⌘Z puts it back. A camera or logger with its
  clock wrong is the usual cause: **Add to This Day** in the import sheet puts such files on the day
  you chose; a recording among them whose clock matches no session there goes with the day's one
  session that has no clip. A recording that is a session of its own is put with the session it
  filmed in three steps: [A recording that became a session of its own](#the-days-clips).
- **One car is spelt two ways.** Choose either under **Cars** in the sidebar, **Rename…**, and type
  the other's name: they become one car, with both cars' notes.
- **A clip is on no session.** Its row under **Clips** in the day's header says it overlaps none;
  the pop-up beside it says whose it is. Coaching then lines it up with that session from its sound
  and movement; if it says the clip could not be lined up, choose **Line Up…** and move it into place.
- **In Coaching or Analysis a clip is ahead of the data, or behind it.** In the Logbook, choose
  **Line Up…** beside the clip in the session's detail:
  [Line a clip up with its data](#line-a-clip-up-with-its-data). A video made from the session follows.
- **A session has no personal best or Trends.** It names no circuit and is listed under **No
  circuit** in the sidebar: name its day's circuit in the day's header.
- **A line above the sessions offers Read Them Again.** Those sessions were added before a
  correction to how laps are read and keep the laps they were read with; Read Them Again reads
  their files afresh and leaves the car, driver, conditions and notes alone.
