# Bit: a pixel robot productivity buddy for macOS

A tiny pixel-art robot (default name **Bit**) that lives on your screen all day and doubles as your productivity tracker. It holds your to-dos, runs focus sessions, tracks habits and streaks, shows daily and weekly stats, and has a lightly sassy personality.

Native macOS app: Swift, SwiftUI + AppKit, SwiftData. macOS 14 Sonoma or later. Everything works offline; Notion and Claude are optional.

## Features

- **The robot:** floats above other windows on every Space, including over fullscreen apps. Only its pixels are clickable, so clicks on the transparent parts go through to whatever is underneath. Drag it anywhere; it snaps to the floor or a side edge. It remembers its spot per display. It wanders along the floor, sits, looks around, and watches your cursor. Animations: idle, walk, wave, celebrate, focus (headphones), break (stretch and juice box), sassy, worried, sleepy, and dangling while you drag it.
- **Palettes:** Pastel Blue + Cream (default), Mint + Pink, Retro Green, and macOS Adaptive (follows dark mode and your accent color). Switching is instant.
- **Speech bubbles:** drawn in a pixel font rendered in code. Lines come from `lines.json` with three sass levels and no repeats within a day. Unprompted bubbles are rate limited, and the robot goes quiet during quiet hours, meetings and screen sharing.
- **To-dos:** natural-language quick add (`finish PA3 report tmr 5pm !1 #school`), plus a global hotkey (default **⌃⌥Space**). Sorting goes overdue first, then priority, then due time, and you can drag to reorder within a priority. Also: snooze, undo delete, an upcoming-7-days view, and rollover at day reset (default 4 AM) with a "rolled over (n)" badge.
- **Focus:** a Pomodoro timer with a session log. The robot gets a focus look plus a progress badge, and the remaining time shows in the menu bar. Also: notifications and chiptune bleeps (generated in code).
- **Habits:** daily or N times per week, with streaks, a 12-week heatmap and milestone celebrations. Optional reminders, plus evening check-in bubbles (click a bubble to check in).
- **Stats and recaps:** today's numbers, weekly charts (Swift Charts), tasks that keep slipping, and daily and weekly recap cards. Export to JSON or CSV.
- **Calendar (read-only):** shows what's next, gives a heads-up before events, and goes quiet and see-through during meetings.
- **Notion:** two-way task sync with a database you choose, with a property mapping screen. Works offline (changes queue up), and when both sides change, the most recent edit wins and the conflict is logged.
- **Claude (optional):** chat with context and tools (tool actions need your confirmation), a "plan my day" button, a smarter quick add for messy text, and recaps written in the robot's voice.

## Requirements

- macOS 14+
- Xcode 16+ (full Xcode)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

## Build and run

```sh
make run       # Debug build, (re)launch
make install   # Release build copied to /Applications and launched (use this for everyday use)
make test      # unit tests (RobotKit)
make logs      # live logs (categories: app, ui, timer, sync, ai)
make clean
```

`Robot.xcodeproj` is generated from `project.yml` and isn't committed. To use Xcode, run `make project` and open the project; ⌘R runs the app and ⌘U runs the tests.

Without make:

```sh
xcodegen generate
xcodebuild -project Robot.xcodeproj -scheme Robot -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Robot.app
swift test --package-path Packages/RobotKit
```

There's no Dock icon. Look for the robot head in the menu bar. First launch shows a short welcome tour.

**Launch at login:** turn it on during onboarding or under Settings → General. Install with `make install` first so the login item points at `/Applications/Robot.app`, not a build folder.

## Setting up the optional integrations

**Calendar:** Settings → Integrations → Connect Calendar. Pick which calendars count. Google calendars added to macOS Calendar work too. The app never writes to your calendar.

