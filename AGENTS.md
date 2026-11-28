# Tally: agent notes

Read README.md first. The plan is `docs/plans/tally-plan.html`.

## Rules

- **Layers don't leak.** Models are pure values. Services talk to the outside world and import no
  UI framework. State is `@Observable @MainActor` and owns policy. UI only reads state and calls
  its methods. The app target wires AppKit. Live services are constructed only in `AppDelegate`.
- **Static status item.** The menu bar label is a template `NSImage` plus text set on the button,
  updated only when `UsageStore.menuBarSummary` changes. No SwiftUI and no animation in the bar.
- **No spinners or repeating animations** anywhere. Show "Checking…" or "Updating…" text.
- **Native look, Vitals' design language** (`TallyUI/Kit.swift`): system appearance (light or dark),
  system materials, SF Symbols, `IconTile`, `insetCard`, `Card`, rounded monospaced readouts, small
  bordered buttons. Never force a color scheme or paint flat backgrounds. No em dashes in UI copy.
- **Never write `~/.commandcode/auth.json`.** Tally must not change the `cmd` CLI's account.
- **Keys** only in the Keychain (`Keychain`, service = bundle id). Never in defaults, logs or UI;
  show `Account.keyHint` instead.
- **No notifications** in v1.
- Tests use `FakeAPI` and `MemoryKeys`; never touch the real Keychain or network in tests.

## Commands

```sh
swift build && swift test
./dev.sh     # Tally Dev, separate bundle id com.syntaxlabtechnology.tally.dev
```
