import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../models/track.dart';
import '../services/audio_player_service.dart';
import '../services/download_service.dart';
import '../services/innertube_client.dart';
import '../services/playlist_service.dart';
import 'player_screen.dart';

class PlaylistDetailScreen extends StatefulWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    required this.audioService,
    required this.innerTube,
  });

  final String playlistId;
  final AudioPlayerService audioService;
  final InnerTubeService innerTube;

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  final PlaylistService _playlists = PlaylistService.instance;
  final DownloadService _downloads = DownloadService.instance;
  bool _isBatchDownloading = false;

  void _openPlayer() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(audioService: widget.audioService),
      ),
    );
  }

  Future<void> _downloadAll(List<SongTrack> tracks) async {
    if (_isBatchDownloading) return;
    setState(() => _isBatchDownloading = true);
    try {
      for (final track in tracks) {
        if (!_downloads.isDownloaded(track.id) && !_downloads.isDownloading(track.id)) {
          await _downloads.downloadTrack(
            track,
            innerTube: widget.innerTube,
            quality: widget.audioService.quality,
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isBatchDownloading = false);
      }
    }
  }

  Future<void> _confirmDeletePlaylist(MusicPlaylist playlist) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: const Text('Eliminar lista'),
        content: Text('Eliminar "${playlist.name}" de tu biblioteca?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Eliminar',
              style: TextStyle(color: Color(0xFFF38BA8)),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _playlists.deletePlaylist(playlist.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_playlists, _downloads]),
      builder: (context, _) {
        final playlist = _playlists.byId(widget.playlistId);
        if (playlist == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Lista')),
            body: const Center(child: Text('Lista no encontrada.')),
          );
        }

        final coverUrl = playlist.effectiveCoverUrl;

        return Scaffold(
          appBar: AppBar(
            title: Text(playlist.name),
            actions: [
              IconButton(
                tooltip: 'Eliminar lista',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () => _confirmDeletePlaylist(playlist),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: coverUrl != null
                          ? Image.network(
                              coverUrl,
                              width: 84,
                              height: 84,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _coverFallback(),
                            )
                          : _coverFallback(),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            playlist.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${playlist.tracks.length} canciones · ${playlist.source}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFFA6ADC8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (playlist.tracks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFCBA6F7),
                            foregroundColor: const Color(0xFF11111B),
                          ),
                          onPressed: () {
                            widget.audioService.playQueue(playlist.tracks, initialIndex: 0);
                            _openPlayer();
                          },
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Reproducir'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        tooltip: 'Aleatorio',
                        onPressed: () {
                          final shuffled = List<SongTrack>.of(playlist.tracks)..shuffle();
                          widget.audioService.playQueue(shuffled, initialIndex: 0);
                          _openPlayer();
                        },
                        icon: const Icon(Icons.shuffle_rounded),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        tooltip: 'Descargar toda la lista',
                        onPressed: _isBatchDownloading
                            ? null
                            : () => _downloadAll(playlist.tracks),
                        icon: _isBatchDownloading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.download_for_offline_rounded),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 1, color: Color(0xFF313244)),
              Expanded(
                child: playlist.tracks.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Esta lista aun no tiene canciones. Agregalas desde la pestana Buscar con el boton +.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Color(0xFFA6ADC8)),
                          ),
                        ),
                      )
                    : ListView.builder(
                        itemCount: playlist.tracks.length,
                        itemBuilder: (context, index) {
                          final track = playlist.tracks[index];
                          final isDownloaded = _downloads.isDownloaded(track.id);
                          final isDownloading = _downloads.isDownloading(track.id);
                          final localThumb = _downloads.localThumbPathFor(track.id);

                          return ListTile(
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: localThumb != null
                                  ? Image.file(
                                      File(localThumb),
                                      width: 46,
                                      height: 46,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => _smallFallback(),
                                    )
                                  : (track.thumbnailUrl != null
                                      ? Image.network(
                                          track.thumbnailUrl!,
                                          width: 46,
                                          height: 46,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => _smallFallback(),
                                        )
                                      : _smallFallback()),
                            ),
                            title: Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Row(
                              children: [
                                if (isDownloaded) ...[
                                  const Icon(
                                    Icons.offline_pin_rounded,
                                    size: 14,
                                    color: Color(0xFF94E2D5),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    '${track.artist} · ${track.formattedDuration}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Color(0xFFA6ADC8)),
                                  ),
                                ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isDownloading)
                                  const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                else
                                  IconButton(
                                    icon: Icon(
                                      isDownloaded
                                          ? Icons.download_done_rounded
                                          : Icons.download_rounded,
                                      color: isDownloaded
                                          ? const Color(0xFF94E2D5)
                                          : const Color(0xFFA6ADC8),
                                    ),
                                    onPressed: () {
                                      if (!isDownloaded) {
                                        unawaited(
                                          _downloads.downloadTrack(
                                            track,
                                            innerTube: widget.innerTube,
                                            quality: widget.audioService.quality,
                                          ),
                                        );
                                      }
                                    },
                                  ),
                                IconButton(
                                  tooltip: 'Quitar de la lista',
                                  icon: const Icon(
                                    Icons.remove_circle_outline_rounded,
                                    color: Color(0xFFA6ADC8),
                                  ),
                                  onPressed: () {
                                    unawaited(
                                      _playlists.removeTrackFromPlaylist(
                                        playlist.id,
                                        track.id,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                            onTap: () {
                              widget.audioService.playQueue(
                                playlist.tracks,
                                initialIndex: index,
                              );
                              _openPlayer();
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _coverFallback() {
    return Container(
      width: 84,
      height: 84,
      color: const Color(0xFF313244),
      child: const Icon(Icons.queue_music_rounded, size: 38, color: Color(0xFFCBA6F7)),
    );
  }

  Widget _smallFallback() {
    return Container(
      width: 46,
      height: 46,
      color: const Color(0xFF313244),
      child: const Icon(Icons.music_note_rounded, color: Color(0xFFCBA6F7)),
    );
  }
}