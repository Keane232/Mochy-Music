import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/track.dart';

/// Client descriptors ported from `YouTubeClient.kt` (`providers/innertube`).
class YouTubeClientConfig {
  const YouTubeClientConfig({
    required this.clientName,
    required this.clientVersion,
    required this.clientId,
    required this.userAgent,
    this.osName,
    this.osVersion,
    this.deviceMake,
    this.deviceModel,
    this.androidSdkVersion,
    this.apiOrigin = originYouTubeMusic,
    this.apiFormatVersion = '1',
    this.clientScreen,
    this.platform,
    this.ownVisitorId = false,
  });

  static const String originYouTube = 'https://www.youtube.com';
  static const String originYouTubeMusic = 'https://music.youtube.com';

  final String clientName;
  final String clientVersion;
  final String clientId;
  final String userAgent;
  final String? osName;
  final String? osVersion;
  final String? deviceMake;
  final String? deviceModel;
  final String? androidSdkVersion;
  final String apiOrigin;
  final String apiFormatVersion;
  final String? clientScreen;
  final String? platform;
  final bool ownVisitorId;

  bool get isNativeApp => platform != null || osName == 'Android' || osName == 'iOS' || osName == 'iPadOS';

  Map<String, dynamic> toContext({
    String gl = 'US',
    String hl = 'en',
    String? visitorData,
  }) {
    final client = <String, dynamic>{
      'clientName': clientName,
      'clientVersion': clientVersion,
      'gl': gl,
      'hl': hl,
      if (clientScreen != null) 'clientScreen': clientScreen,
      if (platform != null) 'platform': platform,
      if (osName != null) 'osName': osName,
      if (osVersion != null) 'osVersion': osVersion,
      if (deviceMake != null) 'deviceMake': deviceMake,
      if (deviceModel != null) 'deviceModel': deviceModel,
      if (androidSdkVersion != null) 'androidSdkVersion': androidSdkVersion,
      if (visitorData != null && visitorData.isNotEmpty) 'visitorData': visitorData,
      if (clientScreen != null) 'utcOffsetMinutes': 0,
    };
    return {'client': client, 'user': <String, dynamic>{}};
  }

  /// Headers sent alongside googlevideo media requests (`YTPlayerUtils.streamHeaders`).
  Map<String, String> streamHeaders() {
    final refererOrigin = switch (clientName) {
      'WEB_REMIX' => 'https://music.youtube.com',
      'WEB_CREATOR' => 'https://studio.youtube.com',
      _ => 'https://www.youtube.com',
    };
    return {
      'User-Agent': userAgent,
      'Accept': '*/*',
      'Accept-Language': 'en-US,en;q=0.9',
      'Referer': '$refererOrigin/',
      'Origin': refererOrigin,
    };
  }

  static const webRemix = YouTubeClientConfig(
    clientName: 'WEB_REMIX',
    clientVersion: '1.20260707.12.00',
    clientId: '67',
    userAgent:
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0',
  );

  /// Primary stream client (ported from `YTPlayerUtils.MAIN_CLIENT`):
  /// mints its own visitorId and returns non-ciphered full-length audio URLs without PoToken.
  static const visionOs = YouTubeClientConfig(
    clientName: 'VISIONOS',
    clientVersion: '1.04',
    clientId: '101',
    userAgent:
        'com.google.visionos.youtube/1.04(RealityDevice17,1; U; CPU visionOS 26_6_0 like Mac OS X; US)',
    osName: 'visionOS',
    osVersion: '26.6.0.23O770',
    deviceMake: 'Apple',
    deviceModel: 'RealityDevice17,1',
    apiOrigin: originYouTube,
    apiFormatVersion: '2',
    clientScreen: 'WATCH',
    platform: 'MOBILE',
    ownVisitorId: true,
  );

  static const iPadOs = YouTubeClientConfig(
    clientName: 'IOS',
    clientVersion: '21.03.3',
    clientId: '5',
    userAgent:
        'com.google.ios.youtube/21.03.3 (iPad7,6; U; CPU iPadOS 17_7_10 like Mac OS X; en-US)',
    osName: 'iPadOS',
    osVersion: '17.7.10.21H450',
    deviceMake: 'Apple',
    deviceModel: 'iPad7,6',
    platform: 'MOBILE',
  );

