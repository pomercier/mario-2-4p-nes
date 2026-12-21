'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { webcrypto } = require('node:crypto');

const root = path.resolve(__dirname, '../..');
const docs = path.join(root, 'docs');
const bytes = (filename) => Uint8Array.from(fs.readFileSync(filename)).buffer;
const manifest = JSON.parse(fs.readFileSync(path.join(docs, 'release-manifest.json')));
const elements = {};
for (const id of ['rom-file', 'choose', 'drop-zone', 'status', 'download']) {
  elements[id] = {
    hidden: true, dataset: {}, classList: { toggle() {} },
    setAttribute() {}, removeAttribute() {}, hasAttribute() { return false; },
    addEventListener() {}, click() {},
  };
}
let output;
const context = vm.createContext({
  ArrayBuffer, Uint8Array, DataView, Blob,
  document: { querySelector: (selector) => elements[selector.slice(1)] },
  crypto: webcrypto,
  URL: { createObjectURL(blob) { output = blob; return 'blob:verified'; }, revokeObjectURL() {} },
  fetch: async (url) => ({
    ok: true, json: async () => manifest, arrayBuffer: async () => bytes(path.join(docs, url.slice(2))),
  }),
});
for (const file of ['vendor/rom-patcher/BinFile.js', 'vendor/rom-patcher/RomPatcher.format.vcdiff.js', 'patcher.js']) {
  vm.runInContext(fs.readFileSync(path.join(docs, file), 'utf8'), context);
}

async function run(input) {
  context.files = [{ size: input.byteLength, arrayBuffer: async () => input }];
  await vm.runInContext('convert(files)', context);
}

(async () => {
  const original = bytes(path.join(root, manifest.original.name));
  await run(original);
  assert.equal(elements.status.dataset.state, 'success', elements.status.textContent);
  assert.deepEqual(Buffer.from(await output.arrayBuffer()), fs.readFileSync(path.join(root, 'roms/smb2_4p.nes')));
  const altered = original.slice(0);
  new Uint8Array(altered)[23] ^= 1;
  await run(altered);
  assert.equal(elements.status.dataset.state, 'error');
  assert.equal(elements.download.hidden, true);
  console.log('Verified byte-identical conversion and same-size corrupt input rejection.');
})().catch((error) => { console.error(error); process.exitCode = 1; });
