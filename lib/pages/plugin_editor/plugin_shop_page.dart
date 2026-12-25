import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/pages/plugin_editor/plugin_catalog_view.dart';
import 'package:kazumi/plugins/plugins_controller.dart';

class PluginShopPage extends StatefulWidget {
  const PluginShopPage({super.key, required this.controller});
  final PluginsController controller;

  @override
  State<PluginShopPage> createState() => _PluginShopPageState();
}

class _PluginShopPageState extends State<PluginShopPage> {
  final _catalogKey = GlobalKey<PluginCatalogViewState>();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: PluginCatalogView(
          key: _catalogKey,
          controller: widget.controller,
          onManageRepositories: _openRepositories,
        ),
      );

  Future<void> _openRepositories() async {
    await context.pushNamed('/settings/plugin/shop/repositories');
    if (!mounted) return;
    // 管理页可能改过哪些仓库被启用，所以目录要重新计算，不只是重新拉取。
    _catalogKey.currentState?.reload();
  }
}
