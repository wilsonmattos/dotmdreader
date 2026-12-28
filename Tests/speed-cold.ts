// Starts the real app with a 100 KB file, three times, and waits for its own log line "page shown".
import { writeFileSync, mkdtempSync } from "node:fs"; import { join } from "node:path"; import { tmpdir } from "node:os";
const app = process.argv[2], dir = mkdtempSync(join(tmpdir(), "dotmd-cold-")), times: number[] = [];
const text = "# Cold start\n\n" + Array.from({ length: 760 }, (_, i) => `## Section ${i}\n\nA paragraph for section ${i}, with enough words in it to look like a real document that somebody wrote.\n\n- one\n- two\n`).join("\n");
const log = Bun.spawn(["/usr/bin/log", "stream", "--style", "compact", "--predicate", 'subsystem == "com.rapidcrush.dotmdreader" AND category == "open"'], { stdout: "pipe", stderr: "ignore" }); let seen = 0;
(async () => { for await (const c of log.stdout) if (new TextDecoder().decode(c).includes("page shown")) seen = performance.now(); })(); await Bun.sleep(1200);
for (let i = 0; i < 3; i++) {
  const f = join(dir, `cold-${i}.md`); writeFileSync(f, text); seen = 0; const t = performance.now();
  Bun.spawnSync(["open", "-g", "-n", "-a", app, f, "--args", "-ApplePersistenceIgnoreState", "YES"]);
  while (!seen && performance.now() - t < 8000) await Bun.sleep(5); times.push(seen ? Math.round(seen - t) : 9999);
  const pid = Bun.spawnSync(["pgrep", "-nf", app + "/Contents/MacOS/dotMD Reader"]).stdout.toString().trim(); if (pid) process.kill(+pid, "SIGTERM"); await Bun.sleep(700);
}
log.kill(); const m = [...times].sort((a, b) => a - b)[1], ok = m <= 1000;
console.log(`${ok ? "PASS" : "FAIL"} speed-cold: ${times.join(", ")} ms for ${Math.round(text.length / 1000)} KB, starting the app included`); process.exit(ok ? 0 : 1);
