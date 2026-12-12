# Mochy Music — Kotlin to Flutter (iOS) Migration Analysis

This document records the exact architecture and logic extracted from the original Android Kotlin source code (both the current BYOS `HEAD` and the pre-BYOS native providers in commit `5e33fa3f~1`) before moving the Android project into `_android_reference/`.

---

## 1. Architecture Found in the Kotlin Repository

### A. Current `HEAD` (`CatalogBackend` + BYOS `.mochypck`)
In the latest Android code (`_android_reference/app` and `_android_reference/modules`):
- `CatalogBackend.kt` is a source-agnostic router (`object CatalogBackend`) that delegates search, browse, stream resolution (`resolveAudioStream`), and sync to an active `.mochypck` binary pack (`app/src/main/assets/packs/mochy-essentials.mochypck`).
- `LyricsProviderRegistry.kt` and `PackLyricsProvider.kt` dynamically load lyrics providers from `.mochypck` packs (`MultiLyricsModule`), while `LyricsHelper.kt` runs first-wave parallel lookups, grades synced/rich-sync/plain lyrics, and caches the best result.
- `SourceModules.kt` routes playback across enabled audio modules (e.g., `MonochromeModule`, `JioSaavnModule`) and falls back to `YouTubeId` (`CatalogBackend.resolveAudioStream`).

Because `.mochypck` relies on Android JVM/DEX/AIDL sandboxing (`dalvik.system.PathClassLoader`, `ISandbox.aidl`), an iOS Flutter app cannot execute `.mochypck` Android packs directly. Therefore, we extracted the original open-source Kotlin implementations from commit `5e33fa3f~1` (`providers/innertube`, `providers/simpmusic`, and `YTPlayerUtils.kt`) and ported them natively to Dart.

---

## 2. Extracted Logic Replicated in Flutter (`lib/`)

### A. Search & Suggestions — YouTube Music InnerTube (`WEB_REMIX`)
Extracted from `InnerTube.kt`, `YouTube.kt`, `SearchBody.kt`, `GetSearchSuggestionsBody.kt`, `SearchPage.kt`, and `SearchSummaryPage.kt`:

- **Base URL:** `https://music.youtube.com/youtubei/v1/`
- **Client (`WEB_REMIX`):**
  - `clientName`: `"WEB_REMIX"`
  - `clientVersion`: `"1.20260707.12.00"`
  - `clientId` (`X-YouTube-Client-Name`): `"67"`
  - `User-Agent`: `"Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"`
  - Headers: `X-Goog-Api-Format-Version: 1`, `X-Origin: https://music.youtube.com`, `Referer: https://music.youtube.com/`, `X-Goog-Visitor-Id` (when minted).
- **Search Suggestions:** `POST music/get_search_suggestions?prettyPrint=false` with `{ context, input }`.
- **Filtered Song Search:** `POST search?prettyPrint=false` with `{ context, query, params: "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D" }` (`FILTER_SONG`).
  - Also supports continuation paging via `?continuation=<token>&ctoken=<token>`.
- **Summary / Unfiltered Search Fallback:** `POST search?prettyPrint=false` without `params`, parsing both `musicCardShelfRenderer` (top result) and `musicShelfRenderer` (`MusicResponsiveListItemRenderer`).
- **Duration Parsing:** Supports both `:` and `.` separators (`3:45` / `3.45` / `1:02:03`) via `^(?:(\d+)[:.])?(\d+)[:.](\d{2})$`.

### B. Audio Stream Extraction — InnerTube Player & Validation
Extracted from `InnerTube.kt`, `YouTubeClient.kt`, and `YTPlayerUtils.kt`:

1. **Visitor ID Minting (`visitor_id`):**
   - `POST https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false`
   - Reads `responseContext.visitorData` so native clients like `VISIONOS` receive full playable responses without bot-check failures.