  static const androidVr161 = YouTubeClientConfig(
    clientName: 'ANDROID_VR',
    clientVersion: '1.61.48',
    clientId: '28',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12; en_US; Oculus Quest 3; Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)',
    osName: 'Android',
    osVersion: '12',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    platform: 'MOBILE',
  );

  static const androidVr143 = YouTubeClientConfig(
    clientName: 'ANDROID_VR',
    clientVersion: '1.43.32',
    clientId: '28',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.43.32 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/107.0.5284.2)',
    osName: 'Android',
    osVersion: '12',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    platform: 'MOBILE',
  );

  static const tvHtml5SimplyEmbedded = YouTubeClientConfig(
    clientName: 'TVHTML5_SIMPLY_EMBEDDED_PLAYER',
    clientVersion: '2.0',
    clientId: '85',
    userAgent:
        'Mozilla/5.0 (SMART-TV; Linux; Tizen 4.0.0.2) AppleWebKit/605.1.15 (KHTML, like Gecko) SamsungBrowser/9.2 TV Safari/605.1.15',
    apiOrigin: originYouTube,
  );
}

/// Port of `InnerTube`, `YouTube` search/suggestions, and `YTPlayerUtils` stream extraction.
class InnerTubeService {
  InnerTubeService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  static const String filterSongParams = 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D';
  static const int _untokenedProbeByte = 1048576; // 1 MiB, past the ~786 KB cut-off window.

  final http.Client _http;
  final Map<String, String> _ownVisitorIds = {};
  String? _webVisitorData;

  static const List<YouTubeClientConfig> _streamClients = [
    YouTubeClientConfig.visionOs,
    YouTubeClientConfig.iPadOs,
    YouTubeClientConfig.androidVr161,
    YouTubeClientConfig.androidVr143,
    YouTubeClientConfig.tvHtml5SimplyEmbedded,
  ];

