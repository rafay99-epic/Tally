# Tally v2 features, design round 2

Figma file: https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features (file key `amMFzAZlAP3fjrzwUkJm5E`)

Round 2 revises the six round 1 winners (1B, 2B, 3A, 4A, 5A, 6B). Each surface has its own page with three frames: Dark, Light (the same frame with the Light mode of `Color System`), and States. Round 1 pages are untouched. The Compare page (`2:10`) has a new "Round 2, the six winners revised" section (`35:314`) at the top, with a copy of each dark frame and a one line tradeoff.

Shared across surfaces:
- Sample data: clock 2:10 PM. Work (GOAT) 5 hour 62%, "Cap at 4:40 PM", weekly 41%, $28 left, credits last to Dec 18. Spare (Pro) 88%, lasts to its 2:55 PM reset. Syntax Lab Technology (GOAT) 22%. Side (Go) 9%. Old (Pro) key revoked. Order everywhere: Work, Spare, Syntax Lab Technology, Side, Old.
- Color rule: green when a window lasts to reset, orange (with hourglass) when it will cap before reset, red only at the cap now or for cap hits (with bolt). Key revoked is red with a prohibit glyph and the words.
- Inter and Nunito stand in for SF Pro and SF Pro Rounded.

File changes outside the R2 pages:
- **Light mode fixed.** The `Color System` Light aliases were broken: Light text was white and surfaces were mid gray. I remapped the Light column (Dark is unchanged, so round 1 renders the same). Added `Text/On-Action` (white in both modes) for radio dots and the Toggle knob, and rebound the Toggle knob to it. Dark looks the same as before.
- **New components** on the Components page, frame `23:28`: `Radio` (`23:37`, macOS radio, Selected and Default), `Account row` (`23:38`, the collapsed one line row), `Meter` (`23:46`, label, value with optional glyph, bar, neutral caption) and `Menu item` (`23:54`).
- I did not re-sync the Foundations frame labels to the new Light aliases or add a `Text/On-Action` swatch there.
- Figma resets paint opacity to 1 when a paint is bound to a variable, so ring tracks, heat strip tints and the stale menu bar label use layer opacity instead.

Pages: R2 · 1 Account card `24:33`, R2 · 2 Models and projects `24:34`, R2 · 3 History `24:35`, R2 · 4 Menu bar label `24:36`, R2 · 5 Settings `24:37`, R2 · 6 Widgets `24:38`.

## 1 Account card (from 1B)

Frames: Dark `25:2` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=25-2), Light `25:207` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=25-207), States `25:301` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=25-301)
PNGs: `docs/design/figma/round2/card-dark.png`, `card-light.png`, `card-states.png`

- 340 pt panel, 527 pt tall with 5 accounts (labeled beside it). Header: "Command Code", "Updated 1m ago" as plain text, "$6.83" with "today · 5 accounts".
- Work stays expanded because it will cap. Header: terminal tile, Work, GOAT capsule, then two icon buttons: copy glyph (Copy key for cmd) and arrow out glyph (Open in Studio).
- Meter grid: 5 hour "62%" orange with hourglass, caption "resets 6:10 PM"; Weekly "41%" green, "resets Sat"; Monthly "$28 left" orange with hourglass, "renews Dec 21". Captions are neutral reset times, so no forecast repeats.
- Forecast lines, only for windows that cap: hourglass "Cap at 4:40 PM" (orange) + "5 hour"; hourglass "Credits last to Dec 18" (orange) + "Monthly". Then gauge "Tight plan · 4 caps this week" in neutral text, and "$4.89 today $41.20 this period".
- Fine accounts collapse to one row each in one inset list: Spare Pro 88% ✓ 2:55 PM, Syntax Lab Te… GOAT 22% ✓ 5:45 PM, Side Go 9% ✓ 3:30 PM, Old Pro ⊘ "Key revoked" in red. Footer: Settings, History, Check now, Quit.
- Side annotations: the three header buttons with tooltips "Copy key for cmd", "Copied" (check glyph, green) and "Open in Studio". A 5 hour meter hover tooltip: "62% used, up 15% in the last hour. Cap at 4:40 PM at the last hour's pace, 90 min before the 6:10 PM reset." The right click menu: Copy key for cmd ⌘C, Open in Command Code Studio, Check now ⌘R, Show in menu bar, Rename…. Plan fit lines: Tight and "Roomy plan · Pro would likely cover it".
- States: Stale ("From 42m ago" with a history glyph, values and bars gray, no forecast lines). Error, offline (inset strip "Offline · data from 2:02 PM" with Retry, values gray, Old still shows Key revoked). Empty ("No accounts yet", Add account…). Checking… (header reads "Checking…", Check now disabled, Old's row reads "Checking…" after its key was updated).

Checklist
- [x] Forecast line only on windows that cap before reset; nothing for safe accounts
- [x] Copy key for cmd as a header icon button, distinct glyph from Open in Studio, tooltip, Copied state, plus the right click item
- [x] No truncated captions: "Credits last to Dec 18" is a full width line; meter captions are short reset times
- [x] Plan fit as one short line with a glyph (Tight shown, Roomy in the side); the sentence lives in History
- [x] Collapsed rows for fine accounts, expanded for urgent; all 5 shown; panel height labeled (340 × 527 pt)
- [x] Stale, error (offline, key revoked), empty and Checking… states; dark and light
- [ ] Long name in a collapsed row: "Syntax Lab Technology" truncates at the end to "Syntax Lab Te…" in the 340 pt panel (name, capsule, %, glyph and time don't all fit). The full name shows on hover and in History and the widgets. Widening the panel to about 380 pt would fix it.

## 2 Models and projects (from 2B)

Frames: Dark `26:2` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=26-2), Light `26:200` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=26-200), States `26:366` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=26-366)
PNGs: `docs/design/figma/round2/usage-dark.png`, `usage-light.png`, `usage-states.png`

