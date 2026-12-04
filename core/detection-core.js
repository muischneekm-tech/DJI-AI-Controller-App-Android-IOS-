'use strict';
/**
 * Detection-Kern fuer den Anti-Crash.
 *
 * Diese Datei ist die *Referenzimplementierung* der Logik, die in
 * ios/DroneGuard/Core/DetectionCore.swift und
 * android/app/src/main/java/.../DetectionCore.kt 1:1 nachgebaut ist.
 *
 * Ablauf pro Video-Frame:
 *   1. Lokale Erkennung (Vision/ML Kit) liefert Bounding-Boxen.
 *   2. Daraus wird per Pinhole-Modell die Distanz geschaetzt.
 *   3. Das LLM (OpenRouter) verfeinert die Distanz semantisch.
 *   4. Beide Distanzen werden zu einer *sicheren* Distanz verschmolzen
 *      (im Zweifel die kleinere) und der Anti-Crash-Zustandsautomat
 *      entscheidet ueber Bremse/Schweben.
 *
 * Bewusst abhaengigkeitsfrei (kein require), damit dieselbe Datei
 * - in Node getestet werden kann (test/detection-core.test.js),
 * - als Blaupause fuer die Swift-/Kotlin-Ports dient.
 */

/** Sicherheitsrelevante Zustaende des Anti-Crash-Automaten. */
const AlertLevel = {
  CLEAR: 'clear',
  WARN: 'warn',
  CRITICAL: 'critical',
};

/**
 * Pinhole-Modell: Distanz eines Objekts aus seiner Bildhoehe.
 *
 *   f_px = (H_px / 2) / tan(vFov / 2)      - Brennweite in Pixeln
 *   d    = f_px * H_m / h_px                - Distanz in Metern
 *
 * @param {number} frameHeightPx  Bildhoehe des Frames in Pixeln
 * @param {number} vFovDeg        vertikales Sichtfeld in Grad
 * @param {number} boxHeightPx    Bildhoehe des Objekts in Pixeln
 * @param {number} realHeightM    reale Hoehe des Objekts in Metern
 * @returns {number} Distanz in Metern
 */
function distanceFromBox(frameHeightPx, vFovDeg, boxHeightPx, realHeightM) {
  if (!(frameHeightPx > 0) || !(vFovDeg > 0) || !(boxHeightPx > 0) || !(realHeightM > 0)) {
    return NaN;
  }
  const focalPx = (frameHeightPx / 2) / Math.tan((vFovDeg * Math.PI) / 360);
  return (focalPx * realHeightM) / boxHeightPx;
}

/**
 * Schaetzt die Distanz fuer einen Detektor-Treffer.
 * @param {object} box       {top,left,width,height} in Pixeln
 * @param {object} opts      {frameWidthPx, frameHeightPx, vFovDeg, realHeightM, minM, maxM}
 */
function estimateDistance(box, opts) {
  const { frameHeightPx, vFovDeg, realHeightM, minM = 0.5, maxM = 200 } = opts;
  const raw = distanceFromBox(frameHeightPx, vFovDeg, box.height, realHeightM);
  if (!Number.isFinite(raw)) return null;
  return Math.min(maxM, Math.max(minM, raw));
}

/**
 * Verschmilzt lokale und LLM-Distanz zu einer *sicheren* Distanz.
 *
 * Regel: Im Zweifel gewinnt die kleinere Distanz. Ein Objekt, das zu
 * weit weg eingeschuetzt wird, ist gefaehrlicher als eines, das zu nah
 * eingeschuetzt wird - im zweiten Fall bremst die Drohne nur unnoetig.
 *
 * @param {object|null} local  {distanceM, confidence}
 * @param {object|null} llm    {distanceM, confidence}
 */
function fuseDistances(local, llm) {
  const candidates = [];
  if (local && Number.isFinite(local.distanceM)) {
    candidates.push({ src: 'local', d: local.distanceM, c: local.confidence ?? 0.5 });
  }
  if (llm && Number.isFinite(llm.distanceM)) {
    candidates.push({ src: 'llm', d: llm.distanceM, c: llm.confidence ?? 0.5 });
  }
  if (!candidates.length) return null;

  // Mindestens 0.25, damit ein schlecht kalibriertes LLM nicht alles dominiert.
  const score = (x) => x.c * 0.75 + 0.25;
  const best = candidates.reduce((a, b) => (score(b) > score(a) ? b : a));
  const smallest = candidates.reduce((a, b) => (b.d < a.d ? b : a));

  // Diskrepanz > 40 % -> vorsichtige (kleinere) Distanz nehmen.
  const spread = candidates.length > 1
    ? Math.abs(candidates[0].d - candidates[1].d) / Math.max(candidates[0].d, candidates[1].d)
    : 0;
  const chosen = candidates.length > 1 && spread > 0.4 ? smallest : best;

  return {
    distanceM: chosen.d,
    source: chosen.src,
    localM: local && Number.isFinite(local.distanceM) ? local.distanceM : null,
    llmM: llm && Number.isFinite(llm.distanceM) ? llm.distanceM : null,
    discrepancy: candidates.length > 1 ? spread : 0,
  };
}

