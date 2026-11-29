# Tally v2 features, design round 3 (final)

Figma file: https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features (file key `amMFzAZlAP3fjrzwUkJm5E`)

Round 3 revises all six round 2 surfaces against the panel's change list. Each surface has its own page, duplicated from its R2 page, with three frames: Dark, Light (the Dark frame cloned with the Light mode of `Color System`) and States (dark). R1 and R2 pages are untouched. Compare (`2:10`) has a new "Round 3, final" section (`58:1292`) at the top with a copy of each dark frame and a one line note.

Link pattern: `https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=<id with - for :>`

## File changes outside the R3 pages

- **Brief page** (`0:1`): new frame "Sample data, round 3" (`41:2`, [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=41-2)). It holds the one data set every surface uses: accounts, Work's 30 daily rows with totals, 90 days by account, cmd logs on this Mac, and derived values (Next cap, stale and offline times). PNG: `docs/design/figma/round3/data.png`.
- **Foundations** (`15:2`): the 37 alias labels in the Color System frame now match the remapped Light (and Dark) values, and both mode columns have a `Text/On-Action` swatch (`58:657`, `58:662`).
- **Components** page, new frame "Components / Round 3" (`39:31`):
  - Icons, Phosphor regular (`39:33`): caret-right, caret-up, stethoscope, wifi-slash, bell-slash, warning-circle, hourglass-simple-fill, lightning-fill, wifi-high, battery-high, magnifying-glass.
  - `Status` (`40:61`): glyph plus words, `Kind` = Cap, Resets, At cap, Revoked, Stale, Failing, Offline, Checking, with a `Label` text property.
  - `Account row R3` (`40:82`): collapsed row with no plan capsule, `State` = Default or Hover (hover adds the chevron), `Name` and `Value` properties and a nested `Status`.
  - `Tooltip` (`40:88`): one line or two line.
  - `Expand row` (`40:97`): "3 more" and "Show less" in one style.
- **Disabled style**: R3 dims disabled instances to 45% and keeps their secondary glyph, label and chevrons. I did not edit the shared `Disabled` variants because that would change R1 and R2.

## Sample data (all surfaces)

Clock 2:10 PM, Sunday Nov 30. "This week" means the last 7 days (Nov 24 to 30). Work (GOAT): 5 hour 62%, up 15% in the last hour, Cap 4:40 PM, resets 6:10 PM; weekly 41%, resets Sat; monthly $42 of $70 used, $28 left, credits last to Dec 18, renews Dec 21; $4.89 today, $41.20 this period; 4 cap hits in the last 7 days (Wed 2, Fri 2). Spare (Pro) 88%, Resets 2:55 PM, weekly 70%, $1.12 today. Syntax Lab Technology (GOAT) 22%, Resets 5:45 PM, $0.62. Side (Go) 9%, Resets 3:30 PM, $0.20. Old (Pro) key revoked since Nov 21, 4 cap hits on Nov 18 to 20. All accounts today $6.83.

The sums check out. Work's daily rows add up to $33.56 for the last 7 days, $41.20 for Nov 21 to 30 (the period) and $88.29 for Nov 1 to 30, with 8 cap hits. The 90 day total is $460.88 with 18 cap hits (Work 14, Old 4). cmd logs on this Mac: 7 days · $5.03 over 376 turns; models and projects both sum to $5.03.

## 1 Account card

Page `40:499`. Frames: Dark `43:891` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=43-891), Light `45:926` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=45-926), States `45:925` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=45-925)
PNGs: `docs/design/figma/round3/card-dark.png`, `card-light.png`, `card-states.png`

