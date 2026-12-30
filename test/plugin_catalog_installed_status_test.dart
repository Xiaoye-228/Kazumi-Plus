import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/plugin/plugin_http_module.dart';
import 'package:kazumi/pages/plugin_editor/plugin_catalog_view.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:logger/logger.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;

  @override
  Future<String?> getApplicationCachePath() async => path;
}

PluginHTTPItem _item() => PluginHTTPItem(
  name: 'MIKAN',
  version: '1.5',
  useNativePlayer: true,
  author: 'test',
  lastUpdate: 0,
  type: 'API',
);

Plugin _plugin() => Plugin.fromJson({
  'api': ApiEndpoints.apiLevel.toString(),
  'type': 'anime',
  'name': 'MIKAN',
  'version': '1.5',
  'muliSources': true,
  'useWebview': true,
  'useNativePlayer': true,
  'usePost': false,
  'useLegacyParser': false,
  'adBlocker': false,
  'userAgent': '',
  'baseURL': 'https://www.mgnacg.com/',
  'searchURL': 'https://www.mgnacg.com/search?q=@keyword',
  'searchList': '//li',
  'searchName': '//a',
  'searchResult': '//a',
  'chapterRoads': '//ul',
  'chapterResult': '//a',
  'referer': '',
});

void main() {
  late Directory directory;
  late PathProviderPlatform originalPaths;

  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp(
      'kazumi_catalog_installed_status_',
    );
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPaths;
    await directory.delete(recursive: true);
  });

  testWidgets('installed catalog rule shows the installed status icon', (
    tester,
  ) async {
    final item = _item();
    final controller = PluginsController(
      catalogLoader: () async => [item],
      pluginLoader: (_) async => _plugin(),
      pluginJsonWriter: (_) async {},
      errorReporter: (_, _, _) {},
    );
    controller.pluginList.add(_plugin());
    unawaited(controller.refreshPluginCatalog());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PluginCatalogView(controller: controller)),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    final status = find.byIcon(Icons.check_rounded);
    expect(status, findsOneWidget);
    expect(tester.widget<Icon>(status).semanticLabel, '已安装');
    expect(tester.getSize(status).height, greaterThanOrEqualTo(16));
    expect(tester.takeException(), isNull);
  });
}
