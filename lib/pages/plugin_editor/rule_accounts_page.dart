import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/pages/plugin_editor/rule_management_widgets.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/plugin/lanerc_protocol.dart';
import 'package:kazumi/services/plugin/lanerc_rule_engine.dart';
import 'package:kazumi/services/plugin/plugin_credentials_store.dart';

/// Lists installed rules that declare a login flow and lets the user store an
/// account for each rule.
///
/// Credentials stay on this device in a dedicated Hive box and are sent only
/// to that rule's own login endpoint.
class RuleAccountsPage extends StatefulWidget {
  const RuleAccountsPage({super.key, required this.controller});

  final PluginsController controller;

  @override
  State<RuleAccountsPage> createState() => _RuleAccountsPageState();
}

class _RuleAccountsPageState extends State<RuleAccountsPage> {
  final PluginCredentialsStore _store = PluginCredentialsStore.instance;

  List<Plugin> get _authRules => widget.controller.pluginList
      .where((rule) => rule.authEnabled || rule.lanercEnabled)
      .toList();

  @override
  Widget build(BuildContext context) {
    return SettingsDetailScaffold(
      title: const Text('规则账号'),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Observer(
              builder: (context) {
                final rules = _authRules;
                if (rules.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: GeneralEmptyState(
                      icon: Icons.key_off_rounded,
                      title: '没有需要登录的规则',
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    const RulePageIntro(
                      title: '规则账号',
                      description:
                          '部分规则需要登录后才能取到播放地址。账号只保存在本机，'
                          '仅发送给该规则自己的登录接口。Lanerc 通常可直接播放，'
                          '账号和游客验证是可选取流后备。',
                      icon: Icons.key_rounded,
                    ),
                    const SizedBox(height: 16),
                    for (final rule in rules) ...[
                      _AccountCard(
                        plugin: rule,
                        store: _store,
                        onChanged: () => setState(() {}),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.plugin,
    required this.store,
    required this.onChanged,
  });

  final Plugin plugin;
  final PluginCredentialsStore store;
  final VoidCallback onChanged;

  bool get _accountConfigured => plugin.auth?.usesSavedToken == true
      ? store.hasToken(plugin.name)
      : store.hasCredentials(plugin.name);

  bool get _guestConfigured =>
      plugin.lanercEnabled && store.hasValidGuestCredential(plugin.name);

  bool get _configured => _accountConfigured || _guestConfigured;

  String get _statusText {
    if (_accountConfigured) {
      return plugin.auth?.usesSavedToken == true
          ? '已保存访问令牌'
          : '已保存账号 ${store.usernameFor(plugin.name) ?? ''}';
    }
    if (_guestConfigured) return '已保存游客凭据';
    if (plugin.lanercEnabled) {
      return '未配置登录 / 游客凭据（可选后备）';
    }
    return plugin.auth?.usesSavedToken == true ? '需要访问令牌' : '需要登录';
  }

  Future<void> _editToken(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => _TokenDialog(
        title: plugin.name,
        initialToken: store.tokenFor(plugin.name) ?? '',
      ),
    );
    if (result == null) return;
    await store.saveToken(plugin.name, result);
    onChanged();
    if (context.mounted) {
      KazumiDialog.showToast(context: context, message: '访问令牌已保存');
    }
  }

  Future<void> _edit(BuildContext context) async {
    final hadPassword = store.hasCredentials(plugin.name);
    final result = await KazumiDialog.show<_AccountResult>(
      builder: (context) => _AccountDialog(
        pluginName: plugin.name,
        initialUsername: store.usernameFor(plugin.name) ?? '',
        passwordOptional: hadPassword,
        hasStoredPassword: hadPassword,
        initialPassword: hadPassword
            ? (store.passwordFor(plugin.name) ?? '')
            : '',
      ),
    );
    if (result == null) return;
    if (result.password.isEmpty) {
      // The dialog allows an empty password only when one is already stored;
      // an empty field then means "keep the current password".
      final previousUsername = store.usernameFor(plugin.name)?.trim();
      final saved = await store.saveUsername(plugin.name, result.username);
      if (!saved) return;
      if (previousUsername != result.username.trim()) {
        // A token is bound to the account that requested it, including guest tokens.
        await store.clearToken(plugin.name);
      }
    } else {
      await store.saveCredentials(
        plugin.name,
        username: result.username,
        password: result.password,
      );
      // A new password invalidates any token obtained with the old one.
      await store.clearToken(plugin.name);
    }
    onChanged();
    if (context.mounted) {
      KazumiDialog.showToast(context: context, message: '账号已保存');
    }
  }

  Future<void> _clear(BuildContext context) async {
    final confirmed = await KazumiDialog.show<bool>(
      builder: (context) => AlertDialog(
        title: const Text('清除账号'),
        content: Text(
          plugin.lanercEnabled
              ? '清除「${plugin.name}」的账号、游客凭据与缓存令牌？'
              : '清除「${plugin.name}」的账号与缓存令牌？',
        ),
        actions: [
          TextButton(
            onPressed: () => KazumiDialog.dismiss(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => KazumiDialog.dismiss(popWith: true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await store.clearAll(plugin.name);
    onChanged();
    if (context.mounted) {
      KazumiDialog.showToast(context: context, message: '账号已清除');
    }
  }

  Future<void> _verifyGuest(BuildContext context) async {
    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _LanercGuestDialog(plugin: plugin),
    );
    if (verified != true) return;
    onChanged();
    if (context.mounted) {
      KazumiDialog.showToast(context: context, message: '游客验证通过，凭据已保存');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Icon(
              _configured ? Icons.key_rounded : Icons.key_off_rounded,
              color: _configured ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plugin.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _statusText,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: _configured || plugin.lanercEnabled
                          ? colors.onSurfaceVariant
                          : colors.error,
                    ),
                  ),
                  if (plugin.lanercEnabled) ...[
                    const SizedBox(height: 2),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => unawaited(_verifyGuest(context)),
                        icon: const Icon(
                          Icons.verified_user_outlined,
                          size: 18,
                        ),
                        label: Text(_guestConfigured ? '更新游客验证' : '游客验证'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_configured)
              IconButton(
                tooltip: plugin.auth?.usesSavedToken == true ? '清除令牌' : '清除账号',
                onPressed: () => unawaited(_clear(context)),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            TextButton(
              onPressed: () => unawaited(
                plugin.auth?.usesSavedToken == true
                    ? _editToken(context)
                    : _edit(context),
              ),
              child: Text(
                _configured
                    ? (plugin.auth?.usesSavedToken == true ? '更新令牌' : '修改')
                    : (plugin.auth?.usesSavedToken == true ? '设置令牌' : '设置账号'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _lanercErrorMessage(Object error) {
  if (error is LanercException) return error.message;
  return error.toString();
}

class _LanercGuestDialog extends StatefulWidget {
  const _LanercGuestDialog({required this.plugin});

  final Plugin plugin;

  @override
  State<_LanercGuestDialog> createState() => _LanercGuestDialogState();
}

class _LanercGuestDialogState extends State<_LanercGuestDialog> {
  LanercGuestChallenge? _challenge;
  int? _selected;
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _challenge = null;
      _selected = null;
      _error = null;
    });
    try {
      final challenge = await widget.plugin.requestLanercGuestChallenge();
      if (!mounted) return;
      setState(() => _challenge = challenge);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '获取游客验证码失败：${_lanercErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    final challenge = _challenge;
    final selected = _selected;
    if (challenge == null || selected == null || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.plugin.submitLanercGuestChallenge(
        challengeId: challenge.challengeId,
        selected: selected,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '验证失败：${_lanercErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final challenge = _challenge;
    return AlertDialog(
      title: const Text('Lanerc 游客验证'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '请查看图片，在下方选择正确答案。验证通过后，Lanerc 剧集可使用游客凭据取流。',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (_loading)
                const SizedBox(
                  height: 160,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (challenge != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ColoredBox(
                    color: colors.surfaceContainerHighest,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: 420,
                        maxHeight: 280,
                      ),
                      child: Image.memory(
                        challenge.imageBytes,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('验证码图片无法显示，请换一张重试'),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (
                      var option = 1;
                      option <= challenge.optionCount;
                      option++
                    )
                      ChoiceChip(
                        label: Text('选项 $option'),
                        selected: _selected == option,
                        onSelected: _submitting
                            ? null
                            : (selected) => setState(
                                () => _selected = selected ? option : null,
                              ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '验证码约 ${challenge.expiresIn} 秒内有效；如已过期请换一张。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _loading || _submitting ? null : _load,
          child: const Text('换一张'),
        ),
        FilledButton(
          onPressed:
              _loading || _submitting || _selected == null || challenge == null
              ? null
              : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('验证'),
        ),
      ],
    );
  }
}

class _AccountResult {
  const _AccountResult({required this.username, required this.password});

  final String username;
  final String password;
}

class _TokenDialog extends StatefulWidget {
  const _TokenDialog({required this.title, required this.initialToken});
  final String title;
  final String initialToken;

  @override
  State<_TokenDialog> createState() => _TokenDialogState();
}

class _TokenDialogState extends State<_TokenDialog> {
  late final TextEditingController _token = TextEditingController(
    text: widget.initialToken,
  );
  bool _obscured = true;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final value = data?.text?.trim() ?? '';
      if (!mounted) return;
      setState(() {
        _token.text = value;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        KazumiDialog.showToast(context: context, message: '读取剪贴板失败');
      }
    }
  }

  void _submit() {
    final value = _token.text
        .trim()
        .replaceFirst(RegExp(r'^[Bb]earer\s+'), '')
        .trim();
    if (value.isEmpty || RegExp(r'\s').hasMatch(value)) {
      setState(() => _error = '请粘贴有效的访问令牌');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _token,
              autofocus: true,
              obscureText: _obscured,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
              decoration: ruleInputDecoration(context, label: '访问令牌').copyWith(
                errorText: _error,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '粘贴令牌',
                      icon: const Icon(Icons.content_paste_rounded, size: 20),
                      onPressed: _paste,
                    ),
                    IconButton(
                      tooltip: _obscured ? '显示令牌' : '隐藏令牌',
                      icon: Icon(
                        _obscured
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _obscured = !_obscured),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '令牌只保存在本机，仅作为该规则的授权请求头发送，不写入规则。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog({
    required this.pluginName,
    required this.initialUsername,
    this.initialPassword = '',
    this.passwordOptional = false,
    this.hasStoredPassword = false,
  });

  final String pluginName;
  final String initialUsername;

  /// When true, the password field may be left empty to keep the stored password.
  final bool passwordOptional;

  /// Whether a password is already stored; when true, the stored password is
  /// prefilled so the user can confirm what is saved.
  final bool hasStoredPassword;

  /// The stored password used for prefilling, or an empty string if none is stored.
  final String initialPassword;

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  late final TextEditingController _username = TextEditingController(
    text: widget.initialUsername,
  );
  late final TextEditingController _password = TextEditingController(
    text: widget.initialPassword,
  );
  String? _error;

  // A stored password is prefilled but hidden by default; it is revealed only
  // when the user taps the visibility icon (which can also be used to confirm
  // it before saving). An empty field with a stored password means "keep the
  // stored password".
  bool _obscured = true;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _pastePassword() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (!mounted) return;
      if (text.isEmpty) {
        KazumiDialog.showToast(context: context, message: '剪贴板为空');
        return;
      }
      setState(() {
        _password.text = text;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        KazumiDialog.showToast(context: context, message: '读取剪贴板失败');
      }
    }
  }

  void _submit() {
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || (password.isEmpty && !widget.passwordOptional)) {
      setState(() => _error = '请填写账号与密码');
      return;
    }
    KazumiDialog.dismiss(
      popWith: _AccountResult(username: username, password: password),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.pluginName),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _username,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: ruleInputDecoration(context, label: '账号'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: _obscured,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration:
                  ruleInputDecoration(
                    context,
                    label: '密码',
                    hint: widget.passwordOptional ? '留空则不修改' : null,
                  ).copyWith(
                    errorText: _error,
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '粘贴密码',
                          icon: const Icon(
                            Icons.content_paste_rounded,
                            size: 20,
                          ),
                          onPressed: _pastePassword,
                        ),
                        IconButton(
                          tooltip: _obscured ? '显示密码' : '隐藏密码',
                          icon: Icon(
                            _obscured
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 20,
                          ),
                          onPressed: () =>
                              setState(() => _obscured = !_obscured),
                        ),
                      ],
                    ),
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              '账号保存在本机，只发送给该规则的登录接口。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => KazumiDialog.dismiss(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
