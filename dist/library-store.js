(() => {
  "use strict";

  const dbName = "fretroom-library";
  let databasePromise;
  let initialization;
  let starterSongs = new Map();

  function openDatabase() {
    if (databasePromise) return databasePromise;
    databasePromise = new Promise((resolve, reject) => {
      const request = indexedDB.open(dbName, 1);
      request.onupgradeneeded = () => {
        const db = request.result;
        db.createObjectStore("songs", { keyPath: "id" });
        db.createObjectStore("sessions", { keyPath: "id" });
        db.createObjectStore("settings");
      };
      request.onsuccess = () => {
        const db = request.result;
        db.onversionchange = () => {
          db.close();
          databasePromise = undefined;
          initialization = undefined;
        };
        resolve(db);
      };
      request.onerror = () => reject(request.error);
    }).catch(error => {
      databasePromise = undefined;
      throw error;
    });
    return databasePromise;
  }

  async function transaction(stores, mode, work) {
    const db = await openDatabase();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(stores, mode);
      let result;
      tx.oncomplete = () => resolve(result);
      tx.onabort = () => reject(tx.error || new Error("The library could not be saved."));
      try {
        work(tx, value => { result = value; });
      } catch (error) {
        tx.abort();
        reject(error);
      }
    });
  }

  function ready(seeds = []) {
    if (!initialization) {
      starterSongs = new Map(seeds.map(song => [song.id, song]));
      initialization = transaction(["songs", "settings"], "readwrite", tx => {
        const settings = tx.objectStore("settings");
        const initialized = settings.get("initialized");
        initialized.onsuccess = () => {
          // Version 1 stored a boolean after installing the original three songs.
          const previous = Number(initialized.result) || 0;
          const songs = tx.objectStore("songs");
          const removed = settings.get("removed-scarborough-fair");
          removed.onsuccess = () => {
            if (!removed.result) {
              songs.delete("scarborough-fair");
              settings.put(true, "removed-scarborough-fair");
            }
          };
          for (const id of window.TabReader.retiredIDs) {
            const request = songs.get(id);
            request.onsuccess = () => {
              if (request.result && window.TabReader.isRetiredOriginal(request.result)) songs.delete(id);
            };
          }
          let latest = previous;
          seeds.forEach((song, index) => {
            const version = song.catalogVersion || 1;
            latest = Math.max(latest, version);
            if (version <= previous) {
              if (song.arrangementRevision) {
                const request = songs.get(song.id);
                request.onsuccess = () => {
                  if (!request.result) return;
                  const revised = window.TabReader.reviseArrangement(request.result);
                  if (revised !== request.result) songs.put(revised);
                };
              }
              return;
            }
            const existing = songs.getKey(song.id);
            existing.onsuccess = () => {
              if (existing.result === undefined) songs.add({ ...song, libraryOrder: index });
            };
          });
          if (latest !== previous) settings.put(latest, "initialized");
        };
      }).catch(error => {
        initialization = undefined;
        throw error;
      });
    }
    return initialization;
  }

  function all(store) {
    return transaction([store], "readonly", (tx, done) => {
      const request = tx.objectStore(store).getAll();
      request.onsuccess = () => done(request.result);
    });
  }

  async function listSongs() {
    return (await all("songs")).sort((a, b) => a.libraryOrder - b.libraryOrder);
  }

  async function listSessions() {
    return (await all("sessions")).sort((a, b) => new Date(b.endedAt) - new Date(a.endedAt));
  }

  function saveSong(song) {
    return transaction(["songs"], "readwrite", (tx, done) => {
      const songs = tx.objectStore("songs");
      const request = songs.get(song.id);
      request.onsuccess = () => {
        const previousTime = timestamp(request.result?.updatedAt) || 0;
        const updatedAt = new Date(Math.max(Date.now(), previousTime + 1)).toISOString();
        const saved = { libraryOrder: Date.now(), ...request.result, ...song, updatedAt };
        songs.put(saved);
        done(saved);
      };
    });
  }

  function deleteSong(id) {
    return transaction(["songs"], "readwrite", tx => tx.objectStore("songs").delete(id));
  }

  function deleteSession(id) {
    return transaction(["sessions"], "readwrite", tx => tx.objectStore("sessions").delete(id));
  }

  function recordSession(session) {
    return transaction(["sessions"], "readwrite", tx => tx.objectStore("sessions").put(session));
  }

  function fileData(blob) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result.slice(reader.result.indexOf(",") + 1));
      reader.onerror = () => reject(reader.error);
      reader.readAsDataURL(blob);
    });
  }

  async function exportBackup() {
    const { songs, sessions } = await transaction(["songs", "sessions"], "readonly", (tx, done) => {
      const songRequest = tx.objectStore("songs").getAll();
      const sessionRequest = tx.objectStore("sessions").getAll();
      sessionRequest.onsuccess = () => done({ songs: songRequest.result, sessions: sessionRequest.result });
    });
    const records = [];
    for (const song of songs) {
      if (!(song.file instanceof Blob)) {
        records.push(song);
        continue;
      }
      const { file, ...record } = song;
      records.push({ ...record, pdfData: await fileData(file) });
    }
    return new Blob([JSON.stringify({
      format: "fretroom-backup", version: 1, exportedAt: new Date().toISOString(),
      songs: records, sessions
    })], { type: "application/json" });
  }

  const invalid = () => new Error("Choose a valid Reps backup file.");
  const hasText = value => typeof value === "string" && value.trim().length > 0;

  function decodeSong(record) {
    if (!record || !hasText(record.id) || !hasText(record.title)) throw invalid();
    const { pdfData, file: ignoredFile, ...song } = record;
    if (!["text", "pdf"].includes(song.type) || !Array.isArray(song.sections)) throw invalid();
    if (song.sections.some(section => !section || typeof section.name !== "string" || typeof section.text !== "string")) throw invalid();
    if (song.type === "pdf") {
      if (!hasText(pdfData)) throw invalid();
      let binary;
      try { binary = atob(pdfData); } catch { throw invalid(); }
      if (!binary.slice(0, 1024).includes("%PDF-")) throw invalid();
      const bytes = Uint8Array.from(binary, character => character.charCodeAt(0));
      song.file = new Blob([bytes], { type: "application/pdf" });
    }
    if (!Number.isFinite(song.libraryOrder)) song.libraryOrder = Date.now();
    return window.TabReader.reviseArrangement(song);
  }

  function decodeSession(session) {
    if (!session || !hasText(session.id) || !hasText(session.songId) ||
        typeof session.songTitle !== "string" || session.startedAt == null || session.endedAt == null ||
        !Number.isFinite(new Date(session.startedAt).getTime()) ||
        !Number.isFinite(new Date(session.endedAt).getTime()) ||
        !Number.isFinite(session.seconds) || session.seconds < 0) throw invalid();
    return session;
  }

  function timestamp(value) {
    if (typeof value !== "string" && typeof value !== "number") return null;
    const time = new Date(value).getTime();
    return Number.isFinite(time) ? time : null;
  }

  function isUntouchedStarter(song) {
    const seed = starterSongs.get(song.id);
    if (!seed || timestamp(song.updatedAt) !== null) return false;
    const { libraryOrder, updatedAt, ...content } = song;
    const keys = Object.keys(seed);
    return Object.keys(content).length === keys.length &&
      keys.every(key => JSON.stringify(seed[key]) === JSON.stringify(content[key]));
  }

  function shouldRestoreSong(incoming, local) {
    if (!local) return true;
    if (isUntouchedStarter(local)) return !isUntouchedStarter(incoming);
    const localTime = timestamp(local.updatedAt);
    const incomingTime = timestamp(incoming.updatedAt);
    return localTime !== null && incomingTime !== null && incomingTime > localTime;
  }

  async function restoreBackup(file) {
    let data;
    try { data = JSON.parse(await file.text()); } catch { throw invalid(); }
    if (!data || data.format !== "fretroom-backup" || data.version !== 1 ||
        !Array.isArray(data.songs) || !Array.isArray(data.sessions)) throw invalid();
    const records = { songs: data.songs.map(decodeSong).filter(song => !window.TabReader.isRetiredOriginal(song)), sessions: data.sessions.map(decodeSession) };
    const exportTime = timestamp(data.exportedAt);
    return transaction(["songs", "sessions"], "readwrite", (tx, done) => {
      const counts = { songs: 0, sessions: 0 };
      for (const [name, entries] of Object.entries(records)) {
        const store = tx.objectStore(name);
        const request = store.getAll();
        request.onsuccess = () => {
          if (name === "songs") {
            const local = new Map(request.result.map(song => [song.id, song]));
            for (const entry of entries) {
              if (!shouldRestoreSong(entry, local.get(entry.id))) continue;
              if (timestamp(entry.updatedAt) === null && exportTime !== null && !isUntouchedStarter(entry)) {
                entry.updatedAt = new Date(exportTime).toISOString();
              }
              store.put(entry);
              local.set(entry.id, entry);
              counts.songs++;
            }
            return;
          }
          const known = new Map(request.result.map(session => [session.id,session]));
          for (const entry of entries) {
            const local = known.get(entry.id);
            if (local && (timestamp(entry.updatedAt) || 0) <= (timestamp(local.updatedAt) || 0)) continue;
            store.put(entry);
            known.set(entry.id,entry);
            counts[name]++;
          }
        };
      }
      done(counts);
    });
  }

  window.FretStore = { ready, listSongs, saveSong, deleteSong, deleteSession, recordSession, listSessions, exportBackup, restoreBackup };
})();
