import 'package:flutter/material.dart';

import 'package:kazumi/bean/settings/settings_large_app_bar.dart';
import 'package:kazumi/bean/settings/smooth_stepped_slider.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';

enum _TileKind { plain, toggle, radio }

class SettingsListPage extends StatelessWidget {
  const SettingsListPage({
    super.key,
    required this.title,
    required this.sections,
    this.subtitle,
    this.onReset,
    this.floatingActionButton,
  });

  final String title;
  final String? subtitle;
  final List<Widget> sections;
  final VoidCallback? onReset;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: CustomScrollView(slivers: [
          SettingsLargeAppBar(title: title, subtitle: subtitle, actions: [
            if (onReset != null)
              IconButton(
                icon: const Icon(Icons.settings_backup_restore_rounded),
                tooltip: '恢复默认',
                onPressed: onReset,
              ),
          ]),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            sliver: SliverList.separated(
              itemCount: sections.length,
              separatorBuilder: (_, _) => const SizedBox(height: 24),
              itemBuilder: (context, index) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: sections[index],
                ),
              ),
            ),
          ),
        ]),
        floatingActionButton: floatingActionButton,
      );
}

class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.tiles,
    this.title,
    this.bottomInfo,
  });

  final List<Widget> tiles;
  final Widget? title;
  final Widget? bottomInfo;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SectionHeader(title: title!),
          ),
        SplitListGroup(children: tiles),
        if (bottomInfo != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: DefaultTextStyle.merge(
              style: textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
              child: bottomInfo!,
            ),
          ),
      ],
    );
  }
}

class SettingsRadioSection<T> extends StatelessWidget {
  const SettingsRadioSection({
    super.key,
    required this.groupValue,
    required this.onChanged,
    required this.tiles,
    this.title,
    this.bottomInfo,
  });

  final T? groupValue;
  final ValueChanged<T?> onChanged;
  final List<Widget> tiles;
  final Widget? title;
  final Widget? bottomInfo;

  @override
  Widget build(BuildContext context) {
    return RadioGroup<T>(
      groupValue: groupValue,
      onChanged: onChanged,
      child: SettingsSection(
        title: title,
        tiles: tiles,
        bottomInfo: bottomInfo,
      ),
    );
  }
}

Color _disabledOn(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38);

class SettingsTileFrame extends StatelessWidget {
  const SettingsTileFrame({
    super.key,
    required this.child,
    this.twoLine = false,
  });

  final Widget child;
  final bool twoLine;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(minHeight: twoLine ? 72 : 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: child,
        ),
      );
}

class _TileLabel extends StatelessWidget {
  const _TileLabel({
    required this.title,
    this.leading,
    this.description,
    this.enabled = true,
  });

  final Widget title;
  final IconData? leading;
  final Widget? description;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final disabled = enabled ? null : _disabledOn(context);

