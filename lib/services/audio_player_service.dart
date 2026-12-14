import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import '../models/track.dart';
import 'innertube_client.dart';
import 'simpmusic_lyrics_service.dart';

class AudioPlayerService extends ChangeNotifier {
  AudioPlayerService({
    InnerTubeService? innerTube,
    SimpMusicLyricsService? lyricsService,
  })  : _innerTube = innerTube ?? InnerTubeService(),
        _lyricsService = lyricsService ?? SimpMusicLyricsService() {
    _bindPlayerStreams();
  }

  final InnerTubeService _innerTube;
  final SimpMusicLyricsService _lyricsService;
  final AudioPlayer _player = AudioPlayer();

  final List<StreamSubscription<dynamic>> _subs = [];
  List<SongTrack> _queue = const [];
  int _currentIndex = -1;
  int _requestToken = 0;

  AudioQualityPreference _quality = AudioQualityPreference.auto;
  ResolvedAudioStream? _currentStream;
  LyricsResult? _lyrics;
  bool _isLoadingTrack = false;
  bool _isLoadingLyrics = false;
  String? _errorMessage;

  AudioPlayer get player => _player;
  List<SongTrack> get queue => _queue;
  int get currentIndex => _currentIndex;
  SongTrack? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length) ? _queue[_currentIndex] : null;
  AudioQualityPreference get quality => _quality;
  ResolvedAudioStream? get currentStream => _currentStream;
  LyricsResult? get lyrics => _lyrics;
  bool get isLoadingTrack => _isLoadingTrack;
  bool get isLoadingLyrics => _isLoadingLyrics;
  String? get errorMessage => _errorMessage;

  bool get isPlaying => _player.playing;
  bool get hasNext => _currentIndex + 1 < _queue.length;
  bool get hasPrevious => _currentIndex > 0;

  Duration? get effectiveDuration {
    final metaSec = currentTrack?.durationSeconds ?? _currentStream?.durationSeconds;
    if (metaSec != null && metaSec > 0) {
      return Duration(seconds: metaSec);
    }
    return _player.duration;
  }

  void _bindPlayerStreams() {
    _subs.add(
      _player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed && !_isLoadingTrack) {
          if (hasNext) {
            unawaited(playNext());
          } else {
            unawaited(_player.pause());
            unawaited(_player.seek(Duration.zero));
          }
        }
        notifyListeners();
      }),
    );

    _subs.add(
      _player.currentIndexStream.listen((index) {
        if (index == null || _isLoadingTrack) return;
        if (index != _currentIndex && index >= 0 && index < _queue.length) {
          _currentIndex = index;
          unawaited(_loadAndPlayCurrent());
        }
      }),
    );

    _subs.add(
      _player.positionStream.listen((pos) {
        if (_isLoadingTrack || !_player.playing) return;
        final expected = effectiveDuration;
        final reported = _player.duration;
        if (expected != null &&
            expected > Duration.zero &&
            reported != null &&
            reported > expected + const Duration(seconds: 5) &&
            pos >= expected) {
          if (hasNext) {
            unawaited(playNext());
          } else {
            unawaited(_player.pause());
            unawaited(_player.seek(Duration.zero));
          }
        }
      }),
    );
  }

  Future<void> initAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  }

  void setQuality(AudioQualityPreference nextQuality) {
    if (_quality == nextQuality) return;
    _quality = nextQuality;
    notifyListeners();
  }

  Future<void> playQueue(List<SongTrack> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    _queue = List<SongTrack>.unmodifiable(tracks);
    _currentIndex = initialIndex.clamp(0, tracks.length - 1);
    await _loadAndPlayCurrent();
  }

  Future<void> playNext() async {
    if (!hasNext) return;
    _currentIndex++;
    await _loadAndPlayCurrent();
  }

  Future<void> playPrevious() async {
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }
    if (!hasPrevious) return;
    _currentIndex--;
    await _loadAndPlayCurrent();
  }

  Future<void> togglePlayPause() async {
    if (_player.playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> _loadAndPlayCurrent() async {
    final track = currentTrack;
    if (track == null) return;

    final token = ++_requestToken;
    _isLoadingTrack = true;
    _isLoadingLyrics = true;
    _errorMessage = null;
    _currentStream = null;
    _lyrics = null;
    notifyListeners();

    unawaited(_loadLyricsFor(track, token));

    try {
      final resolved = await _innerTube.resolveAudioStream(
        track.id,
        quality: _quality,
      );
      if (token != _requestToken) return;

      _currentStream = resolved;

      final sources = <AudioSource>[];
      for (var i = 0; i < _queue.length; i++) {
        final item = _queue[i];
        final itemSec = (i == _currentIndex)
            ? (item.durationSeconds ?? resolved.durationSeconds)
            : item.durationSeconds;
        final tag = MediaItem(
          id: item.id,
          title: item.title,
          artist: item.artist,
          album: item.album ?? 'Mochy Music',
          duration: (itemSec != null && itemSec > 0) ? Duration(seconds: itemSec) : null,
          artUri: item.thumbnailUrl != null ? Uri.tryParse(item.thumbnailUrl!) : null,
        );

        if (i == _currentIndex) {
          sources.add(
            AudioSource.uri(
              Uri.parse(resolved.url),
              headers: resolved.headers,
              tag: tag,
            ),
          );
        } else {
          sources.add(
            SilenceAudioSource(
              duration: const Duration(seconds: 1),
              tag: tag,
            ),
          );
        }
      }

      // ignore: deprecated_member_use
      final playlist = ConcatenatingAudioSource(children: sources);
      await _player.setAudioSource(playlist, initialIndex: _currentIndex);
      if (token != _requestToken) return;

      _isLoadingTrack = false;
      notifyListeners();
      await _player.play();
    } catch (e) {
      if (token != _requestToken) return;
      _isLoadingTrack = false;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
    }
  }

  Future<void> _loadLyricsFor(SongTrack track, int token) async {
    try {
      final result = await _lyricsService.getLyrics(
        track.id,
        durationSeconds: track.durationSeconds ?? 0,
      );
      if (token != _requestToken) return;
      _lyrics = result;
    } catch (_) {
      if (token != _requestToken) return;
      _lyrics = null;
    } finally {
      if (token == _requestToken) {
        _isLoadingLyrics = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    unawaited(_player.dispose());
    super.dispose();
  }
}
