import 'package:flutter_test/flutter_test.dart';
import 'package:mochy_music/models/track.dart';
import 'package:mochy_music/services/innertube_client.dart';
import 'package:mochy_music/services/simpmusic_lyrics_service.dart';

void main() {
  test('parseDurationSeconds supports colon and dot formats', () {
    expect(parseDurationSeconds('3:45'), 225);
    expect(parseDurationSeconds('3.45'), 225);
    expect(parseDurationSeconds('1:02:03'), 3723);
    expect(parseDurationSeconds('invalid'), isNull);
  });

  test('InnerTubeService selects MP4 AAC ahead of WebM Opus for iOS AVPlayer', () {
    final streamingData = {
      'adaptiveFormats': [
        {
          'itag': 251,
          'mimeType': 'audio/webm; codecs="opus"',
          'bitrate': 160000,
          'audioQuality': 'AUDIO_QUALITY_MEDIUM',
          'url': 'https://example.com/opus',
        },
        {
          'itag': 140,
          'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
          'bitrate': 129000,
          'audioQuality': 'AUDIO_QUALITY_MEDIUM',
          'url': 'https://example.com/aac',
        },
      ],
    };

    final candidates = InnerTubeService.selectAudioFormatCandidates(streamingData);
    expect(candidates.first['itag'], 140);
  });

  test('SimpMusicLyricsService picks closest duration match and parses LRC', () {
    const entries = [
      SimpMusicLyricEntry(
        durationSeconds: 210,
        syncedLyrics: '[00:12.50] First line\n[00:18.00] Second line',
      ),
      SimpMusicLyricEntry(
        durationSeconds: 180,
        plainLyrics: 'Fallback plain',
      ),
    ];

    final result = SimpMusicLyricsService.pickBestLyrics(entries, durationSeconds: 208);
    expect(result, isNotNull);
    expect(result!.isSynced, isTrue);
    expect(result.lines.length, 2);
    expect(result.lines.first.timestamp, const Duration(seconds: 12, milliseconds: 500));
    expect(result.lines.first.text, 'First line');
  });
}