- In the panel, under a placeholder line for the account cards. The card header is the cpu tile, "This Mac", the total "$5.03" (shown once) and a "7 days" popup.
- Model table, columns Spend, Turns, Cached (12 pt, right aligned): glm-5.3-flash $3.10 212 48%; deepseek-v4-flash $1.42 96 31%; ling-3.1-flash $0.20 40 12%. A thin blue share bar under each name (62%, 28%, 4% of spend). Then "3 more".
- Project table: envpilot $2.30 152 44%; tally $1.65 131 38%; lumo $0.77 65 29%; share bars; "5 more". The Per turn column is gone.
- Side: the span popup open (Today, ✓ 7 days, 30 days). A row hover tooltip: "glm-5.3-flash: 212 turns, 48% of input from cache, $0.015 a turn, 62% of spend". The model table expanded with all 6 rows, including kimi-k2.5-turbo $0.17, a middle truncated "qwen3.5…preview" $0.09 and minimax-m2.1 $0.05, then "Show less".
- States: the 5 account panel with this card (340 × 888 pt). Empty: "No cmd turns in the last 7 days". Stale: "42m ago" next to This Mac, figures gray. Error: "Can't read the cmd logs" with Try again. Checking…: "Checking…" in place of the total.

Checklist
- [x] Long names truncate in the middle, never wrap
- [x] Per turn column dropped (kept in the hover tooltip); header reads "Cached"
- [x] Thin share bar per row
- [x] Top 3 per table plus an expand row. The data says "3 more" (models) and "5 more" (projects) rather than the brief's example "4 more".
- [x] Total shown once, in the header; header says "This Mac"
- [x] Empty state for no cmd turns in the span, plus stale, error, Checking… and the 5 account view; dark and light

## 3 History (from 3A)

Frames: Dark `28:43` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=28-43), Light `28:1233` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=28-1233), States `30:119` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=30-119)
PNGs: `docs/design/figma/round2/history-dark.png`, `history-light.png`, `history-states.png`

