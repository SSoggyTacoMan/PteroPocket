import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'models.dart';

enum ConsoleKind { normal, daemon, system, error }

class ConsoleLine {
  const ConsoleLine(this.seq, this.text, this.kind, {this.at});

  final int seq;
  final String text;
  final ConsoleKind kind;
  final DateTime? at;
}

/// Keeps one Wings websocket open for a server and fans its events out to the
/// UI. Handshake verified against the panel's own client:
///   1. GET /api/client/servers/{uuid}/websocket -> {token, socket}
///   2. connect to `socket`, then send {"event":"auth","args":[token]}
///   3. on "auth success" send "send logs" / "send stats"
class ConsoleSocket extends ChangeNotifier {
  ConsoleSocket({required this.api, required this.serverUuid});

  final PteroApi api;
  final String serverUuid;

  final List<ConsoleLine> _lines = <ConsoleLine>[];
  List<ConsoleLine> get lines => _lines;

  bool connected = false;
  final Set<String> _onlinePlayers = <String>{};
  final List<String> _trace = <String>[];
  List<String> get trace => List<String>.unmodifiable(_trace);
  DateTime _started = DateTime.now();
  Set<String> get onlinePlayers => Set<String>.unmodifiable(_onlinePlayers);
  String? error;
  String? diagnostic;
  String? socketHost;
  String? serverState;
  ResourceStats? liveStats;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _notifyTimer;
  Timer? _retryTimer;
  Timer? _authTimer;
  bool _disposed = false;
  bool _opening = false;
  int _attempt = 0;
  int _seq = 0;
  int _generation = 0;

  static final RegExp _ansi = RegExp(r'\x1B\[[0-9;?]*[ -/]*[@-~]');
  static final RegExp _joined = RegExp(r'([A-Za-z0-9_]{3,16}) joined the game');
  static final RegExp _left = RegExp(
    r'([A-Za-z0-9_]{3,16}) (?:left the game|lost connection)',
  );

  void _mark(String message) {
    final elapsed = DateTime.now().difference(_started).inMilliseconds;
    _trace.add('+${elapsed}ms  $message');
    if (_trace.length > 30) _trace.removeAt(0);
  }

  Future<void> connect() async {
    if (_disposed || _opening) return;
    _opening = true;
    _started = DateTime.now();
    _trace.clear();
    _mark('requesting websocket session');
    _retryTimer?.cancel();
    _retryTimer = null;
    error = null;
    diagnostic = null;
    socketHost = null;
    if (!api.can(serverUuid, 'websocket.connect')) {
      _opening = false;
      connected = false;
      error = 'This API key does not have websocket.connect.';
      diagnostic = 'Missing websocket.connect in meta.user_permissions.';
      _scheduleNotify();
      return;
    }
    _scheduleNotify();
    try {
      final credentials = await api.websocketCredentials(serverUuid);
      final url = asString(credentials['socket']);
      final token = asString(credentials['token']);
      if (url.isEmpty || token.isEmpty) {
        throw ApiException('The panel did not return websocket credentials.');
      }
      _mark('credentials ok');
      await _open(url, token);
    } catch (failure) {
      _fail(failure is ApiException ? failure.message : _shortError(failure));
    } finally {
      _opening = false;
    }
  }

  Future<void> _open(String url, String token) async {
    _teardown();
    final generation = _generation;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      diagnostic = 'Invalid socket URL: $url';
      throw ApiException('The node websocket URL is not valid.');
    }
    socketHost = uri.host;

    WebSocketChannel channel;
    try {
      // Wings only accepts the upgrade when Origin matches the panel URL (or
      // an allowed origin). Browsers send this automatically; native clients
      // do not, so set it explicitly.
      channel = IOWebSocketChannel.connect(
        uri,
        headers: {'Origin': api.account.baseUrl},
      );
    } catch (failure) {
      diagnostic = failure.toString();
      throw ApiException('Could not reach the node.');
    }

    _channel = channel;
    _subscription = channel.stream.listen(
      (raw) => _onMessage(raw, generation),
      onError: (Object failure) => _fail(_shortError(failure), generation),
      onDone: () => _onClosed(generation),
      cancelOnError: false,
    );

    try {
      await channel.ready;
      _mark('socket open');
    } catch (failure) {
      diagnostic = failure.toString();
      _fail(_shortError(failure), generation);
      return;
    }
    if (_disposed || generation != _generation) return;
    _send('auth', token);
    _mark('auth sent');

