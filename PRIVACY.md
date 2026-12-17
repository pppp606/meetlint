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
- **Voices, only if you turn on "Tell the other participants apart by voice".** This setting is off until you turn it
  on. When it is on, the sound your Mac plays is also analyzed on your Mac to tell the other participants apart. The
  models for this run locally through Core ML: the speaker segmentation model and the speaker embedding model of
  pyannote's speaker-diarization-community-1 pipeline, with the small feature-extraction and scoring models that go
  with them, as converted to Core ML by Fluid Inference and run with their open-source FluidAudio library. The embedding model turns a few seconds of someone's speech into 256 numbers that
  describe how their voice sounds; these are compared to tell who is speaking. Nothing of this is sent anywhere.
  - **Voices you name are remembered.** When you give a voice a name in a meeting, Meetlint keeps that name and those
    numbers (the average of what it heard, not a recording, from which the speech cannot be played back) in
    `~/.local/share/meetlint/voices.json`, readable only by your user, so that a later meeting recognizes the
    person and shows their name. The names also go into that meeting's record in `panel-sessions/`. Voices you do not
    name are kept only for that meeting, in memory. Settings → Remembered voices → Forget All deletes them all from
    the file. These numbers are biometric data about other people: depending on where you and they are, you may need their
    consent before you name and keep their voice.
- **Settings.** Kept in macOS's preferences for Meetlint.

## What leaves your Mac, and only when

- **To Anthropic, through your Claude Code.** To answer questions, check what is said and correct misheard terms,
  Meetlint gives parts of the transcript to the Claude Code on your Mac, and has it read the repositories you choose (a
  new one as soon as you choose it, to pick up the project's terms). Claude Code sends them to Anthropic with your own account, as any Claude Code
  session does. How Anthropic handles them is set by your agreement with Anthropic and your Claude settings, not by
  Meetlint. Whether they may be used to train models is your account's privacy setting ("Help improve Claude" on
  claude.ai, for Free, Pro and Max); on Team, Enterprise and the API they are not used for training by default.
  Meetlint has no setting of its own for this, as Claude Code has none.
- **To the services you choose.** If you check MCP servers under "Also search", or turn on "Let Claude read GitHub",
  Claude Code sends its lookups to those services with your own credentials. Both are off until you turn them on.
- **To Hugging Face, once, to download the voice models.** Only if you turn on "Tell the other participants apart
  by voice": Meetlint then downloads the models above (about 20 MB) from Fluid Inference's
  `FluidInference/speaker-diarization-coreml` repository on Hugging Face (`huggingface.co`) and keeps them in
  `~/Library/Application Support/FluidAudio/Models/`. The request carries nothing about your meetings. Hugging Face
  sees your IP address, as with any request. Once they are on your Mac, they are not downloaded again unless they are
  deleted.
- **To GitHub, to check for updates.** If you allow it (Meetlint asks the first time it opens), once a day it asks
  `api.github.com` which Meetlint release is the latest. The request carries Meetlint's version and nothing about your
  meetings. GitHub sees your IP address, as with any request. Turn it off under Settings (⌘,).

The skills (`/meetlint-listen`, `/meetlint-issues`, `/meetlint-recap`) run in your own Claude Code session, so the
same goes for them. `/meetlint-issues` creates GitHub issues only for the drafts you approve.

Nothing else: Meetlint makes no other network requests of its own.

## Changes

Changes to this page are in this repository's history. Questions are welcome in
[Issues](https://github.com/pppp606/meetlint/issues).
