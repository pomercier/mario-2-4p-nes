"use strict";

const input = document.querySelector("#rom-file");
const choose = document.querySelector("#choose");
const dropZone = document.querySelector("#drop-zone");
const status = document.querySelector("#status");
const download = document.querySelector("#download");
let busy = false;

async function sha256(bytes) {
  const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  return Array.from(hash, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function showStatus(message, state = "") {
  status.textContent = message;
  status.dataset.state = state;
}

async function fetchDistributionFile(path, error) {
  try {
    const response = await fetch(path, { credentials: "omit", redirect: "error", cache: "no-cache" });
    if (response.ok) return response;
  } catch {
    throw new Error(error);
  }
  throw new Error(error);
}

async function loadManifest() {
  const response = await fetchDistributionFile("./release-manifest.json", "Le manifeste de la version est indisponible.");
  const manifest = await response.json();
  const entries = [manifest?.original, manifest?.patch, manifest?.output];
  if (!entries.every((entry) => Number.isSafeInteger(entry?.size) && entry.size > 0 &&
      /^[a-f0-9]{64}$/.test(entry.sha256)) ||
      manifest.patch.name !== "Mario2_4P.xdelta" || manifest.output.name !== "Mario2_4P.nes") {
    throw new Error("Le manifeste de la version est invalide.");
  }
  return manifest;
}

async function convert(files) {
  if (busy || !files.length || !globalThis.crypto?.subtle) return;
  if (download.hasAttribute("href")) {
    URL.revokeObjectURL(download.href);
    download.removeAttribute("href");
  }
  download.hidden = true;
  if (files.length !== 1) {
    showStatus("Choisis une seule ROM originale à la fois.", "error");
    return;
  }

  busy = true;
  choose.disabled = true;
  dropZone.setAttribute("aria-busy", "true");
  try {
    showStatus("Vérification de la ROM originale…");
    const manifest = await loadManifest();
    const file = files[0];
    const original = file.size === manifest.original.size ? await file.arrayBuffer() : null;
    if (!original || await sha256(original) !== manifest.original.sha256) {
      showStatus("ROM incompatible. Choisis Super Mario Bros. 2 (USA) (Rev 1) avec l’en-tête NES 2.0 et le SHA-256 indiqué.", "error");
      return;
    }

    showStatus("Chargement du patch Mario 2 à 4 joueurs…");
    const response = await fetchDistributionFile(`./${manifest.patch.name}`, "Le patch est indisponible.");
    const patch = await response.arrayBuffer();
    if (patch.byteLength !== manifest.patch.size || await sha256(patch) !== manifest.patch.sha256) {
      throw new Error("L’empreinte du patch diffère de celle attendue.");
    }
    showStatus("Conversion de ta ROM…");
    // SHA-256 validates all output bytes, including the VCDIFF windows.
    const output = VCDIFF.fromFile(new BinFile(patch)).apply(new BinFile(original), false)._u8array;
    if (output.byteLength !== manifest.output.size || await sha256(output) !== manifest.output.sha256) {
      throw new Error("Le SHA-256 de la ROM convertie diffère de celui attendu.");
    }
    download.href = URL.createObjectURL(new Blob([output], { type: "application/octet-stream" }));
    download.hidden = false;
    showStatus("Mario2_4P.nes est vérifiée et prête à télécharger.", "success");
  } catch (error) {
    showStatus(`La conversion a échoué. ${error.message}`, "error");
  } finally {
    busy = false;
    choose.disabled = false;
    dropZone.removeAttribute("aria-busy");
  }
}

if (globalThis.crypto?.subtle) {
  choose.disabled = false;
  choose.addEventListener("click", () => input.click());
  input.addEventListener("change", () => {
    void convert(Array.from(input.files));
    input.value = "";
  });
} else {
  showStatus("Ouvre le patcher en HTTPS ou sur localhost pour vérifier ta ROM.", "error");
}

for (const eventType of ["dragenter", "dragover", "dragleave", "drop"]) {
  dropZone.addEventListener(eventType, (event) => {
    event.preventDefault();
    const hovering = event.type === "dragenter" || event.type === "dragover";
    dropZone.classList.toggle("dragging", hovering);
    if (event.type === "drop") void convert(event.dataTransfer.files);
  });
}
