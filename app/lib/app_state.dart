import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'models.dart';
import 'storage.dart';

class AppState extends ChangeNotifier {
  bool _disposed = false;
  final Store _store = Store.instance;

  List<Account> accounts = <Account>[];
  String? activeAccountId;
  PteroApi? api;
  List<ServerSummary> servers = <ServerSummary>[];
  final Map<String, ResourceStats> stats = <String, ResourceStats>{};
  final Map<String, List<double>> cpuHistory = <String, List<double>>{};
  bool booting = true;
  bool loadingServers = false;
  String? serversError;
  DateTime? lastSynced;
  bool usingCache = false;

  /// Power actions are async on the node. They are tracked per server so a
  /// slow restart on one server does not block actions on another.
  final Map<String, String> _pendingPowerSignals = <String, String>{};
  final Map<String, String> _powerNotices = <String, String>{};
  final Set<String> _powerFailed = <String>{};

  bool isPowerPending(String uuid) => _pendingPowerSignals.containsKey(uuid);
  String? pendingPowerSignalFor(String uuid) => _pendingPowerSignals[uuid];
  String? powerNoticeFor(String uuid) => _powerNotices[uuid];
  bool powerFailedFor(String uuid) => _powerFailed.contains(uuid);

  Timer? _pollTimer;
  bool _refreshingStats = false;

  Account? get account =>
      _findAccount(activeAccountId) ??
      (accounts.isEmpty ? null : accounts.first);

  Account? _findAccount(String? id) {
    if (id == null) return null;
    for (final candidate in accounts) {
      if (candidate.id == id) return candidate;
    }
    return null;
  }

  ResourceStats? statsFor(String uuid) => stats[uuid];

  List<double> cpuHistoryFor(String uuid) =>
      cpuHistory[uuid] ?? const <double>[];

  void _recordCpu(String uuid, double value) {
    final history = cpuHistory.putIfAbsent(uuid, () => <double>[]);
    history.add(value);
    if (history.length > 48) history.removeAt(0);
  }

  String stateFor(ServerSummary server) {
    final live = stats[server.uuid];
    if (live != null && live.state.isNotEmpty) return live.state;
    return server.displayStatus;
  }

  Future<void> bootstrap() async {
    await _store.init();
    accounts = await _store.loadAccounts();
    activeAccountId = await _store.activeAccountId();
    final current = _findAccount(activeAccountId);
    if (current != null) {
      activeAccountId = current.id;
      api = PteroApi(current);
      unawaited(_loadCache(current.id));
    } else if (accounts.isNotEmpty) {
      activeAccountId = accounts.first.id;
      api = PteroApi(accounts.first);
      unawaited(_loadCache(accounts.first.id));
    }
    booting = false;
    notifyListeners();
    if (api != null) unawaited(refreshServers());
  }

  Future<void> addAccount({
    required String label,
    required String url,
    required String key,
  }) async {
    final normalized = normalizeUrl(url);
    if (normalized == null) {
      throw ApiException('Enter a panel address like panel.example.com');
    }
    if (normalized.startsWith('http://')) {
      throw ApiException(
        'Use the HTTPS address of your panel. Cleartext HTTP is blocked on Android.',
      );
    }
    if (key.trim().isEmpty) {
      throw ApiException('Paste a client API key from the panel first.');
    }

    final host = Uri.tryParse(normalized)?.host ?? normalized;
    final candidate = Account(
      id: _newId(),
      label: label.trim().isEmpty ? host : label.trim(),
      baseUrl: normalized,
      apiKey: key.trim(),
    );

    final probe = PteroApi(candidate);
    try {
      // A web page or a wrong path also answers 200, with nothing to parse.
      if ((await probe.clientAccount()).isEmpty) {
        throw ApiException(
          'That address did not answer like a panel. Check the URL.',
        );
      }
    } finally {
      probe.close();
    }

    accounts = [...accounts, candidate];
    api?.close();
    api = PteroApi(candidate);
    activeAccountId = candidate.id;
    _resetSync();
    stats.clear();
    _pendingPowerSignals.clear();
    _powerNotices.clear();
    _powerFailed.clear();
    cpuHistory.clear();
    servers = const <ServerSummary>[];
    serversError = null;
    await _store.saveAccounts(accounts);
    await _store.setActiveAccountId(candidate.id);
    notifyListeners();
    await refreshServers();
  }

