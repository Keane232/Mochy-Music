import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/track.dart';
import 'innertube_client.dart';

class DownloadedTrackEntry {
  const DownloadedTrackEntry({
    required this.track,
    required this.localAudioPath,
    this.localThumbPath,
    required this.downloadedAtMs,
    required this.fileSizeBytes,
  });

  final SongTrack track;
  final String localAudioPath;
  final String? localThumbPath;
  final int downloadedAtMs;
  final int fileSizeBytes;

  Map<String, dynamic> toJson() => {
        'id': track.id,
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'durationSeconds': track.durationSeconds,
        'thumbnailUrl': track.thumbnailUrl,
        'isExplicit': track.isExplicit,
        'isVideo': track.isVideo,
        'localAudioPath': localAudioPath,
        'localThumbPath': localThumbPath,
        'downloadedAtMs': downloadedAtMs,
        'fileSizeBytes': fileSizeBytes,
      };

  factory DownloadedTrackEntry.fromJson(Map<String, dynamic> json) {
    return DownloadedTrackEntry(
      track: SongTrack(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? 'Unknown Title',
        artist: json['artist'] as String? ?? 'Unknown Artist',
        album: json['album'] as String?,
        durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
        thumbnailUrl: json['thumbnailUrl'] as String?,
        isExplicit: json['isExplicit'] as bool? ?? false,
        isVideo: json['isVideo'] as bool? ?? false,
      ),
      localAudioPath: json['localAudioPath'] as String? ?? '',
      localThumbPath: json['localThumbPath'] as String?,
      downloadedAtMs: (json['downloadedAtMs'] as num?)?.toInt() ?? 0,
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

class DownloadService extends ChangeNotifier {
  DownloadService._();

  static final DownloadService instance = DownloadService._();

  final Map<String, DownloadedTrackEntry> _entries = {};
  final Map<String, double> _progress = {};
  final Set<String> _activeIds = {};
  final Map<String, String> _errors = {};

  bool _initialized = false;
  Future<void>? _initFuture;
  Directory? _downloadsDir;

  List<DownloadedTrackEntry> get entries {
    final list = _entries.values.toList()
      ..sort((a, b) => b.downloadedAtMs.compareTo(a.downloadedAtMs));
    return List<DownloadedTrackEntry>.unmodifiable(list);
  }

  List<SongTrack> get downloadedTracks =>
      entries.map((e) => e.track).toList(growable: false);

  bool isDownloaded(String trackId) => _entries.containsKey(trackId);
  bool isDownloading(String trackId) => _activeIds.contains(trackId);
  double? progressFor(String trackId) => _progress[trackId];
  String? errorFor(String trackId) => _errors[trackId];

  String? localAudioPathFor(String trackId) {
    final entry = _entries[trackId];
    if (entry == null) return null;
    final file = File(entry.localAudioPath);
    return file.existsSync() ? entry.localAudioPath : null;
  }

  String? localThumbPathFor(String trackId) {
    final path = _entries[trackId]?.localThumbPath;
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    return file.existsSync() ? path : null;
  }

  Future<void> ensureInitialized() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _initInternal();
  }

  Future<void> _initInternal() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/mochy_downloads');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _downloadsDir = dir;

      final indexFile = File('${dir.path}/downloads_index.json');
      if (await indexFile.exists()) {
        final raw = await indexFile.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          var dirty = false;
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final entry = DownloadedTrackEntry.fromJson(item);
              if (entry.track.id.isNotEmpty &&
                  entry.localAudioPath.isNotEmpty &&
                  File(entry.localAudioPath).existsSync()) {
                _entries[entry.track.id] = entry;
              } else {
                dirty = true;
              }
            }
          }
          if (dirty) {
            await _persistIndex();
          }
        }
      }
    } catch (_) {
      // Ignore corrupt index on startup and start clean.
    } finally {
      _initialized = true;
      notifyListeners();
    }
  }

  Future<void> _persistIndex() async {
    final dir = _downloadsDir;
    if (dir == null) return;
    final indexFile = File('${dir.path}/downloads_index.json');
    final payload = jsonEncode(_entries.values.map((e) => e.toJson()).toList());
    await indexFile.writeAsString(payload, flush: true);
  }

  Future<void> downloadTrack(
    SongTrack track, {
    InnerTubeService? innerTube,
    AudioQualityPreference quality = AudioQualityPreference.auto,
  }) async {
    await ensureInitialized();
    if (_activeIds.contains(track.id) || isDownloaded(track.id)) return;

    final dir = _downloadsDir;
    if (dir == null) return;

    _activeIds.add(track.id);
    _progress[track.id] = 0.0;
    _errors.remove(track.id);
    notifyListeners();

    final client = http.Client();
    final partFile = File('${dir.path}/${track.id}.m4a.part');
    final finalFile = File('${dir.path}/${track.id}.m4a');

    try {
      final yt = innerTube ?? InnerTubeService();
      final resolved = await yt.resolveAudioStream(track.id, quality: quality);

      final request = http.Request('GET', Uri.parse(resolved.url));
      if (resolved.headers['User-Agent'] != null) {
        request.headers['User-Agent'] = resolved.headers['User-Agent']!;
      }

      final response = await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final totalBytes = response.contentLength ?? 0;
      var receivedBytes = 0;
      var lastNotifiedBytes = 0;

      final sink = partFile.openWrite();
      await for (final chunk in response.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0 && receivedBytes - lastNotifiedBytes >= 65536) {
          lastNotifiedBytes = receivedBytes;
          _progress[track.id] = (receivedBytes / totalBytes).clamp(0.0, 0.99);
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();

      if (receivedBytes <= 0) {
        throw Exception('Empty audio file');
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalFile.path);

      String? localThumbPath;
      final thumbUrl = track.thumbnailUrl;
      if (thumbUrl != null && thumbUrl.isNotEmpty) {
        try {
          final thumbResp = await client
              .get(Uri.parse(thumbUrl))
              .timeout(const Duration(seconds: 10));
          if (thumbResp.statusCode == 200 && thumbResp.bodyBytes.isNotEmpty) {
            final thumbFile = File('${dir.path}/${track.id}.jpg');
            await thumbFile.writeAsBytes(thumbResp.bodyBytes, flush: true);
            localThumbPath = thumbFile.path;
          }
        } catch (_) {
          // Cover caching is best-effort.
        }
      }

      final savedTrack = SongTrack(
        id: track.id,
        title: track.title,
        artist: track.artist,
        album: track.album,
        durationSeconds: track.durationSeconds ?? resolved.durationSeconds,
        thumbnailUrl: track.thumbnailUrl,
        isExplicit: track.isExplicit,
        isVideo: track.isVideo,
      );

      _entries[track.id] = DownloadedTrackEntry(
        track: savedTrack,
        localAudioPath: finalFile.path,
        localThumbPath: localThumbPath,
        downloadedAtMs: DateTime.now().millisecondsSinceEpoch,
        fileSizeBytes: receivedBytes,
      );
      await _persistIndex();
    } catch (e) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      _errors[track.id] = e.toString().replaceFirst('Exception: ', '');
    } finally {
      client.close();
      _activeIds.remove(track.id);
      _progress.remove(track.id);
      notifyListeners();
    }
  }

  Future<void> deleteDownload(String trackId) async {
    await ensureInitialized();
    final entry = _entries.remove(trackId);
    if (entry != null) {
      final audioFile = File(entry.localAudioPath);
      if (await audioFile.exists()) {
        await audioFile.delete();
      }
      if (entry.localThumbPath != null) {
        final thumbFile = File(entry.localThumbPath!);
        if (await thumbFile.exists()) {
          await thumbFile.delete();
        }
      }
      await _persistIndex();
    }
    notifyListeners();
  }
}