**Notion:**
1. Create an internal integration at <https://www.notion.so/my-integrations> and copy its token.
2. In Notion, open your task database, then go to ••• → Connections and add the integration.
3. Settings → Integrations → Notion: paste the token (it's stored in your Keychain), pick the database, and check the property mapping. Mapping is auto-detected: title; a checkbox or status property for done; a select for priority; a date for due; a multi-select for tags.
4. Choose "sync every task" or "only #notion tasks", then turn on two-way sync.

**Claude:**
1. Get an API key from <https://platform.claude.com>.
2. Settings → Integrations → Claude: paste the key (stored in your Keychain).
3. The model defaults to `claude-sonnet-5-5`, and you can change it. Set a monthly budget warning if you like (spend shown is an estimate).
4. "Edit personality prompt…" opens the system prompt file, `~/Library/Application Support/com.noorelyass.robot/personality.md`.

The app calls the Messages API over raw HTTPS, since there's no official Swift SDK. It sends `anthropic-version: 2026-10-21` and streams responses. On models that support it, it opts into server-side refusal fallbacks (`fallbacks: "default"`).

## Signing

The app is **ad-hoc signed** (`CODE_SIGN_IDENTITY = "-"`), so you don't need an Apple account. Launch at login and notifications can be flaky with ad-hoc signing. For more reliable behavior, sign in with your Apple ID under Xcode → Settings → Accounts. Then set `CODE_SIGN_STYLE: Automatic` and `DEVELOPMENT_TEAM: <your team id>` in `project.yml`.

## Privacy and data

- All data stays on your Mac in `~/Library/Application Support/com.noorelyass.robot/Robot.store` (SwiftData). History is kept indefinitely.
- The Notion token and Anthropic key live in the login Keychain. They're never stored in UserDefaults or files, and never logged.
- Claude only sees a compact summary of today (tasks, habits, focus, events) when you use an AI feature.
- Settings → General → Reset app erases everything locally, including stored keys. Your Notion pages and calendar aren't touched.

## Project layout

```
project.yml                 XcodeGen spec (app target, packages, Info.plist keys)
Sources/
  App/                      entry point, app delegate, settings model, menu bar, logging
  RobotWindow/              floating panels, robot view, animator, wanderer, bubbles,
                            focus badge, RobotBrain (behavior + rate limits) and its extensions
  Sprites/                  palette provider, sprite renderer
  Data/                     SwiftData models, TaskStore, FocusController, HabitStore, StatsService
  Panel/                    the panel UI: Today, Focus, Habits, Stats, Chat, Settings, Onboarding
  Services/                 notifications, calendar, Notion, Claude, Keychain, export, power, sounds
  Resources/personality.md  default Claude system prompt
Packages/RobotKit/          UI-free logic + unit tests
  Sprites/SpriteArt.swift   ← the pixel art (edit me)
  Sprites/SpriteFrames.swift  how parts combine into frames
  Sprites/Palette.swift     color palettes
  Text/BitmapFont.swift     the pixel font
  Resources/lines.json      ← the robot's lines (edit me)
  Tasks/                    quick-add parser, ordering, rollover
  Habits/Streaks.swift      streaks, heatmap, pomodoro plan
  Stats/Stats.swift         stats, recaps, CSV
  Notion/                   JSON, property mapping, conflict resolution
```

### Editing the sprite

Sprites are text grids in `SpriteArt.swift`, one character per pixel:

| char | slot | char | slot |
|---|---|---|---|
| `.` | transparent | `F` | face screen |
| `O` | outline | `E` | eye / mouth |
| `B` | body | `A` | accent (lights, cheeks) |
| `S` | shade | `W` | sparkle |
| `H` | highlight | | |

After editing, run `make test`. The tests check that rows are rectangular, nothing clips off the canvas, eyes stay inside the face screen, and every line in `lines.json` follows the style rules.

## Performance

The robot uses a single animation timer: 8 fps, 12 during reactions, and half that on battery or in Low Power Mode. The timer stops entirely when the robot is hidden, the screen is locked, or the display sleeps. Frames are cached, and a frame is only redrawn when it changes. Measured on an M-series MacBook with a Release build: **about 0.1–0.3% CPU idle, about 30 MB of memory**.

## Known limitations

- macOS doesn't let apps read Focus / Do Not Disturb state. Notifications respect it automatically, but speech bubbles don't know about it. Use quiet hours or the menu bar's "Presenting" toggle.
- Screen-share detection is a best-effort guess (Zoom's sharing helper). For anything else, use "Presenting".
- Notion's `last_edited_time` is rounded to the minute. Within the same minute, the local edit wins a conflict.

## Third-party code

- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) (MIT) for global hotkeys.

The pixel font, sprites and sounds are all generated in code; there are no bundled assets with separate licenses.
