# HalfSpent

**Every Claude, Codex, and Antigravity limit, for every account you have, on one board in your Mac's menu bar.**

<p align="center"><img src="docs/board.png" width="540" alt="The HalfSpent board: three Claude accounts and two Codex accounts, each drawn as a watch dial with its weekly usage, time to reset, and smaller dials for the 5-hour and per-model limits"></p>

## You find out an account is spent when it stops answering

Claude Code, Codex, and Antigravity only know the account they are signed in to. Here is how you check a second Claude account from the terminal:

```sh
claude auth logout
claude auth login    # a browser opens, pick the other account
claude -p /usage     # 76% of the 5-hour limit, good to know
claude auth logout
claude auth login    # a browser opens, pick the account you were using
```

Nobody does that in the middle of a task. So you keep working until a prompt comes back with a rate limit, and then you guess which of your other accounts has room left.

One account isn't one number, either. Claude has a 5-hour session limit, a weekly limit across all models, and weekly limits for single models such as Fable. Codex has its own weekly limit. Antigravity has a weekly and a 5-hour limit for its Gemini models, and another pair for its Claude and GPT models. Three Claude accounts and two Codex accounts add up to eleven numbers, each counting down to its own reset, and none of them is on your screen.

HalfSpent puts all eleven on your screen, and you never sign out of anything.

## Read the board in ten seconds

The picture above is sample data, and it shows most of what a dial can tell you.

| In the picture | What it means |
|---|---|
| Claude **Work**, 31% | This account has used 31% of its weekly limit, and the limit resets in 4d 6h. The ticks around the edge light up to the same 31%. The two small dials hold the 5-hour limit and the weekly Fable limit, each with its own countdown. |
| Claude **Personal**, orange 5h dial | The week is fine at 58%, but this session is at 76%. Any dial turns orange at 70%. |
| Codex **Work**, red | 94% of the week is gone, with more than a day to go. Any dial turns red at 90%. Use another account. |
| Codex **Personal**, dimmed, "as of 1:23 PM" | The latest read failed, so the dial shows the last good reading and when HalfSpent took it. Hover over "as of 1:23 PM" to see why the read failed. |
| Claude **Side Gig**, Sign In | This account is signed out. Click **Sign In** to fix that. |

Two more states don't appear in the picture. "0%" over "idle" means a limit's window hasn't started, and your next request starts it. "—" over "reset" means the limit has reset since the last reading, and HalfSpent is already reading it again.

An Antigravity dial isn't in the picture either. Its big number is the Gemini week, and the first small dial is the Gemini 5-hour limit. After a line come the week and the 5 hours for Claude and GPT models. Two lines under the name say which side is which: "Gemini Models", then "| Claude and GPT models" for the side after the line.

## Keep the board in view

<p align="center"><img src="docs/widget-medium.png" width="364" alt="The medium widget: one row of small dials"> <img src="docs/widget-large.png" width="364" alt="The large widget: the full board"></p>

- **Desktop widgets.** The medium widget gives each account one small dial, showing whichever of its limits is closest to full. The large and extra large widgets show the full board.
- **A figure in the menu bar.** Pick one account, and its number sits next to the gauge icon.
- **Numbers that keep up.** HalfSpent reads every account every 5 minutes (or 1, 15, or 30), and again the moment any limit resets. The menu shows each read at once. macOS decides how often a widget may reload, typically every 15 to 60 minutes, so the widget can lag behind the menu.
- **A refresh button on the widget.** Click the arrow in the widget's corner, and HalfSpent reads every account and redraws the widget right away, whatever macOS has allowed so far.
- **Names you choose.** A dial shows the name from the account's email until you rename it. When two accounts of the same provider share a name on different domains, HalfSpent adds the domain.
- **A size you choose.** Drag the grip in the board's corner to scale it from 70% to 150%.

## It reads your limits and touches nothing else

HalfSpent never switches the account your terminal uses. Choosing which account to use next stays your job. HalfSpent only shows you the numbers.

