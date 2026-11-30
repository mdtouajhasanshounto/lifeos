import '../models/task_category.dart';
import '../models/task_field.dart';
import '../models/task_profile.dart';

/// Result of preparing a category change.
class CategoryChangePlan {
  final TaskCategorySpec target;
  final List<TaskFieldSpec> missingRequired;

  /// Values that belong to the old category and cannot be shown by the new
  /// form. They are preserved in `TaskProfile.legacyFields`, never dropped.
  final Map<String, dynamic> movedToLegacy;

  /// Human-readable names of the extra fields the user must fill before save.
  final List<String> missingLabels;

  const CategoryChangePlan({
    required this.target,
    required this.missingRequired,
    required this.movedToLegacy,
    required this.missingLabels,
  });

  bool get canSave => missingRequired.isEmpty;
  bool get hasLegacy => movedToLegacy.isNotEmpty;
}

/// Category-aware validation and migration.
class TaskCategoryService {
  TaskCategoryService._();

  static Map<String, String> validate(
    String? category,
    Map<String, dynamic> fields,
  ) {
    final spec = TaskCategoryCatalog.resolve(category);
    final errors = <String, String>{};
    for (final field in spec.fields) {
      final value = fields[field.key];
      final text = value?.toString().trim() ?? '';
      if (field.required && text.isEmpty) {
        errors[field.key] = '${field.label} লাগবে';
      }
      if (text.isNotEmpty &&
          (field.type == TaskFieldType.number ||
              field.type == TaskFieldType.duration)) {
        if (double.tryParse(text) == null) {
          errors[field.key] = '${field.label} সংখ্যায় দাও';
        }
      }
    }
    return errors;
  }

  /// Builds the plan for changing [profile] from its stored category to
  /// [newCategory]. A same-category change keeps all values in place.
  static CategoryChangePlan planChange(
    TaskProfile profile,
    String? newCategory,
  ) {
    final target = TaskCategoryCatalog.resolve(newCategory);
    final oldCategory = profile.fieldsCategory;
    final same =
        (oldCategory ?? '').trim().toLowerCase() ==
        target.key.trim().toLowerCase();

    final moved = <String, dynamic>{};
    if (!same) {
      final newKeys = target.fields.map((f) => f.key).toSet();
      profile.fields.forEach((key, value) {
        if (!newKeys.contains(key) &&
            value != null &&
            '$value'.trim().isNotEmpty) {
          moved[key] = value;
        }
      });
    }

    final mergedFields = same
        ? Map<String, dynamic>.from(profile.fields)
        : <String, dynamic>{
            for (final f in target.fields)
              if (profile.fields[f.key] != null) f.key: profile.fields[f.key],
          };

    final errors = validate(target.key, mergedFields);
    final missing = target.fields
        .where((f) => errors.containsKey(f.key))
        .toList();

    // Legacy values are merged, not replaced, so repeated category moves keep
    // every custom value the user ever entered.
    final legacy = <String, dynamic>{...profile.legacyFields, ...moved};

    return CategoryChangePlan(
      target: target,
      missingRequired: missing,
      movedToLegacy: legacy,
      missingLabels: missing.map((f) => f.label).toList(),
    );
  }

  /// Applies a plan while keeping IDs, notes, attachments and completion data.
  static void applyPlan(TaskProfile profile, CategoryChangePlan plan) {
    profile.fieldsCategory = plan.target.key;
    profile.legacyFields = plan.movedToLegacy;
    // Only keep values recognised by the new category.
    final newKeys = plan.target.fields.map((f) => f.key).toSet();
    profile.fields = {
      for (final entry in profile.fields.entries)
        if (newKeys.contains(entry.key)) entry.key: entry.value,
    };
  }

  static bool isFieldMissing(TaskProfile profile, TaskFieldSpec field) {
    if (!field.required) return false;
    return (profile.fields[field.key]?.toString().trim() ?? '').isEmpty;
  }
}
