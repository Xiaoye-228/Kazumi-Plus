import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/kazumi_toast_host.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/pages/settings/danmaku/danmaku_settings.dart';
import 'package:kazumi/pages/video/video_controller.dart'
    show showDanmakuLoadFailureFeedback;
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/danmaku.dart';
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

Widget _withToastHost(Widget home) {
  return MaterialApp(
    navigatorObservers: [KazumiDialog.observer],
    builder: (context, child) => FToastBuilder()(
      context,
      KazumiToastHost(
        key: toastAnchorKey,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
    home: home,
  );
}

DanmakuEntry _danmaku(String source) => DanmakuEntry(
  message: 'test',
  time: 1,
  type: 1,
  color: Colors.white,
  source: source,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform originalPaths;

  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp(
      'kazumi_danmaku_preferences_test_',
    );
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  setUp(() async {
    await GStorage.putSetting(SettingsKeys.danmakuRuleSource, true);
    await GStorage.putSetting(SettingsKeys.danmakuLoadFailureToastEnable, true);
  });

  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPaths;
    await directory.delete(recursive: true);
  });

  test('new danmaku controls default to enabled', () {
    expect(SettingsKeys.danmakuRuleSource.defaultValue, isTrue);
    expect(SettingsKeys.danmakuLoadFailureToastEnable.defaultValue, isTrue);
  });

  test('rule danmaku has an independent visibility switch', () {
    final lanerc = _danmaku('Lanerc');
    expect(
      isDanmakuSourceEnabled(
        lanerc,
        biliBili: true,
        gamer: true,
        danDan: true,
        rule: true,
      ),
      isTrue,
    );
    expect(
      isDanmakuSourceEnabled(
        lanerc,
        biliBili: true,
        gamer: true,
        danDan: true,
        rule: false,
      ),
      isFalse,
    );
    expect(
      isDanmakuSourceEnabled(
        lanerc,
        biliBili: true,
        gamer: true,
        danDan: false,
        rule: true,
      ),
      isTrue,
    );

    expect(
      isDanmakuSourceEnabled(
        _danmaku('BiliBili'),
        biliBili: false,
        gamer: true,
        danDan: true,
        rule: true,
      ),
      isFalse,
    );
    expect(
      isDanmakuSourceEnabled(
        _danmaku('Gamer'),
        biliBili: true,
        gamer: false,
        danDan: true,
        rule: true,
      ),
      isFalse,
    );
    expect(
      isDanmakuSourceEnabled(
        _danmaku('弹弹play'),
        biliBili: true,
        gamer: true,
        danDan: false,
        rule: true,
      ),
      isFalse,
    );
  });

  test('restoring danmaku defaults re-enables the new options', () async {
    await GStorage.putSetting(SettingsKeys.danmakuRuleSource, false);
    await GStorage.putSetting(
      SettingsKeys.danmakuLoadFailureToastEnable,
      false,
    );

    await GStorage.resetDanmakuSettings();

    expect(GStorage.getSetting(SettingsKeys.danmakuRuleSource), isTrue);
    expect(
      GStorage.getSetting(SettingsKeys.danmakuLoadFailureToastEnable),
      isTrue,
    );
  });

  testWidgets('both new danmaku switches persist changes', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

    await tester.runAsync(() async {
      await GStorage.putSetting(SettingsKeys.danmakuRuleSource, false);
      await GStorage.putSetting(
        SettingsKeys.danmakuLoadFailureToastEnable,
        false,
      );
    });
    await tester.pumpWidget(const MaterialApp(home: DanmakuSettingsPage()));
    await tester.pumpAndSettle();

    Future<void> toggleTile(String title) async {
      final tile = find.ancestor(
        of: find.text(title),
        matching: find.byType(SettingsTile),
      );
      expect(tile, findsOneWidget);
      expect(
        tester
            .widget<Switch>(
              find.descendant(of: tile, matching: find.byType(Switch)),
            )
            .value,
        isFalse,
      );
      await tester.runAsync(() async {
        await tester.tap(find.descendant(of: tile, matching: find.text(title)));
        await Hive.box<dynamic>('setting').flush();
        await pumpEventQueue();
      });
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Switch>(
              find.descendant(of: tile, matching: find.byType(Switch)),
            )
            .value,
        isTrue,
      );
    }

    await toggleTile('规则弹幕');
    expect(GStorage.getSetting(SettingsKeys.danmakuRuleSource), isTrue);

    await toggleTile('弹幕加载失败提示');
    expect(
      GStorage.getSetting(SettingsKeys.danmakuLoadFailureToastEnable),
      isTrue,
    );
  });

  testWidgets('auto-load failure feedback follows its own switch', (
    tester,
  ) async {
    await tester.pumpWidget(_withToastHost(const Scaffold(body: Text('home'))));
    await tester.pumpAndSettle();

    await tester.runAsync(
      () => GStorage.putSetting(
        SettingsKeys.danmakuLoadFailureToastEnable,
        false,
      ),
    );
    showDanmakuLoadFailureFeedback();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('弹幕加载失败，可手动检索'), findsNothing);

    await tester.runAsync(
      () =>
          GStorage.putSetting(SettingsKeys.danmakuLoadFailureToastEnable, true),
    );
    showDanmakuLoadFailureFeedback();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('弹幕加载失败，可手动检索'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
