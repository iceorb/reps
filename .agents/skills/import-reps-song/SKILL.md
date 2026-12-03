---
name: import-reps-song
description: Add a user-supplied song score to the Reps iOS and web catalogs with its source PDF, playable guitar sections, beginner song sheet, and recording artwork.
---

# Import a Reps song

## Read the score

Render the supplied PDF. Inspect the instrument, tuning, capo, initial tempo, meter, section boundaries, rests, and repeat markings. Browser printouts can clip staff or lyric lines at page seams. Use legible source lyrics and leave missing passages instrumental. Preserve the complete supplied PDF.

For a guitar adaptation of another instrument, identify the sounding pitches before choosing strings and frets. Honor requested fingerings and describe any simplification in the song notes. A pluck is one note on one string. Verify its pitch including the song’s capo.

## Build the practice sheet

Use a stable file stem under `dist/assets/tabs/` for the PDF and UTF-8 text. The two apps share these files. Use `[Section name]` headings. For beginner charts, place chord names over the matching lyric syllables or use inline ChordPro. Put the playable six-string systems in the same sections after the lyric lines. The Hey Jude asset shows the format.

Numeric playback reads aligned `e B G D A E` rows, high to low, with matching bar lines. Write a muted strike as X on each struck string at its onset. Keep skipped chord-diagram strings out of the playable tab. Represent rests with dashes, simultaneous attacks in the same column, and one bar of time per measure. Place chord labels directly above the corresponding fret columns so the playhead and fingerings follow the music. Keep performance instructions outside the six string rows. For all-rest sections, keep the written silence and expect the playback parser to report no notes. Show tempo and meter changes inside the chart when playback uses a fixed song tempo. For repeated parts, distinguish a loopable study from a full transcription.

## Install in both apps

- For additional standard-tuning, no-capo 4/4 scores, append the metadata to `dist/assets/tabs/bundled-songs.json`. The web and iOS catalogs read the same manifest. Extend the loader to carry other tuning, capo or meter values when the source requires them. New IDs use a new catalog version so previously initialized libraries get them once. For revisions, retain the old arrangement and migrate only unchanged fields.
- Wire reference PDFs into both readers. Register shared files in the Reps target’s Copy Bundle Resources. Verify their names inside the built app bundle.
- Check that the new chart’s chord names resolve to the intended fret shapes in both `Fingerings.swift` and `fingerings.js`.
- Match artist, recording, and release when sourcing cover artwork. Update the web artwork catalog and cover file, the native Artwork catalog and cover imageset, and any separate recording-link lookups that the practice view uses.
- Check a fresh library and an already-seeded library. Open every section, run it through numeric playback, and check the beginner sheet, original PDF, cover, and any specifically requested note or timing. Check existing songs and saved edits survive the upgrade.
