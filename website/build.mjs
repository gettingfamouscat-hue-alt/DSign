import { createHash } from "node:crypto";
import { copyFile, mkdir, writeFile } from "node:fs/promises";

const release = "https://github.com/gettingfamouscat-hue-alt/DSign/releases/download/v3.0.2/DSign.ipa";
const expectedHash = "b8d12f459d973fb77f690aad21ec4ca6f2e9235177000f24f221ccf51271672e";
const response = await fetch(release, { signal: AbortSignal.timeout(120000) });
if (!response.ok) throw new Error(`IPA download returned HTTP ${response.status}`);
const ipa = Buffer.from(await response.arrayBuffer());
if (createHash("sha256").update(ipa).digest("hex") !== expectedHash) {
  throw new Error("Downloaded IPA differs from the pinned release");
}
await mkdir("dist", { recursive: true });
await writeFile("dist/DSign.ipa", ipa);
for (const file of ["index.html", "style.css", "preview.js", "dsign.png"]) {
  await copyFile(file, `dist/${file}`);
}