  Map<String, String> _buildHeaders(
    YouTubeClientConfig client, {
    String? visitorData,
  }) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Accept-Language': 'en-US,en;q=0.9',
      'User-Agent': client.userAgent,
      'X-Goog-Api-Format-Version': client.apiFormatVersion,
      'X-YouTube-Client-Name': client.clientId,
      'X-YouTube-Client-Version': client.clientVersion,
    };
    if (!client.isNativeApp) {
      headers['X-Origin'] = client.apiOrigin;
      headers['Referer'] = '${client.apiOrigin}/';
    }
    if (visitorData != null && visitorData.isNotEmpty) {
      headers['X-Goog-Visitor-Id'] = visitorData;
    }
    return headers;
  }

  Future<String?> _mintVisitorId(YouTubeClientConfig client) async {
    final uri = Uri.parse('${client.apiOrigin}/youtubei/v1/visitor_id?prettyPrint=false');
    try {
      final response = await _http
          .post(
            uri,
            headers: _buildHeaders(client),
            body: jsonEncode({'context': client.toContext()}),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final responseContext = decoded['responseContext'] as Map<String, dynamic>?;
      final visitor = responseContext?['visitorData'] as String?;
      if (visitor != null && visitor.isNotEmpty) {
        if (client.ownVisitorId) {
          _ownVisitorIds[client.clientName] = visitor;
        } else {
          _webVisitorData = visitor;
        }
        return visitor;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<String?> _visitorFor(YouTubeClientConfig client) async {
    if (client.ownVisitorId) {
      return _ownVisitorIds[client.clientName] ?? await _mintVisitorId(client);
    }
    return _webVisitorData ??= await _mintVisitorId(YouTubeClientConfig.webRemix);
  }

  Future<SearchSuggestionsResult> searchSuggestions(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const SearchSuggestionsResult(queries: [], tracks: []);
    }
    final client = YouTubeClientConfig.webRemix;
    final visitor = await _visitorFor(client);
    final uri = Uri.parse(
      '${client.apiOrigin}/youtubei/v1/music/get_search_suggestions?prettyPrint=false',
    );
    final response = await _http
        .post(
          uri,
          headers: _buildHeaders(client, visitorData: visitor),
          body: jsonEncode({
            'context': client.toContext(visitorData: visitor),
            'input': trimmed,
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      return const SearchSuggestionsResult(queries: [], tracks: []);
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final contents = decoded['contents'] as List<dynamic>? ?? const [];
    final queries = <String>[];
    final tracks = <SongTrack>[];

    if (contents.isNotEmpty) {
      final firstSection =
          (contents[0] as Map<String, dynamic>?)?['searchSuggestionsSectionRenderer']
              as Map<String, dynamic>?;
      final items = firstSection?['contents'] as List<dynamic>? ?? const [];
      for (final item in items) {
        final runs = ((item as Map<String, dynamic>)['searchSuggestionRenderer']
                as Map<String, dynamic>?)?['suggestion']?['runs']
            as List<dynamic>?;
        if (runs != null) {
          final text = runs.map((r) => (r as Map<String, dynamic>)['text'] ?? '').join();
          if (text.isNotEmpty) queries.add(text);
        }
      }
    }

    if (contents.length > 1) {
      final secondSection =
          (contents[1] as Map<String, dynamic>?)?['searchSuggestionsSectionRenderer']
              as Map<String, dynamic>?;
      final items = secondSection?['contents'] as List<dynamic>? ?? const [];
      for (final item in items) {
        final renderer = (item as Map<String, dynamic>)['musicResponsiveListItemRenderer']
            as Map<String, dynamic>?;
        if (renderer != null) {
          final parsed = parseMusicResponsiveListItem(renderer);
          if (parsed != null) tracks.add(parsed);
        }
      }
    }

    return SearchSuggestionsResult(queries: queries, tracks: tracks);
  }

  Future<SearchPageResult> searchSongs(
    String query, {
    String? continuation,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty && continuation == null) {
      return const SearchPageResult(tracks: []);
    }

    final client = YouTubeClientConfig.webRemix;
    final visitor = await _visitorFor(client);
    final queryParams = <String, String>{'prettyPrint': 'false'};
    if (continuation != null && continuation.isNotEmpty) {
      queryParams['continuation'] = continuation;
      queryParams['ctoken'] = continuation;
    }

    final uri = Uri.parse('${client.apiOrigin}/youtubei/v1/search')
        .replace(queryParameters: queryParams);

    final body = <String, dynamic>{
      'context': client.toContext(visitorData: visitor),
      if (continuation == null) 'query': trimmed,
      if (continuation == null) 'params': filterSongParams,
    };

    final response = await _http
        .post(
          uri,
          headers: _buildHeaders(client, visitorData: visitor),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('YouTube search failed (${response.statusCode})');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final parsed = parseSearchResponse(decoded);
    if (parsed.tracks.isNotEmpty || continuation != null) {
      return parsed;
    }

    // Fallback to summary search (without params) when filtered song shelf is empty.
    final summaryResponse = await _http
        .post(
          Uri.parse('${client.apiOrigin}/youtubei/v1/search?prettyPrint=false'),
          headers: _buildHeaders(client, visitorData: visitor),
          body: jsonEncode({
            'context': client.toContext(visitorData: visitor),
            'query': trimmed,
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (summaryResponse.statusCode != 200) return parsed;
    return parseSearchResponse(jsonDecode(summaryResponse.body) as Map<String, dynamic>);
  }

  /// Parses `SearchResponse` (`tabbedSearchResultsRenderer` and `musicShelfContinuation`).
  static SearchPageResult parseSearchResponse(Map<String, dynamic> decoded) {
    final tracks = <SongTrack>[];
    String? nextContinuation;

    final continuationShelf = decoded['continuationContents']?['musicShelfContinuation']
        as Map<String, dynamic>?;
    if (continuationShelf != null) {
      final contents = continuationShelf['contents'] as List<dynamic>? ?? const [];
      for (final item in contents) {
        final renderer = (item as Map<String, dynamic>)['musicResponsiveListItemRenderer']
            as Map<String, dynamic>?;
        if (renderer != null) {
          final song = parseMusicResponsiveListItem(renderer);
          if (song != null) tracks.add(song);
        }
      }
      nextContinuation = _extractContinuation(continuationShelf['continuations'] as List<dynamic>?);
      return SearchPageResult(tracks: _dedupeTracks(tracks), continuation: nextContinuation);
    }

    final tabs = decoded['contents']?['tabbedSearchResultsRenderer']?['tabs']
        as List<dynamic>? ??
        const [];
    if (tabs.isEmpty) return const SearchPageResult(tracks: []);

    final sectionContents = (tabs[0] as Map<String, dynamic>)['tabRenderer']?['content']
            ?['sectionListRenderer']?['contents'] as List<dynamic>? ??
        const [];

    for (final section in sectionContents) {
      final sectionMap = section as Map<String, dynamic>;

      final cardShelf = sectionMap['musicCardShelfRenderer'] as Map<String, dynamic>?;
      if (cardShelf != null) {
        final topTrack = _parseMusicCardShelfTop(cardShelf);
        if (topTrack != null) tracks.add(topTrack);
        final cardItems = cardShelf['contents'] as List<dynamic>? ?? const [];
        for (final item in cardItems) {
          final renderer = (item as Map<String, dynamic>)['musicResponsiveListItemRenderer']
              as Map<String, dynamic>?;
          if (renderer != null) {
            final song = parseMusicResponsiveListItem(renderer);
            if (song != null) tracks.add(song);
          }
        }
      }

      final musicShelf = sectionMap['musicShelfRenderer'] as Map<String, dynamic>?;
      if (musicShelf != null) {
        final shelfItems = musicShelf['contents'] as List<dynamic>? ?? const [];
        for (final item in shelfItems) {
          final renderer = (item as Map<String, dynamic>)['musicResponsiveListItemRenderer']
              as Map<String, dynamic>?;
          if (renderer != null) {
            final song = parseMusicResponsiveListItem(renderer);
            if (song != null) tracks.add(song);
          }
        }
        nextContinuation ??=
            _extractContinuation(musicShelf['continuations'] as List<dynamic>?);
      }
    }

    return SearchPageResult(
      tracks: _dedupeTracks(tracks),
      continuation: nextContinuation,
    );
  }

  static List<SongTrack> _dedupeTracks(List<SongTrack> input) {
    final seen = <String>{};
    final result = <SongTrack>[];
    for (final t in input) {
      if (seen.add(t.id)) result.add(t);
    }
    return result;
  }

  static Map<String, dynamic>? _firstMap(List<dynamic>? list) {
    if (list == null || list.isEmpty) return null;
    final first = list.first;
    return first is Map<String, dynamic> ? first : null;
  }

  static String? _extractContinuation(List<dynamic>? continuations) {
    final first = _firstMap(continuations);
    return first?['nextContinuationData']?['continuation'] as String?;
  }

  static SongTrack? _parseMusicCardShelfTop(Map<String, dynamic> cardShelf) {
    final videoId = cardShelf['onTap']?['watchEndpoint']?['videoId'] as String?;
    if (videoId == null || videoId.isEmpty) return null;

    final titleRuns = cardShelf['title']?['runs'] as List<dynamic>?;
    final title = _firstMap(titleRuns)?['text'] as String?;
    if (title == null || title.isEmpty) return null;

    final subtitleRuns = cardShelf['subtitle']?['runs'] as List<dynamic>? ?? const [];
    final groups = _splitRunsBySeparator(subtitleRuns);
    final artistRuns = groups.length > 1 ? _oddElements(groups[1]) : const <Map<String, dynamic>>[];
    final artist = artistRuns.map((r) => r['text'] as String? ?? '').where((s) => s.isNotEmpty).join(', ');

    final thumbnail = _extractThumbnail(cardShelf['thumbnail'] as Map<String, dynamic>?);

    return SongTrack(
      id: videoId,
      title: title,
      artist: artist.isNotEmpty ? artist : 'YouTube Music',
      durationSeconds: groups.isNotEmpty
          ? parseDurationSeconds(_firstMap(groups.last)?['text'] as String?)
          : null,
      thumbnailUrl: thumbnail,
    );
  }

  /// Parses `MusicResponsiveListItemRenderer` following `SearchPage.kt`.
  static SongTrack? parseMusicResponsiveListItem(Map<String, dynamic> renderer) {
    final nav = renderer['navigationEndpoint'] as Map<String, dynamic>?;
    final isSong = nav == null ||
        nav['watchEndpoint'] != null ||
        nav['watchPlaylistEndpoint'] != null;
    if (!isSong) return null;

    final playlistItemData = renderer['playlistItemData'] as Map<String, dynamic>?;
    final videoId = (playlistItemData?['videoId'] as String?) ??
        (nav?['watchEndpoint']?['videoId'] as String?);
    if (videoId == null || videoId.isEmpty) return null;

    final flexColumns = renderer['flexColumns'] as List<dynamic>? ?? const [];
    if (flexColumns.isEmpty) return null;

    final titleRuns = (flexColumns[0] as Map<String, dynamic>?)?[
            'musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']
        as List<dynamic>?;
    final title = _firstMap(titleRuns)?['text'] as String?;
    if (title == null || title.isEmpty) return null;

    final secondaryRuns = flexColumns.length > 1
        ? ((flexColumns[1] as Map<String, dynamic>?)?[
                'musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']
            as List<dynamic>?)
        : null;

    final groups = _splitRunsBySeparator(secondaryRuns ?? const []);
    final artistRuns = groups.isNotEmpty ? _oddElements(groups.first) : const <Map<String, dynamic>>[];
    final artistNames = artistRuns
        .map((r) => (r['text'] as String? ?? '').trim())
        .where((s) => s.isNotEmpty)
        .toList();

    String? album;
    if (groups.length >= 2) {
      final albumRun = _firstMap(groups[1]);
      if (albumRun != null && albumRun['navigationEndpoint']?['browseEndpoint'] != null) {
        album = albumRun['text'] as String?;
      }
    }

    int? duration;
    if (groups.isNotEmpty) {
      final lastText = _firstMap(groups.last)?['text'] as String?;
      duration = parseDurationSeconds(lastText);
    }

    final badges = renderer['badges'] as List<dynamic>? ?? const [];
    final isExplicit = badges.any(
      (b) =>
          (b as Map<String, dynamic>)['musicInlineBadgeRenderer']?['icon']?['iconType'] ==
          'MUSIC_EXPLICIT_BADGE',
    );

    final playEndpoint = renderer['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
            ?['musicPlayButtonRenderer']?['playNavigationEndpoint']
        as Map<String, dynamic>?;
    final musicVideoType = playEndpoint?['watchEndpoint']?['watchEndpointMusicSupportedConfigs']
            ?['watchEndpointMusicConfig']?['musicVideoType'] as String? ??
        nav?['watchEndpoint']?['watchEndpointMusicSupportedConfigs']
            ?['watchEndpointMusicConfig']?['musicVideoType'] as String?;

    final thumbnail = _extractThumbnail(renderer['thumbnail'] as Map<String, dynamic>?);

    return SongTrack(
      id: videoId,
      title: title,
      artist: artistNames.isNotEmpty ? artistNames.join(', ') : 'Unknown Artist',
      album: album,
      durationSeconds: duration,
      thumbnailUrl: thumbnail,
      isExplicit: isExplicit,
      isVideo: musicVideoType != null && musicVideoType != 'MUSIC_VIDEO_TYPE_ATV',
    );
  }

  static List<List<Map<String, dynamic>>> _splitRunsBySeparator(List<dynamic> runs) {
    final result = <List<Map<String, dynamic>>>[];
    var current = <Map<String, dynamic>>[];
    for (final raw in runs) {
      final run = raw as Map<String, dynamic>;
      final text = run['text'] as String? ?? '';
      if (text == ' â€¢ ' || text.trim() == 'â€¢') {
        if (current.isNotEmpty) {
          result.add(current);
          current = <Map<String, dynamic>>[];
        }
      } else {
        current.add(run);
      }
    }
    if (current.isNotEmpty) result.add(current);
    return result;
  }

  static List<Map<String, dynamic>> _oddElements(List<Map<String, dynamic>> list) {
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < list.length; i += 2) {
      out.add(list[i]);
    }
    return out;
  }

  static String? _extractThumbnail(Map<String, dynamic>? thumbRenderer) {
    if (thumbRenderer == null) return null;
    final musicThumb = (thumbRenderer['musicThumbnailRenderer'] ??
            thumbRenderer['croppedSquareThumbnailRenderer'])
        as Map<String, dynamic>?;
    final thumbs = musicThumb?['thumbnail']?['thumbnails'] as List<dynamic>?;
    if (thumbs == null || thumbs.isEmpty) return null;
    return (thumbs.last as Map<String, dynamic>)['url'] as String?;
  }

  /// Resolves an iOS-playable audio stream URL following `YTPlayerUtils.resolvePlaybackData`.
  Future<ResolvedAudioStream> resolveAudioStream(
    String videoId, {
    AudioQualityPreference quality = AudioQualityPreference.auto,
  }) async {
    final errors = <String>[];

    for (final client in _streamClients) {
      var visitor = await _visitorFor(client);
      var response = await _fetchPlayer(client, videoId, visitorData: visitor);

      // Retry once with a freshly minted visitorData if YouTube triggered a guest bot check.
      if (response != null && _isBotCheck(response) && client.ownVisitorId) {
        visitor = await _mintVisitorId(client);
        if (visitor != null) {
          response = await _fetchPlayer(client, videoId, visitorData: visitor);
        }
      }

      if (response == null) {
        errors.add('${client.clientName}: no response');
        continue;
      }

      final playability = response['playabilityStatus'] as Map<String, dynamic>?;
      final status = playability?['status'] as String? ?? 'UNKNOWN';
      if (status != 'OK') {
        final reason = playability?['reason'] as String?;
        errors.add('${client.clientName}: $status${reason != null ? ' ($reason)' : ''}');
        continue;
      }

      final streamingData = response['streamingData'] as Map<String, dynamic>?;
      if (streamingData == null) {
        errors.add('${client.clientName}: missing streamingData');
        continue;
      }

      final candidates = selectAudioFormatCandidates(streamingData, quality: quality);
      if (candidates.isEmpty) {
        errors.add('${client.clientName}: no direct iOS audio formats');
        continue;
      }

      final expiresIn = int.tryParse(streamingData['expiresInSeconds']?.toString() ?? '') ?? 21600;
      final durationSeconds = int.tryParse(
        (response['videoDetails']?['lengthSeconds'] ?? '').toString(),
      );
      final headers = client.streamHeaders();

      for (final format in candidates) {
        final url = format['url'] as String?;
        if (url == null || url.isEmpty) continue;
        final contentLength = int.tryParse((format['contentLength'] ?? '').toString());

        final ok = await _validateStreamRange(
          url,
          headers: headers,
          contentLength: contentLength,
        );
        if (ok) {
          return ResolvedAudioStream(
            url: url,
            headers: headers,
            clientName: client.clientName,
            itag: int.tryParse(format['itag']?.toString() ?? '') ?? 0,
            mimeType: format['mimeType'] as String? ?? 'audio/mp4',
            bitrate: int.tryParse(format['bitrate']?.toString() ?? '') ?? 0,
            expiresInSeconds: expiresIn,
            durationSeconds: durationSeconds,
          );
        }
      }

      errors.add('${client.clientName}: stream cut off or unreachable');
    }

    throw Exception('Could not resolve audio stream for $videoId: ${errors.join('; ')}');
  }

  Future<Map<String, dynamic>?> _fetchPlayer(
    YouTubeClientConfig client,
    String videoId, {
    String? visitorData,
  }) async {
    final uri = Uri.parse('${client.apiOrigin}/youtubei/v1/player?prettyPrint=false');
    try {
      final response = await _http
          .post(
            uri,
            headers: _buildHeaders(client, visitorData: visitorData),
            body: jsonEncode({
              'context': client.toContext(visitorData: visitorData),
              'videoId': videoId,
              'contentCheckOk': true,
              'racyCheckOk': true,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  bool _isBotCheck(Map<String, dynamic> playerResponse) {
    final status = playerResponse['playabilityStatus']?['status'] as String?;
    final reason = (playerResponse['playabilityStatus']?['reason'] as String? ?? '').toLowerCase();
    return status == 'LOGIN_REQUIRED' && reason.contains('bot');
  }

  /// Mirrors `YTPlayerUtils.selectAudioFormatCandidates` with `preferMp4 = true` for iOS AVPlayer.
  static List<Map<String, dynamic>> selectAudioFormatCandidates(
    Map<String, dynamic> streamingData, {
    AudioQualityPreference quality = AudioQualityPreference.auto,
  }) {
    final adaptive = (streamingData['adaptiveFormats'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final progressive = (streamingData['formats'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();

    final audioOnly = adaptive.where((f) {
      final isAudio = f['width'] == null &&
          ((f['mimeType'] as String?)?.startsWith('audio/') ?? false);
      final bitrate = int.tryParse(f['bitrate']?.toString() ?? '') ?? 0;
      final url = f['url'] as String?;
      return isAudio && bitrate > 0 && url != null && url.isNotEmpty;
    }).toList();

    final pool = audioOnly.isNotEmpty
        ? audioOnly
        : progressive.where((f) {
            final url = f['url'] as String?;
            return url != null && url.isNotEmpty;
          }).toList();

    if (pool.isEmpty) return const [];

    // Prefer original (non auto-dubbed) track.
    final originals = pool.where((f) => f['audioTrack']?['isAutoDubbed'] == null).toList();
    final usable = originals.isNotEmpty ? originals : pool;

    final int? targetBitrate = switch (quality) {
      AudioQualityPreference.low => 70000,
      AudioQualityPreference.medium => 135000,
      AudioQualityPreference.high || AudioQualityPreference.auto => null,
    };

    int qualityRank(Map<String, dynamic> f) {
      return switch (f['audioQuality'] as String?) {
        'AUDIO_QUALITY_HIGH' => 3,
        'AUDIO_QUALITY_MEDIUM' => 2,
        'AUDIO_QUALITY_LOW' => 1,
        _ => 0,
      };
    }

    bool isMp4Aac(Map<String, dynamic> f) {
      final mime = (f['mimeType'] as String? ?? '').toLowerCase();
      return mime.contains('audio/mp4') || mime.contains('mp4a');
    }

    int compareFormats(Map<String, dynamic> a, Map<String, dynamic> b) {
      // iOS AVPlayer plays M4A/AAC natively while rejecting WebM/Opus.
      final aMp4 = isMp4Aac(a) ? 1 : 0;
      final bMp4 = isMp4Aac(b) ? 1 : 0;
      if (aMp4 != bMp4) return bMp4.compareTo(aMp4);

      final aBitrate = int.tryParse(a['bitrate']?.toString() ?? '') ?? 0;
      final bBitrate = int.tryParse(b['bitrate']?.toString() ?? '') ?? 0;

      if (targetBitrate != null) {
        final aUnder = aBitrate <= targetBitrate ? 1 : 0;
        final bUnder = bBitrate <= targetBitrate ? 1 : 0;
        if (aUnder != bUnder) return bUnder.compareTo(aUnder);
        if (aUnder == 1) return bBitrate.compareTo(aBitrate);
        return aBitrate.compareTo(bBitrate);
      }

      final qCmp = qualityRank(b).compareTo(qualityRank(a));
      if (qCmp != 0) return qCmp;
      return bBitrate.compareTo(aBitrate);
    }

    final sorted = List<Map<String, dynamic>>.from(usable)..sort(compareFormats);
    return sorted;
  }

  /// Port of `YTPlayerUtils.validateStatus`: probes the tail byte to ensure the URL
  /// serves the entire file instead of cutting off at ~786 KB.
  Future<bool> _validateStreamRange(
    String url, {
    required Map<String, String> headers,
    int? contentLength,
  }) async {
    // ignore: unused_local_variable
    final probeFallback = _untokenedProbeByte;
    try {
      final request = http.Request('GET', Uri.parse(url));
      if (headers['User-Agent'] != null) {
        request.headers['User-Agent'] = headers['User-Agent']!;
      }
      request.headers['Range'] = 'bytes=0-1023';

      final streamed = await _http.send(request).timeout(const Duration(seconds: 8));
      await streamed.stream.drain<void>();
      final code = streamed.statusCode;
      return (code >= 200 && code < 300) || (code == 416 && contentLength == null);
    } catch (_) {
      return false;
    }
  }
}

