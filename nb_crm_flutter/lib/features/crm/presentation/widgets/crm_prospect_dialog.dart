import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';

const crmProspectOptions = ['COLD', 'WARM', 'HOT'];

String crmProspectLabel(String? value) {
  switch ((value ?? '').toUpperCase()) {
    case 'HOT':
      return 'Hot';
    case 'WARM':
      return 'Warm';
    case 'COLD':
      return 'Cold';
    default:
      return 'Not set';
  }
}

Color crmProspectColor(String? value) {
  switch ((value ?? '').toUpperCase()) {
    case 'HOT':
      return const Color(0xFFDC2626);
    case 'WARM':
      return const Color(0xFFD97706);
    case 'COLD':
      return const Color(0xFF2563EB);
    default:
      return const Color(0xFF64748B);
  }
}

bool crmProspectMatches(String? prospect, String filter) {
  final selected = filter.trim().toUpperCase();
  if (selected.isEmpty || selected == 'ALL') return true;
  final value = (prospect ?? '').trim().toUpperCase();
  if (selected == 'UNSET') {
    return value != 'HOT' && value != 'WARM' && value != 'COLD';
  }
  return value == selected;
}

class CrmProspectFilterBar extends StatelessWidget {
  const CrmProspectFilterBar({
    super.key,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    const options = [
      ('ALL', 'All prospects'),
      ('HOT', 'Hot'),
      ('WARM', 'Warm'),
      ('COLD', 'Cold'),
      ('UNSET', 'Not set'),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final option in options)
          FilterChip(
            selected: value == option.$1,
            label: Text(
              option.$2,
              style: TextStyle(
                fontSize: compact ? 11 : 12,
                fontWeight: value == option.$1 ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            avatar: option.$1 == 'ALL'
                ? null
                : CircleAvatar(
                    radius: 5,
                    backgroundColor: crmProspectColor(option.$1 == 'UNSET' ? null : option.$1),
                  ),
            selectedColor: crmProspectColor(option.$1 == 'UNSET' ? null : option.$1).withValues(alpha: 0.18),
            checkmarkColor: crmProspectColor(option.$1 == 'UNSET' ? null : option.$1),
            visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
            onSelected: (_) => onChanged(option.$1),
          ),
      ],
    );
  }
}

/// Required Cold / Warm / Hot picker used after a call and on every status update.
Future<String?> showCrmProspectDialog(
  BuildContext context, {
  String? current,
  String title = 'Prospect',
  String subtitle = 'Select Cold, Warm, or Hot. This is asked every time.',
}) {
  String selected = crmProspectOptions.contains((current ?? '').toUpperCase())
      ? current!.toUpperCase()
      : 'WARM';

  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDlg) {
          return AlertDialog(
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subtitle, style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  children: crmProspectOptions.map((opt) {
                    final selectedNow = selected == opt;
                    return ChoiceChip(
                      label: Text(crmProspectLabel(opt)),
                      selected: selectedNow,
                      selectedColor: crmProspectColor(opt).withValues(alpha: 0.2),
                      onSelected: (_) => setDlg(() => selected = opt),
                    );
                  }).toList(),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, selected),
                child: const Text('Save'),
              ),
            ],
          );
        },
      );
    },
  );
}

Widget buildCrmProspectField({
  required String? value,
  required ValueChanged<String> onChanged,
}) {
  final selected = crmProspectOptions.contains((value ?? '').toUpperCase())
      ? value!.toUpperCase()
      : null;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Prospect *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        children: crmProspectOptions.map((opt) {
          return ChoiceChip(
            label: Text(crmProspectLabel(opt)),
            selected: selected == opt,
            selectedColor: crmProspectColor(opt).withValues(alpha: 0.2),
            onSelected: (_) => onChanged(opt),
          );
        }).toList(),
      ),
    ],
  );
}

class CrmProspectEditor extends StatefulWidget {
  const CrmProspectEditor({
    super.key,
    required this.lead,
    required this.value,
    required this.onChanged,
    this.showHistory = true,
  });

  final CrmLead lead;
  final String? value;
  final ValueChanged<String> onChanged;
  final bool showHistory;

  @override
  State<CrmProspectEditor> createState() => _CrmProspectEditorState();
}

class _CrmProspectEditorState extends State<CrmProspectEditor> {
  List<Map<String, dynamic>> _history = const [];
  bool _loadingHistory = false;

  @override
  void initState() {
    super.initState();
    if (widget.showHistory) _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() => _loadingHistory = true);
    try {
      final rows = await context.read<CrmRepository>().getLeadProspectHistory(widget.lead.id);
      if (mounted) setState(() => _history = rows);
    } catch (_) {
      if (mounted) setState(() => _history = const []);
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildCrmProspectField(
          value: widget.value ?? widget.lead.prospect,
          onChanged: widget.onChanged,
        ),
        if (widget.showHistory) ...[
          const SizedBox(height: 8),
          if (_loadingHistory)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (_history.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(
                'Prospect history (${_history.length})',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              children: _history.take(8).map((row) {
                final prospect = crmProspectLabel(row['prospect']?.toString());
                final source = (row['source'] ?? '').toString();
                final by = (row['changedByName'] ?? '').toString();
                final when = row['createdAt']?.toString() ?? '';
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      [
                        prospect,
                        if (source.isNotEmpty) source,
                        if (by.isNotEmpty) by,
                        if (when.isNotEmpty) when,
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ],
    );
  }
}

Future<String?> requireCrmProspect(
  BuildContext context, {
  CrmLead? lead,
  String source = 'STATUS',
}) async {
  final picked = await showCrmProspectDialog(
    context,
    current: lead?.prospect,
    title: source == 'CALL' ? 'Prospect after call' : 'Prospect',
  );
  if (picked == null || !context.mounted) return null;
  if (lead != null) {
    try {
      await context.read<CrmRepository>().updateLeadProspect(lead.id, picked, source: source);
    } catch (_) {}
  }
  return picked;
}
