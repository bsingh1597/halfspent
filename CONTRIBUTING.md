# Contributing to HalfSpent

Thank you for helping. This page says how to set up, how to check a change, and what a pull request needs.

## Set up

1. Install Xcode 26 or later, and XcodeGen: `brew install xcodegen`.
2. Copy `Local.example.xcconfig` to `Local.xcconfig`, and fill in your team ID and bundle prefix. Git ignores this file, so your team ID stays out of your commits.
3. Run `make build`.

Read `DESIGN.md` before you change code. It says how HalfSpent works and why. A change in behavior also changes `DESIGN.md`.

## Check your change

Run `make ci` before you push. It runs the same checks as CI: the `swift-format` lint, the unsigned build and unit tests, and the layout check. `make format` fixes formatting.

`make test-live` runs the real `claude`, `codex`, and `agy` against new, empty folders. CI cannot run it, because it needs all three CLIs. Run it when you change how HalfSpent starts a CLI.

## Rules the code keeps

- HalfSpent never reads a credential: no tokens, no keychain items, no `auth.json`. The CLIs own their logins.
- Each CLI gets only an allowlisted set of environment variables, plus the folder that decides the account.
- HalfSpent has no third-party packages.
- A read that fails says why. Do not add a fallback that hides a failure.
- Unit tests never start `claude`, `codex`, or `agy`. They read the fixtures in `Fixtures/`. A new fixture is real CLI output, with emails and other personal data replaced by `example.com` values.

## Send a pull request

- Make one change per pull request.
- Say what changes for a person who uses HalfSpent, and how you checked it.
- CI must pass before a pull request merges.

## Report a security issue

Do not open a public issue. Follow `SECURITY.md`.
