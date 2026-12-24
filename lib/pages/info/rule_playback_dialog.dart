import 'package:flutter/material.dart';

import 'package:kazumi/bean/card/rule_card.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';

class RulePlaybackDialogResult {
  const RulePlaybackDialogResult.play(this.result)
    : chooseAnotherSource = false;

  const RulePlaybackDialogResult.chooseAnotherSource()
    : result = null,
      chooseAnotherSource = true;

  final SearchItem? result;
  final bool chooseAnotherSource;
}

/// 默认规则返回多个搜索结果时的 Material 3 单选弹窗。
///
/// 弹窗只负责选择；取得播放列表和写入记忆由调用方在用户确认后进行。
class RulePlaybackChoiceDialog extends StatefulWidget {
  const RulePlaybackChoiceDialog({
    super.key,
    required this.ruleName,
    required this.keyword,
    required this.results,
    required this.exactResultIndexes,
  });

  final String ruleName;
  final String keyword;
  final List<SearchItem> results;
  final Set<int> exactResultIndexes;

  @override
  State<RulePlaybackChoiceDialog> createState() =>
      _RulePlaybackChoiceDialogState();
}

class _RulePlaybackChoiceDialogState extends State<RulePlaybackChoiceDialog> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final buttonStyle = StateActionButton.styleOf(context);

    return AlertDialog(
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: colors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      scrollable: true,
      iconPadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      icon: Center(
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(
            Icons.playlist_play_rounded,
            color: colors.onPrimaryContainer,
            size: 30,
          ),
        ),
      ),
      titlePadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      title: const Text('选择要播放的番剧', textAlign: TextAlign.center),
      titleTextStyle: theme.textTheme.headlineSmall?.copyWith(
        color: colors.onSurface,
        fontWeight: FontWeight.w600,
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      content: SizedBox(
        width: 392,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.ruleName} 搜索「${widget.keyword}」得到 '
              '${widget.results.length} 个结果，请选择实际要播放的番剧。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            RadioGroup<int>(
              groupValue: _selectedIndex,
              onChanged: (value) {
                if (value != null) setState(() => _selectedIndex = value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (
                    var index = 0;
                    index < widget.results.length;
                    index++
                  ) ...[
                    if (index > 0) const SizedBox(height: 4),
                    RadioListTile<int>(
                      value: index,
                      selected: _selectedIndex == index,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      title: Text(
                        widget.results[index].name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      secondary: widget.exactResultIndexes.contains(index)
                          ? RuleTag(
                              label: '同名',
                              background: colors.primaryContainer,
                              foreground: colors.onPrimaryContainer,
                            )
                          : null,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextButton(
          style: buttonStyle,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          style: buttonStyle,
          onPressed: () => Navigator.of(
            context,
          ).pop(const RulePlaybackDialogResult.chooseAnotherSource()),
          child: const Text('其他来源'),
        ),
        FilledButton(
          style: buttonStyle,
          onPressed: _selectedIndex == null
              ? null
              : () => Navigator.of(context).pop(
                  RulePlaybackDialogResult.play(
                    widget.results[_selectedIndex!],
                  ),
                ),
          child: const Text('播放'),
        ),
      ],
    );
  }
}
