# Changelog

What changed in each version of Meetlint. The release on GitHub takes its notes from here
(`scripts/release-notes.sh <version>`), and the site shows them at https://meetlint.ppppp303.workers.dev/releases/.

## 0.1.2 — 2026-12-14

### New
- **Read GitHub, if you let it.** Settings → *Let Claude read GitHub* (off until you turn it on) lets the window's Claude
  read the issues, pull requests, releases and CI runs of the chosen repositories' GitHub remotes, with `gh` as you are
  signed in. Read-only, and only those repositories.
- **Summaries say what they are about.** Each point starts with the feature or task it concerns
  ("Plan change: in QA on beta"), carried over from the points before when the speech does not name it.
- **Return sends, Shift-Return starts a new line** in the question field under a card, and Return that confirms Japanese
  input never sends.
- **Esc takes a question back** until its answer comes (or *Cancel*), as in Claude Code: the question returns to the field
  to be changed and sent again.

### Security
- A hook Meetlint gives the window's Claude checks every command and file read before it runs: only `ls` and
  Meetlint's read-only git (and GitHub) helpers, and only the chosen repositories. Allow rules in your own Claude Code
  settings no longer widen what a meeting can reach.

## 0.1.1 — 2026-12-12

### Security
- The window's Claude could run commands through abbreviated or bundled options of the read-only git helper
  (`--open`, `-O`). They are refused now. Please update.
- It runs with `--permission-mode dontAsk` whatever mode your own settings choose, and reads only inside the repositories
  you chose.
- Links in answers open only web pages. Transcripts, logs and saved meetings are readable by your user only. The app runs
  the transcriber inside its bundle.

### New
- An app icon.
- On first launch, Meetlint asks whether to check for new versions (once a day it asks GitHub for the latest release;
  nothing about your meetings is sent), and tells you before your next meeting when there is one. Change it in Settings.
- Your own speech-recognition terms can go in `~/.local/share/meetlint/vocabulary/<ja|en>.txt`, which updates leave alone.

## 0.1.0 — 2026-12-12

The first release: Claude Code in your engineering meetings, on your Mac. Meetlint.app transcribes the call on device,
answers technical questions from your repositories with the file and line, suggests questions the meeting should settle,
and adds `/meetlint-listen`, `/meetlint-issues` and `/meetlint-recap` to Claude Code.
