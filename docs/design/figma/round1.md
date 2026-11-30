# Tally v2 features, design round 1

Figma file: https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features (file key `amMFzAZlAP3fjrzwUkJm5E`)

Each version below is one frame in Figma. The PNG is a 1x export of that frame, and the description says what is on it for anyone who can't see the image. Every frame opens with its own title and two lines of notes. The Compare page (`2:10`) puts all 18 frames side by side, with a one-line tradeoff above each.

Shared across versions: dark mode, `#000` canvas, and Vitals card style (icon tiles, inset cards, small bordered buttons, rounded readouts). Status color goes green under 80% used, orange to 95% and red after. Inter and Nunito stand in for SF Pro and SF Pro Rounded, which don't render in this Figma session. Sample data: Work (GOAT) and Spare (Pro). The clock in the menu bar and the widgets reads 4:12 PM, so Spare's 5 hour reset is 6:55 PM, not an earlier time that would already have passed.

Pages: Brief `0:1`, Foundations `2:2`, Components `2:3`, 1 Account card `2:4`, 2 Models and projects `2:5`, 3 History and export `2:6`, 4 Menu bar label `2:7`, 5 Settings `2:8`, 6 Widgets `2:9`, Compare `2:10`.

## 1 Account card (popover, 340 pt)

### 1A Stacked windows
Node `5:179` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=5-179) · `docs/design/figma/round1/card-A.png`
- The panel opens with a header (Command Code, green "Updated 1m ago" pill, $6.01 "spent today · all accounts") and ends with Settings, refresh and quit.
- Work card: terminal tile, Work, GOAT tag, Studio link. Three stacked rows, each with a label, a full-width bar and a value: 5 hour 62%, Weekly 41%, Monthly $28 left.
- Under each bar is a forecast line with a reset time on the right. An orange hourglass reads "Runs out 4:40 PM" (resets 6:10 PM), a green check reads "On pace for 74%" (resets Sat), and an orange hourglass reads "Credits last to Dec 18" (renews Dec 21).
- Plan fit: an orange Tight tag with "Hit the 5 hour cap 4 times this week". The footer shows "$4.89 today / $41.20 this period" and a "Copy key for cmd" button, which reads "Copied" for 2 s after a click.
- Spare card, same layout: 5 hour 88% in orange ("Lasts until reset", resets 6:55 PM), Weekly 70% ("On pace for 92%"), Monthly $12 left ("Lasts past renewal", renews Dec 9), Fits tag "Fits this plan", $1.12 today / $12.37 this period.
- On the side, all three plan fit states: Tight "Hit the 5 hour cap 4 times this week", Roomy (blue) "Weekly never passed 40%, Pro would likely cover it", Fits "Fits this plan".

### 1B Meter grid, forecast strip
Node `5:346` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=5-346) · `docs/design/figma/round1/card-B.png`
- Keeps today's three-column meter grid. Each meter's caption is now its forecast: 5 hour 62% "cap 4:40 PM" (orange), Weekly 41% "resets Sat", Month $28 "lasts to Dec 18" (orange).
- The plan fit tag sits in the card header next to GOAT (Tight for Work, Fits for Spare), and its sentence is a quiet line under the strip.
- An inset strip states the most urgent forecast in words: "5 hour cap at 4:40 PM, 90 min before it resets" (orange). On Spare it reads "Every window lasts until it resets".
- The footer shows "$4.89 today $41.20 this period".
- Copy key for cmd is not on the card. It's the first, highlighted item in a right-click menu (Copy key for cmd ⌘C, Open in Command Code Studio, Check now ⌘R, Show in menu bar, Rename…), shown open on the side with the three tag states.

