import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/track.dart';
import 'innertube_client.dart';

class MusicPlaylist {
  const MusicPlaylist({
    required this.id,
    required this.name,
    required this.source,
    this.sourceUrl,
    this.coverUrl,
    required this.createdAtMs,
    required this.tracks,
  });

  final String id;
  final String name;
  final String source;
  final String? sourceUrl;
  final String? coverUrl;
  final int createdAtMs;
  final List<SongTrack> tracks;

  String? get effectiveCoverUrl {
    if (coverUrl != null && coverUrl!.isNotEmpty) return coverUrl;
    for (final t in tracks) {
      if (t.thumbnailUrl != null && t.thumbnailUrl!.isNotEmpty) {
        return t.thumbnailUrl;
      }
    }
    return null;
  }

  MusicPlaylist copyWith({
    String? name,
    String? coverUrl,
    List<SongTrack>? tracks,
  }) {
    return MusicPlaylist(
      id: id,
      name: name ?? this.name,
      source: source,
      sourceUrl: sourceUrl,
      coverUrl: coverUrl ?? this.coverUrl,
      createdAtMs: createdAtMs,
      tracks: tracks ?? this.tracks,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source,
        'sourceUrl': sourceUrl,
        'coverUrl': coverUrl,
        'createdAtMs': createdAtMs,
        'tracks': tracks
            .map(
              (t) => {
                'id': t.id,
                'title': t.title,
                'artist': t.artist,
                'album': t.album,
                'durationSeconds': t.durationSeconds,
                'thumbnailUrl': t.thumbnailUrl,
                'isExplicit': t.isExplicit,
                'isVideo': t.isVideo,
              },
            )
            .toList(),
      };

  factory MusicPlaylist.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'];
    final parsedTracks = <SongTrack>[];
    if (rawTracks is List) {
      for (final item in rawTracks) {
        if (item is Map<String, dynamic>) {
          final id = item['id'] as String? ?? '';
          if (id.isEmpty) continue;
          parsedTracks.add(
            SongTrack(
              id: id,
              title: item['title'] as String? ?? 'Unknown Title',
              artist: item['artist'] as String? ?? 'Unknown Artist',
              album: item['album'] as String?,
              durationSeconds: (item['durationSeconds'] as num?)?.toInt(),
              thumbnailUrl: item['thumbnailUrl'] as String?,
              isExplicit: item['isExplicit'] as bool? ?? false,
              isVideo: item['isVideo'] as bool? ?? false,
            ),
          );
        }
      }
    }

    return MusicPlaylist(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Lista sin nombre',
      source: json['source'] as String? ?? 'Local',
      sourceUrl: json['sourceUrl'] as String?,
      coverUrl: json['coverUrl'] as String?,
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      tracks: List<SongTrack>.unmodifiable(parsedTracks),
    );
  }
}

class PlaylistService extends ChangeNotifier {
  PlaylistService._();

  static final PlaylistService instance = PlaylistService._();

  final List<MusicPlaylist> _playlists = [];
  bool _initialized = false;
  Future<void>? _initFuture;
  File? _storageFile;

  List<MusicPlaylist> get playlists => List<MusicPlaylist>.unmodifiable(_playlists);