- **Your own logins stay as they are.** Each account signs in once, into its own folder under `~/.halfspent`. Your `~/.claude`, `~/.codex`, `~/.gemini`, and the Antigravity login in your keychain are never involved.
- **Reading usage costs no tokens.** For Claude, HalfSpent runs `claude -p /usage`, which makes no model call. For Codex, it asks `codex app-server` for the account's rate limits. For Antigravity, it runs `agy usage --json`, which makes no model call either.
- **It never reads a credential.** No tokens, no keychain items, no `auth.json`. The official CLIs keep their own logins fresh.
- **Your shell's API keys can't redirect an account.** Each CLI gets only an allowlisted set of environment variables, plus the folder that decides the account.
- **HalfSpent itself sends nothing anywhere.** The only network traffic is the CLIs asking Anthropic, OpenAI, and Google for your usage. HalfSpent has no analytics and no third-party packages.

## Install it

HalfSpent has no prebuilt download, so you build it yourself. You need:

- macOS 26 or later.
- Xcode. HalfSpent is built with Xcode 26.6.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), which generates the Xcode project: `brew install xcodegen`.
- The CLI of each provider you add, on your login shell's `PATH`: Claude Code (`claude`), the Codex CLI (`codex`), or the Antigravity CLI (`agy`). HalfSpent reads that `PATH` from your login shell, so a CLI installed through nvm or Homebrew works.
- An Apple developer team in Xcode to sign the app.

Then:

1. Clone the repository.
2. Set your signing team. Copy the example settings, then open `Local.xcconfig` and fill in your team ID and a bundle prefix you control, such as `com.example`. Git ignores this file, so your team ID never ends up in a commit.

   ```sh
   cp Local.example.xcconfig Local.xcconfig
   ```

3. Build and install:

   ```sh
   make install
   ```

   This builds a Release copy, puts it in `/Applications/HalfSpent.app`, and opens it. The gauge icon appears in your menu bar. From then on HalfSpent opens at login. To stop that, click **⋯** and turn off **Open at Login**.

## Add your accounts

1. Click the gauge icon in the menu bar, then click **⋯** and choose **Add Claude Account**, **Add Codex Account**, or **Add Antigravity Account**.
2. Terminal opens and starts the CLI's sign-in for that account's own folder. Sign in, in the browser, with the account you want on this dial. For Antigravity, HalfSpent starts the CLI in a sandbox that keeps it away from your keychain, and the CLI keeps that login in a file in the account's folder.
3. Click the refresh button, or wait for the next refresh. The dial fills in.

Terminal keeps the sign-in window open after "Login successful" unless you change one setting. To have the window close by itself after a successful sign-in, open **Terminal → Settings… → Profiles**, select your profile, and in the **Shell** tab set **When the shell exits** to **Close if the shell exited cleanly**. A failed sign-in still stays open, so you can read why it failed.

Right-click a dial to **Rename…** it, **Show in Menu Bar**, **Sign In Again…**, **Show in Finder**, or **Remove…** it. Remove signs the CLI out of that account's folder and deletes the folder. It never touches your own logins.

The **⋯** menu also sets **Refresh Every** and **Open at Login**. Double-click the corner grip to put the board back to its original size.

## Add the widget

Right-click the desktop, choose **Edit Widgets**, and find **HalfSpent**. Pick the medium, large, or extra large size. The widget only shows what the app last read, so keep the app running. **Open at Login**, which is on unless you turn it off, starts it for you.

## Develop

`DESIGN.md` describes how HalfSpent works and why. Read it before you change anything. `CONTRIBUTING.md` says how to send a change.

<details>
<summary>Commands</summary>

| Command | What it does |
|---|---|
| `make build` | Builds every target in Debug: the app, the widget, the core library, the tests, and the snapshot tool. |
| `make test` | Runs the unit tests. They never start `claude`, `codex`, or `agy`. |
| `TMPDIR=<a temp dir> make test-live` | Runs the real `claude`, `codex`, and `agy` against new, empty folders under that directory, sign-out included. |
| `make check-layout` | Draws every dial state at every menu and widget size and fails if any text comes within 1 point of a tick or a ring. |
| `make snapshots` | Renders the menu and the widgets from sample data into `build/snapshots/`, in light and dark. |
| `make lint` | Checks formatting with `swift-format`. `make format` fixes it. |
| `make install` | Builds a Release copy into `/Applications` and opens it. |
| `make ci` | Runs what CI runs on every pull request: lint, the unsigned build and unit tests, and the layout check. |

</details>

## Why "HalfSpent"

Every dial answers one question: how much of this account have you spent?

## License

[MIT](LICENSE)
