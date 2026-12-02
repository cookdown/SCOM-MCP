import { readFile } from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";

const [manifestFile, resolverModule] = process.argv.slice(2);
const { getMcpConfigForManifest } = await import(pathToFileURL(path.resolve(resolverModule)));
const manifest = JSON.parse((await readFile(manifestFile, "utf8")).replace(/^\uFEFF/, ""));
const defaultOptions = { management_server: "127.0.0.1" };
const scenarios = [
  { name: "defaults", userConfig: defaultOptions, writes: false, warehouseOff: false },
  ...[false, true].flatMap(writes => [false, true].map(warehouseOff => ({
    name: `writes ${writes}, warehouse disabled ${warehouseOff}`,
    userConfig: { ...defaultOptions, enable_writes: writes, disable_data_warehouse: warehouseOff },
    writes,
    warehouseOff,
  }))),
];

const contexts = [];
for (const { name, userConfig, writes, warehouseOff } of scenarios) {
  const config = await getMcpConfigForManifest({
    manifest,
    extensionPath: path.dirname(path.resolve(manifestFile)),
    systemDirs: {},
    userConfig,
    pathSeparator: path.sep,
  });
  contexts.push({ name, config, writes, warehouseOff });
}

process.stdout.write(JSON.stringify({ entryPoint: manifest.server.entry_point, contexts }));
