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
