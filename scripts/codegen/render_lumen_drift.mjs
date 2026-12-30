// Rebuild the pinned masters from the nine supplied WebPs. Only this step
// requires ImageMagick 7. Normal builds consume the checked-in master PNGs.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

process.chdir(fileURLToPath(new URL('../..', import.meta.url)));
const source = 'assets/branding/source/';
const configPath = 'assets/branding/brand.json';
const config = JSON.parse(readFileSync(configPath, 'utf8'));
const digest = path => createHash('sha256').update(readFileSync(path)).digest('hex');
const magick = (args, input) => execFileSync('magick', args, {input, maxBuffer: 20 * 1024 ** 2});
const clamp = v => Math.max(0, Math.min(1, v));
const byte = v => Math.round(255 * clamp(v / 255));
const inputs = {};
const planes = new Map();
function original(id) {
  if (planes.has(id)) return planes.get(id);
  const path = source + 'originals/' + (id ? 'PleazyNG_' + id : 'Pleazyng') + '.webp';
  inputs[path] = digest(path);
  const pixels = magick([path, '-depth', '8', 'rgba:-']);
  const width = id ? 2048 : 1024;
  if (pixels.length !== width * width * 4) throw new Error('Unexpected source size ' + path);
  planes.set(id, pixels);
  return pixels;
}

function write(path, width, data, size = width) {
  const resize = size === width ? [] : ['-resize', size + 'x' + size];
  magick(['-size', width + 'x' + width, '-depth', '8', 'rgba:-', ...resize, '-strip', 'PNG32:' + path], data);
}

// The outer transparent padding belongs to the presentation canvas. Clip
// it once here, keeping all of the badge that crosses the circular border.
function tile(id, key, inset, size) {
  const pixels = original(id);
  const width = id ? 2048 : 1024;
  const edge = width - 2 * inset;
  const out = Buffer.alloc(edge * edge * 4);
  for (let y = 0; y < edge; y++) {
    const start = ((y + inset) * width + inset) * 4;
    pixels.copy(out, y * edge * 4, start, start + edge * 4);
  }
  for (let i = 0; i < out.length; i += 4) {
    // Ignore near-transparent WebP matte noise. Keep antialiased edges.
    out[i+3] = byte((out[i+3] - 22) * 255 / 211);
    if (!out[i+3]) out.fill(0, i, i + 4);
  }
  const path = source + key.replaceAll('_', '-') + '.png';
  write(path, edge, out, size);
  config.sources[key] = {path};
}

tile(8, 'square_dark', 200, 1254);
tile(1, 'square_light', 200, 1254);
tile(2, 'panel_dark', 200, 1024);
tile(4, 'panel_light', 200, 1024);
tile(5, 'circle_dark', 80, 1024);
tile(6, 'circle_light', 80, 1024);
tile(3, 'web_dark', 112, 1024);
tile(7, 'web_light', 112, 1024);
tile(0, 'tv_dark', 100, 824);

// The two plates contain the same registered artwork. Their RGB difference
// recovers the alpha of the original ribbon, including its interior cutout.
// Both colours inside the NG badge are opaque artwork, even the dark field.
function foreground(light, compact = false) {
  const darkPixels = original(8);
  const lightPixels = original(1);
  const width = compact ? 1200 : 1360;
  const out = Buffer.alloc(width * width * 4);
  for (let y = 0; y < width; y++) {
    const v = y + (compact ? 424 : 360);
    for (let x = 0; x < width; x++) {
      const u = x + (compact ? 456 : 368);
      const i = (v * 2048 + u) * 4;
      const j = (y * width + x) * 4;
      if (u >= 1250 && v >= 1350 && compact) continue;
      const difference = (lightPixels[i] - darkPixels[i]) +
        (lightPixels[i+1] - darkPixels[i+1]) + (lightPixels[i+2] - darkPixels[i+2]);
      const alpha = clamp((562 - difference) / 527);
      if (alpha < .08) continue;
      const plane = light ? lightPixels : darkPixels;
      for (let c = 0; c < 3; c++) {
        // Use the opposite plate as well to remove the fringe at the seam.
        const bg = light ? [239, 242, 249][c] : [30, 24, 66][c];
        out[j+c] = byte(bg + (plane[i+c] - bg) / alpha);
      }
      out[j+3] = byte(alpha * 255);
    }
  }
  return [width, out];
}

write(config.source, ...foreground(false));
write(source + 'pleazyng-symbol-master.png', ...foreground(false));
write(source + 'mark-light.png', ...foreground(true));
write(source + 'compact.png', ...foreground(false, true));

for (const appearance of ['dark', 'light']) {
  const light = appearance === 'light';
  const mark = light ? source + 'mark-light.png' : config.source;
  // Preserve the existing wordmark, tagline and publisher pixels on the right.
  const art = source + 'artwork-' + appearance + '.png';
  magick([art, '-fill', light ? '#f7f1e9' : '#071527', '-draw', 'rectangle 0,0 915,1079',
    '(', mark, '-resize', '720x720', ')', '-geometry', '+146+158', '-composite', '-strip', 'PNG24:' + art]);
}
config.source_sha256 = digest(config.source);
for (const master of Object.values(config.sources)) master.sha256 = digest(master.path);
writeFileSync(configPath, JSON.stringify(config, null, 2) + '\n');
const receipt = {
  schema: 3, product: 'Pleazyng', owner: 'SnapeTech', design: 'Lumen / Drift',
  source: 'Nine owner-supplied WebP icons', inputs,
  method: 'Trimmed original plates and derived registered foreground alpha from light and dark originals.',
  renderer: 'scripts/codegen/render_lumen_drift.mjs',
  output: source + 'pleazyng-symbol-master.png', output_sha256: config.source_sha256
};
receipt.renderer_sha256 = digest(receipt.renderer);
writeFileSync(source + 'pleazyng-provenance.json', JSON.stringify(receipt, null, 2) + '\n');
