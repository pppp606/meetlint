# Changelog

What changed in each version of Meetlint. The release on GitHub takes its notes from here
(`scripts/release-notes.sh <version>`), and the site shows them at https://meetlint.ppppp303.workers.dev/releases/.

## Unreleased

### New
- **A new repository's terms, picked up by themselves.** The first time you choose a repository, Claude reads it once in
  the background for the names and words of the project, without Prepare. They are used to correct what speech
  recognition mishears. They are kept apart from the terms preparations add, so that those do not push them out.
- **Misheard terms are put right in what was said, too**, not only in the summaries. Hover a line to see it as heard.

## 0.2.1 — 2026-12-16

### Changed
- **One person heard as two voices**, named the same, has one tag and one color, and their lines are summed up
  together instead of as turns of two people.

## 0.2.0 — 2026-12-16

### New
- **Who said it, by voice (experimental).** Settings → *Tell the other participants apart by voice* (off until you turn
  it on) tells the other participants apart on your Mac. Their lines and each summary say who spoke, as tags with a
  color per person. Turning it on downloads the voice models once (about 20 MB, from Hugging Face), with the progress
  under the setting. See [PRIVACY.md](PRIVACY.md).
- **Name a voice, and Meetlint remembers it.** Click a tag to say who it is. The name shows on every card of the meeting
  and is given to Claude with their lines. Their voice is kept on your Mac (as numbers that describe how it sounds, not a
  recording), so the next meeting knows them from their first lines. Settings → *Remembered voices* forgets them all.
  Voices you do not name are not kept.
- **Taken for the wrong person.** Naming a voice that was recognized as someone remembered means it is someone else,
  and leaves that person's remembered voice alone.
  *Swap…* on a tag swaps two people who were taken for each other.
- **Say who said a line.** When a line was taken for the wrong person, click who said it (under a summary, or an
  answer) and choose who it was. The tags, the saved meeting and the transcript follow.
- **Names in what you take to Claude Code.** The saved meeting, the transcript and the live log carry the names, and
  `/meetlint-recap`, `/meetlint-listen` and `/meetlint-issues` use them to say who asked for or decided something.
- **Appearance.** Settings → *Appearance*: light, dark, or the same as macOS (as before).

### Changed
- **Summaries follow the speakers.** A summary ends where someone else starts speaking, so each one sums up one
  person's turn instead of a few minutes of conversation.
- **Summaries no longer start with their subject** ("Plan change: …"). Each point is asked to name what it is about in
  its own words; the small on-device model does not always do so.
- **Settings in three parts,** *General*, *Claude* (what it may read) and *Voices*, each under a heading.
- Setup notices about permissions name Meetlint, not the terminal it was opened from.

### Fixed
- Getting the speech model ready at launch never ran in Meetlint.app; it does now, so the first meeting starts at once.
- Starting a meeting while a model was still downloading did not start the transcription.
- The last thing said before stopping was left out of the summaries when a summary was still being made.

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
