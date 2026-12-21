# Songcarve — by Tarsis Tools

**Songcarve** es una app nativa para macOS (SwiftUI + AVFoundation + Core ML + Accelerate) para **aprender y practicar cualquier canción**: detecta acordes, tempo y tonalidad, separa la canción en **pistas con IA (voces, batería, bajo y otros)** y te deja mezclarlas como en Moises, todo **en tu Mac**, con **pago único**, sin suscripciones y sin cuentas.

> **Nombre definitivo: Songcarve** by Tarsis Tools (sustituye a los nombres de trabajo anteriores: «Acordate» en la v1 y «Chordliner»). Alternativas si alguna vez quieres cambiarlo: **Skyfret**, **Chord Pilot**, **Sonoplane**, **Chordwing**, **Fretwing**, **Chordcraft**. Antes de vender, haz una búsqueda de marcas y dominio en tu mercado (ver `Songcarve/Vendor/PUBLISHING_CHECKLIST.md`).

```
/Volumes/Toshiba/OC APP Songcarve/
├── Songcarve.app          ← app lista para abrir (doble clic). Autónoma: incluye el modelo de IA
├── Songcarve-2.3.0.dmg    ← imagen de distribución (Songcarve.app universal + acceso a Aplicaciones + Legal/)
├── README.md
└── Songcarve/             ← código fuente (paquete SwiftPM; targets: SongcarveCore, Songcarve, songcarve-cli)
    ├── Resources/          Info.plist, AppIcon.icns, icono PNG, Spleeter4Model.mlmodelc (76 MB), Translations/*.json, Legal/*.md
    ├── Sources/SongcarveCore/  motor de acordes, Spleeter/Core ML, búsqueda, Suno, licencias, i18n, exportadores
    ├── Sources/Songcarve/      interfaz SwiftUI (tema aviación años 20), reproductor multipista, ajustes
    ├── Sources/songcarve-cli/  CLI: analyze, stems, search, suno-check, export-pdf, export-midi, i18n-check
    ├── Vendor/             material interno de Tarsis Tools (checklist de publicación; las licencias se gestionan con Polar) — NO se incluye en la app
    └── scripts/            icono, empaquetado, audio sintético de pruebas
```

## Novedades de la versión 2.3

### Sincronía, letras y organización

- **Cursor musical continuo en la rejilla:** un cursor a ~60 fps recorre las celdas a tempo exacto interpolando los tiempos reales de cada pulso y leyendo el reloj de audio. La celda activa se ilumina al instante, el tiempo 1 añade un pulso visual y el scroll es progresivo píxel a píxel con `CVDisplayLink` (mantiene la fila activa en el primer tercio, cede ante el scroll manual y vuelve con un deslizamiento suave).
- **Compensación manual de latencia («Sincronía»):** desfase visual por canción desde el transporte y desfase global por defecto en Ajustes → General, ambos persistentes. El modelo suma la latencia de `AVAudioUnitTimePitch`, la presentación del motor y la latencia de hardware CoreAudio (latencia + safety offset + buffer).
- **Salida de audio seleccionable:** menú de dispositivos CoreAudio en el transporte con enumeración, selección persistente, cambio en caliente sin perder tiempo, bucle, velocidad ni mezcla de pistas, y recuperación automática si el dispositivo se desconecta o cambia la salida del sistema.
- **Carpetas y listas de reproducción:** organización local en `collections.json` (compatible con bibliotecas antiguas), con crear, renombrar, eliminar y asignar o quitar canciones desde el menú contextual de cada canción.
- **Letras sincronizadas (LRCLIB):** panel inferior con la letra de la canción, línea activa resaltada con la misma hora de audio, scroll suave y salto a una línea con un clic. Búsqueda automática en la base abierta LRCLIB o manual, edición/pegado de letras (LRC o texto) y ajuste de desfase; también se importan las letras disponibles desde Suno.
- **Importación desde Chordify (experimental):** pantalla con aviso de términos, cliente desacoplado `ChordifyImporting` y errores explícitos (2FA, CAPTCHA, límites, bloqueo, sesión caducada). Al no existir una API pública oficial y estable, el cliente por defecto no inventa endpoints ni envía credenciales y ofrece la importación manual por enlace.
- **Versión 2.3.0** en `AppConfig`, `Info.plist` (build 5) y DMG `Songcarve-2.3.0.dmg`.

