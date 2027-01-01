import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/admin_sms_repository.dart';

class AdminSmsSettingsScreen extends StatefulWidget {
  const AdminSmsSettingsScreen({super.key});

  @override
  State<AdminSmsSettingsScreen> createState() => _AdminSmsSettingsScreenState();
}

class _AdminSmsSettingsScreenState extends State<AdminSmsSettingsScreen> {
  late final AdminSmsRepository _repo;
  bool _loading = true;
  bool _saving = false;
  bool _enabled = false;
  bool _hasAuthKey = false;
  bool _sendVisitorCheckIn = true;
  bool _sendVisitorSchedule = true;
  int _limit = 0;
  int _used = 0;
  int _remaining = 0;
  int _percentUsed = 0;
  String _alertLevel = 'OK';
  String? _error;

  final _authKeyCtrl = TextEditingController();
  final _senderIdCtrl = TextEditingController(text: 'NBCRIS');
  final _limitCtrl = TextEditingController(text: '5000');
  final _thresholdCtrl = TextEditingController(text: '80');
  final _alertEmailsCtrl = TextEditingController();
  final _entryTemplateCtrl = TextEditingController();
  final _defaultTemplateCtrl = TextEditingController();
  final _checkInMessageCtrl = TextEditingController();
  final _scheduleMessageCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _repo = AdminSmsRepository(dioClient: context.read<DioClient>());
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _authKeyCtrl.dispose();
    _senderIdCtrl.dispose();
    _limitCtrl.dispose();
    _thresholdCtrl.dispose();
    _alertEmailsCtrl.dispose();
    _entryTemplateCtrl.dispose();
    _defaultTemplateCtrl.dispose();
    _checkInMessageCtrl.dispose();
    _scheduleMessageCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cfg = await _repo.getConfig();
      Map<String, dynamic> visitorTpl = const {};
      try {
        visitorTpl = await _repo.getVisitorMessageTemplates();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _loading = false;
        _enabled = cfg['enabled'] == true;
        _hasAuthKey = cfg['hasAuthKey'] == true;
        _limit = (cfg['limit'] as num?)?.toInt() ?? 0;
        _used = (cfg['used'] as num?)?.toInt() ?? 0;
        _remaining = (cfg['remaining'] as num?)?.toInt() ?? 0;
        _percentUsed = (cfg['percentUsed'] as num?)?.toInt() ?? 0;
        _alertLevel = (cfg['alertLevel'] ?? 'OK').toString();
        _authKeyCtrl.text = (cfg['authKeyMasked'] ?? '').toString();
        _senderIdCtrl.text = (cfg['senderId'] ?? 'NBCRIS').toString();
        _limitCtrl.text = '$_limit';
        _thresholdCtrl.text = '${(cfg['alertThresholdPercent'] as num?)?.toInt() ?? 80}';
        _alertEmailsCtrl.text = (cfg['alertEmails'] ?? '').toString();
        _entryTemplateCtrl.text = (cfg['entryCodeTemplateId'] ?? '').toString();
        _defaultTemplateCtrl.text = (cfg['defaultTemplateId'] ?? '').toString();
        final sendOn = cfg['sendOn'];
        if (sendOn is Map) {
          _sendVisitorCheckIn = sendOn['visitorCheckIn'] != false;
          _sendVisitorSchedule = sendOn['visitorSchedule'] != false;
        }
        final visitorCheckIn = (visitorTpl['smsCheckInTemplate'] ?? '').toString().trim();
        final visitorSchedule = (visitorTpl['smsScheduleTemplate'] ?? '').toString().trim();
        _checkInMessageCtrl.text =
            visitorCheckIn.isNotEmpty ? visitorCheckIn : (cfg['visitorCheckInMessage'] ?? '').toString();
        _scheduleMessageCtrl.text =
            visitorSchedule.isNotEmpty ? visitorSchedule : (cfg['visitorScheduleMessage'] ?? '').toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _save({int? resetUsed}) async {
    setState(() => _saving = true);
    try {
      final cfg = await _repo.updateConfig({
        'enabled': _enabled,
        if (_authKeyCtrl.text.trim().isNotEmpty && !_authKeyCtrl.text.contains('***'))
          'authKey': _authKeyCtrl.text.trim(),
        'senderId': _senderIdCtrl.text.trim(),
        'limit': int.tryParse(_limitCtrl.text.trim()) ?? _limit,
        'alertThresholdPercent': int.tryParse(_thresholdCtrl.text.trim()) ?? 80,
        'alertEmails': _alertEmailsCtrl.text.trim(),
        'entryCodeTemplateId': _entryTemplateCtrl.text.trim(),
        'defaultTemplateId': _defaultTemplateCtrl.text.trim(),
        'sendOn': {
          'visitorCheckIn': _sendVisitorCheckIn,
          'visitorSchedule': _sendVisitorSchedule,
          'preSalesLead': false,
          'crmAutomation': false,
        },
        'visitorCheckInMessage': _checkInMessageCtrl.text.trim(),
        'visitorScheduleMessage': _scheduleMessageCtrl.text.trim(),
        if (resetUsed != null) 'used': resetUsed,
      });
      try {
        await _repo.updateVisitorSmsTemplates(
          smsCheckInTemplate: _checkInMessageCtrl.text.trim(),
          smsScheduleTemplate: _scheduleMessageCtrl.text.trim(),
        );
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _saving = false;
        _hasAuthKey = cfg['hasAuthKey'] == true;
        _limit = (cfg['limit'] as num?)?.toInt() ?? 0;
        _used = (cfg['used'] as num?)?.toInt() ?? 0;
        _remaining = (cfg['remaining'] as num?)?.toInt() ?? 0;
        _percentUsed = (cfg['percentUsed'] as num?)?.toInt() ?? 0;
        _alertLevel = (cfg['alertLevel'] ?? 'OK').toString();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(resetUsed == 0 ? 'SMS usage counter reset' : 'MSG91 settings saved')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textMuted = isDark ? Colors.white70 : const Color(0xFF64748B);
    const primaryColor = Color(0xFFC5A059);

    if (!Permissions.isAdmin(auth.user?.role) &&
        !Permissions.isItAdmin(auth.user?.role, auth.user?.username)) {
      return Scaffold(
        appBar: AppBar(leading: const AppBackButton(), title: const Text('MSG91 SMS')),
        body: const Center(child: Text('You do not have access to MSG91 settings.')),
      );
    }

    final badgeColor = _alertLevel == 'EXHAUSTED'
        ? Colors.red
        : (_alertLevel == 'CRITICAL'
            ? Colors.deepOrange
            : (_alertLevel == 'WARNING' ? Colors.amber : Colors.green));
    final progress = _limit > 0 ? (_used / _limit).clamp(0.0, 1.0) : 0.0;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        leading: const AppBackButton(),
        title: Text(
          'MSG91 SMS',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white : const Color(0xFF212F3D),
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.sms_outlined, color: primaryColor, size: 22),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'MSG91 SMS',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: badgeColor.withValues(alpha: 0.45)),
                                ),
                                child: Text(
                                  _limit > 0
                                      ? '$_alertLevel ($_percentUsed%)'
                                      : (_hasAuthKey ? 'UNLIMITED' : 'NOT CONFIGURED'),
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: badgeColor),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Switch(
                                value: _enabled,
                                onChanged: (v) => setState(() => _enabled = v),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Choose when MSG91 sends SMS. Visitor Desk uses these messages. CRM continues to send through BotBiz WhatsApp.',
                            style: TextStyle(fontSize: 12, color: textMuted, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 12),
                          if (_limit > 0) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 8,
                                backgroundColor: borderColor,
                                color: badgeColor,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Used: $_used / $_limit SMS segments  •  Remaining: $_remaining',
                              style: TextStyle(fontSize: 12, color: textMuted, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 14),
                          ],
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              SizedBox(
                                width: 260,
                                child: TextField(
                                  controller: _authKeyCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'MSG91 Auth Key',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 160,
                                child: TextField(
                                  controller: _senderIdCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'DLT Sender ID',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 150,
                                child: TextField(
                                  controller: _limitCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'SMS Limit',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 160,
                                child: TextField(
                                  controller: _thresholdCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Alert Threshold %',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 260,
                                child: TextField(
                                  controller: _alertEmailsCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Alert Emails (comma-separated)',
                                    hintText: 'admin@company.com',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 240,
                                child: TextField(
                                  controller: _entryTemplateCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Visitor Entry Code Template ID',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 240,
                                child: TextField(
                                  controller: _defaultTemplateCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Visitor Check-in Template ID',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'When to use MSG91',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Visitor Desk — new visit check-in'),
                            subtitle: const Text('Send when a visitor is checked in at the desk'),
                            value: _sendVisitorCheckIn,
                            onChanged: (v) => setState(() => _sendVisitorCheckIn = v),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Visitor Desk — scheduled visit / entry code'),
                            subtitle: const Text('Send when a visit is scheduled from Visitor Desk'),
                            value: _sendVisitorSchedule,
                            onChanged: (v) => setState(() => _sendVisitorSchedule = v),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'MSG91 message format',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'These formats are also editable on Visitor Desk. Placeholders: {{visitorName}}, {{buildingName}}, {{gateName}}, {{hostName}}, {{purpose}}, {{passNumber}}, {{entryCode}}, {{scheduledTime}}',
                            style: TextStyle(fontSize: 12, color: textMuted),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _checkInMessageCtrl,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              labelText: 'Check-in SMS message',
                              alignLabelWithHint: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _scheduleMessageCtrl,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              labelText: 'Scheduled visit SMS message',
                              alignLabelWithHint: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              ElevatedButton.icon(
                                onPressed: _saving ? null : () => _save(),
                                icon: const Icon(Icons.save_outlined, size: 16),
                                label: Text(_saving ? 'Saving...' : 'Save MSG91 Settings'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _saving ? null : () => _save(resetUsed: 0),
                                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                                label: const Text('Reset Usage (On Recharge)'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}