### 1C Forecast first
Node `5:506` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=5-506) · `docs/design/figma/round1/card-C.png`
- Each card leads with a 40 pt ring for the 5 hour window and one big forecast. Work: "Cap at 4:40 PM" in orange, with "5 hour at 62%, resets 6:10 PM" under it. Spare: "Lasts until reset" in green, with "5 hour at 88%, resets 6:55 PM".
- Weekly and Monthly shrink to one line each: label, short bar, value, and when (Weekly 41% resets Sat; Monthly $28 left "to Dec 18" in orange).
- Plan fit is an inset banner with a gauge icon, the state word in its color (Tight / Fits) and the sentence.
- Copy key for cmd is an icon button (copy glyph) in the card header. The side shows its idle state and its "Copied. Paste it into cmd login" state with a check, plus the three banner states.
- Spend line at the bottom of each card: "$4.89 today $41.20 this period".

## 2 Models and projects (machine-wide, cmd CLI logs)

### 2A Tabs
Node `7:137` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=7-137) · `docs/design/figma/round1/usage-A.png`
- A card titled "Usage", subtitled "This Mac · cmd CLI", with a Models / Projects tab control in the header and Today / 7 days / 30 days (7 days selected) on the row under it.
- Models tab: each row has the name and spend, a purple bar scaled to the top row, then one quiet line with turns, cache and $ per turn. glm-5.3-flash $3.10 "212 turns · 48% cached · $0.015 a turn"; deepseek-v4-flash $1.42 "96 turns · 31% cached · $0.015 a turn"; ling-3.1-flash $0.20 "40 turns · 12% cached · $0.005 a turn".
- Footer: "348 turns · 39% cached" and "$4.72 · $0.014 a turn".
- Side shows the Projects tab, with teal bars: envpilot $2.30 (152 turns, 44%, $0.015), tally $1.65 (131, 38%, $0.013), lumo $0.77 (65, 29%, $0.012).
- A placeholder line above the card marks where the Work and Spare cards sit.

### 2B Dense table
Node `7:261` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=7-261) · `docs/design/figma/round1/usage-B.png`
- A card titled "Models and projects" with a "7 days" popup. Subline: "This Mac · cmd CLI · default model glm-5.3-flash".
- The Model table has columns Spend, Turns, Cache and Per turn: glm-5.3-flash $3.10 212 48% $0.015; deepseek-v4-flash $1.42 96 31% $0.015; ling-3.1-flash $0.20 40 12% $0.005; Total $4.72 348 39% $0.014.
- The Project table has the same columns: envpilot $2.30 152 44% $0.015; tally $1.65 131 38% $0.013; lumo $0.77 65 29% $0.012; Total row.
- No bars. Numbers are right-aligned in rounded figures, with hairline dividers between rows.
- Side: the span popup open (Today, 7 days checked, 30 days) and a hover tooltip: "glm-5.3-flash: 212 turns, 48% of input from cache, $0.015 a turn, 66% of spend".

### 2C KPIs and share bar
Node `7:370` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=7-370) · `docs/design/figma/round1/usage-C.png`
- A card titled "This Mac" with Today / 7 days / 30 days in the header.
- Four rounded readouts lead: $4.72 spend, 348 turns, 39% cached, $0.014 a turn.
- Models list: name, a small purple ring showing cache hit, cache %, $ per turn and spend (glm-5.3-flash 48% $0.015 $3.10; deepseek-v4-flash 31% $0.015 $1.42; ling-3.1-flash 12% $0.005 $0.20).
- Projects as one stacked share bar (purple envpilot 49%, teal tally 35%, blue lumo 16%), then a legend with dot, folder icon, name, share and spend.
- Side: a hover tooltip "envpilot: 152 turns, 44% cached, $0.015 a turn" and a note that each ring is the cache hit rate and a project is the folder cmd ran in.

## 3 History, plan fit and export

