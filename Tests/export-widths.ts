// Opens an exported page alone in an empty folder, in headless Chrome without a network, at phone and desktop widths.
import { copyFileSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"; import { join, dirname } from "node:path"; import { tmpdir } from "node:os";
const dir = mkdtempSync(join(tmpdir(), "dotmd-export-")), prof = mkdtempSync(join(tmpdir(), "dotmd-chrome-")); copyFileSync(process.argv[2], join(dir, "page.html"));
const chrome = Bun.spawn(["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "--headless=new", "--no-sandbox", "--remote-debugging-port=0", "--user-data-dir=" + prof, "--hide-scrollbars", "--disable-extensions", "about:blank"], { stdout: "ignore", stderr: "ignore" });
const f = join(prof, "DevToolsActivePort"); for (let i = 0; i < 100 && !existsSync(f); i++) await Bun.sleep(100); await Bun.sleep(200); const port = readFileSync(f, "utf8").split("\n")[0], bad: string[] = [];
async function one(w: number, dark: boolean) {
  const t: any = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: "PUT" })).json(), ws = new WebSocket(t.webSocketDebuggerUrl); await new Promise((r) => ws.onopen = r); let id = 0; const wait = new Map<number, any>(), asked: string[] = [];
  ws.onmessage = (m) => { const d = JSON.parse(m.data as string); if (d.id) wait.get(d.id)?.(d.result ?? d.error); if (d.method === "Network.requestWillBeSent" && !/^(data:|file:.*page\.html$)/.test(d.params.request.url)) asked.push(d.params.request.url); };
  const send = (method: string, params: any = {}): Promise<any> => new Promise((r) => { wait.set(++id, r); ws.send(JSON.stringify({ id, method, params })); });
  await send("Page.enable"); await send("Network.enable"); await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: dark ? "dark" : "light" }] }); await send("Emulation.setDeviceMetricsOverride", { width: w, height: 900, deviceScaleFactor: 1.5, mobile: w < 500 });
  await send("Page.navigate", { url: "file://" + join(dir, "page.html") }); await Bun.sleep(900);
  const v = (await send("Runtime.evaluate", { returnByValue: true, expression: "({side:document.documentElement.scrollWidth-document.documentElement.clientWidth,broken:[...document.images].filter(i=>!i.naturalWidth).length})" })).result.value;
  if (v.side > 0) bad.push(`${w} px scrolls sideways by ${v.side}`); if (v.broken) bad.push(`${v.broken} pictures missing`); if (asked.length) bad.push(`asked for ${asked[0]}`);
  writeFileSync(join(dirname(process.argv[2]), `export-${w}${dark ? "-dark" : ""}.png`), Buffer.from((await send("Page.captureScreenshot", { format: "png" })).data, "base64")); ws.close();
}
try { await Promise.all([one(320, false), one(390, false), one(1280, false), one(1280, true)]); } finally { chrome.kill(); await chrome.exited; rmSync(prof, { recursive: true, force: true }); rmSync(dir, { recursive: true, force: true }); }
console.log(`${bad.length ? "FAIL" : "PASS"} export-widths: ${bad.length ? bad.join("; ") : "0 px sideways at 320, 390 and 1280, nothing asked for, all pictures there"}`); process.exit(bad.length ? 1 : 0);
