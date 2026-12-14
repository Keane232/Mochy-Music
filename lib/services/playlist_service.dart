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
    final tracks = <SongTrack>[];
    final seenIds = <String>{};
    String? extractedTitle;

    const webHeaders = {
      'Content-Type': 'application/json',
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
    };

    // 1. Para playlists fijas (PL..., OLAK...) intentar /browse primero
    if (!listId.startsWith('RD')) {
      try {
        final browseId = listId.startsWith('VL') ? listId : 'VL$listId';
        final response = await http
            .post(
              Uri.parse('https://www.youtube.com/youtubei/v1/browse?prettyPrint=false'),
              headers: webHeaders,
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

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            extractedTitle ??= _extractYouTubePlaylistTitle(decoded);
            _collectYouTubeTracks(decoded, tracks, seenIds);
          }
        }
      } catch (_) {
        // Continuar con /next como respaldo
      }
    }

    // 2. Para Mixes/Radios (RD...) o listas no devueltas por /browse, usar /next
    if (tracks.isEmpty) {
      onProgress?.call(0, 1, 'Resolviendo Mix / Cola de YouTube...');
      try {
        final nextResp = await http
            .post(
              Uri.parse('https://www.youtube.com/youtubei/v1/next?prettyPrint=false'),
              headers: webHeaders,
              body: jsonEncode({
                'context': {
                  'client': {
                    'clientName': 'WEB',
                    'clientVersion': '2.20241126.01.00',
                  },
                },
                'playlistId': listId,
              }),
            )
            .timeout(const Duration(seconds: 20));

        if (nextResp.statusCode >= 200 && nextResp.statusCode < 300) {
          final decoded = jsonDecode(nextResp.body);
          if (decoded is Map<String, dynamic>) {
            extractedTitle ??= _extractYouTubePlaylistTitle(decoded);
            _collectYouTubeTracks(decoded, tracks, seenIds);
          }
        }
      } catch (_) {
        // Continuar con YouTube Music WEB_REMIX
      }
    }

    // 3. Respaldo adicional con YouTube Music (WEB_REMIX)
    if (tracks.isEmpty) {
      try {
        final remixResp = await http
            .post(
              Uri.parse('https://music.youtube.com/youtubei/v1/next?prettyPrint=false'),
              headers: {
                ...webHeaders,
                'Origin': 'https://music.youtube.com',
                'Referer': 'https://music.youtube.com/',
              },
              body: jsonEncode({
                'context': {
                  'client': {
                    'clientName': 'WEB_REMIX',
                    'clientVersion': '1.20241127.01.00',
                  },
                },
                'playlistId': listId,
              }),
            )
            .timeout(const Duration(seconds: 20));

        if (remixResp.statusCode >= 200 && remixResp.statusCode < 300) {
          final decoded = jsonDecode(remixResp.body);
          if (decoded is Map<String, dynamic>) {
            extractedTitle ??= _extractYouTubePlaylistTitle(decoded);
            _collectYouTubeTracks(decoded, tracks, seenIds);
          }
        }
      } catch (_) {
        // Sin mas respaldos
      }
    }

    if (tracks.isEmpty) {
      throw Exception(
        'No se encontraron canciones publicas en esa lista de YouTube. Si es privada, cambiala a Publica u Oculta.',
      );
    }

    onProgress?.call(tracks.length, tracks.length, 'Importadas ${tracks.length} canciones');
    final defaultTitle = listId.startsWith('RD') ? 'Mix de YouTube' : 'Lista de YouTube';
    final finalName = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : (extractedTitle ?? defaultTitle);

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
    final contents = root['contents'];
    if (contents is Map<String, dynamic>) {
      final twoCol = contents['twoColumnWatchNextResults'];
      if (twoCol is Map<String, dynamic>) {
        final plOuter = twoCol['playlist'];
        if (plOuter is Map<String, dynamic>) {
          final plInner = plOuter['playlist'];
          if (plInner is Map<String, dynamic>) {
            if (plInner['title'] is String && (plInner['title'] as String).isNotEmpty) {
              return plInner['title'] as String;
            }
            final titleText = _readRunsText(plInner['titleText']);
            if (titleText != null && titleText.isNotEmpty) {
              return titleText;
            }
          }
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

    final ppvr = node['playlistPanelVideoRenderer'];
    if (ppvr is Map<String, dynamic>) {
      final videoId = ppvr['videoId'] as String? ?? '';
      if (videoId.isNotEmpty && seenIds.add(videoId)) {
        final title = _readRunsText(ppvr['title']) ?? 'Unknown Title';
        final artist = _readRunsText(ppvr['shortBylineText']) ??
            _readRunsText(ppvr['longBylineText']) ??
            'YouTube';
        final durationSec = parseDurationSeconds(_readRunsText(ppvr['lengthText']));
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

    final queryParams = <String, String>{};
    final pt = uri.queryParameters['pt'];
    if (pt != null && pt.isNotEmpty) {
      queryParams['pt'] = pt;
    }

    onProgress?.call(0, 1, 'Leyendo lista de Spotify...');
    const browserHeaders = {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
      'Accept-Language': 'en-US,en;q=0.9',
    };

    String? spTitle;
    final queries = <String>[];

    // 1. Intentar pagina embed de Spotify
    final embedUri = Uri.https(
      'open.spotify.com',
      '/embed/$kind/$spotifyId',
      queryParams.isEmpty ? null : queryParams,
    );
    final embedResp = await http
        .get(embedUri, headers: browserHeaders)
        .timeout(const Duration(seconds: 20));

    if (embedResp.statusCode >= 200 && embedResp.statusCode < 300) {
      final match = RegExp(
        r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
        dotAll: true,
      ).firstMatch(embedResp.body);
      if (match != null) {
        final nextData = jsonDecode(match.group(1)!);
        _extractSpotifyFromJson(nextData, queries, (t) => spTitle ??= t);
      }
    }

    // 2. Respaldo: pagina web principal de Spotify
    if (queries.isEmpty) {
      final webUri = Uri.https(
        'open.spotify.com',
        '/$kind/$spotifyId',
        queryParams.isEmpty ? null : queryParams,
      );
      final webResp = await http
          .get(webUri, headers: browserHeaders)
          .timeout(const Duration(seconds: 20));

      if (webResp.statusCode >= 200 && webResp.statusCode < 300) {
        final match = RegExp(
          r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
          dotAll: true,
        ).firstMatch(webResp.body);
        if (match != null) {
          final nextData = jsonDecode(match.group(1)!);
          _extractSpotifyFromJson(nextData, queries, (t) => spTitle ??= t);
        }

        if (queries.isEmpty) {
          final titleMatch = RegExp(r'<title>(.*?)</title>', dotAll: true)
              .firstMatch(webResp.body);
          if (titleMatch != null) {
            spTitle ??= titleMatch
                .group(1)!
                .replaceAll(RegExp(r'\s*\|\s*Spotify.*$'), '')
                .trim();
          }
          final ariaMatches = RegExp(
            r'aria-label="([^"]+)"[^>]*href="/track/[A-Za-z0-9]+"',
          ).allMatches(webResp.body);
          for (final m in ariaMatches) {
            final label = m.group(1)?.trim() ?? '';
            if (label.isNotEmpty && !queries.contains(label)) {
              queries.add(label);
            }
          }
        }
      }
    }

    if (queries.isEmpty) {
      throw Exception(
        'No se pudo leer la lista de Spotify. Verifica que la playlist sea publica (Spotify bloquea listas privadas o Mixes personalizados como Descubrimiento semanal).',
      );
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
        : (spTitle ?? 'Lista de Spotify');

    return createPlaylist(
      finalName,
      initialTracks: resolvedTracks,
      source: 'Spotify',
      sourceUrl: sourceUrl,
    );
  }

  void _extractSpotifyFromJson(
    dynamic node,
    List<String> outQueries,
    void Function(String title) onTitle,
  ) {
    if (node is List) {
      for (final item in node) {
        _extractSpotifyFromJson(item, outQueries, onTitle);
      }
      return;
    }
    if (node is! Map<String, dynamic>) return;

    final trackList = node['trackList'];
    if (trackList is List && trackList.isNotEmpty) {
      final candidateTitle = node['title'] ?? node['name'];
      if (candidateTitle is String && candidateTitle.trim().isNotEmpty) {
        onTitle(candidateTitle.trim());
      }
      for (final item in trackList) {
        if (item is Map<String, dynamic>) {
          final t = (item['title'] ?? item['name'] ?? '').toString().trim();
          var sub = (item['subtitle'] ?? '').toString().trim();
          if (sub.isEmpty && item['artists'] is List) {
            sub = (item['artists'] as List)
                .where((a) => a is Map)
                .map((a) => ((a as Map)['name'] ?? '').toString().trim())
                .where((s) => s.isNotEmpty)
                .join(', ');
          }
          final q = '$t $sub'.trim();
          if (q.isNotEmpty && !outQueries.contains(q)) {
            outQueries.add(q);
          }
        }
      }
    }

    final items = node['items'];
    if (items is List && items.isNotEmpty) {
      for (final entry in items) {
        if (entry is Map<String, dynamic>) {
          final trackObj = entry['track'] is Map<String, dynamic>
              ? entry['track'] as Map<String, dynamic>
              : entry;
          final name = (trackObj['name'] ?? '').toString().trim();
          final artists = trackObj['artists'];
          if (name.isNotEmpty && artists is List) {
            final artistNames = artists
                .where((a) => a is Map)
                .map((a) => ((a as Map)['name'] ?? '').toString().trim())
                .where((s) => s.isNotEmpty)
                .join(', ');
            final q = '$name $artistNames'.trim();
            if (q.isNotEmpty && !outQueries.contains(q)) {
              outQueries.add(q);
            }
          }
        }
      }
    }

    for (final val in node.values) {
      _extractSpotifyFromJson(val, outQueries, onTitle);
    }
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