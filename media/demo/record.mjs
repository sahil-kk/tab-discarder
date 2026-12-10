// Renders scene.html frame by frame with headless Chrome (via the DevTools
// protocol, no npm packages) and encodes the frames to MP4 with ffmpeg.
//   node record.mjs [fps] [outfile]
import { spawn, execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const FPS = Number(process.argv[2] || 30);
const OUT = resolve(process.argv[3] || "tab-discarder-demo.mp4");
const CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const PORT = 9333;
const scene = "file://" + resolve(new URL(".", import.meta.url).pathname, "scene.html");

const profile = mkdtempSync(join(tmpdir(), "td-rec-profile-"));
const frames = mkdtempSync(join(tmpdir(), "td-rec-frames-"));
const chrome = spawn(CHROME, [
  "--headless=new", `--remote-debugging-port=${PORT}`, `--user-data-dir=${profile}`,
  "--window-size=1920,1080", "--hide-scrollbars", "--force-color-profile=srgb",
  "--no-first-run", "--no-default-browser-check", "about:blank",
], { stdio: "ignore" });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let target;
for (let i = 0; i < 50 && !target; i++) {
  try {
    const list = await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json();
    target = list.find((t) => t.type === "page");
  } catch { await sleep(200); }
}
if (!target) throw new Error("Chrome did not start");

const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((r) => (ws.onopen = r));
let nextId = 1;
const pending = new Map();
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
};
const send = (method, params = {}) => new Promise((res, rej) => {
  const id = nextId++;
  pending.set(id, (m) => (m.error ? rej(new Error(m.error.message)) : res(m.result)));
  ws.send(JSON.stringify({ id, method, params }));
});

await send("Emulation.setDeviceMetricsOverride", { width: 1920, height: 1080, deviceScaleFactor: 1, mobile: false });
await send("Page.enable");
await send("Page.navigate", { url: scene });
await sleep(1500);
const dur = (await send("Runtime.evaluate", { expression: "window.DURATION", returnByValue: true })).result.value;

// Preview mode: STILLS="1,4.5,9" writes just those moments as PNGs to STILLS_DIR.
if (process.env.STILLS) {
  for (const t of process.env.STILLS.split(",").map(Number)) {
    await send("Runtime.evaluate", { expression: `render(${t})`, returnByValue: true });
    const { data } = await send("Page.captureScreenshot", { format: "png" });
    writeFileSync(join(process.env.STILLS_DIR, `still-${t}.png`), Buffer.from(data, "base64"));
  }
  ws.close(); chrome.kill();
  await sleep(800);
  try { rmSync(profile, { recursive: true, force: true }); } catch {}
  process.exit(0);
}

const total = Math.round(dur * FPS);
const started = Date.now();
for (let f = 0; f < total; f++) {
  const t = f / FPS;
  await send("Runtime.evaluate", { expression: `render(${t})`, returnByValue: true });
  const { data } = await send("Page.captureScreenshot", { format: "png", captureBeyondViewport: false });
  writeFileSync(join(frames, `f${String(f).padStart(5, "0")}.png`), Buffer.from(data, "base64"));
  if (f % 60 === 0) process.stdout.write(`frame ${f}/${total} (${((Date.now() - started) / 1000).toFixed(0)}s)\n`);
}
ws.close();
chrome.kill();

execFileSync("ffmpeg", [
  "-y", "-loglevel", "error", "-framerate", String(FPS), "-i", join(frames, "f%05d.png"),
  "-c:v", "libx264", "-preset", "slow", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart", OUT,
], { stdio: "inherit" });
rmSync(frames, { recursive: true, force: true });
await sleep(800);
try { rmSync(profile, { recursive: true, force: true }); } catch {}
console.log("Wrote", OUT);
