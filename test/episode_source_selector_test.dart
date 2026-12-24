import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/pages/video/episode_selection_panel.dart';

List<Road> _roads() => [
  Road(
    name: '主线',
    data: ['https://example.com/1', 'https://example.com/2'],
    identifier: ['第1集', '第2集'],
  ),
  Road(
    name: '备用线路',
    data: ['https://example.com/a', 'https://example.com/b'],
    identifier: ['第1集', '第2集'],
  ),
];

Future<void> _pump(
  WidgetTester tester, {
  required List<Road> roads,
  bool isOffline = false,
  VoidCallback? onSelectSource,
}) async {
  tester.view.physicalSize = const Size(600, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EpisodeSelectionPanel(
          title: '魔女之旅',
          roads: roads,
          selectedRoad: 0,
          selectedEpisode: 1,
          onEpisodeSelected: (_, _) {},
          downloads: const {},
          isOffline: isOffline,
          sourceName: onSelectSource == null ? null : 'Lanerc-app',
          onSelectSource: onSelectSource,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('source entry sits above the route selector and can be tapped', (
    tester,
  ) async {
    var tapped = false;
    await _pump(tester, roads: _roads(), onSelectSource: () => tapped = true);

    final source = find.byKey(const ValueKey('episode-source-selector'));
    final route = find.byKey(const ValueKey('episode-road-selector'));
    expect(source, findsOneWidget);
    expect(route, findsOneWidget);
    expect(tester.getTopLeft(source).dy, lessThan(tester.getTopLeft(route).dy));
    expect(
      find.descendant(of: source, matching: find.text('Lanerc-app')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: source, matching: find.text('播放来源 · 点击切换')),
      findsOneWidget,
    );

    await tester.tap(source);
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('source entry stays visible when the rule has only one road', (
    tester,
  ) async {
    await _pump(tester, roads: [_roads().first], onSelectSource: () {});

    expect(
      find.byKey(const ValueKey('episode-source-selector')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('episode-road-selector')), findsNothing);
  });

  testWidgets('offline playback hides the online source entry', (tester) async {
    await _pump(
      tester,
      roads: _roads(),
      isOffline: true,
      onSelectSource: () {},
    );

    expect(find.byKey(const ValueKey('episode-source-selector')), findsNothing);
    expect(find.byKey(const ValueKey('episode-road-selector')), findsOneWidget);
  });
}
