import 'dart:io';
import 'package:flutter/material.dart';
import 'package:kazumi/services/platform/desktop_window_config.dart';

/// 为 macOS 原生窗口按钮在内容上方留出空间。
class EmbeddedNativeControlArea extends StatelessWidget {
  const EmbeddedNativeControlArea({
    super.key,
    required this.child,
    this.requireOffset = true,
  });

  final Widget child;
  final bool requireOffset;

  static double get offset =>
      Platform.isMacOS && DesktopWindowConfig.showWindowButton ? 22 : 0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: requireOffset ? offset : 0),
    child: child,
  );
}