### 3A History window
Node `9:163` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=9-163) · `docs/design/figma/round1/history-A.png`
- A separate 600 pt "Usage history" window, opened from the panel and from Settings. Toolbar: Work account popup, 7 days / 30 days / 90 days (7 selected), "Nov 24 to Nov 30".
- Four readouts: $41.20 spent, then three in red: 4 "5 hour cap hits", 100% peak 5 hour, 97% peak weekly.
- Daily spend bar chart for Tue 24 to Mon 30 ($3.80, $6.20, $8.90, $7.45, $5.10, $4.86, $4.89; today in blue), with red lightning markers on cap days (Wed 1, Thu 2, Fri 1).
- Day table, newest first, with columns Day, Spend, Peak 5 hour, Peak weekly and Cap hits, each value tinted by status. A "7 days" total row reads $41.20, 100%, 97%, 4. Weekly peaks drop on Sat 28 because the weekly window reset.
- Plan fit box: Tight tag, "Hit the 5 hour cap 4 times this week", and "Caps on Wed, Thu (twice) and Fri. Spare had room each time."
- Export row with three buttons: Daily CSV, cmd turns CSV, Copy summary.

### 3B Drill in from the panel
Node `9:290` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=9-290) · `docs/design/figma/round1/history-B.png`
- History opens inside the 340 pt panel, with a back chevron, the title "History" and 7 / 30 / 90 days. No new window.
- A Work / Spare switch with the summary "$41.20 · 4 caps".
- One row per day: date, a blue spend bar, $ spend, peak 5 hour % (tinted), and a red lightning count for cap hits (Fri 27 1, Thu 26 2, Wed 25 1).
- A plan fit card (Tight, "Hit the 5 hour cap 4 times this week") plus "Peak weekly 97% on Fri 27" in red.
- Footer: an Export button and "Weekly resets Sat". The export menu is shown open on the side: Daily CSV…, cmd turns CSV…, Copy plain summary ⌘⇧C. The Spare state reads "$12.37 · 0 caps. Peak 5 hour 91% on Fri 27, peak weekly 70% today."

### 3C Both accounts, 30 day heatmap
Node `9:461` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=9-461) · `docs/design/figma/round1/history-C.png`
- A 640 pt "Usage history" window, 30 days selected, "Nov 1 to Nov 30".
- Work (GOAT) shows "$163.40 · 11 caps · peak weekly 97%" and a strip of 30 day squares tinted by peak 5 hour, with several red cap streaks. Tight tag, "Hit the 5 hour cap 4 times this week".
- Spare (Pro) shows "$52.10 · 0 caps · peak weekly 74%" and a mostly green and gray strip. Fits tag, "Fits this plan".
- Legend: "Peak 5 hour per day", with squares for none, under 50%, to 80%, to 95%, cap hit.
- Export as three rows, each with an icon tile and a description. Daily CSV "One row per account per day: date, spend, peak 5 hour, peak weekly, cap hits" [Save…]. cmd turns CSV "Every cmd turn on this Mac: time, model, project, tokens, cache hit, cost" [Save…]. Plain summary "Paste into a message or a note" [Copy], with the exact text previewed: "Work (GOAT), Nov 1 to Nov 30: $163.40, 11 cap hits, peak weekly 97%. Spare (Pro): $52.10, no cap hits, peak weekly 74%."

## 4 Menu bar label style picker

The label is monochrome (a template image), so the ring is white on gray. The four styles: Focused 5 hour = ring + "62%", Ring only = ring, Busiest account = ring + "Spare 88%", Weekly = ring + "W 41%".

### 4A Radio list with live chips
Node `10:86` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=10-86) · `docs/design/figma/round1/label-A.png`
- A "Menu bar" card in Settings, labeled "Shown now". Its first row is a real menu bar strip (Ghostty Shell Edit View, then ring 62%, Control Center glyph, "Mon 30 Nov 4:12 PM").
- Four radio rows. Each has a name, a one-line description and a chip that renders that exact label. Focused 5 hour "Work's 5 hour use, ring and percent" (selected, highlighted row), Ring only "Work's 5 hour ring, no text", Busiest account "The account closest to its 5 hour cap", Weekly "Work's weekly use".
- Under a divider: "Account", "Used by Focused 5 hour, Ring only and Weekly", and a Work popup.
- Interaction: picking a row updates the menu bar strip at the top and the real menu bar right away.