## Novedades de la versión 2.2

### Actualizaciones automáticas y enlace a la web

- **Sparkle 2:** la app comprueba automáticamente el feed firmado `appcast.xml` en GitHub, verifica la firma EdDSA y puede instalar la nueva versión sola; «Buscar actualizaciones…» está en el menú de la app y en Ajustes → Acerca de.
- **Web de Tarsis Tools:** el enlace de Acerca de apunta a `https://tarsis-tools-web.tarsistools.workers.dev/es`.
- **Versión 2.2.0** en `AppConfig`, `Info.plist` y DMG `Songcarve-2.2.0.dmg`.

## Novedades de la versión 2.1

### 0. Vista previa de 60 segundos, licencias Polar y legal actualizado

- **Freemium real:** sin licencia se pueden reproducir hasta **60 segundos acumulados de audio**; el consumo se guarda en `UserDefaults` (`songcarve.previewSecondsUsed`) y, al agotarse, el reproductor se detiene y aparece el **paywall** («Comprar licencia» / «Ya tengo una clave»). La biblioteca, el análisis y los ajustes siguen disponibles. La vista previa se comprueba en todos los puntos que inician audio (transporte, teclas, bucle, pistas).
- **Licencias Polar License Keys:** la app activa, valida y desactiva la clave contra `api.polar.sh` (organization_id `ff1d1fc9-6f83-47bb-a8c6-1d4959c392ae`, benefit_id `3d26c1ec-3830-4bc5-81f3-73ad487a7444`; sin backend propio). La clave y el `activation_id` se guardan en el **Llavero de macOS**. Se valida al arrancar y periódicamente; sin red se permite un periodo de gracia de 14 días y se avisa en Ajustes. Límite de 2 Macs, con desactivación desde la app. Se eliminó la verificación offline Ed25519 `SC1-` y `license-keygen`/`license-verify`.
- **URLs, email y marca:** `AppConfig` usa `https://tarsis-tools-web.tarsistools.workers.dev/songcarve/`, soporte `tarsistools@gmail.com` y marca visible **Tarsis Tools**; se eliminaron `taristools.com`/`tarsistools.com` de código, textos y traducciones.
- **Legales internos (`Resources/Legal/`):** `TermsOfSale.md`, `PrivacyPolicy.md` y `EULA.md` actualizados a Polar Software, Inc. como Merchant of Record, entrega de clave + DMG por Polar, vista previa de 60 s, reembolso voluntario de 14 días, privacidad real (validación con `api.polar.sh`, Suno opcional en Llavero, yt-dlp) y sin placeholders ni referencias a Paddle/Lemon/30 días.
- **Versión 2.1.0** en `AppConfig`, `Info.plist` y DMG `Songcarve-2.2.0.dmg` (se eliminó el DMG 2.0.0).


### 1. Separación de instrumentos con IA real (4 pistas) — adiós al filtro de frecuencias

- Motor: **Spleeter 4-stem de Deezer Research convertido a Core ML** (vía `swift-spleeter`, MIT), ejecutándose **100 % en local** con el modelo `Spleeter4Model.mlmodelc` incluido en la app (76 MB).
- Separa **Voces, Batería, Bajo y Otros** (no es un filtro: es una red neuronal que estima máscaras tiempo-frecuencia por instrumento).
- Botón **Separar pistas (IA)** en la barra de herramientas. Muestra progreso por ventanas (y se puede cancelar). Al terminar, las pistas quedan **guardadas en tu biblioteca** (`Stems/<id>/*.m4a`), así que no hay que repetir la separación.
- **Mezclador de pistas** (estilo Moises) bajo la onda: para cada pista, botón **M** (silenciar), botón **S** (solo/aislar) y **deslizador de volumen**, todo en tiempo real y sincronizado con el transporte (bucle, velocidad, conteo, saltos). Botón para restablecer la mezcla.
- Rendimiento medido en este iMac (Intel i5-3470S, CPU): **~0,5× tiempo real** — una canción de 2:31 tarda ~79 s (13 ventanas de ~11,9 s a ~6 s cada una). En Apple Silicon es bastante más rápido.
- Honestidad: Spleeter 4-stem es un modelo ligero y sólido, pero **no llega a la calidad de Moises/Demucs v4** (puede haber algo de sangrado entre pistas, sobre todo voces/otros en mezclas densas). Es separación real por IA, no un truco de frecuencias, y suficiente para practicar y silenciar el bajo o la voz.
- Si quieres afinar: `ChordAnalyzer` (acordes) y el mezclador funcionan igual con las pistas separadas; el análisis de acordes sigue haciéndose sobre la mezcla original.

