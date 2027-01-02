# HalfSpent

A macOS menu bar app and desktop widget that shows the current usage limits of several Claude, Codex, and Antigravity accounts side by side. It only reads usage. It never switches the account the user's own `claude`, `codex`, or `agy` is logged into.

## Frame

**Model.** "keep track of latest usage for all my claude and codex accounts", a widget on the MacBook, "it needs to show 3 claude and 2 codex account usage". "I don't want one to switch account on its own, that I will do."

**Lands in.** Nothing yet. The data comes from each CLI's own login: Claude Code 2.1.306, codex-cli 0.160.0, and agy 1.6.7.

**New structure.**
- `HalfSpent.app`, a menu bar app, because a WidgetKit widget needs a host app, and only an unsandboxed app can run the CLIs.
- `HalfSpentWidget`, a widget extension, because the user asked for a widget. It is sandboxed and only renders what the app saved.
- One login folder per account, because each account needs its own credentials and must not touch the login the user switches by hand.

## How usage is read (verified 2026-10-21; Claude rows 2026-12-14; Antigravity 2026-12-31)

Each account owns one folder, `~/.halfspent/<provider>-<n>/`, for example `~/.halfspent/claude-2/`. A new account takes the smallest n from 1 up whose folder is neither another account's nor already on disk, so 3 Claude and 2 Codex accounts live in `claude-1`, `claude-2`, `claude-3`, `codex-1`, and `codex-2`. A removed account's number is reused. A folder left on disk is skipped, never shared, since it may hold another login. The folder never changes after creation, because Claude Code keys its login to the folder's path. An account whose folder is not exactly `<provider>-<n>`, with n a whole number from 1 and no leading zero, cannot be built or decoded. A hand-edited `accounts.json` with a folder such as `claude-1/../../.claude`, `""`, `codex-1` on a Claude account, `claude-0`, or `claude-01` fails to load with a message that names the folder, so Remove can never log out of or delete a folder outside `~/.halfspent`. The CLI owns the credentials inside the folder and refreshes its own tokens. The app never reads a token, a keychain item, or `auth.json`.

**Claude.** Run with `CLAUDE_CONFIG_DIR=<home>` and the cwd set to the home:
- `claude auth status --json` returns `{loggedIn, email, ...}`. `loggedIn: false` means not signed in.
- `claude -p /usage --output-format stream-json --verbose --no-session-persistence` prints one JSON message per line, each ended by `\n`. The command's own message carries `usage_report`, typed as `SDKUsageReport` in the [Agent SDK TypeScript reference](https://code.claude.com/docs/en/agent-sdk/typescript), which calls the type experimental. Its `rate_limits.limits` has one row per limit: `{"kind": "weekly_all", "group": "weekly", "percent": 55, "resets_at": "2026-12-17T13:00:00.326726+00:00", "scope": null, "severity": "normal", "is_active": true}`, and a per-model row has `"scope": {"model": {"display_name": "Fable"}, "surface": null}`. The reference says to "Classify a row on this [`kind`], never on a label". It makes no model call (0 tokens, $0). Claude Code attaches the report only for a claude.ai login with a known plan or the `user:profile` scope, not on usage-based billing; signed out, the message has no `usage_report` and the closing `result` is only a cost summary. See `Fixtures/claude-usage-*.jsonl` (verified 2026-12-14 with Claude Code 2.1.346). Plugin hooks add `hook_started` and `hook_response` lines before `init`, and their output may hold U+2028 or U+0085 unescaped, so the stream is split only at `\n`.
- The text `/usage` prints for people (`Current week (all models): 13% used · day 4 of 7 · resets Dec 18 at 2am (America/New_York)`) is never read. Its wording changed in 2.1.312 and again by 2.1.346, and each change failed every Claude account. The reference advises falling back to that text when the report is missing; HalfSpent does not, because a text fallback brings back the failure the report removes, and every HalfSpent account is a claude.ai login that gets the report. A missing report fails the read.
- Claude Code keys its macOS keychain entry to the config dir. Even `CLAUDE_CONFIG_DIR=~/.claude` is a separate login from plain `claude`, so an app home can never touch the user's own login.

