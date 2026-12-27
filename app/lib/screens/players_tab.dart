import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../app_state.dart';
import '../console_socket.dart';
import '../minecraft_status.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// Minecraft player administration.
///
/// The lists come from the server files (`whitelist.json`,
/// `banned-players.json`, `ops.json`) so they render even when the console is
/// down. Changes are sent as console commands, which is what keeps the running
/// server's own state in sync.
class PlayersTab extends StatefulWidget {
  const PlayersTab({
    super.key,
    required this.app,
    required this.server,
    required this.socket,
  });

  final AppState app;
  final ServerSummary server;
  final ConsoleSocket socket;

  @override
  State<PlayersTab> createState() => _PlayersTabState();
}

class _PlayersTabState extends State<PlayersTab> {
  List<_Player> _whitelist = const <_Player>[];
  List<_Player> _banned = const <_Player>[];
  List<_Player> _ops = const <_Player>[];
  List<MinecraftPlayer> _external = const <MinecraftPlayer>[];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    final api = widget.app.api;
    if (api == null) return;
    if (!silent) setState(() => _loading = true);
    unawaited(_loadExternal());
    try {
      final results = await Future.wait([
        _readJson(api, '/whitelist.json'),
        _readJson(api, '/banned-players.json'),
        _readJson(api, '/ops.json'),
      ]);
      if (!mounted) return;
      setState(() {
        _whitelist = _parseWhitelist(results[0]);
        _banned = _parseBanned(results[1]);
        _ops = _parseOps(results[2]);
        _error = null;
      });
    } on ApiException catch (failure) {
      if (!mounted) return;
      setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadExternal() async {
    final players = await MinecraftStatus.onlinePlayers(
      widget.server.primaryAddress,
    );
    if (!mounted) return;
    setState(() => _external = players);
  }

  Future<List<dynamic>> _readJson(PteroApi api, String path) async {
    try {
      final raw = await api.fileContents(widget.server.uuid, path);
      if (raw.trim().isEmpty) return const <dynamic>[];
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : const <dynamic>[];
    } on ApiException catch (failure) {
      if (failure.status == 404) return const <dynamic>[];
      rethrow;
    } on FormatException {
      return const <dynamic>[];
    }
  }

  List<_Player> _parseWhitelist(List<dynamic> rows) {
    return [
      for (final row in rows)
        if (asString(asMap(row)['name']).isNotEmpty)
          _Player(
            name: asString(asMap(row)['name']),
            uuid: asString(asMap(row)['uuid']),
          ),
    ];
  }

  List<_Player> _parseBanned(List<dynamic> rows) {
    return [
      for (final row in rows)
        if (asString(asMap(row)['name']).isNotEmpty)
          _Player(
            name: asString(asMap(row)['name']),
            uuid: asString(asMap(row)['uuid']),
            detail: [
              if (asString(asMap(row)['reason']).isNotEmpty)
                asString(asMap(row)['reason']),
              if (asString(asMap(row)['expires']).isNotEmpty &&
                  asString(asMap(row)['expires']) != 'forever')
                'until ${asString(asMap(row)['expires'])}',
            ].join(' · '),
          ),
    ];
  }

  List<_Player> _parseOps(List<dynamic> rows) {
    return [
      for (final row in rows)
        if (asString(asMap(row)['name']).isNotEmpty)
          _Player(
            name: asString(asMap(row)['name']),
            uuid: asString(asMap(row)['uuid']),
            detail: 'level ${asInt(asMap(row)['level'], 4)}',
          ),
    ];
  }

  Future<void> _command(String command, String done) async {
    if (!widget.socket.connected) {
      _toast('Console is offline. Start the server, then reconnect.');
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    widget.socket.sendCommand(command);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    await _load(silent: true);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(done);
  }

  bool _refuseName(String name) {
    if (MinecraftPlayer.isSafeName(name)) return false;
    _toast('That is not a valid player name. Use the console instead.');
    return true;
  }

  Future<void> _onlineActions(MinecraftPlayer player) async {
    if (_refuseName(player.name)) return;
    if (!widget.socket.connected) {
      _toast('Console is offline. Start the server, then reconnect.');
      return;
    }
    await showModalBottomSheet<void>(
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
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(player.name, style: T.title),
                    const SizedBox(height: 2),
                    Text('Online player', style: T.small),
                  ],
                ),
              ),
              _ActionTile(
                icon: Icons.logout_rounded,
                label: 'Kick',
                onTap: () {
                  Navigator.of(context).pop();
                  _command('kick ${player.name}', 'Kicked ${player.name}');
                },
              ),
              _ActionTile(
                icon: Icons.favorite_outline_rounded,
                label: 'Heal',
                onTap: () {
                  Navigator.of(context).pop();
                  _command('heal ${player.name}', 'Healed ${player.name}');
                },
              ),
              _ActionTile(
                icon: Icons.cleaning_services_outlined,
                label: 'Clear inventory',
                onTap: () {
                  Navigator.of(context).pop();
                  _command(
                    'clear ${player.name}',
                    'Cleared ${player.name}\'s inventory',
                  );
                },
              ),
              _ActionTile(
                icon: Icons.shield_outlined,
                label: 'Make operator',
                onTap: () {
                  Navigator.of(context).pop();
                  _command('op ${player.name}', 'Opped ${player.name}');
                },
              ),
              _ActionTile(
                icon: Icons.remove_moderator_outlined,
                label: 'Remove operator',
                onTap: () {
                  Navigator.of(context).pop();
                  _command('deop ${player.name}', 'Deopped ${player.name}');
                },
              ),
              _ActionTile(
                icon: Icons.block_rounded,
                label: 'Ban',
                danger: true,
                onTap: () async {
                  Navigator.of(context).pop();
                  final result = await _askBan(player.name);
                  if (result == null) return;
                  final (name, reason) = result;
                  await _command(
                    'ban $name${reason.isEmpty ? '' : ' $reason'}',
                    'Banned $name',
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _askName({
    required String title,
    required String label,
    String? hint,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: AppField(controller: controller, label: label, hint: hint),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Run'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.isEmpty) return null;
    return result;
  }

  Future<(String, String)?> _askBan([String player = '']) async {
    final name = TextEditingController(text: player);
    final reason = TextEditingController();
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ban player'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppField(controller: name, label: 'Player', hint: 'Username'),
            const SizedBox(height: 14),
            AppField(controller: reason, label: 'Reason', hint: 'Optional'),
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
            ).pop((name.text.trim(), reason.text.trim())),
            child: const Text('Ban'),
          ),
        ],
      ),
    );
    name.dispose();
    reason.dispose();
    if (result == null || result.$1.isEmpty) return null;
    return result;
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.socket,
      builder: (context, _) {
        final merged = <String, MinecraftPlayer>{
          for (final name in widget.socket.onlinePlayers)
            name: MinecraftPlayer(name: name),
          for (final player in _external) player.name: player,
        };
        final online = merged.values.toList();
        final onlineLabel = online.isNotEmpty
            ? '${online.length} online'
            : widget.socket.connected
            ? '0 online'
            : 'console offline';

        return RefreshIndicator(
          color: Palette.accent,
          backgroundColor: Palette.cardHigh,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
            children: [
              if (!widget.socket.connected)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                  decoration: BoxDecoration(
                    color: Palette.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Palette.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.terminal_rounded,
                        size: 15,
                        color: Palette.warn,
                      ),
                      const SizedBox(width: 9),
                      const Expanded(
                        child: Text(
                          'Console offline. Lists are read-only until the node connects.',
                          style: T.small,
                        ),
                      ),
                      TextButton(
                        onPressed: widget.socket.reconnect,
                        style: TextButton.styleFrom(
                          foregroundColor: Palette.accent,
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              if (_error != null) ...[
                ErrorBanner(message: _error!, onRetry: _load),
                const SizedBox(height: 14),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              SectionLabel(
                'Players',
                trailing: Text(
                  onlineLabel,
                  style: T.tiny.copyWith(
                    color: widget.socket.connected
                        ? Palette.online
                        : Palette.textMuted,
                  ),
                ),
              ),
              if (online.isNotEmpty)
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (final player in online)
                      _PlayerChip(
                        player: player,
                        onTap: () => _onlineActions(player),
                      ),
                  ],
                )
              else
                PCard(
                  child: Text(
                    widget.socket.connected
                        ? 'No join/leave events seen yet in this session.'
                        : 'Console offline, and the public status lookup found nobody.',
                    style: T.small,
                  ),
                ),
              const SizedBox(height: 18),
              const SectionLabel('Quick commands'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _QuickButton(
                    icon: Icons.verified_user_outlined,
                    label: 'Whitelist on',
                    onPressed: widget.socket.connected && !_busy
                        ? () => _command('whitelist on', 'Whitelist enabled')
                        : null,
                  ),
                  _QuickButton(
                    icon: Icons.block_outlined,
                    label: 'Whitelist off',
                    onPressed: widget.socket.connected && !_busy
                        ? () => _command('whitelist off', 'Whitelist disabled')
                        : null,
                  ),
                  _QuickButton(
                    icon: Icons.refresh_rounded,
                    label: 'Reload',
                    onPressed: widget.socket.connected && !_busy
                        ? () =>
                              _command('whitelist reload', 'Whitelist reloaded')
                        : null,
                  ),
                  _QuickButton(
                    icon: Icons.campaign_outlined,
                    label: 'Broadcast',
                    onPressed: widget.socket.connected && !_busy
                        ? () async {
                            final message = await _askName(
                              title: 'Broadcast',
                              label: 'Message',
                              hint: 'Message to every player',
                            );
                            if (message == null) return;
                            await _command('say $message', 'Broadcast sent');
                          }
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _section(
                title: 'Whitelist',
                rows: _whitelist,
                addLabel: 'ADD',
                emptyText: 'No whitelist entries.',
                actionLabel: 'REMOVE',
                onAdd: () async {
                  final name = await _askName(
                    title: 'Whitelist player',
                    label: 'Player',
                    hint: 'Username',
                  );
                  if (name == null) return;
                  await _command('whitelist add $name', 'Added $name');
                },
                onAction: (player) => _command(
                  'whitelist remove ${player.name}',
                  'Removed ${player.name}',
                ),
              ),
              const SizedBox(height: 18),
              _section(
                title: 'Banned',
                rows: _banned,
                addLabel: 'BAN',
                emptyText: 'No banned players.',
                actionLabel: 'PARDON',
                onAdd: () async {
                  final result = await _askBan();
                  if (result == null) return;
                  final (name, reason) = result;
                  await _command(
                    'ban $name${reason.isEmpty ? '' : ' $reason'}',
                    'Banned $name',
                  );
                },
                onAction: (player) => _command(
                  'pardon ${player.name}',
                  'Pardoned ${player.name}',
                ),
              ),
              const SizedBox(height: 18),
              _section(
                title: 'Operators',
                rows: _ops,
                addLabel: 'OP',
                emptyText: 'No operators.',
                actionLabel: 'DEOP',
                onAdd: () async {
                  final name = await _askName(
                    title: 'Make operator',
                    label: 'Player',
                    hint: 'Username',
                  );
                  if (name == null) return;
                  await _command('op $name', 'Opped $name');
                },
                onAction: (player) =>
                    _command('deop ${player.name}', 'Deopped ${player.name}'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _section({
    required String title,
    required List<_Player> rows,
    required String addLabel,
    required String emptyText,
    required String actionLabel,
    required VoidCallback onAdd,
    required void Function(_Player) onAction,
  }) {
    final enabled = widget.socket.connected && !_busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          title,
          trailing: TextButton(
            onPressed: enabled ? onAdd : null,
            style: TextButton.styleFrom(
              foregroundColor: Palette.accent,
              disabledForegroundColor: Palette.textMuted,
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              addLabel,
              style: const TextStyle(
                fontFamily: kMono,
                fontFamilyFallback: kMonoFallback,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 1,
              ),
            ),
          ),
        ),
        if (rows.isEmpty)
          PCard(child: Text(emptyText, style: T.small))
        else
          PCard(
            padding: const EdgeInsets.fromLTRB(13, 4, 8, 4),
            child: Column(
              children: [
                for (var index = 0; index < rows.length; index++) ...[
                  if (index > 0)
                    const Divider(height: 1, color: Palette.border),
                  _PlayerRow(
                    player: rows[index],
                    actionLabel: actionLabel,
                    enabled: enabled,
                    onAction: () {
                      if (!_refuseName(rows[index].name)) onAction(rows[index]);
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _QuickButton extends StatelessWidget {
  const _QuickButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 15),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.textDim,
        disabledForegroundColor: Palette.textMuted,
        side: const BorderSide(color: Palette.border),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
          fontFamily: kSans,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

class _Player {
  const _Player({required this.name, this.uuid = '', this.detail = ''});

  final String name;
  final String uuid;
  final String detail;
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.player,
    required this.actionLabel,
    required this.enabled,
    required this.onAction,
  });

  final _Player player;
  final String actionLabel;
  final bool enabled;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  player.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.body.copyWith(fontWeight: FontWeight.w500),
                ),
                if (player.detail.isNotEmpty || player.uuid.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    player.detail.isNotEmpty
                        ? player.detail
                        : player.uuid.substring(
                            0,
                            player.uuid.length.clamp(0, 8),
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: kMono,
                      fontFamilyFallback: kMonoFallback,
                      fontSize: 10,
                      color: Palette.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: enabled ? onAction : null,
            style: TextButton.styleFrom(
              foregroundColor: actionLabel == 'PARDON'
                  ? Palette.online
                  : Palette.textDim,
              disabledForegroundColor: Palette.textMuted,
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionLabel,
              style: const TextStyle(
                fontFamily: kMono,
                fontFamilyFallback: kMonoFallback,
                fontSize: 9,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerChip extends StatelessWidget {
  const _PlayerChip({required this.player, required this.onTap});

  final MinecraftPlayer player;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(5, 4, 9, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (player.uuid.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: Image.network(
                    'https://crafatar.com/avatars/${player.uuid}?size=40&overlay',
                    width: 20,
                    height: 20,
                    errorBuilder: (context, error, stack) => const _PlayerDot(),
                  ),
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: _PlayerDot(),
                ),
              const SizedBox(width: 7),
              Text(
                player.name,
                style: const TextStyle(
                  fontFamily: kMono,
                  fontFamilyFallback: kMonoFallback,
                  fontSize: 11,
                  color: Palette.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? Palette.danger : Palette.text;
    return ListTile(
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: (danger ? Palette.danger : Palette.accent).withValues(
            alpha: 0.10,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          size: 17,
          color: danger ? Palette.danger : Palette.accent,
        ),
      ),
      title: Text(
        label,
        style: T.body.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        size: 17,
        color: Palette.textMuted,
      ),
    );
  }
}

class _PlayerDot extends StatelessWidget {
  const _PlayerDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      decoration: const BoxDecoration(
        color: Palette.online,
        shape: BoxShape.circle,
      ),
    );
  }
}