2. **Client Priority & Fallback Order (adapted for iOS AVPlayer):**
   - **1st: `VISIONOS`** (`clientName: "VISIONOS"`, `clientVersion: "1.04"`, `clientId: "101"`, `apiOrigin: "https://www.youtube.com"`, `apiFormatVersion: "2"`, `clientScreen: "WATCH"`, `platform: "MOBILE"`, `ownVisitorId: true`).
     - Per `YTPlayerUtils.kt`, `VISIONOS` returns direct, non-ciphered stream URLs that serve the entire file without requiring a BotGuard `poToken`.
   - **2nd: `IPADOS`** (`clientName: "IOS"`, `clientVersion: "21.03.3"`, `clientId: "5"`, `apiOrigin: "https://music.youtube.com"`, `apiFormatVersion: "1"`).
   - **3rd: `ANDROID_VR_1_61_48`** (`clientName: "ANDROID_VR"`, `clientVersion: "1.61.48"`, `clientId: "28"`, `apiOrigin: "https://music.youtube.com"`).
   - **4th: `ANDROID_VR_1_43_32`** (`clientName: "ANDROID_VR"`, `clientVersion: "1.43.32"`, `clientId: "28"`, `apiOrigin: "https://music.youtube.com"`).
   - **5th: `TVHTML5_SIMPLY_EMBEDDED_PLAYER`** (`clientName: "TVHTML5_SIMPLY_EMBEDDED_PLAYER"`, `clientVersion: "2.0"`, `clientId: "85"`).
3. **Format Selection (`selectAudioFormatCandidates`):**
   - Filters `streamingData.adaptiveFormats` (and `formats` fallback) to audio-only (`width == null`), `bitrate > 0`, direct `url` present, preferring original non-auto-dubbed tracks (`audioTrack.isAutoDubbed == null`).
   - **iOS Adaptation (`preferMp4 = true`):** iOS `AVPlayer` (`just_audio`) natively decodes AAC/MP4 (`audio/mp4`, `mp4a.40.2`, itags `140`, `139`, `141`) and does **not** natively play WebM/Opus (`audio/webm`). Therefore, the Dart selector ranks `audio/mp4` stereo AAC streams first (matching `preferMp4` in `YTPlayerUtils.kt`), ordered by quality tier (`AUDIO_QUALITY_HIGH` > `MEDIUM` > `LOW`), bitrate, and sample rate.
4. **Whole-File Range Validation (`validateStatus`):**
   - Sends a `GET` with `Range: bytes=<offset>-<offset>` where `offset = contentLength - 1` (or `1048576` / 1 MiB when `contentLength` is absent), including the client's `User-Agent`, `Origin`, and `Referer` headers.
   - Rejects cut-off URLs (HTTP 403 past the ~786 KB untokened window) and accepts `200`, `206`, or `416` (when `contentLength == null`).
   - Passes the validated `streamHeaders` (`User-Agent`, `Origin`, `Referer`) directly into `AudioSource.uri(..., headers: streamHeaders)` in `just_audio`.

### C. Lyrics Retrieval — SimpMusic Lyrics API
Extracted from `providers/simpmusic/.../SimpMusicLyrics.kt` and `LyricsResponse.kt`:

- **Primary Endpoint:** `GET https://api-lyrics.simpmusic.org/v1/{videoId}`
- **Fallback Endpoint:** `GET https://musicfy-yt-music-server.onrender.com/v1/{videoId}`
- **Headers:** `Accept: application/json`, `Content-Type: application/json`, `User-Agent: SimpMusicLyrics/1.0`
- **Response Parsing:** Checks `type == "success"` and maps `data[]`:
  - `songTitle`, `artistName`, `albumName`, `durationSeconds`, `syncedLyrics`, `plainLyric`, `richSyncLyrics`, `vote`.
- **Track Matching & Priority:**
  - Filters entries within `±10` seconds of the track duration (when `duration > 0`), picking the closest duration match.
  - Preference order: `richSyncLyrics` -> `syncedLyrics` (LRC `[mm:ss.xx]`) -> `plainLyric`.
- **LRC Parser:** Parses `[mm:ss.xx]` / `[mm:ss.xxx]` timestamps for live synced highlighting in the Flutter lyrics view.