  MusicPlaylist? byId(String id) {
    for (final p in _playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> ensureInitialized() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _initInternal();
  }

  Future<void> _initInternal() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/mochy_playlists');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File('${dir.path}/playlists_index.json');
      _storageFile = file;

      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _playlists.clear();
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final pl = MusicPlaylist.fromJson(item);
              if (pl.id.isNotEmpty) {
                _playlists.add(pl);
              }
            }
          }
        }
      }
    } catch (_) {
      // Start with empty playlist list if file cannot be parsed.
    } finally {
      _initialized = true;
      notifyListeners();
    }
  }

  Future<void> _persist() async {
    final file = _storageFile;
    if (file == null) return;
    final encoded = jsonEncode(_playlists.map((p) => p.toJson()).toList());
    await file.writeAsString(encoded, flush: true);
  }

  Future<MusicPlaylist> createPlaylist(
    String name, {
    List<SongTrack> initialTracks = const [],
    String source = 'Local',
    String? sourceUrl,
  }) async {
    await ensureInitialized();
    final cleanName = name.trim().isEmpty ? 'Mi lista' : name.trim();
    final playlist = MusicPlaylist(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: cleanName,
      source: source,
      sourceUrl: sourceUrl,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      tracks: List<SongTrack>.unmodifiable(initialTracks),
    );
    _playlists.insert(0, playlist);
    await _persist();
    notifyListeners();
    return playlist;
  }

  Future<void> deletePlaylist(String playlistId) async {
    await ensureInitialized();
    _playlists.removeWhere((p) => p.id == playlistId);
    await _persist();
    notifyListeners();
  }

  Future<bool> addTrackToPlaylist(String playlistId, SongTrack track) async {
    await ensureInitialized();
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return false;
    final current = _playlists[idx];
    if (current.tracks.any((t) => t.id == track.id)) return false;
    _playlists[idx] = current.copyWith(
      tracks: List<SongTrack>.unmodifiable([...current.tracks, track]),
    );
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    await ensureInitialized();
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final current = _playlists[idx];
    _playlists[idx] = current.copyWith(
      tracks: List<SongTrack>.unmodifiable(
        current.tracks.where((t) => t.id != trackId).toList(),
      ),
    );
    await _persist();
    notifyListeners();
  }

  Future<MusicPlaylist> importFromInput(
    String rawInput, {
    String? customName,
    required InnerTubeService innerTube,
    void Function(int current, int total, String label)? onProgress,
  }) async {
    await ensureInitialized();
    final input = rawInput.trim();
    if (input.isEmpty) {
      throw Exception('Pega un enlace de YouTube/Spotify o una lista de canciones.');
    }

    final uri = Uri.tryParse(input);
    final host = uri?.host.toLowerCase() ?? '';

    if (host.contains('youtube.com') || host.contains('youtu.be')) {
      final listId = uri?.queryParameters['list'];
      if (listId == null || listId.isEmpty) {
        throw Exception('El enlace de YouTube no contiene un parametro list= valido.');
      }
      return _importYouTubePlaylist(
        listId,
        sourceUrl: input,
        customName: customName,
        onProgress: onProgress,
      );
    }

    if (host.contains('spotify.com')) {
      return _importSpotifyPlaylist(
        uri!,
        sourceUrl: input,
        customName: customName,
        innerTube: innerTube,
        onProgress: onProgress,
      );
    }

    return _importPlainTextLines(
      input,
      customName: customName,
      innerTube: innerTube,
      onProgress: onProgress,
    );
  }

  Future<MusicPlaylist> _importYouTubePlaylist(
    String listId, {
    required String sourceUrl,
    String? customName,
    void Function(int current, int total, String label)? onProgress,
  }) async {
    onProgress?.call(0, 1, 'Consultando lista en YouTube...');
    final browseId = listId.startsWith('VL') ? listId : 'VL$listId';
    final response = await http
        .post(
          Uri.parse('https://www.youtube.com/youtubei/v1/browse?prettyPrint=false'),
          headers: const {
            'Content-Type': 'application/json',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
          },
          body: jsonEncode({
            'context': {
              'client': {
                'clientName': 'WEB',
                'clientVersion': '2.20241126.01.00',
              },
            },
            'browseId': browseId,
          }),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('YouTube devolvio HTTP ${response.statusCode}.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Respuesta invalida de YouTube.');
    }

    final extractedTitle = _extractYouTubePlaylistTitle(decoded);
    final tracks = <SongTrack>[];
    final seenIds = <String>{};
    _collectYouTubeTracks(decoded, tracks, seenIds);

    if (tracks.isEmpty) {
      throw Exception('No se encontraron canciones publicas en esa lista de YouTube.');
    }

    onProgress?.call(tracks.length, tracks.length, 'Importadas ${tracks.length} canciones');
    final finalName = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : (extractedTitle ?? 'Lista de YouTube');

    return createPlaylist(
      finalName,
      initialTracks: tracks,
      source: 'YouTube',
      sourceUrl: sourceUrl,
    );
  }

  String? _extractYouTubePlaylistTitle(Map<String, dynamic> root) {
    final metadata = root['metadata'];
    if (metadata is Map<String, dynamic>) {
      final pmr = metadata['playlistMetadataRenderer'];
      if (pmr is Map<String, dynamic> && pmr['title'] is String) {
        return pmr['title'] as String;
      }
    }
    final header = root['header'];
    if (header is Map<String, dynamic>) {
      final phr = header['playlistHeaderRenderer'];
      if (phr is Map<String, dynamic>) {
        final title = phr['title'];
        if (title is Map<String, dynamic> && title['simpleText'] is String) {
          return title['simpleText'] as String;
        }
      }
    }
    return null;
  }

  void _collectYouTubeTracks(
    dynamic node,
    List<SongTrack> out,
    Set<String> seenIds,
  ) {
    if (node is List) {
      for (final item in node) {
        _collectYouTubeTracks(item, out, seenIds);
      }
      return;
    }
    if (node is! Map<String, dynamic>) return;

    final pvr = node['playlistVideoRenderer'];
    if (pvr is Map<String, dynamic>) {
      final videoId = pvr['videoId'] as String? ?? '';
      if (videoId.isNotEmpty && seenIds.add(videoId)) {
        final title = _readRunsText(pvr['title']) ?? 'Unknown Title';
        final artist = _readRunsText(pvr['shortBylineText']) ?? 'YouTube';
        final durationSec = int.tryParse((pvr['lengthSeconds'] ?? '').toString()) ??
            parseDurationSeconds(_readRunsText(pvr['lengthText']));
        out.add(
          SongTrack(
            id: videoId,
            title: title,
            artist: artist,
            durationSeconds: durationSec,
            thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
          ),
        );
      }
    }

    final mrlir = node['musicResponsiveListItemRenderer'];
    if (mrlir is Map<String, dynamic>) {
      final playlistItemData = mrlir['playlistItemData'];
      final videoId = (playlistItemData is Map<String, dynamic>)
          ? (playlistItemData['videoId'] as String? ?? '')
          : '';
      if (videoId.isNotEmpty && seenIds.add(videoId)) {
        final flexColumns = mrlir['flexColumns'];
        String title = 'Unknown Title';
        String artist = 'YouTube Music';
        if (flexColumns is List && flexColumns.isNotEmpty) {
          final col0 = flexColumns[0];
          if (col0 is Map<String, dynamic>) {
            final r0 = col0['musicResponsiveListItemFlexColumnRenderer'];
            if (r0 is Map<String, dynamic>) {
              title = _readRunsText(r0['text']) ?? title;
            }
          }
          if (flexColumns.length > 1) {
            final col1 = flexColumns[1];
            if (col1 is Map<String, dynamic>) {
              final r1 = col1['musicResponsiveListItemFlexColumnRenderer'];
              if (r1 is Map<String, dynamic>) {
                artist = _readRunsText(r1['text']) ?? artist;
              }
            }
          }
        }
        out.add(
          SongTrack(
            id: videoId,
            title: title,
            artist: artist,
            thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
          ),
        );
      }
    }

    for (final value in node.values) {
      _collectYouTubeTracks(value, out, seenIds);
    }
  }

  String? _readRunsText(dynamic container) {
    if (container is! Map<String, dynamic>) return null;
    if (container['simpleText'] is String) {
      return container['simpleText'] as String;
    }
    final runs = container['runs'];
    if (runs is List && runs.isNotEmpty) {
      final first = runs.first;
      if (first is Map<String, dynamic> && first['text'] is String) {
        return first['text'] as String;
      }
    }
    return null;
  }

  Future<MusicPlaylist> _importSpotifyPlaylist(
    Uri uri, {
    required String sourceUrl,
    String? customName,
    required InnerTubeService innerTube,
    void Function(int current, int total, String label)? onProgress,
  }) async {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final typeIdx = segments.indexWhere((s) => s == 'playlist' || s == 'album');
    if (typeIdx < 0 || typeIdx + 1 >= segments.length) {
      throw Exception('Enlace de Spotify no reconocido. Usa un enlace de playlist o album publico.');
    }
    final kind = segments[typeIdx];
    final spotifyId = segments[typeIdx + 1];

    onProgress?.call(0, 1, 'Leyendo lista de Spotify...');
    final embedResp = await http
        .get(
          Uri.parse('https://open.spotify.com/embed/$kind/$spotifyId'),
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
          },
        )
        .timeout(const Duration(seconds: 20));

    if (embedResp.statusCode < 200 || embedResp.statusCode >= 300) {
      throw Exception('Spotify devolvio HTTP ${embedResp.statusCode}. Asegurate de que sea publica.');
    }

    final match = RegExp(
      r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
      dotAll: true,
    ).firstMatch(embedResp.body);
    if (match == null) {
      throw Exception('No se pudieron extraer las canciones del enlace de Spotify.');
    }

    final nextData = jsonDecode(match.group(1)!);
    if (nextData is! Map<String, dynamic>) {
      throw Exception('Formato de datos inesperado en Spotify.');
    }

    final entity = nextData['props']?['pageProps']?['state']?['data']?['entity'];
    if (entity is! Map<String, dynamic>) {
      throw Exception('No se encontro el contenido de la playlist en Spotify.');
    }

    final spTitle = entity['title'] as String? ?? 'Lista de Spotify';
    final trackList = entity['trackList'];
    if (trackList is! List || trackList.isEmpty) {
      throw Exception('La lista de Spotify esta vacia.');
    }

    final queries = <String>[];
    for (final item in trackList) {
      if (item is Map<String, dynamic>) {
        final t = item['title'] as String? ?? '';
        final sub = item['subtitle'] as String? ?? '';
        final q = '$t $sub'.trim();
        if (q.isNotEmpty) queries.add(q);
      }
    }

    final resolvedTracks = <SongTrack>[];
    final seenIds = <String>{};
    final limit = queries.length > 60 ? 60 : queries.length;

    for (var i = 0; i < limit; i++) {
      final q = queries[i];
      onProgress?.call(i + 1, limit, q);
      try {
        final page = await innerTube.searchSongs(q);
        if (page.tracks.isNotEmpty) {
          final best = page.tracks.first;
          if (seenIds.add(best.id)) {
            resolvedTracks.add(best);
          }
        }
      } catch (_) {
        // Skip track if search temporarily fails.
      }
    }

    if (resolvedTracks.isEmpty) {
      throw Exception('No se pudieron emparejar canciones de Spotify en YouTube.');
    }

    final finalName = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : spTitle;

    return createPlaylist(
      finalName,
      initialTracks: resolvedTracks,
      source: 'Spotify',
      sourceUrl: sourceUrl,
    );
  }

  Future<MusicPlaylist> _importPlainTextLines(
    String rawText, {
    String? customName,
    required InnerTubeService innerTube,
    void Function(int current, int total, String label)? onProgress,
  }) async {
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      throw Exception('Escribe al menos una cancion por linea.');
    }

    final resolvedTracks = <SongTrack>[];
    final seenIds = <String>{};
    final limit = lines.length > 50 ? 50 : lines.length;

    for (var i = 0; i < limit; i++) {
      final q = lines[i];
      onProgress?.call(i + 1, limit, q);
      try {
        final page = await innerTube.searchSongs(q);
        if (page.tracks.isNotEmpty) {
          final best = page.tracks.first;
          if (seenIds.add(best.id)) {
            resolvedTracks.add(best);
          }
        }
      } catch (_) {
        // Skip unmatched line.
      }
    }

    if (resolvedTracks.isEmpty) {
      throw Exception('No se encontraron coincidencias para las canciones escritas.');
    }

    final finalName = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : 'Lista importada (${resolvedTracks.length})';

    return createPlaylist(
      finalName,
      initialTracks: resolvedTracks,
      source: 'Importada',
    );
  }
}