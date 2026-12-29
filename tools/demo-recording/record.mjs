// Records the demo loop: drives the real viewer over the shop example in a
// headless browser, one frame at a time, and encodes the frames.
//
//   node record.mjs --site <dir> --out <dir>   record and encode (make recording)
//   node record.mjs --site <dir> --check       play the storyboard only: no
//                                              frames kept, no ffmpeg (CI)
//
// --frames <dir> keeps the frames and their SHA256SUMS there. The browser never
// runs in real time (see clock.js), so two runs give the same frames.
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

const WIDTH = 1280, HEIGHT = 800, FPS = 30;
// The arrows' dashes flow with periods of 0.8 s and 1.2 s: the length must be
// a multiple of 2.4 s for them to join up at the loop.
const SECONDS = 14.4;
const MAX_BYTES = 2_000_000;

const BROWSER_ARGS = [
  // software rendering: the same pixels whatever the graphics card
  '--disable-gpu', '--force-color-profile=srgb',
  // Draw every frame completely before it is shown and never patch an older
  // drawing. Otherwise a few edge pixels depend on how busy the machine is.
  '--disable-partial-raster', '--run-all-compositor-stages-before-draw', '--disable-new-content-rendering-timeout',
  '--disable-checker-imaging', '--disable-threaded-animation', '--disable-threaded-scrolling',
];

function fail(message) {
  console.error(`demo recording: ${message}`);
  process.exit(1);
}

// ------------------------------------------------------------- storyboard
// Times are seconds from the start of the loop. `until` holds the picture up
// to that moment and fails when the steps before it already took longer.
async function storyboard({ until, move, click, type, press, expect }) {
  const block = '#viewport .slot[data-id="orders-api"]';
  const zone = '#viewport .zone[data-id="orders-api"]';
  const crumb = '#crumbs button:first-child';

  // a block opens into the next level, and the breadcrumb leads back
  await until(0.7);
  await move(`${block} .title`, 0.8);
  await until(1.7);
  await click();
  await until(2.9);
  await expect('#viewport .slot[data-id="order-service"]', 'the Orders API slide');
  await move(crumb, 0.8);
  await until(4.0);
  await click();

  // the same block expands in place
  await until(5.1);
  await expect(block, 'the platform slide');
  await move(`${block} button[aria-label^="Expand "]`, 0.6);
  await until(5.9);
  await click();
  await until(7.1);
  await expect(`${zone} .slot[data-id="order-service"]`, 'Orders API expanded in place');

  // search jumps to a block
  await move('#q', 0.6);
  await click();
  await until(8.0);
  await type('outbox', 0.1);
  await until(9.0);
  await expect('#search-results [role="option"][aria-selected="true"]', 'a search result');
  await press('Enter');
  await until(10.4);
  await expect('#viewport .slot.spot[data-id="outbox-relay"]', 'the found block, picked out');
  await move(crumb, 0.8);
  await until(11.5);
  // empty the search box, as it was at the start
  await press('/', 'Escape', 'Escape');
  await click();

  // and back to the first frame
  await until(12.6);
  await move(`${zone} button[aria-label^="Collapse "]`, 0.4);
  await click();
  await move(null, 0.8);
  await until(SECONDS);
  await expect(block, 'the platform slide');
}

// ------------------------------------------------------------------ player
const ease = (t) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);