### 2. Marca Tarsis Tools, licencia de pago único y cumplimiento legal

- Todo el software se atribuye a **Tarsis Tools**: nombre, icono, «Acerca de», créditos, copyright (`© 2026 Tarsis Tools`), `com.taristools.songcarve`.
- **Vista previa gratuita de 60 segundos acumulados** de reproducción. Después, la reproducción se bloquea hasta activar una **licencia perpetua** (pago único, sin suscripción, hasta 2 Macs).
- **Licencias Polar License Keys**: activación, validación y desactivación contra la API pública de Polar; clave + `activation_id` en el Llavero de macOS; gracia offline de 14 días.
- Pantalla **Ajustes → Licencia**: estado (vista previa restante o licencia activada con email), campo para pegar la clave `SC-…`, botones Activar, Comprar, Revalidar y Desactivar este Mac, y documentos legales.
- **Documentos legales** incluidos en la app (Ajustes → Legal) y en `Resources/Legal/`:
  - `EULA.md` — contrato de licencia de usuario final (licencia perpetua, restricciones, garantías, límites, control de exportaciones, ley aplicable) con resumen en español.
  - `PrivacyPolicy.md` — política de privacidad «local-first» (sin telemetría; validación de licencia contra `api.polar.sh`; Suno opcional en el Llavero; búsqueda con yt-dlp; derechos GDPR/UK GDPR/CCPA…).
  - `TermsOfSale.md` — términos de venta: pago único, **Polar Software, Inc.** como Merchant of Record, entrega de la clave y del DMG, vista previa de 60 segundos, derecho de desistimiento UE/Reino Unido (14 días) y garantía voluntaria de reembolso de 14 días.
  - `ThirdPartyNotices.md` — licencias de terceros (Spleeter, swift-spleeter MIT, yt-dlp/FFmpeg opcionales, fuentes del sistema, marcas).
- `Vendor/PUBLISHING_CHECKLIST.md`: lista de comprobación para publicar y vender (plataforma de pago, completar datos legales, firma/notarización Developer ID, DMG, claves, impuestos,etc.). **Los documentos legales son plantillas técnicas: haz que un abogado los revise en tu jurisdicción antes de vender.**
- `AppConfig` (`Sources/SongcarveCore/License.swift`) centraliza marca, versión, web, URL de compra, email de soporte, segundos de vista previa y los identificadores de Polar.

### 3. Apariencia de aviación de los años 20

- Tema «Edad de Oro de la Aviación»: azul medianoche, pergamino, latón y burdeos; marcos Art Déco de doble filete; fondo con rayos de sol y rosa de los vientos; emblema redondo alado con barras de acorde.
- Tipografías del sistema: **Didot** (títulos y acordes), **Copperplate** (marca y etiquetas), **Avenir Next** (controles).
- Nuevo icono de app (emblema alado con hélice/alas y barras de acorde sobre esmalte burdeos).
- Paleta y tipografía centralizadas en `Theme.swift`; todos los diagramas (mástil, piano), rejilla, transporte, hojas y ajustes siguen el tema.

### 4. Seis idiomas

- **English, Español, Deutsch, Français, Italiano, 简体中文**.
- Selector en **Ajustes → General**; el cambio es inmediato (se reconstruye la interfaz) y se guarda en preferencias. Por defecto se usa el idioma del sistema si está soportado; si no, inglés.
- Traducciones en `Resources/Translations/{en,de,fr,it,zh}.json` (460 claves por idioma, español como idioma fuente/claves). El PDF exportado, los estados de análisis, errores y diálogos también se traducen. En chino, el PDF usa PingFang SC.
- Comprobación: `songcarve-cli i18n-check` (0 claves ausentes).

### 5. Portabilidad