- Two "Usage history" windows side by side. Toolbar: account popup, 7 / 30 / 90 days, the date range, and one "Export" pulldown.
- Left, All accounts · 90 days (Sep 2 to Nov 30): readouts "$764.44 spent", bolt "18" 5 hour cap hits in red, "100%" peak 5 hour and "97%" peak weekly in neutral text.
- Heat strips, one per account, 90 day cells tinted by peak 5 hour (none, under 50%, 50 to 79%, 80% and up, red cap hit). A count at the right: Work bolt 14, Spare 0, Syntax Lab Technology 0, Side 0, Old ⊘ (gray after the Nov 21 revoke). Tick marks on every Monday, labels "Mon Sep 7", "Mon Oct 5", "Mon Nov 2", "Mon Nov 30", and a legend.
- Weekly chart "Peak 5 hour per week, Sat to Fri": 14 bars, green weeks, red weeks with bolts (Sep 26 to Oct 10 and Oct 31 to Nov 21), and this week orange with an hourglass because Work will cap today. There is a cap line and no numbers on the bars. Then 14 weekly rows (Week of, Spend, Peak 5 hour, Peak weekly, Cap hits) and a "90 days" total.
- Plan fit sentences: "Work is tight: it hit the 5 hour cap 4 times this week. Spare had room each time." and "Syntax Lab Technology is roomy: weekly never passed 35%, so Pro would likely cover it."
- Right, Work · 30 days: "$163.40", bolt "11", "100%", "97%". A daily chart of 30 bars with bolts on the 9 cap days, today orange, blue lines at each Saturday ("Sat, weekly reset" in the legend) and Monday ticks. Then 30 daily rows from "Mon 30 (today)" to "Sun 1" with a total. Plan fit: "Tight: Work hit the 5 hour cap 4 times this week, on Wed, Thu (twice) and Fri. Spare had room each time, so moving some work there would avoid the caps."
- States: the Export menu open with "Daily CSV…" (one row per account per day: date, spend, peak 5 hour, peak weekly, cap hits), "cmd turns CSV…" (every cmd turn on this Mac: time, model, project, tokens, cache hit, cost), and "Copy summary ⌘⇧C" with its text previewed. Empty: "No usage on Side in these 7 days", "Last turn on Nov 19". Error: "Old's key was revoked on Nov 21. History stops there." with Update key…. Stale: "From 42m ago" in the toolbar, readouts gray. Checking…: "Checking…" in the toolbar.

Checklist
- [x] Account popup has "All accounts", showing per account 90 day heat strips with weekday and date ticks above the chart
- [x] Chart bars encode peak 5 hour, tinted by the color rule, bolt markers on cap days; no numbers repeated from the table
- [x] 30 days shows daily rows; 90 days shows weekly rows (14, Sat to Fri)
- [x] Weekly reset (Sat) marked on the daily chart; the weekly chart's bars are the Sat to Fri windows
- [x] Red only for cap hits; peak readouts and table peaks in neutral text
- [x] One Export menu whose items say what each file holds, with the summary previewed
- [x] Plan fit sentence lives here
- [x] Empty, error, stale and Checking… states; dark and light

## 4 Menu bar label (from 4A)

Frames: Dark `32:2` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=32-2), Light `32:106` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=32-106), States `32:171` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=32-171)
PNGs: `docs/design/figma/round2/label-dark.png`, `label-light.png`, `label-states.png`

- A "Menu bar" settings card with four standard macOS radio rows: 5 hour (selected), Ring, Busiest, Weekly. There are no descriptions, no highlighted row and no "Shown now" strip.
- Each row ends with its sample drawn on a slice of menu bar at true size: 24 pt tall, 16 pt ring, monochrome template style (one color, track at 30%). Samples: ring at 62% + "62%", ring at 62% alone, ring at 88% + "Spare 88%", ring at 41% + "Wk 41%".
- Below a divider: "Account" with a Work popup.
- Side: the Account popup open with all 5 accounts (Old grayed, "Key revoked" in red), and "Busiest selected: Account grays out" (Busiest radio, disabled Work popup).
- States: One account (only 5 hour, Ring and Weekly; no Account row). Busiest selected (Account label and popup disabled). Five full menu bars (Ghostty Shell Edit View … Control Center glyph, "Mon Nov 30 2:10 PM"): live "62%". Stale, where the label dims to 40% and a tooltip reads "Work 62%, from 42m ago". Key revoked (prohibit glyph + "Revoked"). Checking… on first launch (empty ring, no number). The same bar in light appearance.

Checklist
- [x] Standard macOS radio buttons; short names 5 hour, Ring, Busiest, Weekly
- [x] "Shown now" strip removed
- [x] Samples at true menu bar size, monochrome template style, ring fill matching the value, weekly text "Wk 41%". The 13 pt label text is drawn at 12 pt, because the file's type scale snaps between sizes to the step below.
- [x] Account popup grays out when Busiest is selected; Busiest hidden with one account
- [x] Stale and revoked label states (plus Checking…); dark and light

## 5 Settings (from 5A)

Frames: Dark `33:2` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=33-2), Light `33:127` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=33-127), States `33:200` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=33-200)
PNGs: `docs/design/figma/round2/settings-dark.png`, `settings-light.png`, `settings-states.png`

