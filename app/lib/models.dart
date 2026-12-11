// Defensive JSON coercion helpers. Panels differ between Pterodactyl 1.x,
// Hydrodactyl and assorted forks, so nothing here assumes a field is present.

Map<String, dynamic> asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    final out = <String, dynamic>{};
    value.forEach((key, val) => out[key.toString()] = val);
    return out;
  }
  return const <String, dynamic>{};
}

List<dynamic> asList(dynamic value) => value is List ? value : const [];

String asString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  if (value is String) return value;
  return value.toString();
}

int asInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is double) return value.round();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

double asDouble(dynamic value, [double fallback = 0]) {
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

bool asBool(dynamic value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value == 'true' || value == '1';
  return fallback;
}

DateTime? asDate(dynamic value) {
  final raw = asString(value);
  if (raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

/// Unwraps a fractal `{object, attributes}` envelope when one is present.
Map<String, dynamic> unwrapAttributes(dynamic value) {
  final map = asMap(value);
  final attributes = map['attributes'];
  if (attributes is Map) return asMap(attributes);
  return map;
}

class Account {
  const Account({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.apiKey,
  });

  final String id;
  final String label;

  /// Normalised, no trailing slash, always with a scheme.
  final String baseUrl;
  final String apiKey;

  String get host {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || uri.host.isEmpty) return baseUrl;
    return uri.host;
  }

  String get maskedKey {
    if (apiKey.length <= 8) return '••••';
    return '••••${apiKey.substring(apiKey.length - 4)}';
  }

  Account copyWith({String? label, String? baseUrl, String? apiKey}) => Account(
    id: id,
    label: label ?? this.label,
    baseUrl: baseUrl ?? this.baseUrl,
    apiKey: apiKey ?? this.apiKey,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'baseUrl': baseUrl,
    'apiKey': apiKey,
  };

  factory Account.fromJson(Map<String, dynamic> json) => Account(
    id: asString(json['id']),
    label: asString(json['label']),
    baseUrl: asString(json['baseUrl']),
    apiKey: asString(json['apiKey']),
  );
}

class ServerSummary {
  const ServerSummary({
    required this.uuid,
    required this.identifier,
    required this.name,
    this.description = '',
    this.status = 'offline',
    this.suspended = false,
    this.installing = false,
    this.transferring = false,
    this.memoryLimitMb = 0,
    this.diskLimitMb = 0,
    this.cpuLimitPct = 0,
    this.nodeName = '',
    this.primaryAddress,
  });

  final String uuid;
  final String identifier;
  final String name;
  final String description;
  final String status;
  final bool suspended;
  final bool installing;
  final bool transferring;
  final int memoryLimitMb;
  final int diskLimitMb;
  final int cpuLimitPct;
  final String nodeName;
  final String? primaryAddress;

  String get displayStatus {
    if (suspended) return 'suspended';
    if (installing) return 'installing';
    if (transferring) return 'transferring';
    return status.isEmpty ? 'offline' : status;
  }

  Map<String, dynamic> toJson() => {
    'uuid': uuid,
    'identifier': identifier,
    'name': name,
    'description': description,
    'status': status,
    'suspended': suspended,
    'installing': installing,
    'transferring': transferring,
    'memoryLimitMb': memoryLimitMb,
    'diskLimitMb': diskLimitMb,
    'cpuLimitPct': cpuLimitPct,
    'nodeName': nodeName,
    'primaryAddress': primaryAddress,
  };

  factory ServerSummary.fromJson(Map<String, dynamic> json) {
    final data = unwrapAttributes(json);
    final limits = asMap(data['limits']);
    final node = asMap(data['node']);
    return ServerSummary(
      uuid: asString(data['uuid']),
      identifier: asString(data['identifier'], asString(data['uuid'])),
      name: asString(data['name'], 'Server'),
      description: asString(data['description']),
      status: asString(data['status'], 'offline'),
      suspended: asBool(data['is_suspended']),
      installing: asBool(data['is_installing']),
      transferring: asBool(data['is_transferring']),
      memoryLimitMb: asInt(limits['memory']),
      diskLimitMb: asInt(limits['disk']),
      cpuLimitPct: asInt(limits['cpu']),
      nodeName: asString(node['name']),
      primaryAddress: _addressFrom(data),
    );
  }

  static String? _addressFrom(Map<String, dynamic> data) {
    final single = asMap(data['allocation']);
    final direct = _address(single);
    if (direct != null) return direct;

    final allocations = asList(
      asMap(asMap(data['relationships'])['allocations'])['data'],
    );
    String? fallback;
    for (final item in allocations) {
      final allocation = unwrapAttributes(item);
      final address = _address(allocation);
      if (address == null) continue;
      if (asBool(allocation['is_default'])) return address;
      fallback ??= address;
    }
    return fallback;
  }

  static String? _address(Map<String, dynamic> allocation) {
    if (allocation.isEmpty) return null;
    final host = asString(allocation['alias'], asString(allocation['ip']));
    if (host.isEmpty) return null;
    final port = asInt(allocation['port']);
    return port > 0 ? '$host:$port' : host;
  }
}

class ResourceStats {
  const ResourceStats({
    this.state = 'offline',
    this.suspended = false,
    this.memoryBytes = 0,
    this.memoryLimitBytes = 0,
    this.diskBytes = 0,
    this.rxBytes = 0,
    this.txBytes = 0,
    this.uptimeMs = 0,
    this.cpuPercent = 0,
  });

  final String state;
  final bool suspended;
  final int memoryBytes;
  final int memoryLimitBytes;
  final int diskBytes;
  final int rxBytes;
  final int txBytes;
  final int uptimeMs;
  final double cpuPercent;

  bool get isRunning => state == 'running';
  bool get isActive =>
      state == 'running' || state == 'starting' || state == 'stopping';

  factory ResourceStats.fromResources(Map<String, dynamic> attributes) {
    final resources = asMap(attributes['resources']);
    return ResourceStats(
      state: asString(attributes['current_state'], 'offline'),
      suspended: asBool(attributes['is_suspended']),
      memoryBytes: asInt(resources['memory_bytes']),
      memoryLimitBytes: asInt(resources['memory_limit_bytes']),
      diskBytes: asInt(resources['disk_bytes']),
      rxBytes: asInt(resources['network_rx_bytes']),
      txBytes: asInt(resources['network_tx_bytes']),
      uptimeMs: asInt(resources['uptime']),
      cpuPercent: asDouble(resources['cpu_absolute']),
    );
  }

  /// Stats pushed over the websocket by Wings. Field names differ slightly
  /// between versions, so several spellings are accepted.
  factory ResourceStats.fromSocket(Map<String, dynamic> json) {
    final network = asMap(json['network']);
    return ResourceStats(
      state: asString(json['state'], 'running'),
      memoryBytes: asInt(json['memory_bytes']),
      memoryLimitBytes: asInt(json['memory_limit_bytes']),
      diskBytes: asInt(json['disk_bytes']),
      rxBytes: asInt(network['rx_bytes'], asInt(json['network_rx_bytes'])),
      txBytes: asInt(network['tx_bytes'], asInt(json['network_tx_bytes'])),
      uptimeMs: asInt(json['uptime']),
      cpuPercent: asDouble(json['cpu_absolute']),
    );
  }
}

extension ResourceStatsCache on ResourceStats {
  Map<String, dynamic> toJson() => {
    'state': state,
    'suspended': suspended,
    'memoryBytes': memoryBytes,
    'memoryLimitBytes': memoryLimitBytes,
    'diskBytes': diskBytes,
    'rxBytes': rxBytes,
    'txBytes': txBytes,
    'uptimeMs': uptimeMs,
    'cpuPercent': cpuPercent,
  };

  static ResourceStats fromCache(Map<String, dynamic> json) => ResourceStats(
    state: asString(json['state'], 'offline'),
    suspended: asBool(json['suspended']),
    memoryBytes: asInt(json['memoryBytes']),
    memoryLimitBytes: asInt(json['memoryLimitBytes']),
    diskBytes: asInt(json['diskBytes']),
    rxBytes: asInt(json['rxBytes']),
    txBytes: asInt(json['txBytes']),
    uptimeMs: asInt(json['uptimeMs']),
    cpuPercent: asDouble(json['cpuPercent']),
  );
}

class ServerDetails {
  const ServerDetails({
    this.memoryLimitMb = 0,
    this.diskLimitMb = 0,
    this.cpuLimitPct = 0,
    this.swapMb = 0,
    this.sftpHost = '',
    this.sftpPort = 0,
    this.sftpUser = '',
    this.nodeName = '',
    this.allocations = const <String>[],
    this.primaryAddress,
  });

  final int memoryLimitMb;
  final int diskLimitMb;
  final int cpuLimitPct;
  final int swapMb;
  final String sftpHost;
  final int sftpPort;
  final String sftpUser;
  final String nodeName;
  final List<String> allocations;
  final String? primaryAddress;

  String get sftpAddress => sftpHost.isEmpty
      ? '—'
      : (sftpPort > 0 ? '$sftpHost:$sftpPort' : sftpHost);

  factory ServerDetails.fromJson(Map<String, dynamic> json) {
    final data = unwrapAttributes(json);
    final limits = asMap(data['limits']);
    final sftp = asMap(data['sftp_details']);
    final node = asMap(data['node']);

    final allocations = <String>[];
    String? primary;
    for (final item in asList(
      asMap(asMap(data['relationships'])['allocations'])['data'],
    )) {
      final allocation = unwrapAttributes(item);
      final host = asString(allocation['alias'], asString(allocation['ip']));
      if (host.isEmpty) continue;
      final port = asInt(allocation['port']);
      final address = port > 0 ? '$host:$port' : host;
      allocations.add(address);
      if (asBool(allocation['is_default']) || primary == null) {
        primary = address;
      }
    }

    return ServerDetails(
      memoryLimitMb: asInt(limits['memory']),
      diskLimitMb: asInt(limits['disk']),
      cpuLimitPct: asInt(limits['cpu']),
      swapMb: asInt(limits['swap']),
      sftpHost: asString(sftp['ip']),
      sftpPort: asInt(sftp['port']),
      sftpUser: asString(sftp['username']),
      nodeName: asString(node['name']),
      allocations: allocations,
      primaryAddress: primary,
    );
  }
}

class FileEntry {
  const FileEntry({
    required this.name,
    required this.isFile,
    this.isSymlink = false,
    this.size = 0,
    this.mode = '',
    this.mimetype = '',
    this.modifiedAt,
  });

  final String name;
  final bool isFile;
  final bool isSymlink;
  final int size;
  final String mode;
  final String mimetype;
  final DateTime? modifiedAt;

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  bool get isArchive =>
      const [
        'zip',
        'tar',
        'gz',
        'tgz',
        'bz2',
        'xz',
        'rar',
        '7z',
      ].contains(extension) ||
      name.toLowerCase().endsWith('.tar.gz');

  static const _textExtensions = {
    'txt',
    'log',
    'json',
    'yml',
    'yaml',
    'toml',
    'ini',
    'conf',
    'cfg',
    'properties',
    'sh',
    'bat',
    'ps1',
    'js',
    'mjs',
    'cjs',
    'ts',
    'jsx',
    'tsx',
    'java',
    'kt',
    'kts',
    'py',
    'rb',
    'php',
    'go',
    'rs',
    'c',
    'h',
    'cpp',
    'hpp',
    'cs',
    'lua',
    'sql',
    'css',
    'scss',
    'html',
    'htm',
    'xml',
    'md',
    'env',
    'gitignore',
    'dockerfile',
    'mcmeta',
  };

  bool get isEditable {
    if (!isFile) return false;
    if (size > 2 * 1024 * 1024) return false;
    if (_textExtensions.contains(extension)) return true;
    return mimetype.startsWith('text/') ||
        mimetype.contains('json') ||
        mimetype.contains('xml') ||
        mimetype.contains('javascript');
  }

  factory FileEntry.fromJson(Map<String, dynamic> json) {
    final data = unwrapAttributes(json);
    return FileEntry(
      name: asString(data['name']),
      isFile: asBool(data['is_file']),
      isSymlink: asBool(data['is_symlink']),
      size: asInt(data['size']),
      mode: asString(data['mode']),
      mimetype: asString(data['mimetype']),
      modifiedAt: asDate(data['modified_at']),
    );
  }
}

class BackupEntry {
  const BackupEntry({
    required this.uuid,
    required this.name,
    this.bytes = 0,
    this.successful = false,
    this.locked = false,
    this.completedAt,
    this.createdAt,
  });

  final String uuid;
  final String name;
  final int bytes;
  final bool successful;
  final bool locked;
  final DateTime? completedAt;
  final DateTime? createdAt;

  bool get isPending => completedAt == null;

  factory BackupEntry.fromJson(Map<String, dynamic> json) {
    final data = unwrapAttributes(json);
    return BackupEntry(
      uuid: asString(data['uuid']),
      name: asString(data['name'], 'Backup'),
      bytes: asInt(data['bytes']),
      successful: asBool(data['is_successful']),
      locked: asBool(data['is_locked']),
      completedAt: asDate(data['completed_at']),
      createdAt: asDate(data['created_at']),
    );
  }
}

class ScheduleEntry {
  const ScheduleEntry({
    required this.id,
    required this.name,
    this.minute = '',
    this.hour = '',
    this.dayOfMonth = '',
    this.month = '',
    this.dayOfWeek = '',
    this.isActive = true,
    this.onlyWhenOnline = false,
    this.isProcessing = false,
    this.nextRunAt,
    this.lastRunAt,
    this.tasks = const <ScheduleTask>[],
  });

  final int id;
  final String name;
  final String minute;
  final String hour;
  final String dayOfMonth;
  final String month;
  final String dayOfWeek;
  final bool isActive;
  final bool onlyWhenOnline;
  final bool isProcessing;
  final DateTime? nextRunAt;
  final DateTime? lastRunAt;
  final List<ScheduleTask> tasks;

  String get cron {
    final parts = [
      minute,
      hour,
      dayOfMonth,
      month,
      dayOfWeek,
    ].map((part) => part.isEmpty ? '*' : part).join(' ');
    return parts;
  }

  factory ScheduleEntry.fromJson(Map<String, dynamic> json) {
    final raw = asMap(json);
    final data = unwrapAttributes(raw);
    final relationships = asMap(raw['relationships']).isEmpty
        ? asMap(data['relationships'])
        : asMap(raw['relationships']);
    final taskRows = asList(asMap(relationships['tasks'])['data']);
    final cron = asMap(data['cron']);
    return ScheduleEntry(
      id: asInt(data['id']),
      name: asString(data['name'], 'Schedule'),
      minute: asString(data['minute'], asString(cron['minute'])),
      hour: asString(data['hour'], asString(cron['hour'])),
      dayOfMonth: asString(
        data['day_of_month'],
        asString(cron['day_of_month']),
      ),
      month: asString(data['month'], asString(cron['month'])),
      dayOfWeek: asString(data['day_of_week'], asString(cron['day_of_week'])),
      isActive: asBool(data['is_active'], true),
      onlyWhenOnline: asBool(data['only_when_online']),
      isProcessing: asBool(data['is_processing']),
      nextRunAt: asDate(data['next_run_at']),
      lastRunAt: asDate(data['last_run_at']),
      tasks: taskRows.map((row) => ScheduleTask.fromJson(asMap(row))).toList(),
    );
  }
}

class ScheduleTask {
  const ScheduleTask({
    required this.action,
    this.payload = '',
    this.timeOffset = 0,
    this.sequence = 0,
    this.continueOnFailure = false,
  });

  final String action;
  final String payload;
  final int timeOffset;
  final int sequence;
  final bool continueOnFailure;

  factory ScheduleTask.fromJson(Map<String, dynamic> json) {
    final data = unwrapAttributes(json);
    return ScheduleTask(
      action: asString(data['action'], 'task'),
      payload: asString(data['payload']),
      timeOffset: asInt(data['time_offset']),
      sequence: asInt(data['sequence']),
      continueOnFailure: asBool(data['continue_on_failure']),
    );
  }
}

class DatabaseEntry {
  const DatabaseEntry({
    required this.id,
    required this.name,
    this.host = '',
    this.port = 0,
    this.username = '',
    this.connectionsFrom = '',
    this.maxConnections = 0,
    this.password,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String username;
  final String connectionsFrom;
  final int maxConnections;
  final String? password;

  String get address {
    if (host.isEmpty) return '—';
    return port > 0 ? '$host:$port' : host;
  }

  factory DatabaseEntry.fromJson(Map<String, dynamic> json) {
    final raw = asMap(json);
    final data = unwrapAttributes(raw);
    final host = asMap(data['host']);
    final relationships = asMap(raw['relationships']).isEmpty
        ? asMap(data['relationships'])
        : asMap(raw['relationships']);
    final password = asString(
      asMap(
        asMap(asMap(relationships['password'])['data'])['attributes'],
      )['password'],
      asString(data['password']),
    );

    return DatabaseEntry(
      id: asString(data['id']),
      name: asString(data['name'], 'Database'),
      host: asString(host['address'], asString(host['ip'])),
      port: asInt(host['port']),
      username: asString(data['username']),
      connectionsFrom: asString(
        data['connections_from'],
        asString(data['remote']),
      ),
      maxConnections: asInt(data['max_connections']),
      password: password.isEmpty ? null : password,
    );
  }
}

class AllocationEntry {
  const AllocationEntry({
    required this.id,
    this.ip = '',
    this.alias = '',
    this.port = 0,
    this.notes = '',
    this.isDefault = false,
  });

  final int id;
  final String ip;
  final String alias;
  final int port;
  final String notes;
  final bool isDefault;

  String get address {
    final host = alias.isNotEmpty ? alias : ip;
    if (host.isEmpty) return '—';
    return port > 0 ? '$host:$port' : host;
  }

  factory AllocationEntry.fromJson(Map<String, dynamic> json) {
    final data = unwrapAttributes(json);
    return AllocationEntry(
      id: asInt(data['id']),
      ip: asString(data['ip']),
      alias: asString(data['alias']),
      port: asInt(data['port']),
      notes: asString(data['notes']),
      isDefault: asBool(data['is_default']),
    );
  }
}

class ActivityEntry {
  const ActivityEntry({
    required this.event,
    this.description = '',
    this.ip = '',
    this.actor = '',
    this.at,
  });

  final String event;
  final String description;
  final String ip;
  final String actor;
  final DateTime? at;

  factory ActivityEntry.fromJson(Map<String, dynamic> json) {
    final data = unwrapAttributes(json);
    final actor = asMap(asMap(data['relationships'])['actor']);
    final actorData = unwrapAttributes(actor);
    final properties = asMap(data['properties']);
    final description = asString(data['description']).isNotEmpty
        ? asString(data['description'])
        : asString(properties['description']);
    return ActivityEntry(
      event: asString(data['event'], 'activity'),
      description: description,
      ip: asString(data['ip_address']),
      actor: asString(actorData['username'], asString(actorData['email'])),
      at: asDate(data['timestamp']),
    );
  }
}

class StartupConfig {
  const StartupConfig({
    this.variables = const <StartupVariable>[],
    this.startupCommand = '',
    this.dockerImages = const <String, String>{},
  });

  final List<StartupVariable> variables;
  final String startupCommand;
  final Map<String, String> dockerImages;

  factory StartupConfig.fromJson(Map<String, dynamic> json) {
    final meta = asMap(json['meta']);
    final images = asMap(meta['docker_images']);
    return StartupConfig(
      variables: asList(
        json['data'],
      ).map((row) => StartupVariable.fromJson(asMap(row))).toList(),
      startupCommand: asString(
        meta['startup_command'],
        asString(meta['raw_startup_command']),
      ),
      dockerImages: {
        for (final entry in images.entries) entry.key: asString(entry.value),
      },
    );
  }
}

class StartupVariable {
  const StartupVariable({
    required this.name,
    required this.envVariable,
    this.description = '',
    this.defaultValue = '',
    this.serverValue = '',
    this.isEditable = true,
  });

  final String name;
  final String envVariable;
  final String description;
  final String defaultValue;
  final String serverValue;
  final bool isEditable;

  factory StartupVariable.fromJson(Map<String, dynamic> json) {
    final data = unwrapAttributes(json);
    return StartupVariable(
      name: asString(data['name'], asString(data['env_variable'])),
      envVariable: asString(data['env_variable']),
      description: asString(data['description']),
      defaultValue: asString(data['default_value']),
      serverValue: asString(data['server_value']),
      isEditable: asBool(data['is_editable'], true),
    );
  }
}
