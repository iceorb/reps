---
name: import-reps-song
description: Add a user-supplied song score to the Reps iOS and web catalogs with its source PDF, playable guitar sections, beginner song sheet, recording artwork, and verified section cues when a matching recording is available.
---

# Import a Reps song

## Read the score

Render the supplied PDF. Inspect the instrument, tuning, capo, initial tempo, meter, section boundaries, rests, and repeat markings. Browser printouts can clip staff or lyric lines at page seams. Use legible source lyrics and leave missing passages instrumental. Preserve the complete supplied PDF.

For a guitar adaptation of another instrument, identify the sounding pitches before choosing strings and frets. Honor requested fingerings and describe any simplification in the song notes. A pluck is one note on one string. Verify its pitch including the song’s capo.

## Build the practice sheet

Use a stable file stem under `dist/assets/tabs/` for the PDF and UTF-8 text. The two apps share these files. Use `[Section name]` headings. For beginner charts, place chord names over the matching lyric syllables or use inline ChordPro. Put the playable six-string systems in the same sections after the lyric lines. The Hey Jude asset shows the format.

Numeric playback reads aligned `e B G D A E` rows, high to low, with matching bar lines. Write a muted strike as X on each struck string at its onset. Keep skipped chord-diagram strings out of the playable tab. Represent rests with dashes, simultaneous attacks in the same column, and one bar of time per measure. Place chord labels directly above the corresponding fret columns so the playhead and fingerings follow the music. Keep performance instructions outside the six string rows. For all-rest sections, keep the written silence and expect the playback parser to report no notes. Show tempo and meter changes inside the chart when playback uses a fixed song tempo. For repeated parts, distinguish a loopable study from a full transcription.

## Line up the tab with a recording

Identify the exact performance and edition. A tutorial, studio recording, and live take can have different introductions, repeats, or tempos. Keep the Spotify track link for listening. Spotify restricts synchronizing its streams with visual media. Keep automatic tab following for a backing recording that supports that use. [Spotify iOS SDK policy](https://developer.spotify.com/documentation/ios/reference)

When a matching local recording is available for practice, cue each transcribed passage against that file. Write the recording time and its matching bar and beat in a short line under the section heading, outside the six string rows. For example, “Demo take · 0:12.4 at bar 1, beat 1.” Count a pickup from its actual beat. Identify which occurrence of a repeated passage the cue belongs to. Independently check a later downbeat by ear to catch drift. For a simplified arrangement or isolated excerpt, mark just the span that matches. Leave unverified times out.

To check a proposed start and BPM, mark recognizable attacks near the beginning, middle, and end in a waveform editor. Use a distinctive chord change or melody to identify the right occurrence. Read each timestamp from the recording at normal speed. Timestamps calculated from the proposed tempo would make the check circular. For a passage too short to supply independent checks, record which attack you confirmed and leave the timing provisional.

Run the [alignment checker](scripts/check_alignment.py) per section. Supply the predicted section start in seconds, a tolerance in milliseconds, and pairs of tab beat offset and observed recording seconds. Beat zero is the start of the written section, including any leading rest. Use Reps’ playback pulse (two dotted-quarter pulses per bar in 6/8). This example checks a 120 BPM passage over eight bars of 4/4 with a 50 ms tolerance.

```sh
python3 .agents/skills/import-reps-song/scripts/check_alignment.py \
  --start 12.4 --bpm 120 --tolerance-ms 50 \
  --mark 0=12.412 --mark 16=20.389 --mark 31=27.918
```

A similar signed error throughout points to the start cue. An error that grows suggests tempo drift. An abrupt jump suggests a missed rest, repeat, edit, or wrong passage. Recheck the music, then validate with independent attacks. A pass covers only the measured points in that recording.

For synchronized playback, test the timing logic with a local click recording whose downbeats are known. Check the first attack after an intro, a later bar, and starting directly at a later section. Verify pause, seek, and tempo changes against the recording clock. Listen to the actual arrangement separately before describing its cues as verified.

## Install in both apps

- For additional standard-tuning, no-capo 4/4 scores, append the metadata to `dist/assets/tabs/bundled-songs.json`. The web and iOS catalogs read the same manifest. Extend the loader to carry other tuning, capo or meter values when the source requires them. New IDs use a new catalog version so previously initialized libraries get them once. For revisions, retain the old arrangement and migrate only unchanged fields.
- Wire reference PDFs into both readers. Register shared files in the Reps target’s Copy Bundle Resources. Verify their names inside the built app bundle.
- Check that the new chart’s chord names resolve to the intended fret shapes in both `Fingerings.swift` and `fingerings.js`.
- Match artist, recording, and release when sourcing cover artwork. Update the web artwork catalog and cover file, the native Artwork catalog and cover imageset, and any separate recording-link lookups that the practice view uses.
- Check a fresh library and an already-seeded library. Open every section, run it through numeric playback, and check the beginner sheet, original PDF, cover, and any specifically requested note or timing. Check existing songs and saved edits survive the upgrade.