  Future<void> setActiveAccount(String id) async {
    if (id == activeAccountId && api != null) return;
    activeAccountId = id;
    api?.close();
    api = null;
    _resetSync();
    stats.clear();
    _pendingPowerSignals.clear();
    _powerNotices.clear();
    _powerFailed.clear();
    cpuHistory.clear();
    servers = const <ServerSummary>[];
    serversError = null;
    final target = _findAccount(id);
    if (target != null) api = PteroApi(target);
    await _store.setActiveAccountId(api == null ? null : id);
    notifyListeners();
    if (api != null) await refreshServers();
  }

  Future<void> removeAccount(String id) async {
    accounts = accounts.where((candidate) => candidate.id != id).toList();
    await _store.clearCache(id);
    await _store.saveAccounts(accounts);
    if (activeAccountId == id) {
      api?.close();
      api = null;
      activeAccountId = null;
      _resetSync();
      stats.clear();
      _pendingPowerSignals.clear();
      _powerNotices.clear();
      _powerFailed.clear();
      cpuHistory.clear();
      servers = const <ServerSummary>[];
      serversError = null;
      final next = accounts.isEmpty ? null : accounts.first;
      if (next != null) {
        activeAccountId = next.id;
        api = PteroApi(next);
        unawaited(_loadCache(next.id));
      }
      await _store.setActiveAccountId(activeAccountId);
      notifyListeners();
      if (api != null) await refreshServers();
    } else {
      notifyListeners();
    }
  }

  Future<void> forgetEverything() async {
    stopPolling();
    api?.close();
    api = null;
    accounts = <Account>[];
    activeAccountId = null;
    _resetSync();
    stats.clear();
    _pendingPowerSignals.clear();
    _powerNotices.clear();
    _powerFailed.clear();
    cpuHistory.clear();
    servers = const <ServerSummary>[];
    serversError = null;
    await _store.saveAccounts(accounts);
    await _store.setActiveAccountId(null);
    notifyListeners();
  }

  /// Forgets the sync state of the previous account, including a request that
  /// is still in flight for it.
  void _resetSync() {
    loadingServers = false;
    usingCache = false;
    lastSynced = null;
  }

  Future<void> refreshServers() async {
    final client = api;
    if (client == null || loadingServers) return;
    loadingServers = true;
    serversError = null;
    notifyListeners();
    try {
      final list = await client.servers();
      if (client != api) return;
      servers = list;
      usingCache = false;
      lastSynced = DateTime.now();
      for (final server in servers) {
        stats.putIfAbsent(
          server.uuid,
          () => ResourceStats(state: server.displayStatus),
        );
      }
    } on ApiException catch (failure) {
      if (client != api) return;
      serversError = failure.message;
    } finally {
      if (client == api) {
        loadingServers = false;
        _notifyIfAlive();
      }
    }
    await refreshStats();
  }

  Future<void> refreshStats() async {
    final client = api;
    if (client == null || servers.isEmpty || _refreshingStats) return;
    _refreshingStats = true;
    try {
      // The list can be replaced while we wait, so results are matched to the
      // servers they were asked for.
      final asked = servers;
      final results = await Future.wait(
        asked.map((server) async {
          try {
            return await client.resources(server.uuid);
          } on ApiException {
            return null;
          }
        }),
      );
      if (client != api) return;
      for (var index = 0; index < results.length; index++) {
        final result = results[index];
        if (result != null) {
          final uuid = asked[index].uuid;
          stats[uuid] = result;
          _recordCpu(uuid, result.cpuPercent);
        }
      }
      lastSynced = DateTime.now();
      notifyListeners();
      if (activeAccountId != null) {
        unawaited(
          _store.writeCache(activeAccountId!, {
            'servers': servers.map((server) => server.toJson()).toList(),
            'stats': {
              for (final entry in stats.entries)
                entry.key: entry.value.toJson(),
            },
          }),
        );
      }
    } finally {
      _refreshingStats = false;
    }
  }

  Future<void> setServerState(String uuid, String state) async {
    final current = stats[uuid];
    if (current == null) {
      stats[uuid] = ResourceStats(state: state);
    }
    notifyListeners();
  }