- Main panel, 340 × 581 pt. The header reads "Command Code / Updated 1m ago" with "Today $6.83 · all accounts" on the right. Work is expanded because it will cap. It has meters for 5 hour (62%, hourglass, "resets 6:10 PM"), Weekly (41%, "resets Sat") and Monthly ($42, hourglass, bar filled with used credits, "$28 left"), then two forecast lines ("Cap 4:40 PM · 5 hour · up 15% in the last hour" and "Credits last to Dec 18 · renews Dec 21"), the plan fit line and "$4.89 today $41.20 this period". Below it the collapsed rows show name, %, and a status line: Spare "Resets 2:55 PM", Syntax Lab Technology "Resets 5:45 PM", Side "Resets 3:30 PM", Old "Key revoked". The footer has Settings…, History, Check now and Quit.
- Three expanded (Work, Spare, Syntax Lab Technology) at the 640 pt cap. Header and footer stay pinned and a 510 pt viewport holds 693 pt of content. The viewport is shown scrolled 150 pt, with a hairline under the header and an overlay scroller.
- Side notes:
  - A hovered collapsed row with its chevron and a two line tooltip (full name plus plan).
  - The long name rule with a truncated sample.
  - Footer button tooltips: "Settings ⌘,", "History ⌘Y", "Check now ⌘R", "Quit Tally ⌘Q".
  - Card header buttons: Copy key for cmd, Copied, Open in Studio, Collapse.
  - The 5 hour meter tooltip.
  - Plan fit lines.
- States:
  - Stale: clock plus "42m ago", values secondary, Work keeps orange.
  - One account failing: Spare reads "Couldn't refresh · retrying", with "Rate limited · retrying at 2:14 PM" as the alternate wording and an explanatory tooltip.
  - Offline: one strip, "Offline · data from 2:02 PM" with Retry. No reset captions and no "renews" line.
  - Checking…: values at full contrast, only the status text changes. Old reads "Checking…" and Check now is disabled but keeps its glyph.
  - Empty.
  - The one disabled style.

Checklist
- [x] Header reads "Today $6.83 · all accounts"
- [x] Collapsed rows show a chevron on hover plus a tooltip
- [x] Footer icon buttons show their hover tooltips in a side note
- [x] Row state for one account failing while the rest are live (both wordings)
- [x] Offline: one data age statement, no "resets …" captions
- [x] Three accounts expanded at once, at most 640 pt, with internal scroll and pinned header and footer
- [x] Collapsed rows drop the plan capsule; "Syntax Lab Technology" shows in full at 340 pt
- [x] Words, not bare times, on every row
- [x] One stale style, one disabled style, Checking… at full contrast
- [x] Monthly bar fills with used credits, caption "$28 left"
- [x] Icon tile colors fixed per account (Work blue, Spare purple, Syntax Lab teal)
- [x] Dark, light, states
- Note: the collapsed row puts the status words on a second line under the name. Name, %, glyph and words cannot share one line at 340 pt. I measured name 157 pt, % 31 pt and "Resets 2:55 PM" with its glyph 105 pt, against 284 pt of room.

## 2 Models and projects

Page `40:1419`. Frames: Dark `47:608` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=47-608), Light `48:261` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=48-261), States `48:260` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=48-260)
PNGs: `docs/design/figma/round3/usage-dark.png`, `usage-light.png`, `usage-states.png`

- Full panel at 340 × 640 pt, scrolled to the bottom so the card shows in full: 720 pt of content in a 510 pt viewport, with header and footer pinned.
- The card header is a cpu tile, "cmd logs on this Mac" and a "7 days · $5.03" span pulldown. Below it is a Models | Projects segmented control and one table with the columns Spend, Turns and Cache hit. Each table shows its top 3 rows, each with a full width share bar on a track in a neutral fill, then "3 more" (models) or "5 more" (projects).
- Side notes: the Projects tab, the expanded table with all six models and "Show less" in the same style, a hovered row with a two line tooltip ("glm-5.3-flash" / "212 turns · 48% cache hit · $0.015 a turn · 62% of spend"), and the span menu.
- States:
  - First load: Checking… with no cached rows and the segmented control disabled.
  - Error: "Can't read ~/.commandcode/projects: permission denied" with Reveal in Finder and Try again.
  - Stale: header tile kept, clock plus "42m ago", values secondary.
  - Empty.

