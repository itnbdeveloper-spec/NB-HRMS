import 'package:flutter/material.dart';

import '../../../lookups/presentation/lookup_dropdown.dart';
import '../../../visitors/domain/visitor_lookup_keys.dart';

bool crmIsMeetingPurposeColumn({
  required String label,
  required String columnKey,
}) {
  final l = label.toLowerCase().trim();
  final k = columnKey.toLowerCase().replaceAll(' ', '_');
  if (l.contains('buying') || k.contains('buying')) return false;
  if (l.contains('loan') || k.contains('loan')) return false;
  return l.contains('purpose') || k.contains('purpose');
}

List<String> get crmVisitorPurposeLabels =>
    kDefaultVisitorPurposes.map((o) => o.label).toList(growable: false);

String crmVisitorPurposeLabel(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return value;
  final upper = value.toUpperCase().replaceAll(' ', '_');
  for (final option in kDefaultVisitorPurposes) {
    if (option.code.toUpperCase() == upper ||
        option.label.toLowerCase() == value.toLowerCase()) {
      return option.label;
    }
  }
  return value.contains('_') ? value.replaceAll('_', ' ') : value;
}

class CrmMeetingPurposeField extends StatelessWidget {
  const CrmMeetingPurposeField({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String? value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final current = crmVisitorPurposeLabel(value ?? '');
    if (!enabled) {
      return InputDecorator(
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: Colors.grey.withValues(alpha: 0.08),
        ),
        child: Text(current.isEmpty ? 'Not specified' : current),
      );
    }
    return lookupLabelDropdown(
      context: context,
      category: kVisitorPurpose,
      label: 'Purpose of Meeting',
      value: current.isEmpty ? null : current,
      fallbackLabels: crmVisitorPurposeLabels,
      constrainWidth: false,
      onChanged: onChanged,
    );
  }
}
