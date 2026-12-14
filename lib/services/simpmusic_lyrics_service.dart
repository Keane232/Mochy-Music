import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/track.dart';

class SimpMusicLyricEntry {
  const SimpMusicLyricEntry({
    this.videoId,
    this.title,
    this.artist,
    this.album,
    this.durationSeconds,
    this.syncedLyrics,
    this.plainLyrics,
    this.richSyncLyrics,
  });

  factory SimpMusicLyricEntry.fromJson(Map<String, dynamic> json) {
    return SimpMusicLyricEntry(
      videoId: json['videoId'] as String?,
      title: json['songTitle'] as String?,
      artist: json['artistName'] as String?,
      album: json['albumName'] as String?,
      durationSeconds: int.tryParse(json['durationSeconds']?.toString() ?? ''),
      syncedLyrics: json['syncedLyrics'] as String?,
      plainLyrics: json['plainLyric'] as String?,
      richSyncLyrics: json['richSyncLyrics'] as String?,
    );
  }

  final String? videoId;
  final String? title;
  final String? artist;
  final String? album;
  final int? durationSeconds;
  final String? syncedLyrics;
  final String? plainLyrics;
  final String? richSyncLyrics;
}

/// Port of `com.music.simpmusic.SimpMusicLyrics` from `_android_reference` (`5e33fa3f~1`).
class SimpMusicLyricsService {
  SimpMusicLyricsService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  static const String baseUrl = 'https://api-lyrics.simpmusic.org/v1/';
  static const String fallbackUrl = 'https://musicfy-yt-music-server.onrender.com/v1/';

  static const Map<String, String> _headers = {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'User-Agent': 'SimpMusicLyrics/1.0',
  };

  final http.Client _http;
  final Map<String, LyricsResult> _cache = {};

  Future<List<SimpMusicLyricEntry>> getLyricsByVideoId(String videoId) async {
    final primary = await _fetchFrom('$baseUrl$videoId');
    if (primary != null) return primary;
    return (await _fetchFrom('$fallbackUrl$videoId')) ?? const [];
  }

  Future<List<SimpMusicLyricEntry>?> _fetchFrom(String url) async {
    try {
      final response = await _http
          .get(Uri.parse(url), headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      if (decoded['type'] != 'success') return const [];
      final data = decoded['data'] as List<dynamic>? ?? const [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(SimpMusicLyricEntry.fromJson)
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<LyricsResult?> getLyrics(String videoId, {int durationSeconds = 0}) async {
    final cacheKey = '$videoId|$durationSeconds';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final tracks = await getLyricsByVideoId(videoId);
    final result = pickBestLyrics(tracks, durationSeconds: durationSeconds);
    if (result != null) {
      _cache[cacheKey] = result;
    }
    return result;
  }

  /// Mirrors `SimpMusicLyrics.getLyrics`:
  /// filters by duration Â±10s, picks closest duration match, and prefers
  /// `richSyncLyrics` -> `syncedLyrics` -> `plainLyric`.
  static LyricsResult? pickBestLyrics(
    List<SimpMusicLyricEntry> tracks, {
    int durationSeconds = 0,
  }) {
    if (tracks.isEmpty) return null;

    final valid = durationSeconds > 0
        ? tracks
            .where((t) => ((t.durationSeconds ?? 0) - durationSeconds).abs() <= 10)
            .toList()
        : tracks;

    if (valid.isEmpty) return null;

    SimpMusicLyricEntry best = valid.first;
    if (durationSeconds > 0 && valid.length > 1) {
      var bestDiff = ((best.durationSeconds ?? 0) - durationSeconds).abs();
      for (final candidate in valid.skip(1)) {
        final diff = ((candidate.durationSeconds ?? 0) - durationSeconds).abs();
        if (diff < bestDiff) {
          best = candidate;
          bestDiff = diff;
        }
      }
    }

    final raw = _firstNonBlank([
      best.richSyncLyrics,
      best.syncedLyrics,
      best.plainLyrics,
    ]);
    if (raw == null) return null;

    final parsed = parseLyricsText(raw);
    return LyricsResult(
      lines: parsed,
      isSynced: parsed.any((l) => l.timestamp != null),
      provider: 'SimpMusic',
      rawText: raw,
    );
  }

  static String? _firstNonBlank(List<String?> values) {
    for (final v in values) {
      if (v != null && v.trim().isNotEmpty) return v;
    }
    return null;
  }

  /// Parses LRC lines `[mm:ss.xx]` / `[mm:ss.xxx]` or plain text lines.
  static List<LyricLine> parseLyricsText(String raw) {
    final tagRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
    final lines = <LyricLine>[];

    for (final rawLine in raw.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      final matches = tagRegex.allMatches(trimmed).toList();
      if (matches.isEmpty) {
        lines.add(LyricLine(timestamp: null, text: trimmed));
        continue;
      }

      final text = trimmed.replaceAll(tagRegex, '').trim();
      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '0') ?? 0;
        final seconds = int.tryParse(match.group(2) ?? '0') ?? 0;
        final fracRaw = match.group(3) ?? '0';
        final millis = switch (fracRaw.length) {
          1 => (int.tryParse(fracRaw) ?? 0) * 100,
          2 => (int.tryParse(fracRaw) ?? 0) * 10,
          _ => int.tryParse(fracRaw.substring(0, 3)) ?? 0,
        };
        lines.add(
          LyricLine(
            timestamp: Duration(minutes: minutes, seconds: seconds, milliseconds: millis),
            text: text.isEmpty ? 'â™ª' : text,
          ),
        );
      }
    }

    final hasSynced = lines.any((l) => l.timestamp != null);
    if (hasSynced) {
      lines.sort((a, b) {
        final ta = a.timestamp ?? Duration.zero;
        final tb = b.timestamp ?? Duration.zero;
        return ta.compareTo(tb);
      });
    }
    return lines;
  }
}

