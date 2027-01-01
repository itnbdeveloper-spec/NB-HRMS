import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'mobile_input_formatter.dart';

/// Shows an editable dial number with Country Code intelligence before click-to-call.
/// If [phoneChoices] has more than 1 number, lets the user pick via radio buttons.
Future<String?> showClickToCallDialDialog(
  BuildContext context, {
  required String phone,
  String? leadName,
  String? countryCode,
  List<({String label, String phone})>? phoneChoices,
}) async {
  final choices = (phoneChoices != null && phoneChoices.isNotEmpty)
      ? phoneChoices
      : <({String label, String phone})>[
          if (phone.trim().isNotEmpty) (label: 'Primary', phone: phone.trim()),
        ];

  String formatChoice(String raw) {
    final p = parseCountryPhone(raw, countryCode);
    return p.e164.isNotEmpty ? p.e164 : formatClickToCallDialPreview(raw);
  }

  int selectedIndex = 0;
  final initial = choices.isNotEmpty
      ? formatChoice(choices.first.phone)
      : formatChoice(phone);
  final controller = TextEditingController(text: initial);

  final result = await showDialog<String>(
    context: context,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
      final surfaceBg = isDark ? const Color(0xFF1E293B) : Colors.white;

      return StatefulBuilder(
        builder: (context, setState) {
          final currentParsed = parseCountryPhone(controller.text, countryCode);

          return AlertDialog(
            backgroundColor: surfaceBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
            titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    'Initiate Call',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: currentParsed.isDomestic
                        ? (isDark ? const Color(0xFF064E3B) : const Color(0xFFECFDF5))
                        : (isDark ? const Color(0xFF1E3A8A) : const Color(0xFFEFF6FF)),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: currentParsed.isDomestic
                          ? const Color(0xFF10B981).withValues(alpha: 0.3)
                          : const Color(0xFF3B82F6).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    currentParsed.countryLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: currentParsed.isDomestic
                          ? const Color(0xFF059669)
                          : const Color(0xFF2563EB),
                    ),
                  ),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  if (leadName != null && leadName.trim().isNotEmpty) ...[
                    Text(
                      leadName.trim(),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    'Country code and telephony gateway routing are automatically formatted.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: textMuted,
                    ),
                  ),
                  if (choices.length > 1) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Choose number to call (${choices.length})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: SingleChildScrollView(
                        child: RadioGroup<int>(
                          groupValue: selectedIndex,
                          onChanged: (val) {
                            if (val == null) return;
                            setState(() {
                              selectedIndex = val;
                              controller.text = formatChoice(choices[val].phone);
                            });
                          },
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(choices.length, (i) {
                              final c = choices[i];
                              final isSel = selectedIndex == i;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 4),
                                decoration: BoxDecoration(
                                  color: isSel
                                      ? const Color(0xFF16A34A).withValues(alpha: isDark ? 0.16 : 0.08)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isSel
                                        ? const Color(0xFF16A34A).withValues(alpha: 0.5)
                                        : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                                  ),
                                ),
                                child: RadioListTile<int>(
                                  value: i,
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                                  activeColor: const Color(0xFF16A34A),
                                  title: Text(
                                    formatChoice(c.phone),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                  subtitle: Text(
                                    c.label,
                                    style: TextStyle(fontSize: 11, color: textMuted),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s-]')),
                    ],
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Dial Number',
                      hintText: '+91XXXXXXXXXX',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    currentParsed.isDomestic
                        ? 'Indian 10-digit number will be routed via domestic gateway.'
                        : 'International number will be dialed via global trunk.',
                    style: TextStyle(
                      fontSize: 11,
                      color: textMuted,
                    ),
                  ),
                ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'Cancel',
                  style: TextStyle(color: textMuted, fontWeight: FontWeight.w500),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                ),
                onPressed: () {
                  final dial = digitsOnlyPhone(controller.text);
                  if (dial.isEmpty) return;
                  Navigator.pop(ctx, dial);
                },
                child: const Text('Call', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          );
        },
      );
    },
  );
  controller.dispose();
  return result;
}
