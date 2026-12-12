enum AudioQualityPreference {
  auto('Auto'),
  high('High'),
  medium('Medium'),
  low('Low');

  const AudioQualityPreference(this.label);
  final String label;
}

class SongTrack {
  const SongTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.album,
    this.durationSeconds,
    this.thumbnailUrl,
    this.isExplicit = false,
    this.isVideo = false,
  });

  final String id;
  final String title;
  final String artist;
  final String? album;
  final int? durationSeconds;
  final String? thumbnailUrl;
  final bool isExplicit;
  final bool isVideo;

  String get formattedDuration {
    final total = durationSeconds;
    if (total == null || total <= 0) return '--:--';
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }
}

class SearchSuggestionsResult {
  const SearchSuggestionsResult({
    required this.queries,
    required this.tracks,
  });

  final List<String> queries;
  final List<SongTrack> tracks;
}

class SearchPageResult {
  const SearchPageResult({
    required this.tracks,
    this.continuation,
  });

  final List<SongTrack> tracks;
  final String? continuation;
}

class ResolvedAudioStream {
  const ResolvedAudioStream({
    required this.url,
    required this.headers,
    required this.clientName,
    required this.itag,
    required this.mimeType,
    required this.bitrate,
    required this.expiresInSeconds,
    this.durationSeconds,
  });

  final String url;
  final Map<String, String> headers;
  final String clientName;
  final int itag;
  final String mimeType;
  final int bitrate;
  final int expiresInSeconds;
  final int? durationSeconds;

  String get summaryBadge {
    final kbps = (bitrate / 1000).round();
    final codec = mimeType.contains('mp4') ? 'AAC/M4A' : 'Audio';
    return '$codec · ${kbps}kbps · $clientName';
  }
}

class LyricLine {
  const LyricLine({
    required this.timestamp,
    required this.text,
  });

  final Duration? timestamp;
  final String text;
}

class LyricsResult {
  const LyricsResult({
    required this.lines,
    required this.isSynced,
    required this.provider,
    this.rawText = '',
  });

  final List<LyricLine> lines;
  final bool isSynced;
  final String provider;
  final String rawText;

  bool get isEmpty => lines.isEmpty && rawText.trim().isEmpty;
}

/// Parses duration strings like "3:45", "3.45", or "1:02:03" matching Kotlin's String.parseTime().
int? parseDurationSeconds(String? raw) {
  if (raw == null) return null;
  final match = RegExp(r'^(?:(\d+)[:.])?(\d+)[:.](\d{2})$').firstMatch(raw.trim());
  if (match == null) return null;
  final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
  final minutes = int.tryParse(match.group(2) ?? '0') ?? 0;
  final seconds = int.tryParse(match.group(3) ?? '0') ?? 0;
  return hours * 3600 + minutes * 60 + seconds;
}