    _authTimer?.cancel();
    _authTimer = Timer(const Duration(seconds: 15), () {
      if (_disposed || connected) return;
      diagnostic =
          'The socket opened, but no "auth success" arrived within 15s.';
      error = 'The node accepted the socket but never authenticated.';
      _teardown();
      _scheduleNotify();
    });
  }

  void _onMessage(dynamic raw, int generation) {
    if (_disposed || generation != _generation) return;
    if (raw is! String) return;
    Map<String, dynamic> message;
    try {
      message = asMap(jsonDecode(raw));
    } on FormatException {
      return;
    }

    final event = asString(message['event']);
    final args = asList(message['args']);
    final first = args.isEmpty ? null : args.first;

    switch (event) {
      case 'auth success':
        _authTimer?.cancel();
        _mark('auth success');
        connected = true;
        error = null;
        diagnostic = null;
        _attempt = 0;
        _send('send logs', null);
        _send('send stats', null);
      case 'console output':
        final line = asString(first);
        final joined = _joined.firstMatch(line);
        if (joined != null) _onlinePlayers.add(joined.group(1)!);
        final left = _left.firstMatch(line);
        if (left != null) _onlinePlayers.remove(left.group(1)!);
        _append(line);
      case 'install output':
        _append(asString(first), ConsoleKind.system);
      case 'transfer logs':
        _append(asString(first), ConsoleKind.system);
      case 'daemon message':
        _append(asString(first), ConsoleKind.daemon);
      case 'daemon error':
        _append(asString(first), ConsoleKind.error);
      case 'status':
        final status = asString(first, 'offline');
        serverState = status;
        if (status == 'offline') _onlinePlayers.clear();
        _append('server marked as $status', ConsoleKind.system);
      case 'stats':
        _handleStats(first);
      case 'token expiring':
      case 'token expired':
        unawaited(_refreshToken());
      case 'jwt error':
        connected = false;
        error = 'The node rejected the console credentials.';
      case 'backup completed':
        _append('Backup completed.', ConsoleKind.system);
      case 'backup restore completed':
        _append('Backup restored.', ConsoleKind.system);
    }

    _scheduleNotify();
  }

  void _handleStats(dynamic raw) {
    Map<String, dynamic> stats;
    if (raw is String) {
      try {
        stats = asMap(jsonDecode(raw));
      } on FormatException {
        return;
      }
    } else {
      stats = asMap(raw);
    }
    if (stats.isEmpty) return;

    liveStats = ResourceStats.fromSocket(stats);
    final state = asString(stats['state']);
    if (state.isNotEmpty) serverState = state;
  }

  Future<void> _refreshToken() async {
    try {
      final credentials = await api.websocketCredentials(serverUuid);
      final token = asString(credentials['token']);
      if (token.isNotEmpty) _send('auth', token);
    } on ApiException {
      // The retry loop handles a socket that actually dies.
    }
  }

  void _send(String event, Object? arg) {
    final channel = _channel;
    if (channel == null) return;
    try {
      channel.sink.add(
        jsonEncode({
          'event': event,
          'args': <Object?>[arg],
        }),
      );
    } catch (_) {
      // Sink already closed; onDone covers reconnecting.
    }
  }

  void sendCommand(String command) {
    // A line break would start a second command on the node, and player names
    // come from sources we don't control.
    final trimmed = command.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ').trim();
    if (trimmed.isEmpty) return;
    _append('> $trimmed', ConsoleKind.daemon);
    _send('send command', trimmed);
  }

  void clear() {
    _lines.clear();
    _scheduleNotify();
  }

  Future<void> reconnect() async {
    _attempt = 0;
    await connect();
  }

  void _append(String raw, [ConsoleKind kind = ConsoleKind.normal]) {
    final text = raw.replaceAll(_ansi, '').replaceAll('\r', '').trimRight();
    if (text.trim().isEmpty) return;
    _seq++;
    _lines.add(ConsoleLine(_seq, text, kind, at: DateTime.now()));
    if (_lines.length > 1200) {
      _lines.removeRange(0, _lines.length - 1200);
    }
  }

  void _fail(String message, [int? generation]) {
    if (_disposed) return;
    if (generation != null && generation != _generation) return;
    _mark('failed: $message');
    connected = false;
    error = message;
    _scheduleRetry();
    _scheduleNotify();
  }

  void _onClosed(int generation) {
    if (_disposed || generation != _generation) return;
    final code = _channel?.closeCode;
    final reason = _channel?.closeReason;
    if (code != null) {
      _mark(
        'closed $code${reason == null || reason.isEmpty ? '' : ' $reason'}',
      );
      diagnostic =
          'Socket closed with code $code${reason == null || reason.isEmpty ? '' : ' ($reason)'}.';
    } else {
      _mark('socket closed');
    }
    if (code == 4409) {
      connected = false;
      error = 'Server is suspended.';
      _scheduleNotify();
      return;
    }
    connected = false;
    error = 'Console disconnected. Reconnecting…';
    _scheduleRetry();
    _scheduleNotify();
  }

  String _shortError(Object failure) {
    final text = failure.toString();
    if (text.contains('WebSocketException')) {
      return 'Lost the connection to the node.';
    }
    if (text.contains('Connection refused')) {
      return 'The node refused the connection.';
    }
    if (text.contains('Failed host lookup')) {
      return "Couldn't resolve the node address.";
    }
    return 'Could not open the console socket.';
  }

  void _scheduleRetry() {
    if (_disposed || _retryTimer != null) return;
    _attempt++;
    if (_attempt > 6) {
      error = 'Console is offline. Tap reconnect.';
      _scheduleNotify();
      return;
    }
    final seconds = switch (_attempt) {
      1 => 1,
      2 => 2,
      3 => 4,
      4 => 8,
      5 => 12,
      _ => 20,
    };
    _retryTimer = Timer(Duration(seconds: seconds), () {
      _retryTimer = null;
      if (_disposed) return;
      connect();
    });
  }

  void _teardown() {
    _generation++;
    _authTimer?.cancel();
    _authTimer = null;
    _subscription?.cancel();
    _subscription = null;
    try {
      _channel?.sink.close();
    } catch (_) {
      // Already gone.
    }
    _channel = null;
  }

  void _scheduleNotify() {
    if (_disposed || _notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 60), () {
      _notifyTimer = null;
      if (_disposed) return;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _notifyTimer?.cancel();
    _authTimer?.cancel();
    _teardown();
    super.dispose();
  }
}
