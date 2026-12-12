import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/track.dart';
import '../services/audio_player_service.dart';
import '../services/innertube_client.dart';
import 'about_credits_screen.dart';
import 'player_screen.dart';

class HomeSearchScreen extends StatefulWidget {
  const HomeSearchScreen({
    super.key,
    required this.innerTube,
    required this.audioService,
  });

  final InnerTubeService innerTube;
  final AudioPlayerService audioService;

  @override
  State<HomeSearchScreen> createState() => _HomeSearchScreenState();
}

class _HomeSearchScreenState extends State<HomeSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  List<String> _suggestions = const [];
  List<SongTrack> _results = const [];
  String? _continuation;
  bool _isSearching = false;
  bool _isLoadingMore = false;
  String? _searchError;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final result = await widget.innerTube.searchSuggestions(value);
        if (!mounted) return;
        setState(() => _suggestions = result.queries);
      } catch (_) {
        // Ignore suggestion failures silently while typing.
      }
    });
  }

  Future<void> _submitSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _searchController.text = trimmed;
    FocusScope.of(context).unfocus();

    setState(() {
      _isSearching = true;
      _searchError = null;
      _suggestions = const [];
    });

    try {
      final page = await widget.innerTube.searchSongs(trimmed);
      if (!mounted) return;
      setState(() {
        _results = page.tracks;
        _continuation = page.continuation;
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _searchError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadMore() async {
    final token = _continuation;
    if (token == null || _isLoadingMore) return;
    setState(() => _isLoadingMore = true);
    try {
      final page = await widget.innerTube.searchSongs('', continuation: token);
      if (!mounted) return;
      final existingIds = _results.map((t) => t.id).toSet();
      final appended = page.tracks.where((t) => !existingIds.contains(t.id)).toList();
      setState(() {
        _results = [..._results, ...appended];
        _continuation = page.continuation;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  void _openPlayer() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(audioService: widget.audioService),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mochy Music'),
        actions: [
          ListenableBuilder(
            listenable: widget.audioService,
            builder: (context, _) {
              return PopupMenuButton<AudioQualityPreference>(
                tooltip: 'Audio Quality',
                icon: const Icon(Icons.high_quality_rounded),
                initialValue: widget.audioService.quality,
                onSelected: widget.audioService.setQuality,
                itemBuilder: (_) => AudioQualityPreference.values
                    .map(
                      (q) => PopupMenuItem(
                        value: q,
                        child: Text('Quality: ${q.label}'),
                      ),
                    )
                    .toList(),
              );
            },
          ),
          IconButton(
            tooltip: 'About & Credits',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AboutCreditsScreen(),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: _onQueryChanged,
              onSubmitted: _submitSearch,
              decoration: InputDecoration(
                hintText: 'Search YouTube Music...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _suggestions = const [];
                            _results = const [];
                            _continuation = null;
                          });
                        },
                      )
                    : null,
                filled: true,
                fillColor: const Color(0xFF1E1E2E),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFF313244)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFF313244)),
                ),
              ),
            ),
          ),
          Expanded(child: _buildBody()),
          _buildMiniPlayer(),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_suggestions.isNotEmpty) {
      return ListView.separated(
        itemCount: _suggestions.length,
        separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFF313244)),
        itemBuilder: (context, index) {
          final suggestion = _suggestions[index];
          return ListTile(
            leading: const Icon(Icons.search_rounded, color: Color(0xFFA6ADC8)),
            title: Text(suggestion),
            onTap: () => _submitSearch(suggestion),
          );
        },
      );
    }

    if (_isSearching) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }

    if (_searchError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _searchError!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFF38BA8)),
          ),
        ),
      );
    }

    if (_results.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.headphones_rounded, size: 56, color: Color(0xFFCBA6F7)),
              SizedBox(height: 14),
              Text(
                'Search songs via InnerTube & play with SimpMusic lyrics.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFA6ADC8), fontSize: 15),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: _results.length + (_continuation != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _results.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: _isLoadingMore
                  ? const CircularProgressIndicator.adaptive()
                  : OutlinedButton(
                      onPressed: _loadMore,
                      child: const Text('Load more'),
                    ),
            ),
          );
        }

        final track = _results[index];
        return ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: track.thumbnailUrl != null
                ? Image.network(
                    track.thumbnailUrl!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _thumbPlaceholder(),
                  )
                : _thumbPlaceholder(),
          ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${track.artist} · ${track.formattedDuration}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFA6ADC8)),
          ),
          onTap: () {
            widget.audioService.playQueue(_results, initialIndex: index);
            _openPlayer();
          },
        );
      },
    );
  }

  Widget _thumbPlaceholder() {
    return Container(
      width: 48,
      height: 48,
      color: const Color(0xFF313244),
      child: const Icon(Icons.music_note_rounded, color: Color(0xFFCBA6F7)),
    );
  }

  Widget _buildMiniPlayer() {
    return ListenableBuilder(
      listenable: widget.audioService,
      builder: (context, _) {
        final track = widget.audioService.currentTrack;
        if (track == null) return const SizedBox.shrink();

        return SafeArea(
          top: false,
          child: InkWell(
            onTap: _openPlayer,
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E2E),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF313244)),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: track.thumbnailUrl != null
                        ? Image.network(
                            track.thumbnailUrl!,
                            width: 42,
                            height: 42,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _thumbPlaceholder(),
                          )
                        : _thumbPlaceholder(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFA6ADC8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.audioService.isLoadingTrack)
                    const Padding(
                      padding: EdgeInsets.all(10),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                      ),
                    )
                  else
                    IconButton(
                      icon: Icon(
                        widget.audioService.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      onPressed: widget.audioService.togglePlayPause,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
