'use strict';
/**
 * Tests fuer den Detection-Kern. Laeuft ohne Zusatzabhaengigkeiten:
 *   node --test drone-guardian/test/
 */
const test = require('node:test');
const assert = require('node:assert');
const path = require('node:path');

const core = require(path.join(__dirname, '..', 'core', 'detection-core.js'));
const { distanceFromBox, estimateDistance, fuseDistances, AntiCrashController, AlertLevel,
        buildVisionPrompt, parseVisionResponse, corridorRect } = core;

const PROFILE = require(path.join(__dirname, '..', 'shared', 'drone-profile.json'));

test('distanceFromBox: Pinhole-Modell rechnet die erwartete Distanz', () => {
  // 1080p, vFOV 44.3 Grad -> f_px ~ 1327
  const d = distanceFromBox(1080, 44.3, 100, 1.7);
  assert.ok(Math.abs(d - 22.6) < 0.5, `erwartet ~22.6 m, war ${d}`);
});

test('distanceFromBox: laengere Objekte sind weiter weg bei gleicher Bildhoehe', () => {
  const kurz = distanceFromBox(1080, 44.3, 100, 1.0);
  const lang = distanceFromBox(1080, 44.3, 100, 2.0);
  assert.ok(lang > kurz * 1.9);
});

test('distanceFromBox: unbrauchbare Eingaben ergeben NaN statt 0', () => {
  assert.ok(Number.isNaN(distanceFromBox(0, 44.3, 100, 1.7)));
  assert.ok(Number.isNaN(distanceFromBox(1080, 44.3, 0, 1.7)));
  assert.ok(Number.isNaN(distanceFromBox(1080, 44.3, 100, -1)));
  assert.ok(Number.isNaN(distanceFromBox(1080, 0, 100, 1.7)));
});

test('estimateDistance: klemmt auf Min/Max des Profils', () => {
  const base = {
    frameWidthPx: 1920, frameHeightPx: 1080,
    vFovDeg: PROFILE.camera.aspectFov['16:9'].vFovDeg,
    minM: 0.5, maxM: 200,
  };
  // Extrem kleines Objekt -> rechnerisch unter dem Minimum -> geklemmt.
  const nah = estimateDistance({ top: 0, left: 0, width: 50, height: 900 },
    { ...base, realHeightM: 0.05 });
  assert.equal(nah, 0.5, 'sehr nahes Objekt wird auf Minimum geklemmt');

  // Extrem kleines Bildobjekt -> rechnerisch ueber dem Maximum -> geklemmt.
  const weit = estimateDistance({ top: 0, left: 0, width: 2, height: 1 },
    { ...base, realHeightM: 1.7 });
  assert.equal(weit, 200, 'sehr fernes Objekt wird auf Maximum geklemmt');
});

test('estimateDistance: nutzt die Prior-Groessen des Objekttyps', () => {
  const vFov = PROFILE.camera.aspectFov['16:9'].vFovDeg;
  const box = { top: 100, left: 100, width: 60, height: 120 };
  const opts = { frameWidthPx: 1920, frameHeightPx: 1080, vFovDeg: vFov };
  const person = estimateDistance(box, { ...opts, realHeightM: PROFILE.objectSizePriorsM.person });
  const truck = estimateDistance(box, { ...opts, realHeightM: PROFILE.objectSizePriorsM.truck });
  const car = estimateDistance(box, { ...opts, realHeightM: PROFILE.objectSizePriorsM.car });
  assert.ok(truck > person, 'gleiche Bildhoehe: ein Lastwagen ist weiter weg als eine Person');
  assert.ok(person > car, 'gleiche Bildhoehe: eine Person ist naeher als ein Auto');
});

test('fuseDistances: ohne Quellen kommt null', () => {
  assert.equal(fuseDistances(null, null), null);
  assert.equal(fuseDistances({ distanceM: NaN }, null), null);
});

test('fuseDistances: bei Aehnlichkeit gewinnt die verlaesslichere Quelle', () => {
  const r = fuseDistances({ distanceM: 10, confidence: 0.9 }, { distanceM: 11, confidence: 0.6 });
  assert.equal(r.source, 'local');
  assert.equal(r.distanceM, 10);
});

