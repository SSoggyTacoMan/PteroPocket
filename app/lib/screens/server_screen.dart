import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../app_state.dart';
import '../console_socket.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'activity_tab.dart';
import 'backups_tab.dart';
import 'console_tab.dart';
import 'files_tab.dart';
import 'network_tab.dart';
import 'overview_tab.dart';
import 'players_tab.dart';
import 'databases_tab.dart';
import 'schedules_tab.dart';
import 'startup_tab.dart';

class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, required this.app, required this.server});

  final AppState app;
  final ServerSummary server;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabs;
  late final ConsoleSocket _socket;
  late String _name;
  late String _description;

  @override
  void initState() {
    super.initState();
    _name = widget.server.name;
    _description = widget.server.description;
    _tabs = TabController(length: 10, vsync: this);
    _tabs.addListener(_onTabChanged);
    WidgetsBinding.instance.addObserver(this);
    _socket = ConsoleSocket(
      api: widget.app.api!,
      serverUuid: widget.server.uuid,
    );
    _socket.connect();
    widget.app.refreshStats();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _socket.reconnect();
      widget.app.refreshStats();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    _socket.dispose();
    super.dispose();
  }

  Future<void> _rename() async {
    final api = widget.app.api;
    if (api == null) return;
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (context) =>
          _RenameDialog(name: _name, description: _description),
    );
    if (result == null || !mounted) return;
    final (name, description) = result;
    try {
      await api.renameServer(
        widget.server.uuid,
        name: name,
        description: description,
      );
      if (!mounted) return;
      setState(() {
        _name = name;
        _description = description;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Server details updated')));
      widget.app.refreshServers();
    } on ApiException catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _showMore() async {
    final current = _tabs.index;
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      backgroundColor: Palette.surface,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Text('More', style: T.title),
              ),
              _MoreTile(
                icon: Icons.inventory_2_outlined,
                label: 'Backups',
                index: 4,
                active: current == 4,
              ),
              _MoreTile(
                icon: Icons.lan_outlined,
                label: 'Network',
                index: 5,
                active: current == 5,
              ),
              _MoreTile(
                icon: Icons.storage_outlined,
                label: 'Databases',
                index: 6,
                active: current == 6,
              ),
              _MoreTile(
                icon: Icons.schedule_rounded,
                label: 'Schedules',
                index: 7,
                active: current == 7,
              ),
              _MoreTile(
                icon: Icons.tune_rounded,
                label: 'Startup',
                index: 8,
                active: current == 8,
              ),
              _MoreTile(
                icon: Icons.history_rounded,
                label: 'Activity',
                index: 9,
                active: current == 9,
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null) _tabs.animateTo(selected);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopBar(
              app: widget.app,
              socket: _socket,
              server: widget.server,
              name: _name,
              onRename: _rename,
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  OverviewTab(
                    app: widget.app,
                    socket: _socket,
                    server: widget.server,
                    onOpenTab: (index) => _tabs.animateTo(index),
                  ),
                  ConsoleTab(
                    app: widget.app,
                    socket: _socket,
                    server: widget.server,
                  ),
                  PlayersTab(
                    app: widget.app,
                    server: widget.server,
                    socket: _socket,
                  ),
                  FilesTab(app: widget.app, server: widget.server),
                  BackupsTab(app: widget.app, server: widget.server),
                  NetworkTab(app: widget.app, server: widget.server),
                  DatabasesTab(app: widget.app, server: widget.server),
                  SchedulesTab(app: widget.app, server: widget.server),
                  StartupTab(app: widget.app, server: widget.server),
                  ActivityTab(app: widget.app, server: widget.server),
                ],
              ),
            ),
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              SafeArea(
                top: false,
                child: _ServerNavBar(controller: _tabs, onMore: _showMore),
              ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.app,
    required this.socket,
    required this.server,
    required this.name,
    required this.onRename,
  });

  final AppState app;
  final ConsoleSocket socket;
  final ServerSummary server;
  final String name;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([app, socket]),
      builder: (context, _) {
        final state = socket.serverState ?? app.stateFor(server);
        final address = server.primaryAddress;
        final pendingPower = app.isPowerPending(server.uuid);

        return Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'SERVER',
                          style: TextStyle(
                            fontFamily: kMono,
                            fontFamilyFallback: kMonoFallback,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                            color: Palette.textMuted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Hero(
                          tag: 'server-name-${server.uuid}',
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: kSans,
                              fontSize: 23,
                              height: 1.1,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.6,
                              color: Palette.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz_rounded, size: 20),
                    color: Palette.cardHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Palette.border),
                    ),
                    onSelected: (value) {
                      if (value == 'copy') {
                        final target = server.primaryAddress;
                        if (target == null) return;
                        Clipboard.setData(ClipboardData(text: target));
                        HapticFeedback.selectionClick();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Copied $target')),
                        );
                      } else if (value == 'reconnect') {
                        socket.reconnect();
                      } else if (value == 'reload') {
                        app.refreshStats();
                      } else if (value == 'rename') {
                        onRename();
                      }
                    },
                    itemBuilder: (context) => [
                      if (server.primaryAddress != null)
                        const PopupMenuItem<String>(
                          value: 'copy',
                          child: Text('Copy address', style: T.bodyDim),
                        ),
                      const PopupMenuItem<String>(
                        value: 'rename',
                        child: Text('Rename server', style: T.bodyDim),
                      ),
                      const PopupMenuItem<String>(
                        value: 'reconnect',
                        child: Text('Reconnect console', style: T.bodyDim),
                      ),
                      const PopupMenuItem<String>(
                        value: 'reload',
                        child: Text('Refresh stats', style: T.bodyDim),
                      ),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 3, 20, 0),
                child: Row(
                  children: [
                    if (pendingPower) ...[
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      ),
                      const SizedBox(width: 7),
                    ],
                    StatusPill(status: state, compact: true),
                    if (address != null && address.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        width: 3,
                        height: 3,
                        decoration: const BoxDecoration(
                          color: Palette.textMuted,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          address,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: kMono,
                            fontFamilyFallback: kMonoFallback,
                            fontSize: 10,
                            color: Palette.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ServerNavBar extends StatelessWidget {
  const _ServerNavBar({required this.controller, required this.onMore});

  final TabController controller;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final index = controller.index;
    final selected = index <= 3 ? index : 4;
    final moreLabel = switch (index) {
      4 => 'Backups',
      5 => 'Network',
      6 => 'Databases',
      7 => 'Schedules',
      8 => 'Startup',
      9 => 'Activity',
      _ => 'More',
    };
    final moreIcon = switch (index) {
      4 => Icons.inventory_2_outlined,
      5 => Icons.lan_outlined,
      6 => Icons.storage_outlined,
      7 => Icons.schedule_outlined,
      8 => Icons.tune_rounded,
      9 => Icons.history_rounded,
      _ => Icons.more_horiz_rounded,
    };
    final moreSelectedIcon = switch (index) {
      4 => Icons.inventory_2_rounded,
      5 => Icons.lan_rounded,
      6 => Icons.storage_rounded,
      7 => Icons.schedule_rounded,
      8 => Icons.tune_rounded,
      9 => Icons.history_rounded,
      _ => Icons.more_horiz_rounded,
    };
    return Container(
      decoration: const BoxDecoration(
        color: Palette.surface,
        border: Border(top: BorderSide(color: Palette.border)),
      ),
      child: NavigationBar(
        height: 68,
        selectedIndex: selected,
        elevation: 0,
        backgroundColor: Colors.transparent,
        indicatorColor: Palette.accentSoft,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (value) {
          if (value == 4) {
            onMore();
          } else {
            controller.animateTo(value);
          }
        },
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.terminal_outlined),
            selectedIcon: Icon(Icons.terminal_rounded),
            label: 'Console',
          ),
          NavigationDestination(
            icon: Icon(Icons.group_outlined),
            selectedIcon: Icon(Icons.group_rounded),
            label: 'Players',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder_rounded),
            label: 'Files',
          ),
          NavigationDestination(
            icon: Icon(moreIcon),
            selectedIcon: Icon(moreSelectedIcon),
            label: moreLabel,
          ),
        ],
      ),
    );
  }
}

class _MoreTile extends StatelessWidget {
  const _MoreTile({
    required this.icon,
    required this.label,
    required this.index,
    required this.active,
  });

  final IconData icon;
  final String label;
  final int index;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: () => Navigator.of(context).pop(index),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      leading: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Palette.accentSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 17, color: Palette.accent),
      ),
      title: Text(
        label,
        style: T.body.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      trailing: Icon(
        active ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
        size: 18,
        color: active ? Palette.accent : Palette.textMuted,
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.name, required this.description});

  final String name;
  final String description;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.name,
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.description,
  );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the server a name.');
      return;
    }
    Navigator.of(context).pop((name, _description.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Server details'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppField(controller: _name, label: 'Name'),
            const SizedBox(height: 14),
            AppField(
              controller: _description,
              label: 'Description',
              hint: 'Optional',
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _error!,
                  style: const TextStyle(color: Palette.danger, fontSize: 12.5),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: Palette.textDim),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _submit,
          style: TextButton.styleFrom(foregroundColor: Palette.accent),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
