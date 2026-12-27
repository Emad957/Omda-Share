import 'dart:io';
import 'dart:typed_data';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/utils.dart';
import '../../domain/models/device_info.dart';
import '../../domain/models/file_metadata.dart';
import '../../domain/models/transfer_session.dart';
import '../../services/media_discovery_service.dart';
import '../dialogs/smart_5ghz_upgrade_dialog.dart';
import '../widgets/app_ui.dart';
import 'preparations_screen.dart';
import 'qr_scanner_screen.dart';
import 'radar_discovery_screen.dart';
import 'transfer_screen.dart';

enum PickerTab { files, videos, apps, photos, music, contacts }

class SendPickerScreen extends StatefulWidget {
  final TransferController controller;
  final DeviceInfo? preSelectedPeer;
  final bool isAddMoreMode;

  const SendPickerScreen({
    super.key,
    required this.controller,
    this.preSelectedPeer,
    this.isAddMoreMode = false,
  });

  @override
  State<SendPickerScreen> createState() => _SendPickerScreenState();
}

class _SendPickerScreenState extends State<SendPickerScreen>
    with SingleTickerProviderStateMixin {
  PickerTab _activeTab = PickerTab.photos; // Start on Photos like user screenshot
  late final TabController _tabController;

  // Sub-filter selections
  String _photosSubFilter = 'recent'; // 'recent' or 'folders'
  String _appsSubFilter = 'installed'; // 'installed' or 'apks'
  String _filesSubFilter = 'documents'; // 'documents' or 'folders'
  String _videosSubFilter = 'all'; // 'all' or 'folders'

  // Search state
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  // Data caches
  List<DiscoveredMediaItem>? _photos;
  List<DiscoveredMediaItem>? _videos;
  List<DiscoveredAppItem>? _apps;
  List<DiscoveredMediaItem>? _music;
  List<DiscoveredMediaItem>? _documents;
  List<DiscoveredContactItem>? _contacts;
  bool _contactsPermissionDenied = false;
  bool _contactsPermanentlyDenied = false;

  // Progressive pagination + collapsible section state for Photos & Videos
  int _photosDisplayLimit = 180;
  int _videosDisplayLimit = 180;
  double _lastPhotoLoadMaxExtent = -1;
  double _lastVideoLoadMaxExtent = -1;
  final Set<String> _collapsedPhotoGroups = {};
  final Set<String> _collapsedVideoGroups = {};
  final Map<String, Future<Uint8List?>> _videoThumbFutures = {};
  final Map<String, Future<Uint8List?>> _appIconFutures = {};
  final Map<String, FileMetadata> _contactVcardCache = {};

  // Cached grouping to keep selection taps instant even with 10,000+ items
  Map<String, List<DiscoveredMediaItem>>? _cachedPhotoGroups;
  List<DiscoveredMediaItem>? _cachedPhotoSource;
  String _cachedPhotoFilter = '';
  String _cachedPhotoQuery = '';
  String _cachedPhotoLang = '';
  int _cachedPhotoLimit = 0;

  Map<String, List<DiscoveredMediaItem>>? _cachedVideoGroups;
  List<DiscoveredMediaItem>? _cachedVideoSource;
  String _cachedVideoFilter = '';
  String _cachedVideoQuery = '';
  String _cachedVideoLang = '';
  int _cachedVideoLimit = 0;

  // Folder Explorer State
  String? _currentFolderPath;
  final List<String> _folderPathHistory = [];
  List<DiscoveredFolderEntry>? _currentFolderContents;
  bool _loadingFolder = false;
  int _folderLoadSeq = 0;

  final Set<PickerTab> _loadingTabs = {};
  bool get _isActiveTabLoading => _loadingTabs.contains(_activeTab);
  bool _isBatchSelecting = false;
  bool _isDraggingOver = false;
  bool _isAddingDrop = false;

  @override
  void initState() {
    super.initState();
    if (!Platform.isAndroid) {
      _activeTab = PickerTab.files;
      _filesSubFilter = 'folders';
    }
    _tabController = TabController(
      length: PickerTab.values.length,
      initialIndex: _activeTab.index,
      vsync: this,
    );
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        setState(() {
          _activeTab = PickerTab.values[_tabController.index];
        });
        _loadActiveTabData();
      }
    });

    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.trim().toLowerCase();
      });
    });

    if (Platform.isAndroid) {
      _loadActiveTabData();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadActiveTabData() async {
    final tab = _activeTab;
    if (_loadingTabs.contains(tab)) return;

    switch (tab) {
      case PickerTab.photos:
        if (_photos != null) return;
        setState(() => _loadingTabs.add(tab));
        try {
          final items = await MediaDiscoveryService.fetchMediaItems('photos');
          if (!mounted) return;
          setState(() => _photos = items);
        } catch (_) {
        } finally {
          if (mounted) setState(() => _loadingTabs.remove(tab));
        }
        break;
      case PickerTab.videos:
        if (_videos != null) return;
        setState(() => _loadingTabs.add(tab));
        try {
          final items = await MediaDiscoveryService.fetchMediaItems('videos');
          if (!mounted) return;
          setState(() => _videos = items);
        } catch (_) {
        } finally {
          if (mounted) setState(() => _loadingTabs.remove(tab));
        }
        break;
      case PickerTab.apps:
        final needApps = _apps == null;
        final needApks = _appsSubFilter == 'apks' && _documents == null;
        if (!needApps && !needApks) return;
        setState(() => _loadingTabs.add(tab));
        try {
          if (needApps) {
            final items = await MediaDiscoveryService.fetchInstalledApps();
            if (!mounted) return;
            setState(() => _apps = items);
          }
          if (needApks) {
            final docs = await MediaDiscoveryService.fetchMediaItems('documents');
            if (!mounted) return;
            setState(() => _documents = docs);
          }
        } catch (_) {
        } finally {
          if (mounted) setState(() => _loadingTabs.remove(tab));
        }
        break;
      case PickerTab.music:
        if (_music != null) return;
        setState(() => _loadingTabs.add(tab));
        try {
          final items = await MediaDiscoveryService.fetchMediaItems('audio');
          if (!mounted) return;
          setState(() => _music = items);
        } catch (_) {
        } finally {
          if (mounted) setState(() => _loadingTabs.remove(tab));
        }
        break;
      case PickerTab.files:
        if (_filesSubFilter == 'documents' && _documents == null) {
          setState(() => _loadingTabs.add(tab));
          try {
            final items = await MediaDiscoveryService.fetchMediaItems('documents');
            if (!mounted) return;
            setState(() => _documents = items);
          } catch (_) {
          } finally {
            if (mounted) setState(() => _loadingTabs.remove(tab));
          }
        } else if (_filesSubFilter == 'folders' && _currentFolderContents == null) {
          await _loadFolderContents(_currentFolderPath);
        }
        break;
      case PickerTab.contacts:
        if (_contacts != null) return;
        setState(() => _loadingTabs.add(tab));
        try {
          _contactsPermissionDenied = false;
          _contactsPermanentlyDenied = false;
          final items = await MediaDiscoveryService.fetchContacts();
          if (!mounted) return;
          setState(() => _contacts = items);
        } catch (_) {
        } finally {
          if (mounted) setState(() => _loadingTabs.remove(tab));
        }
        break;
    }
  }

  Future<void> _loadFolderContents([String? path]) async {
    final seq = ++_folderLoadSeq;
    setState(() => _loadingFolder = true);
    try {
      final entries = await MediaDiscoveryService.fetchFolderContents(path);
      if (!mounted || seq != _folderLoadSeq) return;
      setState(() {
        _currentFolderPath = path;
        _currentFolderContents = entries;
      });
    } catch (_) {
    } finally {
      if (mounted && seq == _folderLoadSeq) {
        setState(() => _loadingFolder = false);
      }
    }
  }

  void _navigateToFolder(String path) {
    if (_currentFolderPath != null) {
      _folderPathHistory.add(_currentFolderPath!);
    }
    _loadFolderContents(path);
  }

  void _navigateFolderUp() {
    if (_folderPathHistory.isNotEmpty) {
      final prev = _folderPathHistory.removeLast();
      _loadFolderContents(prev);
    } else {
      _loadFolderContents(null);
    }
  }

  void _handleSend() {
    if (widget.controller.selectedFiles.isEmpty) return;

    if (widget.preSelectedPeer != null) {
      if (widget.isAddMoreMode) {
        final active = widget.controller.activeSession;
        final isRunning = active != null &&
            (active.status == TransferStatus.transferring ||
             active.status == TransferStatus.paused ||
             active.status == TransferStatus.connecting ||
             active.status == TransferStatus.waitingApproval);

        if (isRunning) {
          final files = List<FileMetadata>.from(widget.controller.selectedFiles);
          widget.controller.clearSelectedFiles();
          widget.controller.queueFilesForActivePeer(files);
          Navigator.pop(context);
          final strings = AppStrings.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(strings.queuedNotice(files.length)),
              backgroundColor: AppTheme.primaryColor,
              duration: const Duration(seconds: 3),
            ),
          );
        } else {
          final peer = widget.preSelectedPeer!;
          Navigator.pop(context);
          widget.controller.sendToDevice(peer);
        }
      } else {
        Smart5GhzUpgradeDialog.proceedOrUpgrade(
          context: context,
          controller: widget.controller,
          peer: widget.preSelectedPeer!,
          onNavigateToTransfer: () {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (_) => TransferScreen(controller: widget.controller),
              ),
            );
          },
        );
      }
    } else if (!Platform.isAndroid && !Platform.isIOS) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RadarDiscoveryScreen(controller: widget.controller),
        ),
      );
    } else {
      PreparationsScreen.proceed(
        context: context,
        isSender: true,
        onReadyBuilder: () => QrScannerScreen(controller: widget.controller),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final selectedCount = widget.controller.selectedFiles.length;
        final totalBytes = widget.controller.selectedFiles.fold<int>(
          0,
          (sum, f) => sum + f.size,
        );

        if (!Platform.isAndroid) {
          return _buildDesktopPickerScaffold(
            strings,
            isDark,
            selectedCount,
            totalBytes,
          );
        }

        final inSubfolder = _activeTab == PickerTab.files &&
            _filesSubFilter == 'folders' &&
            _currentFolderPath != null;

        return PopScope(
          canPop: !inSubfolder,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && inSubfolder) {
              _navigateFolderUp();
            }
          },
          child: Scaffold(
            backgroundColor: isDark ? AppTheme.darkBackground : Colors.white,
            appBar: _buildAppBar(strings, isDark, selectedCount),
            body: Column(
              children: [
                // ── Tab Bar (FILES | VIDEOS | APPS | PHOTOS | MUSIC) ──
                _buildCategoryTabBar(strings, isDark),

                // ── Sub-Filters Row (Recent | Folders | Installed...) ──
                _buildSubFiltersRow(strings, isDark),

                // ── Tab Content Area ────────────────────────────────
                Expanded(
                  child: _isActiveTabLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              AppTheme.primaryColor,
                            ),
                          ),
                        )
                      : TabBarView(
                          controller: _tabController,
                          physics: const NeverScrollableScrollPhysics(), // Scroll inside tab
                          children: [
                            _buildFilesTab(strings, isDark),
                            _buildVideosTab(strings, isDark),
                            _buildAppsTab(strings, isDark),
                            _buildPhotosTab(strings, isDark),
                            _buildMusicTab(strings, isDark),
                            _buildContactsTab(strings, isDark),
                          ],
                        ),
                ),

                // ── Bottom Next / Send Bar ──────────────────────────
                _buildBottomBar(strings, isDark, selectedCount, totalBytes),
              ],
            ),
          ),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(
    AppStrings strings,
    bool isDark,
    int selectedCount,
  ) {
    if (_isSearching) {
      return AppBar(
        backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: AppBackIcon(
            size: 20,
            color: isDark ? Colors.white : AppTheme.textLight,
          ),
          onPressed: () {
            setState(() {
              _isSearching = false;
              _searchController.clear();
              _searchQuery = '';
            });
          },
        ),
        title: TextField(
          controller: _searchController,
          autofocus: true,
          style: TextStyle(
            color: isDark ? Colors.white : AppTheme.textLight,
            fontSize: 16,
          ),
          decoration: InputDecoration(
            hintText: strings.searchFilesHint,
            hintStyle: TextStyle(
              color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
            ),
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (_searchController.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear_rounded),
              onPressed: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
              },
            ),
        ],
      );
    }

    return AppBar(
      backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      leading: IconButton(
        icon: AppBackIcon(
          size: 20,
          color: isDark ? Colors.white : AppTheme.textLight,
        ),
        onPressed: () {
          if (_activeTab == PickerTab.files &&
              _filesSubFilter == 'folders' &&
              _currentFolderPath != null) {
            _navigateFolderUp();
          } else {
            Navigator.pop(context);
          }
        },
      ),
      title: Text(
        widget.isAddMoreMode
            ? strings.addFilesToTransfer
            : strings.selectFiles,
        style: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: isDark ? Colors.white : AppTheme.textLight,
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.search_rounded, size: 24),
          color: isDark ? Colors.white : AppTheme.textLight,
          onPressed: () => setState(() => _isSearching = true),
        ),
        if (selectedCount > 0)
          TextButton(
            onPressed: widget.controller.clearSelectedFiles,
            child: Text(
              strings.clearAll,
              style: const TextStyle(
                color: AppTheme.errorColor,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildCategoryTabBar(AppStrings strings, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder : const Color(0xFFEBEBEB),
            width: 1,
          ),
        ),
      ),
      child: TabBar(
        controller: _tabController,
        isScrollable: true,
        labelColor: isDark ? Colors.white : AppTheme.textLight,
        unselectedLabelColor: isDark ? AppTheme.darkMuted : const Color(0xFF888888),
        labelStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        indicatorColor: AppTheme.primaryColor,
        indicatorWeight: 3.0,
        indicatorSize: TabBarIndicatorSize.label,
        tabs: [
          Tab(text: strings.allFiles),
          Tab(text: strings.videos),
          Tab(text: strings.apps),
          Tab(text: strings.photos),
          Tab(text: strings.audio),
          Tab(text: strings.contacts),
        ],
      ),
    );
  }

  Widget _buildSubFiltersRow(AppStrings strings, bool isDark) {
    List<Widget> pills = [];

    switch (_activeTab) {
      case PickerTab.photos:
        pills = [
          _subPill(
            label: strings.recent,
            active: _photosSubFilter == 'recent',
            onTap: () => setState(() => _photosSubFilter = 'recent'),
            isDark: isDark,
          ),
          const SizedBox(width: 8),
          _subPill(
            label: strings.folders,
            active: _photosSubFilter == 'folders',
            onTap: () => setState(() => _photosSubFilter = 'folders'),
            isDark: isDark,
          ),
        ];
        break;

      case PickerTab.apps:
        pills = [
          _subPill(
            label: strings.installed,
            active: _appsSubFilter == 'installed',
            onTap: () => setState(() => _appsSubFilter = 'installed'),
            isDark: isDark,
          ),
          const SizedBox(width: 8),
          _subPill(
            label: strings.apksTab,
            active: _appsSubFilter == 'apks',
            onTap: () {
              setState(() => _appsSubFilter = 'apks');
              _loadActiveTabData();
            },
            isDark: isDark,
          ),
        ];
        break;

      case PickerTab.videos:
        pills = [
          _subPill(
            label: strings.byDate,
            active: _videosSubFilter == 'all',
            onTap: () => setState(() => _videosSubFilter = 'all'),
            isDark: isDark,
          ),
          const SizedBox(width: 8),
          _subPill(
            label: strings.folders,
            active: _videosSubFilter == 'folders',
            onTap: () => setState(() => _videosSubFilter = 'folders'),
            isDark: isDark,
          ),
        ];
        break;

      case PickerTab.files:
        pills = [
          _subPill(
            label: strings.documents,
            active: _filesSubFilter == 'documents',
            onTap: () {
              setState(() => _filesSubFilter = 'documents');
              _loadActiveTabData();
            },
            isDark: isDark,
          ),
          const SizedBox(width: 8),
          _subPill(
            label: strings.browseFolders,
            active: _filesSubFilter == 'folders',
            onTap: () {
              setState(() => _filesSubFilter = 'folders');
              _loadActiveTabData();
            },
            isDark: isDark,
          ),
        ];
        break;

      case PickerTab.music:
        pills = [
          _subPill(
            label: strings.allTracks,
            active: true,
            onTap: () {},
            isDark: isDark,
          ),
        ];
        break;

      case PickerTab.contacts:
        pills = [
          _subPill(
            label: strings.allContacts,
            active: true,
            onTap: () {},
            isDark: isDark,
          ),
        ];
        break;
    }

    final selectState = _getActiveTabSelectionState();

    return Container(
      width: double.infinity,
      color: isDark ? AppTheme.darkSurface : const Color(0xFFFBFBFB),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF222220) : const Color(0xFFEEEEEE),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  padding: const EdgeInsets.all(3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: pills,
                  ),
                ),
              ),
            ),
          ),
          if (selectState != null) ...[
            const SizedBox(width: 8),
            _buildTopSelectAllPill(
              strings: strings,
              isDark: isDark,
              allSelected: selectState.allSelected,
              onTap: _isBatchSelecting ? null : selectState.onToggle,
            ),
          ],
        ],
      ),
    );
  }

  Widget _subPill({
    required String label,
    required bool active,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? (isDark ? const Color(0xFF2D3C58) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active
                ? AppTheme.primaryColor
                : (isDark ? AppTheme.darkMuted : const Color(0xFF666666)),
          ),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // ── FILTERED LISTS & SELECT-ALL HELPERS ───────────────────────────
  // ══════════════════════════════════════════════════════════════════
  List<DiscoveredMediaItem> _filteredPhotos() {
    final list = _photos ?? [];
    if (_searchQuery.isEmpty) return list;
    return list.where((p) => p.name.toLowerCase().contains(_searchQuery)).toList();
  }

  List<DiscoveredMediaItem> _filteredVideos() {
    final list = _videos ?? [];
    if (_searchQuery.isEmpty) return list;
    return list.where((v) => v.name.toLowerCase().contains(_searchQuery)).toList();
  }

  List<DiscoveredAppItem> _filteredInstalledApps() {
    final list = _apps ?? [];
    if (_searchQuery.isEmpty) return list;
    return list.where((a) => a.name.toLowerCase().contains(_searchQuery)).toList();
  }

  List<DiscoveredMediaItem> _filteredApkFiles() {
    final list = (_documents ?? []).where((d) => d.name.toLowerCase().endsWith('.apk'));
    if (_searchQuery.isEmpty) return list.toList();
    return list.where((d) => d.name.toLowerCase().contains(_searchQuery)).toList();
  }

  List<DiscoveredMediaItem> _filteredMusic() {
    final list = _music ?? [];
    if (_searchQuery.isEmpty) return list;
    return list.where((m) => m.name.toLowerCase().contains(_searchQuery)).toList();
  }

  List<DiscoveredContactItem> _filteredContacts() {
    final list = _contacts ?? [];
    if (_searchQuery.isEmpty) return list;
    return list.where((c) {
      return c.name.toLowerCase().contains(_searchQuery) ||
          c.phones.any((ph) => ph.toLowerCase().contains(_searchQuery));
    }).toList();
  }

  List<DiscoveredMediaItem> _filteredDocuments() {
    final list = _documents ?? [];
    if (_searchQuery.isEmpty) return list;
    return list.where((d) => d.name.toLowerCase().contains(_searchQuery)).toList();
  }

  List<DiscoveredFolderEntry> _filteredFolderEntries() {
    final list = _currentFolderContents ?? [];
    if (_searchQuery.isEmpty) return list;
    return list.where((e) => e.name.toLowerCase().contains(_searchQuery)).toList();
  }

  FileMetadata? _selectedMetaForContact(DiscoveredContactItem contact) {
    final cachedMeta = _contactVcardCache[contact.id];
    if (cachedMeta != null &&
        cachedMeta.localAbsolutePath != null &&
        widget.controller.isPathSelected(cachedMeta.localAbsolutePath!)) {
      return cachedMeta;
    }
    final prefix = 'contact_${contact.id}_';
    for (final f in widget.controller.selectedFiles) {
      if (f.id.startsWith(prefix)) return f;
    }
    return null;
  }

  bool _isContactSelected(DiscoveredContactItem contact) {
    return _selectedMetaForContact(contact) != null;
  }

  void _toggleSelectAllMedia(List<DiscoveredMediaItem> items, bool allSelected) {
    if (items.isEmpty) return;
    if (allSelected) {
      widget.controller.removeFilesByPath(items.map((e) => e.path).toList());
    } else {
      widget.controller.addFiles(items.map((e) => e.toFileMetadata()).toList());
    }
  }

  Future<void> _toggleSelectAllContacts(
    List<DiscoveredContactItem> contacts,
    bool allSelected,
  ) async {
    if (contacts.isEmpty || _isBatchSelecting) return;
    if (allSelected) {
      final paths = contacts
          .map((c) => _selectedMetaForContact(c)?.localAbsolutePath)
          .whereType<String>()
          .toList();
      widget.controller.removeFilesByPath(paths);
      return;
    }

    setState(() => _isBatchSelecting = true);
    try {
      final List<FileMetadata> metas = [];
      for (int i = 0; i < contacts.length; i++) {
        final contact = contacts[i];
        var meta = _contactVcardCache[contact.id];
        if (meta == null) {
          meta = await contact.toVcfFileMetadataAsync();
          _contactVcardCache[contact.id] = meta;
        }
        metas.add(meta);
        if (!mounted) return;
      }
      widget.controller.addFiles(metas);
    } finally {
      if (mounted) {
        setState(() => _isBatchSelecting = false);
      }
    }
  }

  ({bool allSelected, VoidCallback onToggle})? _getActiveTabSelectionState() {
    if (_isActiveTabLoading) return null;

    switch (_activeTab) {
      case PickerTab.photos:
        final items = _filteredPhotos();
        if (items.isEmpty) return null;
        final allSelected = items.every(
          (item) => widget.controller.isPathSelected(item.path),
        );
        return (
          allSelected: allSelected,
          onToggle: () => _toggleSelectAllMedia(items, allSelected),
        );

      case PickerTab.videos:
        final items = _filteredVideos();
        if (items.isEmpty) return null;
        final allSelected = items.every(
          (item) => widget.controller.isPathSelected(item.path),
        );
        return (
          allSelected: allSelected,
          onToggle: () => _toggleSelectAllMedia(items, allSelected),
        );

      case PickerTab.apps:
        if (_appsSubFilter == 'apks') {
          final apks = _filteredApkFiles();
          if (apks.isEmpty) return null;
          final allSelected = apks.every(
            (item) => widget.controller.isPathSelected(item.path),
          );
          return (
            allSelected: allSelected,
            onToggle: () => _toggleSelectAllMedia(apks, allSelected),
          );
        }
        final apps = _filteredInstalledApps().where((a) => a.apkPath.isNotEmpty).toList();
        if (apps.isEmpty) return null;
        final allSelected = apps.every(
          (app) => widget.controller.isPathSelected(app.apkPath),
        );
        return (
          allSelected: allSelected,
          onToggle: () {
            if (allSelected) {
              widget.controller.removeFilesByPath(
                apps.map((e) => e.apkPath).toList(),
              );
            } else {
              widget.controller.addFiles(
                apps.map((e) => e.toFileMetadata()).toList(),
              );
            }
          },
        );

      case PickerTab.music:
        final tracks = _filteredMusic();
        if (tracks.isEmpty) return null;
        final allSelected = tracks.every(
          (item) => widget.controller.isPathSelected(item.path),
        );
        return (
          allSelected: allSelected,
          onToggle: () => _toggleSelectAllMedia(tracks, allSelected),
        );

      case PickerTab.contacts:
        if (_contactsPermissionDenied) return null;
        final contacts = _filteredContacts();
        if (contacts.isEmpty) return null;
        final allSelected = contacts.every(_isContactSelected);
        return (
          allSelected: allSelected,
          onToggle: () => _toggleSelectAllContacts(contacts, allSelected),
        );

      case PickerTab.files:
        if (_filesSubFilter == 'folders') {
          if (_loadingFolder) return null;
          final files = _filteredFolderEntries().where((e) => !e.isDirectory).toList();
          if (files.isEmpty) return null;
          final allSelected = files.every(
            (e) => widget.controller.isPathSelected(e.path),
          );
          return (
            allSelected: allSelected,
            onToggle: () {
              if (allSelected) {
                widget.controller.removeFilesByPath(
                  files.map((e) => e.path).toList(),
                );
              } else {
                final now = DateTime.now().millisecondsSinceEpoch;
                widget.controller.addFiles(
                  files
                      .map(
                        (entry) => FileMetadata(
                          id: 'file_${entry.path.hashCode}_$now',
                          name: entry.name,
                          size: entry.size,
                          localAbsolutePath: entry.path,
                        ),
                      )
                      .toList(),
                );
              }
            },
          );
        }
        final docs = _filteredDocuments();
        if (docs.isEmpty) return null;
        final allSelected = docs.every(
          (item) => widget.controller.isPathSelected(item.path),
        );
        return (
          allSelected: allSelected,
          onToggle: () => _toggleSelectAllMedia(docs, allSelected),
        );
    }
  }

  Widget _buildTopSelectAllPill({
    required AppStrings strings,
    required bool isDark,
    required bool allSelected,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: allSelected
          ? AppTheme.primaryColor
          : (isDark ? const Color(0xFF232834) : Colors.white),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: allSelected
                  ? AppTheme.primaryColor
                  : AppTheme.primaryColor.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isBatchSelecting)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: allSelected ? Colors.white : AppTheme.primaryColor,
                  ),
                )
              else
                Icon(
                  allSelected
                      ? Icons.check_circle_rounded
                      : Icons.done_all_rounded,
                  size: 15,
                  color: allSelected ? Colors.white : AppTheme.primaryColor,
                ),
              const SizedBox(width: 5),
              Text(
                allSelected ? strings.deselectAll : strings.selectAll,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: allSelected ? Colors.white : AppTheme.primaryColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupSelectAllPill({
    required bool allSelected,
    required AppStrings strings,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: allSelected
              ? AppTheme.primaryColor.withValues(alpha: 0.14)
              : (isDark ? const Color(0xFF262624) : const Color(0xFFF3F4F6)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: allSelected
                ? AppTheme.primaryColor
                : (isDark ? const Color(0xFF3D3D3A) : const Color(0xFFD9DCE2)),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: allSelected ? AppTheme.primaryColor : Colors.transparent,
                border: Border.all(
                  color: allSelected
                      ? AppTheme.primaryColor
                      : const Color(0xFF9E9E9E),
                  width: 1.5,
                ),
              ),
              child: allSelected
                  ? const Icon(Icons.check, size: 10, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 5),
            Text(
              allSelected ? strings.deselectAll : strings.selectAll,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: allSelected
                    ? AppTheme.primaryColor
                    : (isDark ? Colors.white70 : const Color(0xFF555555)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // ── PHOTOS & VIDEOS GROUPED GRIDS (DAY-BY-DAY / ALBUMS) ───────────
  // ══════════════════════════════════════════════════════════════════
  Map<String, List<DiscoveredMediaItem>> _groupMediaItems(
    List<DiscoveredMediaItem> list, {
    required bool byFolders,
    required AppStrings strings,
  }) {
    if (byFolders) {
      final Map<String, List<DiscoveredMediaItem>> albumMap = {};
      for (final item in list) {
        final folder = item.folder.isNotEmpty ? item.folder : strings.othersLabel;
        albumMap.putIfAbsent(folder, () => []).add(item);
      }
      return albumMap;
    }
    return MediaDiscoveryService.groupByDate(list, strings: strings);
  }

  Widget _buildPhotosTab(AppStrings strings, bool isDark) {
    final fullList = _filteredPhotos();

    if (fullList.isEmpty) {
      return _buildEmptyState(isDark, strings.noPhotosFound);
    }

    final byFolders = _photosSubFilter == 'folders';
    final effectiveList = (byFolders || _searchQuery.isNotEmpty || fullList.length <= _photosDisplayLimit)
        ? fullList
        : fullList.sublist(0, _photosDisplayLimit);
    final hasMore = effectiveList.length < fullList.length;

    final Map<String, List<DiscoveredMediaItem>> groups;
    if (_cachedPhotoGroups != null &&
        identical(_cachedPhotoSource, _photos) &&
        _cachedPhotoFilter == _photosSubFilter &&
        _cachedPhotoQuery == _searchQuery &&
        _cachedPhotoLang == strings.langCode &&
        _cachedPhotoLimit == effectiveList.length) {
      groups = _cachedPhotoGroups!;
    } else {
      groups = _groupMediaItems(effectiveList, byFolders: byFolders, strings: strings);
      _cachedPhotoGroups = groups;
      _cachedPhotoSource = _photos;
      _cachedPhotoFilter = _photosSubFilter;
      _cachedPhotoQuery = _searchQuery;
      _cachedPhotoLang = strings.langCode;
      _cachedPhotoLimit = effectiveList.length;
    }

    return _buildGroupedMediaGrid(
      groups: groups,
      collapsedGroups: _collapsedPhotoGroups,
      isVideo: false,
      hasMore: hasMore,
      onLoadMore: () {
        setState(() {
          _photosDisplayLimit += 180;
        });
      },
      strings: strings,
      isDark: isDark,
    );
  }

  Widget _buildGroupedMediaGrid({
    required Map<String, List<DiscoveredMediaItem>> groups,
    required Set<String> collapsedGroups,
    required bool isVideo,
    required bool hasMore,
    required VoidCallback onLoadMore,
    required AppStrings strings,
    required bool isDark,
  }) {
    final List<Widget> slivers = [
      const SliverToBoxAdapter(child: SizedBox(height: 4)),
    ];

    for (final entry in groups.entries) {
      final title = entry.key;
      final items = entry.value;
      final isCollapsed = collapsedGroups.contains(title);

      final allSelected = items.every(
        (item) => widget.controller.isPathSelected(item.path),
      );

      slivers.add(
        SliverToBoxAdapter(
          child: InkWell(
            onTap: () {
              setState(() {
                if (isCollapsed) {
                  collapsedGroups.remove(title);
                } else {
                  collapsedGroups.add(title);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    isCollapsed
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_up_rounded,
                    size: 20,
                    color: const Color(0xFF6B6B66),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '$title (${items.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : AppTheme.textLight,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildGroupSelectAllPill(
                    allSelected: allSelected,
                    strings: strings,
                    isDark: isDark,
                    onTap: () => _toggleSelectAllMedia(items, allSelected),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      if (!isCollapsed) {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: isVideo ? 8 : 6,
                mainAxisSpacing: isVideo ? 8 : 6,
                childAspectRatio: isVideo ? 0.95 : 1.0,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = items[index];
                  final selected = widget.controller.isPathSelected(item.path);
                  return isVideo
                      ? _buildVideoTile(item, selected)
                      : _buildPhotoTile(item, selected);
                },
                childCount: items.length,
              ),
            ),
          ),
        );
      }

      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 10)));
    }

    if (hasMore) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.primaryColor.withValues(alpha: 0.7),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (!hasMore || notification is! ScrollUpdateNotification) return false;
        final maxExtent = notification.metrics.maxScrollExtent;
        final lastExtent =
            isVideo ? _lastVideoLoadMaxExtent : _lastPhotoLoadMaxExtent;
        if (maxExtent > lastExtent &&
            notification.metrics.pixels >= maxExtent - 600) {
          if (isVideo) {
            _lastVideoLoadMaxExtent = maxExtent;
          } else {
            _lastPhotoLoadMaxExtent = maxExtent;
          }
          onLoadMore();
        }
        return false;
      },
      child: CustomScrollView(slivers: slivers),
    );
  }

  Widget _buildPhotoTile(DiscoveredMediaItem item, bool selected) {
    return GestureDetector(
      onTap: () => widget.controller.toggleFile(item.toFileMetadata()),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(
              File(item.path),
              cacheWidth: 220,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Container(
                color: const Color(0xFFE0E0E0),
                child: const Icon(Icons.broken_image, color: Colors.grey),
              ),
            ),
          ),
          if (selected)
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.primaryColor, width: 2.5),
                color: AppTheme.primaryColor.withValues(alpha: 0.15),
              ),
            ),
          PositionedDirectional(
            top: 6,
            end: 6,
            child: _buildSelectCircle(selected),
          ),
        ],
      ),
    );
  }

  Widget _buildVideoTile(DiscoveredMediaItem item, bool selected) {
    final thumbFuture = _videoThumbFutures.putIfAbsent(
      item.path,
      () => MediaDiscoveryService.fetchVideoThumbnail(item.path),
    );
    return GestureDetector(
      onTap: () => widget.controller.toggleFile(item.toFileMetadata()),
      child: Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder<Uint8List?>(
            future: thumbFuture,
            builder: (context, snapshot) {
              if (snapshot.hasData && snapshot.data != null) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(
                    snapshot.data!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                );
              }
              return Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF222222),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.play_circle_fill_rounded,
                  color: Colors.white70,
                  size: 36,
                ),
              );
            },
          ),
          if (selected)
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.primaryColor, width: 2.5),
                color: AppTheme.primaryColor.withValues(alpha: 0.2),
              ),
            ),
          PositionedDirectional(
            bottom: 6,
            end: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                item.formattedDuration.isNotEmpty
                    ? item.formattedDuration
                    : item.formattedSize,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          PositionedDirectional(
            top: 6,
            end: 6,
            child: _buildSelectCircle(selected),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // ── APPS TAB ──────────────────────────────────────────────────────
  // ══════════════════════════════════════════════════════════════════
  Widget _buildAppsTab(AppStrings strings, bool isDark) {
    if (_appsSubFilter == 'apks') {
      final apkFiles = _filteredApkFiles();

      if (apkFiles.isEmpty) {
        return _buildEmptyState(
          isDark,
          strings.noApksFound,
        );
      }

      return ListView.separated(
        padding: const EdgeInsets.all(14),
        itemCount: apkFiles.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = apkFiles[index];
          final selected = widget.controller.isPathSelected(item.path);

          return ListTile(
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFF2E7D32).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.android_rounded, color: Color(0xFF2E7D32)),
            ),
            title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(item.formattedSize),
            trailing: _buildSelectCircle(selected),
            onTap: () => widget.controller.toggleFile(item.toFileMetadata()),
          );
        },
      );
    }

    final list = _filteredInstalledApps();

    if (list.isEmpty) {
      return _buildEmptyState(isDark, strings.noAppsFound);
    }

    final allUserApps = list.where((a) => a.category == 'user').toList();
    final sortedByRecent = List<DiscoveredAppItem>.from(allUserApps)
      ..sort((a, b) => b.lastUpdateTime.compareTo(a.lastUpdateTime));

    // Strictly top 8 newest user apps as requested
    final newApps = sortedByRecent.take(8).toList();
    final newPackageSet = newApps.map((a) => a.packageName).toSet();
    final regularApps = allUserApps.where((a) => !newPackageSet.contains(a.packageName)).toList();
    final otherApps = list.where((a) => a.category == 'others').toList();

    return CustomScrollView(
      slivers: [
        if (newApps.isNotEmpty)
          ..._buildSliverAppSection(
            title: strings.newLabel,
            apps: newApps,
            strings: strings,
            isDark: isDark,
          ),
        ..._buildSliverAppSection(
          title: strings.apps,
          apps: regularApps,
          strings: strings,
          isDark: isDark,
        ),
        if (otherApps.isNotEmpty)
          ..._buildSliverAppSection(
            title: strings.othersLabel,
            apps: otherApps,
            strings: strings,
            isDark: isDark,
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 18)),
      ],
    );
  }

  List<Widget> _buildSliverAppSection({
    required String title,
    required List<DiscoveredAppItem> apps,
    required AppStrings strings,
    required bool isDark,
  }) {
    final validApps = apps.where((a) => a.apkPath.isNotEmpty).toList();
    if (validApps.isEmpty) return [];

    final allSelected = validApps.every(
      (app) => widget.controller.isPathSelected(app.apkPath),
    );

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Row(
            children: [
              const Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 20,
                color: Color(0xFF6B6B66),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '$title (${validApps.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : AppTheme.textLight,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _buildGroupSelectAllPill(
                allSelected: allSelected,
                strings: strings,
                isDark: isDark,
                onTap: () {
                  if (allSelected) {
                    widget.controller.removeFilesByPath(
                      validApps.map((e) => e.apkPath).toList(),
                    );
                  } else {
                    widget.controller.addFiles(
                      validApps.map((e) => e.toFileMetadata()).toList(),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            crossAxisSpacing: 10,
            mainAxisSpacing: 14,
            mainAxisExtent: 112,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final app = validApps[index];
              final selected = widget.controller.isPathSelected(app.apkPath);
              final iconFuture = _appIconFutures.putIfAbsent(
                app.packageName,
                () => MediaDiscoveryService.fetchAppIcon(app.packageName),
              );

              return GestureDetector(
                onTap: () => widget.controller.toggleFile(app.toFileMetadata()),
                child: Column(
                  children: [
                    Stack(
                      children: [
                        // App Icon
                        FutureBuilder<Uint8List?>(
                          future: iconFuture,
                          builder: (context, snapshot) {
                            if (snapshot.hasData && snapshot.data != null) {
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: Image.memory(
                                  snapshot.data!,
                                  width: 58,
                                  height: 58,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                ),
                              );
                            }
                            return Container(
                              width: 58,
                              height: 58,
                              decoration: BoxDecoration(
                                color: isDark ? AppTheme.darkCard : const Color(0xFFF0F0EE),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                Icons.android_rounded,
                                color: AppTheme.primaryOf(context),
                                size: 32,
                              ),
                            );
                          },
                        ),

                        // Checkbox Circle (Top-End)
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: selected
                                  ? AppTheme.primaryColor
                                  : Colors.black.withValues(alpha: 0.35),
                              border: Border.all(
                                color: selected ? AppTheme.primaryColor : Colors.white,
                                width: 1.8,
                              ),
                            ),
                            child: selected
                                ? const Icon(Icons.check, size: 12, color: Colors.white)
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      app.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : AppTheme.textLight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      app.formattedSize,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: isDark ? AppTheme.darkMuted : const Color(0xFF888888),
                      ),
                    ),
                  ],
                ),
              );
            },
            childCount: validApps.length,
          ),
        ),
      ),
    ];
  }

  // ══════════════════════════════════════════════════════════════════
  // ── VIDEOS TAB ────────────────────────────────────────────────────
  // ══════════════════════════════════════════════════════════════════
  Widget _buildVideosTab(AppStrings strings, bool isDark) {
    final fullList = _filteredVideos();

    if (fullList.isEmpty) {
      return _buildEmptyState(isDark, strings.noVideosFound);
    }

    final byFolders = _videosSubFilter == 'folders';
    final effectiveList = (byFolders || _searchQuery.isNotEmpty || fullList.length <= _videosDisplayLimit)
        ? fullList
        : fullList.sublist(0, _videosDisplayLimit);
    final hasMore = effectiveList.length < fullList.length;

    final Map<String, List<DiscoveredMediaItem>> groups;
    if (_cachedVideoGroups != null &&
        identical(_cachedVideoSource, _videos) &&
        _cachedVideoFilter == _videosSubFilter &&
        _cachedVideoQuery == _searchQuery &&
        _cachedVideoLang == strings.langCode &&
        _cachedVideoLimit == effectiveList.length) {
      groups = _cachedVideoGroups!;
    } else {
      groups = _groupMediaItems(effectiveList, byFolders: byFolders, strings: strings);
      _cachedVideoGroups = groups;
      _cachedVideoSource = _videos;
      _cachedVideoFilter = _videosSubFilter;
      _cachedVideoQuery = _searchQuery;
      _cachedVideoLang = strings.langCode;
      _cachedVideoLimit = effectiveList.length;
    }

    return _buildGroupedMediaGrid(
      groups: groups,
      collapsedGroups: _collapsedVideoGroups,
      isVideo: true,
      hasMore: hasMore,
      onLoadMore: () {
        setState(() {
          _videosDisplayLimit += 180;
        });
      },
      strings: strings,
      isDark: isDark,
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // ── CONTACTS TAB ──────────────────────────────────────────────────
  // ══════════════════════════════════════════════════════════════════
  Widget _buildContactsTab(AppStrings strings, bool isDark) {
    if (_contactsPermissionDenied) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.contacts_rounded, size: 52, color: AppTheme.primaryColor),
              const SizedBox(height: 14),
              Text(
                strings.contactsPermissionNeeded,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () async {
                  setState(() {
                    _contacts = null;
                    _contactsPermissionDenied = false;
                    _contactsPermanentlyDenied = false;
                  });
                  await _loadActiveTabData();
                },
                child: Text(
                  _contactsPermanentlyDenied
                      ? strings.openBtn
                      : strings.grantAccess,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final list = _filteredContacts();

    if (list.isEmpty) {
      return _buildEmptyState(isDark, strings.noContactsFound);
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: list.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final contact = list[index];
        final selected = _isContactSelected(contact);

        return ListTile(
          leading: LeadingAvatar(
            letter: contact.name.isNotEmpty
                ? contact.name.characters.first.toUpperCase()
                : '?',
            size: 42,
          ),
          title: Text(
            contact.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
          ),
          subtitle: UnitText(
            contact.phones.join(' · '),
            style: TextStyle(
              fontSize: 12.5,
              color: isDark ? AppTheme.darkMuted : const Color(0xFF777777),
            ),
          ),
          trailing: _buildSelectCircle(selected),
          onTap: () async {
            final existingMeta = _selectedMetaForContact(contact);
            if (existingMeta != null) {
              widget.controller.toggleFile(existingMeta);
              return;
            }
            var meta = _contactVcardCache[contact.id];
            if (meta == null) {
              meta = await contact.toVcfFileMetadataAsync();
              _contactVcardCache[contact.id] = meta;
            }
            if (!mounted) return;
            widget.controller.toggleFile(meta);
          },
        );
      },
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // ── MUSIC TAB ─────────────────────────────────────────────────────
  // ══════════════════════════════════════════════════════════════════
  Widget _buildMusicTab(AppStrings strings, bool isDark) {
    final list = _filteredMusic();

    if (list.isEmpty) {
      return _buildEmptyState(isDark, strings.noAudioFound);
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: list.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = list[index];
        final selected = widget.controller.isPathSelected(item.path);

        return ListTile(
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFE91E63), Color(0xFF9C27B0)],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.music_note_rounded, color: Colors.white),
          ),
          title: Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          subtitle: Text(
            '${item.formattedSize} · ${item.formattedDuration}',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkMuted : const Color(0xFF777777),
            ),
          ),
          trailing: _buildSelectCircle(selected),
          onTap: () => widget.controller.toggleFile(item.toFileMetadata()),
        );
      },
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // ── FILES / FOLDERS TAB ───────────────────────────────────────────
  // ══════════════════════════════════════════════════════════════════
  Widget _buildFilesTab(AppStrings strings, bool isDark) {
    if (_filesSubFilter == 'folders') {
      return _buildStorageFolderExplorer(strings, isDark);
    }

    final list = _filteredDocuments();

    if (list.isEmpty) {
      return _buildEmptyState(isDark, strings.noDocumentsFound);
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: list.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = list[index];
        final selected = widget.controller.isPathSelected(item.path);

        return ListTile(
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _getDocumentBadgeColor(item.name).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(
                _getDocumentExtension(item.name),
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: _getDocumentBadgeColor(item.name),
                ),
              ),
            ),
          ),
          title: Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          subtitle: Text(
            '${item.formattedSize} · ${item.folder}',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkMuted : const Color(0xFF777777),
            ),
          ),
          trailing: _buildSelectCircle(selected),
          onTap: () => widget.controller.toggleFile(item.toFileMetadata()),
        );
      },
    );
  }

  Widget _buildStorageFolderExplorer(AppStrings strings, bool isDark) {
    return Column(
      children: [
        // Explorer Controls (Top Action Bar)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: isDark ? AppTheme.darkCard : const Color(0xFFF4F4F2),
          child: Row(
            children: [
              if (_currentFolderPath != null)
                IconButton(
                  icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                  onPressed: _navigateFolderUp,
                ),
              Expanded(
                child: Text(
                  _currentFolderPath == null
                      ? (Platform.isAndroid
                          ? strings.internalStorage
                          : strings.pcFolders)
                      : _currentFolderPath!
                          .split(RegExp(r'[/\\]'))
                          .where((s) => s.isNotEmpty)
                          .lastOrNull ??
                          _currentFolderPath!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              if (!Platform.isAndroid) ...[
                OutlinedButton.icon(
                  onPressed: () => widget.controller.pickFiles(),
                  icon: const Icon(Icons.insert_drive_file_outlined, size: 16),
                  label: Text(strings.pickFiles),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              OutlinedButton.icon(
                onPressed: () => widget.controller.pickFolder(),
                icon: const Icon(Icons.folder_open_rounded, size: 16),
                label: Text(
                  Platform.isAndroid
                      ? strings.customFolder
                      : strings.pickFolder,
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),

        // Folder & File Entries
        Expanded(
          child: Builder(
            builder: (context) {
              final entries = _filteredFolderEntries();
              if (_loadingFolder) {
                return const Center(child: CircularProgressIndicator());
              }
              if (entries.isEmpty) {
                return _buildEmptyState(isDark, strings.folderEmpty);
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final entry = entries[index];

                        if (entry.isDirectory) {
                          // Folder row
                          return ListTile(
                            leading: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF2B33D).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.folder_rounded,
                                color: Color(0xFFC98A15),
                              ),
                            ),
                            title: Text(
                              entry.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              entry.itemCount >= 0
                                  ? strings.itemsCountLabel(entry.itemCount)
                                  : strings.folderTapToOpen,
                            ),
                            trailing: OutlinedButton(
                              onPressed: () async {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      strings.addingFolder(entry.name),
                                    ),
                                    duration: const Duration(seconds: 1),
                                  ),
                                );
                                await widget.controller.addFolderDirectly(entry.path);
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                minimumSize: const Size(0, 32),
                              ),
                              child: Text(
                                strings.selectFolder,
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                            onTap: () => _navigateToFolder(entry.path),
                          );
                        } else {
                          // Regular File row
                          final selected = widget.controller.isPathSelected(entry.path);
                          return ListTile(
                            leading: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: Colors.blueGrey.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.insert_drive_file_rounded, color: Colors.blueGrey),
                            ),
                            title: Text(
                              entry.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(entry.formattedSize),
                            trailing: _buildSelectCircle(selected),
                            onTap: () {
                              widget.controller.toggleFile(
                                FileMetadata(
                                  id: 'file_${entry.name}_${DateTime.now().millisecondsSinceEpoch}',
                                  name: entry.name,
                                  size: entry.size,
                                  localAbsolutePath: entry.path,
                                ),
                              );
                            },
                          );
                        }
                      },
                    );
                  },
                ),
              ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // ── BOTTOM ACTION BAR ─────────────────────────────────────────────
  // ══════════════════════════════════════════════════════════════════
  Widget _buildBottomBar(
    AppStrings strings,
    bool isDark,
    int selectedCount,
    int totalBytes,
  ) {
    final hasFiles = selectedCount > 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? AppTheme.darkBorder : const Color(0xFFEBEBEB),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            // Selected files counter
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    hasFiles
                        ? strings.filesSelectedLabel(selectedCount)
                        : strings.noFilesSelected,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : AppTheme.textLight,
                    ),
                  ),
                  if (hasFiles) ...[
                    const SizedBox(height: 2),
                    Text(
                      FormatUtils.formatBytes(totalBytes),
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppTheme.darkMuted : const Color(0xFF777777),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // NEXT / SEND Button
            ElevatedButton(
              onPressed: hasFiles ? _handleSend : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryColor,
                disabledBackgroundColor: isDark
                    ? const Color(0xFF2A2A26)
                    : const Color(0xFFD6D9E0),
                foregroundColor: Colors.white,
                disabledForegroundColor: const Color(0xFF9E9E9E),
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                elevation: 0,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.isAddMoreMode ? strings.send : strings.next,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 6),
                  widget.isAddMoreMode
                      ? const Icon(Icons.send_rounded, size: 16)
                      : const AppForwardArrow(size: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectCircle(bool selected) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppTheme.primaryColor : Colors.transparent,
        border: Border.all(
          color: selected ? AppTheme.primaryColor : const Color(0xFFB0B0B0),
          width: 1.8,
        ),
      ),
      child: selected
          ? const Icon(Icons.check, size: 14, color: Colors.white)
          : null,
    );
  }

  Widget _buildEmptyState(bool isDark, String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.folder_off_outlined,
            size: 56,
            color: isDark ? AppTheme.darkMuted : const Color(0xFFBDBDBD),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDark ? AppTheme.darkMuted : const Color(0xFF888888),
            ),
          ),
        ],
      ),
    );
  }

  Color _getDocumentBadgeColor(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.pdf')) return const Color(0xFFD32F2F);
    if (lower.endsWith('.doc') || lower.endsWith('.docx')) return const Color(0xFF1976D2);
    if (lower.endsWith('.xls') || lower.endsWith('.xlsx')) return const Color(0xFF388E3C);
    if (lower.endsWith('.zip') || lower.endsWith('.rar') || lower.endsWith('.7z')) {
      return const Color(0xFFF57C00);
    }
    if (lower.endsWith('.apk')) return const Color(0xFF2E7D32);
    return Colors.blueGrey;
  }

  String _getDocumentExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot != -1 && dot < name.length - 1) {
      return name.substring(dot + 1).toUpperCase();
    }
    return 'DOC';
  }

  // ══════════════════════════════════════════════════════════════════
  // ── DEDICATED DESKTOP (WINDOWS) PICKER & DRAG-AND-DROP UI ─────────
  // ══════════════════════════════════════════════════════════════════
  Future<void> _handleDroppedPaths(List<String> paths) async {
    if (paths.isEmpty) return;
    setState(() => _isAddingDrop = true);

    try {
      final List<FileMetadata> singleFiles = [];
      for (final rawPath in paths) {
        if (await FileSystemEntity.isDirectory(rawPath)) {
          await widget.controller.addFolderDirectly(rawPath);
        } else {
          final file = File(rawPath);
          if (await file.exists()) {
            final size = await file.length();
            final name = p.basename(rawPath);
            singleFiles.add(
              FileMetadata(
                id: 'drop_${rawPath.hashCode}_${DateTime.now().millisecondsSinceEpoch}',
                name: name,
                size: size,
                localAbsolutePath: rawPath,
              ),
            );
          }
        }
      }
      if (singleFiles.isNotEmpty) {
        widget.controller.addFiles(singleFiles);
      }
    } finally {
      if (mounted) setState(() => _isAddingDrop = false);
    }
  }

  Widget _buildDesktopPickerScaffold(
    AppStrings strings,
    bool isDark,
    int selectedCount,
    int totalBytes,
  ) {
    final files = widget.controller.selectedFiles;

    // Group selected files by root folder if relativePath has '/'
    final Map<String, List<FileMetadata>> folderGroups = {};
    final List<FileMetadata> standaloneFiles = [];

    for (final f in files) {
      final slashIdx = f.relativePath.indexOf('/');
      if (slashIdx > 0) {
        final rootFolder = f.relativePath.substring(0, slashIdx);
        folderGroups.putIfAbsent(rootFolder, () => []).add(f);
      } else {
        standaloneFiles.add(f);
      }
    }

    return Scaffold(
      backgroundColor: isDark ? AppTheme.darkBackground : AppTheme.bgLight,
      appBar: AppBar(
        backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: AppBackIcon(
            size: 20,
            color: isDark ? Colors.white : AppTheme.textLight,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.isAddMoreMode
              ? strings.addFilesToTransfer
              : strings.sendFilesOrFolders,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white : AppTheme.textLight,
          ),
        ),
        actions: [
          if (selectedCount > 0)
            TextButton(
              onPressed: widget.controller.clearSelectedFiles,
              child: Text(
                strings.clearAll,
                style: const TextStyle(
                  color: AppTheme.errorColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: DropTarget(
        onDragEntered: (_) => setState(() => _isDraggingOver = true),
        onDragExited: (_) => setState(() => _isDraggingOver = false),
        onDragDone: (details) async {
          setState(() => _isDraggingOver = false);
          await _handleDroppedPaths(
            details.files.map((f) => f.path).toList(),
          );
        },
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                    children: [
                      // ── Drag & Drop Zone + Pick Buttons ─────────────
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 28,
                        ),
                        decoration: BoxDecoration(
                          color: _isDraggingOver
                              ? AppTheme.primaryColor.withValues(alpha: 0.08)
                              : (isDark ? AppTheme.darkCard : Colors.white),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _isDraggingOver
                                ? AppTheme.primaryColor
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.12)
                                    : const Color(0xFFD5DAE2)),
                            width: _isDraggingOver ? 2.2 : 1.4,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 58,
                              height: 58,
                              decoration: BoxDecoration(
                                color: AppTheme.primaryColor.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: _isAddingDrop
                                  ? const Padding(
                                      padding: EdgeInsets.all(14),
                                      child: CircularProgressIndicator(strokeWidth: 2.5),
                                    )
                                  : const Icon(
                                      Icons.drive_folder_upload_rounded,
                                      size: 30,
                                      color: AppTheme.primaryColor,
                                    ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              _isDraggingOver
                                  ? strings.dropHereActive
                                  : strings.dragDropPrompt,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: isDark ? Colors.white : AppTheme.textLight,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              strings.dragDropSubtitle,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              alignment: WrapAlignment.center,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: () => widget.controller.pickFiles(),
                                  icon: const Icon(Icons.insert_drive_file_outlined, size: 18),
                                  label: Text(strings.pickFiles),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.primaryColor,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                      vertical: 12,
                                    ),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => widget.controller.pickFolder(),
                                  icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                                  label: Text(strings.pickFolder),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                      vertical: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // ── Selected Folders & Files List ───────────────
                      if (folderGroups.isNotEmpty || standaloneFiles.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Text(
                          strings.selectedItemsCount(folderGroups.length + standaloneFiles.length),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          decoration: BoxDecoration(
                            color: isDark ? AppTheme.darkCard : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.black.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Column(
                            children: [
                              // Folders
                              ...folderGroups.entries.map((entry) {
                                final folderName = entry.key;
                                final items = entry.value;
                                final folderBytes = items.fold<int>(
                                  0,
                                  (sum, f) => sum + f.size,
                                );
                                return ListTile(
                                  leading: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(
                                      Icons.folder_rounded,
                                      color: Colors.amber,
                                      size: 22,
                                    ),
                                  ),
                                  title: Text(
                                    folderName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    strings.folderSummary(items.length, FormatUtils.formatBytes(folderBytes)),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                                    ),
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    onPressed: () => widget.controller
                                        .removeSelectedFolder(folderName),
                                  ),
                                );
                              }),

                              // Standalone files
                              ...standaloneFiles.map((file) {
                                return ListTile(
                                  leading: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: AppTheme.primaryColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Center(
                                      child: Text(
                                        _getDocumentExtension(file.name),
                                        maxLines: 1,
                                        overflow: TextOverflow.clip,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.primaryColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    file.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    FormatUtils.formatBytes(file.size),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                                    ),
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    onPressed: () => widget.controller
                                        .removeSelectedFile(file.id),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // ── Bottom Next / Send Bar ──────────────────────────
            _buildBottomBar(strings, isDark, selectedCount, totalBytes),
          ],
        ),
      ),
    );
  }
}