test('fuseDistances: bei starker Diskrepanz gewinnt die kleinere Distanz', () => {
  const r = fuseDistances({ distanceM: 30, confidence: 0.9 }, { distanceM: 8, confidence: 0.5 });
  assert.equal(r.distanceM, 8, 'im Zweifel die kleinere Distanz');
  assert.equal(r.source, 'llm');
  assert.ok(r.discrepancy > 0.4);
});

test('fuseDistances: nur LLM vorhanden funktioniert', () => {
  const r = fuseDistances(null, { distanceM: 4.2, confidence: 0.8 });
  assert.equal(r.distanceM, 4.2);
  assert.equal(r.source, 'llm');
});

test('AntiCrashController: klar -> warn -> kritisch', () => {
  const c = new AntiCrashController({ warnDistM: 12, criticalDistM: 6, criticalFrames: 1 });
  assert.equal(c.update(30).level, AlertLevel.CLEAR);
  assert.equal(c.update(10).level, AlertLevel.WARN);
  assert.equal(c.update(4).level, AlertLevel.CRITICAL);
});

test('AntiCrashController: bremst erst ab dem zweiten kritischen Frame', () => {
  const c = new AntiCrashController({ warnDistM: 12, criticalDistM: 6, criticalFrames: 2 });
  const first = c.update(3);
  assert.equal(first.level, AlertLevel.CRITICAL);
  assert.equal(first.braking, false, 'ein einzelner Frame bremst noch nicht');

  const second = c.update(3);
  assert.equal(second.braking, true, 'zweiter Frame loest die Bremse aus');
});

test('AntiCrashController: Hysterese verhindert Flackern an der Schwelle', () => {
  const c = new AntiCrashController({ warnDistM: 12, criticalDistM: 6, criticalFrames: 1, clearFactor: 1.25 });
  c.update(10); // WARN
  assert.equal(c.level, AlertLevel.WARN);
  // 12.1 m liegt nur knapp ueber der Schwelle -> bleibt WARN
  c.update(12.1);
  assert.equal(c.level, AlertLevel.WARN, 'Warnung bleibt bis 25 % ueber der Schwelle');
  // 15.2 m > 12 * 1.25 -> jetzt erst frei
  c.update(15.2);
  assert.equal(c.level, AlertLevel.CLEAR);
});

test('AntiCrashController: kritisch loest sich ueber die Stufe nach oben', () => {
  const c = new AntiCrashController({ warnDistM: 12, criticalDistM: 6, criticalFrames: 1, clearFactor: 1.25 });
  c.update(3);
  assert.equal(c.level, AlertLevel.CRITICAL);
  c.update(8); // > 6*1.25 = 7.5, aber < 12*1.25 = 15 -> WARN
  assert.equal(c.level, AlertLevel.WARN);
  c.update(16);
  assert.equal(c.level, AlertLevel.CLEAR);
});

test('AntiCrashController: fehlende Messung haelt Zustand und Bremse', () => {
  const c = new AntiCrashController({ warnDistM: 12, criticalDistM: 6, criticalFrames: 2 });
  c.update(3);
  c.update(3);
  assert.equal(c.braking, true);
  const r = c.update(null);
  assert.equal(r.level, AlertLevel.CRITICAL, 'Zustand bleibt erhalten');
  // Bremse bleibt aktiv: solange die Messung fehlt, ist nicht bewiesen,
  // dass der Weg frei ist. Die Drohne schwebt weiter, statt vorwaerts zu fliegen.
  assert.equal(r.braking, true, 'fehlende Messung darf die Bremse nicht loesen');

  // Nach der Luecke ist das Hindernis noch immer 3 m entfernt.
  // Die Bremse darf auch im naechsten Frame nicht kurz wegfallen.
  assert.equal(c.update(3).braking, true, 'Bremse bleibt nach der Luecke aktiv');
  assert.equal(c.update(3).braking, true, 'Bremse bleibt dauerhaft aktiv');
});

