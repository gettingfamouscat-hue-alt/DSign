import { createHash } from "node:crypto";
import { copyFile, mkdir, writeFile } from "node:fs/promises";

const release = "https://github.com/gettingfamouscat-hue-alt/DSign/releases/download/v2.10.0-dsign.2/DSign.ipa";
const expectedHash = "8722ab1cd04ab3b5a625054e44f61a0e8b406f420c46fdbbbeab98e7562048dc";
const response = await fetch(release, { signal: AbortSignal.timeout(120000) });
if (!response.ok) throw new Error(`IPA download returned HTTP ${response.status}`);
const ipa = Buffer.from(await response.arrayBuffer());
if (createHash("sha256").update(ipa).digest("hex") !== expectedHash) {
  throw new Error("Downloaded IPA differs from the pinned release");
}
await mkdir("dist", { recursive: true });
await writeFile("dist/DSign.ipa", ipa);
for (const file of ["index.html", "style.css", "preview.js"]) {
  await copyFile(file, `dist/${file}`);
}
