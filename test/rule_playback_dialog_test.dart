import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/info/rule_playback_dialog.dart';

final _results = <SearchItem>[
  SearchItem(name: '魔女之旅', src: 'https://source.example/main'),
  SearchItem(name: '魔女之旅 第二季', src: 'https://source.example/season2'),
  SearchItem(name: '魔女之旅 特别篇', src: 'https://source.example/special'),
];

void main() {
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showDialog<RulePlaybackDialogResult>(
                  context: context,
                  builder: (_) => RulePlaybackChoiceDialog(
                    ruleName: 'Lanerc-app',
                    keyword: '魔女之旅',
                    results: _results,
                    exactResultIndexes: const {0},
                  ),
                );
              },
              child: const Text('打开选择弹窗'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开选择弹窗'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'shows all candidates, puts the exact name first and requires a choice',
    (tester) async {
      await open(tester);

      expect(
        find.textContaining('Lanerc-app 搜索「魔女之旅」得到 3 个结果'),
        findsOneWidget,
      );
      expect(find.text('魔女之旅'), findsOneWidget);
      expect(find.text('魔女之旅 第二季'), findsOneWidget);
      expect(find.text('魔女之旅 特别篇'), findsOneWidget);
      expect(find.text('同名'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('魔女之旅')).dy,
        lessThan(tester.getTopLeft(find.text('魔女之旅 第二季')).dy),
      );

      final disabled = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '播放'),
      );
      expect(disabled.onPressed, isNull);

      await tester.tap(find.text('魔女之旅 第二季'));
      await tester.pump();
      final enabled = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '播放'),
      );
      expect(enabled.onPressed, isNotNull);
    },
  );

  testWidgets(
    'returning the selected result lets the caller resolve and remember it',
    (tester) async {
      RulePlaybackDialogResult? result;
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showDialog<RulePlaybackDialogResult>(
                    context: context,
                    builder: (_) => RulePlaybackChoiceDialog(
                      ruleName: 'Lanerc-app',
                      keyword: '魔女之旅',
                      results: _results,
                      exactResultIndexes: const {0},
                    ),
                  );
                },
                child: const Text('打开选择弹窗'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开选择弹窗'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('魔女之旅 第二季'));
      await tester.pump();
      await tester.tap(find.text('播放'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.chooseAnotherSource, isFalse);
      expect(result!.result!.name, '魔女之旅 第二季');
      expect(result!.result!.src, 'https://source.example/season2');
    },
  );

  testWidgets('offers another-source action and supports cancellation', (
    tester,
  ) async {
    RulePlaybackDialogResult? result;
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                result = await showDialog<RulePlaybackDialogResult>(
                  context: context,
                  builder: (_) => RulePlaybackChoiceDialog(
                    ruleName: 'Lanerc-app',
                    keyword: '魔女之旅',
                    results: _results,
                    exactResultIndexes: const {0},
                  ),
                );
              },
              child: const Text('打开选择弹窗'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开选择弹窗'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('其他来源'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.chooseAnotherSource, isTrue);
    expect(result!.result, isNull);

    result = null;
    await tester.tap(find.text('打开选择弹窗'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
