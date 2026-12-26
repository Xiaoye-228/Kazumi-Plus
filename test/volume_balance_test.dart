import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/pages/player/controller/player_volume_balance.dart';
import 'package:kazumi/pages/settings/player_settings.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform originalPaths;

  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp('kazumi-volume-balance-');
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  setUp(() async {
    await GStorage.putSetting<bool>(SettingsKeys.volumeBalanceEnabled, false);
    await GStorage.putSetting<bool>(SettingsKeys.androidEnableOpenSLES, true);
  });

  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPaths;
    await directory.delete(recursive: true);
  });

  test(
    'normalizer is enabled only on packaged Windows x64 and Android arm64',
    () {
      expect(
        PlayerVolumeBalance.supportsTarget(
          isWindows: true,
          isAndroid: false,
          abi: Abi.windowsX64,
        ),
        isTrue,
      );
      expect(
        PlayerVolumeBalance.supportsTarget(
          isWindows: true,
          isAndroid: false,
          abi: Abi.windowsArm64,
        ),
        isFalse,
      );
      expect(
        PlayerVolumeBalance.supportsTarget(
          isWindows: false,
          isAndroid: true,
          abi: Abi.androidArm64,
        ),
        isTrue,
      );
      expect(
        PlayerVolumeBalance.supportsTarget(
          isWindows: false,
          isAndroid: true,
          abi: Abi.androidX64,
        ),
        isFalse,
      );
      expect(
        PlayerVolumeBalance.supportsTarget(
          isWindows: false,
          isAndroid: false,
          abi: Abi.linuxX64,
        ),
        isFalse,
      );
    },
  );

  test(
    'audio chains preserve scaletempo2 and keep the normalizer conservative',
    () {
      expect(
        PlayerVolumeBalance.audioFilter(enabled: false),
        PlayerVolumeBalance.defaultAudioFilter,
      );
      final enabled = PlayerVolumeBalance.audioFilter(enabled: true);
      expect(enabled, startsWith('lavfi=[dynaudnorm='));
      expect(enabled, endsWith(',${PlayerVolumeBalance.defaultAudioFilter}'));
      for (final parameter in ['f=100', 'g=7', 'p=0.89', 'm=5', 'r=0.18']) {
        expect(enabled, contains(parameter));
      }
      expect(PlayerVolumeBalance.defaultAudioFilter, 'scaletempo2=max-speed=8');
    },
  );

  test('Android low-latency audio and volume balance block each other', () {
    expect(
      PlayerVolumeBalance.allowsVolumeBalance(
        isAndroid: true,
        lowLatencyAudioEnabled: true,
      ),
      isFalse,
    );
    expect(
      PlayerVolumeBalance.allowsVolumeBalance(
        isAndroid: true,
        lowLatencyAudioEnabled: false,
      ),
      isTrue,
    );
    expect(
      PlayerVolumeBalance.allowsLowLatencyAudio(
        isAndroid: true,
        volumeBalanceEnabled: true,
      ),
      isFalse,
    );
    expect(
      PlayerVolumeBalance.allowsLowLatencyAudio(
        isAndroid: true,
        volumeBalanceEnabled: false,
      ),
      isTrue,
    );
    expect(
      PlayerVolumeBalance.resolveVolumeBalance(
        requested: true,
        isAndroid: true,
        lowLatencyAudioEnabled: true,
      ),
      isFalse,
    );
    expect(
      PlayerVolumeBalance.resolveVolumeBalance(
        requested: true,
        isAndroid: true,
        lowLatencyAudioEnabled: false,
      ),
      isTrue,
    );
    expect(
      PlayerVolumeBalance.allowsVolumeBalance(
        isAndroid: false,
        lowLatencyAudioEnabled: true,
      ),
      isTrue,
    );
    expect(
      PlayerVolumeBalance.allowsLowLatencyAudio(
        isAndroid: false,
        volumeBalanceEnabled: true,
      ),
      isTrue,
    );
  });

  test(
    'volume balance is a player setting, persists, and resets with playback',
    () async {
      expect(SettingsKeys.volumeBalanceEnabled.defaultValue, isFalse);
      expect(SettingsKeys.volumeBalanceEnabled.group, SettingGroup.player);
      expect(SettingsKeys.all, contains(SettingsKeys.volumeBalanceEnabled));
      expect(
        SettingsKeys.byGroup(SettingGroup.player),
        contains(SettingsKeys.volumeBalanceEnabled),
      );

      expect(GStorage.getSetting(SettingsKeys.volumeBalanceEnabled), isFalse);
      await GStorage.putSetting<bool>(SettingsKeys.volumeBalanceEnabled, true);
      expect(GStorage.getSetting(SettingsKeys.volumeBalanceEnabled), isTrue);
      await GStorage.resetPlayerSettings();
      expect(GStorage.getSetting(SettingsKeys.volumeBalanceEnabled), isFalse);
    },
  );

  testWidgets('playback settings switch persists volume balance both ways', (
    tester,
  ) async {
    if (!PlayerVolumeBalance.isSupported) return;
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(const MaterialApp(home: PlayerSettingsPage()));
    await tester.pumpAndSettle();

    final title = find.text('音量平衡（实验性功能）');
    expect(title, findsOneWidget);
    expect(find.textContaining('与低延迟音频冲突'), findsOneWidget);
    final tile = find.ancestor(of: title, matching: find.byType(SettingsTile));
    await tester.ensureVisible(tile);
    Future<void> toggleSwitch() async {
      await tester.runAsync(() async {
        await tester.tap(
          find.descendant(of: tile, matching: find.byType(Switch)),
        );
        await Hive.box<dynamic>('setting').flush();
        await pumpEventQueue();
      });
      await tester.pumpAndSettle();
    }

    await toggleSwitch();
    expect(GStorage.getSetting(SettingsKeys.volumeBalanceEnabled), isTrue);

    await toggleSwitch();
    expect(GStorage.getSetting(SettingsKeys.volumeBalanceEnabled), isFalse);
  });

}