Checklist
- [x] One table at a time with a Models | Projects segmented control
- [x] Top 3, then "3 more"; "Show less" in the same style
- [x] Share bar spans the row on a track, neutral fill
- [x] Column "Cache hit"
- [x] Two line row tooltip
- [x] First load Checking…; error with reason, path and Reveal; stale keeps the header tile
- [x] Full panel height within the budget (640 pt)
- [x] Labelled "cmd logs on this Mac", span before the number
- [x] Dark, light, states

## 3 History

Page `40:2377`. Frames: Dark `49:787` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=49-787), Light `51:368` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=51-368), States `51:367` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=51-367)
PNGs: `docs/design/figma/round3/history-dark.png`, `history-light.png`, `history-states.png`

- Both windows have a native unified toolbar: traffic lights, "Usage history", the account popup, 7 / 30 / 90 days segments, the date range and an Export pulldown.
- All accounts · 90 days (808 × 597 pt):
  - Readouts: $460.88 spent, 18 cap hits, 100% peak 5 hour, 97% peak weekly.
  - Heat strips for every account, 90 cells of 5 × 14 pt in one row. Tints: none, under 50%, 50 to 79%, 80 to 99% in amber, cap hit in red, with a legend. Counts: Work 14, Spare, Syntax Lab Technology and Side 0, Old "4 ⊘". Old's strip stops at Nov 21 with a "Key revoked Nov 21, history kept" note.
  - Account table with a header and a 90 day total.
  - Plan fit: "Work is tight: it hit the 5 hour cap 4 times in the last 7 days."
- Work · 30 days (808 × 757 pt):
  - Readouts: $88.29, 8 cap hits, 100%, 97%.
  - Full width chart with a y axis (0 to 100%) and gridlines. A red "5 hour cap" line is labelled at 100%, blue Saturday reset lines mark Nov 1, 8, 15, 22 and 29, bolts sit on cap days, and today is orange with an hourglass.
  - Daily table that scrolls under a pinned header and a pinned "30 days" total, with an overlay scroller.
  - Plan fit sentence.
- States:
  - Export menu open: "Daily CSV…", "cmd turns CSV…", "Copy summary ⇧⌘C", with no preview.
  - After copying, the Export button reads "Copied".
  - Old · 30 days: history stays visible behind a "Key revoked Nov 21" note with Update key…, and the chart stops at Nov 21.
  - Empty: Old · 7 days.
  - Stale: "42m ago" in the toolbar, values secondary.
  - Checking…

Checklist
- [x] Account popup, 7 / 30 / 90 segments and Export in the native toolbar
- [x] Export items "Daily CSV…", "cmd turns CSV…", "Copy summary ⇧⌘C"; no preview; brief "Copied"
- [x] Chart at full content width with y axis values and gridlines, a labelled "5 hour cap" line, and Saturday reset lines visible in dark
- [x] Heat cells 5 pt wide (90 days fit one row, no wrap needed), the five tints, a legend
- [x] Old shows "4 ⊘", history visible with a "Key revoked Nov 21" note, no whole window error
- [x] Pinned header and total row; both windows under 760 pt
- [x] Plan fit sentence matches the data
- [x] Dark, light, states

## 4 Menu bar label

Page `40:5116`. Frames: Dark `54:493` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=54-493), Light `55:349` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=55-349), States `55:348` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=55-348)
PNGs: `docs/design/figma/round3/label-dark.png`, `label-light.png`, `label-states.png`

- Menu bar settings card with four standard radios: "5 hour", "5 hour, ring only", "Next cap" and "Weekly". Each one is drawn twice on a real 24 pt menu bar slice (the Tally item, then wifi, battery, search, Control Center and the clock):
  - Will cap before reset: ring plus "62%" plus a small hourglass. Weekly uses "Wk 84%", Thu Nov 27's value.
  - At the cap now: full ring plus "100%" plus a bolt.