/**
 * Anti-Crash-Zustandsautomat mit Hysterese.
 *
 * Hysterese ist wichtig: ohne sie flackert der Alarm, sobald die
 * Distanzmessung um die Schwelle herumpendelt. Ein Wechsel von WARN
 * nach CLEAR braucht daher 25 % mehr Abstand als der Weg hinein.
 */
class AntiCrashController {
  /**
   * @param {object} thresholds
   *   warnDistM      - Pop-up-Warnung ab dieser Distanz
   *   criticalDistM  - Bremse + Schweben ab dieser Distanz
   *   clearFactor    - Faktor, um den sich Abstand zum Aufloesen erhoehen muss
   *   criticalFrames - so viele kritische Frames in Folge -> BRAND (Bremse)
   */
  constructor(thresholds) {
    this.t = {
      warnDistM: thresholds.warnDistM ?? 12,
      criticalDistM: thresholds.criticalDistM ?? 6,
      clearFactor: thresholds.clearFactor ?? 1.25,
      criticalFrames: thresholds.criticalFrames ?? 2,
    };
    this.level = AlertLevel.CLEAR;
    this.criticalStreak = 0;
    this.braking = false;
    this.lastDistanceM = null;
    this.lastReason = null;
  }

  /**
   * Feedet eine Distanzmessung ein.
   * @param {number|null} distanceM
   * @param {object} [meta] {label, source}
   * @returns {object} {level, braking, changed, reason, distanceM}
   */
  update(distanceM, meta = {}) {
    const prevLevel = this.level;
    const prevBraking = this.braking;

    if (!Number.isFinite(distanceM)) {
      // Keine Messung -> Zustand, Bremse UND Streak halten. Ein Reset des
      // Streaks wuerde nach der naechsten (weiterhin kritischen) Messung
      // die Bremse fuer einen Frame loesen, ohne dass der Weg frei ist.
      this.lastReason = 'keine Messung';
      return this._result(false, 'keine Messung');
    }

    this.lastDistanceM = distanceM;

    if (distanceM < this.t.criticalDistM) {
      this.criticalStreak += 1;
    } else {
      this.criticalStreak = 0;
    }

    // Aufloesen braucht mehr Abstand als das Ausloesen.
    if (this.level === AlertLevel.CLEAR) {
      if (distanceM < this.t.criticalDistM) this.level = AlertLevel.CRITICAL;
      else if (distanceM < this.t.warnDistM) this.level = AlertLevel.WARN;
    } else if (this.level === AlertLevel.WARN) {
      if (distanceM < this.t.criticalDistM) this.level = AlertLevel.CRITICAL;
      else if (distanceM > this.t.warnDistM * this.t.clearFactor) this.level = AlertLevel.CLEAR;
    } else if (this.level === AlertLevel.CRITICAL) {
      if (distanceM > this.t.criticalDistM * this.t.clearFactor) {
        this.level = distanceM < this.t.warnDistM * this.t.clearFactor ? AlertLevel.WARN : AlertLevel.CLEAR;
      }
    }

    // Bremse erst ab dem zweiten aufeinanderfolgenden kritischen Frame.
    // Ein einzelner Fehltreffer (z.B. Reflexion im Bild) soll nicht bremsen.
    const shouldBrake = this.level === AlertLevel.CRITICAL && this.criticalStreak >= this.t.criticalFrames;
    this.braking = shouldBrake;

    let reason = null;
    if (shouldBrake) {
      reason = `${meta.label || 'Hindernis'} ca. ${distanceM.toFixed(1)} m - Bremse aktiv`;
    } else if (this.level === AlertLevel.WARN) {
      reason = `${meta.label || 'Hindernis'} ca. ${distanceM.toFixed(1)} m`;
    }
    this.lastReason = reason;

    return this._result(this.level !== prevLevel, reason, prevBraking !== this.braking);
  }

  _result(levelChanged, reason, brakeChanged = false) {
    return {
      level: this.level,
      braking: this.braking,
      changed: levelChanged,
      brakeChanged,
      reason,
      distanceM: this.lastDistanceM,
    };
  }

