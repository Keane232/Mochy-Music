import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../models/track.dart';
import '../services/audio_player_service.dart';
import '../services/download_service.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.audioService,
  });

  final AudioPlayerService audioService;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final DownloadService _downloads = DownloadService.instance;
  final ScrollController _lyricsScrollController = ScrollController();

  bool _showLyrics = false;
  int _lastAutoScrolledIndex = -1;

  bool _showTranslation = false;
  bool _isTranslating = false;
  String? _translatedTrackId;
  List<String> _translatedLines = const [];

  @override
  void dispose() {
    _lyricsScrollController.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String _cleanLyricText(String raw) {
    var text = raw.replaceAll(
      RegExp(r'<\d{1,2}:\d{2}(?::\d{2})?(?:\.\d{1,3})?>'),
      ' ',
    );
    text = text
        .replaceAll('&#x27;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  List<LyricLine> _cleanedLines(LyricsResult lyrics) {
    final cleaned = <LyricLine>[];
    for (final line in lyrics.lines) {
      final text = _cleanLyricText(line.text);
      if (text.isNotEmpty) {
        cleaned.add(LyricLine(timestamp: line.timestamp, text: text));
      }
    }
    return cleaned;
  }

  int _activeLyricIndex(List<LyricLine> lines, Duration position) {
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      final ts = lines[i].timestamp;
      if (ts != null && ts <= position) {
        active = i;
      }
    }
    return active;
  }

  void _scheduleLyricsAutoScroll(int activeIdx, int totalCount) {
    if (activeIdx < 0 || activeIdx == _lastAutoScrolledIndex) return;
    _lastAutoScrolledIndex = activeIdx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_lyricsScrollController.hasClients) return;
      final maxScroll = _lyricsScrollController.position.maxScrollExtent;
      if (maxScroll <= 0 || totalCount <= 1) return;
      final itemHeight = _showTranslation ? 64.0 : 42.0;
      final target = (activeIdx * itemHeight - 110.0).clamp(0.0, maxScroll);
      unawaited(
        _lyricsScrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  Future<void> _toggleTranslateLyrics(SongTrack track, List<LyricLine> lines) async {
    if (_isTranslating) return;

    if (_translatedTrackId == track.id && _translatedLines.length == lines.length) {
      setState(() => _showTranslation = !_showTranslation);
      return;
    }

    setState(() {
      _isTranslating = true;
      _showTranslation = true;
    });

    try {
      final joined = lines.map((l) => l.text).join('\n');
      final uri = Uri.parse(
        'https://translate.googleapis.com/translate_a/single'
        '?client=gtx&sl=auto&tl=es&dt=t&q=${Uri.encodeComponent(joined)}',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }

      final decoded = jsonDecode(resp.body);
      final buffer = StringBuffer();
      if (decoded is List && decoded.isNotEmpty && decoded[0] is List) {
        for (final segment in decoded[0] as List) {
          if (segment is List && segment.isNotEmpty && segment[0] is String) {
            buffer.write(segment[0]);
          }
        }
      }

      final split = buffer.toString().split('\n');
      if (!mounted) return;
      setState(() {
        _translatedTrackId = track.id;
        _translatedLines = split;
        _isTranslating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTranslating = false;
        _showTranslation = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo traducir la letra: $e')),
      );
    }
  }

  Future<void> _toggleDownload(SongTrack track) async {
    if (_downloads.isDownloading(track.id)) return;
    if (_downloads.isDownloaded(track.id)) {
      await _downloads.deleteDownload(track.id);
      return;
    }
    await _downloads.downloadTrack(
      track,
      quality: widget.audioService.quality,
    );
    if (!mounted) return;
    final err = _downloads.errorFor(track.id);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download failed: $err')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Now Playing'),
        actions: [
          ListenableBuilder(
            listenable: Listenable.merge([widget.audioService, _downloads]),
            builder: (context, _) {
              final track = widget.audioService.currentTrack;
              if (track == null) return const SizedBox.shrink();
              final isDownloading = _downloads.isDownloading(track.id);
              final isDownloaded = _downloads.isDownloaded(track.id);
              final progress = _downloads.progressFor(track.id);

              if (isDownloading) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        value: (progress != null && progress > 0) ? progress : null,
                        color: const Color(0xFF94E2D5),
                      ),
                    ),
                  ),
                );
              }

              return IconButton(
                tooltip: isDownloaded ? 'Remove offline copy' : 'Download offline',
                icon: Icon(
                  isDownloaded
                      ? Icons.download_done_rounded
                      : Icons.download_rounded,
                  color: isDownloaded ? const Color(0xFF94E2D5) : Colors.white,
                ),
                onPressed: () => _toggleDownload(track),
              );
            },
          ),
          IconButton(
            tooltip: _showLyrics ? 'Show Artwork' : 'Show SimpMusic Lyrics',
            icon: Icon(
              _showLyrics ? Icons.album_rounded : Icons.lyrics_rounded,
              color: _showLyrics ? const Color(0xFFCBA6F7) : Colors.white,
            ),
            onPressed: () {
              setState(() {
                _showLyrics = !_showLyrics;
                _lastAutoScrolledIndex = -1;
              });
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.audioService, _downloads]),
          builder: (context, _) {
            final track = widget.audioService.currentTrack;
            if (track == null) {
              return const Center(
                child: Text(
                  'Nothing playing yet.',
                  style: TextStyle(color: Color(0xFFA6ADC8)),
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Column(
                children: [
                  Expanded(
                    child: _showLyrics
                        ? _buildLyricsPanel(track)
                        : _buildArtworkPanel(track),
                  ),
                  const SizedBox(height: 16),
                  _buildTrackInfo(track),
                  const SizedBox(height: 12),
                  _buildProgressBar(),
                  const SizedBox(height: 12),
                  _buildControls(),
                  const SizedBox(height: 12),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildArtworkPanel(SongTrack track) {
    final localThumb = _downloads.localThumbPathFor(track.id);
    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E2E),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF313244)),
          ),
          clipBehavior: Clip.antiAlias,
          child: localThumb != null
              ? Image.file(
                  File(localThumb),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const _FallbackArt(),
                )
              : (track.thumbnailUrl != null
                  ? Image.network(
                      track.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const _FallbackArt(),
                    )
                  : const _FallbackArt()),
        ),
      ),
    );
  }

  Widget _buildLyricsPanel(SongTrack track) {
    final service = widget.audioService;
    if (service.isLoadingLyrics) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator.adaptive(),
            SizedBox(height: 12),
            Text(
              'Fetching lyrics from SimpMusic...',
              style: TextStyle(color: Color(0xFFA6ADC8)),
            ),
          ],
        ),
      );
    }

    final lyrics = service.lyrics;
    final lines = lyrics != null ? _cleanedLines(lyrics) : const <LyricLine>[];

    if (lyrics == null || lines.isEmpty) {
      return Center(
        child: Text(
          'No SimpMusic lyrics found for "${track.title}".',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFFA6ADC8)),
        ),
      );
    }

    final hasTranslation =
        _showTranslation && _translatedTrackId == track.id && _translatedLines.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF181825),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF313244)),
      ),
      child: StreamBuilder<Duration>(
        stream: service.player.positionStream,
        builder: (context, snapshot) {
          final position = snapshot.data ?? Duration.zero;
          final activeIdx = lyrics.isSynced
              ? _activeLyricIndex(lines, position)
              : -1;

          if (lyrics.isSynced) {
            _scheduleLyricsAutoScroll(activeIdx, lines.length);
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${lyrics.provider} · ${lyrics.isSynced ? 'Synced' : 'Plain'}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFCBA6F7),
                      ),
                    ),
                  ),
                  if (_isTranslating)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  else
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: hasTranslation
                            ? const Color(0xFF94E2D5)
                            : const Color(0xFFBAC2DE),
                      ),
                      onPressed: () => _toggleTranslateLyrics(track, lines),
                      icon: const Icon(Icons.translate_rounded, size: 16),
                      label: Text(
                        hasTranslation ? 'Ocultar ES' : 'Traducir ES',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.builder(
                  controller: _lyricsScrollController,
                  itemCount: lines.length,
                  itemBuilder: (context, index) {
                    final line = lines[index];
                    final isActive = index == activeIdx;
                    final translated = (hasTranslation && index < _translatedLines.length)
                        ? _translatedLines[index].trim()
                        : '';

                    return InkWell(
                      onTap: line.timestamp != null
                          ? () => service.seek(line.timestamp!)
                          : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              line.text,
                              style: TextStyle(
                                fontSize: isActive ? 19 : 16,
                                fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                                color: isActive
                                    ? Colors.white
                                    : const Color(0xFF9399B2),
                                height: 1.35,
                              ),
                            ),
                            if (translated.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                translated,
                                style: TextStyle(
                                  fontSize: isActive ? 14 : 13,
                                  fontStyle: FontStyle.italic,
                                  color: isActive
                                      ? const Color(0xFF94E2D5)
                                      : const Color(0xFF7F849C),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTrackInfo(SongTrack track) {
    final stream = widget.audioService.currentStream;
    final error = widget.audioService.errorMessage;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            if (widget.audioService.isLoadingTrack)
              const Padding(
                padding: EdgeInsets.only(left: 8),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          track.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, color: Color(0xFFBAC2DE)),
        ),
        if (stream != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF313244),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              stream.summaryBadge,
              style: const TextStyle(fontSize: 11, color: Color(0xFF94E2D5)),
            ),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(
            error,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Color(0xFFF38BA8)),
          ),
        ],
      ],
    );
  }

  Widget _buildProgressBar() {
    final player = widget.audioService.player;
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      builder: (context, posSnap) {
        final position = posSnap.data ?? Duration.zero;
        final total = widget.audioService.effectiveDuration ?? Duration.zero;
        final maxMs = total.inMilliseconds > 0 ? total.inMilliseconds.toDouble() : 1.0;
        final currentMs = position.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

        return Column(
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: const Color(0xFFCBA6F7),
                inactiveTrackColor: const Color(0xFF313244),
                thumbColor: Colors.white,
                trackHeight: 4,
              ),
              child: Slider(
                value: currentMs,
                max: maxMs,
                onChanged: (value) {
                  widget.audioService.seek(Duration(milliseconds: value.round()));
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatDuration(position),
                    style: const TextStyle(fontSize: 12, color: Color(0xFFA6ADC8)),
                  ),
                  Text(
                    _formatDuration(total),
                    style: const TextStyle(fontSize: 12, color: Color(0xFFA6ADC8)),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildControls() {
    final service = widget.audioService;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          iconSize: 36,
          onPressed: service.hasPrevious ? service.playPrevious : null,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        const SizedBox(width: 20),
        Container(
          decoration: const BoxDecoration(
            color: Color(0xFFCBA6F7),
            shape: BoxShape.circle,
          ),
          child: IconButton(
            iconSize: 40,
            color: const Color(0xFF11111B),
            onPressed: service.togglePlayPause,
            icon: Icon(
              service.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
        ),
        const SizedBox(width: 20),
        IconButton(
          iconSize: 36,
          onPressed: service.hasNext ? service.playNext : null,
          icon: const Icon(Icons.skip_next_rounded),
        ),
      ],
    );
  }
}

class _FallbackArt extends StatelessWidget {
  const _FallbackArt();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Icon(
        Icons.music_note_rounded,
        size: 72,
        color: Color(0xFFCBA6F7),
      ),
    );
  }
}