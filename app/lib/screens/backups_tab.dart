import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class BackupsTab extends StatefulWidget {
  const BackupsTab({super.key, required this.app, required this.server});

  final AppState app;
  final ServerSummary server;

  @override
  State<BackupsTab> createState() => _BackupsTabState();
}

class _BackupsTabState extends State<BackupsTab>
    with AutomaticKeepAliveClientMixin {
  List<BackupEntry> _backups = const <BackupEntry>[];
  bool _loading = true;
  bool _creating = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  PteroApi? get _api => widget.app.api;

  Future<void> _load() async {
    final api = _api;
    if (api == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backups = await api.backups(widget.server.uuid);
      if (!mounted) return;
      setState(() => _backups = backups);
    } on ApiException catch (failure) {
      if (!mounted) return;
      setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _toggleLock(BackupEntry backup) async {
    final api = _api;
    if (api == null) return;
    try {
      await api.toggleBackupLock(widget.server.uuid, backup.uuid);
      if (!mounted) return;
      _toast(backup.locked ? 'Backup unlocked' : 'Backup locked');
      await _load();
    } on ApiException catch (failure) {
      if (!mounted) return;
      _toast(failure.message);
    }
  }

  Future<void> _create() async {
    final api = _api;
    if (api == null || _creating) return;
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The panel archives every server file into a new backup. '
              'This can take a few minutes.',
              style: T.bodyDim,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              autofocus: true,
              style: const TextStyle(
                fontFamily: kSans,
                fontSize: 14,
                color: Palette.text,
              ),
              decoration: const InputDecoration(hintText: 'Name (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Palette.textDim),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Create',
              style: TextStyle(color: Palette.accent),
            ),
          ),
        ],
      ),
    );
    final name = controller.text.trim();
    controller.dispose();
    if (confirmed != true) return;

    HapticFeedback.mediumImpact();
    setState(() => _creating = true);
    try {
      await api.createBackup(widget.server.uuid, name: name);
      _toast('Backup started');
      await Future<void>.delayed(const Duration(seconds: 2));
      await _load();
    } on ApiException catch (failure) {
      _toast(failure.message);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _delete(BackupEntry backup) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${backup.name}"?'),
        content: const Text(
          'The backup file is removed from the panel permanently.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Palette.textDim),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Delete',
              style: TextStyle(
                color: Palette.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _api!.deleteBackup(widget.server.uuid, backup.uuid);
      _toast('Backup deleted');
      await _load();
    } on ApiException catch (failure) {
      _toast(failure.message);
    }
  }

  Future<void> _download(BackupEntry backup) async {
    final api = _api;
    if (api == null) return;
    try {
      final url = await api.backupDownloadUrl(widget.server.uuid, backup.uuid);
      if (!mounted) return;
      if (url.isEmpty) {
        _toast('No download URL returned.');
        return;
      }
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        Clipboard.setData(ClipboardData(text: url));
        _toast('Download link copied');
      } else {
        _toast('Download started');
      }
    } on ApiException catch (failure) {
      if (!mounted) return;
      _toast(failure.message);
    }
  }

  Future<void> _copyLink(BackupEntry backup) async {
    try {
      final url = await _api!.backupDownloadUrl(
        widget.server.uuid,
        backup.uuid,
      );
      if (url.isEmpty) {
        _toast('The panel did not return a download link.');
        return;
      }
      await Clipboard.setData(ClipboardData(text: url));
      _toast('Signed download link copied (valid briefly)');
    } on ApiException catch (failure) {
      _toast(failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return RefreshIndicator(
      color: Palette.accent,
      backgroundColor: Palette.cardHigh,
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Text(
                    '${_backups.length} ${_backups.length == 1 ? 'backup' : 'backups'}',
                    style: T.small,
                  ),
                  const Spacer(),
                  PrimaryButton(
                    label: _creating ? 'Starting…' : 'Backup',
                    icon: Icons.add_rounded,
                    loading: _creating,
                    expand: false,
                    onPressed: _creating ? null : _create,
                  ),
                ],
              ),
            ),
          ),
          if (_error != null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              sliver: SliverToBoxAdapter(
                child: ErrorBanner(message: _error!, onRetry: _load),
              ),
            ),
          if (_loading && _backups.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    for (var index = 0; index < 3; index++) ...[
                      const _BackupSkeleton(),
                      const SizedBox(height: 9),
                    ],
                  ],
                ),
              ),
            )
          else if (_backups.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.inventory_2_outlined,
                title: 'No backups yet',
                body: 'Create one before you change a plugin or a world file.',
                action: PrimaryButton(
                  label: 'Create backup',
                  icon: Icons.add_rounded,
                  expand: false,
                  loading: _creating,
                  onPressed: _creating ? null : _create,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
              sliver: SliverList.separated(
                itemCount: _backups.length,
                separatorBuilder: (context, index) => const SizedBox(height: 9),
                itemBuilder: (context, index) {
                  final backup = _backups[index];
                  return _BackupRow(
                    backup: backup,
                    onDelete: () => _delete(backup),
                    onCopyLink: () => _copyLink(backup),
                    onToggleLock: () => _toggleLock(backup),
                    onDownload: () => _download(backup),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _BackupSkeleton extends StatelessWidget {
  const _BackupSkeleton();

  @override
  Widget build(BuildContext context) {
    return PCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      child: Row(
        children: const [
          Skeleton(width: 32, height: 32, radius: 9),
          SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Skeleton(width: 140, height: 12),
                SizedBox(height: 7),
                Skeleton(width: 100, height: 9),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BackupRow extends StatelessWidget {
  const _BackupRow({
    required this.backup,
    required this.onDelete,
    required this.onCopyLink,
    required this.onToggleLock,
    required this.onDownload,
  });

  final BackupEntry backup;
  final VoidCallback onDelete;
  final VoidCallback onCopyLink;
  final VoidCallback onToggleLock;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final failed = backup.completedAt != null && !backup.successful;
    final tint = backup.isPending
        ? Palette.warn
        : failed
        ? Palette.danger
        : Palette.online;

    return PCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 6, 12),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              backup.locked
                  ? Icons.lock_outline_rounded
                  : Icons.inventory_2_outlined,
              size: 15,
              color: tint,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  backup.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.body.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  backup.isPending
                      ? 'in progress…'
                      : '${formatBytes(backup.bytes)} · ${formatRelative(backup.completedAt ?? backup.createdAt)}',
                  style: const TextStyle(
                    fontFamily: kMono,
                    fontSize: 10.5,
                    color: Palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, size: 17),
            color: Palette.cardHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Palette.border),
            ),
            onSelected: (value) {
              if (value == 'lock') onToggleLock();
              if (value == 'download') onDownload();
              if (value == 'link') onCopyLink();
              if (value == 'delete') onDelete();
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'lock',
                child: Text(
                  backup.locked ? 'Unlock backup' : 'Lock backup',
                  style: T.bodyDim,
                ),
              ),
              const PopupMenuItem<String>(
                value: 'download',
                child: Text('Download', style: T.bodyDim),
              ),
              const PopupMenuItem<String>(
                value: 'link',
                child: Text('Copy download link', style: T.bodyDim),
              ),
              PopupMenuItem<String>(
                value: 'delete',
                child: Text(
                  'Delete',
                  style: TextStyle(color: Palette.danger, fontSize: 13.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