### 4B Picture grid
Node `10:161` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=10-161) · `docs/design/figma/round1/label-B.png`
- A "Menu bar label" card holding a 2 by 2 grid of tiles. Each tile is a slice of menu bar with the label next to "4:12 PM", and a radio with the style name under it.
- The selected tile (Focused 5 hour) has a 2 px blue border and a filled radio. The others are Ring only, Busiest account (Spare 88%) and Weekly (W 41%).
- Below: an Account row with a Work popup.
- A hint with an info icon: "Busiest account switches by itself when another account gets closer to its cap."

### 4C Picker in the panel
Node `10:283` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=10-283) · `docs/design/figma/round1/label-C.png`
- A full-width menu bar with the Tally item highlighted, since the panel is open, and the panel hanging below it.
- The top of the panel ("Command Code", "$6.01 today") holds a "Menu bar shows" card with a segmented control: 5 hour (selected), Ring, Busiest, Weekly. The account cards are a placeholder, then Settings, refresh and quit.
- Below, "What each choice puts in the menu bar": four full menu bars at real height, labeled 5 hour, Ring, Busiest and Weekly, showing ring 62%, ring, Spare 88% and W 41%.
- Interaction: the choice changes the label you can see right above, without opening Settings.

## 5 Settings additions (560 pt Settings window)

Every version keeps the existing header (app icon, "Settings", "2 accounts"), with a placeholder line where the Accounts, General and Updates cards sit. Each version gives a different answer on the global shortcut.

### 5A Shortcut presets
Node `11:119` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=11-119) · `docs/design/figma/round1/settings-A.png`
- Global shortcut card: "Open Tally", "Opens the panel from any app", with a popup set to ⌥⌘T. The open menu on the side lists Off, then ⌥⌘T (selected), ⌃⌥T and ⌘⇧U: three presets that are free on a stock Mac, with no recorder.
- Alerts card: "5 hour use", "Once per window, when an account passes this", with a segmented control Off / 50% / 75% / 80% / 90% / 95% (80% selected). "Key revoked", "When Command Code stops accepting a key", toggle on.
- Diagnostics card: a green dot, "Engine running", "pid 48211 · up 3h 12m · last check 1m ago", and a Healthy tag.
- Buttons: Reveal Logs, Copy Diagnostics, and Install Command Line Tool on the right.

### 5B Shortcut recorder
Node `11:274` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=11-274) · `docs/design/figma/round1/settings-B.png`
- Global shortcut card: "Open Tally", "Click the field, then press the keys". The recorder field shows keycaps ⌃ ⌥ Space and a clear glyph.
- Side states: recording ("Type a shortcut…" with a blue ring) and a conflict warning in orange, "⌘Space is taken by Spotlight. Try another."
- Alerts card: "5 hour alert", "Notify when an account passes", with a popup set to "80% used". The open menu shows Off, 50%, 75%, 80% (selected), 90% and 95% used. A checked checkbox: "Alert when a key is revoked".
- Diagnostics card: four rows with icon tiles. "Engine running" (pid 48211 · up 3h 12m · last check 1m ago). "Logs", JSON lines, last 7 days, 2.4 MB [Reveal Logs]. "Diagnostics", versions, engine state and recent errors, never keys [Copy Diagnostics]. "Command line tool", tally is not on your PATH yet [Install Command Line Tool].

### 5C No shortcut
Node `11:390` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=11-390) · `docs/design/figma/round1/settings-C.png`
- No global shortcut setting. An "Opening Tally" card says "No global shortcut. The panel is one click away, and scripts can open it too." and lists the ways in: Menu bar "Click the ring", Terminal `tally open` (code chip), Spotlight "Type Tally, press Return".
- Alerts card: "5 hour alert" as a six-stop slider (Off, 50%, 75%, 80%, 90%, 95%). The track is filled blue up to the white knob on 80%. Under it: "Alerts once per window when any account passes 80%." Then "Key revoked" with the toggle on.
- Diagnostics card: four stat tiles (Running in green "engine", 3h 12m "uptime", 1m ago "last check", 2.4 MB "logs"), then Reveal Logs and Copy Diagnostics, then a row "Command line tool", "Not installed", [Install Command Line Tool].

