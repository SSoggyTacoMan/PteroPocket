import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class DatabasesTab extends StatefulWidget {
  const DatabasesTab({super.key, required this.app, required this.server});

  final AppState app;
  final ServerSummary server;

  @override
  State<DatabasesTab> createState() => _DatabasesTabState();
}

class _DatabasesTabState extends State<DatabasesTab> {
  List<DatabaseEntry> _databases = const <DatabaseEntry>[];
  bool _loading = true;
  String? _error;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = widget.app.api;
    if (api == null) return;
    setState(() => _loading = true);
    try {
      final rows = await api.databases(widget.server.uuid);
      if (!mounted) return;
      setState(() {
        _databases = rows;
        _error = null;
      });
    } on ApiException catch (failure) {
      if (!mounted) return;
      setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    final api = widget.app.api;
    if (api == null || _creating) return;
    final nameController = TextEditingController();
    final remoteController = TextEditingController(text: '%');
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New database'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppField(
              controller: nameController,
              label: 'Name',
              hint: 'app',
              mono: true,
            ),
            const SizedBox(height: 14),
            AppField(
              controller: remoteController,
              label: 'Remote (%)',
              hint: 'IP or % for any host',
              mono: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(
              context,
            ).pop((nameController.text.trim(), remoteController.text.trim())),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameController.dispose();
    remoteController.dispose();
    if (result == null || result.$1.isEmpty || !mounted) return;

    setState(() => _creating = true);
    try {
      final database = await api.createDatabase(
        widget.server.uuid,
        name: result.$1,
        remote: result.$2.isEmpty ? '%' : result.$2,
      );
      if (!mounted) return;
      if (database.password != null) {
        await _showPassword(database.password!);
      }
      await _load();
    } on ApiException catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _rotate(DatabaseEntry database) async {
    final api = widget.app.api;
    if (api == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rotate password?'),
        content: Text(
          'The password for "${database.name}" will change. Anything using the old password breaks.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Rotate',
              style: TextStyle(color: Palette.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final password = await api.rotateDatabasePassword(
        widget.server.uuid,
        database.id,
      );
      if (!mounted) return;
      if (password != null) await _showPassword(password);
      await _load();
    } on ApiException catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _delete(DatabaseEntry database) async {
    final api = widget.app.api;
    if (api == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete database?'),
        content: Text(
          '"${database.name}" is dropped from the panel and the node. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Delete',
              style: TextStyle(color: Palette.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await api.deleteDatabase(widget.server.uuid, database.id);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Deleted "${database.name}"')));
      await _load();
    } on ApiException catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _showPassword(String password) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Database password'),
        content: SelectableText(
          password,
          style: const TextStyle(
            fontFamily: kMono,
            fontFamilyFallback: kMonoFallback,
            fontSize: 13,
            color: Palette.text,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: password));
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Password copied'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
            child: const Text('Copy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Copied $value')));
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: Palette.accent,
      backgroundColor: Palette.cardHigh,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
        children: [
          if (_error != null) ...[
            ErrorBanner(message: _error!, onRetry: _load),
            const SizedBox(height: 14),
          ],
          if (_loading && _databases.isEmpty)
            for (var index = 0; index < 3; index++) ...[
              const CardSkeleton(lines: 2),
              const SizedBox(height: 10),
            ]
          else if (_databases.isEmpty && _error == null)
            EmptyState(
              icon: Icons.storage_outlined,
              title: 'No databases yet',
              body:
                  'Create one for plugins and mods that need MySQL or PostgreSQL.',
              action: PrimaryButton(
                label: 'Create database',
                icon: Icons.add_rounded,
                expand: false,
                loading: _creating,
                onPressed: _creating ? null : _create,
              ),
            )
          else
            for (final database in _databases) ...[
              PCard(
                padding: const EdgeInsets.fromLTRB(13, 12, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            database.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.cardTitle,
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
                            switch (value) {
                              case 'address':
                                _copy(database.address);
                              case 'username':
                                _copy(database.username);
                              case 'password':
                                if (database.password != null) {
                                  _copy(database.password!);
                                }
                              case 'rotate':
                                _rotate(database);
                              case 'delete':
                                _delete(database);
                            }
                          },
                          itemBuilder: (context) => [
                            PopupMenuItem<String>(
                              value: 'address',
                              child: Text('Copy address', style: T.bodyDim),
                            ),
                            PopupMenuItem<String>(
                              value: 'username',
                              child: Text('Copy username', style: T.bodyDim),
                            ),
                            if (database.password != null)
                              PopupMenuItem<String>(
                                value: 'password',
                                child: Text('Copy password', style: T.bodyDim),
                              ),
                            PopupMenuItem<String>(
                              value: 'rotate',
                              child: Text('Rotate password', style: T.bodyDim),
                            ),
                            PopupMenuItem<String>(
                              value: 'delete',
                              child: Text(
                                'Delete',
                                style: const TextStyle(
                                  color: Palette.danger,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    InfoRow(
                      label: 'Host',
                      value: database.address,
                      onTap: () => _copy(database.address),
                    ),
                    InfoRow(label: 'Username', value: database.username),
                    if (database.password != null)
                      InfoRow(
                        label: 'Password',
                        value: database.password!,
                        onTap: () => _copy(database.password!),
                      ),
                    InfoRow(
                      label: 'Remote',
                      value: database.connectionsFrom.isEmpty
                          ? '%'
                          : database.connectionsFrom,
                    ),
                    if (database.maxConnections > 0)
                      InfoRow(
                        label: 'Max connections',
                        value: '${database.maxConnections}',
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}
