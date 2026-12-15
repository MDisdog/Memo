# Memo for Mac

A small personal planner for tasks, exams and study sessions, built with SwiftUI.

## Build and install

```sh
./build.sh                 # builds ../Memo.app
./build.sh ~/Applications/Memo.app
```

The app is ad-hoc signed for local use. Planner data lives in
`~/Library/Application Support/Memo/Planner.json`; automatic backups live in the
`Backups` folder beside it.

## Tests

```sh
./test.sh
```

The suite covers the legacy 1.4 file format, reminder timing, exam tags, review
links, planned/actual minutes, plan-for-today, delete/undo, automatic backups,
version restore, attached tasks, custom tags, repeat rules, corrupt-file
protection, and (1.9) desktop-bubble pinning, colour validation, bubble settings,
the deadline-growth curve, priority scaling, and the 2D physics engine
(collisions, drag momentum, walls, edge cohesion, gravity, idle detection).

## What changed in 1.9

- **Desktop Bubbles** — pin any open task, exam or memo to your desktop as a
  floating, translucent bubble. Bubbles use Apple’s glass material (Liquid Glass
  on macOS 26+, `NSVisualEffectView` on macOS 14–25), sit behind app windows,
  can be dragged anywhere, and never block clicks on the desktop or the corners
  around the circle. Pinning is a quick action on every open row and a toggle in
  the editor; unpinning, completing or deleting removes the bubble, and ⌘Z
  restores it.
- **Physics** — bubbles collide elastically, transfer momentum when you flick one
  into another, bounce off the screen edges and settle. Paused automatically when
  nothing is moving.
- **Edge cohesion** — a bubble near a screen edge drifts flush against it and
  flattens slightly along the contact axis; dragging it 28 pt away detaches it.
- **Deadline and priority sizing** — bubbles grow as the due date approaches
  (largest when due today or overdue), and high-priority tasks plus Summative
  exams show larger.
- **Gravity and tilt** — bubbles drift toward the low side of the screen. macOS
  has no public accelerometer API, so Memo first tries the undocumented Apple
  Silicon SPU sensor read-only and falls back to a Virtual Tilt dial that works on
  every Mac. The settings sheet says which one is active.
- **Bubble Settings** — a sheet from the toolbar or ⇧⌘B with a master switch, a
  toggle for every behaviour (all on by default), default colour swatches,
  transparency and base-size sliders, and an interactive tilt dial.
- Settings live in `~/Library/Application Support/Memo/BubbleSettings.json`; the
  planner file only gains two optional entry fields (`pinnedToDesktop`,
  `bubbleColorHex`), so 1.4–1.8 files load unchanged.

## What changed in 1.8

- **Repeating entries** — a task, memo or exam can repeat every day, week, two
  weeks, month, quarter or year. Completing it keeps the finished occurrence in
  Completed and schedules a fresh copy on the next date, so history is kept and
  the repeat keeps going. The rule is edited with the new **Repeat** picker and
  past occurrences roll forward rather than landing in the past.
- **Custom tags** — the four built-in tags can now be extended with your own
  names, added from the editor’s **New tag** button. Custom tags get a stable
  colour, appear in filters and search, and keep working in Projects when you
  name a tag “Project”. Existing files load unchanged because tags are stored
  as plain strings.
- **Day-first date stepper** — the arrows beside the due date now change the
  day instead of the year. Clicking the date opens a calendar popover for bigger
  jumps. The same control is used for custom reminder dates.

## What changed in 1.7

- **Attached tasks** — an open task can carry attached tasks. Use the plus button
  on a task row to add one; it opens as a normal task with its own title and due
  date, and both entries stay in the planner. Child rows show “Attached to …”,
  parents show how many attached tasks are done, and the editor’s **Attached to**
  picker can re-link an existing task. Deleting a parent keeps its attached
  tasks but unlinks them; undo restores the link.
- **Sidebar counts and Projects** — Today, Projects, All entries, Tasks, Exams
  and Study show their open-item counts. Projects collects every entry tagged
  Project; adding an entry from that section starts a task with the Project tag
  already applied.
- **Deadline reminders** — tasks and exams can remind you one day before, at
  the due time, or at a custom date and time. Reminders are scheduled with
  macOS local notifications, so they still arrive after Memo quits. Memo asks
  for notification permission the first time you save a reminder.
- **Today and This week** — new one-click views. Today also gathers overdue
  items and undated tasks; undated tasks have a **Plan today** action. This week
  groups entries by day and summarises exams, completed items and planned study.
- **Exam tags** — exams now keep Summative, Formative, Homework and Project
  tags, and the header filters combine subject with tag.
- **Exams and review** — an exam row can create a linked review session; reviews
  are checked off like any study session, and planned versus actual review time
  appears on the exam row and in the Study header.
- **Undo and backups** — deleting shows an Undo banner and ⌘Z undoes the last
  change. Every save also writes a recent automatic backup (latest 30), with
  **Restore version** available from the sidebar, the File menu, and the
  **Restore Version…** command.

## Screenshots

The 1.8 UI is captured in `../output/screenshots/`: Today, This week, Exams,
Study, Projects, All entries, Tasks at the default and minimum window widths,
the exam / review / attached-task / repeating-task editors, restore versions,
and the undo banner.
