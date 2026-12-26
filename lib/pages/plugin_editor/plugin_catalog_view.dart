import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/network_mirror_settings.dart';
import 'package:kazumi/bean/settings/settings_large_app_bar.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/error_widget.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/refresh_icon_button.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/plugin/plugin_http_module.dart';
import 'package:kazumi/modules/plugin/rule_repository.dart';
import 'package:kazumi/pages/plugin_editor/plugin_update_actions.dart';
import 'package:kazumi/pages/plugin_editor/rule_management_widgets.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/request/config/rules_repository_config.dart';
import 'package:kazumi/services/network/rules_mirror.dart';
import 'package:kazumi/services/network/rules_mirror_probe.dart';
import 'package:kazumi/services/storage/storage.dart';

enum _CatalogSort { lastUpdate, name }

class PluginCatalogView extends StatefulWidget {
  const PluginCatalogView({
    super.key,
    required this.controller,
    this.onManageRepositories,
  }) : _scrollViewBuilder = null;

  const PluginCatalogView.onboarding({
    super.key,
    required this.controller,
    required Widget Function(BuildContext context, List<Widget> slivers)
        builder,
  }) : _scrollViewBuilder = builder,
       onManageRepositories = null;

  final PluginsController controller;

  /// Opens the repository management page. Passing `null` hides every entry
  /// point, which is what the onboarding page wants.
  final VoidCallback? onManageRepositories;

  final Widget Function(BuildContext context, List<Widget> slivers)?
      _scrollViewBuilder;

  bool get _onboarding => _scrollViewBuilder != null;

  @override
  State<PluginCatalogView> createState() => PluginCatalogViewState();
}

class PluginCatalogViewState extends State<PluginCatalogView> {
  final _search = TextEditingController();
  final Set<String> _installing = {};
  _CatalogSort _sort = _CatalogSort.lastUpdate;
  bool _searching = false;
  bool _loading = true;
  bool _loadFailed = false;

  /// Repository counts captured after each load so the header can read them
  /// directly instead of querying the settings on every frame.
  int _repositoryCount = 0;
  int _enabledRepositoryCount = 0;

  /// Header summary: names the custom repositories in use, otherwise the mirror
  /// serving the built-in ones. Counts stay in the entry below to avoid duplication.
  String _repositorySummary = '';

  /// Host names of repositories that failed to load. Cleared when the user
  /// dismisses the banner, and shown again for a new set of failures.
  String _dismissedFailures = '';