- `Songcarve.app` es un **único paquete autónomo** (sin instalador): incluye el modelo de IA, traducciones y textos legales. Se puede arrastrar a `/Applications` o llevar en un USB.
- **Modo portátil** (Ajustes → Biblioteca): guarda la biblioteca en una carpeta `Songcarve Library` junto a la app, para llevarte app + canciones en un USB o disco externo. También puedes elegir una carpeta personalizada.
- Las bibliotecas de los nombres anteriores (`Chordliner`, y también la v1 `Acordate`) se **migran automáticamente** la primera vez que se abre Songcarve: se copia la más reciente que exista a `~/Library/Application Support/Songcarve`, sin borrar la original.
- **Binario universal**: `Songcarve.app` incluye las arquitecturas **x86_64 (Intel) y arm64 (Apple Silicon)** en un único ejecutable (`lipo`). Se compiló con Swift 6.0.3 para macOS 14+ y se ejecutó y probó en este iMac Intel; la porción arm64 compila correctamente pero conviene hacer una prueba final en un Mac Apple Silicon físico antes de venderlo.
- **Firma**: la app y el DMG llevan firma **ad hoc** (válida en este Mac). Para distribuirlo a otros Mac sin avisos de Gatekeeper hay que firmar con Developer ID y notarizar (ver `Songcarve/Vendor/PUBLISHING_CHECKLIST.md`).

### 6. Cursor de reproducción sincronizado con el audio (sin retrasos)

- La posición del cursor ya no se calcula con un reloj independiente ni se actualiza a saltos de 1/30 s: se deriva de la **posición real de render del nodo de audio** (`lastRenderTime` / `playerTime(forNodeTime:)`, convertida a tiempo de canción con la velocidad actual) y se le resta la **latencia del procesador de tono (`AVAudioUnitTimePitch`, ~93 ms) y de la salida de audio**. El cursor marca lo que se está oyendo en ese instante, también con velocidad ≠ 1,00×, pausa, bucle y búsqueda.
- El cursor de la onda se dibuja con un `TimelineView` a la frecuencia del monitor (~60 fps) que lee directamente el reloj de audio (sin invalidar el resto de la interfaz en cada fotograma); el resto de la UI (rejilla, diagramas, reloj) se actualiza a 30 Hz pero con la misma hora de audio.
- La rejilla dibuja un cursor musical continuo a ~60 fps que recorre las celdas a tempo exacto (interpolando entre los tiempos reales de cada pulso y leyendo el reloj de audio), sin saltos entre tiempos; la celda del acorde activo se ilumina al instante y el tiempo 1 de cada compás añade un pulso visual sincronizado con el audio real. El scroll es progresivo píxel a píxel con `CVDisplayLink` y reloj de audio (sin saltos por compás ni por fila y sin re-renders masivos de la cuadrícula): mantiene la fila activa en el primer tercio, cede ante el scroll manual y vuelve con un deslizamiento suave.
- **Latencia y compensación manual:** el modelo suma la latencia de `AVAudioUnitTimePitch`, la presentación del motor y la latencia de hardware del dispositivo (latencia + safety offset + buffer de CoreAudio). Las vistas sincronizadas usan el tiempo de presentación del frame (`TimelineView`/`CVDisplayLink`). El control «Sincronía» del transporte permite ajustar en vivo un desfase en ms (fader, campo numérico y reset a 0) por canción; Ajustes → General tiene un desfase global por defecto. Ambos se persisten (`library.json` y `UserDefaults`).
- **Salida de audio:** menú de dispositivo en el transporte con enumeración CoreAudio, selección persistente, cambio en caliente sin perder tiempo/loop/velocidad/mezcla de pistas y recuperación automática si el dispositivo se desconecta o cambia la salida del sistema.
- **Organización:** carpetas y listas de reproducción locales en `collections.json` (compatible con bibliotecas antiguas), con crear/renombrar/eliminar y asignar o quitar canciones desde el menú contextual de cada canción.
- El panel de letra sincronizada usa la misma hora de audio: resalta la línea activa, hace scroll suave y permite saltar a una línea con un clic. Las letras se obtienen de LRCLIB (LRC) y se guardan en `library.json`; se pueden editar a mano y ajustar su desfase.
- En el conteo previo, la reproducción arranca con antelación igual a la latencia del procesador de tono para que el primer acorde suene exactamente en la línea del compás; al reiniciar un bucle se reinicia el reloj del nodo para que la nueva vuelta también quede clavada.
- Verificado en ejecución real (release) con el reloj de audio activo: la posición avanza a la par que el tiempo de pared durante la reproducción y el cursor se dibuja en el punto esperado dentro del bucle.

