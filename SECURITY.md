# Security

HalfSpent starts `claude`, `codex`, and `agy` with each account's own login folder. A bug here can expose a login, or sign out of or delete the wrong folder. Report security issues privately.

## Report a vulnerability

Open the repository's **Security** tab and click **Report a vulnerability**. Do not open a public issue.

Say what you found and how to reproduce it. Include your macOS version, the HalfSpent commit, and the versions of the CLIs you use: Claude Code, Codex, or Antigravity.

## What counts

- HalfSpent reads or sends a credential, a token, or a keychain item.
- An environment variable or a path makes a CLI use another account or folder than the one its dial shows.
- Remove signs out of or deletes anything outside `~/.halfspent/<provider>-<n>`.
- HalfSpent itself sends anything over the network. Only the CLIs may talk to Anthropic, OpenAI, and Google.

## Supported versions

Fixes go to the latest commit on `main`.