  String _powerLabel(String signal) => switch (signal) {
    'start' => 'Start',
    'restart' => 'Restart',
    'stop' => 'Stop',
    'kill' => 'Kill',
    _ => 'Power action',
  };

  /// Sends a power signal and keeps polling until the node reports a new
  /// state. The UI shows the per-server notice the whole time, so a slow node
  /// does not look like a dead button.
  Future<void> sendPower(String uuid, String signal) async {
    final client = api;
    if (client == null || _pendingPowerSignals.containsKey(uuid)) return;

    _pendingPowerSignals[uuid] = signal;
    _powerFailed.remove(uuid);
    _powerNotices[uuid] = 'Sending ${_powerLabel(signal).toLowerCase()}…';
    notifyListeners();

    try {
      await client.power(uuid, signal);
    } on ApiException catch (failure) {
      _pendingPowerSignals.remove(uuid);
      _powerFailed.add(uuid);
      _powerNotices[uuid] = failure.message;
      notifyListeners();
      rethrow;
    }

    _powerNotices[uuid] = '${_powerLabel(signal)} sent — waiting for the node';
    notifyListeners();
    await _awaitPowerState(uuid, signal, client);
  }

  Future<void> _awaitPowerState(
    String uuid,
    String signal,
    PteroApi client,
  ) async {
    final initial = stats[uuid]?.state ?? '';
    final target = (signal == 'stop' || signal == 'kill')
        ? 'offline'
        : 'running';
    var sawChange = false;

    for (var attempt = 0; attempt < 20; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!_pendingPowerSignals.containsKey(uuid)) return;

      try {
        final next = await client.resources(uuid);
        stats[uuid] = next;
        if (next.state != initial) sawChange = true;
        notifyListeners();

        final reached =
            next.state == target && (signal != 'restart' || sawChange);
        if (reached) {
          _pendingPowerSignals.remove(uuid);
          _powerFailed.remove(uuid);
          _powerNotices[uuid] = 'Server is ${next.state}.';
          notifyListeners();
          return;
        }
      } on ApiException catch (failure) {
        _powerFailed.add(uuid);
        _powerNotices[uuid] = 'Node not reporting: ${failure.message}';
        notifyListeners();
      }
    }

    _pendingPowerSignals.remove(uuid);
    _powerFailed.add(uuid);
    _powerNotices[uuid] = signal == 'restart' && !sawChange
        ? 'The node still reports the old state. Check the console for errors.'
        : 'No state change from the node after 40s.';
    notifyListeners();
  }

  void startPolling({Duration interval = const Duration(seconds: 5)}) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(interval, (_) {
      if (servers.isEmpty) {
        refreshServers();
      } else {
        refreshStats();
      }
    });
  }

  void stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _loadCache(String accountId) async {
    final cache = await _store.readCache(accountId);
    if (cache == null || _disposed) return;
    final rows = asList(cache['servers']);
    final loadedServers = rows
        .map((row) => ServerSummary.fromJson(asMap(row)))
        .toList();
    final loadedStats = <String, ResourceStats>{};
    final rawStats = asMap(cache['stats']);
    for (final entry in rawStats.entries) {
      loadedStats[entry.key] = ResourceStatsCache.fromCache(asMap(entry.value));
    }
    servers = loadedServers;
    stats
      ..clear()
      ..addAll(loadedStats);
    for (final server in loadedServers) {
      stats.putIfAbsent(
        server.uuid,
        () => ResourceStats(state: server.displayStatus),
      );
    }
    usingCache = true;
    _notifyIfAlive();
  }

  void _notifyIfAlive() {
    if (!_disposed) notifyListeners();
  }

  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${accounts.length}';

  /// Accepts `panel.example.com`, `https://panel.example.com/`, or a URL with
  /// `/api` pasted on the end, and returns a clean origin + optional base path.
  static String? normalizeUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) return null;
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return null;

    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    if (path.endsWith('/api/client')) {
      path = path.substring(0, path.length - '/api/client'.length);
    } else if (path.endsWith('/api')) {
      path = path.substring(0, path.length - 4);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host}$port$path';
  }

  @override
  void dispose() {
    _disposed = true;
    stopPolling();
    api?.close();
    super.dispose();
  }
}
