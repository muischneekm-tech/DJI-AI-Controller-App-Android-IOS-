package de.droneguard.app.core

object VisionPromptBuilder {
    fun build(
        frameWidthPx: Int,
        frameHeightPx: Int,
        hFovDeg: Double,
        vFovDeg: Double,
        localBoxes: List<Box>,
        corridor: Box? = null
    ): String {
        val boxes = localBoxes.mapIndexed { index, box ->
            val cx = box.centerX.toInt()
            val cy = box.centerY.toInt()
            "  ${index + 1}: Box (x=${box.left.toInt()}, y=${box.top.toInt()}, " +
                    "w=${box.width.toInt()}, h=${box.height.toInt()}) - Mitte bei ($cx, $cy)"
        }.joinToString("\n")

        val corridorText = if (corridor != null) {
            "Der aktuelle Fluchtweg - der Bildbereich, in dem die Drohne gerade fliegt - ist das\n" +
                    "   Rechteck x=${corridor.left.toInt()}, y=${corridor.top.toInt()}, " +
                    "w=${corridor.width.toInt()}, h=${corridor.height.toInt()} (Ursprung oben links)."
        } else {
            "Der Fluchtweg ist die Bildmitte."
        }

        return """
            Du bist das Hindernis-Erkennungsmodul einer Drohne.
            Du bekommst ein Einzelbild aus der Kamera einer DJI Mini 2 SE.

            Kamera (DJI Mini 2 SE, 1/2.3" CMOS, 24 mm equivalent):
              - Bildaufloesung: $frameWidthPx x $frameHeightPx Pixel
              - Horizontales Sichtfeld: $hFovDeg Grad
              - Vertikales Sichtfeld: $vFovDeg Grad

            Lokaler Detektor hat folgende Kandidaten gefunden:
            ${boxes.ifEmpty { "  (keine)" }}

            $corridorText
            Objekte ausserhalb des Fluchtwegs sind fuer den aktuellen Flug nicht relevant.

            Aufgaben:
            1. Identifiziere das wichtigste Hindernis im Fluchtweg.
            2. Schaetze die Entfernung in Metern. Nutze die Groessenverhaeltnisse im Bild und
               die bekannten realen Groessen typischer Objekte als Ankerpunkt.
            3. Bewerte die Gefahr: ist es ein Hindernis, in das die Drohne fliegen wuerde,
               oder harmlos im Hintergrund?

            Antworte ausschliesslich mit JSON in genau dieser Form:
            {
              "objects": [
                { "label": "person|car|tree|building|wall|fence|wire|animal|unknown",
                  "distanceM": 12.5,
                  "realHeightM": 1.7,
                  "confidence": 0.0,
                  "hazard": true,
                  "description": "kurze Beschreibung auf Deutsch" }
              ],
              "nearest": { "label": "...", "distanceM": 0.0, "realHeightM": 0.0, "confidence": 0.0, "hazard": true, "description": "..." },
              "hazard": true,
              "summary": "ein Satz auf Deutsch"
            }
        """.trimIndent()
    }
}