  /** Setzt den Automaten zurueck (z.B. nach manuellem Uebernehmen). */
  reset() {
    this.level = AlertLevel.CLEAR;
    this.criticalStreak = 0;
    this.braking = false;
    this.lastDistanceM = null;
    this.lastReason = null;
  }
}

/**
 * Der Fluchtweg im Bild - der Bereich, in dem ein Hindernis die Drohne
 * treffen wuerde.
 *
 * Der Gimbal dreht die Kamera, und damit verschiebt sich der Boden vor der
 * Drohne im Bild. Der Zusammenhang:
 *
 *   - Der Bildpunkt, der dem Horizont entspricht (also der Flugrichtung),
 *     liegt um den Neigungswinkel `theta` *oberhalb* der Bildmitte.
 *   - Der Punkt direkt unter der Drohne (Nadir) liegt um `90 - theta`
 *     *unterhalb* der Bildmitte.
 *
 * Dazwischen - also zwischen Horizont und Nadir - liegt der Boden *vor* der
 * Drohne. Das ist der Fluchtweg.
 *
 * Beispiele (vertikales Sichtfeld 44.3 Grad):
 *   - theta =  0 Grad (Kamera waagerecht): Horizont in der Bildmitte, der
 *     Boden davor fuellt das untere Bilddrittel bis zur Mitte.
 *   - theta = 30 Grad: Horizont knapp ueber dem Bild, der Boden davor
 *     fuellt das ganze Bild.
 *   - theta = 90 Grad (Nadir): der Punkt unter der Drohne liegt in der
 *     Bildmitte, der Boden davor das obere Bilddrittel.
 *
 * Waagerecht ist zusaetzlich ein Rand ueber dem Horizont wichtig: dort
 * stehen weit entfernte Hindernisse, die spaeter einschlagen wuerden.
 *
 * @param {number} gimbalPitchDeg  Neigung des Gimbal, 0 = waagerecht, -90 = senkrecht
 * @param {number} frameWidthPx     Bildbreite in Pixeln
 * @param {number} frameHeightPx    Bildhoehe in Pixeln
 * @param {number} [vFovDeg]        vertikales Sichtfeld in Grad
 * @returns {object} {left, top, width, height} in Pixeln
 */
function corridorRect(gimbalPitchDeg, frameWidthPx, frameHeightPx, vFovDeg = 44.3) {
  const vFov = vFovDeg > 0 ? vFovDeg : 44.3;
  // Neigung nach unten in Grad, 0..90.
  const down = Math.min(90, Math.max(0, -gimbalPitchDeg));

  const horizonY = 0.5 - down / vFov;        // Bildzeile des Horizonts
  const nadirY = 0.5 + (90 - down) / vFov;   // Bildzeile des Punktes unter der Drohne

  // Rand ueber dem Horizont: dort stehen die weit entfernten Hindernisse.
  let top = Math.max(0, Math.min(1, horizonY - 0.15));
  let bottom = Math.max(0, Math.min(1, nadirY));
  if (bottom <= top) {
    // Sollte nicht vorkommen, aber ein leerer Fluchtweg waere gefaehrlich.
    top = 0.3;
    bottom = 0.7;
  }

  // Nur der mittlere Bildteil: seitlich davon liegt der Boden neben der
  // Flugrichtung, nicht in ihr.
  const left = 0.2;
  const right = 0.8;

  return {
    left: left * frameWidthPx,
    top: top * frameHeightPx,
    width: (right - left) * frameWidthPx,
    height: (bottom - top) * frameHeightPx,
  };
}

/**
 * Baut den Prompt fuer das LLM. Das LLM soll das Objekt *semantisch*
 * einordnen und eine Distanz schaetzen. Es kennt die echten Masse der
 * Objektklassen besser als ein generischer Detektor - aber es kann keine
 * Pixel messen, also ist seine Distanz immer eine grobe Schatzung.
 *
 * @param {object} ctx {frameWidthPx, frameHeightPx, vFovDeg, hFovDeg, localBoxes, corridor}
 */