test('AntiCrashController: reset setzt alles zurueck', () => {
  const c = new AntiCrashController({ warnDistM: 12, criticalDistM: 6, criticalFrames: 1 });
  c.update(3);
  c.reset();
  assert.equal(c.level, AlertLevel.CLEAR);
  assert.equal(c.braking, false);
  assert.equal(c.lastDistanceM, null);
});

test('buildVisionPrompt: enthaelt Bildgroesse, Sichtfeld und JSON-Schema', () => {
  const p = buildVisionPrompt({
    frameWidthPx: 1920, frameHeightPx: 1080, hFovDeg: 71.9, vFovDeg: 44.3,
    localBoxes: [{ top: 10, left: 20, width: 30, height: 40 }],
  });
  assert.ok(p.includes('1920 x 1080'));
  assert.ok(p.includes('71.9'));
  assert.ok(p.includes('44.3'));
  assert.ok(p.includes('"distanceM"'));
  assert.ok(p.includes('Box (x=20, y=10'));
});

test('buildVisionPrompt: nennt den Fluchtweg, damit das LLM dasselbe prueft', () => {
  const p = buildVisionPrompt({
    frameWidthPx: 1920, frameHeightPx: 1080, hFovDeg: 71.9, vFovDeg: 44.3,
    localBoxes: [],
    corridor: { left: 384, top: 0, width: 1152, height: 540 },
  });
  assert.ok(p.includes('x=384, y=0, w=1152, h=540'), 'Fluchtweg-Rechteck muss im Prompt stehen');
  assert.ok(p.includes('Fluchtweg'));
});

test('corridorRect: waagerechte Kamera - der Boden vor der Drohne liegt unten', () => {
  // Horizont in der Bildmitte, der Boden davor fuellt das untere Bilddrittel.
  const c = corridorRect(0, 1920, 1080, 44.3);
  assert.ok(c.top >= 0.3 * 1080 && c.top <= 0.4 * 1080, `Horizont+Rand erwartet, war ${c.top}`);
  assert.equal(c.top + c.height, 1080, 'der Boden vor der Drohne reicht bis zum Bildrand');
});

test('corridorRect: Nadir - der Boden vor der Drohne liegt in der oberen Haelfte', () => {
  // Punkt unter der Drohne in der Bildmitte, der Boden davor darueber.
  const c = corridorRect(-90, 1920, 1080, 44.3);
  assert.equal(c.top, 0, 'im Nadir beginnt der Fluchtweg am oberen Bildrand');
  assert.equal(c.top + c.height, 540, 'im Nadir endet der Fluchtweg in der Bildmitte');
});

test('corridorRect: mittlere Neigung - der Boden vor der Drohne fuellt das ganze Bild', () => {
  const c = corridorRect(-30, 1920, 1080, 44.3);
  assert.equal(c.top, 0);
  assert.equal(c.top + c.height, 1080);
});

test('corridorRect: liegt immer im Bild und ist nie leer', () => {
  for (let pitch = 0; pitch >= -90; pitch -= 5) {
    const c = corridorRect(pitch, 1920, 1080, 44.3);
    assert.ok(c.width > 0 && c.height > 0, `Fluchtweg bei ${pitch} Grad ist leer`);
    assert.ok(c.left >= 0 && c.top >= 0, `Fluchtweg bei ${pitch} Grad ragt aus dem Bild`);
    assert.ok(c.left + c.width <= 1920 && c.top + c.height <= 1080,
      `Fluchtweg bei ${pitch} Grad ragt aus dem Bild`);
  }
});

test('corridorRect: nur der mittlere Bildteil ist Fluchtweg', () => {
  const c = corridorRect(-90, 1920, 1080, 44.3);
  assert.equal(c.left, 384, 'die seitlichen 20 % gehoeren nicht zum Fluchtweg');
  assert.ok(Math.abs(c.width - 1152) < 0.001, `Breite erwartet 1152, war ${c.width}`);
});

