# SetParam Pad — CLAUDE.md

## Objetivo
Clon funcional de **SetParam 4.0-b170506** (editor de oto.ini de UTAU) para iPadOS (iPad 9.ª gen y iPad A16). Reproducir lógica y herramientas del original, no una versión simplificada. Referencia: código Tcl de SetParam (`source/proc-setParam.tcl`, `setParam.tcl`, `globalVar.tcl`), fuera de este repo.

## Arquitectura
- `Sources/OtoCore` (SwiftPM, Swift puro, testeable en CI): oto.ini, codificación, conversiones ms<->s, reglas `setParam`, operaciones por lotes, undo.
- `App/` (SwiftUI + UIKit/Canvas donde haga falta): UI, selector de carpetas (security-scoped bookmarks), `AVAudioEngine`, forma de onda, espectrograma (Accelerate), F0, potencia.
- Proyecto Xcode generado con XcodeGen (`project.yml`); no se versiona el `.xcodeproj`.

## Restricciones
- Sin Mac: compilación solo en GitHub Actions (macos-15), `CODE_SIGNING_ALLOWED=NO`, IPA sin firmar (`Payload/*.app`), instalación con AltStore (Apple ID gratuito). Sin capacidades de pago.
- Offline, sin servidores ni cuentas. Sin rutas absolutas; acceso por bookmarks.
- Fuera de alcance (decidido por el usuario): estimación automática de parámetros (CV/VCV/plugins), F10/resampler.
- En alcance: forma de onda, espectrograma, F0, potencia, resto de herramientas del original.

## Configuración por defecto (distinta del original)
- Reproducción por defecto = preset **Ctrl+F5**: Left Blank → Right Blank.
- `Notation of Right Blank`: **From the left blank** (`setE = -1`, E negativo relativo a S).
- `When left blank is modified`: **otros parámetros se modifican para mantener posiciones relativas** (`setS = 0`).
- Todo lo demás: valores originales (`setP=1`, `minusO=0`, `blankBroom=1`, `undoLimit`, `clickPlayRangeMode=1`, etc.). Preferencias persistentes y editables.

## Reglas de compatibilidad
- oto.ini: `wav=alias,S,C,E,P,O`. Guardado en **UTF-8** (decisión del usuario); lectura con detección UTF-8/Shift-JIS.
- `cut3`: trunca a 3 decimales (`int(x*1000)/1000`), no redondea.
- Conversiones: S=ms; C/P/O relativos a S; E>=0 relativo al final del archivo, E<0 relativo a S.
- No descartar líneas del oto.ini sin wav o con formato raro (el original sí lo hace): conservarlas.
- Copia de seguridad antes de sobrescribir.

## Flujo
- Commits pequeños. Tras cada push de código iOS: `gh run watch`, si falla `gh run view --log-failed`, corregir y repetir.
- Distinguir siempre: implementado / probado en Windows / probado en CI / pendiente de iPad real.

## Pruebas
- CI: `swift test` (macOS) + build del IPA. En Windows no hay Swift: validar con scripts Python de referencia (`tools/`) cuando aplique.

## Calidad
Precisión numérica y temporal, no bloquear el hilo principal, cero pérdida de datos, bancos grandes.
