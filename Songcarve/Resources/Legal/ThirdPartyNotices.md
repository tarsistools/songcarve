# Songcarve — Third-Party Notices & Open-Source Licenses

Songcarve is built with Apple system frameworks (SwiftUI, AVFoundation, Core ML, Accelerate/vDSP, CoreText, WebKit, Security) and the following open-source components.


## Sparkle 2

- **Sparkle** — Copyright © Sparkle Project. MIT License (https://github.com/sparkle-project/Sparkle). Used for automatic, signed app updates. The `Sparkle.framework` and its MIT license are bundled with Songcarve.

## Spleeter 4-stem model and swift-spleeter

- **Spleeter** — Copyright © Deezer Research. Source separation models released by Deezer under the MIT License (https://github.com/deezer/spleeter).
- **swift-spleeter** — Copyright © 2025 Kiichi Ito. MIT License (https://github.com/jiyimeta/swift-spleeter). Core ML separation conversion, STFT/ratio-mask implementation and the `Spleeter4Model.mlmodelc` model used by Songcarve are derived from this project.
- The Spleeter model is bundled with Songcarve for on-device AI stem separation (vocals, drums, bass, other). No audio is sent to any server for separation.

```
MIT License

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## yt-dlp (optional, not bundled)

Search and link import use **yt-dlp** if it is installed on your Mac (https://github.com/yt-dlp/yt-dlp). yt-dlp is an independent open-source project released under the Unlicense; it is not distributed with, or warranted by, Tarsis Tools. Make sure your use of yt-dlp and of any platform complies with applicable law and platform terms.

## FFmpeg (optional, not bundled)

If installed on your system, FFmpeg may be invoked to convert audio formats that macOS cannot decode natively. FFmpeg is a separate open-source project (https://ffmpeg.org) and is not distributed with Songcarve.

## LRCLIB (optional, not bundled)

Synchronized lyrics lookup uses the free community database **LRCLIB** (https://lrclib.net). LRCLIB is an independent open-source project; Songcarve sends only the song title, artist and duration to search for lyrics when a song has no saved lyrics or when you refresh them. Lyrics remain stored locally in your library and can be edited or removed in the app.

## Chordify (optional, not bundled)

The Chordify import screen talks only to a decoupled adapter interface. Songcarve is not affiliated with, endorsed by or sponsored by Chordify; no Chordify credentials, APIs or trademarks are bundled. Use it only in accordance with Chordify's terms.

## Fonts

Didot, Copperplate and Avenir Next are system fonts included with macOS and are used through Apple's font APIs; they are not redistributed with Songcarve.

## Trademarks

Apple, macOS, Core ML, Mac, YouTube, SoundCloud, Bandcamp, Polar and Suno are trademarks of their respective owners. Songcarve is an independent product of Tarsis Tools and is not affiliated with, endorsed by or sponsored by any of these companies. The Suno connection is an optional, unofficial and experimental feature that uses your own account session; use it at your own discretion and in accordance with Suno's terms.