async function play(page, onFrame) {
  const total = Math.round(SECONDS * FPS);
  const home = { x: WIDTH * 0.3, y: HEIGHT * 0.85 };
  let at = home, frame = 0;

  // The mouse event is repeated even when the pointer rests: the browser then
  // works out what is under it now, not at a moment of its own choosing.
  const step = async () => {
    await page.mouse.move(at.x, at.y);
    await page.evaluate((ms) => window.__tick(ms), 1000 / FPS);
  };
  const next = async () => {
    await step();
    frame++;
    await onFrame(frame);
  };
  const find = async (selector, what) => {
    const found = page.locator(selector);
    const n = await found.count();
    if (n !== 1 || !(await found.isVisible())) {
      throw new Error(`at ${(frame / FPS).toFixed(1)} s: expected ${what || 'one element'} (${selector}), found ${n}. ` +
        'If the viewer changed on purpose, update the storyboard in tools/demo-recording/record.mjs.');
    }
    return found;
  };

  // the frame before the first one; the loop begins where this leaves off
  await step();
  await onFrame(0);

  await storyboard({
    async until(seconds) {
      const end = Math.round(seconds * FPS);
      if (frame > end) throw new Error(`the storyboard is late: ${(frame / FPS).toFixed(2)} s, wanted ${seconds} s`);
      while (frame < end) await next();
    },
    async move(selector, seconds) {
      const from = at, n = Math.round(seconds * FPS);
      let to = home;
      if (selector) {
        const box = await (await find(selector)).boundingBox();
        to = { x: box.x + Math.min(box.width / 2, 60), y: box.y + box.height / 2 };
      }
      // a slightly bowed path, like a hand's
      const bow = 0.06;
      for (let i = 1; i <= n; i++) {
        const u = ease(i / n), side = Math.sin(Math.PI * u) * bow;
        at = {
          x: from.x + (to.x - from.x) * u - (to.y - from.y) * side,
          y: from.y + (to.y - from.y) * u + (to.x - from.x) * side,
        };
        await next();
      }
    },
    async click() {
      await page.mouse.down();
      await page.mouse.up();
    },
    async type(text, seconds) {
      for (const key of text) {
        await page.keyboard.press(key);
        for (let i = 0; i < Math.round(seconds * FPS); i++) await next();
      }
    },
    async press(...keys) {
      for (const key of keys) await page.keyboard.press(key);
    },
    expect: find,
  });
  if (frame !== total) throw new Error(`the storyboard has ${frame} frames, expected ${total}`);
}

// ----------------------------------------------------------------- browser
async function openViewer(site) {
  let chromium;
  try {
    ({ chromium } = await import('playwright-core'));
  } catch {
    fail('playwright-core is not installed. Run: make recording-tools');
  }
  let browser;
  try {
    browser = await chromium.launch({ args: BROWSER_ARGS });
  } catch (err) {
    fail(`the headless browser does not start. Run: make recording-tools\n${err.message}`);
  }
  const page = await browser.newPage({
    viewport: { width: WIDTH, height: HEIGHT },
    deviceScaleFactor: 1,
    colorScheme: 'dark',
    reducedMotion: 'no-preference',
    locale: 'en-US',
  });
  const errors = [];
  page.on('pageerror', (err) => errors.push(err.message));
  await page.addInitScript({ path: fileURLToPath(new URL('clock.js', import.meta.url)) });
  // a headless browser draws no cursor: turn on the viewer's own arrow
  await page.addInitScript(() => {
    localStorage.setItem('slidive.pointer', JSON.stringify({ style: 'arrow', last: 'arrow', scale: 0.8 }));
  });
  // Stops the browser's own animation clock. Without it a short transition
  // could run to its end in the real time between two ticks.
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Animation.enable');
  await cdp.send('Animation.setPlaybackRate', { playbackRate: 0 });
  await page.goto(pathToFileURL(join(site, 'index.html')).href);
  // The browser picks a font size for text in an SVG (the labels of the arrows)
  // from the scale of the slide, and in the middle of a flight the choice
  // depends on real time. With this setting it always scales the same outlines.
  await page.addStyleTag({ content: 'svg text { text-rendering: geometricPrecision; }' });
  return { browser, page, cdp, errors };
}

// A layer in motion is drawn once and stretched for a few frames; when it is
// drawn anew depends on real time. A change of the pixel ratio and back throws
// every drawing away, so each picture is made from scratch, independent of the
// ones before it. It is final when the next one is the same.
async function shoot(page, cdp) {
  for (const deviceScaleFactor of [2, 1]) {
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: WIDTH, height: HEIGHT, mobile: false, deviceScaleFactor });
    await page.evaluate((ratio) => window.__drawnAt(ratio), deviceScaleFactor);
  }
  let png = await page.screenshot();
  for (let i = 0; i < 10; i++) {
    const again = await page.screenshot();
    if (again.equals(png)) return png;
    png = again;
  }
  throw new Error('the picture does not come to rest although the clock is stopped');
}

