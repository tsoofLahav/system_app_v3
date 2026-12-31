import '../documents/data/app_file.dart';

/// Distinct exact names across the selected topics.
List<String> uniqueFileNames(Iterable<AppFile> files) {
  final seen = <String>{};
  final out = <String>[];
  for (final file in files) {
    final key = file.name;
    if (key.trim().isEmpty || !seen.add(key)) continue;
    out.add(file.name);
  }
  return out;
}

String? nameForFileId(int? id, Iterable<AppFile> files) {
  if (id == null) return null;
  for (final file in files) {
    if (file.id == id) {
      final name = file.name;
      return name.trim().isEmpty ? null : name;
    }
  }
  return null;
}

String? stepFileName(Map<String, dynamic> step, Iterable<AppFile> files) {
  final stored = step['file_name'] as String? ?? '';
  if (stored.trim().isNotEmpty) return stored;
  return nameForFileId(_asInt(step['file_id']) ?? _firstFileId(step), files);
}

int? _asInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  return int.tryParse('$value');
}

int? _firstFileId(Map<String, dynamic> step) {
  final raw = step['file_ids'];
  if (raw is! List || raw.isEmpty) return null;
  return _asInt(raw.first);
}

/// A template name must identify a single source document.
List<AppFile> uniqueTemplateFiles(List<AppFile> files) {
  final counts = <String, int>{};
  for (final file in files) {
    counts.update(file.name, (n) => n + 1, ifAbsent: () => 1);
  }
  return files
      .where((f) => f.name.trim().isNotEmpty && counts[f.name] == 1)
      .toList();
}
