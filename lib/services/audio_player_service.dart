import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import '../models/track.dart';
import 'download_service.dart';
import 'innertube_client.dart';
import 'simpmusic_lyrics_service.dart';

class AudioPlayerService extends ChangeNotifier {
  AudioPlayerService({
    InnerTubeService? innerTube,
    SimpMusicLyricsService? lyricsService,
    DownloadService? downloadService,
  })  : _innerTube = innerTube ?? InnerTubeService(),
        _lyricsService = lyricsService ?? SimpMusicLyricsService(),
        _downloads = downloadService ?? DownloadService.instance {
    _bindPlayerStreams();
  }

  final InnerTubeService _innerTube;
  final SimpMusicLyricsService _lyricsService;
  final DownloadService _downloads;
  final AudioPlayer _player = AudioPlayer();

  final List<StreamSubscription<dynamic>> _subs = [];
  List<SongTrack> _queue = const [];
  int _currentIndex = -1;
  int _localIndex = 0;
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
        if (index == null || _isLoadingTrack || index == _localIndex) return;
        if (index > _localIndex && hasNext) {
          _currentIndex++;
          unawaited(_loadAndPlayCurrent());
        } else if (index < _localIndex && hasPrevious) {
          _currentIndex--;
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
    await _downloads.ensureInitialized();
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

  MediaItem _buildMediaItem(SongTrack item, {int? overrideDurationSec}) {
    final sec = overrideDurationSec ?? item.durationSeconds;
    final localThumb = _downloads.localThumbPathFor(item.id);
    final artUri = localThumb != null
        ? Uri.file(localThumb)
        : (item.thumbnailUrl != null ? Uri.tryParse(item.thumbnailUrl!) : null);

    return MediaItem(
      id: item.id,
      title: item.title,
      artist: item.artist,
      album: item.album ?? 'Mochy Music',
      duration: (sec != null && sec > 0) ? Duration(seconds: sec) : null,
      artUri: artUri,
    );
  }

  Future<void> _setAndPlayUri({
    required SongTrack track,
    required Uri activeUri,
    required Map<String, String> activeHeaders,
    required ResolvedAudioStream resolved,
  }) async {
    await _player.stop();

    final windowSources = <AudioSource>[];
    if (hasPrevious) {
      windowSources.add(
        AudioSource.uri(
          activeUri,
          headers: activeHeaders,
          tag: _buildMediaItem(_queue[_currentIndex - 1]),
        ),
      );
    }

    final expectedLocalIndex = windowSources.length;
    windowSources.add(
      AudioSource.uri(
        activeUri,
        headers: activeHeaders,
        tag: _buildMediaItem(
          track,
          overrideDurationSec: track.durationSeconds ?? resolved.durationSeconds,
        ),
      ),
    );

    if (hasNext) {
      windowSources.add(
        AudioSource.uri(
          activeUri,
          headers: activeHeaders,
          tag: _buildMediaItem(_queue[_currentIndex + 1]),
        ),
      );
    }

    _localIndex = expectedLocalIndex;
    // ignore: deprecated_member_use
    final playlist = ConcatenatingAudioSource(
      useLazyPreparation: true,
      children: windowSources,
    );
    await _player
        .setAudioSource(playlist, initialIndex: expectedLocalIndex)
        .timeout(const Duration(seconds: 15));
  }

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
      await _downloads.ensureInitialized();
      final localAudioPath = _downloads.localAudioPathFor(track.id);

      if (localAudioPath != null) {
        final resolved = ResolvedAudioStream(
          url: localAudioPath,
          headers: const {},
          clientName: 'OFFLINE',
          itag: 0,
          mimeType: 'audio/mp4',
          bitrate: 128000,
          expiresInSeconds: 0,
          durationSeconds: track.durationSeconds,
        );
        _currentStream = resolved;
        await _setAndPlayUri(
          track: track,
          activeUri: Uri.file(localAudioPath),
          activeHeaders: const {},
          resolved: resolved,
        );
        if (token != _requestToken) return;
        _isLoadingTrack = false;
        notifyListeners();
        await _player.play();
        return;
      }

      var resolved = await _innerTube.resolveAudioStream(
        track.id,
        quality: _quality,
      );
      if (token != _requestToken) return;

      _currentStream = resolved;
      final ua = resolved.headers['User-Agent'];
      final cleanHeaders = (ua != null && ua.isNotEmpty) ? {'User-Agent': ua} : const <String, String>{};

      try {
        await _setAndPlayUri(
          track: track,
          activeUri: Uri.parse(resolved.url),
          activeHeaders: cleanHeaders,
          resolved: resolved,
        );
      } catch (_) {
        if (token != _requestToken) return;
        // Reintentar una vez con calidad media si el primer flujo falla en AVPlayer
        final fallbackQuality = _quality == AudioQualityPreference.medium
            ? AudioQualityPreference.low
            : AudioQualityPreference.medium;
        resolved = await _innerTube.resolveAudioStream(
          track.id,
          quality: fallbackQuality,
        );
        if (token != _requestToken) return;
        _currentStream = resolved;
        final fbUa = resolved.headers['User-Agent'];
        final fbHeaders = (fbUa != null && fbUa.isNotEmpty) ? {'User-Agent': fbUa} : const <String, String>{};
        await _setAndPlayUri(
          track: track,
          activeUri: Uri.parse(resolved.url),
          activeHeaders: fbHeaders,
          resolved: resolved,
        );
      }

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