function buildVisionPrompt(ctx) {
  const boxes = (ctx.localBoxes || [])
    .map((b, i) => {
      const cx = Math.round(b.left + b.width / 2);
      const cy = Math.round(b.top + b.height / 2);
      return `  ${i + 1}: Box (x=${Math.round(b.left)}, y=${Math.round(b.top)}, w=${Math.round(b.width)}, h=${Math.round(b.height)}) - Mitte bei (${cx}, ${cy})`;
    })
    .join('\n');

  const corridor = ctx.corridor
    ? `Der aktuelle Fluchtweg - der Bildbereich, in dem die Drohne gerade fliegt - ist das\n`
      + `   Rechteck x=${Math.round(ctx.corridor.left)}, y=${Math.round(ctx.corridor.top)}, `
      + `w=${Math.round(ctx.corridor.width)}, h=${Math.round(ctx.corridor.height)} (Ursprung oben links).`
    : 'Der Fluchtweg ist die Bildmitte.';

  return [
    'Du bist das Hindernis-Erkennungsmodul einer Drohne.',
    'Du bekommst ein Einzelbild aus der Kamera einer DJI Mini 2 SE.',
    '',
    'Kamera (DJI Mini 2 SE, 1/2.3" CMOS, 24 mm equivalent):',
    `  - Bildaufloesung: ${ctx.frameWidthPx} x ${ctx.frameHeightPx} Pixel`,
    `  - Horizontales Sichtfeld: ${ctx.hFovDeg} Grad`,
    `  - Vertikales Sichtfeld: ${ctx.vFovDeg} Grad`,
    '',
    'Lokaler Detektor hat folgende Kandidaten gefunden:',
    boxes || '  (keine)',
    '',
    corridor,
    'Objekte ausserhalb des Fluchtwegs sind fuer den aktuellen Flug nicht relevant.',
    '',
    'Aufgaben:',
    '1. Identifiziere das wichtigste Hindernis im Fluchtweg.',
    '2. Schaetze die Entfernung in Metern. Nutze die Groessenverhaeltnisse im Bild und',
    '   die bekannten realen Groessen typischer Objekte als Ankerpunkt.',
    '3. Bewerte die Gefahr: ist es ein Hindernis, in das die Drohne fliegen wuerde,',
    '   oder harmlos im Hintergrund?',
    '',
    'Antworte ausschliesslich mit JSON in genau dieser Form:',
    '{',
    '  "objects": [',
    '    { "label": "person|car|tree|building|wall|fence|wire|animal|unknown",',
    '      "distanceM": 12.5,',
    '      "realHeightM": 1.7,',
    '      "confidence": 0.0,',
    '      "hazard": true,',
    '      "description": "kurze Beschreibung auf Deutsch" }',
    '  ],',
    '  "nearest": { "label": "...", "distanceM": 0.0, "realHeightM": 0.0, "confidence": 0.0, "hazard": true, "description": "..." },',
    '  "hazard": true,',
    '  "summary": "ein Satz auf Deutsch"',
    '}',
  ].join('\n');
}

/**
 * Parst und validiert die LLM-Antwort. Das LLM liefert Text, also muss
 * defensiv geparst werden - defekte Antworten duerfen den Flug nie
 * beeinflussen, sie werden verworfen.
 * @param {string} content
 * @returns {object|null}
 */
function parseVisionResponse(content) {
  if (typeof content !== 'string' || !content.trim()) return null;

  let json = null;
  const text = content.trim();

  // Modelle haengen gerne ```json ... ``` an oder umgeben die Antwort mit Prosa.
  const fenced = text.match(/```(?:json)?\s*([\s\S]*?)```/i);
  const candidate = fenced ? fenced[1] : text;
  const braceStart = candidate.indexOf('{');
  const braceEnd = candidate.lastIndexOf('}');
  const slice = braceStart >= 0 && braceEnd > braceStart ? candidate.slice(braceStart, braceEnd + 1) : candidate;

  try {
    json = JSON.parse(slice);
  } catch (_) {
    return null;
  }
  if (!json || typeof json !== 'object' || Array.isArray(json)) return null;

  const objects = Array.isArray(json.objects) ? json.objects : [];
  const clean = objects
    .map((o) => {
      if (!o || typeof o !== 'object') return null;
      const distanceM = Number(o.distanceM);
      if (!Number.isFinite(distanceM) || distanceM <= 0) return null;
      const confidence = Number.isFinite(Number(o.confidence)) ? Math.max(0, Math.min(1, Number(o.confidence))) : 0.3;
      return {
        label: String(o.label || 'unknown'),
        distanceM,
        realHeightM: Number.isFinite(Number(o.realHeightM)) ? Number(o.realHeightM) : null,
        confidence,
        hazard: o.hazard !== false,
        description: String(o.description || ''),
      };
    })
    .filter(Boolean);

  const nearest = clean.length
    ? clean.reduce((a, b) => (b.distanceM < a.distanceM ? b : a))
    : null;

  return {
    objects: clean,
    nearest,
    hazard: json.hazard === true || (nearest ? nearest.hazard : false),
    summary: typeof json.summary === 'string' ? json.summary : '',
  };
}

module.exports = {
  AlertLevel,
  distanceFromBox,
  estimateDistance,
  fuseDistances,
  AntiCrashController,
  corridorRect,
  buildVisionPrompt,
  parseVisionResponse,
};
