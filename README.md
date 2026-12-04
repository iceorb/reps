# Reps

Reps is a touch-friendly guitar practice app. Upload a TXT, ASCII TAB or PDF file, or paste tablature into the importer. The starter songs include “I’ve Seen It”, “Hey Jude”, “Seasons”, “Kilby Girl”, and “About You”. “About You” has three separate arrangements. Oby Robiin’s six fingerstyle excerpts include the on-screen tab and a backing video player. **About You (Easy)** teaches the same excerpts one note at a time, starting at 60 BPM in standard tuning with capo 2. **About You (johnMP)** is an upper-intermediate fingerstyle arrangement in open C with capo 2 and includes the source score. “Hey Jude”, “Seasons”, and “Kilby Girl” each have a playable guitar part, a beginner song sheet, and the original score PDF.

The shelf also includes **First Position**, a twelve-lesson beginner guitar course. Open the record for a six-minute lesson, play the example, or read the corresponding scan from Carcassi’s guitar method. Its sequel, **Moving Voices**, has eight intermediate fingerstyle studies. Each book saves its own progress.

## Practice journal

The journal opens around the shared black Three.js stage. Navigation and search surround the cases. The practice timer and totals sit directly below the stage, followed by the heatmap. Start the stopwatch for free practice, or log a previous session by date, duration, and song or exercise. Tap a heatmap day for its sessions, switch between calendar years and a rolling 13-week view, or edit entries in recent history. Streaks count consecutive local calendar days with practice and continue through yesterday while today is in progress. Sessions count toward the local date they finish. The timer’s dot-and-square pattern advances with elapsed practice time and holds when paused. During tab playback, the pattern responds to the guitar audio. Both views respect the device’s Reduce Motion setting.

## Song library

The CD shelf is the song selector in the library, practice room, pinned shortcuts and session log. In the Library, swipe a case into the center to select it, then choose Practice to open that song. You can also search by title or artist. The selected case lifts slightly while the rest of the shelf stays within reach. Labeled cover buttons also work with a keyboard and become a case grid on devices without WebGL 2.

## Practice

Select a song in Song library and choose a section. Supported numeric text tabs offer sampled acoustic guitar playback at an adjustable BPM. Play section works on one section, and Play through carries the pulse into the following sections. In the iPhone and iPad readers, **Section**, **Play through**, and **Spotify** share a playback row. Tap **Play** under Spotify to follow a timed section with the tab cursor and guitar guide. Pause or resume the recording below the row, or tap **Stop** in the Spotify control to end the section. Turn off **Hear tab guitar** to hear the recording alone. All 52 sections across the eight Spotify-linked starter arrangements have preset timing. “I’ve Seen It” uses capo 3 with the recording and “Kilby Girl” uses capo 4. “About You” jumps to the corresponding studio passage for each tutorial excerpt. Both “All Along the Watchtower” exercises use the same two-bar loop. An edited chart can have its own timing through **Set Spotify timing**. ASCII tabs approximate timing from note spacing. Chord diagrams show string positions and fretting fingers for supported chord labels. The metronome supports tap tempo and compound time. The practice timer logs completed sessions, including sessions you finish early. The song menu lets you change tuning, capo, tempo and time signature.

## Storage

Reps keeps songs, PDF files, notes and practice history in IndexedDB. Timer state and device preferences use localStorage. Each browser and site address has its own workspace. Use **My workspace → Export library backup** to save your songs, notes and sessions to a file. On another device or deployment, use **Restore library backup**. The backup merges saved records and preserves the most recent timestamped song edits.

## Deploy on Vercel

Unzip this project and import its repository into Vercel, or run `vercel --prod` in the directory containing `vercel.json`. The configuration serves the included `dist` directory as a static site. All assets and typefaces are bundled. You can add the deployed site to the iPad or iPhone Home Screen from Safari’s Share menu.

For local development, run `python3 -m http.server 3000 --directory dist` and open http://localhost:3000.

## Assets

Guitar photograph from [Unsplash](https://images.unsplash.com/photo-1510915361894-db8b60106cb1). Barlow Condensed and Instrument Sans are distributed under the SIL Open Font License. Their licenses are included in `dist/assets`.

Acoustic guitar recordings from the University of Iowa, edited by Nicholaus P. Brosowsky and adapted for Reps. See the [sample credits](dist/assets/guitar-samples-credit.txt).

Recording artwork for the included songs is identified and linked in the practice room. Source album and performer metadata is in `dist/artwork.js`.

The collection uses Three.js under the MIT license, included in `dist/assets/three/LICENSE.txt`.