## Cómo se usa

1. Abre `Songcarve.app`.
2. Añade canciones:
   - **Añadir archivos**: MP3, M4A, AAC, WAV, AIFF, FLAC, MP4/CAF…
   - **Buscar canciones** (🔍 o `⇧⌘F`): busca en YouTube / SoundCloud / ambas y añade con un clic.
   - **Suno** (✨): conecta tu cuenta y trae tus canciones (conexión no oficial y experimental).
   - **Enlace** (🔗): pega una URL de YouTube, SoundCloud, Bandcamp… (usa `yt-dlp`) o un audio directo.
   - Arrastra y suelta archivos o enlaces.
3. Reproduce (`Espacio`), sigue la rejilla sincronizada y usa **Diagramas** para guitarra, ukelele, piano o mandolina.
4. Pulsa **Separar pistas (IA)** y mezcla con **M / S / volumen** en el mezclador.
5. Practica con bucle por compás (`L` o botón ↻ en cada compás), conteo de un compás, velocidad 0,50×–1,50× sin cambiar el tono, transporte ±11 semitonos, cejilla 0–11 y modo **Simplificar**.
6. Corrige cualquier acorde con **Editar acordes** (clic en un tiempo o en el lápiz al pasar el cursor); se guarda por canción.
7. Exporta **PDF** (`⇧⌘E`), **MIDI** (`⇧⌘M`) o copia la progresión (`⌥⌘C`).

### Atajos

- `Espacio`: reproducir/pausar · `←`/`→`: compás anterior/siguiente · `↑`/`↓`: ±1 semitono · `L`: bucle
- `⌘B`: separar pistas con IA / eliminar las pistas separadas
- `⌘O`: añadir archivos · `⇧⌘L`: añadir desde enlace · `⇧⌘F`: buscar canciones · `⌘,`: Ajustes
- `⌘P`: reproducir/pausar · `⌘L`: bucle · `⌘K`: conteo · `⌘+`/`⌘-`: transporte · `⌘0`: velocidad 1,00× · `⇧⌘[`/`⇧⌘]`: más lento/rápido
- `⌥⌘E`: modo edición de acordes · `⇧⌘E`: PDF · `⇧⌘M`: MIDI · `⌥⌘C`: copiar progresión

## Dónde se guarda todo

- Biblioteca: `~/Library/Application Support/Songcarve/` (o la carpeta elegida en Ajustes → Biblioteca)
  - `library.json` (canciones, análisis, correcciones, ajustes, pistas, letras y desfase por canción)
  - `collections.json` (carpetas y listas de reproducción; ausente en bibliotecas antiguas)
  - `Songs/` (audio) · `Artwork/` (portadas) · `Stems/<id>/` (pistas IA: vocals/drums/bass/other.m4a)
- Salida de audio elegida y desfase global: preferencias del usuario (`songcarve.outputDeviceUID`, `songcarve.syncOffsetMs`).
- Licencia y ajustes: preferencias del usuario (`com.taristools.songcarve`). Token de Suno: **Llavero de macOS**.
- Nada se sube a servidores de Tarsis Tools. La app usa la red para validar la licencia con Polar, comprobar e instalar actualizaciones con Sparkle (GitHub), y si tú añades un enlace, buscas canciones o conectas Suno.
- Variable de entorno para pruebas: `SONGCARVE_LIBRARY_DIR`.

## Motor de acordes (resumen)

`SongcarveCore/ChordAnalyzer.swift`: decodificación AVFoundation → STFT de alta resolución (ventana 4096, FFT 16384, hop 512) → croma con perfiles de coseno alzado + croma de graves → envolvente de ataques con STFT corto → tempo por autocorrelación con prior y corrección de nivel métrico → seguimiento de pulsos por programación dinámica (Ellis) → croma por pulso → Viterbi sobre 108 acordes + N.C. → tonalidad (Krumhansl-Schmuckler + ajuste diatónico de acordes). Formas de acorde: posiciones clásicas + generador DFS validado para 324 combinaciones.

Precisión honesta: buena en la mayoría de canciones (tempo, tonalidad y progresión general), con errores ocasionales de calidad/inversiones en mezclas densas; el modo edición existe para corregirlo. La separación de pistas es Spleeter 4-stem (no Demucs): práctica y real, con algo de sangrado.

## Compilar y empaquetar

