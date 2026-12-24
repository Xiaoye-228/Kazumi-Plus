/// WebDAV 双向合并时，同一对象发生冲突的裁决方式。
enum WebDavSyncPriority {
  localFirst(0, '以本机为准'),
  cloudFirst(1, '以云端为准'),
  timeFirst(2, '保留最近更新');

  const WebDavSyncPriority(this.value, this.label);

  final int value;
  final String label;

  static WebDavSyncPriority fromValue(int value) {
    return WebDavSyncPriority.values.firstWhere(
      (item) => item.value == value,
      orElse: () => WebDavSyncPriority.timeFirst,
    );
  }
}
