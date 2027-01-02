import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';

import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';
import '../bloc/crm_leads_bloc.dart';

bool crmIsRealEstateBudgetColumn({
  required String label,
  required String columnKey,
  required bool isFinserve,
}) {
  if (isFinserve) return false;
  final l = label.toLowerCase().trim();
  final k = columnKey.toLowerCase().replaceAll(' ', '_');
  return l == 'budget' || l == 'budget range' || k == 'budget' || k == 'budget_range';
}

CrmLeadsBloc? _tryLeadsBloc(BuildContext context, {bool listen = false}) {
  try {
    return listen ? context.watch<CrmLeadsBloc>() : context.read<CrmLeadsBloc>();
  } catch (_) {
    return null;
  }
}

class CrmBudgetField extends StatelessWidget {
  const CrmBudgetField({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.ranges,
  });

  final String? value;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final List<String>? ranges;

  @override
  Widget build(BuildContext context) {
    final settings = _tryLeadsBloc(context, listen: true)?.state.settings;
    final ranges = List<String>.from(
      settings?.budgetRanges ?? this.ranges ?? CrmSettings.defaultBudgetRanges,
    );
    final current = (value ?? '').trim();
    if (current.isNotEmpty && !ranges.contains(current)) {
      ranges.insert(0, current);
    }
    final selected = ranges.contains(current) ? current : null;

    return Row(
      children: [
        Expanded(
          child: NbDropdownButtonFormField<String>(
            value: selected,
            isExpanded: true,
            decoration: const InputDecoration(
              hintText: 'Select budget',
              border: OutlineInputBorder(),
            ),
            items: ranges
                .map((opt) => DropdownMenuItem(value: opt, child: Text(opt, overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: enabled
                ? (val) {
                    if (val != null) onChanged(val);
                  }
                : null,
          ),
        ),
        if (enabled) ...[
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Add budget range',
            onPressed: () async {
              final ctrl = TextEditingController();
              final added = await showDialog<String>(
                context: context,
                builder: (dCtx) => AlertDialog(
                  title: const Text('Add budget range'),
                  content: TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'e.g. 3 Cr - 5 Cr',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
                    FilledButton(
                      onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
                      child: const Text('Add'),
                    ),
                  ],
                ),
              );
              ctrl.dispose();
              if (added == null || added.isEmpty || !context.mounted) return;
              try {
                final currentRanges = List<String>.from(
                  _tryLeadsBloc(context)?.state.settings?.budgetRanges ??
                      this.ranges ??
                      CrmSettings.defaultBudgetRanges,
                );
                if (!currentRanges.contains(added)) currentRanges.add(added);
                await context.read<CrmRepository>().updateSettings({
                  'budget_ranges': currentRanges,
                });
                if (context.mounted) {
                  _tryLeadsBloc(context)?.add(const CrmLeadsRefreshRequested());
                }
              } catch (_) {}
              onChanged(added);
            },
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
      ],
    );
  }
}