> Este Mac tiene el `swiftc` de Command Line Tools roto (modulemap duplicado y desajuste de SDK). Se usa el toolchain oficial **Swift 6.0.3** descomprimido en `~/.local/swift-6.0.3/usr` (sin instalación en el sistema). En debug hay que pasar `-disable-round-trip-debug-types` por un fallo conocido de Swift 6.0.3 con SwiftUI.

```bash
cd "/Volumes/Toshiba/OC APP Songcarve/Songcarve"
export TC=~/.local/swift-6.0.3/usr

# App en release para Intel y para Apple Silicon (el modelo Core ML va en Resources, no en el binario)
$TC/bin/swift build -c release --product Songcarve \
  --scratch-path ~/.local/songcarve-build-release \
  -Xswiftc -Xfrontend -Xswiftc -disable-round-trip-debug-types
$TC/bin/swift build -c release --product Songcarve --triple arm64-apple-macosx14.0 \
  --scratch-path ~/.local/songcarve-build-release-arm64 \
  -Xswiftc -Xfrontend -Xswiftc -disable-round-trip-debug-types

# Unir ambas arquitecturas en un binario universal
lipo -create -output /tmp/Songcarve-universal \
  ~/.local/songcarve-build-release/release/Songcarve \
  ~/.local/songcarve-build-release-arm64/arm64-apple-macosx/release/Songcarve

# Empaquetar Songcarve.app (binario como Songcarve; recursos: icono, modelo IA, traducciones, legal; firma ad hoc)
./scripts/bundle.sh /tmp/Songcarve-universal "/Volumes/Toshiba/OC APP Songcarve/Songcarve.app"

# CLI
$TC/bin/swift build -c release --product songcarve-cli --scratch-path ~/.local/songcarve-build-release \
  -Xswiftc -Xfrontend -Xswiftc -disable-round-trip-debug-types
CLI=~/.local/songcarve-build-release/release/songcarve-cli
$CLI analyze cancion.m4a
$CLI stems cancion.m4a /tmp/pistas        # separación IA (modelo vía SONGCARVE_SPLEETER_MODEL)
$CLI search "knockin on heavens door bob dylan" [--both|--sc]
$CLI suno-check "__client=…"
$CLI export-pdf  <carpetaBiblioteca> hoja.pdf [título] [--transpose N] [--capo N] [--simplify]
$CLI export-midi <carpetaBiblioteca> acordes.mid
SONGCARVE_TRANSLATIONS_DIR="$PWD/Resources/Translations" $CLI i18n-check
```

**DMG**: el `Songcarve-2.3.0.dmg` se genera con `hdiutil create -volname "Songcarve 2.3.0" -srcfolder <carpeta con Songcarve.app, Legal/ y un symlink a /Applications> -ov -format UDZO Songcarve-2.3.0.dmg`.

## Estado verificado en este Mac

- Separación IA real (Spleeter 4-stem Core ML): botón, progreso cancelable, 4 pistas m4a guardadas en la biblioteca y mezclador M/S/volumen sincronizado con el transporte (capturas de UI revisadas con el bajo silenciado y con solo de voces+batería).
- `Songcarve.app` universal (x86_64 + arm64), 92 MB con el modelo incluido, firma ad hoc válida; release ejecutado de extremo a extremo.
- Interfaz revisada en los 6 idiomas (inglés, español, alemán, francés, italiano y chino) mediante capturas reales de la ventana; `i18n-check`: 460 claves, 0 ausentes. Se corrigieron textos que quedaban sin traducir (pestañas y botones legales de Ajustes, «Buscar», cookie manual de Suno, estados de importación, subtítulo de diagramas, tipos de vista…).
- Renombrado completo a **Songcarve**: nombre visible, `CFBundleIdentifier` `com.taristools.songcarve`, ejecutable `Songcarve`, icono y créditos, textos legales, traducciones, PDF (cabecera «SONGCARVE»), licencia Polar License Keys (`SC-…`), claves de preferencias `songcarve.*`, carpeta de biblioteca `~/Library/Application Support/Songcarve`, modo portátil `Songcarve Library`, targets internos (`SongcarveCore`, `Songcarve`, `songcarve-cli`) y carpeta fuente `Songcarve/`.
- Migración de biblioteca comprobada con la biblioteca real del usuario: `~/Library/Application Support/Chordliner` («Like a Stone» con sus pistas IA separadas + «Watcha Doing») se copió a `~/Library/Application Support/Songcarve` con contenido idéntico; la original `Acordate` sigue intacta y la carpeta `Chordliner` queda como copia de seguridad. Si no existiera la intermedia, la migración toma directamente `Acordate`.
- Licencia y vista previa: comprobado en ejecución real que el consumo de vista previa se acumula y se guarda en `UserDefaults` (`songcarve.previewSecondsUsed`), que al llegar a 60 s se bloquea la reproducción y que reiniciar la app mantiene el bloqueo. Activación, validación y desactivación implementadas contra `api.polar.sh` (la prueba con clave real requiere completar el alta de Polar).
- DMG `Songcarve-2.2.0.dmg` montado y verificado; DMG `Songcarve-2.0.0.dmg` eliminado.
- Versión 2.3.0 empaquetada en `Songcarve-2.3.0.dmg` (universal, firma ad hoc, Sparkle EdDSA) y publicada en GitHub Releases y Polar File Downloads.

