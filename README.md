# Reps

Reps is a touch-friendly guitar practice app. Upload a TXT, ASCII TAB or PDF file, or paste tablature into the importer. The starter songs include “I’ve Seen It”, “Hey Jude”, “Seasons”, “Kilby Girl”, and “About You”. “About You” has three separate arrangements. Oby Robiin’s six fingerstyle excerpts include the on-screen tab and a backing video player. **About You (Easy)** keeps the original picking rhythm and melody, adds a single thumb note on selected downbeats, and starts at 76 BPM in standard tuning with capo 2. **About You (johnMP)** is an upper-intermediate fingerstyle arrangement in open C with capo 2 and includes the source score. “Hey Jude”, “Seasons”, and “Kilby Girl” each have a playable guitar part, a beginner song sheet, and the original score PDF. **Hey Jude (Beginner Melody)** offers a separate single-note lesson with its own practice tempo and a link to the Easy Guitar Melodies tutorial.

The shelf also includes **First Position**, a twelve-lesson beginner guitar course. Open the record for a six-minute lesson, play the example, or read the corresponding scan from Carcassi’s guitar method. Its sequel, **Moving Voices**, has eight intermediate fingerstyle studies. Each book saves its own progress.

## Practice journal

Profile shows the current week, daily goal, practice calendar and Guitar Passport. Select a day to see its sessions. The calendar offers 4-week, 12-week and yearly views. The passport tracks the first song practiced, distinct songs and days with practice. Smart practice and manual sessions contribute to the same totals. The iOS timer splits practice at local midnight. You can also use the stopwatch or log a session by hand.

On iPhone and iPad, the Guitar Passport shows lifetime practice time and the sync status. Tap the status to open iCloud sync settings. Reps merges existing practice histories when both devices use the same Apple Account with iCloud Drive enabled, or the same manually chosen sync folder. Devices with sync explicitly turned off keep that choice. The active manual timer stays on the device where you started it and joins the history when you finish.

The small corner clock shows today’s credited practice time across screens. Smart timing counts local tab playback and can listen for pitched guitar activity with microphone permission. Returning within 90 seconds includes the short pause between practice signals. A longer break ends at the last signal. Metronome clicks and passive backing playback alone earn no time. When playing along with a recording over speakers, use the manual timer.

## Song library

The CD shelf is the song selector in the library, practice room, pinned shortcuts and session log. In the Library, swipe a case into the center to select it, then choose Practice to open that song. You can also search by title or artist. The selected case lifts slightly while the rest of the shelf stays within reach. Labeled cover buttons also work with a keyboard and become a case grid on devices without WebGL 2.

## Practice

Select a song in Song library and choose a section. Supported numeric text tabs offer sampled acoustic guitar playback at an adjustable BPM. Play section works on one section, and Play through carries the pulse into the following sections. On iPhone and iPad, use the single-section or play-through icon in the playback bar. Tap the BPM to adjust tab playback while it runs. The pinned phrase name follows the section you are reading and opens the section list. Its play control can start the section, play through or pause and resume Spotify. The options menu holds recording timing and the tab-guitar guide. Scrolling tracks the section you are reading while the current playback continues. Scroll past the metronome to use its pinned controls or expand it for full-screen practice. The tuner opens separately. Eight starter arrangements have preset Spotify timing across 52 sections. “I’ve Seen It” uses capo 3 with the recording and “Kilby Girl” uses capo 4. “About You” jumps to the corresponding studio passage for each tutorial excerpt. Both “All Along the Watchtower” exercises use the same two-bar loop. An edited chart can have its own timing through **Set Spotify timing**. ASCII tabs approximate timing from note spacing. Chord diagrams show string positions and fretting fingers for supported chord labels. The metronome supports tap tempo and compound time. The practice timer logs completed sessions, including sessions you finish early. The song menu lets you change tuning, capo, tempo and time signature.

## Lesson notes on iPhone and iPad

In **Notes**, import a PDF from Files or choose a photo. To receive future handouts, have your teacher share a folder in Files, tap **Connect**, and choose that folder. Reps checks it when you open Notes or pull down to refresh. Place PDFs and images directly in the shared folder. Open a handout to write with your finger or Apple Pencil, highlight, erase, or undo a stroke. Pinch to zoom and use two fingers to move the page while writing. Reps saves the handout and your handwriting on this device. If your teacher replaces the source with a revised handout, both versions stay available.

## Storage

Reps keeps songs, PDF files, notes and practice history in IndexedDB. Timer state and device preferences use localStorage. Each browser and site address has its own workspace. Use **My workspace → Export library backup** to save your songs, notes and sessions to a file. On another device or deployment, use **Restore library backup**. The backup merges saved records and preserves the most recent timestamped song edits.

## Deploy on Vercel

Unzip this project and import its repository into Vercel, or run `vercel --prod` in the directory containing `vercel.json`. The configuration serves the included `dist` directory as a static site. All assets and typefaces are bundled. You can add the deployed site to the iPad or iPhone Home Screen from Safari’s Share menu.

For local development, run `python3 -m http.server 3000 --directory dist` and open http://localhost:3000.

## Assets

Guitar photograph from [Unsplash](https://images.unsplash.com/photo-1510915361894-db8b60106cb1). Barlow Condensed and Instrument Sans are distributed under the SIL Open Font License. Their licenses are included in `dist/assets`.

Acoustic and Electric lead use the original University of Iowa guitar recordings. Fingerstyle uses finger-plucked nylon strings with alternate attacks and recorded dead-string hits. [Original sample credits](dist/assets/guitar-samples-credit.txt) · [Fingerstyle credits and licenses](dist/assets/guitar-library-license.txt)

Recording artwork for the included songs is identified and linked in the practice room. Source album and performer metadata is in `dist/artwork.js`.

The collection uses Three.js under the MIT license, included in `dist/assets/three/LICENSE.txt`.
