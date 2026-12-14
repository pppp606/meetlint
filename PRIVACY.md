# Privacy

Meetlint has no servers and no accounts. Its author receives nothing from it: no meetings, no transcripts, no usage
data, no crash reports. This page says where your meeting's data goes, so that you can check it against the code.

## What stays on your Mac

- **Audio.** The sound your Mac plays and your microphone are transcribed on your Mac, with Apple's on-device speech
  recognition. Audio is not saved, unless you run the command-line tool with `--save-audio`.
- **Transcripts and meetings.** They are saved under `~/.local/share/meetlint/`: transcripts in `transcripts/`, and
  each meeting the window followed (its summaries, answers, questions and transcript) in `panel-sessions/`. Only your
  user can read them. Delete them whenever you like.
- **Summaries.** The window's summaries are written by Apple's on-device model.
- **Settings.** Kept in macOS's preferences for Meetlint.

## What leaves your Mac, and only when

- **To Anthropic, through your Claude Code.** To answer questions and check what is said, Meetlint gives parts of the
  transcript to the Claude Code on your Mac, which sends them to Anthropic with your own account, as any Claude Code
  session does. How Anthropic handles them is set by your agreement with Anthropic and your Claude settings, not by
  Meetlint. Whether they may be used to train models is your account's privacy setting ("Help improve Claude" on
  claude.ai, for Free, Pro and Max); on Team, Enterprise and the API they are not used for training by default.
  Meetlint has no setting of its own for this, as Claude Code has none.
- **To the services you choose.** If you check MCP servers under "Also search", or turn on "Let Claude read GitHub",
  Claude Code sends its lookups to those services with your own credentials. Both are off until you turn them on.
- **To GitHub, to check for updates.** If you allow it (Meetlint asks the first time it opens), once a day it asks
  `api.github.com` which Meetlint release is the latest. The request carries Meetlint's version and nothing about your
  meetings. GitHub sees your IP address, as with any request. Turn it off under Settings (⌘,).

The skills (`/meetlint-listen`, `/meetlint-issues`, `/meetlint-recap`) run in your own Claude Code session, so the
same goes for them. `/meetlint-issues` creates GitHub issues only for the drafts you approve.

Nothing else: Meetlint makes no other network requests of its own.

## Changes

Changes to this page are in this repository's history. Questions are welcome in
[Issues](https://github.com/pppp606/meetlint/issues).
