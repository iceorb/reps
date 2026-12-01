(() => {
  "use strict";

  const paths = {
    upload: '<path d="M12 16V3m-5 5 5-5 5 5M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4"/>',
    close: '<path d="m6 6 12 12M18 6 6 18"/>',
    file: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6M8 13h8M8 17h5"/>',
    text: '<path d="M4 5h16M12 5v15m-4 0h8"/>'
  };
  const icon = key => '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + paths[key] + '</svg>';
  let currentDialog;

  function open({ onImport, notify } = {}) {
    if (currentDialog?.open) return;
    const returnFocus = document.activeElement;
    const dialog = document.createElement("dialog");
    dialog.className = "fr-import";
    dialog.setAttribute("aria-labelledby", "fr-import-title");
    dialog.innerHTML = `
      <form class="fr-import-form">
        <div class="fr-import-head">
          <h2 id="fr-import-title">Import tab</h2>
          <button type="button" class="fr-import-close" aria-label="Close import dialog">${icon("close")}</button>
        </div>
        <div class="fr-import-body">
          <div class="fr-import-modes" role="group" aria-label="Tab source">
            <button type="button" data-mode="file" aria-pressed="true">${icon("file")} Upload file</button>
            <button type="button" data-mode="paste" aria-pressed="false">${icon("text")} Paste tab</button>
          </div>
          <div data-pane="file">
            <input class="fr-import-file" type="file" accept=".txt,.tab,.pdf,text/plain,application/pdf" hidden>
            <button type="button" class="fr-import-drop">
              <span class="fr-import-upload-icon">${icon("upload")}</span>
              <strong class="fr-import-file-title">Choose a tab file</strong>
              <span class="fr-import-file-caption">Drop a TXT, TAB or PDF here</span>
            </button>
          </div>
          <label class="fr-import-field" data-pane="paste" hidden>
            <span>Tab text</span>
            <textarea name="tabText" rows="6" spellcheck="false" autocapitalize="off" placeholder="Paste your guitar tab here"></textarea>
          </label>
          <div class="fr-import-fields">
            <label class="fr-import-field"><span>Song title</span><input name="songTitle" maxlength="180" placeholder="Song title" autocomplete="off" required></label>
            <label class="fr-import-field"><span>Artist <small>Optional</small></span><input name="artist" maxlength="180" placeholder="Artist name" autocomplete="off"></label>
          </div>
          <p class="fr-import-error" role="alert" hidden></p>
        </div>
        <div class="fr-import-footer">
          <button type="button" class="fr-import-cancel">Cancel</button>
          <button type="submit" class="fr-import-submit">${icon("upload")} Import tab</button>
        </div>
      </form>`;
    document.body.append(dialog);
    currentDialog = dialog;
    const q = selector => dialog.querySelector(selector);
    const form = q("form");
    const chooser = q(".fr-import-file");
    const drop = q(".fr-import-drop");
    const fileTitle = q(".fr-import-file-title");
    const fileCaption = q(".fr-import-file-caption");
    const title = form.elements.songTitle;
    const artist = form.elements.artist;
    const textarea = form.elements.tabText;
    const error = q(".fr-import-error");
    const submit = q("[type=submit]");
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    let mode = "file";
    let selected;
    let reading = false;
    let saving = false;
    let fileVersion = 0;
    let generatedTitle = "";

    function showError(message) {
      error.textContent = message;
      error.hidden = !message;
    }

    function updateSubmit() {
      submit.disabled = saving || (mode === "file" && reading);
    }

    function close() {
      if (!saving && dialog.open) dialog.close();
    }

    dialog.addEventListener("cancel", event => {
      if (saving) event.preventDefault();
    });
    dialog.addEventListener("close", () => {
      currentDialog = undefined;
      dialog.remove();
      document.body.style.overflow = previousOverflow;
      if (returnFocus?.isConnected && typeof returnFocus.focus === "function") returnFocus.focus({ preventScroll: true });
    }, { once: true });
    dialog.addEventListener("click", event => {
      if (event.target !== dialog) return;
      const bounds = dialog.getBoundingClientRect();
      if (event.clientX < bounds.left || event.clientX > bounds.right || event.clientY < bounds.top || event.clientY > bounds.bottom) close();
    });
    q(".fr-import-close").addEventListener("click", close);
    q(".fr-import-cancel").addEventListener("click", close);

    for (const button of dialog.querySelectorAll("[data-mode]")) {
      button.addEventListener("click", () => {
        if (saving) return;
        mode = button.dataset.mode;
        dialog.querySelectorAll("[data-mode]").forEach(item => item.setAttribute("aria-pressed", String(item.dataset.mode === mode)));
        dialog.querySelectorAll("[data-pane]").forEach(item => { item.hidden = item.dataset.pane !== mode; });
        showError("");
        updateSubmit();
      });
    }

    async function chooseFile(file) {
      if (!file || saving) return;
      const version = ++fileVersion;
      selected = undefined;
      reading = true;
      updateSubmit();
      showError("");
      fileTitle.textContent = "Reading file…";
      fileCaption.textContent = file.name;
      drop.classList.remove("has-file");
      try {
        const extension = (file.name.split(".").pop() || "").toLowerCase();
        if (!["txt", "tab", "pdf"].includes(extension)) throw new Error("Choose a TXT, TAB or PDF file.");
        if (file.size === 0) throw new Error("This file is empty. Choose another tab.");
        const sample = await file.slice(0, 4096).text();
        let source;
        if (extension === "pdf") {
          if (!sample.slice(0, 1024).includes("%PDF-")) throw new Error("This file could not be read as a PDF.");
          source = { type: "pdf", file: file.slice(0, file.size, "application/pdf"), fileName: file.name, sections: [] };
        } else {
          if (/[\x00-\x08\x0B\x0E-\x1F]/.test(sample)) throw new Error("This tab uses a binary format. Export a text or PDF version to import it.");
          const body = await file.text();
          if (!body.trim()) throw new Error("This file contains no tab text.");
          source = { type: "text", text: body, fileName: file.name };
        }
        if (version !== fileVersion || !dialog.open) return;
        selected = source;
        if (!title.value.trim() || title.value === generatedTitle) {
          generatedTitle = file.name.replace(/\.[^.]+$/, "").replace(/_/g, " ").trim().slice(0, 180);
          title.value = generatedTitle;
        }
        fileTitle.textContent = file.name;
        fileCaption.textContent = "Tap to choose another file";
        drop.classList.add("has-file");
      } catch (err) {
        if (version !== fileVersion || !dialog.open) return;
        fileTitle.textContent = "Choose a tab file";
        fileCaption.textContent = "Drop a TXT, TAB or PDF here";
        showError(err.message || "The file could not be opened. Try it again.");
      } finally {
        if (version === fileVersion) {
          reading = false;
          updateSubmit();
        }
      }
    }

    drop.addEventListener("click", () => { if (!saving) chooser.click(); });
    chooser.addEventListener("change", () => {
      chooseFile(chooser.files[0]);
      chooser.value = "";
    });
    drop.addEventListener("dragover", event => {
      event.preventDefault();
      drop.classList.add("drag-over");
    });
    drop.addEventListener("dragleave", () => drop.classList.remove("drag-over"));
    drop.addEventListener("drop", event => {
      event.preventDefault();
      drop.classList.remove("drag-over");
      chooseFile(event.dataTransfer.files[0]);
    });

    form.addEventListener("submit", async event => {
      event.preventDefault();
      if (saving || (mode === "file" && reading)) return;
      showError("");
      const name = title.value.trim();
      if (!name) {
        showError("Enter a song title.");
        title.focus();
        return;
      }
      const pasted = mode === "paste";
      if ((pasted && !textarea.value.trim()) || (!pasted && !selected)) {
        showError(pasted ? "Paste some tab text to import." : "Choose a tab file first.");
        (pasted ? textarea : drop).focus();
        return;
      }
      saving = true;
      updateSubmit();
      submit.textContent = "Saving…";
      let saved;
      try {
        const source = pasted ? { type: "text", text: textarea.value } : selected;
        const { text, ...details } = source;
        const sections = source.type === "text" ? window.TabReader.parseSections(text) : [];
        const id = globalThis.crypto?.randomUUID?.() || ("song-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2));
        saved = await window.FretStore.saveSong({
          ...details, id, title: name, artist: artist.value.trim(), tuning: "Standard", capo: 0,
          bpm: 90, meter: "4/4", sections, createdAt: new Date().toISOString()
        });
      } catch (err) {
        showError(err.name === "QuotaExceededError" ? "Device storage is full. Free up space, then try again." : (err.message || "The tab could not be saved. Try again."));
      } finally {
        saving = false;
        updateSubmit();
        submit.innerHTML = icon("upload") + " Import tab";
      }
      if (saved) {
        close();
        try { await onImport?.(saved); }
        catch { notify?.("Tab saved. Open it in your song library."); }
      }
    });
    dialog.showModal();
  }

  window.ImportDialog = { open };
})();
