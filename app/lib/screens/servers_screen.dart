import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'connect_screen.dart';
import 'server_screen.dart';
import 'settings_screen.dart';

class ServersScreen extends StatefulWidget {
  const ServersScreen({super.key, required this.app});

  final AppState app;

  @override
  State<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends State<ServersScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _filter = 'all';
  @override
  void initState() {
    super.initState();
    widget.app.startPolling();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.app.servers.isEmpty && !widget.app.loadingServers) {
        widget.app.refreshServers();
      }
    });
  }

  @override
  void dispose() {
    widget.app.stopPolling();
    _searchController.dispose();
    super.dispose();
  }

  void _openServer(ServerSummary server) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ServerScreen(app: widget.app, server: server),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.app,
      builder: (context, _) {
        final app = widget.app;
        final servers = app.servers;
        final online = servers
            .where((server) => app.stateFor(server) == 'running')
            .length;
        final synced = app.lastSynced;

        final cpuValues = servers
            .map((server) => app.statsFor(server.uuid)?.cpuPercent)
            .whereType<double>()
            .toList();
        final avgCpu = cpuValues.isEmpty
            ? 0.0
            : cpuValues.reduce((a, b) => a + b) / cpuValues.length;
        final query = _query.trim().toLowerCase();
        final filtered = servers.where((server) {
          final running = app.stateFor(server) == 'running';
          if (_filter == 'online' && !running) return false;
          if (_filter == 'offline' && running) return false;
          return server.name.toLowerCase().contains(query) ||
              server.identifier.toLowerCase().contains(query) ||
              server.nodeName.toLowerCase().contains(query) ||
              (server.primaryAddress ?? '').toLowerCase().contains(query);
        }).toList();

        return Scaffold(
          drawer: _PanelDrawer(app: app),
          body: RefreshIndicator(
            color: Palette.accent,
            backgroundColor: Palette.cardHigh,
            onRefresh: app.refreshServers,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar.large(
                  title: const Text('Servers'),
                  backgroundColor: Palette.bg,
                  surfaceTintColor: Colors.transparent,
                  scrolledUnderElevation: 0,
                  leading: Builder(
                    builder: (context) => IconButton(
                      tooltip: 'Panels',
                      onPressed: () => Scaffold.of(context).openDrawer(),
                      icon: const Icon(Icons.menu_rounded, size: 22),
                    ),
                  ),
                  actions: [
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: app.refreshServers,
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: PCard(
                      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
                      child: Row(
                        children: [
                          _OnlineRing(
                            value: servers.isEmpty
                                ? 0
                                : online / servers.length,
                            center: '$online/${servers.length}',
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  servers.isNotEmpty && online == servers.length
                                      ? 'ALL SERVERS ONLINE'
                                      : 'SERVERS ONLINE',
                                  style: T.tiny.copyWith(
                                    color: Palette.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '$online of ${servers.length} online',
                                  style: const TextStyle(
                                    fontFamily: kSans,
                                    fontSize: 20,
                                    height: 1.1,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.4,
                                    color: Palette.text,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  synced == null
                                      ? 'Not synced yet'
                                      : 'Synced ${formatRelative(synced)}',
                                  style: T.small,
                                ),
                                if (app.usingCache) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Cached data · refresh when online',
                                    style: T.tiny.copyWith(color: Palette.warn),
                                  ),
                                ],
                                const SizedBox(height: 11),
                                Row(
                                  children: [
                                    _MiniStat(
                                      label: 'AVG CPU',
                                      value: '${formatPercent(avgCpu)}%',
                                    ),
                                    const SizedBox(width: 18),
                                    _MiniStat(
                                      label: 'TOTAL',
                                      value: '${servers.length}',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: SearchBar(
                      controller: _searchController,
                      hintText: 'Search servers',
                      leading: const Icon(Icons.search_rounded, size: 19),
                      elevation: const WidgetStatePropertyAll(0.0),
                      backgroundColor: const WidgetStatePropertyAll(
                        Palette.card,
                      ),
                      side: const WidgetStatePropertyAll(
                        BorderSide(color: Palette.border),
                      ),
                      shape: WidgetStatePropertyAll(
                        RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 14),
                      ),
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(
                          fontFamily: kSans,
                          fontSize: 14,
                          color: Palette.text,
                        ),
                      ),
                      trailing: _query.isEmpty
                          ? null
                          : [
                              IconButton(
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                            ],
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _ServerFilterChip(
                          label: 'All',
                          count: servers.length,
                          selected: _filter == 'all',
                          onTap: () => setState(() => _filter = 'all'),
                        ),
                        _ServerFilterChip(
                          label: 'Online',
                          count: online,
                          selected: _filter == 'online',
                          onTap: () => setState(() => _filter = 'online'),
                        ),
                        _ServerFilterChip(
                          label: 'Offline',
                          count: servers.length - online,
                          selected: _filter == 'offline',
                          onTap: () => setState(() => _filter = 'offline'),
                        ),
                      ],
                    ),
                  ),
                ),
                if (app.serversError != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: ErrorBanner(
                        message: app.serversError!,
                        onRetry: app.refreshServers,
                      ),
                    ),
                  ),
                if (app.loadingServers && servers.isEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        children: [
                          for (var index = 0; index < 3; index++) ...[
                            const _ServerSkeleton(),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
                  )
                else if (servers.isEmpty && app.serversError == null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.dns_outlined,
                      title: 'No servers on this account',
                      body:
                          'This API key can only see servers the panel account owns.',
                      action: PrimaryButton(
                        label: 'Add another panel',
                        icon: Icons.add_rounded,
                        expand: false,
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (context) =>
                                ConnectScreen(app: app, asAddFlow: true),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.search_off_rounded,
                      title: 'No servers match',
                      body: query.isEmpty
                          ? 'No server is $_filter right now.'
                          : 'Try a name, port or node, or the All filter.',
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                    sliver: SliverList.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final server = filtered[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _ServerCard(
                            server: server,
                            stats: app.statsFor(server.uuid),
                            status: app.stateFor(server),
                            history: app.cpuHistoryFor(server.uuid),
                            onTap: () => _openServer(server),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PanelDrawer extends StatelessWidget {
  const _PanelDrawer({required this.app});

  final AppState app;

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).pop();
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (context) => page));
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: Palette.surface,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  const BrandMark(size: 34),
                  const SizedBox(width: 11),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'PTEROPOCKET',
                        style: TextStyle(
                          fontFamily: kSans,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.7,
                          color: Palette.text,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Client API',
                        style: TextStyle(
                          fontFamily: kMono,
                          fontFamilyFallback: kMonoFallback,
                          fontSize: 9,
                          letterSpacing: 0.8,
                          color: Palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
              child: Text('PANELS', style: T.tiny),
            ),
            for (final account in app.accounts)
              ListTile(
                selected: account.id == app.activeAccountId,
                selectedTileColor: Palette.accentSoft,
                selectedColor: Palette.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: Icon(
                  account.id == app.activeAccountId
                      ? Icons.check_circle_rounded
                      : Icons.dns_outlined,
                  size: 19,
                ),
                title: Text(
                  account.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.body.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                subtitle: Text(
                  account.host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: kMono,
                    fontFamilyFallback: kMonoFallback,
                    fontSize: 10,
                    color: Palette.textMuted,
                  ),
                ),
                onTap: () {
                  Navigator.of(context).pop();
                  if (account.id != app.activeAccountId) {
                    app.setActiveAccount(account.id);
                  }
                },
              ),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              leading: const Icon(Icons.add_rounded, size: 19),
              title: Text(
                'Add panel',
                style: T.body.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onTap: () =>
                  _push(context, ConnectScreen(app: app, asAddFlow: true)),
            ),
            const Divider(height: 26, color: Palette.border),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              leading: const Icon(Icons.settings_outlined, size: 19),
              title: Text(
                'Settings',
                style: T.body.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onTap: () => _push(context, SettingsScreen(app: app)),
            ),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              leading: const Icon(Icons.refresh_rounded, size: 19),
              title: Text(
                'Refresh now',
                style: T.body.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onTap: () {
                Navigator.of(context).pop();
                app.refreshServers();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerFilterChip extends StatelessWidget {
  const _ServerFilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text('$label $count'),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      backgroundColor: Palette.card,
      selectedColor: Palette.accentSoft,
      side: BorderSide(color: selected ? Palette.accentBorder : Palette.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      labelStyle: TextStyle(
        fontFamily: kSans,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: selected ? Palette.accent : Palette.textDim,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _OnlineRing extends StatelessWidget {
  const _OnlineRing({required this.value, required this.center});

  final double value;
  final String center;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 66,
      height: 66,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutCubic,
        builder: (context, animated, _) => CustomPaint(
          painter: _RingPainter(value: animated),
          child: Center(
            child: Text(
              center,
              style: const TextStyle(
                fontFamily: kSans,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: Palette.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.value});

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide - 5) / 2;
    final background = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = Palette.border;
    final foreground = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = value >= 1 ? Palette.green : Palette.accent;

    canvas.drawCircle(center, radius, background);
    if (value > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * value.clamp(0.0, 1.0),
        false,
        foreground,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.value != value;
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: T.tiny.copyWith(fontSize: 9)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontFamily: kMono,
            fontFamilyFallback: kMonoFallback,
            fontSize: 11.5,
            color: Palette.textDim,
          ),
        ),
      ],
    );
  }
}

class _ServerSkeleton extends StatelessWidget {
  const _ServerSkeleton();

  @override
  Widget build(BuildContext context) {
    return PCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Skeleton(width: 9, height: 9, radius: 5),
              SizedBox(width: 10),
              Skeleton(width: 130, height: 15),
              Spacer(),
              Skeleton(width: 36, height: 9),
            ],
          ),
          const SizedBox(height: 10),
          const Skeleton(width: 170, height: 10),
          const SizedBox(height: 14),
          const Skeleton(height: 4),
          const SizedBox(height: 9),
          const Skeleton(height: 4),
        ],
      ),
    );
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({
    required this.server,
    required this.stats,
    required this.status,
    required this.history,
    required this.onTap,
  });

  final ServerSummary server;
  final ResourceStats? stats;
  final String status;
  final List<double> history;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (server.primaryAddress != null && server.primaryAddress!.isNotEmpty)
        server.primaryAddress!,
      if (server.nodeName.isNotEmpty) server.nodeName,
    ].join('  ·  ');

    return PCard(
      onTap: onTap,
      color: Color.alphaBlend(
        statusColor(status).withValues(alpha: 0.04),
        Palette.card,
      ),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusDot(status: status),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  server.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.cardTitle,
                ),
              ),
              const SizedBox(width: 8),
              if (history.length > 2) ...[
                SizedBox(
                  width: 52,
                  height: 20,
                  child: Sparkline(
                    values: history,
                    height: 20,
                    color: statusColor(status).withValues(alpha: 0.85),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              StatusPill(status: status, compact: true),
            ],
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: kMono,
                  fontSize: 11,
                  color: Palette.textMuted,
                ),
              ),
            ),
          ],
          const SizedBox(height: 13),
          ServerLimits(server: server, stats: stats),
        ],
      ),
    );
  }
}
