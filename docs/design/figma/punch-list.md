# Round 3 punch list

Final panel scores (Fable 5.2, Opus 5.5, Sonnet 5.5, GLM 5.3 Flash), bar 9:

| Surface | GLM | Fable | Sonnet | Opus | Avg |
|---|---|---|---|---|---|
| Account card | 9 | 9 | 8.5 | 9 | 8.88 |
| Models and projects | 9 | 8.5 | 8.5 | 8.5 | 8.63 |
| History | 9 | 8.5 | 8.5 | 8.75 | 8.69 |
| Menu bar label | 9 | 8.5 | 8.75 | 9.25 | 8.88 |
| Settings | 9 | 9 | 8.5 | 9 | 8.88 |
| Widgets | 9 | 9 | 8.75 | 9 | 8.94 |

Round 1 averages were 7.25 to 8.25; round 2 7.5 to 8.25.

## Decide before building
- **Credits used vs period spend.** Work shows "$42" monthly used next to "$41.20 this period". They are different engine numbers (grant minus remaining vs `/alpha/usage/summary`); show one per place and label it.
- **Stale rule.** One rule for all surfaces: values go secondary, and a capping forecast keeps its color with the clock glyph and age ("Cap 4:40 PM · 42m ago"). The menu bar label follows the same rule (no blanket 40% dim). Stale and disabled must not share a dim level.
- **Revoked precedence.** The menu bar label shows "Revoked" only when the account it would show is revoked; "Next cap" skips revoked accounts. The revoked account appears in the tooltip.
- **Amber means "will cap" only.** History's 80 to 99% band gets its own neutral-strong tint, so Spare's 88% isn't green in the panel and amber in History.
- **Account picker rule.** With "Next cap", Account is hidden (Settings and widgets alike).

## Shared fixes
- Use the native segmented control (selected state is near invisible in light, weak in dark).
- Fix the reset-line token: Nov 8 and Nov 22 lines draw neutral instead of blue.
- One "Copied" treatment everywhere.
- One glyph per meaning: Engine stops using the power glyph that Quit uses.
- Overlay scroller must not cover chevrons or the Cache hit column.
- Tooltip style: one (filled vs bordered).
- Draw what WidgetKit renders: `Text(date, style: .relative)` shows "2 hours, 30 minutes"; otherwise use a custom formatter.
- Data in the build comes from the engine; the design's sample math (Dec 18 runway, "up 15% in the last hour") is illustrative only.

## Per surface
- **Card:** expanded header drops the plan capsule so long names fit; keep tile color on collapsed rows; History disabled in Empty; offline keeps "Credits last to"; row heights don't jump online vs offline; stale dims "Today $6.83" too; state the row severity scale (amber "Couldn't refresh", red "Key revoked").
- **Models and projects:** decide the cmd logs card placement (always present; collapsed header visible above the fold); add a total row so visible rows plus "3 more" sum to the header; real remedy for permission denied ("Grant access", or open System Settings), not only Reveal; long project name sample; fix white end caps on the light hover row; disable the segment in Empty like First load.
- **History:** hover readout for heat cells and chart bars (day, spend, peak, caps); one cap-hit treatment for Old ("4 ⊘" vs "⚡4"); same gridlines and x labels in every chart; caption that reset lines fall on Saturdays; mark the Nov 21 period boundary in the daily table; stronger "none" swatch in dark and light.
- **Menu bar label:** draw the calm state (nothing capping, no glyph); Next cap fallback sample (highest use, no glyph); Weekly sample shows today's 41%; check glyph legibility at 1x (8 px next to 12 pt); stale vs offline must differ by more than a trailing glyph.
- **Settings:** "For · Any account" becomes a popup or goes; Engine row keeps the fixed title "Engine" with state in the subtitle; install failed offers a fallback (copy the command, or ~/.local/bin); notifications denied dims the alert controls; separate tiles for Alerts and Copy diagnostics; remove the in-frame annotation.
- **Widgets:** state the row order (most urgent first); spend footer adds "2 more" so it sums to $6.83; medium single-account states (error, stale, Checking…); fill the large error/empty/Checking frames; caption case ("Resets"); check the desaturated desktop rendering.