- Monochrome template style throughout. A note says the label never shows a name; the account is in its tooltip and accessibility label.
- Side notes: the Account popup open, where Old is a disabled item with the subtitle "Key revoked"; the hover tooltip "Work · 5 hour 62% · Cap 4:40 PM"; Next cap selected, with the Account popup disabled (dimmed, chevrons kept).
- States, on full width menu bars at true size, each with its tooltip:
  - Will cap.
  - At cap.
  - Stale: dimmed to 40%, tooltip carries "42m ago".
  - Offline: dimmed, with a wifi-slash glyph.
  - Engine stopped.
  - Key revoked: the tooltip names Old.
  - Checking…: empty ring.
  - A light appearance bar.

Checklist
- [x] Every option on a real menu bar strip at true size, no gray pills
- [x] Options "5 hour", "5 hour, ring only", "Next cap", "Weekly" as standard radios
- [x] Each with a will cap sample (hourglass) and an at cap sample (bolt, 100%)
- [x] Next cap = the account that caps soonest; none capping falls back to the highest 5 hour use
- [x] States: stale, offline, engine stopped, revoked (tooltip names the account), plus Checking…
- [x] Disabled Account popup keeps dimmed chevrons; revoked account is a disabled item with a secondary subtitle
- [x] The label never shows a name, stated on the page
- [x] Dark, light, states
- Note: menu bar text is drawn at 12 pt, because the type scale snaps 13 pt down to 12.

## 5 Settings

Page `40:5630`. Frames: Dark `56:265` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=56-265), Light `56:440` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=56-440), States `56:439` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=56-439)
PNGs: `docs/design/figma/round3/settings-dark.png`, `settings-light.png`, `settings-states.png`

- 560 pt Settings window.
- Alerts card (bell, teal tile): "Alert when 5 hour use…" with the popup set to "Will cap before reset", a scope line "For · Any account", a "Key revoked" toggle and the summary line "Notifications allowed: banners, no sound".
- Diagnostics card (stethoscope, gray tile). Rows with fixed tiles: Engine (power, blue) "Engine running · Port 47821 · up 3h 12m" with Restart; Logs (gray) "2.4 MB · last 7 days" with Reveal; Command line tool (purple) "tally is not on your PATH" with Install; Copy diagnostics (teal) "Versions and recent errors, never keys" with Copy.
- Side notes: the alert popup open (Off, ✓ Will cap before reset, then Reaches 50%, 75%, 80%, 90%, 95%) and a glyph key.
- States:
  - Notifications denied, with "Turn on in System Settings".
  - Alerts off, which dims the scope line.
  - Restarting… with Restart disabled.
  - Logs missing, with Reveal disabled.
  - Tool installed at /usr/local/bin/tally, with Reveal.
  - Engine stopped, "Stopped at 2:04 PM after an error", with View log and Restart.
  - Install failed: "Couldn't install: /usr/local/bin is not writable", with Try again.
  - Diagnostics copied.

Checklist
- [x] "Alert when 5 hour use…" popup with Off, Will cap before reset (default), Reaches 50/75/80/90/95%
- [x] Scope line "Any account"; "Key revoked" toggle
- [x] Notifications: granted summary line; denied state with "Turn on in System Settings"
- [x] Engine: running (port, uptime), Restarting…, stopped with View log
- [x] Logs: size and Reveal; missing state
- [x] Command line tool: not on PATH with Install; installed path with Reveal; install failed with its reason
- [x] "Copy diagnostics", subtitle "Versions and recent errors, never keys"
- [x] Settings, Diagnostics and plan fit use different glyphs (gear, stethoscope, gauge); tile colors fixed per row
- [x] Dark, light, states

## 6 Widgets

Page `40:6132`. Frames: Dark `57:456` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=57-456), Light `58:341` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=58-341), States `58:340` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=58-340)
PNGs: `docs/design/figma/round3/widgets-dark.png`, `widgets-light.png`, `widgets-states.png`

