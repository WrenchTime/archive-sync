// Builds the OBDb index the WrenchTime app downloads, in the shape of the
// `public/data/matrix_data.json` OBDb's own obdb.community used to generate:
// one row per signal of every signalset. The repository is written whole in
// `make` with an empty `model`, which the app reads as that repository.
//
// Usage: bun obdb-matrix.ts <dir of <repo>.json signalsets> <output file>

import { Glob } from "bun";

const [inDir, outPath] = Bun.argv.slice(2);

const files = [...new Glob("*.json").scanSync(inDir)].sort();
const rows: { make: string; model: string; id: string; name: string }[] = [];
let repos = 0;
for (const file of files) {
    const repo = file.slice(0, -".json".length);
    let signalset: any;
    try {
        signalset = await Bun.file(`${inDir}/${file}`).json();
    } catch {
        console.log(`  warning: ${repo} did not parse, skipped`);
        continue;
    }
    const before = rows.length;
    for (const command of signalset?.commands ?? []) {
        for (const signal of command?.signals ?? []) {
            rows.push({ make: repo, model: "", id: String(signal?.id ?? ""), name: String(signal?.name ?? "") });
        }
    }
    if (rows.length > before) repos++;
}

await Bun.write(outPath, JSON.stringify(rows) + "\n");
console.log(`Wrote ${outPath}: ${rows.length} signals in ${repos} repositories`);