## 6 Widgets (small 170 × 170, medium 364 × 170, large 364 × 382)

Each version has a full set, then a row with the stale small and medium widgets (data older than 30 minutes, "Open Tally") and the widget's edit panel (Account, Metric, Done).

### 6A Rings
Node `13:168` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=13-168) · `docs/design/figma/round1/widgets-A.png`
- Small: "Work" and "5 hour" over a 72 pt green ring with 62% inside, and "Cap at 4:40 PM" in orange.
- Medium: Work, GOAT, "$4.89 today", and three 56 pt rings: 5 hour 62% "cap 4:40 PM", Weekly 41% "resets Sat", Monthly $28 "to Dec 18".
- Large: "Command Code", 4:12 PM. Work: ring 62%, "Cap at 4:40 PM", "Weekly 41% · $28 left, to Dec 18". Spare: orange ring 88%, "Lasts until reset", "Weekly 70% · $12 left". Then a Most room tag with "Work, 38% of 5 hour left", and at the bottom $6.01 "today, both accounts" and $53.57 "this period".
- Stale: rings turn gray. The small widget shows "42m ago" in the header and an Open Tally button. The medium drops its forecasts and puts Open Tally where "$4.89 today" was.
- Config: Account Work, Metric 5 hour, Done.

### 6B Numbers and bars
Node `13:337` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=13-337) · `docs/design/figma/round1/widgets-B.png`
- Small: "Work · 5 hour", a big green 62%, a 6 pt bar, then "Cap at 4:40 PM" (orange) and "resets 6:10 PM".
- Medium: two halves split by a hairline. Work GOAT 62% green, bar, "Cap at 4:40 PM", "5 hour, resets 6:10 PM". Spare Pro 88% orange, bar, "Lasts until reset", "5 hour, resets 6:55 PM".
- Large: Work GOAT, 4:12 PM. A 62% hero with "5 hour / Cap at 4:40 PM", then three meter rows (5 hour 62%, Weekly 41%, Monthly $28), "This week $41.20" as seven daily bars (today in blue), and the top models: glm-5.3-flash $3.10, deepseek-v4-flash $1.42, ling-3.1-flash $0.20.
- Stale: numbers turn gray, bars empty, "From 42m ago" and an Open Tally button.
- Config with the Metric menu open: 5 hour (selected), Weekly, Monthly, Spend today.

### 6C Forecast and time
Node `13:484` · [open](https://www.figma.com/design/amMFzAZlAP3fjrzwUkJm5E/Tally-v2-Features?node-id=13-484) · `docs/design/figma/round1/widgets-C.png`
- Small: "Work · 5 hour cap", a big orange 4:40 PM, "in 28 min", and a thin bar labeled "62% now" and "resets 6:10".
- Medium: "Next for Work" with "5 hour 62%", then three timed events with colored dots: 4:40 PM "Work hits the 5 hour cap", 6:10 PM "Work 5 hour resets", Sat "Weekly resets, both accounts".
- Large: "Coming up" with a projection chart. A solid green line shows use so far, a dashed orange line projects it up to the cap line, and a vertical now marker sits at 4:12 (axis labels 12 PM, now 4:12, cap 4:40). Below it, a five-event agenda: 4:40 PM cap, 6:10 PM reset, Sat weekly reset, Dec 18 "Work credits run out", Dec 21 "GOAT renews, $70". Footer: "Spare lasts until its 6:55 PM reset".
- Stale: times turn gray. The small widget reads "May be off" and "Last update 42m ago" with Open Tally. The medium has gray dots, Open Tally in its header, and "Times from 42m ago".
- Config: Account Work, plus Show checkboxes for 5 hour, Weekly and Credits (on) and Renewal (off).
