import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:window_manager/window_manager.dart';

import 'package:kazumi/bean/appbar/drag_to_move_bar.dart' as dtb;
import 'package:kazumi/bean/card/bangumi_info_card.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/collect_button.dart';
import 'package:kazumi/bean/widget/embedded_native_control_area.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/info/info_actions_menu.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/info_tabview.dart';
import 'package:kazumi/pages/info/rating_review_dialog.dart';
import 'package:kazumi/pages/info/rule_playback_dialog.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/network/bangumi_acceleration.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/plugin/rule_playback_policy.dart';
import 'package:kazumi/services/plugin/rule_playback_preferences.dart';
import 'package:kazumi/services/plugin/rule_playback_service.dart';
import 'package:kazumi/services/platform/desktop_window_config.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/device.dart';

enum _DirectPlaybackOutcome { started, failed, cancelled }

class InfoPage extends StatefulWidget {
  const InfoPage({
    super.key,
    required this.inputBangumiItem,
    required this.infoController,
    required this.pluginsController,
  });

  final BangumiItem inputBangumiItem;
  final InfoController infoController;
  final PluginsController pluginsController;

  @override
  State<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<InfoPage>
    with SingleTickerProviderStateMixin, KazumiDialogOwner {
  static const List<String> _infoTabs = <String>[
    '概览',
    '剧集',
    '吐槽',
    '角色',
    '关联',
    '制作',
  ];
  static const Duration _minimumBangumiInfoLoadingDuration =
      Duration(milliseconds: 600);

  InfoController get infoController => widget.infoController;
  late final TabController infoTabController;
  late final bool showRating;

  /// Episodes of R18 entries are gated to signed-in users on direct/ECH routes;
  /// mirrors are unaffected.
  bool get _episodesRequireLogin =>
      infoController.bangumiItem.nsfw &&
      BangumiAcceleration.current != BangumiAcceleration.mirror &&
      GStorage.getSetting(SettingsKeys.bangumiAccessToken)
          .toString()
          .trim()
          .isEmpty;

  bool commentsIsLoading = false;
  bool charactersIsLoading = false;

  /// Title shown in the app bar, preferring the Chinese name.
  String get _displayTitle => infoController.bangumiItem.nameCn.trim().isEmpty
      ? infoController.bangumiItem.name
      : infoController.bangumiItem.nameCn;

  bool commentsQueryTimeout = false;
  bool commentsHasLoaded = false;
  bool charactersQueryTimeout = false;
  bool charactersIsEmpty = false;
  bool staffIsLoading = false;
  bool staffQueryTimeout = false;
  bool staffIsEmpty = false;
  bool _showBangumiInfoSkeleton = false;

  bool get _isShowingBangumiInfoSkeleton =>
      infoController.isLoading || _showBangumiInfoSkeleton;

  bool _needsBangumiInfoSkeleton(BangumiItem bangumiItem) {
    final votesCount = bangumiItem.votesCount;
    final missingVoteDistribution =
        votesCount.isEmpty || bangumiItem.votes <= 0 || votesCount.length < 10;
    return bangumiItem.summary == '' || missingVoteDistribution;
  }

  Future<void> loadCharacters() async {
    if (charactersIsLoading) return;
    setState(() {
      charactersIsLoading = true;
      charactersQueryTimeout = false;
      charactersIsEmpty = false;
    });
    try {
      await infoController
          .queryBangumiCharactersByID(infoController.bangumiItem.id);
      if (mounted) {
        setState(() {
          charactersIsLoading = false;
          if (infoController.characterList.isEmpty) {
            charactersIsEmpty = true;
          }
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load characters', error: e);
      if (mounted) {
        setState(() {
          charactersIsLoading = false;
          charactersQueryTimeout = true;
        });
      }
    }
  }

  Future<void> loadStaff() async {
    if (staffIsLoading) return;
    setState(() {
      staffIsLoading = true;
      staffQueryTimeout = false;
      staffIsEmpty = false;
    });
    try {
      await infoController
          .queryBangumiStaffsByID(infoController.bangumiItem.id);
      if (mounted) {
        setState(() {
          staffIsLoading = false;
          if (infoController.staffList.isEmpty) {
            staffIsEmpty = true;
          }
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load staff', error: e);
      if (mounted) {
        setState(() {
          staffIsLoading = false;
          staffQueryTimeout = true;
        });
      }
    }
  }

  Future<void> loadEpisodes() async {
    try {
      await infoController
          .queryBangumiEpisodesByID(infoController.bangumiItem.id);
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load episodes', error: e);
    }
  }

  Future<void> loadRelations() async {
    try {
      await infoController
          .queryBangumiRelationsByID(infoController.bangumiItem.id);
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load relations', error: e);
    }
  }

  Future<void> loadMoreComments({bool loadMore = false}) async {
    if (commentsIsLoading) return;
    setState(() {
      commentsIsLoading = true;
      commentsQueryTimeout = false;
    });
    try {
      await infoController.queryBangumiCommentsByID(
          infoController.bangumiItem.id,
          refresh: !loadMore);
      if (mounted) {
        setState(() {
          commentsIsLoading = false;
          commentsHasLoaded = true;
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load comments', error: e);
      if (mounted) {
        setState(() {
          commentsIsLoading = false;
          commentsQueryTimeout = true;
        });
      }
    }
  }

  Future<void> _openReviewEditor() async {
    if (dialogs.isRunning) return;
    if (!infoController.reviewsEnabled) {
      KazumiDialog.showToast(message: '请先开启 Bangumi 同步');
      return;
    }
    final localType = infoController.collectController
        .getCollectType(infoController.bangumiItem);
    if (localType == 0) {
      KazumiDialog.showToast(message: '请先追番');
      return;
    }
    await dialogs.run((task) async {
      final submit = infoController.reviewSubmitter(localType);
      final draft = await task.loading(
        action: infoController.loadReview,
        message: '正在加载最新评价…',
        barrierDismissible: isDesktop(),
      );
      if (!mounted) return;
      final editing = draft?.hasReviewContent ?? false;
      final submitted = await task.wait(
        showRatingReviewDialog(
          context,
          bangumiItem: infoController.bangumiItem,
          interest: draft,
          onSubmit: submit,
        ),
      );
      if (submitted == true && mounted) {
        KazumiDialog.showToast(
          context: context,
          message: editing ? '吐槽已更新' : '吐槽已发表',
        );
      }
    }, errorMessage: '无法获取最新评价，请稍后重试');
  }

  @override
  void initState() {
    super.initState();
    infoController.bangumiItem = widget.inputBangumiItem;
    infoController.characterList.clear();
    infoController.clearComments();
    infoController.clearEpisodes();
    infoController.staffList.clear();
    infoController.clearRelations();
    infoController.pluginSearchResponseList.clear();
    _showBangumiInfoSkeleton =
        _needsBangumiInfoSkeleton(infoController.bangumiItem);
    _loadBangumiInfo();
    infoTabController = TabController(length: _infoTabs.length, vsync: this);
    showRating = GStorage.getSetting(SettingsKeys.showRating);
    infoTabController.addListener(onInfoTabChanged);
  }

  void onInfoTabChanged() {
    final index = infoTabController.index;
    if (index == 1 &&
        infoController.episodeList.isEmpty &&
        !infoController.episodesIsLoading &&
        !infoController.episodesHasLoaded &&
        !infoController.episodesQueryTimeout) {
      loadEpisodes();
    }
    if (index == 2) {
      onCommentsTabSelected();
    }
    if (index == 3 &&
        infoController.characterList.isEmpty &&
        !charactersIsLoading &&
        !charactersIsEmpty &&
        !charactersQueryTimeout) {
      loadCharacters();
    }
    if (index == 4 && infoController.canLoadRelations) {
      loadRelations();
    }
    if (index == 5 &&
        infoController.staffList.isEmpty &&
        !staffIsLoading &&
        !staffIsEmpty &&
        !staffQueryTimeout) {
      loadStaff();
    }
  }

  Future<void> onCommentsTabSelected() async {
    final interest = infoController.interest;
    if (interest != null) {
      final updated = await infoController.fillInterestUserProfileIfNeeded();
      if (!mounted) return;
      if (updated) {
        setState(() {});
      }
    }
    if (infoController.commentsList.isEmpty &&
        !commentsIsLoading &&
        !commentsHasLoaded &&
        !commentsQueryTimeout) {
      loadMoreComments();
    }
  }

  @override
  void dispose() {
    infoTabController.removeListener(onInfoTabChanged);
    infoController.characterList.clear();
    infoController.clearComments();
    infoController.clearEpisodes();
    infoController.staffList.clear();
    infoController.clearRelations();
    infoController.pluginSearchResponseList.clear();
    infoTabController.dispose();
    super.dispose();
  }

  Future<void> _loadBangumiInfo() async {
    final showSkeleton = _showBangumiInfoSkeleton;
    final loadingStartedAt = DateTime.now();
    try {
      if (showSkeleton) {
        // Attach metadata without replacing rendered image URLs.
        await infoController.queryBangumiInfoByID(
          infoController.bangumiItem.id,
          type: 'attach',
        );
      } else {
        await infoController
            .refreshBangumiInfoByID(infoController.bangumiItem.id);
      }
    } catch (e) {
      KazumiLogger()
          .e('InfoPage: failed to query bangumi info by ID', error: e);
    } finally {
      if (showSkeleton && mounted) {
        await _waitForMinimumBangumiInfoLoadingDuration(loadingStartedAt);
      }
      if (mounted) {
        setState(() {
          _showBangumiInfoSkeleton = false;
        });
      }
    }
  }

  Future<void> _startWatching() async {
    if (widget.pluginsController.pluginList.isEmpty) {
      KazumiDialog.showToast(
        message: '还没有规则，无法开始观看',
        showActionButton: true,
        actionLabel: '添加规则',
        onActionPressed: () {
          if (mounted) context.pushNamed('/settings/plugin/');
        },
        duration: const Duration(seconds: 4),
      );
      return;
    }
    if (dialogs.isRunning) return;

    if (!RulePlaybackPreferences.memoryEnabled) {
      if (mounted) await _showSourceSheet();
      return;
    }

    final item = infoController.bangumiItem;
    final service = RulePlaybackService(widget.pluginsController);
    var rememberedFailed = false;

    // 用户明确选过的结果优先级最高，包括在播放页手动改选其他规则。
    final remembered = RulePlaybackPreferences.rememberedPlayback(item.id);
    if (remembered != null) {
      final plugin = service.pluginForName(remembered.ruleName);
      if (plugin != null) {
        final outcome = await _startRememberedPlayback(
          service: service,
          plugin: plugin,
          result: remembered.toSearchItem(),
          item: item,
        );
        if (outcome != _DirectPlaybackOutcome.failed) return;
        rememberedFailed = true;
      }
    }

    final defaultName = RulePlaybackPreferences.defaultRuleName;
    final defaultPlugin =
        defaultName == null ? null : service.pluginForName(defaultName);
    if (defaultPlugin == null) {
      if (rememberedFailed && mounted) {
        KazumiDialog.showToast(message: '记住的播放来源不可用，请重新选择');
      }
      if (mounted) await _showSourceSheet();
      return;
    }
    await _startFromDefaultRule(service, defaultPlugin, item);
  }

  Future<_DirectPlaybackOutcome> _startRememberedPlayback({
    required RulePlaybackService service,
    required Plugin plugin,
    required SearchItem result,
    required BangumiItem item,
  }) async {
    var started = false;
    var failed = false;
    await dialogs.run((task) async {
      final cancelToken = RuleCancelToken();
      final resolution = await task.loading(
        message: '正在通过「${plugin.name}」解析…',
        barrierDismissible: isDesktop(),
        onCancel: cancelToken.cancel,
        action: () => service.resolveSelection(
          plugin,
          result,
          cancelToken: cancelToken,
        ),
      );
      task.withContext((context) => context.pushNamed(
            '/video/',
            arguments: resolution.toArgs(item),
          ));
      started = true;
    }, onError: (error, stackTrace) {
      failed = true;
      KazumiLogger().w(
        'InfoPage: remembered playback failed',
        error: error,
        stackTrace: stackTrace,
      );
    });
    if (started) return _DirectPlaybackOutcome.started;
    if (failed) return _DirectPlaybackOutcome.failed;
    return _DirectPlaybackOutcome.cancelled;
  }

  Future<void> _startFromDefaultRule(
    RulePlaybackService service,
    Plugin plugin,
    BangumiItem item,
  ) async {
    final keyword = playbackSearchKeyword(item);
    var openSourceSheet = false;
    var started = false;
    var failed = false;

    await dialogs.run((task) async {
      final searchToken = RuleCancelToken();
      final results = await task.loading(
        message: '正在通过「${plugin.name}」搜索…',
        barrierDismissible: isDesktop(),
        onCancel: searchToken.cancel,
        action: () => service.searchDistinct(
          plugin,
          keyword,
          cancelToken: searchToken,
        ),
      );
      final decision = decideDefaultRulePlayback(item, results);
      switch (decision.action) {
        case DefaultRulePlaybackAction.autoPlay:
          final cancelToken = RuleCancelToken();
          final resolution = await task.loading(
            message: '正在获取播放列表…',
            barrierDismissible: isDesktop(),
            onCancel: cancelToken.cancel,
            action: () => service.resolveSelection(
              plugin,
              decision.results.single,
              cancelToken: cancelToken,
            ),
          );
          task.withContext((context) => context.pushNamed(
                '/video/',
                arguments: resolution.toArgs(item),
              ));
          started = true;
          return;
        case DefaultRulePlaybackAction.choose:
          final choice = await task.show<RulePlaybackDialogResult>(
            builder: (_) => RulePlaybackChoiceDialog(
              ruleName: plugin.name,
              keyword: keyword,
              results: decision.results,
              exactResultIndexes: decision.exactResultIndexes,
            ),
          );
          if (choice.chooseAnotherSource) {
            openSourceSheet = true;
            return;
          }
          final selected = choice.result;
          if (selected == null) {
            openSourceSheet = true;
            return;
          }
          final cancelToken = RuleCancelToken();
          final resolution = await task.loading(
            message: '正在获取播放列表…',
            barrierDismissible: isDesktop(),
            onCancel: cancelToken.cancel,
            action: () => service.resolveSelection(
              plugin,
              selected,
              cancelToken: cancelToken,
            ),
          );
          await _rememberSelection(item.id, plugin.name, resolution.result);
          task.withContext((context) => context.pushNamed(
                '/video/',
                arguments: resolution.toArgs(item),
              ));
          started = true;
          return;
        case DefaultRulePlaybackAction.openSourceSheet:
          openSourceSheet = true;
          return;
      }
    }, onError: (error, stackTrace) {
      failed = true;
      KazumiLogger().w(
        'InfoPage: default rule playback failed',
        error: error,
        stackTrace: stackTrace,
      );
    });

    if (started) return;
    if (openSourceSheet) {
      if (mounted) await _showSourceSheet();
      return;
    }
    if (!failed || !mounted) return;
    KazumiDialog.showToast(message: '默认规则未能直接解析，请手动选择播放来源');
    await _showSourceSheet();
  }

  Future<void> _rememberSelection(
    int bangumiId,
    String ruleName,
    SearchItem result,
  ) async {
    try {
      await RulePlaybackPreferences.rememberPlayback(
        bangumiId,
        ruleName: ruleName,
        result: result,
      );
    } catch (error, stackTrace) {
      KazumiLogger().w(
        'InfoPage: failed to remember playback choice',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _showSourceSheet() async {
    final args = await showAdaptiveBottomSheet<OnlineVideoPlaybackArgs>(
      context: context,
      maxHeightFactor: 0.88,
      builder: (_) => SourceSheet(
        infoController: infoController,
        pluginsController: widget.pluginsController,
        collectController: infoController.collectController,
      ),
    );
    if (!mounted || args == null) return;
    context.pushNamed('/video/', arguments: args);
  }

  Future<void> _waitForMinimumBangumiInfoLoadingDuration(
      DateTime loadingStartedAt) async {
    final elapsed = DateTime.now().difference(loadingStartedAt);
    final remaining = _minimumBangumiInfoLoadingDuration - elapsed;
    if (remaining > Duration.zero) {
      await Future.delayed(remaining);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showWindowButton = DesktopWindowConfig.showWindowButton;
    final topOffset = Platform.isMacOS && showWindowButton ? 22.0 : 0.0;
    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (BuildContext context, bool innerBoxIsScrolled) {
          return <Widget>[
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              sliver: SliverAppBar.medium(
                title: EmbeddedNativeControlArea(
                  child: dtb.DragToMoveArea(
                    child: Container(
                      width: double.infinity,
                      alignment: Alignment.centerLeft,
                      child: Text(_displayTitle),
                    ),
                  ),
                ),
                automaticallyImplyLeading: false,
                scrolledUnderElevation: 0.0,
                leading: EmbeddedNativeControlArea(
                  child: IconButton(
                    onPressed: () {
                      context.maybePop();
                    },
                    icon: Icon(Icons.arrow_back),
                  ),
                ),
                actions: [
                  if (innerBoxIsScrolled)
                    EmbeddedNativeControlArea(
                      child: CollectButton(
                        bangumiItem: infoController.bangumiItem,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  EmbeddedNativeControlArea(
                    child: InfoActionsMenu(
                      bangumiItem: infoController.bangumiItem,
                    ),
                  ),
                  if (isDesktop() && !showWindowButton)
                    CloseButton(onPressed: () => windowManager.close()),
                  SizedBox(width: 8),
                ],
                toolbarHeight: kToolbarHeight + topOffset,
                stretch: true,
                centerTitle: false,
                expandedHeight:
                    308 + kTextTabBarHeight + kToolbarHeight + topOffset,
                collapsedHeight: kTextTabBarHeight +
                    kToolbarHeight +
                    MediaQuery.paddingOf(context).top +
                    topOffset,
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.pin,
                  background: Observer(builder: (context) {
                    final showBangumiInfoSkeleton =
                        _isShowingBangumiInfoSkeleton;
                    return Stack(
                      children: [
                        if (!showBangumiInfoSkeleton)
                          Positioned.fill(
                            bottom: kTextTabBarHeight,
                            child: IgnorePointer(
                              child: _InfoHeaderBackground(
                                imageUrl: infoController
                                        .bangumiItem.images['large'] ??
                                    '',
                              ),
                            ),
                          ),
                        SafeArea(
                          bottom: false,
                          child: EmbeddedNativeControlArea(
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                    16, kToolbarHeight, 16, 0),
                                child: BangumiInfoCardV(
                                  personalRating:
                                      infoController.interest?.personalRating,
                                  bangumiItem: infoController.bangumiItem,
                                  isLoading: showBangumiInfoSkeleton,
                                  showRating: showRating,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
                forceElevated: innerBoxIsScrolled,
                bottom: TabBar(
                  controller: infoTabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.center,
                  dividerHeight: 0,
                  tabs: _infoTabs.map((name) => Tab(text: name)).toList(),
                ),
              ),
            ),
          ];
        },
        body: Observer(builder: (context) {
          final showBangumiInfoSkeleton = _isShowingBangumiInfoSkeleton;
          return InfoTabView(
            tabController: infoTabController,
            bangumiItem: infoController.bangumiItem,
            interest: infoController.interest,
            commentsQueryTimeout: commentsQueryTimeout,
            commentsHasLoaded: commentsHasLoaded,
            charactersQueryTimeout: charactersQueryTimeout,
            charactersIsEmpty: charactersIsEmpty,
            staffQueryTimeout: staffQueryTimeout,
            staffIsEmpty: staffIsEmpty,
            loadMoreComments: loadMoreComments,
            loadCharacters: loadCharacters,
            loadStaff: loadStaff,
            commentsList: infoController.commentsList.toList(growable: false),
            commentsIsLoading: commentsIsLoading,
            onWriteReview: _openReviewEditor,
            characterList: infoController.characterList,
            staffList: infoController.staffList,
            relationList: infoController.relationList,
            relationsIsLoading: infoController.relationsIsLoading,
            relationsQueryTimeout: infoController.relationsQueryTimeout,
            relationsHasLoaded: infoController.relationsHasLoaded,
            loadRelations: loadRelations,
            episodes: infoController.episodeList.toList(growable: false),
            episodesIsLoading: infoController.episodesIsLoading,
            episodesHasLoaded: infoController.episodesHasLoaded,
            episodesQueryTimeout: infoController.episodesQueryTimeout,
            episodesRequireLogin: _episodesRequireLogin,
            loadEpisodes: loadEpisodes,
            isLoading: showBangumiInfoSkeleton,
          );
        }),
      ),
      floatingActionButton: FloatingActionButton.extended(
        tooltip: '开始观看',
        onPressed: _startWatching,
        label: const Text('开始观看'),
        icon: const Icon(Icons.play_arrow_rounded),
      ),
    );
  }
}

class _InfoHeaderBackground extends StatelessWidget {
  const _InfoHeaderBackground({
    required this.imageUrl,
  });

  static const double _downsample = 0.5;
  static const double _blurSigma = 15.0;
  static const double _opacity = 0.4;
  static const double _edgeBleed = 32.0;
  static const double _bottomFeatherHeight = 48.0;

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    if (imageUrl.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        if (width <= 0 || height <= 0) {
          return const SizedBox.shrink();
        }

        final rasterWidth = width * _downsample;
        final rasterHeight = (height + _edgeBleed) * _downsample;

        final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ShaderMask(
                shaderCallback: (bounds) {
                  return const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white,
                      Colors.transparent,
                    ],
                    stops: [0.8, 1],
                  ).createShader(bounds);
                },
                child: Align(
                  alignment: Alignment.topCenter,
                  child: RepaintBoundary(
                    child: Transform.scale(
                      scale: 1 / _downsample,
                      alignment: Alignment.topCenter,
                      filterQuality: FilterQuality.low,
                      child: SizedBox(
                        width: rasterWidth,
                        height: rasterHeight,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: _blurSigma * _downsample,
                            sigmaY: _blurSigma * _downsample,
                          ),
                          child: NetworkImgLayer(
                            src: imageUrl,
                            width: rasterWidth,
                            height: rasterHeight,
                            fadeInDuration: Duration.zero,
                            fadeOutDuration: Duration.zero,
                            filterQuality: FilterQuality.low,
                            color: Colors.white.withValues(alpha: _opacity),
                            colorBlendMode: BlendMode.modulate,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _bottomFeatherHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        backgroundColor.withValues(alpha: 0),
                        backgroundColor.withValues(alpha: 0.55),
                        backgroundColor,
                      ],
                      stops: const [0, 0.72, 1],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
