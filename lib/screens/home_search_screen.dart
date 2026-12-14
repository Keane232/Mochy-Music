import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../models/track.dart';
import '../services/audio_player_service.dart';
import '../services/download_service.dart';
import '../services/innertube_client.dart';
import '../services/playlist_service.dart';
import 'about_credits_screen.dart';
import 'player_screen.dart';
import 'playlist_detail_screen.dart';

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
  final DownloadService _downloads = DownloadService.instance;
  final PlaylistService _playlists = PlaylistService.instance;
  Timer? _debounce;

  int _tabIndex = 0;

  // Home feed state
  static const List<String> _moodChips = [
    'Lo-Fi Chill',
    'J-Pop & Vocaloid',
    'Indie Rock',
    'Synthwave',
    'Pop Hits',
    'Electronic',
  ];
  String _selectedMood = 'Lo-Fi Chill';
  List<SongTrack> _homeTracks = const [];
  bool _isLoadingHome = false;

  // Search tab state
  List<String> _suggestions = const [];
  List<SongTrack> _results = const [];
  String? _continuation;
  bool _isSearching = false;
  bool _isLoadingMore = false;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    unawaited(_downloads.ensureInitialized());
    unawaited(_playlists.ensureInitialized());
    unawaited(_loadHomeFeed(_selectedMood));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadHomeFeed(String mood) async {
    setState(() {
      _selectedMood = mood;
      _isLoadingHome = true;
    });
    try {
      final page = await widget.innerTube.searchSongs(mood);
      if (!mounted) return;
      setState(() {
        _homeTracks = page.tracks.take(15).toList();
        _isLoadingHome = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingHome = false);
    }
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
      _tabIndex = 1;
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

  void _openPlaylistDetail(MusicPlaylist playlist) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailScreen(
          playlistId: playlist.id,
          audioService: widget.audioService,
          innerTube: widget.innerTube,
        ),
      ),
    );
  }

  Future<void> _handleDownloadTap(SongTrack track) async {
    if (_downloads.isDownloading(track.id)) return;
    if (_downloads.isDownloaded(track.id)) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E2E),
          title: const Text('Eliminar descarga offline?'),
          content: Text('Borrar "${track.title}" del almacenamiento local?'),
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
      if (confirm == true) {
        await _downloads.deleteDownload(track.id);
      }
      return;
    }

    await _downloads.downloadTrack(
      track,
      innerTube: widget.innerTube,
      quality: widget.audioService.quality,
    );
    if (!mounted) return;
    final err = _downloads.errorFor(track.id);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al descargar: $err')),
      );
    }
  }

  Future<void> _showAddToPlaylistSheet(SongTrack track) async {
    await _playlists.ensureInitialized();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E1E2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Agregar "${track.title}" a lista',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFF313244),
                    child: Icon(Icons.add_rounded, color: Color(0xFFCBA6F7)),
                  ),
                  title: const Text('Crear nueva lista con esta cancion'),
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await _showCreatePlaylistDialog(initialTrack: track);
                  },
                ),
                if (_playlists.playlists.isNotEmpty) ...[
                  const Divider(color: Color(0xFF313244)),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _playlists.playlists.length,
                      itemBuilder: (_, idx) {
                        final pl = _playlists.playlists[idx];
                        return ListTile(
                          leading: const Icon(
                            Icons.queue_music_rounded,
                            color: Color(0xFF94E2D5),
                          ),
                          title: Text(pl.name),
                          subtitle: Text('${pl.tracks.length} canciones'),
                          onTap: () async {
                            Navigator.of(sheetCtx).pop();
                            final added = await _playlists.addTrackToPlaylist(pl.id, track);
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  added
                                      ? 'Agregada a "${pl.name}"'
                                      : 'La cancion ya estaba en "${pl.name}"',
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showCreatePlaylistDialog({SongTrack? initialTrack}) async {
    final nameController = TextEditingController();
    final createdName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: const Text('Nueva lista de musica'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Nombre de la lista...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFCBA6F7),
              foregroundColor: const Color(0xFF11111B),
            ),
            onPressed: () => Navigator.of(ctx).pop(nameController.text),
            child: const Text('Crear'),
          ),
        ],
      ),
    );
    nameController.dispose();

    if (createdName != null && createdName.trim().isNotEmpty) {
      final pl = await _playlists.createPlaylist(
        createdName,
        initialTracks: initialTrack != null ? [initialTrack] : const [],
      );
      if (!mounted) return;
      setState(() => _tabIndex = 2);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lista "${pl.name}" creada.')),
      );
    }
  }

  Future<void> _showImportPlaylistSheet() async {
    final urlController = TextEditingController();
    final nameController = TextEditingController();
    bool isImporting = false;
    String statusText = '';
    double? progressValue;
    String? importError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E1E2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> startImport() async {
              if (isImporting) return;
              setSheetState(() {
                isImporting = true;
                importError = null;
                statusText = 'Iniciando importacion...';
                progressValue = null;
              });

              try {
                final playlist = await _playlists.importFromInput(
                  urlController.text,
                  customName: nameController.text,
                  innerTube: widget.innerTube,
                  onProgress: (cur, total, label) {
                    if (!ctx.mounted) return;
                    setSheetState(() {
                      statusText = '($cur/$total) $label';
                      progressValue = total > 0 ? (cur / total).clamp(0.0, 1.0) : null;
                    });
                  },
                );
                if (!ctx.mounted) return;
                Navigator.of(sheetCtx).pop();
                if (!mounted) return;
                setState(() => _tabIndex = 2);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Lista "${playlist.name}" importada (${playlist.tracks.length} canciones).',
                    ),
                  ),
                );
                _openPlaylistDetail(playlist);
              } catch (e) {
                if (!ctx.mounted) return;
                setSheetState(() {
                  isImporting = false;
                  importError = e.toString().replaceFirst('Exception: ', '');
                });
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.playlist_add_rounded, color: Color(0xFFCBA6F7)),
                        SizedBox(width: 10),
                        Text(
                          'Importar lista de musica',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Pega un enlace publico de YouTube, YouTube Music o Spotify, o escribe varias canciones (una por linea).',
                      style: TextStyle(fontSize: 13, color: Color(0xFFA6ADC8)),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: urlController,
                      enabled: !isImporting,
                      maxLines: 3,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: 'https://music.youtube.com/playlist?list=... o Spotify URL',
                        filled: true,
                        fillColor: const Color(0xFF181825),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nameController,
                      enabled: !isImporting,
                      decoration: InputDecoration(
                        hintText: 'Nombre personalizado (opcional)',
                        filled: true,
                        fillColor: const Color(0xFF181825),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    if (isImporting) ...[
                      const SizedBox(height: 14),
                      LinearProgressIndicator(
                        value: progressValue,
                        color: const Color(0xFFCBA6F7),
                        backgroundColor: const Color(0xFF313244),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Color(0xFF94E2D5)),
                      ),
                    ],
                    if (importError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        importError!,
                        style: const TextStyle(fontSize: 12, color: Color(0xFFF38BA8)),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFCBA6F7),
                          foregroundColor: const Color(0xFF11111B),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: isImporting ? null : startImport,
                        icon: const Icon(Icons.download_rounded),
                        label: Text(isImporting ? 'Importando...' : 'Importar lista'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    urlController.dispose();
    nameController.dispose();
  }

  String get _appBarTitle {
    switch (_tabIndex) {
      case 0:
        return 'Mochy Music';
      case 1:
        return 'Buscar';
      default:
        return 'Biblioteca';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_appBarTitle),
        actions: [
          IconButton(
            tooltip: 'Importar lista',
            icon: const Icon(Icons.playlist_add_rounded),
            onPressed: _showImportPlaylistSheet,
          ),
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
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([_downloads, _playlists]),
              builder: (context, _) {
                switch (_tabIndex) {
                  case 0:
                    return _buildHomeTab();
                  case 1:
                    return _buildSearchTab();
                  default:
                    return _buildLibraryTab();
                }
              },
            ),
          ),
          _buildMiniPlayer(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        backgroundColor: const Color(0xFF181825),
        indicatorColor: const Color(0xFF313244),
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: Color(0xFFCBA6F7)),
            label: 'Inicio',
          ),
          NavigationDestination(
            icon: Icon(Icons.search_rounded),
            selectedIcon: Icon(Icons.search_rounded, color: Color(0xFFCBA6F7)),
            label: 'Buscar',
          ),
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            selectedIcon: Icon(Icons.library_music_rounded, color: Color(0xFFCBA6F7)),
            label: 'Biblioteca',
          ),
        ],
      ),
    );
  }

  Widget _buildHomeTab() {
    final offlineTracks = _downloads.downloadedTracks;
    final savedPlaylists = _playlists.playlists;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        Row(
          children: [
            Expanded(
              child: _quickActionCard(
                icon: Icons.playlist_add_rounded,
                title: 'Importar lista',
                subtitle: 'YouTube o Spotify',
                accent: const Color(0xFFCBA6F7),
                onTap: _showImportPlaylistSheet,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _quickActionCard(
                icon: Icons.offline_pin_rounded,
                title: 'Offline (${offlineTracks.length})',
                subtitle: offlineTracks.isEmpty ? 'Sin descargas' : 'Reproducir todo',
                accent: const Color(0xFF94E2D5),
                onTap: () {
                  if (offlineTracks.isNotEmpty) {
                    widget.audioService.playQueue(offlineTracks, initialIndex: 0);
                    _openPlayer();
                  } else {
                    setState(() => _tabIndex = 2);
                  }
                },
              ),
            ),
          ],
        ),
        if (savedPlaylists.isNotEmpty) ...[
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Tus listas recientes',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _tabIndex = 2),
                child: const Text('Ver todas'),
              ),
            ],
          ),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: savedPlaylists.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, idx) {
                final pl = savedPlaylists[idx];
                final cover = pl.effectiveCoverUrl;
                return InkWell(
                  onTap: () => _openPlaylistDetail(pl),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: 120,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E2E),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF313244)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: cover != null
                              ? Image.network(
                                  cover,
                                  width: 104,
                                  height: 70,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => _playlistThumbFallback(),
                                )
                              : _playlistThumbFallback(),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          pl.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '${pl.tracks.length} pistas',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFFA6ADC8),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 20),
        const Text(
          'Explorar por estilo',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _moodChips.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final mood = _moodChips[idx];
              final selected = mood == _selectedMood;
              return ChoiceChip(
                label: Text(mood),
                selected: selected,
                selectedColor: const Color(0xFFCBA6F7),
                labelStyle: TextStyle(
                  color: selected ? const Color(0xFF11111B) : Colors.white,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
                onSelected: (_) => _loadHomeFeed(mood),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        if (_isLoadingHome)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator.adaptive()),
          )
        else
          ...List.generate(
            _homeTracks.length,
            (index) => _buildTrackTile(_homeTracks, index),
          ),
      ],
    );
  }

  Widget _quickActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E2E),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF313244)),
        ),
        child: Row(
          children: [
            Icon(icon, color: accent, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    subtitle,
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
          ],
        ),
      ),
    );
  }

  Widget _playlistThumbFallback() {
    return Container(
      width: 104,
      height: 70,
      color: const Color(0xFF313244),
      child: const Icon(Icons.queue_music_rounded, color: Color(0xFFCBA6F7)),
    );
  }

  Widget _buildSearchTab() {
    return Column(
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
        Expanded(child: _buildSearchResultsBody()),
      ],
    );
  }

  Widget _buildSearchResultsBody() {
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
                'Busca canciones, agregalas a tus listas o descargalas para escucharlas sin conexion.',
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
        return _buildTrackTile(_results, index);
      },
    );
  }

  Widget _buildLibraryTab() {
    final offlineTracks = _downloads.downloadedTracks;
    final savedPlaylists = _playlists.playlists;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFCBA6F7),
                  foregroundColor: const Color(0xFF11111B),
                ),
                onPressed: _showImportPlaylistSheet,
                icon: const Icon(Icons.playlist_add_rounded),
                label: const Text('Importar lista'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _showCreatePlaylistDialog(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nueva lista'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Icon(Icons.offline_pin_rounded, size: 18, color: Color(0xFF94E2D5)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Canciones descargadas (${offlineTracks.length})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            if (offlineTracks.isNotEmpty)
              TextButton.icon(
                onPressed: () {
                  widget.audioService.playQueue(offlineTracks, initialIndex: 0);
                  _openPlayer();
                },
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Play All'),
              ),
          ],
        ),
        if (offlineTracks.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Aun no tienes canciones descargadas.',
              style: TextStyle(color: Color(0xFFA6ADC8), fontSize: 13),
            ),
          )
        else
          ...List.generate(
            offlineTracks.length,
            (index) => _buildTrackTile(offlineTracks, index),
          ),
        const SizedBox(height: 18),
        Text(
          'Listas guardadas (${savedPlaylists.length})',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 8),
        if (savedPlaylists.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Importa una playlist de YouTube o Spotify, o crea una nueva para organizarla aqui.',
              style: TextStyle(color: Color(0xFFA6ADC8), fontSize: 13),
            ),
          )
        else
          ...savedPlaylists.map((pl) {
            final cover = pl.effectiveCoverUrl;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: cover != null
                    ? Image.network(
                        cover,
                        width: 50,
                        height: 50,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _thumbPlaceholder(size: 50),
                      )
                    : _thumbPlaceholder(size: 50),
              ),
              title: Text(
                pl.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${pl.tracks.length} canciones · ${pl.source}',
                style: const TextStyle(color: Color(0xFFA6ADC8)),
              ),
              trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFFA6ADC8)),
              onTap: () => _openPlaylistDetail(pl),
            );
          }),
      ],
    );
  }

  Widget _buildTrackTile(List<SongTrack> sourceList, int index) {
    final track = sourceList[index];
    final isDownloaded = _downloads.isDownloaded(track.id);
    final isDownloading = _downloads.isDownloading(track.id);
    final progress = _downloads.progressFor(track.id);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: _buildTrackThumb(track, size: 48),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Row(
        children: [
          if (isDownloaded) ...[
            const Icon(Icons.offline_pin_rounded, size: 14, color: Color(0xFF94E2D5)),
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
          IconButton(
            tooltip: 'Agregar a lista',
            icon: const Icon(
              Icons.playlist_add_rounded,
              color: Color(0xFFA6ADC8),
            ),
            onPressed: () => _showAddToPlaylistSheet(track),
          ),
          if (isDownloading)
            SizedBox(
              width: 36,
              height: 36,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  value: (progress != null && progress > 0) ? progress : null,
                  color: const Color(0xFF94E2D5),
                ),
              ),
            )
          else
            IconButton(
              tooltip: isDownloaded ? 'Descargada offline' : 'Descargar offline',
              icon: Icon(
                isDownloaded
                    ? Icons.download_done_rounded
                    : Icons.download_rounded,
                color: isDownloaded
                    ? const Color(0xFF94E2D5)
                    : const Color(0xFFA6ADC8),
              ),
              onPressed: () => _handleDownloadTap(track),
            ),
        ],
      ),
      onTap: () {
        widget.audioService.playQueue(sourceList, initialIndex: index);
        _openPlayer();
      },
    );
  }

  Widget _buildTrackThumb(SongTrack track, {required double size}) {
    final localThumb = _downloads.localThumbPathFor(track.id);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: localThumb != null
          ? Image.file(
              File(localThumb),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _thumbPlaceholder(size: size),
            )
          : (track.thumbnailUrl != null
              ? Image.network(
                  track.thumbnailUrl!,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _thumbPlaceholder(size: size),
                )
              : _thumbPlaceholder(size: size)),
    );
  }

  Widget _thumbPlaceholder({double size = 48}) {
    return Container(
      width: size,
      height: size,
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

        return InkWell(
          onTap: _openPlayer,
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E2E),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF313244)),
            ),
            child: Row(
              children: [
                _buildTrackThumb(track, size: 42),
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
        );
      },
    );
  }
}