**Codex.** Run `codex -s read-only -a never app-server` with `CODEX_HOME=<home>`. It speaks JSON-RPC, one JSON object per line, over stdin and stdout. Write these four lines, then read lines until responses with ids 2 and 3 arrive. Responses come out of order, interleaved with notifications that have no `id`. The server also sends requests of its own, which carry a `method` and may reuse ids 2 and 3, so a line with a `method` is never a reply. Then terminate the process.
```
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"halfspent","version":"1"}}}
{"jsonrpc":"2.0","method":"initialized"}
{"jsonrpc":"2.0","id":2,"method":"account/read","params":{}}
{"jsonrpc":"2.0","id":3,"method":"account/rateLimits/read","params":null}
```
- id 2: `result.account` is `{type, email, ...}`, or `null` when signed out.
- id 3: `result.rateLimitsByLimitId` maps a limit id to `{limitName, primary, secondary}`. Each window is `{usedPercent, windowDurationMins, resetsAt (unix s)}` or null. Signed out, id 3 is an `error`. See `Fixtures/codex-app-server-*.jsonl`.
- Do not assume which window is "5 hour". A Pro account today reports only a 10080-minute primary window. Each window takes its length from `windowDurationMins` and its model from `limitName`.

**Antigravity.** Run `agy` with `HOME=<home>`:
- `agy login --status` exits 0 when signed in and prints `Signed in as someone@example.com (Google OAuth).` It exits 1 when signed out. `agy login --help` documents both statuses. The line is text for people, but agy has no structured form of it, so any other wording fails the read.
- `agy usage --json` prints one JSON object. `command.data.groups` has one entry per group of models, each with a `name` ("Gemini Models", "Claude and GPT models") and its `buckets`: `{"id": "gemini-weekly", "window": "weekly", "remaining_fraction": 0.8961778, "reset_time": "2027-01-04T16:46:19Z"}`. A bucket nobody has used has a fraction of 1 and no `reset_time`. It makes no model call (0 tokens). Signed out, it exits 1 with only an error text, so the login status is read first. See `Fixtures/antigravity-usage-signed-in.json`.
- agy has no variable for its config folder ([issue 155](https://github.com/google-antigravity/antigravity-cli/issues/155) asks for one and is open), so the account's folder is its whole `HOME`. Google does not document running agy with a second `HOME`. In that `HOME` macOS has no default keychain, so agy cannot read or overwrite the user's own login, which is a keychain item. agy keeps about 1 MB of its own files in `<home>/.gemini`.
- In that `HOME` agy still saves its login to a keychain, at the sign-in and at each renewal, about once an hour. macOS answers such a save with a "Keychain Not Found" dialog that offers to reset the user's keychain. agy gives up after 5 seconds and writes a file instead, but the dialog stays open. Measured from 2026-12-31 to 2027-01-01: 28 saves that timed out in agy's log, and one dialog left open for a day.
- agy reaches the keychain only through `/usr/bin/security`. So every agy run, the sign-in from `login.command` included, starts through `/usr/bin/sandbox-exec` with a profile that denies starting that tool (`ProviderCLI.sandboxProfile`): `(version 1)(allow default)(deny process-exec (literal "/usr/bin/security"))`. agy then finds no keyring and keeps its login in `<home>/.gemini/antigravity-cli/antigravity-oauth-token-unified`, a file only the user can read. Its changelog names this file storage as what it uses "when the OS keyring is unavailable". The profile also covers agy's other keychain users, its plugin secrets and its remote control. HalfSpent never reads the login file.
- Verified 2027-01-01 in a signed-in account folder, through a renewal: agy tried the keychain three times, each try failed at once with "operation not permitted", the read returned the limits, and no `security` process started. A login saved before the sandbox still reads as signed in. The same day, Remove deleted that account's folder, and a sign-in from `login.command` under the sandbox in a new folder persisted: the next read returned the limits, with the keychain tries refused and no dialog.
- Apple marks `sandbox-exec` as deprecated. Without it an agy run fails to start and says so, and no dialog opens. `make test-live` fails if agy stops logging that the tool was refused, which would mean agy has another way to the keychain.
- Tried first and dropped: agy's variable `AGY_CLI_FORCE_FILE_TOKEN_STORAGE`. Google does not document it, it covers only the login, a later agy could drop it without a sign, and agy with it set does not read a login saved without it.
- Every run starts a background self-update unless `AGY_CLI_DISABLE_AUTO_UPDATE=true` is set. HalfSpent sets it on each run it starts, because a read must not start an updater.

**Finding the CLIs.** A menu bar app launched from Finder lacks the user's shell PATH. `codex` is an nvm-installed node script and needs `node` on PATH too. On the first refresh, run the user's login shell (`$SHELL -lic`) and print `$PATH` between sentinels. If the shell fails, each account shows that error and the next refresh runs the shell again, so fixing the shell setup needs no restart. Once it succeeds the PATH is kept until the app quits. If a CLI is not on that PATH, each affected account shows that error. There is no hardcoded path list.

**Child environment.** Each CLI gets the login-shell PATH, its home variable (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`, or for `agy` `HOME` itself), the fixed variables in its `ProviderCLI.environment` (only `agy` has one), and only these variables from the app's environment when they are set: `HOME`, `USER`, `LOGNAME`, `TMPDIR`, `LANG`, `LC_ALL`, `LC_CTYPE`, `SHELL`, and `__CF_USER_TEXT_ENCODING`. For `agy` the account's folder replaces the inherited `HOME`. Anything else, such as `ANTHROPIC_API_KEY`, `CLAUDE_CODE_OAUTH_TOKEN`, or `OPENAI_API_KEY`, could override the folder's login, and the folder alone decides the account. The login shell itself gets the app's whole environment, because it has to start up the way the user's terminal does.

**Signing in.** "Add Claude Account", "Add Codex Account", and "Add Antigravity Account" take no input. Each numbers the new folder, creates the home, and writes `login.command` into it (`export CLAUDE_CONFIG_DIR=<home>; claude auth login`, `export CODEX_HOME=<home>; codex login`, or `export HOME=<home>; /usr/bin/sandbox-exec -p '<profile>' agy login`). `NSWorkspace.open` runs it in Terminal, so no automation permission is needed. The user picks the right account in the browser. The next refresh picks it up. "Remove" runs `claude auth logout` or `codex logout` against the home, then deletes the home. For `agy` it only deletes the home: in its sandbox `agy logout` fails, because it cannot ask the keychain ("failed to remove saved credentials"), and the whole login is in the home (`ProviderCLI.logoutArguments` is nil). If the home is already gone, Remove creates it again before the logout, because Claude Code keys its keychain login to the home's path and only a logout against that path removes it. Remove never runs alongside a refresh (see Refresh), because `claude` recreates a missing home the moment it reads one.

## Data shape (`UsageCore`, shared by app and widget)

The readers, the process runner, and storage live in `UsageCore` too, so the unit tests can reach them. The widget links them but only calls `BoardFile.load()` and the display model below.

```swift
public enum Provider: String, Codable, CaseIterable, Sendable { case claude, codex, antigravity }

public struct Account: Codable, Identifiable, Hashable, Sendable {   // JSON: {id, provider, folder, name?}
    public let id: UUID
    public let provider: Provider
    public let number: Int                   // the n of "claude-<n>", at least 1
    public var name: String?                 // the user's name for it; nil until renamed
    public var folder: String { ... }        // "claude-2"; fixed at creation, home is ~/.halfspent/<folder>
}

public struct UsageWindow: Codable, Hashable, Sendable {
    public let title: String                 // Claude's meter kind ("weekly_all"), the Codex limit id, or the Antigravity bucket id; shown only without a length
    public let model: String?                // what a scoped limit covers: "Fable", a Claude surface, or an Antigravity group of models; nil for one everything draws on
    public let usedPercent: Double           // 0...100 exactly as the CLI reports it
    public let resetsAt: Date?               // nil while the window hasn't started; Claude and Antigravity report no reset until the next request
    public let duration: TimeInterval?       // the window's length, which captions it ("7 days", "5h"); nil when undocumented
}

public struct Reading: Codable, Hashable, Sendable {
    public let email: String
    public let windows: [UsageWindow]        // non-empty; an empty parse is a failure
    public let fetchedAt: Date
}

public enum ReadFailure: Error, Codable, Hashable, Sendable {
    case notSignedIn
    case failed(String)                      // human-readable, includes the offending output line
}

public struct AccountStatus: Codable, Identifiable, Sendable {
    public var account: Account
    public var reading: Reading?             // last successful read, shown with its age
    public var failure: ReadFailure?         // set when the latest read failed, cleared on success
    public var id: UUID { account.id }
}

public struct Board: Codable, Sendable {     // the one file the widget reads
    public var accounts: [AccountStatus]     // in the user's order
}
```

The last good reading stays visible, dimmed, with "as of" its time. Nothing is made up. A window whose reset has passed shows "—" with no lit ticks, never a guessed 0%.

**Display** (`UsageCore/Display.swift`, so the tests reach it). The views read only these:
- `Board.displayName(of:)`, the one name shown. It is the name the user gave the account (right-click a dial → Rename…, saved as `Account.name` in accounts.json; blank clears it). Otherwise it is the local part of the latest reading's email, with the domain's first label added when another unrenamed account of the same provider has an email with that local part ("jordan@acme"). Before any read it is "Claude 1" or "Codex 2" from the folder number. The full email is a tooltip.
- `AccountStatus.display`, one of `.notReadYet`, `.notSignedIn`, `.unreadable(reason:)` (failed, never read), and `.usage(Reading, failure:)` (`failure` set when the reading is an older one).
- `UsageWindow.usedPercent(at:)`, nil from the reset on, and the percent itself for a window that hasn't started. `UsageWindow.timeLeft(at:)`, the time left a dial prints: "3h 20m", "reset", or "idle" before the window starts.
- `UsageWindow.lengthCaption` ("7 days", "5 hours"): the length through `Duration`'s unit format, else the title.
- `Reading.shortLabel(of:)` ("Fable", "5h", "7d"), the one rule for a window's small label. A window's scope is its `model`. The only window of a scope other than the main window's is labelled by that scope. Every other window is labelled by its length, else its title.
- `Reading.dialLayout`: the main window and the subdials, each with its window, its label, and `startsScope`, which is true on the first subdial of a scope that has several windows and is not the main window's. `DialLayout.legend(unscoped:)` gives one line for the main window's scope and one, with "| " in front, for each scope that starts at a hairline. It is nil without a hairline. `Reading.compactLead(at:)`: the live window nearest its limit, or the main one once every window has reset.
- `Board.updatedAt`, the oldest reading among accounts whose latest read succeeded.
- `Board.leadPercent(of:at:)`, the menu bar figure for the chosen account.
- `Board.resetTimes(after:)`, every upcoming reset. `Board.nextRefresh(after:every:)`, the interval or the first reset before it.
- `ShortTime.text`: `6:40 PM` today, `Thu 3 AM` on another day, with minutes only when non-zero on a 12-hour clock. The time is rounded to the nearest minute, because Claude stamps a reset up to a second either side of its minute (`06:59:59.74` and `07:00:00.33` for one 7:00 reset).

**Readers.** `Provider.read(home:env:) async throws(ReadFailure) -> Reading` is the one switch over the providers. The parsers are pure functions over CLI output, so the fixtures can test them:
- `ClaudeUsageParser.windows(fromUsageStream output: String) throws(ReadFailure) -> [UsageWindow]`. Decode every line of the stream as a `StreamLine`: the message that carries `usage_report`, a `result` with `is_error: true`, or any other line. An error result throws `.failed` with its `result` (subtype `success`) or its `errors` (every other subtype). No report throws; `rate_limits: null` (Claude Code could not get the plan's usage) or `limits: null` (no rows to report) throws; `limits: []` throws. Each row becomes one window, in the server's order: `kind` is the title, `percent` the usage, `resets_at` the reset. `resets_at` is a required key that may be null: a null is a window that hasn't started (on 2026-10-29 Claude Code printed `Current session: 0% used` with no reset until the next request opened a 5-hour window), and only a 0% row may have it; a row with usage and a null reset throws, and so does a row without the key. `scope` is optional; a scope names exactly one model or one surface by its `display_name`, which becomes `model`, and any other scope throws. Unknown keys are ignored, so a row of an unknown kind or group in today's shape is still shown. A missing or mistyped required field throws `.failed` naming it, so a window never disappears silently. `resets_at` has fractional seconds on some rows and none on others. `JSONDecoder`'s `.iso8601` parses with a default `Date.ISO8601FormatStyle`, which before swift-foundation's SF-0021 rejected fractional seconds unless told to expect them and then required them on every date. macOS 26 ships the Foundation that accepts both, so HalfSpent's minimum is macOS 26. Reading Claude runs `auth status` first and throws `.notSignedIn` on `loggedIn: false` without running `/usage`. The report never gives a window's length, so `duration` comes from `ClaudeUsageParser.duration(ofGroup:)`, the one table of documented lengths with its sources: 5 hours for `session`, 7 days for `weekly`, nil for any other group. The report's own `severity` and `is_active` are not read: HalfSpent grades each dial with `UsageLevel` and picks the main window with `dialLayout`.
- `CodexAppServerParser.reading(from lines: [String], now: Date) throws(ReadFailure) -> Reading`. The title is the limit id, the model is `limitName`, and `duration` is `windowDurationMins` in seconds.
- `AntigravityUsageParser.windows(fromUsage output: String) throws(ReadFailure) -> [UsageWindow]`. Each bucket becomes one window, in the server's order: `id` is the title, the group's `name` the model, `(1 - remaining_fraction) * 100` the usage, and `reset_time` the reset. Both groups are scoped, since no limit covers every model. `duration` comes from `AntigravityUsageParser.duration(ofWindow:)`: 7 days for `weekly`, 5 hours for `5h`, nil for any other window. A `status` other than `SUCCESS`, a report without buckets, and a used bucket without a `reset_time` throw. So does a bucket without a `remaining_fraction`, which agy leaves out when it doesn't know the quota. `AntigravityUsageParser.email(fromLoginStatus:)` reads the exit status before the text, because signed out there is no text on stdout.

## Storage

| File | Writer | Readers |
|---|---|---|
| `~/.halfspent/accounts.json` (`[Account]`) | app | app |
| `~/.halfspent/<folder>/` | the CLIs | the CLIs |
| App group container `<team>.<prefix>.HalfSpent`, `board.json` (`Board`) | app | app, widget |

Each write replaces the whole file atomically. The app is the only writer of both JSON files. After each write, call `WidgetCenter.shared.reloadAllTimelines()`.

## Refresh

`BoardModel` (`@MainActor @Observable`) holds the board. A refresh reads all accounts concurrently in a `TaskGroup`. Every CLI call, the login-shell PATH read included, gets 30 seconds, because a hung CLI must not stall the others. The call races a 30-second sleep in a task group. When the sleep wins, the CLI is terminated and the account shows `<command> timed out after 30 s`, even if a process the CLI started still holds its output open. Each result goes into its own `AccountStatus`, then the board is saved once. The refresh interval comes from the Refresh Every submenu (1, 5, 15, 30 minutes), stored in UserDefaults, with 5 minutes selected until the user picks another. The loop also wakes at the first reset before the interval ends (`Board.nextRefresh`), so the menu bar, the menu and the widget show the new window as soon as it starts. Each refresh restarts the wait from its own result. The footer's refresh button refreshes now. A refresh and a Remove share one busy flag: neither starts while the other runs, and Remove… is disabled meanwhile.

## UI

Each account is a watch dial, modeled on a chronograph. The user asked for "clear and classy", "something like a square", "round circles", and for each Claude account's 5 hours, 7 days and Fable plus Codex's single week, each with its time left.

**The dial** (`SharedUI/Dial.swift`, drawn at 140 pt and scaled):
- The bezel is 60 ticks, a long one every fifth, lit from twelve o'clock to the main window's usage. The main window is `Reading.dialLayout.main`: the longest window every model draws on (the week), or the longest window when there is none. Every Antigravity limit is scoped, so its first week, the Gemini one, leads.
- The center shows the main window's percent in SF Pro, the macOS system font, with a smaller % sign ("31%"), and its length and time left beneath ("7 days · 2d 9h"). All text matches the macOS menu bar: SF Pro, regular or semibold weight, normal capitalization, no letter-spacing.
- Every other window sits in a subdial below. The ring is filled to its usage, with the percent and short label inside ("76%" over "5h", "22%" over "Fable") and the time left beneath. A scope with several windows, such as Antigravity's Claude and GPT models, has their lengths as labels and a hairline before its first subdial. Under the name is then a legend, one line a side (`DialLayout.legend(unscoped:)`): "Gemini Models", then "| Claude and GPT models" with the same "|" for the side after the hairline. A side every model draws on takes the provider's name. The legend is set smaller than the other lines under a name, 8.5 pt on a 140 pt dial against 10 pt, because the user asked for it smaller. A failed read shows "as of" in the legend's place. A legend makes a cell taller, so the dials of a row align at the top, and the widget counts the legend's lines when it sizes its dials (`DialBoard.diameter`). The user found three small dials without a legend hard to read, asked for one dial with a "|" that says what each side is, and found the legend too wide on one line. Codex's single week has no subdials, so its number is larger.
- Hovering a dial or a subdial gives the plain reading: "7 days: 31% used, resets Thu 2:37 AM". A scoped limit names its scope first: "Claude and GPT models, 7 days: 0% used, starts with the next request".
- A small pointer sits outside the bezel at the tip of the lit ticks, so it points at how much is used, in the same color as the ticks. An earlier pointer marked the share of the week that had passed instead, and it confused the user because it didn't line up with the lit ticks.
- Color: neutral `.primary`, with the `UsageLevel` tiers tinting ticks, rings and numbers orange at 70% and red at 90%. No other color, badges or banners.
- A full dial scales in proportion, text included, so every size keeps the 140 pt layout's clearances. Three subdials shrink to 78% and close up. In a row with a hairline each ring gets a column 4 pt wider than itself, which makes room for the line, and three columns close up from 5 pt apart to 4. When the time texts are wider than those columns, as they are in the tightest rows, the line adds no width.
- The compact form (medium widget, and any dial under 88 pt) holds only one short thing: the figure of the window closest to its limit (the main one once all have reset), "—", or "Sign In". Its caption ("5h · 47m"), or "Couldn't read" / "Reading…", sits under the name, because a small dial has no room for it.
- **Layout check.** `make check-layout` renders every dial of the sample, crowded and stress boards (full and empty windows, the longest time-left texts, three subdials in one scope or two, reset windows, every state without usage) at every menu size from 70% to 150% and at the compact widget sizes. Each dial is drawn three times, with only its ticks, only its subdial rings and hairline, or only its text, through `DialLayers`. The check fails if any text comes within 1 pt of a tick or a ring, or a ring within 1 pt of a tick, and writes a picture of each failure with the touching pixels in red to `build/layout-failures/`. A planted collision fails it (17 failures). The masks are drawn into a buffer made for each render, because `ImageRenderer.cgImage` hands back its previous image when a layer draws nothing.

**Layout.** Each provider is a section ("Claude", "Codex", "Antigravity") whose dials fall into balanced rows of at most three (`BalancedRows`: 4 is 2×2, 5 is 3 + 2), centered, with the name under each dial. The sections follow the accounts that exist. A provider with no accounts has no section.

**Motion.** `UsageReveal` in the environment. On each opening of the menu, seen through `WindowVisibility` because the menu bar window is hidden and shown rather than rebuilt, the ticks sweep on from twelve o'clock (`TickRing` animates its `percent`) with the pointer riding their tip, the subdial rings fill and the numbers roll (`.numericText`). Each dial starts 60 ms after the one before, with a `.spring(duration: 0.9, bounce: 0.12)`. Under Reduce Motion nothing animates. The widget shows everything in place, and its numbers roll on reloads.

**States**, the same everywhere:
- Not signed in. An unlit bezel with "Sign In", drawn by the dial itself: a button in the menu (`onSignIn`), the words alone in the widget.
- Latest read failed, older reading kept. The dial is dimmed and "as of 9:40 PM" sits under the name, with the failure as its tooltip.
- Failed and never read. An unlit bezel with "Couldn't read", the reason as a tooltip.
- Not read yet. An unlit bezel with "Reading…".
- A window that has reset since its reading. "—" with no ticks or fill, and "reset" in place of the time left.
- A window that hasn't started. Its 0%, and "idle" in place of the time left. The tooltip says it starts with the next request.

**Surfaces.**
- **Menu bar label.** A template gauge symbol, followed by the big number of the one dial the user chose (`Board.leadPercent(of:at:)`, the main window's percent). The user chooses with right-click → Show in Menu Bar on a dial, or ⋯ → Show in Menu Bar, and the choice is saved in UserDefaults. With no choice only the icon shows. It is rounded to a whole percent exactly as the dial rounds it. The number reads "—" when the chosen account has none, and removing that account clears the choice.
- **Menu window** (`MenuBarExtra`, `.window`). A grip in the bottom-right corner scales the whole board from 70% to 150% of 140 pt dials. A menu bar window can't be resized by its edges, but it follows its content's size, so the grip changes the dial size (saved as `boardScale`), and the drag is measured in screen points because the window moves as it grows. Double-clicking the grip resets it. The backdrop is `.thickMaterial`, so a bright wallpaper doesn't wash out the unlit ticks. The sections of dials are as wide as the widest row (never narrower than two dials). App-level problems sit at the top in red. The board scrolls if it would pass the screen's height. The footer has "Updated 2 minutes ago", refresh, and an `ellipsis.circle` menu (Add Claude Account, Add Codex Account, Add Antigravity Account, Show in Menu Bar, Refresh Every, Open at Login, Quit). Open at Login registers the app with `SMAppService.mainApp`; macOS keeps the setting under Login Items, so the toggle reads `status` instead of saving its own copy, and a `.requiresApproval` status opens Login Items in System Settings with a note saying why. The first launch turns it on, because the widget only shows what a running app last read. `openAtLoginDefaultApplied` records that, so a user who turns it off keeps it off. Debug builds skip this, since their own bundle id would add a second login item. Each dial's context menu: Rename… (the field holds the name the user gave, or else starts empty with the shown name as its placeholder, so confirming it untouched changes nothing), Show in Menu Bar, Sign In Again…, Show in Finder, Remove… (confirm first).
- **Widget** (`.systemMedium`, `.systemLarge`, `.systemExtraLarge`). Medium is one row of compact dials, one provider's after another's with a hairline between. Large stacks the sections. Extra large puts them side by side. Dials are sized to the widget (`DialBoard.diameter`) and centered, with "Updated 2 minutes ago" at the bottom. The timeline (`Board.redrawDates`) has an entry every 10 minutes for the first hour, then hourly up to 6 hours, plus one at each reset in that span, with policy `.atEnd`. The app asks for a reload after each save, which WidgetKit grants within its daily budget, about every 15 to 60 minutes by Apple's figures, so the later entries only matter when a reload is late. The time left can't count down by itself: `Text(.dateRange(endingAt:), format:)` and `Text(.currentDate, format: .timer(...))` both left only the "Claude" heading on screen, and the system's other live formats are too wide for a dial ("3 hours, 20 minutes") or tick every second ("3:20:30"). So every redraw is an entry, and WidgetKit archives each entry's drawing and refuses an oversized timeline, which leaves the widget showing only its gray placeholder. Six full dials take about 320 KB an entry: 76 entries, 23.8 MB, were refused (`too large timeline archive` in the `com.apple.chrono` log), and 15, 4.8 MB, were accepted. Apple doesn't document the limit. The footer's refresh button (`RefreshIntent`) sets `openAppWhenRun`, which runs it in the app's process, and returns once the fresh board is saved. Apple documents that a button's reload is guaranteed and outside the budget.

## Name and icon

The app is called **HalfSpent**, because each dial shows how much of an account is spent. It was called Sundial until December 2026. It names everything: the app and widget targets, both bundles' display name, `appName` in SharedUI for the menu and widget text, the bundle ids, the app group and the login folder `~/.halfspent`. Renaming the login folder signs every Claude account out, since Claude Code keys its login to the folder's path.

The icon is drawn in code by `Tools/AppIcon.swift`: the board's dial on a graphite tile, ticks lit to 72% with the orange pointer at their tip, a needle to the same point, and a four-point sparkle under twelve o'clock where a watch carries its maker's mark. `make icon` renders it at 1024 px and scales it into `Sources/HalfSpent/Assets.xcassets/AppIcon.appiconset`. `make install` archives Release and copies `HalfSpent.app` into /Applications.

## Project

- XcodeGen `project.yml` with targets `UsageCore` (framework), `HalfSpent` (app, macOS 26+, `LSUIElement`, not sandboxed), `HalfSpentWidget` (app extension, sandboxed, app group entitlement), `UsageCoreTests` (hermetic unit tests on fixtures), `UsageCoreLiveTests` (runs the real `claude`, `codex`, and `agy`, logout included), and `Snapshots` (a command-line tool that compiles the app's and widget's view files, minus their `@main` entry points). Automatic signing. `Local.xcconfig`, which git ignores, sets `DEVELOPMENT_TEAM` and `HALFSPENT_BUNDLE_PREFIX`; without it `xcodegen` fails. Bundle ids are `<prefix>.HalfSpent` and `<prefix>.HalfSpent.Widget`, and the app group is `<team>.<prefix>.HalfSpent` (`HALFSPENT_APP_GROUP`). The build writes the app group into both entitlements files and, as `HalfSpentAppGroup`, into both Info.plists, where `BoardFile` reads it; a build without it fails every board read.
- Debug builds use their own bundle ids (`<prefix>.HalfSpent.debug`, `.debug.Widget`) and the same app group, and `make install` tells LaunchServices to forget the archive's intermediate copy. macOS removes the widget from the desktop when it sees a record of the installed id with no app behind it (`LS doesn't have a containing bundle` in the `com.apple.chrono` log).
- `make build`, `make test` (never starts `claude`, `codex`, or `agy`), `make test-live` (new empty homes under `$TMPDIR`), `make snapshots` (renders the widget at medium and large and the menu window, light and dark, at 2x, into `build/snapshots/` from the boards in `Sources/Snapshots/PreviewBoard.swift`; the widget through `ImageRenderer`, the menu through a hosting view in a window that is never shown, since `ImageRenderer` draws AppKit controls as placeholders, with `revealsOnOpen: false` so one frame shows the whole board), `make check-layout`, `make lint` (`xcrun swift-format lint -r --strict Sources Tests Tools`), `make run`, and `make install`.
