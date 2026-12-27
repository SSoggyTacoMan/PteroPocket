import 'dart:convert';

import 'package:http/http.dart' as http;

/// Optional Minecraft status lookup used when the Wings console is down.
/// It only talks to api.mcsrvstat.us and never sends the panel API key.
class MinecraftStatus {
  const MinecraftStatus._();

  static Future<List<MinecraftPlayer>> onlinePlayers(String? address) async {
    if (address == null) return const <MinecraftPlayer>[];
    final parsed = Uri.tryParse('http://$address');
    if (parsed == null || parsed.host.isEmpty) return const <MinecraftPlayer>[];
    final host = parsed.host;
    if (host == '0.0.0.0' || host == '127.0.0.1' || host == '::') {
      return const <MinecraftPlayer>[];
    }
    final port = parsed.hasPort ? parsed.port : 25565;

    try {
      final response = await http
          .get(Uri.parse('https://api.mcsrvstat.us/3/$host:$port'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const <MinecraftPlayer>[];
      final data = jsonDecode(response.body);
      if (data is! Map || data['online'] != true) {
        return const <MinecraftPlayer>[];
      }
      final players = data['players'];
      final list = players is Map ? players['list'] : null;
      if (list is! List) return const <MinecraftPlayer>[];
      return [
        for (final item in list)
          if (item is Map && '${item['name'] ?? ''}'.isNotEmpty)
            MinecraftPlayer(
              name: '${item['name']}',
              uuid: '${item['uuid'] ?? ''}',
            ),
      ];
    } catch (_) {
      return const <MinecraftPlayer>[];
    }
  }
}

class MinecraftPlayer {
  const MinecraftPlayer({required this.name, this.uuid = ''});

  final String name;
  final String uuid;

  /// Names reach us from sources we don't control. Anything else, such as the
  /// selector `@a`, would change what a command does. The optional `.` or `*`
  /// is the Bedrock (Floodgate) prefix.
  static bool isSafeName(String name) =>
      RegExp(r'^[.*]?[A-Za-z0-9_]{1,16}$').hasMatch(name);
}