## CLI útil

- `analyze`: BPM, tonalidad, rejilla y progresión (`--json` para el análisis completo).
- `stems`: separa en 4 pistas (`vocals/drums/bass/other.m4a`).
- `shapes`: valida las 324 formas de acorde.
- `search`, `suno-check`, `link`: pruebas de importación.
- `i18n-check`.

## Límites y avisos honestos

- **Stems IA**: Spleeter 4-stem en CPU; ~0,5× tiempo real en este iMac. No es tan limpio como Moises/Demucs v4 (algún sangrado). No se puede separar «piano» como pista propia en el modelo de 4 pistas (va en «Otros»; existe un modelo Spleeter de 5 pistas, no incluido).
- **Suno**: conexión no oficial con la sesión de tu cuenta (Clerk → JWT → studio-api). No probada con una cuenta real en este entorno; si Suno cambia su plataforma o protege la descarga, la app lo explica y siempre puedes descargar desde Suno y arrastrar el archivo. Usa `guardar en Llavero`, `Desconectar` limpia cookies y token.
- **Chordify**: no hay una API pública oficial y estable documentada en este entorno. La app incluye la interfaz desacoplada `ChordifyImporting`, la pantalla de acceso con aviso de términos, selección múltiple/descarga y errores explícitos (2FA, CAPTCHA, límites, bloqueo, sesión caducada), pero el cliente por defecto no inventa endpoints ni envía credenciales: informa de que no hay adaptador oficial y ofrece la importación manual por enlace. Las contraseñas se mantienen solo en memoria y nunca se registran.
- **Buscador y enlaces**: requieren `yt-dlp` instalado (en este Mac está en `/usr/local/bin/yt-dlp`). Formatos WebM/Opus necesitan `ffmpeg` (no instalado aquí).
- **PDF/MIDI**: exportación local; el MIDI usa los acordes mostrados (con transporte/cejilla/simplificar aplicados).
- **Legal**: documentos completos pero **no constituyen asesoramiento jurídico**; haz que un abogado los revise en tu jurisdicción antes de vender. La distribución fuera de este Mac con Gatekeeper requiere firmar con **Developer ID** y notarizar (Apple Developer Program); esta build es ad-hoc para uso local.
- **Letras y metrónomo continuo**: las letras sincronizadas (LRC) se buscan automáticamente en la base abierta LRCLIB cuando una canción no tiene letra guardada y se muestran en el panel inferior, resaltando la línea activa y con scroll suave; también se pueden pegar/editar manualmente (LRC o texto) y ajustar el desfase. El metrónomo continuo no está incluido (sí el conteo de un compás y todos los stems).

## Créditos

- Motor de acordes y app: Tarsis Tools (SwiftUI, AVFoundation, Core ML, Accelerate).
- Separación de pistas: **Spleeter** (Deezer Research) · **swift-spleeter** de Kiichi Ito (MIT).
- `yt-dlp` (herramienta externa opcional, Unlicense).
- Fuentes del sistema: Didot, Copperplate, Avenir Next.
- Apple, macOS, Core ML, YouTube, SoundCloud, Suno son marcas de sus respectivos propietarios. Songcarve es un producto independiente de Tarsis Tools sin afiliación con ellos.

© 2026 Tarsis Tools. Todos los derechos reservados.