    return Row(
      children: [
        if (leading != null) ...[
          Icon(leading, size: 24, color: disabled ?? colorScheme.onSurfaceVariant),
          const SizedBox(width: 16),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DefaultTextStyle.merge(
                style: textTheme.bodyLarge
                    ?.copyWith(color: disabled ?? colorScheme.onSurface),
                child: title,
              ),
              if (description != null)
                DefaultTextStyle.merge(
                  style: textTheme.bodyMedium?.copyWith(
                      color: disabled ?? colorScheme.onSurfaceVariant),
                  child: description!,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TileValue extends StatelessWidget {
  const _TileValue({required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: enabled
              ? Theme.of(context).colorScheme.onSurfaceVariant
              : _disabledOn(context),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        child: child,
      );
}

class SettingsCategoryTile extends StatelessWidget {
  const SettingsCategoryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.description,
    this.external = false,
  });

  final IconData icon;
  final String title;
  final String? description;
  final bool external;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      statesController: SplitListRow.statesOf(context),
      child: SettingsTileFrame(
        twoLine: description != null,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 18,
                color: colorScheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _TileLabel(
                title: Text(title),
                description: description == null
                    ? null
                    : Text(
                        description!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 24,
              child: Icon(
                external
                    ? Icons.open_in_new_rounded
                    : Icons.chevron_right_rounded,
                size: external ? 20 : 24,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsSliderTile extends StatelessWidget {
  const SettingsSliderTile({
    super.key,
    required this.title,
    required this.value,
    required this.valueLabel,
    this.valueLabelWidthReference,
    this.onValueLabelTap,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeEnd,
    this.divisions,
    this.smoothSteps = false,
    this.leading,
    this.description,
  });

  final Widget title;
  final IconData? leading;
  final Widget? description;
  final String valueLabel;
  final String? valueLabelWidthReference;
  final VoidCallback? onValueLabelTap;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final bool smoothSteps;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final labelStyle = textTheme.labelMedium?.copyWith(
      color: colorScheme.onSecondaryContainer,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    double? labelWidth;
    final reference = valueLabelWidthReference;
    if (reference != null) {
      final painter = TextPainter(
        text: TextSpan(
          text: reference,
          style: DefaultTextStyle.of(context).style.merge(labelStyle),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout();
      labelWidth = painter.width.ceilToDouble();
      painter.dispose();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _TileLabel(
                  title: title,
                  leading: leading,
                  description: description,
                ),
              ),
              const SizedBox(width: 12),
              Material(
                color: colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  onTap: onValueLabelTap,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: SizedBox(
                      width: labelWidth,
                      child: Text(
                        valueLabel,
                        textAlign: labelWidth == null ? null : TextAlign.center,
                        style: labelStyle,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (smoothSteps && divisions != null)
            SmoothSteppedSlider(
              value: value,
              min: min,
              max: max,
              divisions: divisions!,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            )
          else
            Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              showValueIndicator: ShowValueIndicator.never,
              padding: EdgeInsets.zero,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
        ],
      ),
    );
  }
}

class SettingsTile<T> extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.title,
    this.leading,
    this.description,
    this.trailing,
    this.value,
    this.onPressed,
    this.enabled = true,
  })  : _kind = _TileKind.plain,
        onToggle = null,
        initialValue = null,
        radioValue = null;

  /// Row taps pass null to [onToggle]; switch gestures pass the new value.
  const SettingsTile.switchTile({
    super.key,
    required this.title,
    required this.initialValue,
    required this.onToggle,
    this.leading,
    this.description,
    this.enabled = true,
  })  : _kind = _TileKind.toggle,
        trailing = null,
        value = null,
        onPressed = null,
        radioValue = null;

  const SettingsTile.radioTile({
    super.key,
    required this.title,
    required T this.radioValue,
    this.leading,
    this.description,
    this.enabled = true,
  })  : _kind = _TileKind.radio,
        trailing = null,
        value = null,
        onPressed = null,
        onToggle = null,
        initialValue = null;

  final Widget title;

  final IconData? leading;
  final Widget? description;
  final Widget? trailing;
  final Widget? value;
  final void Function(BuildContext context)? onPressed;
  final void Function(bool? value)? onToggle;
  final bool? initialValue;
  final T? radioValue;
  final bool enabled;
  final _TileKind _kind;

  VoidCallback? _tapHandler(BuildContext context) {
    if (!enabled) {
      return null;
    }
    switch (_kind) {
      case _TileKind.plain:
        return onPressed == null ? null : () => onPressed!(context);
      case _TileKind.toggle:
        return onToggle == null ? null : () => onToggle!(null);
      case _TileKind.radio:
        final registry = RadioGroup.maybeOf<T>(context);
        return registry == null ? null : () => registry.onChanged(radioValue);
    }
  }

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: _tapHandler(context),
        statesController: SplitListRow.statesOf(context),
        child: SettingsTileFrame(
          twoLine: description != null,
          child: Row(
            children: [
              if (leading != null) ...[
                Icon(
                  leading,
                  size: 24,
                  color: enabled
                      ? Theme.of(context).colorScheme.onSurfaceVariant
                      : _disabledOn(context),
                ),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: _TileLabel(
                  title: title,
                  description: description,
                  enabled: enabled,
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 12),
                _TileValue(enabled: enabled, child: value!),
              ],
              if (trailing != null) ...[
                SizedBox(width: value == null ? 12 : 4),
                IconTheme.merge(
                  data: IconThemeData(
                    color: enabled
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : _disabledOn(context),
                  ),
                  child: trailing!,
                ),
              ],
              if (_kind == _TileKind.toggle) ...[
                const SizedBox(width: 12),
                Switch(
                  value: initialValue ?? false,
                  padding: EdgeInsets.zero,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: enabled ? onToggle : null,
                ),
              ],
              if (_kind == _TileKind.radio) ...[
                const SizedBox(width: 12),
                SizedBox.square(
                  dimension: 20,
                  child: Radio<T>(value: radioValue as T, enabled: enabled),
                ),
              ],
            ],
          ),
        ),
      );
}