  PluginsController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _captureRepositoryCounts();
    if (_controller.isPluginCatalogFresh) {
      _loading = false;
    } else {
      unawaited(_loadPluginCatalog());
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadPluginCatalog({bool forceRefresh = false}) async {
    try {
      if (forceRefresh) {
        await _controller.refreshPluginCatalog();
      } else {
        await _controller.ensurePluginCatalog();
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = false;
          _captureRepositoryCounts();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
          _captureRepositoryCounts();
        });
      }
    }
  }

  void _captureRepositoryCounts() {
    final repositories = RulesRepositoryConfig.repositories();
    _repositoryCount = repositories.length;
    _enabledRepositoryCount = repositories
        .where((repository) => repository.enabled)
        .length;
    final custom = repositories.where(
      (repository) => repository.enabled && !repository.isBuiltIn,
    );
    _repositorySummary = custom.isEmpty
        ? '默认仓库（${RulesMirror.current.label}）'
        : '自定义仓库（${custom.map((repository) => repository.displayLabel).join('、')}）';
  }

  void _refresh() {
    if (_loading) return;
    _startRefresh();
  }

  /// Reloads the catalog without being blocked by the loading guard.
  ///
  /// Called after repository configuration changes. Unlike [_refresh], it must
  /// not be swallowed by the first load, or toggling a repository would leave
  /// the list on the old catalog.
  void reload() => _startRefresh();

  void _startRefresh() {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _captureRepositoryCounts();
    });
    unawaited(_loadPluginCatalog(forceRefresh: true));
  }

  Future<void> _selectMirrorAndRefresh() async {
    try {
      final changed = await selectAccelerationMode<RulesMirror>(
        context,
        title: '规则仓库加速',
        current: RulesMirror.current,
        modes: RulesMirror.values,
        setting: SettingsKeys.rulesMirror,
        probe: (onResult, {force = false}) => RulesMirrorProbe.runCached(
          (result) => onResult(AccelerationProbe.fromResult(result)),
          force: force,
        ),
      );
      if (changed && mounted) _refresh();
    } catch (_) {
      KazumiDialog.showToast(message: '切换加速方式失败，请重试');
    }
  }

  void _leaveSearch() => setState(() {
        _searching = false;
        _search.clear();
      });

  Future<void> _install(
      PluginHTTPItem item, PluginCatalogItemStatus status) async {
    if (!_installing.add(item.name)) return;
    setState(() {});
    try {
      await updatePluginWithFeedback(_controller, item.name,
          installing: status == PluginCatalogItemStatus.install);
    } finally {
      if (mounted) setState(() => _installing.remove(item.name));
    }
  }

  List<PluginHTTPItem> _visibleItems() {
    final query = _search.text.trim().toLowerCase();
    return _controller.pluginHTTPList
        .where((item) =>
            item.name.toLowerCase().contains(query) ||
            item.author.toLowerCase().contains(query))
        .toList()
      ..sort((a, b) => switch (_sort) {
            _CatalogSort.lastUpdate => b.lastUpdate.compareTo(a.lastUpdate),
            _CatalogSort.name =>
              a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          });
  }

  Widget _emptyBody() {
    if (_loading) {
      return const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: LoadingIndicator()));
    }
    final manageButton = widget.onManageRepositories == null
        ? null
        : StateActionButton.tonal(
            onPressed: widget.onManageRepositories,
            icon: Icons.lan_rounded,
            text: '管理规则仓库',
          );
    if (_enabledRepositoryCount == 0 && _repositoryCount > 0) {
      return GeneralErrorWidget(
        title: '所有规则仓库已关闭',
        errMsg: '打开规则仓库管理，启用至少一个仓库后才能浏览规则。',
        icon: Icons.lan_rounded,
        onRetry: widget.onManageRepositories,
        retryText: '管理规则仓库',
        actions: [
          if (widget.onManageRepositories != null)
            StateActionButton(
              onPressed: reload,
              icon: Icons.refresh_rounded,
              text: '重新加载',
            ),
        ],
      );
    }
    if (_loadFailed && _controller.pluginHTTPList.isEmpty) {
      final failures = _controller.repositoryFailures;
      if (failures.isNotEmpty) {
        return GeneralErrorWidget(
          title: '无法访问任何规则仓库',
          errMsg:
              '${failures.map((f) => f.repositoryLabel).join('、')} 均无法访问，'
              '请检查网络连接或仓库地址。',
          icon: Icons.cloud_off_rounded,
          onRetry: _refresh,
          retryText: '重新加载',
          actions: [
            ?manageButton,
            if (widget.onManageRepositories == null)
              StateActionButton.tonal(
                onPressed: _selectMirrorAndRefresh,
                icon: Icons.tune_rounded,
                text: '切换加速',
              ),
          ],
        );
      }
      return GeneralErrorWidget(
        title: '无法访问规则仓库',
        errMsg:
            '请检查网络连接，或切换规则仓库加速后重试。'
            '（当前：${RulesMirror.current.label}）',
        icon: Icons.cloud_off_rounded,
        onRetry: _refresh,
        retryText: '重新加载',
        actions: [
          ?manageButton,
          if (widget.onManageRepositories == null)
            StateActionButton.tonal(
              onPressed: _selectMirrorAndRefresh,
              icon: Icons.tune_rounded,
              text: '切换加速',
            ),
        ],
      );
    }
    return GeneralEmptyState(
      title: _controller.pluginHTTPList.isEmpty ? '仓库暂无规则' : '没有符合条件的规则',
      icon: _controller.pluginHTTPList.isEmpty
          ? Icons.extension_rounded
          : Icons.search_off_rounded,
    );
  }

  Widget _buildAppBar(int total) => SettingsLargeAppBar(
        title: '规则仓库',
        subtitle: [
          if (total > 0) '$total 条规则',
          _repositorySummary,
        ].join(' · '),
        searchField: _searching
            ? RuleSearchField(
                controller: _search,
                hint: '搜索规则或作者',
                onChanged: (_) => setState(() {}),
                onClose: _leaveSearch,
              )
            : null,
        actions: [
          if (!_searching)
            IconButton(
              tooltip: '搜索规则',
              onPressed: () => setState(() => _searching = true),
              icon: const Icon(Icons.search_rounded),
            ),
          if (_loading && total > 0)
            const SizedBox.square(
              dimension: 48,
              child: Center(child: LoadingIndicator(size: 24)),
            )
          else
            KazumiMenuButton(
              builder: (context, toggle) => IconButton(
                tooltip: '仓库选项',
                onPressed: toggle,
                icon: const Icon(Icons.tune_rounded),
              ),
              menuChildren: [
                KazumiMenuItem(
                  leadingIcon: const Icon(Icons.refresh_rounded),
                  onPressed: _loading ? null : _refresh,
                  label: '刷新列表',
                ),
                KazumiMenuItem(
                  leadingIcon: const Icon(Icons.speed_rounded),
                  onPressed: _selectMirrorAndRefresh,
                  label: '加速方式：${RulesMirror.current.label}',
                ),
                if (widget.onManageRepositories != null)
                  KazumiMenuItem(
                    leadingIcon: const Icon(Icons.lan_rounded),
                    onPressed: widget.onManageRepositories,
                    label: '管理规则仓库',
                  ),
              ],
            ),
        ],
      );

  /// Compact entry point to the repository management page.
  ///
  /// Only rendered when the host page wires up
  /// [PluginCatalogView.onManageRepositories]; the onboarding page passes
  /// nothing, so no management UI appears.
  Widget _repositoryEntry() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final summary = _repositoryCount == 0
        ? '暂无规则仓库'
        : '$_repositoryCount 个仓库 · $_enabledRepositoryCount 个已启用';
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onManageRepositories,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.lan_rounded, size: 20, color: colors.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '加速只作用于内置仓库，第三方仓库不受影响',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  /// Yellow banner listing repositories that failed on the last load.
  ///
  /// Partial failure is not an error: the remaining catalogs are fully usable,
  /// so the banner can be dismissed instead of taking over the whole page.
  Widget? _failureBanner() {
    if (widget._onboarding || _loading || _loadFailed) {
      return null;
    }
    final failures = _controller.repositoryFailures;
    if (failures.isEmpty) {
      return null;
    }
    final labels = failures.map((failure) => failure.repositoryLabel).toList();
    final signature = labels.join('\u0000');
    if (signature == _dismissedFailures) {
      return null;
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 20,
                color: colors.onTertiaryContainer,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${labels.join('、')} 无法访问，正在显示其他仓库的规则。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onTertiaryContainer,
                  ),
                ),
              ),
              IconButton(
                tooltip: '忽略',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _dismissedFailures = signature),
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: colors.onTertiaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Source of a rule, shown with the author line.
  ///
  /// Prefers the repository name; falls back to the host name of the
  /// repository URL; built-in repositories always use a fixed label rather than
  /// expanding to the host. `+N` is the number of rules shadowed by a name
  /// clash, and tapping the row expands them.
  String _sourceLabel(PluginHTTPItem item) {
    final base = _repositoryName(item);
    final shadowedCount = _controller.shadowedRulesFor(item.name).length;
    return shadowedCount == 0 ? base : '$base +$shadowedCount';
  }

  /// Name of the repository the catalog entry belongs to.
  String _repositoryName(PluginHTTPItem item) {
    final builtIn = RuleRepositoryList.builtInLabelOf(item.repositoryUrl);
    if (builtIn != null) {
      return builtIn;
    }
    if (item.repositoryLabel.isNotEmpty) {
      return item.repositoryLabel;
    }
    return Uri.tryParse(item.repositoryUrl)?.host ?? '未知来源';
  }

  void _showShadowedSources(PluginHTTPItem item) {
    final shadowed = _controller.shadowedRulesFor(item.name);
    if (shadowed.isEmpty) return;
    KazumiDialog.show<void>(
      builder: (context) {
        final theme = Theme.of(context);
        return AlertDialog(
          title: Text('「${item.name}」的来源'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '同名规则在多个仓库中存在，按仓库顺序使用第一个。',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final source in [item, ...shadowed])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Icon(
                        source == item
                            ? Icons.check_circle_rounded
                            : Icons.remove_circle_outline_rounded,
                        size: 18,
                        color: source == item
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _repositoryName(source),
                          style: theme.textTheme.bodyMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        source.version,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSectionHeader(String title, {Widget? trailing}) => Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsetsDirectional.only(start: 16),
        child: Row(children: [
          Expanded(child: SectionHeader(title: Text(title))),
          if (trailing != null) trailing,
        ]),
      );

  Widget _buildSortButton() => KazumiMenuButton(
        builder: (context, toggle) => TextButton.icon(
          onPressed: toggle,
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.arrow_drop_down_rounded, size: 20),
          label: Text(_sort == _CatalogSort.name ? '名称' : '最近更新'),
        ),
        menuChildren: [
          for (final sort in _CatalogSort.values)
            KazumiMenuItem(
              selected: _sort == sort,
              onPressed: () => setState(() => _sort = sort),
              label: sort == _CatalogSort.name ? '按名称排序' : '按更新时间排序',
            ),
        ],
      );

  Widget _buildItems(
      List<PluginHTTPItem> items, PluginCatalogItemStatus status) {
    final cards = status == PluginCatalogItemStatus.install;
    return SliverLayoutBuilder(
      builder: (context, constraints) => constraints.crossAxisExtent >= 560
          ? SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: cards ? 300 : 380,
                mainAxisExtent: cards
                    ? 88 + MediaQuery.textScalerOf(context).scale(72)
                    : 24 +
                        math.max(
                            48, MediaQuery.textScalerOf(context).scale(46)),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) => cards
                  ? _buildCard(items[index], status)
                  : _buildRow(items[index], status, first: true, last: true),
            )
          : SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: splitListRowGap),
              itemBuilder: (context, index) => _buildRow(
                items[index],
                status,
                first: index == 0,
                last: index == items.length - 1,
              ),
            ),
    );
  }

  List<String> _metaOf(PluginHTTPItem item) => [
        if (item.author.isNotEmpty) item.author,
        if (item.repositoryUrl.isNotEmpty) _sourceLabel(item),
        if (item.lastUpdate > 0)
          DateTime.fromMillisecondsSinceEpoch(item.lastUpdate)
              .toString()
              .split(' ')
              .first,
        if (item.antiCrawlerEnabled) '含验证支持',
      ];

  Widget _buildAction(PluginHTTPItem item, PluginCatalogItemStatus status) {
    if (_installing.contains(item.name)) {
      return const SizedBox.square(
        dimension: 48,
        child: Center(child: LoadingIndicator(size: 32)),
      );
    }
    final style = IconButton.styleFrom(fixedSize: const Size.square(48));
    return switch (status) {
      PluginCatalogItemStatus.installed => SizedBox.square(
          dimension: 48,
          child: Icon(Icons.check_rounded,
              semanticLabel: '已安装',
              color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      PluginCatalogItemStatus.install => IconButton.filledTonal(
          tooltip: '安装 ${item.name}',
          style: style,
          onPressed: () => _install(item, status),
          icon: const Icon(Icons.add_rounded),
        ),
      PluginCatalogItemStatus.update => IconButton.filled(
          tooltip: '更新 ${item.name}',
          style: style,
          onPressed: () => _install(item, status),
          icon: const Icon(Icons.sync_rounded),
        ),
    };
  }

  Widget _buildCard(PluginHTTPItem item, PluginCatalogItemStatus status) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final shadowed = _controller.shadowedRulesFor(item.name);
    return Material(
      key: ValueKey(item.name),
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: shadowed.isEmpty ? null : () => _showShadowedSources(item),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  RuleAvatar(name: item.name, size: 56),
                  _buildAction(item, status),
                ],
              ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: 8,
                children: [
                  Flexible(
                    child: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(item.version,
                      style: text.labelLarge
                          ?.copyWith(color: colors.onSurfaceVariant)),
                ],
              ),
              Text(
                _metaOf(item).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRow(PluginHTTPItem item, PluginCatalogItemStatus status,
      {required bool first, required bool last}) {
    final colors = Theme.of(context).colorScheme;
    final installed = status == PluginCatalogItemStatus.installed;
    return SplitListRow(
      key: ValueKey(item.name),
      first: first,
      last: last,
      onTap: _controller.shadowedRulesFor(item.name).isEmpty
          ? null
          : () => _showShadowedSources(item),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
        child: Row(spacing: 16, children: [
          RuleAvatar(
            name: item.name,
            size: 48,
            color: installed ? colors.surfaceContainerHighest : null,
            foreground: installed ? colors.onSurfaceVariant : null,
          ),
          Expanded(
            child: RuleRowTitle(
              name: item.name,
              subtitle: [item.version, ..._metaOf(item)].join(' · '),
            ),
          ),
          _buildAction(item, status),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Observer(builder: (context) {
        final total = _controller.pluginHTTPList.length;
        final groups = <PluginCatalogItemStatus, List<PluginHTTPItem>>{};
        for (final item in _visibleItems()) {
          groups
              .putIfAbsent(_controller.pluginStatus(item), () => [])
              .add(item);
        }
        final sections = [
          for (final (status, title) in const [
            (PluginCatalogItemStatus.update, '可更新'),
            (PluginCatalogItemStatus.install, '未安装'),
            (PluginCatalogItemStatus.installed, '已安装'),
          ])
            if (groups[status] case final items?) (status, title, items),
        ];
        final slivers = <Widget>[
          if (!widget._onboarding) _buildAppBar(total),
          if (!widget._onboarding &&
              (widget.onManageRepositories != null ||
                  _failureBanner() != null))
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.onManageRepositories != null) _repositoryEntry(),
                    ?_failureBanner(),
                  ],
                ),
              ),
            ),
          SliverPadding(
            padding: widget._onboarding
                ? EdgeInsets.zero
                : const EdgeInsets.fromLTRB(16, 0, 16, 32),
            sliver: SliverMainAxisGroup(slivers: [
              if (_loadFailed && total > 0)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      '刷新失败，正在显示上次获取的规则',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              if (sections.isEmpty) SliverToBoxAdapter(child: _emptyBody()),
              for (final (index, (status, title, items))
                  in sections.indexed) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: index == 0 ? 0 : 16),
                    child: _buildSectionHeader(
                      '$title · ${items.length}',
                      trailing: index > 0
                          ? null
                          : Row(mainAxisSize: MainAxisSize.min, children: [
                              _buildSortButton(),
                              if (widget._onboarding)
                                RefreshIconButton(
                                  loading: _loading,
                                  onPressed: _refresh,
                                  tooltip: '刷新规则列表',
                                  loadingLabel: '正在加载规则列表',
                                ),
                            ]),
                    ),
                  ),
                ),
                _buildItems(items, status),
              ],
            ]),
          ),
        ];
        return widget._scrollViewBuilder?.call(context, slivers) ??
            PopScope(
              canPop: !_searching,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) _leaveSearch();
              },
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: slivers,
              ),
            );
      });
}
