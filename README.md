# Sundial

Sundial shows how much of every Claude and Codex usage limit you have left, for all your accounts at once, in the macOS menu bar and on your desktop.

<p align="center"><img src="docs/board.png" width="540" alt="The Sundial board: three Claude accounts and two Codex accounts, each drawn as a watch dial with its weekly usage, time to reset, and smaller dials for the 5-hour and per-model limits"></p>

## Several accounts hide your limits from you

If you use Claude Code or Codex with more than one account, say one for work, one personal, and one for a side project, the CLI only knows the account it is signed in to. To see where another account stands, you sign out, sign in to that account, run `/usage`, and sign back in. Nobody does that in the middle of a task. So you find out an account is spent when it stops answering.

There isn't one number per account, either. Claude has a 5-hour session limit, a weekly limit across all models, and weekly limits for single models such as Fable. Each one resets on its own clock. Codex has its own weekly limit. Three Claude accounts and two Codex accounts add up to eleven numbers and eleven reset times, and none of them is on your screen.

## Sundial puts every account on one board

- **One dial per account.** Ticks around the edge light up to the weekly usage. The center shows the percent and the time until the limit resets, such as "31%" over "7 days · 4d 6h". Small dials inside hold the 5-hour and per-model limits, each with its own time left.
- **Color only when it matters.** A dial turns orange at 70% and red at 90%. Below that it stays neutral.
- **The number you care about, in the menu bar.** Pick one account, and its figure sits next to the menu bar icon.
- **Widgets.** Medium, large, and extra large desktop widgets show the same dials.
- **Fresh numbers.** Sundial reads every account every 5 minutes (or 1, 15, or 30), and again the moment any limit resets.
- **Names you choose.** A dial shows the email's name by default. When two accounts of the same provider share a name on different domains, Sundial adds the domain. Right-click a dial to rename it.

<p align="center"><img src="docs/widget-medium.png" width="364" alt="The medium widget: one row of small dials"> <img src="docs/widget-large.png" width="364" alt="The large widget: the full board"></p>

## It never touches your own logins

- **Each account signs in once, into its own folder** under `~/.sundial`. Your own `~/.claude` and `~/.codex` logins stay exactly as they are. Sundial never switches the account your terminal uses.
- **It reads usage through the official CLIs.** For Claude it runs `claude -p /usage`, which makes no model call and costs no tokens. For Codex it asks `codex app-server` for the account's rate limits.
- **It never reads a credential.** No tokens, no keychain items, no `auth.json`. The CLIs keep their own logins fresh.
- **Your shell's API keys can't redirect an account.** Each CLI gets only an allowlisted set of environment variables, plus the folder that decides the account.
- **Sundial itself sends nothing anywhere.** The only network traffic is the CLIs asking Anthropic and OpenAI for your usage.

## Requirements

- macOS 15 or later.
- Xcode. Sundial is built with Xcode 26.6.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), which generates the Xcode project: `brew install xcodegen`.
- Claude Code (`claude`) and the Codex CLI (`codex`) on your login shell's `PATH`. Sundial reads that `PATH` from your login shell, so a CLI installed through nvm or Homebrew works.
- An Apple developer team in Xcode to sign the app.

## Build and install

1. Clone the repository.
2. To sign with your own team, replace the team ID `LHJHJF2X3T` and the `com.bipul` prefix with your own. They appear in `project.yml`, both `.entitlements` files, and `BoardFile.appGroup` in `Sources/UsageCore/Storage.swift`. This command lists every place:

   ```sh
   git grep -n -e LHJHJF2X3T -e com.bipul
   ```

3. Build and install:

   ```sh
   make install
   ```

   This builds a Release copy, puts it in `/Applications/Sundial.app`, and opens it. The gauge icon appears in your menu bar.

## Add your accounts

1. Click the gauge icon in the menu bar, then click **⋯** and choose **Add Claude Account** or **Add Codex Account**.
2. Terminal opens and starts the CLI's sign-in for that account's own folder. Sign in, in the browser, with the account you want on this dial.
3. Click the refresh button, or wait for the next refresh. The dial fills in.

Terminal keeps the sign-in window open after "Login successful" unless you change one setting. To have the window close by itself after a successful sign-in, open **Terminal → Settings… → Profiles**, select your profile, and in the **Shell** tab set **When the shell exits** to **Close if the shell exited cleanly**. A failed sign-in still stays open, so you can read why it failed.

Right-click a dial to **Rename…** it, **Show in Menu Bar**, **Sign In Again…**, **Show in Finder**, or **Remove…** it. Remove signs the CLI out of that account's folder and deletes the folder. It never touches your own logins.

The **⋯** menu also sets **Refresh Every** and **Open at Login**. To make the board bigger or smaller, drag the grip in its bottom-right corner. Double-click the grip to go back to the original size.

## Add the widget

Right-click the desktop, choose **Edit Widgets**, and find **Sundial**. Pick the medium, large, or extra large size. The widget only shows what the app last read, so keep the app running. **Open at Login** does that for you.

## Develop

`DESIGN.md` describes how Sundial works and why. Read it before you change anything.

| Command | What it does |
|---|---|
| `make build` | Builds every target in Debug: the app, the widget, the core library, the tests, and the snapshot tool. |
| `make test` | Runs the unit tests. They never start `claude` or `codex`. |
| `TMPDIR=<a temp dir> make test-live` | Runs the real `claude` and `codex` against new, empty folders under that directory, sign-out included. |
| `make check-layout` | Draws every dial state at every menu and widget size and fails if any text comes within 1 point of a tick or a ring. |
| `make snapshots` | Renders the menu and the widgets from sample data into `build/snapshots/`, in light and dark. |
| `make lint` | Checks formatting with `swift-format`. `make format` fixes it. |
| `make install` | Builds a Release copy into `/Applications` and opens it. |

## Why "Sundial"

A sundial is the oldest clock there is, and a dial is how this app shows each account: how much is used, and how long until it resets.

## License

[MIT](LICENSE)