- 560 pt Settings window: app icon, "Settings", "5 accounts", and a placeholder line where Accounts, General, Menu bar and Updates sit. There is no Global shortcut card and no "Opening Tally" card.
- Alerts card (bell tile): "5 hour use" with a popup reading "80% used"; "Key revoked" with a toggle on.
- Diagnostics card: four rows with icon tiles. "Engine running", "Port 47821 · up 3h 12m · checked 1m ago". "Logs", "2.4 MB · last 7 days" [Reveal]. "Command line tool", "tally is not on your PATH yet" [Install]. "Diagnostics", "Versions and recent errors, never keys" [Copy Diagnostics]. There is no Healthy tag.
- Side: the 5 hour popup open: Off, then 50%, 75%, ✓ 80% used, 90%, 95%.
- States: notifications denied (inset strip "Notifications are off for Tally" with "Turn on in System Settings"); Alerts off (popup "Off"). Engine stopped (red power tile, "Engine stopped", "Stopped at 2:04 PM after an error" in red, [Restart]) together with the tool installed ("Installed at /usr/local/bin/tally"). Checking… (Engine row reads "Checking…").

Checklist
- [x] Global shortcut removed entirely; no "Opening Tally" card (decision: `tally open` and the Open Tally App Intent, nothing in Settings)
- [x] 5 hour threshold as a popup (Off, 50%, 75%, 80% used, 90%, 95%); "Key revoked" toggle
- [x] Notification permission denied state with "Turn on in System Settings"
- [x] Diagnostics as icon tile rows: Engine (running with port and uptime; stopped with Restart), Logs (size, Reveal), Command line tool (not on PATH with Install, or the installed path), Copy Diagnostics
- [x] Healthy tag dropped; dark and light; Checking… state

## 6 Widgets (from 6B)

Frames: Dark `34:2` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=34-2), Light `34:243` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=34-243), States `34:418` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=34-418)
PNGs: `docs/design/figma/round2/widgets-dark.png`, `widgets-light.png`, `widgets-states.png`

- Large 364 × 382: "Command Code", "2:10 PM". One meter row per account, most urgent first: Work hourglass "Cap at 4:40 PM", bar, 62% orange; Spare ✓ "Lasts to reset 2:55 PM", 88% green; Syntax Lab Technology ✓ "Lasts to reset 5:45 PM", 22%; Side ✓ "Lasts to reset 3:30 PM", 9%; Old ⊘ "Key revoked", empty bar. Footer: "$6.83 today, all accounts" and "$58.40 this period". No model list, no hero number, rows fill the height.
- Medium, 5 accounts: "Command Code · 5 hour", then compact rows of name, %, glyph and time (Work 62% ⧗ 4:40 PM, Spare 88% ✓ 2:55 PM, Syntax Lab Technology 22% ✓ 5:45 PM, Side 9% ✓ 3:30 PM, Old ⊘ Key revoked).
- Medium, one account: Work with three meters (5 hour 62% ⧗, Weekly 41%, Monthly $28 left ⧗) and one forecast line "Cap at 4:40 PM" + "Credits last to Dec 18".
- Small: metric 5 hour ("Work · 5 hour", 62% orange ⧗, bar, "Cap at 4:40 PM", "resets 6:10 PM"). Metric Next cap ("in 2h 30m", ⧗ "Cap at 4:40 PM", "Work · 5 hour 62%"). Next cap when nothing will cap (✓ "Lasts to reset", "6:10 PM", "Work · 5 hour 41%").
- Edit widget: Account Work, Metric 5 hour, Done; the Metric menu open: 5 hour, Weekly, Monthly, Next cap, Spend today.
- States: stale small, medium and large (values and bars gray, one "42m ago" caption with a history glyph, no pill, no button). Error small: "Key revoked" with "Update the key in Tally", and "Tally isn't running" with "Last seen 2:04 PM". Empty small: "Add an account in Tally". Checking… small.

Checklist
- [x] Large: one meter row per account (5, most urgent first), today's and this period's spend, no machine wide model list, no duplicate hero number, no dead space
- [x] Medium: compact rows for 5 accounts, most urgent first; single account variant
- [x] Small: metric options including Next cap ("in 2h 30m", "Cap at 4:40 PM") with the safe fallback "Lasts to reset 6:10 PM"
- [x] Weekly bars dropped (the large widget no longer has them)
- [x] Stale: one "42m ago" caption, no pill; error, empty and Checking… states; dark and light
