# Songcarve — Privacy Policy

Version 2.2 · Last updated: 19 December 2026

**Controller:** Tarsis Tools ("we", "us"), an independent software developer
**Contact:** tarsistools@gmail.com · https://tarsis-tools-web.tarsistools.workers.dev/songcarve/

> This English version is the binding version. A Spanish courtesy summary appears at the end.

## 1. Summary

**Songcarve is a local-first app.** Tarsis Tools does not operate an account system, does not collect analytics or telemetry, does not contain advertising, and does not receive your songs, library or usage data. Everything the app computes (chords, tempo, key, AI stem separation and exports) happens on your Mac. The app contacts Polar's license service to activate, validate or deactivate your license key, and checks for updates (automatically or when you choose “Check for Updates…”) using Sparkle against the signed appcast and GitHub Releases.

## 2. Data stored only on your Mac

- **Your library:** audio files, cover art, `library.json`, separated stems and exports are stored in your library folder (`~/Library/Application Support/Songcarve` by default, or the folder you choose in Settings → Library, including portable mode next to the app).
- **Preferences:** language, window state, the accumulated preview seconds used, and cached license metadata (customer email, license status and last successful validation date) are stored in macOS user defaults.
- **License key and activation ID:** your Polar license key and the activation identifier for this Mac are stored in the **macOS Keychain**, not in plain text and not in user defaults. They are used only to activate, validate and deactivate your license with Polar.
- **Suno session (optional):** if you connect your own Suno account, the session cookies and token are stored in the **macOS Keychain**. They are used only to request your own song list and audio directly from Suno, exactly as the Suno website does. Disconnecting the account removes the stored cookies and token. Songcarve does not use separate developer credentials or service tokens for Suno.
- **Local analysis and stems:** chord analysis, tempo, key, beat grid, overrides and separated stems are computed and kept locally on your Mac.

Tarsis Tools has no access to any of this data.

## 3. Network connections

- **License activation, validation and deactivation:** when you activate a key, when the app validates it on launch or periodically (at most every few hours while the app is active), or when you deactivate this Mac, Songcarve sends the license key, the Polar organization ID, the activation ID, the license benefit ID and the activation label ("Songcarve on macOS") to Polar's license API at `api.polar.sh`. No Tarsis Tools token or backend is involved; Polar processes the request (including technical data such as your IP address and basic device information) under its own privacy policy. If the app cannot reach Polar, it may keep using the last successful validation for an offline grace period of up to 14 days; after that period, an internet connection is required to revalidate the license.
- **App updates (Sparkle):** periodically, and when you choose “Check for Updates…”, Songcarve requests the signed update feed hosted on GitHub (`raw.githubusercontent.com`). If a newer version is available and you install it, the signed update is downloaded from GitHub Releases. This check does not send personal data or tracking identifiers.
- **Search or import links** (YouTube, SoundCloud, Bandcamp and other sites supported by yt-dlp, or direct audio URLs): the app invokes the locally installed `yt-dlp` tool (and `ffmpeg` for some formats) and downloads the audio and thumbnail from the chosen platform. Requests go directly from your Mac to that platform and are subject to its privacy policy.
- **Suno connection (optional, unofficial and experimental):** requests go directly from your Mac to `auth.suno.com` / Clerk (to sign in and obtain a session token), to `studio-api.prod.suno.com` (to list your songs and fetch audio URLs) and to Suno's image CDN (cover art). Only Suno and Clerk receive your session; it never passes through Tarsis Tools.
- **Synchronized lyrics (LRCLIB):** when a song in your library has no saved lyrics, or when you refresh/search its lyrics, Songcarve sends the song title, artist name and duration as a query to the community lyrics database at `lrclib.net` and stores the returned lyrics locally with your library. No audio, account or personal data is sent. Lyrics can be edited or removed in the app at any time.
- **Chordify import (optional, experimental):** the bundled client does not contact Chordify and does not send credentials because no official documented stable API is available in this version. If you use a future authorized adapter, the username/password you enter are used only in memory for that sign-in request and are never written to preferences, the library or logs; manual link/file import is always available.
- **Purchase page and support links:** opened in your browser only when you click them. Paid licenses are sold through our reseller and Merchant of Record, Polar Software, Inc. Checkout, payment details, invoices and tax information are handled directly by Polar under its own privacy policy. Tarsis Tools receives only the limited order and license information needed to deliver and support your license (typically name, email, country, product, order and license status, amount and refund status), never your full card details.

