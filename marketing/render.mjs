// Renders video.html frame by frame with the system Chrome, then encodes with ffmpeg.
//   node render.mjs                 → ../assets/terminal-bar-demo.mp4 (with music.wav) and ../assets/demo.gif
//   node render.mjs --still 12.5    → still.png at t = 12.5 s (for checking a moment)
//   node render.mjs --social        → ../assets/social-preview.png from social.html
import { execFileSync } from 'node:child_process';
import { existsSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import puppeteer from 'puppeteer-core';

const here = dirname(fileURLToPath(import.meta.url));
const assets = join(here, '..', 'assets');
const CHROME = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const FPS = 30;
const args = process.argv.slice(2);

const browser = await puppeteer.launch({ executablePath: CHROME, headless: true, args: ['--allow-file-access-from-files'] });
const page = await browser.newPage();

async function open(file, width, height, scale) {
  await page.setViewport({ width, height, deviceScaleFactor: scale });
  await page.evaluateOnNewDocument(() => { window.__RENDER = true; });
  await page.goto(pathToFileURL(join(here, file)).href, { waitUntil: 'load' });
  await page.evaluate(() => window.ready);
}

try {
  if (args[0] === '--social') {
    await open('social.html', 1280, 640, 1);
    await page.screenshot({ path: join(assets, 'social-preview.png') });
    console.log('assets/social-preview.png');
  } else if (args[0] === '--still') {
    await open('video.html', 1280, 720, 1.5);
    await page.evaluate(t => window.seek(t), parseFloat(args[1] || '0'));
    await page.screenshot({ path: join(here, 'still.png') });
    console.log('marketing/still.png');
  } else {
    await open('video.html', 1280, 720, 1.5);
    const duration = await page.evaluate(() => window.DURATION);
    const dir = mkdtempSync(join(tmpdir(), 'tb-frames-'));
    const total = Math.round(duration * FPS);
    for (let i = 0; i < total; i++) {
      await page.evaluate(t => window.seek(t), i / FPS);
      await page.screenshot({ path: join(dir, `f${String(i).padStart(5, '0')}.png`) });
      if (i % 60 === 0) process.stdout.write(`\rframe ${i}/${total}`);
    }
    console.log(`\rframe ${total}/${total}`);
    await browser.close();

    const ff = a => execFileSync('ffmpeg', ['-loglevel', 'error', '-y', ...a], { stdio: 'inherit' });
    const input = ['-framerate', String(FPS), '-i', join(dir, 'f%05d.png')];
    // Soundtrack from music.mjs, normalized to -16 LUFS for web playback.
    const music = join(here, 'music.wav');
    if (!existsSync(music)) execFileSync('node', [join(here, 'music.mjs')], { stdio: 'inherit' });
    ff([...input, '-i', music, '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '18', '-preset', 'slow',
        '-af', 'loudnorm=I=-16:TP=-1.5:LRA=11', '-c:a', 'aac', '-b:a', '192k', '-ar', '48000', '-shortest',
        '-movflags', '+faststart', join(assets, 'terminal-bar-demo.mp4')]);
    // README GIF: the desktop part (no title cards), 960 px wide, 15 fps.
    const gifFilter = 'fps=15,scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=192:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle';
    ff(['-ss', '3.1', '-to', '19.9', ...input, '-vf', gifFilter, join(assets, 'demo.gif')]);
    rmSync(dir, { recursive: true, force: true });
    console.log('assets/terminal-bar-demo.mp4, assets/demo.gif');
  }
} finally {
  if (browser.connected) await browser.close();
}