// ---------------------------------------------------------------- encoding
function encode(frames, out) {
  const input = ['-framerate', String(FPS), '-i', join(frames, '%04d.png')];
  const yuv = 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p';
  const tags = ['-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-color_range', 'tv'];
  const plain = ['-an', '-map_metadata', '-1', '-fflags', '+bitexact', '-flags:v', '+bitexact'];
  const jobs = {
    // GitHub shows no video from a repository in a README, but it does show this
    'demo.webp': ['-vf', 'fps=15,scale=960:-1:flags=lanczos', '-c:v', 'libwebp_anim', '-lossless', '0', '-quality', '70',
      '-compression_level', '6', '-loop', '0'],
    'demo.webm': ['-vf', yuv, '-c:v', 'libvpx-vp9', '-crf', '36', '-b:v', '0', '-deadline', 'good', '-cpu-used', '2',
      '-row-mt', '1', '-tile-columns', '2', '-threads', '8', '-g', '240', ...tags],
    'demo.mp4': ['-vf', yuv, '-c:v', 'libx264', '-preset', 'veryslow', '-crf', '25', ...tags, '-movflags', '+faststart'],
  };
  mkdirSync(out, { recursive: true });
  for (const [name, args] of Object.entries(jobs)) {
    const file = join(out, name);
    const run = spawnSync('ffmpeg', ['-hide_banner', '-loglevel', 'error', '-y', ...input, ...args, ...plain, file],
      { stdio: 'inherit' });
    if (run.status !== 0) fail(`ffmpeg could not write ${name}`);
  }
  copyFileSync(join(frames, '0000.png'), join(out, 'demo-poster.png'));
  for (const name of [...Object.keys(jobs), 'demo-poster.png']) {
    const { size } = statSync(join(out, name));
    console.log(`${join(out, name)}  ${(size / 1e6).toFixed(2)} MB`);
    if (size > MAX_BYTES) fail(`${name} is over ${MAX_BYTES / 1e6} MB`);
  }
}

// -------------------------------------------------------------------- main
const { values: opt } = parseArgs({
  options: {
    site: { type: 'string' }, out: { type: 'string' }, frames: { type: 'string' }, check: { type: 'boolean' },
  },
});
if (!opt.site || !(opt.check || opt.out || opt.frames)) fail('usage: record.mjs --site <dir> (--out <dir> | --frames <dir> | --check)');
const site = resolve(opt.site);
if (!existsSync(join(site, 'index.html'))) fail(`no index.html in ${site}. Run: make demo`);
if (opt.out && spawnSync('ffmpeg', ['-version']).status !== 0) {
  fail('ffmpeg is not on PATH. Install it (macOS: brew install ffmpeg, Debian/Ubuntu: apt install ffmpeg) ' +
    'or see https://ffmpeg.org/download.html');
}

const { browser, page, cdp, errors } = await openViewer(site);
const frames = opt.check ? null : opt.frames ? resolve(opt.frames) : mkdtempSync(join(tmpdir(), 'slidive-demo-'));
if (frames) mkdirSync(frames, { recursive: true });
const sums = [], last = Math.round(SECONDS * FPS);
try {
  // The first pass is a rehearsal. The browser places text a fraction of a
  // pixel differently on a slide it has just loaded and on one it came back
  // to, so only the second pass starts exactly as it ends.
  await play(page, () => {});
  await play(page, async (n) => {
    if (opt.check && n !== 0 && n !== last) return;
    const png = await shoot(page, cdp);
    sums.push(createHash('sha256').update(png).digest('hex'));
    if (frames) writeFileSync(join(frames, `${String(n).padStart(4, '0')}.png`), png);
  });
  if (errors.length) throw new Error(`the viewer raised errors:\n${errors.join('\n')}`);
  if (sums[0] !== sums.at(-1)) throw new Error('the last frame differs from the first, the loop would jump');
} catch (err) {
  await browser.close();
  fail(err.message);
}
const version = browser.version();
await browser.close();

if (opt.check) {
  console.log(`storyboard OK: ${last} frames, the last one matches the first (Chromium ${version})`);
} else {
  const list = sums.map((s, i) => `${s}  ${String(i).padStart(4, '0')}.png\n`).join('');
  writeFileSync(join(frames, 'SHA256SUMS'), list);
  console.log(`${sums.length} frames, Chromium ${version}, sequence sha256 ${createHash('sha256').update(list).digest('hex')}`);
  if (opt.out) encode(frames, resolve(opt.out));
  if (!opt.frames) rmSync(frames, { recursive: true });
}
