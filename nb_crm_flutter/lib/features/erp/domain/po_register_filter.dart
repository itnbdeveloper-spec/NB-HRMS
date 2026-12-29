import 'purchase_models.dart';

enum PoSearchScope { all, material, poNumber, vendor, project }

enum PoGroupBy { date, project, vendor, category }

const kPoUncategorized = '__UNCATEGORIZED__';

class PoRegisterFilter {
  const PoRegisterFilter({
    this.query = '',
    this.scope = PoSearchScope.all,
    this.categoryCode,
    this.projectKey,
    this.vendor,
    this.status,
    this.ongoingOnly = false,
    this.from,
    this.to,
  });

  final String query;
  final PoSearchScope scope;
  final String? categoryCode;
  final String? projectKey;
  final String? vendor;
  final String? status;
  final bool ongoingOnly;
  final DateTime? from;
  final DateTime? to;

  List<String> get terms =>
      query.toLowerCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

  bool get isActive =>
      terms.isNotEmpty ||
      categoryCode != null ||
      projectKey != null ||
      vendor != null ||
      status != null ||
      ongoingOnly ||
      from != null ||
      to != null;

  static String? projectKeyOf(ErpPoRegisterItem po) {
    final id = po.projectId?.trim();
    if (id != null && id.isNotEmpty) return id;
    final name = po.projectName?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  static String categoryKeyOf(ErpPoRegisterLine line) {
    final c = line.categoryCode?.trim();
    return c == null || c.isEmpty ? kPoUncategorized : c;
  }

  static String categoryLabelOf(ErpPoRegisterLine line) {
    if (categoryKeyOf(line) == kPoUncategorized) return 'Uncategorized';
    final n = line.categoryName?.trim();
    return n == null || n.isEmpty ? line.categoryCode!.replaceAll('_', ' ') : n;
  }

  static String vendorKeyOf(ErpPoRegisterItem po) => (po.vendorName ?? '').trim();

  static DateTime? dateOf(ErpPoRegisterItem po) {
    final d = po.orderDate ?? po.createdAt;
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  bool matches(ErpPoRegisterItem po) {
    if (projectKey != null && projectKeyOf(po) != projectKey) return false;
    if (vendor != null && vendorKeyOf(po).toLowerCase() != vendor!.toLowerCase()) return false;
    if (status != null && (po.status ?? '').toUpperCase() != status) return false;
    if (ongoingOnly && !po.isOngoingProject) return false;
    if (categoryCode != null && !po.lines.any((l) => categoryKeyOf(l) == categoryCode)) {
      return false;
    }
    if (from != null || to != null) {
      final d = dateOf(po);
      if (d == null) return false;
      if (from != null && d.isBefore(DateTime(from!.year, from!.month, from!.day))) return false;
      if (to != null && d.isAfter(DateTime(to!.year, to!.month, to!.day))) return false;
    }

    final t = terms;
    if (t.isEmpty) return true;

    if (scope == PoSearchScope.material) {
      // All words must describe the same material line.
      return po.lines.any((l) {
        if (categoryCode != null && categoryKeyOf(l) != categoryCode) return false;
        final text = l.searchText;
        return t.every(text.contains);
      });
    }

    final haystack = switch (scope) {
      PoSearchScope.poNumber => [po.poNumber, po.prNumber, po.fileName],
      PoSearchScope.vendor => [po.vendorName],
      PoSearchScope.project => [po.projectName],
      _ => [
          po.poNumber,
          po.prNumber,
          po.vendorName,
          po.projectName,
          po.status,
          po.remarks,
          po.fileName,
          ...po.lines.map((l) => l.searchText),
        ],
    }
        .whereType<String>()
        .join(' ')
        .toLowerCase();
    return t.every(haystack.contains);
  }

  /// Lines relevant to the current material search / category filter.
  List<ErpPoRegisterLine> matchedLines(ErpPoRegisterItem po) {
    final t = terms;
    final materialSearch = t.isNotEmpty && (scope == PoSearchScope.all || scope == PoSearchScope.material);
    if (categoryCode == null && !materialSearch) return const [];

    var lines = po.lines;
    if (categoryCode != null) {
      lines = lines.where((l) => categoryKeyOf(l) == categoryCode).toList();
    }
    if (!materialSearch) return lines;

    final hits = lines.where((l) {
      final text = l.searchText;
      return scope == PoSearchScope.material ? t.every(text.contains) : t.any(text.contains);
    }).toList();
    if (hits.isEmpty && categoryCode != null) return lines;
    return hits;
  }

  List<ErpPoRegisterItem> apply(Iterable<ErpPoRegisterItem> items) =>
      isActive ? items.where(matches).toList() : items.toList();
}

class PoRegisterGroup {
  PoRegisterGroup(this.label, this.items);
  final String label;
  final List<ErpPoRegisterItem> items;

  double get total => items.fold(0, (s, p) => s + (p.totalAmount ?? 0));
}

List<PoRegisterGroup> groupPoRegister(
  List<ErpPoRegisterItem> items,
  PoGroupBy by, {
  PoRegisterFilter? filter,
}) {
  final map = <String, PoRegisterGroup>{};
  void add(String key, String label, ErpPoRegisterItem po) {
    map.putIfAbsent(key, () => PoRegisterGroup(label, [])).items.add(po);
  }

  for (final po in items) {
    switch (by) {
      case PoGroupBy.project:
        final key = PoRegisterFilter.projectKeyOf(po);
        add(key ?? '', (po.projectName ?? '').trim().isEmpty ? 'No project' : po.projectName!.trim(), po);
      case PoGroupBy.vendor:
        final v = PoRegisterFilter.vendorKeyOf(po);
        add(v.toLowerCase(), v.isEmpty ? 'No vendor' : v, po);
      case PoGroupBy.category:
        final seen = <String>{};
        if (po.lines.isEmpty) add('', 'No material lines', po);
        final matched = filter?.matchedLines(po) ?? const <ErpPoRegisterLine>[];
        for (final l in matched.isNotEmpty ? matched : po.lines) {
          final key = PoRegisterFilter.categoryKeyOf(l);
          if (seen.add(key)) add(key, PoRegisterFilter.categoryLabelOf(l), po);
        }
      case PoGroupBy.date:
        add('all', 'All', po);
    }
  }
  return map.values.toList()
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
}
