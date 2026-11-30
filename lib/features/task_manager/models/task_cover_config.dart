/// Cover configuration is intentionally stored outside the task record so a
/// user image can be replaced/removed without touching task metadata.
class TaskCoverConfig {
  static const modeAuto = 'auto';
  static const modeCustom = 'custom';
  static const modeStyle = 'style';

  final String taskId;

  /// auto = deterministic category/title art, style = user-picked local style,
  /// custom = user-uploaded image at [imagePath].
  String mode;
  String? imagePath;

  /// Optional style key from `TaskCoverService.stylesFor`.
  String? styleKey;
  DateTime updatedAt;

  TaskCoverConfig({
    required this.taskId,
    this.mode = modeAuto,
    this.imagePath,
    this.styleKey,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  bool get hasCustomImage =>
      mode == modeCustom && imagePath != null && imagePath!.isNotEmpty;

  Map<String, dynamic> toMap() => {
    'taskId': taskId,
    'mode': mode,
    'imagePath': imagePath,
    'styleKey': styleKey,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory TaskCoverConfig.fromMap(dynamic src) {
    final m = src is Map ? src : const <String, dynamic>{};
    return TaskCoverConfig(
      taskId: (m['taskId'] as String?) ?? '',
      mode: (m['mode'] as String?) ?? modeAuto,
      imagePath: m['imagePath'] as String?,
      styleKey: m['styleKey'] as String?,
      updatedAt:
          DateTime.tryParse((m['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }

  factory TaskCoverConfig.blank(String taskId) =>
      TaskCoverConfig(taskId: taskId);
}