test('parseVisionResponse: parst sauberes JSON', () => {
  const r = parseVisionResponse(JSON.stringify({
    objects: [{ label: 'person', distanceM: 8.5, realHeightM: 1.7, confidence: 0.8, hazard: true, description: 'Person' }],
    hazard: true, summary: 'Person voraus',
  }));
  assert.equal(r.objects.length, 1);
  assert.equal(r.nearest.label, 'person');
  assert.equal(r.nearest.distanceM, 8.5);
  assert.equal(r.hazard, true);
  assert.equal(r.summary, 'Person voraus');
});

test('parseVisionResponse: vertragt Markdown-Codefences', () => {
  const r = parseVisionResponse('```json\n{"objects":[{"label":"tree","distanceM":5,"confidence":0.7}]}\n```');
  assert.ok(r);
  assert.equal(r.nearest.label, 'tree');
});

test('parseVisionResponse: vertragt Prosa vor dem JSON', () => {
  const r = parseVisionResponse('Hier ist die Analyse:\n{"objects":[{"label":"car","distanceM":12,"confidence":0.9}]} - fertig');
  assert.ok(r);
  assert.equal(r.nearest.label, 'car');
});

test('parseVisionResponse: muell wird verworfen statt zu crashen', () => {
  assert.equal(parseVisionResponse(null), null);
  assert.equal(parseVisionResponse(''), null);
  assert.equal(parseVisionResponse('kein json hier'), null);
  assert.equal(parseVisionResponse('{ kaputt'), null);
  assert.equal(parseVisionResponse('[1,2,3]'), null);
});

test('parseVisionResponse: Objekte ohne brauchbare Distanz werden verworfen', () => {
  const r = parseVisionResponse(JSON.stringify({
    objects: [
      { label: 'x', distanceM: 0 },
      { label: 'y', distanceM: -3 },
      { label: 'z', distanceM: 'weit weg' },
      { label: 'ok', distanceM: 9 },
    ],
  }));
  assert.equal(r.objects.length, 1);
  assert.equal(r.nearest.label, 'ok');
});

test('parseVisionResponse: confidence wird auf 0..1 geklemmt', () => {
  const r = parseVisionResponse(JSON.stringify({
    objects: [{ label: 'x', distanceM: 5, confidence: 4.2 }],
  }));
  assert.equal(r.objects[0].confidence, 1);
});

test('Drone-Profil: Schwellen sind konsistent (warn > critical > rth)', () => {
  const t = PROFILE.thresholds;
  assert.ok(t.warnDistM > t.criticalDistM);
  assert.ok(t.criticalDistM > t.rthDistM);
  assert.ok(t.minDistanceM < t.maxDistanceM);
});

test('Drone-Profil: jedes Objekt hat eine Prior-Groesse und eine Gefahrenklasse', () => {
  const priors = Object.keys(PROFILE.objectSizePriorsM).filter((k) => !k.startsWith('_'));
  assert.ok(priors.length > 10, 'Profil braucht mehrere Objektklassen');
  for (const key of priors) {
    assert.ok(PROFILE.objectSizePriorsM[key] > 0, `Groesse fuer ${key} fehlt`);
  }
  for (const key of PROFILE.hazardClasses.critical) {
    assert.ok(PROFILE.objectSizePriorsM[key] !== undefined, `Prior fuer ${key} fehlt`);
  }
  for (const key of PROFILE.hazardClasses.informational) {
    assert.ok(PROFILE.objectSizePriorsM[key] !== undefined, `Prior fuer ${key} fehlt`);
  }
});

test('Drone-Profil: Brennweite und Sichtfeld sind physikalisch plausibel', () => {
  const c = PROFILE.camera;
  assert.ok(c.focalLengthMm > 3 && c.focalLengthMm < 6);
  const fov16 = c.aspectFov['16:9'];
  const fov43 = c.aspectFov['4:3'];
  assert.ok(fov16.hFovDeg > 60 && fov16.hFovDeg < 90);
  assert.ok(fov16.vFovDeg < fov16.hFovDeg);
  assert.ok(fov43.vFovDeg > fov16.vFovDeg, '4:3 hat mehr vertikales Sichtfeld als 16:9');
});
