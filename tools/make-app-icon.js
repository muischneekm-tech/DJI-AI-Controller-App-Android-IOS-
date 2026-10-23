#!/usr/bin/env node
/*
 * Erzeugt das App-Icon (1024x1024 PNG) fuer DroneGuard.
 *
 * Bewusst ohne Abhaengigkeiten: der PNG-Encoder steckt in Node selbst
 * (zlib) - kein sharp, kein imagemagick. Die Zeichnung laeuft ueber
 * Signed-Distance-Functions mit 3x3-Supersampling, dadurch sind die
 * Kanten sauber anti-aliased.
 *
 * Aufruf:
 *   node tools/make-app-icon.js
 */

'use strict';

const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const SIZE = 1024;
const SS = 3; // Supersampling-Faktor je Achse

// ---------------------------------------------------------------- PNG-Encoder

const CRC_TABLE = (() => {
  const table = new Int32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c;
  }
  return table;
})();

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const typeBuf = Buffer.from(type, 'ascii');
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([len, typeBuf, data, crc]);
}

function encodePng(width, height, rgba) {
  const sig = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; // Bit-Tiefe
  ihdr[9] = 2; // Farbtyp RGB - ohne Alpha-Kanal, wie es iOS-App-Icons verlangen
  ihdr[10] = 0; // Kompression
  ihdr[11] = 0; // Filter
  ihdr[12] = 0; // Interlace

  // Rohe Scanlines, jede mit Filter-Byte 0 (None).
  const stride = width * 3;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (stride + 1)] = 0;
    rgba.copy(raw, y * (stride + 1) + 1, y * stride, (y + 1) * stride);
  }

  return Buffer.concat([
    sig,
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// ---------------------------------------------------------------- Geometrie

function sdCircle(px, py, cx, cy, r) {
  return Math.hypot(px - cx, py - cy) - r;
}

function sdRoundRect(px, py, cx, cy, hw, hh, r, angle) {
  const dx = px - cx;
  const dy = py - cy;
  const cos = Math.cos(-angle);
  const sin = Math.sin(-angle);
  const lx = dx * cos - dy * sin;
  const ly = dx * sin + dy * cos;
  const qx = Math.abs(lx) - (hw - r);
  const qy = Math.abs(ly) - (hh - r);
  const ox = Math.max(qx, 0);
  const oy = Math.max(qy, 0);
  return Math.hypot(ox, oy) + Math.min(Math.max(qx, qy), 0) - r;
}

function sdRing(px, py, cx, cy, r, halfWidth) {
  return Math.abs(Math.hypot(px - cx, py - cy) - r) - halfWidth;
}

// ---------------------------------------------------------------- Farben

function mix(a, b, t) {
  return [
    a[0] + (b[0] - a[0]) * t,
    a[1] + (b[1] - a[1]) * t,
    a[2] + (b[2] - a[2]) * t,
  ];
}

const BG_TOP = [10, 18, 32];
const BG_BOTTOM = [19, 28, 46];
const TEAL = [46, 230, 200];
const BODY = [234, 246, 255];
const ARM = [42, 53, 80];

// Rotor-Positionen (Quadcopter von oben).
const ROTORS = [
  [302, 302],
  [722, 302],
  [302, 722],
  [722, 722],
];

/**
 * Farbe eines Punktes. Schichten werden von hinten nach vorn gemischt.
 */
function sample(px, py) {
  // Hintergrund mit vertikalem Verlauf.
  let color = mix(BG_TOP, BG_BOTTOM, py / SIZE);

  // Weicher Lichtkegel in der Mitte.
  const glow = Math.max(0, 1 - Math.hypot(px - 512, py - 512) / 430);
  color = mix(color, TEAL, glow * glow * 0.16);

  // Arme: verbinden die Mitte mit den Rotoren.
  for (const [rx, ry] of ROTORS) {
    const angle = Math.atan2(ry - 512, rx - 512);
    const mid = [512 + (rx - 512) / 2, 512 + (ry - 512) / 2];
    const d = sdRoundRect(px, py, mid[0], mid[1], 128, 23, 23, angle);
    color = mix(color, ARM, coverage(d, 1.5));
  }

  // Rotor-Ringe.
  for (const [rx, ry] of ROTORS) {
    const d = sdRing(px, py, rx, ry, 104, 13);
    color = mix(color, TEAL, coverage(d, 1.5));
    // Dunkler Innenraum des Rotors.
    const inner = sdCircle(px, py, rx, ry, 91);
    color = mix(color, BG_BOTTOM, coverage(inner, 1.5));
  }

  // Rumpf.
  const body = sdRoundRect(px, py, 512, 512, 128, 128, 62, Math.PI / 4);
  color = mix(color, BODY, coverage(body, 1.5));

  // Kameralinse in der Mitte.
  const lensRing = sdRing(px, py, 512, 512, 74, 12);
  color = mix(color, TEAL, coverage(lensRing, 1.5));
  const lens = sdCircle(px, py, 512, 512, 60);
  color = mix(color, [16, 26, 44], coverage(lens, 1.5));
  const pupil = sdCircle(px, py, 512, 512, 26);
  color = mix(color, TEAL, coverage(pupil, 1.5));

  return color;
}

/**
 * Deckungsgrad an einer Signed-Distance-Feld-Grenze (0 oder 1, weich am Rand).
 */
function coverage(d, softness) {
  if (d <= -softness) return 1;
  if (d >= softness) return 0;
  return 0.5 - d / (2 * softness);
}

// ---------------------------------------------------------------- Rasterung

function render() {
  const rgb = Buffer.alloc(SIZE * SIZE * 3);
  const step = 1 / SS;
  const offset = step / 2;

  for (let y = 0; y < SIZE; y++) {
    for (let x = 0; x < SIZE; x++) {
      let r = 0;
      let g = 0;
      let b = 0;
      for (let sy = 0; sy < SS; sy++) {
        for (let sx = 0; sx < SS; sx++) {
          const c = sample(x + sx * step + offset, y + sy * step + offset);
          r += c[0];
          g += c[1];
          b += c[2];
        }
      }
      const n = SS * SS;
      const i = (y * SIZE + x) * 3;
      rgb[i] = Math.round(Math.max(0, Math.min(255, r / n)));
      rgb[i + 1] = Math.round(Math.max(0, Math.min(255, g / n)));
      rgb[i + 2] = Math.round(Math.max(0, Math.min(255, b / n)));
    }
  }
  return rgb;
}

// ---------------------------------------------------------------- Ausgabe

const target = path.join(
  __dirname,
  '..',
  'ios',
  'DroneGuard',
  'Resources',
  'Assets.xcassets',
  'AppIcon.appiconset',
  'icon-1024.png'
);

fs.mkdirSync(path.dirname(target), { recursive: true });
const png = encodePng(SIZE, SIZE, render());
fs.writeFileSync(target, png);

process.stdout.write(`App-Icon geschrieben: ${target} (${png.length} Bytes)\n`);
