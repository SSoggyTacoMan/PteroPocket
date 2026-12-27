import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pteropocket/api.dart';
import 'package:pteropocket/app_state.dart';
import 'package:pteropocket/console_socket.dart';
import 'package:pteropocket/minecraft_status.dart';
import 'package:pteropocket/models.dart';
import 'package:pteropocket/screens/files_tab.dart';
import 'package:pteropocket/screens/server_screen.dart';
import 'package:pteropocket/screens/servers_screen.dart';
import 'package:pteropocket/theme.dart';

const _account = Account(
  id: 'test',
  label: 'Test panel',
  baseUrl: 'https://panel.example.com',
  apiKey: 'ptlc_test',
);

const _servers = [
  ServerSummary(uuid: 'a', identifier: 'a', name: 'Alpha', status: 'running'),
  ServerSummary(uuid: 'b', identifier: 'b', name: 'Beta'),
];

PteroApi _emptyPanel() => PteroApi(
  _account,
  client: MockClient((_) async => http.Response('{}', 200)),
);

class _SlowApi extends PteroApi {
  _SlowApi() : super(_account);

  final Completer<List<ServerSummary>> list = Completer<List<ServerSummary>>();

  @override
  Future<List<ServerSummary>> servers() => list.future;

  @override
  void close() {}
}

class _StepApi extends PteroApi {
  _StepApi() : super(_account);

  final stats = <String, Completer<ResourceStats>>{};
  final listings = <String, Completer<List<FileEntry>>>{};

  @override
  Future<ResourceStats> resources(String uuid) =>
      (stats[uuid] = Completer<ResourceStats>()).future;

  @override
  Future<List<FileEntry>> listFiles(String uuid, String directory) =>
      (listings[directory] = Completer<List<FileEntry>>()).future;

  @override
  void close() {}
}

void main() {
  test(
    'stats stay with their server when the list changes mid-flight',
    () async {
      final api = _StepApi();
      final state = AppState()
        ..api = api
        ..servers = _servers;
      final refresh = state.refreshStats();

      state.servers = _servers.reversed.toList();
      api.stats['a']!.complete(const ResourceStats(state: 'running'));
      api.stats['b']!.complete(const ResourceStats(state: 'starting'));
      await refresh;

      expect(state.stats['a']!.state, 'running');
      expect(state.stats['b']!.state, 'starting');
      state.dispose();
    },
  );

  testWidgets('a slow file listing cannot replace a later one', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = _StepApi();
    final state = AppState()..api = api;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: FilesTab(app: state, server: _servers.first),
        ),
      ),
    );
    await tester.pump();
    api.listings['/']!.complete(const [
      FileEntry(name: 'plugins', isFile: false),
    ]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('plugins'));
    await tester.pump();
    await tester.tap(find.text('root'));
    await tester.pump();
    api.listings['/']!.complete(const [
      FileEntry(name: 'server.properties', isFile: true),
    ]);
    await tester.pump();
    api.listings['/plugins']!.complete(const [
      FileEntry(name: 'stale.jar', isFile: true),
    ]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('stale.jar'), findsNothing);
    expect(find.text('server.properties'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test('a panel answer clears the cached-data warning', () async {
    final state = AppState()
      ..api = _emptyPanel()
      ..usingCache = true;

    await state.refreshServers();

    expect(state.usingCache, isFalse);
    state.dispose();
  });

  test('a late answer from a replaced account is ignored', () async {
    final state = AppState();
    final old = _SlowApi();
    state.api = old;
    final refresh = state.refreshServers();

    state.api = _emptyPanel();
    old.list.complete(_servers);
    await refresh;

    expect(state.servers, isEmpty);
    state.dispose();
  });

  test('a web page that is not a panel is not saved as one', () async {
    final state = AppState();

    await http.runWithClient(
      () => expectLater(
        state.addAccount(label: '', url: 'example.com', key: 'ptlc_x'),
        throwsA(isA<ApiException>()),
      ),
      () => MockClient((_) async => http.Response('<html></html>', 200)),
    );

    expect(state.accounts, isEmpty);
    state.dispose();
  });

  test('a player name cannot smuggle in a second console command', () {
    final socket = ConsoleSocket(api: _emptyPanel(), serverUuid: 'a');

    socket.sendCommand('kick Alex\r\nop Mallory');

    expect(socket.lines.last.text, '> kick Alex  op Mallory');
    socket.dispose();
  });

  test('only real player names are safe to put in a command', () {
    for (final name in ['Alex', 'x_1', '.BedrockUser', '*Bedrock_2']) {
      expect(MinecraftPlayer.isSafeName(name), isTrue, reason: name);
    }
    for (final name in ['@a', 'Alex op', '', 'a' * 17, 'x\ny']) {
      expect(MinecraftPlayer.isSafeName(name), isFalse, reason: name);
    }
  });

  testWidgets('online and offline chips filter the server list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState()
      ..api = _emptyPanel()
      ..accounts = [_account]
      ..servers = _servers;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ServersScreen(app: state),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Offline 1'));
    await tester.pump();

    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Beta'), findsOneWidget);

    await tester.tap(find.text('Online 1'));
    await tester.pump();

    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('the server navigation bar follows the open tab', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState()
      ..api = PteroApi(
        _account,
        client: MockClient(
          (_) async => http.Response(jsonEncode({'data': []}), 200),
        ),
      );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ServerScreen(app: state, server: _servers.first),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Files'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