- Large, 364 × 382: header "Command Code · 5 hour" and "2:10 PM". Each row puts name, status words and % on one line above its bar (Work "Cap 4:40 PM 62%", Spare "Resets 2:55 PM 88%" and so on). Old is a one line row reading "Key revoked". At the bottom: "$6.83 today, all accounts" and "$41.20 Work this period". Rows are spread to fill the height.
- Medium, accounts: five compact rows with 2 pt bars. Medium, one account: Work with "2:10 PM" at top right, three meters and the forecast words.
- Small widgets:
  - 5 hour: 62%, "Cap 4:40 PM", "resets 6:10 PM".
  - Weekly: 41%, "Resets Sat".
  - Monthly: $42, bar of used credits, "$28 left", "Credits last to Dec 18".
  - Spend today: $6.83.
  - Next cap: "in 2h 30m" and "Cap 4:40 PM · Work · 5 hour 62%", with the note "Text(date, style: .relative)".
  - "No cap ahead": Spare 88%, "Resets 2:55 PM".
- Edit sheets: metric 5 hour (Account and Metric), the Metric menu open, and Next cap chosen (Account hidden, with a note). A note says clicking any widget opens Tally's panel.
- States, for all three sizes: error ("Tally isn't running · Last data 2:04 PM. Open Tally to fix."; small also has "Old · 5 hour · Key revoked · Open Tally to fix"), empty, Checking… and stale (clock plus "42m ago", values secondary, Work stays orange).

Checklist
- [x] Large: "5 hour" in the header; name and % on one line above the bar; "Cap 4:40 PM" / "Resets 2:55 PM" words; Old a compact "Key revoked" row; spend at the bottom; no dead space
- [x] Medium: thin bars on multi account rows; single account variant has a time at top right
- [x] Small metrics drawn: 5 hour, Weekly, Monthly ($28 left), Spend today, Next cap
- [x] Next cap uses all accounts; the Edit sheet hides Account when Next cap is chosen
- [x] "No cap ahead" header when nothing will cap; live relative date noted
- [x] Error, empty and Checking… for all three sizes (plus stale)
- [x] Clicking a widget opens Tally's panel; error copy says "Open Tally to fix"
- [x] Dark, light, states

## Rules across surfaces

- [x] Forecast first: "Next cap" replaces "Busiest" (label and widget), the alert defaults to "Will cap before reset", and the menu bar shows an hourglass when the shown window will cap and a bolt at the cap
- [x] Height budget: panel at most 640 pt (581 main, 640 with three expanded, internal scroll), History windows at most 760 pt (597 and 757)
- [x] One long name rule: end truncation with the full name in a tooltip, one width per row type (collapsed row 245, card header 112, large widget 170, medium widget 150, History name 150, menus 220). The menu bar never shows a name.
- [x] Words, not bare times, in rows, widgets and lists
- [x] One stale style, one disabled style, Checking… at full contrast
- [x] Bars show used; monthly caption "$28 left"
- [x] One glyph per meaning; tile colors fixed per row
- [x] Every surface in dark and light, plus states
- [x] Every frame screenshot checked for clipping before export

## Not done or changed from the brief

- Collapsed rows use a second line for the status words (see surface 1). A single line does not fit at 340 pt.
- The brief gives Work $41.20 for the period but $42 of $70 in monthly credits used. I kept both as given. Credits used may round up or include charges outside turns; confirm which number the engine reports.
- States frames are dark only. The Light frames cover each surface's main frame, and the menu bar States frame includes one light bar.
- In light mode the Saturday reset lines resolve to the dark `Icon/Info` Light alias, and the selected segment in segmented controls has low contrast (the existing `Segment` component). Neither was changed.
- The revoked menu bar state and the empty History state use Old, because every live account has usage today.
- Inter and Nunito stand in for SF Pro and SF Pro Rounded.
