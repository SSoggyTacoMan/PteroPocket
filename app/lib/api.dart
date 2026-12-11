import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiException implements Exception {
  ApiException(this.message, [this.status]);

  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Thin wrapper over the Pterodactyl **client** API.
///
/// Only `Authorization: Bearer <client key>` is used, so every request is
/// limited by the permissions the panel gives that key.
class PteroApi {
  PteroApi(this.account, {http.Client? client})
    : _client = client ?? http.Client();

  final Account account;
  final http.Client _client;

  void close() => _client.close();

  Uri _uri(String path, [Map<String, Object>? query]) {
    final uri = Uri.parse('${account.baseUrl}$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(
      queryParameters: <String, String>{
        ...uri.queryParameters,
        for (final entry in query.entries) entry.key: '${entry.value}',
      },
    );
  }

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${account.apiKey}',
    'Accept': 'application/json',
    'User-Agent': 'Pteropocket/1.0',
  };

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, Object>? query,
    Object? json,
    String? raw,
    bool expectJson = true,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final uri = _uri(path, query);
    final headers = <String, String>{..._headers};
    if (json != null) headers['Content-Type'] = 'application/json';
    if (raw != null) headers['Content-Type'] = 'text/plain';
    final body = raw ?? (json == null ? null : jsonEncode(json));

    http.Response response;
    try {
      final request = switch (method) {
        'GET' => _client.get(uri, headers: headers),
        'POST' => _client.post(uri, headers: headers, body: body),
        'PUT' => _client.put(uri, headers: headers, body: body),
        'DELETE' => _client.delete(uri, headers: headers, body: body),
        _ => throw ApiException('Unsupported request method $method'),
      };
      response = await request.timeout(timeout);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException('The panel took too long to answer.');
    } on HandshakeException {
      throw ApiException("TLS handshake failed for ${account.host}.");
    } on SocketException {
      throw ApiException(
        "Can't reach ${account.host}. Check the URL and your connection.",
      );
    } on http.ClientException catch (error) {
      throw ApiException("Can't reach ${account.host}: ${error.message}");
    } catch (error) {
      throw ApiException('Network error: $error');
    }

    if (response.statusCode == 401) {
      final finalUrl = response.request?.url;
      final configured = Uri.tryParse(account.baseUrl);
      if (finalUrl != null &&
          configured != null &&
          finalUrl.host.isNotEmpty &&
          finalUrl.host != configured.host) {
        throw ApiException(
          'This panel redirects to ${finalUrl.origin}. Use that address instead.',
          401,
        );
      }
      throw ApiException(
        'That API key was rejected. Create a new client key in the panel.',
        401,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(_errorMessage(response), response.statusCode);
    }
    if (!expectJson) return response.body;
    if (response.body.isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } on FormatException {
      return response.body;
    }
  }

  String _errorMessage(http.Response response) {
    try {
      final errors = asMap(jsonDecode(response.body))['errors'];
      if (errors is List && errors.isNotEmpty) {
        final detail = asString(asMap(errors.first)['detail']);
        if (detail.isNotEmpty) return detail;
      }
    } on FormatException {
      // Not a fractal error envelope; fall back to the status code.
    }
    return switch (response.statusCode) {
      403 => 'Your panel account is not allowed to do that.',
      404 => 'The panel could not find that resource.',
      422 => 'The panel rejected that request.',
      429 => 'Rate limited by the panel. Try again in a moment.',
      >= 500 => 'The panel hit a server error (HTTP ${response.statusCode}).',
      _ => 'Request failed (HTTP ${response.statusCode}).',
    };
  }

  Future<List<Map<String, dynamic>>> _getAllPages(
    String path, {
    Map<String, Object>? query,
    int maxPages = 20,
  }) async {
    final rows = <Map<String, dynamic>>[];
    var page = 1;
    while (page <= maxPages) {
      final decoded = asMap(
        await _send('GET', path, query: {...?query, 'page': page}),
      );
      final data = decoded['data'];
      if (data is! List) break;
      rows.addAll(data.map(asMap));
      final pagination = asMap(asMap(decoded['meta'])['pagination']);
      final lastPage = asInt(pagination['last_page'], 1);
      if (page >= lastPage || data.isEmpty) break;
      page++;
    }
    return rows;
  }

  /// Non-paginated Fractal list (files, allocations).
  Future<List<Map<String, dynamic>>> _getList(
    String path, {
    Map<String, Object>? query,
  }) async {
    final decoded = asMap(await _send('GET', path, query: query));
    return asList(decoded['data']).map(asMap).toList();
  }

  // ---------------------------------------------------------------- account

  Future<Map<String, dynamic>> clientAccount() async =>
      asMap(await _send('GET', '/api/client/account'));

  Future<String> panelVersion() async =>
      asString(asMap(await _send('GET', '/api/client/version'))['version']);

  // ---------------------------------------------------------------- servers

  /// Pterodactyl 1.x exposes every server route at `/servers/{uuid}/...`.
  /// Hydrodactyl (and forks with several daemons) move them under
  /// `/servers/{daemonType}/{uuid}/...` and advertise the type in the base
  /// response's `meta.daemonType`. Resolve once per server and cache it.
  final Map<String, String> _serverBases = <String, String>{};
  final Map<String, Set<String>> _permissions = <String, Set<String>>{};
  final Set<String> _owners = <String>{};

  void _rememberMeta(String uuid, Map<String, dynamic> decoded) {
    final meta = asMap(decoded['meta']);
    final permissions = asList(
      meta['user_permissions'],
    ).map(asString).where((permission) => permission.isNotEmpty).toSet();
    if (permissions.isNotEmpty) _permissions[uuid] = permissions;
    if (asBool(meta['is_server_owner'])) _owners.add(uuid);
  }

  bool isOwner(String uuid) => _owners.contains(uuid);

  /// Permissions are unknown on some forks; only return false when the panel
  /// actually told us the key lacks the permission.
  bool can(String uuid, String permission) {
    if (isOwner(uuid)) return true;
    final permissions = _permissions[uuid];
    if (permissions == null || permissions.isEmpty) return true;
    return permissions.contains('*') || permissions.contains(permission);
  }

  Future<({String base, Map<String, dynamic>? detail})> _resolveServer(
    String uuid,
  ) async {
    final cached = _serverBases[uuid];
    if (cached != null) return (base: cached, detail: null);

    final plain = '/api/client/servers/$uuid';
    try {
      final decoded = asMap(await _send('GET', plain));
      _rememberMeta(uuid, decoded);
      final daemon = asString(asMap(decoded['meta'])['daemonType']).trim();
      if (daemon.isEmpty) {
        _serverBases[uuid] = plain;
        return (base: plain, detail: decoded);
      }

      final daemonBase = '/api/client/servers/$daemon/$uuid';
      _serverBases[uuid] = daemonBase;
      try {
        final full = asMap(await _send('GET', daemonBase));
        _rememberMeta(uuid, full);
        return (base: daemonBase, detail: full);
      } on ApiException {
        // The metadata call already succeeded, so the server is real; fall
        // back to the base payload rather than failing the screen.
        return (base: daemonBase, detail: decoded);
      }
    } on ApiException catch (failure) {
      if (failure.status != 404) rethrow;

      // Some forks only mount the daemon-prefixed routes. Wings is the
      // default daemon for every Pterodactyl-compatible panel.
      final wings = '/api/client/servers/wings/$uuid';
      try {
        final decoded = asMap(await _send('GET', wings));
        _rememberMeta(uuid, decoded);
        _serverBases[uuid] = wings;
        return (base: wings, detail: decoded);
      } on ApiException {
        rethrow;
      }
    }
  }

  Future<String> _serverPath(String uuid, [String suffix = '']) async =>
      '${(await _resolveServer(uuid)).base}$suffix';

  Future<List<ServerSummary>> servers() async {
    // The client index is the server list; `/api/client/servers` is not a
    // route on Pterodactyl or Hydrodactyl.
    final rows = await _getAllPages('/api/client');
    return rows.map(ServerSummary.fromJson).toList();
  }

  Future<ServerDetails> serverDetails(String uuid) async {
    final resolved = await _resolveServer(uuid);
    final decoded = resolved.detail ?? asMap(await _send('GET', resolved.base));
    return ServerDetails.fromJson(decoded);
  }

  Future<ResourceStats> resources(String uuid) async {
    final decoded = asMap(
      await _send('GET', await _serverPath(uuid, '/resources')),
    );
    return ResourceStats.fromResources(asMap(decoded['attributes']));
  }

  Future<void> power(String uuid, String signal) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/power'),
      json: {'signal': signal},
    );
  }

  Future<Map<String, dynamic>> websocketCredentials(String uuid) async {
    final decoded = asMap(
      await _send('GET', await _serverPath(uuid, '/websocket')),
    );
    return asMap(decoded['data']);
  }

  Future<void> renameServer(
    String uuid, {
    required String name,
    String? description,
  }) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/settings/rename'),
      json: {'name': name, 'description': ?description},
    );
  }

  // ------------------------------------------------------------------ files

  Future<List<FileEntry>> listFiles(String uuid, String directory) async {
    final rows = await _getList(
      await _serverPath(uuid, '/files/list'),
      query: {'directory': directory},
    );
    final entries = rows.map(FileEntry.fromJson).toList();
    entries.sort((a, b) {
      if (a.isFile != b.isFile) return a.isFile ? 1 : -1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  Future<String> fileContents(String uuid, String path) async {
    final body = await _send(
      'GET',
      await _serverPath(uuid, '/files/contents'),
      query: {'file': path},
      expectJson: false,
    );
    return body is String ? body : '';
  }

  Future<void> writeFile(String uuid, String path, String contents) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/files/write'),
      query: {'file': path},
      raw: contents,
      expectJson: false,
    );
  }

  Future<void> deleteFiles(
    String uuid,
    String directory,
    List<String> files,
  ) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/files/delete'),
      json: {'root': directory, 'files': files},
    );
  }

  Future<void> renameFile(
    String uuid,
    String directory,
    String from,
    String to,
  ) async {
    await _send(
      'PUT',
      await _serverPath(uuid, '/files/rename'),
      json: {
        'root': directory,
        'files': [
          {'from': from, 'to': to},
        ],
      },
    );
  }

  Future<void> createFolder(String uuid, String directory, String name) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/files/create-folder'),
      json: {'root': directory, 'name': name},
    );
  }

  Future<void> compressFiles(
    String uuid,
    String directory,
    List<String> files,
  ) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/files/compress'),
      json: {'root': directory, 'files': files},
      timeout: const Duration(seconds: 90),
    );
  }

  Future<void> decompressFile(
    String uuid,
    String directory,
    String file,
  ) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/files/decompress'),
      json: {'root': directory, 'file': file},
      timeout: const Duration(minutes: 5),
    );
  }

  /// Signed, short-lived URL served by the node. No API key is sent to it.
  Future<String> fileUploadUrl(String uuid, String directory) async {
    final decoded = asMap(
      await _send(
        'GET',
        await _serverPath(uuid, '/files/upload'),
        query: {'directory': directory},
      ),
    );
    return asString(asMap(decoded['attributes'])['url']);
  }

  /// Uploads a file to the node using the panel's signed upload URL. The
  /// panel API key is deliberately not sent to the node.
  Future<void> uploadFile(
    String uuid,
    String directory,
    String filename,
    List<int> bytes,
  ) async {
    final signed = await fileUploadUrl(uuid, directory);
    final base = Uri.tryParse(signed);
    if (base == null || base.host.isEmpty) {
      throw ApiException('The panel did not return a valid upload URL.');
    }
    final uri = base.replace(
      queryParameters: {...base.queryParameters, 'directory': directory},
    );
    final request = http.MultipartRequest('POST', uri)
      ..files.add(
        http.MultipartFile.fromBytes('files', bytes, filename: filename),
      );
    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(minutes: 5));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          'Upload failed (HTTP ${response.statusCode}).',
          response.statusCode,
        );
      }
    } on TimeoutException {
      throw ApiException('The upload timed out.');
    } on http.ClientException catch (failure) {
      throw ApiException('Upload failed: ${failure.message}');
    }
  }

  /// Signed URL for a single file download.
  Future<String> fileDownloadUrl(String uuid, String file) async {
    final decoded = asMap(
      await _send(
        'GET',
        await _serverPath(uuid, '/files/download'),
        query: {'file': file},
      ),
    );
    return asString(asMap(decoded['attributes'])['url']);
  }

  // ---------------------------------------------------------------- backups

  Future<List<BackupEntry>> backups(String uuid) async {
    final rows = await _getAllPages(await _serverPath(uuid, '/backups'));
    return rows.map(BackupEntry.fromJson).toList();
  }

  Future<void> createBackup(
    String uuid, {
    String? name,
    bool locked = false,
  }) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/backups'),
      json: {
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        'is_locked': locked,
      },
      timeout: const Duration(minutes: 2),
    );
  }

  Future<void> deleteBackup(String uuid, String backup) async {
    await _send('DELETE', await _serverPath(uuid, '/backups/$backup'));
  }

  Future<String> backupDownloadUrl(String uuid, String backup) async {
    final decoded = asMap(
      await _send('GET', await _serverPath(uuid, '/backups/$backup/download')),
    );
    return asString(asMap(decoded['attributes'])['url']);
  }

  Future<void> restoreBackup(String uuid, String backup) async {
    await _send('POST', await _serverPath(uuid, '/backups/$backup/restore'));
  }

  Future<void> toggleBackupLock(String uuid, String backup) async {
    await _send('POST', await _serverPath(uuid, '/backups/$backup/lock'));
  }

  // ---------------------------------------------------------------- startup

  Future<StartupConfig> startup(String uuid) async {
    final decoded = asMap(
      await _send('GET', await _serverPath(uuid, '/startup')),
    );
    return StartupConfig.fromJson(decoded);
  }

  Future<void> updateStartupVariable(
    String uuid,
    String key,
    String value,
  ) async {
    await _send(
      'PUT',
      await _serverPath(uuid, '/startup/variable'),
      json: {'key': key, 'value': value},
    );
  }

  // -------------------------------------------------------------- schedules

  Future<List<ScheduleEntry>> schedules(String uuid) async {
    final rows = await _getAllPages(await _serverPath(uuid, '/schedules'));
    return rows.map(ScheduleEntry.fromJson).toList();
  }

  Future<void> runSchedule(String uuid, int scheduleId) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/schedules/$scheduleId/execute'),
    );
  }

  // --------------------------------------------------------------- network

  Future<List<AllocationEntry>> allocations(String uuid) async {
    final rows = await _getList(
      await _serverPath(uuid, '/network/allocations'),
    );
    return rows.map(AllocationEntry.fromJson).toList();
  }

  Future<void> setPrimaryAllocation(String uuid, int allocationId) async {
    await _send(
      'POST',
      await _serverPath(uuid, '/network/allocations/$allocationId/primary'),
    );
  }

  // -------------------------------------------------------------- databases

  Future<List<DatabaseEntry>> databases(String uuid) async {
    final rows = await _getList(await _serverPath(uuid, '/databases'));
    return rows.map(DatabaseEntry.fromJson).toList();
  }

  Future<DatabaseEntry> createDatabase(
    String uuid, {
    required String name,
    String remote = '%',
  }) async {
    final decoded = asMap(
      await _send(
        'POST',
        await _serverPath(uuid, '/databases'),
        json: {'database': name, 'remote': remote},
      ),
    );
    return DatabaseEntry.fromJson(decoded);
  }

  Future<String?> rotateDatabasePassword(String uuid, String databaseId) async {
    final decoded = asMap(
      await _send(
        'POST',
        await _serverPath(uuid, '/databases/$databaseId/rotate-password'),
      ),
    );
    final relationships = asMap(decoded['relationships']);
    final password = asString(
      asMap(
        asMap(asMap(relationships['password'])['data'])['attributes'],
      )['password'],
      asString(asMap(decoded['attributes'])['password']),
    );
    return password.isEmpty ? null : password;
  }

  Future<void> deleteDatabase(String uuid, String databaseId) async {
    await _send('DELETE', await _serverPath(uuid, '/databases/$databaseId'));
  }

  // -------------------------------------------------------------- activity

  Future<List<ActivityEntry>> activity(String uuid, {int maxPages = 3}) async {
    final rows = await _getAllPages(
      await _serverPath(uuid, '/activity'),
      maxPages: maxPages,
    );
    return rows.map(ActivityEntry.fromJson).toList();
  }
}
