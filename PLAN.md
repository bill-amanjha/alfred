# Alfred: plan

A native macOS app with a small round bubble that floats above every app and shows how many tasks are still open. Click the bubble to open a panel where you add and close tasks. The app records what was added and closed each day, and anything left open carries over to the next day.

Design: [Figma, node 146-3](https://www.figma.com/design/ZzjNK6yIfucMGCVAtLOetr/Untitled?node-id=146-3). Assets are saved in `Resources/` (avatar, skull icon) because Figma asset links stop working after 7 days.

**Status (28 Nov 2026):** v1 is built: bubble, drag and click, overlay to the Figma, add, close, reopen, edit and delete, 4 am day rollover, carry-over, a History window, menu bar and launch at login. See the README to run it.

---

## 1. What the Figma shows

Only the collapsed bubble is designed:

| Element | Spec |
|---|---|
| Bubble | 76 × 76 pt circle, avatar image fills it, **6 pt white border**, shadow `0 4 4 rgba(0,0,0,0.25)` |
| Badge | Red (`#FF0000`) pill, sits on the top-right edge (top-right corner of the bubble frame at x+50, y+0) |
| Badge text | Inter Regular 12 pt, white, padding 6 pt horizontal × 5 pt vertical, about 26 × 25 pt for two digits |
| Placement | Bottom-left of the screen in the mock, but the user can drag it anywhere |

The open card is designed too (frame "Daily to-do", 146:11): 299 × 480, background `#FAF9F4`, radius 32, opening to the right of the bubble with bottoms aligned and a 7 pt gap. Colours: text `#1F2924`, muted `#636E66`, checkbox border `#BAC2B8`, green `#385C47`, deleted `#C6C6C6`. A deleted row (147:39) is greyed out with a skull in place of the checkbox.

## 2. Scope

**v1 (must have)**
- The bubble floats above every window, on every Space, and over full-screen apps.
- The badge shows the open-task count. It is hidden at 0 and while the card is open, and shows "99+" above 99.
- Drag the bubble anywhere. Its position is remembered across launches and kept on screen when monitors change.
- Click (not drag) the bubble to open or close the panel.
- In the panel: add a task, close it (tick), reopen it, edit its title, delete it.
- Unclosed tasks carry over to the next day automatically, marked "carried over · N days".
- History: added, closed and still-open counts for each day, and a list of what happened on any past day.
- Data stays on the Mac and survives restarts.
- Menu bar icon with Open, Hide bubble, Launch at login and Quit, since the app has no Dock icon.

**Later**
- A global shortcut (for example ⌥Space) for quick add.
- Hiding the bubble from screen sharing.
- Due dates, priority, notes.
- iCloud sync, a widget, export to CSV.

**Out of scope:** accounts, servers, collaboration.

## 3. Technical approach

**Toolchain constraint:** this Mac has only the Command Line Tools, not full Xcode. So:

- **Swift Package Manager** executable target with Swift 6, SwiftUI and AppKit, targeting **macOS 14+**.
- A `scripts/bundle.sh` script turns the build output into `Alfred.app`: it adds `Info.plist` with `LSUIElement = YES` (no Dock icon), the icon and avatar, and an ad-hoc codesign. A `make run` target builds, bundles and launches.
- **No SwiftData:** its `@Model` macro needs Xcode's macro plugins, which the Command Line Tools may not include. Storage is a plain JSON file instead (section 4). That is easier to inspect and back up anyway.
- Tests use **swift-testing** if it is available in the Command Line Tools toolchain (to be checked in step 0). If not, a small test executable.
- If full Xcode is installed later, an Xcode project can be added without changing the code.

### Windows: two `NSPanel`s

| | Bubble panel | Overlay panel |
|---|---|---|
| Style | borderless, `.nonactivatingPanel`, clear background, no shadow (SwiftUI draws it) | borderless, rounded material background |
| Level | `.floating` (switch to `.statusBar` if some apps cover it) | same level as the bubble, shown just above it |
| Spaces | `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]` | same |
| Focus | never takes focus, so clicking it doesn't pull focus from your current app | `canBecomeKey = true` so the text field can be typed into |
| Hides when | never | Esc, clicking outside (`resignKey`), clicking the bubble again |

Non-activating panels are the key point. The bubble stays on top without Alfred ever becoming the active app. Your editor or browser keeps focus until you open the overlay to type.

### Telling a click from a drag

A custom `NSView` under the SwiftUI bubble handles `mouseDown`, `mouseDragged` and `mouseUp`:
- If the pointer moves more than **4 pt**, it is a drag: move the panel's frame live and save the origin on `mouseUp`.
- Otherwise it is a click: toggle the overlay.
- `isMovableByWindowBackground` is not used, because it swallows clicks.
- After a drag, the bubble is pulled back inside the screen's `visibleFrame`, optionally snapping to the nearest edge.
- The origin is saved in `UserDefaults`, along with the screen it was on. On `NSApplication.didChangeScreenParametersNotification` (monitor unplugged or resolution changed), the bubble is moved back on screen.

### Placing the overlay
The overlay opens on whichever side of the bubble has room: above if the bubble is in the bottom half of the screen, below otherwise, and left-aligned or right-aligned the same way. It is about 360 × 480 pt and clamped to `visibleFrame`.

## 4. Data model and carry-over

**The main decision: carry-over is calculated, not copied.** A task is a single record with `createdAt` and `closedAt`. Nothing needs to run at midnight, no copies are made, and history can't drift out of step.

```swift
struct TaskItem: Codable, Identifiable {
    let id: UUID
    var title: String
    let createdAt: Date
    var closedAt: Date?      // nil = open
    var updatedAt: Date
}
```

Everything else follows from those dates, using `Calendar.current` (the Mac's time zone, IST). **A day runs from 4 am to 4 am**, so work done at 1 am counts towards the previous day:

| Question | Rule |
|---|---|
| Open now (badge) | `closedAt == nil` |
| Added on day D | `createdAt` falls in D |
| Closed on day D | `closedAt` falls in D |
| Open at end of day D | `createdAt < end(D)` and (`closedAt == nil` or `closedAt ≥ end(D)`) |
| Carried into today | open and `createdAt < start(today)`; age = days between `createdAt` and today |

**Reopening** sets `closedAt = nil`. That day's history then no longer counts it as closed, which matches what actually happened.

**Deleting** sets `deletedAt`. The task stops counting as open, shows greyed out with a skull for the rest of that day, can be restored, and stays in history as "deleted".

**Storage:** `~/Library/Application Support/Alfred/tasks.json` holds `{ "version": 1, "tasks": [...] }`. Every change is written atomically (`Data.write(options: .atomic)`) after a 300 ms debounce, plus a forced write when the app quits. Even 10,000 tasks would be a few MB, small enough to load in full. A daily backup `tasks.YYYY-MM-DD.json` is kept, with the last 14 retained.

**Day change:** the app listens for `NSCalendarDayChanged` and `NSWorkspace.didWakeNotification` and recomputes "today", so the panel's date header and carried-over labels update when you open the lid the next morning.

## 5. Proposed overlay layout (needs a Figma pass)

```
┌──────────────────────────────────────┐
│  Sat, 28 Nov            14 open      │
│  +3 added · 5 closed today           │
├──────────────────────────────────────┤
│  [ + Add a task…                 ⏎ ] │
├──────────────────────────────────────┤
│  CARRIED OVER (6)                    │
│  ○ Review vendor deck     · 3 days   │
│  ○ Call CA about GST      · 1 day    │
│  TODAY (8)                           │
│  ○ Draft Q1 roadmap                  │
│  ○ …                                 │
│  ▸ Closed today (5)                  │
├──────────────────────────────────────┤
│  [ Today ]  [ History ]          ⚙   │
└──────────────────────────────────────┘
```

- **Today tab:** quick-add field focused on open. ⏎ adds a task and keeps focus so you can add several in a row. Click the circle to close a task, double-click to edit it, right-click for Delete or Reopen.
- **History tab:** a 14-day bar strip (added and closed per day) and a scrollable list of days, each showing `added · closed · open at end`. Click a day to see its tasks.
- Keyboard: ↑/↓ to move, Space to close, ⌫ to delete with undo, Esc to dismiss.

## 6. Code layout

```
alfred/
├─ Package.swift
├─ Sources/Alfred/
│  ├─ App/        AlfredApp.swift (NSApplicationDelegate), MenuBarController.swift
│  ├─ Windows/    BubblePanel.swift, OverlayPanel.swift, DragClickView.swift, PanelPositioner.swift
│  ├─ Views/      BubbleView.swift, BadgeView.swift, OverlayView.swift, TodayView.swift, HistoryView.swift
│  ├─ Model/      TaskItem.swift, TaskStore.swift (@Observable), DayStats.swift
│  ├─ Persistence/ JSONFileStore.swift, Backup.swift
│  └─ Resources/  avatar.png, AppIcon.icns
├─ Tests/AlfredTests/  DayStatsTests.swift, TaskStoreTests.swift, PositionerTests.swift
├─ scripts/bundle.sh
├─ Makefile
└─ Resources/            avatar.png, skull.svg, Info.plist
```

`TaskStore` is the only thing that changes data. The views read from it, and `DayStats` is a set of pure functions over `[TaskItem]` with an injected `Calendar` and `now`, so carry-over and history can be tested without waiting for midnight.

## 7. Build order

| Step | Deliverable | Done when |
|---|---|---|
| 0 | Package skeleton, `bundle.sh`, `make run`, test runner check | An empty `Alfred.app` launches with no Dock icon and a menu bar item with Quit |
| 1 | Bubble panel: avatar, border, shadow, badge with a dummy count | It floats over a full-screen Safari and appears on every Space |
| 2 | Drag vs click, saved position, clamping on screen change | Dragging moves it, clicking logs "toggle", it survives a relaunch and unplugging a monitor |
| 3 | Model, `DayStats`, JSON store, unit tests | Tests cover carry-over across days, reopening, DST-free IST day edges, and the empty state |
| 4 | Overlay: Today tab, add/close/reopen/edit/delete, live badge | You can add 3 tasks, close 1, and the badge reads 2 |
| 5 | Day change: `NSCalendarDayChanged` and wake handling, carried-over labels | Moving the clock forward a day shows the tasks under "Carried over · 1 day" |
| 6 | History tab | The past 14 days show correct counts against the test fixtures |
| 7 | Polish: launch at login (`SMAppService`), Esc/outside-click, keyboard, edge snap, backups | You can use it all day without friction |

A rough guide: steps 0 to 4 make a usable app, and steps 5 to 7 make it complete.

## 8. Risks and things to check

- **Launch at login with ad-hoc signing:** `SMAppService.mainApp` should work for an app in `/Applications`, but this is unconfirmed without a developer ID. The fallback is a LaunchAgent plist.
- **Some full-screen apps or games** may draw above `.floating`. If so, raise the level to `.statusBar`.
- **Without Xcode:** no SwiftUI previews, and no Instruments for debugging. Fine for an app this size.
- **The avatar art** appears to be a well-known cartoon character. That's fine for personal use, but replace it before sharing or distributing the app.

## 9. Decisions (answered 28 Nov 2026)

1. A day ends at **4 am**.
2. Deleted tasks are **kept and greyed out with a skull**, as in the Figma.
3. With nothing open, **the badge is hidden**.
4. Build from the Figma as it stands. The History window is not in the Figma yet and uses standard macOS styling.
5. The bubble is **not** hidden from screen sharing.