Search providers, Suno, Polar and yt-dlp are independent third parties; their processing is governed by their own policies.

## 4. Legal bases (GDPR / UK GDPR)

Where the GDPR or UK GDPR applies: activation, validation and deactivation of your license with Polar are necessary for the performance of the contract with you (Art. 6(1)(b)); keeping order, license and tax records is necessary for compliance with legal obligations (Art. 6(1)(c)) and our legitimate interests in operating and protecting the service; optional network features (search, link import, Suno connection) are based on your request and can simply be avoided by not using them. We do not use your data for automated decision-making or profiling.

## 5. Retention and your rights

- Local app data stays on your Mac until you delete it (you can delete songs, stems or the whole library folder at any time, and deactivating the license removes the stored key and activation ID from the Keychain).
- Vendor-side order and license records are kept only as long as needed to support your license and to comply with tax and accounting law.
- Depending on your jurisdiction (including the EU/EEA, UK, Switzerland, California, Brazil and others), you may have rights to access, rectify, erase, restrict, port or object to processing of personal data, and to lodge a complaint with your data protection authority. Contact tarsistools@gmail.com to exercise them. We respond within the time required by applicable law (generally one month). For data that Polar holds as an independent controller, please contact Polar directly or let us know and we will help point you in the right direction.

## 6. International transfers

Tarsis Tools does not transfer your local library data anywhere. If you contact support, buy through Polar or use Polar's license service, your data may be processed in countries where Polar operates, under appropriate safeguards (such as Standard Contractual Clauses) where required.

## 7. Security

We use the macOS Keychain for the Suno session and for your Polar license key and activation ID, and we minimise the data we handle. No method of storage is perfectly secure; keep backups of your library and keep your license key private.

## 8. Children

Songcarve is a general-audience music tool and is not directed to children under the age of digital consent in their country. We do not knowingly collect personal data from children.

## 9. Changes

We may update this policy; the current version is bundled with the app and published at https://tarsis-tools-web.tarsistools.workers.dev/songcarve/. Material changes will be highlighted in release notes.

---

## Resumen en español (cortesía, no vinculante)

Songcarve es una app **local**: no hay cuentas, telemetría ni publicidad, y Tarsis Tools no recibe tus canciones, tu biblioteca ni tus datos de uso. Los acordes, el tempo, la tonalidad, la separación de pistas y las exportaciones se calculan en tu Mac. La app se conecta a Internet para **activar, validar o desactivar tu licencia contra Polar (`api.polar.sh`)**, para **comprobar e instalar actualizaciones con Sparkle** (feed firmado y GitHub Releases) (enviando la clave, el identificador de organización y de activación, el beneficio y la etiqueta «Songcarve on macOS»), para la búsqueda o importación de enlaces mediante `yt-dlp`, para la conexión opcional con Suno (no oficial y experimental, con tu propia cuenta), para **buscar la letra sincronizada en LRCLIB** (enviando solo título, artista y duración de la canción) y cuando abres enlaces de compra o soporte. La clave de licencia y el identificador de activación de Polar, igual que la sesión de Suno, se guardan en el **Llavero de macOS**; el consumo de la vista previa y los metadatos de licencia (email, estado y última validación) se guardan en las preferencias del usuario. Sin conexión se permite un periodo de gracia de 14 días desde la última validación. La compra se gestiona a través de Polar como Merchant of Record. Puedes ejercer tus derechos escribiendo a tarsistools@gmail.com. La versión inglesa prevalece.
