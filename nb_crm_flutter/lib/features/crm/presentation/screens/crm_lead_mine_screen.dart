import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/widgets/click_to_call_dial_dialog.dart';
import '../../../../core/widgets/mobile_input_formatter.dart';
import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';
import '../../domain/hub_partner_model.dart';
import '../widgets/crm_scope_selector.dart';
import '../widgets/crm_send_whatsapp_dialog.dart';
import '../widgets/crm_prospect_dialog.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/domain/permissions.dart';

class _ChartData {
  final String x;
  final num y;
  _ChartData(this.x, this.y);
}

Color _getStatusColor(CrmStatus status) {
  switch (status) {
    case CrmStatus.notStarted:
      return const Color(0xFF64748B);
    case CrmStatus.assigned:
      return const Color(0xFF6366F1);
    case CrmStatus.cnr:
      return const Color(0xFFF59E0B);
    case CrmStatus.scheduledVisit:
      return const Color(0xFF2563EB);
    case CrmStatus.notInterested:
      return const Color(0xFFEF4444);
    case CrmStatus.siteVisitDone:
      return const Color(0xFF10B981);
    case CrmStatus.followUp:
      return const Color(0xFFD97706);
    case CrmStatus.interested:
      return const Color(0xFF8B5CF6);
    case CrmStatus.proposalSent:
      return const Color(0xFF06B6D4);
    case CrmStatus.bookingConfirmed:
      return const Color(0xFF16A34A);
    case CrmStatus.rejected:
      return const Color(0xFFDC2626);
  }
}

IconData _getStatusIcon(CrmStatus status) {
  switch (status) {
    case CrmStatus.notStarted:
      return Icons.radio_button_unchecked_rounded;
    case CrmStatus.assigned:
      return Icons.assignment_ind_rounded;
    case CrmStatus.cnr:
      return Icons.phone_missed_rounded;
    case CrmStatus.scheduledVisit:
      return Icons.calendar_month_rounded;
    case CrmStatus.notInterested:
      return Icons.cancel_outlined;
    case CrmStatus.siteVisitDone:
      return Icons.where_to_vote_rounded;
    case CrmStatus.followUp:
      return Icons.schedule_rounded;
    case CrmStatus.interested:
      return Icons.thumb_up_alt_rounded;
    case CrmStatus.proposalSent:
      return Icons.description_rounded;
    case CrmStatus.bookingConfirmed:
      return Icons.verified_rounded;
    case CrmStatus.rejected:
      return Icons.block_rounded;
  }
}

class CrmLeadMineScreen extends StatefulWidget {
  const CrmLeadMineScreen({super.key});

  @override
  State<CrmLeadMineScreen> createState() => _CrmLeadMineScreenState();
}

class _CrmLeadMineScreenState extends State<CrmLeadMineScreen> {
  bool _isLoading = true;
  String? _errorMessage;

  // Filter state
  String _searchQuery = '';
  String _binFilter = 'ALL'; // 'ALL', 'ACTIVE', 'BIN'
  String _selectedCampaignId = 'ALL';
  String _selectedStatus = 'ALL';
  String _selectedSource = 'ALL';
  String _selectedProspect = 'ALL';
  int _currentPage = 1;
  int _pageSize = 50;

  // Data
  Map<String, dynamic> _summary = {};
  List<CrmLead> _leads = [];
  int _totalCount = 0;
  List<CrmCampaign> _campaigns = [];
  List<CrmSalesUser> _salesUsers = [];
  final Set<String> _selectedIds = {};

  bool _showCharts = true;
  bool _numberMaskingEnabled = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchCampaigns();
    _fetchSalesUsers();
    _loadNumberMaskingSetting();
    _fetchData();
  }

  Future<void> _loadNumberMaskingSetting() async {
    try {
      final settings = await context.read<CrmRepository>().getSettings();
      if (mounted) setState(() => _numberMaskingEnabled = settings.numberMaskingEnabled);
    } catch (_) {}
  }

  bool _showFullPhoneNumbers() {
    final auth = context.read<AuthBloc>().state;
    return !_numberMaskingEnabled ||
        Permissions.canViewFullPhoneNumbers(auth.permissions, auth.user?.role);
  }

  String _displayPhone(String? phone) =>
      displayCrmPhone(phone, showFull: _showFullPhoneNumbers());

  Future<void> _fetchSalesUsers() async {
    try {
      final list = await context.read<CrmRepository>().getHrmsEmployees();
      if (mounted) {
        setState(() => _salesUsers = list);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchCampaigns() async {
    try {
      final repo = context.read<CrmRepository>();
      final camps = await repo.getCampaigns();
      if (mounted) {
        setState(() => _campaigns = camps);
      }
    } catch (_) {}
  }

  Future<void> _fetchData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final repo = context.read<CrmRepository>();
      final res = await repo.getLeadMineData(
        search: _searchQuery.isEmpty ? null : _searchQuery,
        status: _selectedStatus == 'ALL' ? null : _selectedStatus,
        binStatus: _binFilter,
        campaignId: _selectedCampaignId == 'ALL' ? null : _selectedCampaignId,
        leadSource: _selectedSource == 'ALL' ? null : _selectedSource,
        prospect: _selectedProspect == 'ALL' ? null : _selectedProspect,
        page: _currentPage,
        limit: _pageSize,
      );

      if (mounted) {
        setState(() {
          _summary = res.summary;
          _leads = res.items;
          _totalCount = res.total;
          _selectedIds.removeWhere((id) => !_leads.any((l) => l.id == id));
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception:', '').trim();
          _isLoading = false;
        });
      }
    }
  }

  void _onSearchChanged(String val) {
    _searchQuery = val.trim();
    _currentPage = 1;
    _fetchData();
  }

  void _onBinFilterChanged(String filter) {
    if (_binFilter == filter) return;
    setState(() {
      _binFilter = filter;
      _currentPage = 1;
    });
    _fetchData();
  }

  Future<void> _handleRestoreLead(CrmLead lead) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore Lead'),
        content: Text('Are you sure you want to restore "${lead.name.isNotEmpty ? lead.name : lead.phone}" back to active leads?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
            child: const Text('Restore'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      try {
        final repo = context.read<CrmRepository>();
        await repo.restoreFromBin(lead.id);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Lead restored successfully.'),
              backgroundColor: Color(0xFF16A34A),
            ),
          );
          _fetchData();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to restore: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  void _copyPhone(String phone) {
    final p = phone.trim();
    if (p.isEmpty) return;
    Clipboard.setData(ClipboardData(text: p));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied $p'), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _initiateCall(CrmLead lead) async {
    final dial = await showClickToCallDialDialog(
      context,
      phone: lead.phone,
      leadName: lead.name.isNotEmpty ? lead.name : null,
      countryCode: lead.customFields['countryCode']?.toString() ??
          lead.customFields['CountryCode']?.toString() ??
          lead.customFields['isd']?.toString(),
      phoneChoices: lead.allPhoneNumbers,
    );
    if (dial == null || !mounted) return;
    try {
      final res = await context.read<CrmRepository>().clickToCall(
            lead.id,
            customerNumber: dial,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message']?.toString() ?? 'Initiated call to $dial'),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Call failed: $e'), backgroundColor: Colors.red),
      );
    }
    if (mounted) {
      await requireCrmProspect(context, lead: lead, source: 'CALL');
      if (mounted) _fetchData();
    }
  }

  Future<void> _updateLeadStatus(CrmLead lead, CrmStatus nextStatus) async {
    if (lead.status == nextStatus) return;
    String? prospect;
    if (nextStatus != CrmStatus.notInterested) {
      prospect = await requireCrmProspect(context, lead: lead, source: 'STATUS');
      if (prospect == null || !mounted) return;
    }
    try {
      await context.read<CrmRepository>().updateLeadStatus(
            lead.id,
            status: nextStatus.backendValue,
            prospect: prospect,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Status updated to ${nextStatus.displayName}'),
          backgroundColor: const Color(0xFF16A34A),
          duration: const Duration(seconds: 2),
        ),
      );
      _fetchData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update status: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _handleMoveToBin(CrmLead lead) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Move Lead to Bin'),
        content: Text(
          'Move "${lead.name.isNotEmpty ? lead.name : lead.phone}" to Bin? You can restore it anytime from Lead Mine.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Move to Bin'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await context.read<CrmRepository>().moveToBin(lead.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lead moved to Bin'), backgroundColor: Color(0xFFEA580C)),
      );
      _fetchData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to move to Bin: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _handlePermanentDelete(CrmLead lead) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Permanently?'),
        content: Text(
          'Permanently delete "${lead.name.isNotEmpty ? lead.name : lead.phone}"? This action cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            child: const Text('Delete Forever'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await context.read<CrmRepository>().permanentlyDeleteFromBin(lead.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lead permanently deleted'), backgroundColor: Color(0xFFDC2626)),
      );
      _fetchData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _handleBulkMoveToBin() async {
    final activeIds = _leads
        .where((l) => _selectedIds.contains(l.id) && !l.isDeleted)
        .map((l) => l.id)
        .toList();
    if (activeIds.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Move Selected to Bin'),
        content: Text('Move ${activeIds.length} active lead(s) to Bin?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Move to Bin'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await context.read<CrmRepository>().bulkMoveLeadsToBin(activeIds);
      if (!mounted) return;
      setState(() => _selectedIds.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${activeIds.length} lead(s) moved to Bin')),
      );
      _fetchData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bulk move failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _handleBulkRestore() async {
    final binIds = _leads
        .where((l) => _selectedIds.contains(l.id) && l.isDeleted)
        .map((l) => l.id)
        .toList();
    if (binIds.isEmpty) return;
    try {
      await context.read<CrmRepository>().bulkRestoreFromBin(binIds);
      if (!mounted) return;
      setState(() => _selectedIds.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${binIds.length} lead(s) restored'),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
      _fetchData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bulk restore failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _handleBulkPermanentDelete() async {
    final binIds = _leads
        .where((l) => _selectedIds.contains(l.id) && l.isDeleted)
        .map((l) => l.id)
        .toList();
    if (binIds.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Permanently Delete Selected?'),
        content: Text('Permanently delete ${binIds.length} lead(s) from Bin? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            child: const Text('Delete Forever'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await context.read<CrmRepository>().bulkPermanentlyDeleteFromBin(binIds);
      if (!mounted) return;
      setState(() => _selectedIds.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${binIds.length} lead(s) permanently deleted')),
      );
      _fetchData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bulk delete failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _showFollowUpDialog(CrmLead lead) async {
    DateTime pickedDate = DateTime.now().add(const Duration(days: 1));
    TimeOfDay pickedTime = const TimeOfDay(hour: 11, minute: 0);
    final remarksCtrl = TextEditingController();
    String? selectedProspect = lead.prospect;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final scheduled = DateTime(
            pickedDate.year,
            pickedDate.month,
            pickedDate.day,
            pickedTime.hour,
            pickedTime.minute,
          );
          return AlertDialog(
            title: Text('Schedule Follow-up · ${lead.name.isNotEmpty ? lead.name : lead.phone}'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today_rounded, size: 16),
                        label: Text(DateFormat('dd MMM yyyy').format(pickedDate)),
                        onPressed: saving
                            ? null
                            : () async {
                                final d = await showDatePicker(
                                  context: ctx,
                                  initialDate: pickedDate,
                                  firstDate: DateTime.now().subtract(const Duration(days: 1)),
                                  lastDate: DateTime.now().add(const Duration(days: 365)),
                                );
                                if (d != null) setDlg(() => pickedDate = d);
                              },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.access_time_rounded, size: 16),
                        label: Text(pickedTime.format(ctx)),
                        onPressed: saving
                            ? null
                            : () async {
                                final t = await showTimePicker(context: ctx, initialTime: pickedTime);
                                if (t != null) setDlg(() => pickedTime = t);
                              },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  CrmProspectEditor(
                    lead: lead,
                    value: selectedProspect,
                    onChanged: (val) => setDlg(() => selectedProspect = val),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: remarksCtrl,
                    maxLines: 3,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Follow-up Remarks',
                      hintText: 'Notes for next call/visit...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dlgCtx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final prospect = (selectedProspect ?? '').trim().toUpperCase();
                        if (prospect != 'COLD' && prospect != 'WARM' && prospect != 'HOT') {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Select prospect: Cold, Warm, or Hot.')),
                          );
                          return;
                        }
                        setDlg(() => saving = true);
                        try {
                          await context.read<CrmRepository>().updateLeadProspect(lead.id, prospect, source: 'STATUS');
                          await context.read<CrmRepository>().scheduleFollowUp({
                            'leadId': lead.id,
                            'scheduledDate': scheduled.toIso8601String(),
                            'remarks': remarksCtrl.text.trim(),
                          });
                          if (!mounted) return;
                          Navigator.pop(dlgCtx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Follow-up scheduled'),
                              backgroundColor: Color(0xFF16A34A),
                            ),
                          );
                          _fetchData();
                        } catch (e) {
                          setDlg(() => saving = false);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
                          );
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Schedule'),
              ),
            ],
          );
        },
      ),
    ).whenComplete(remarksCtrl.dispose);
  }

  Future<void> _showAssignDialog(CrmLead lead) async {
    if (_salesUsers.isEmpty) {
      await _fetchSalesUsers();
    }
    if (!mounted) return;

    CrmSalesUser? selectedTelecaller =
        _salesUsers.where((u) => u.employeeId == lead.telecallerId).firstOrNull;
    CrmSalesUser? selectedSalesRep =
        _salesUsers.where((u) => u.employeeId == lead.assignedToId).firstOrNull;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Assign Staff · ${lead.name.isNotEmpty ? lead.name : lead.phone}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NbSearchableDropdown<CrmSalesUser>(
                  label: 'Allocated Telecaller',
                  hint: 'Select telecaller...',
                  items: _salesUsers,
                  value: selectedTelecaller,
                  itemLabel: (u) => u.fullName,
                  itemSubtitle: (u) => '${u.designation ?? "Staff"} • Employee ID: ${u.employeeId}',
                  prefixIcon: Icons.headset_mic_rounded,
                  allowClear: true,
                  onChanged: (v) => setDlg(() => selectedTelecaller = v),
                ),
                const SizedBox(height: 12),
                NbSearchableDropdown<CrmSalesUser>(
                  label: 'Assigned Sales Representative',
                  hint: 'Select sales rep...',
                  items: _salesUsers,
                  value: selectedSalesRep,
                  itemLabel: (u) => u.fullName,
                  itemSubtitle: (u) => '${u.designation ?? "Staff"} • Employee ID: ${u.employeeId}',
                  prefixIcon: Icons.assignment_ind_rounded,
                  allowClear: true,
                  onChanged: (v) => setDlg(() => selectedSalesRep = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dlgCtx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDlg(() => saving = true);
                      try {
                        await context.read<CrmRepository>().updateLead(lead.id, {
                          'telecallerId': selectedTelecaller?.employeeId,
                          'assignedToId': selectedSalesRep?.employeeId,
                        });
                        if (!mounted) return;
                        Navigator.pop(dlgCtx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Lead assignment updated'),
                            backgroundColor: Color(0xFF16A34A),
                          ),
                        );
                        _fetchData();
                      } catch (e) {
                        setDlg(() => saving = false);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Failed to assign: $e'), backgroundColor: Colors.red),
                        );
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Assignment'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditLeadDialog(CrmLead lead) async {
    final nameCtrl = TextEditingController(text: lead.name);
    final rawPhone = lead.phone.isNotEmpty
        ? lead.phone
        : (lead.customFields['Phone']?.toString() ?? lead.customFields['phone']?.toString() ?? '');
    final initialCc = lead.customFields['countryCode']?.toString() ??
        lead.customFields['country_code']?.toString() ??
        lead.customFields['isd']?.toString();
    final parsedPhone = parseCountryPhone(rawPhone, initialCc);
    final ccCtrl = TextEditingController(
      text: '+${parsedPhone.countryCode.isNotEmpty ? parsedPhone.countryCode : "91"}',
    );
    final phoneCtrl = TextEditingController(
      text: rawPhone.contains('*') ? rawPhone : parsedPhone.nationalNumber,
    );
    final notesCtrl = TextEditingController(
      text: (lead.customFields['Notes'] ??
              lead.customFields['Remarks'] ??
              lead.customFields['remarks'] ??
              lead.customFields['notes'] ??
              '')
          .toString(),
    );

    const standardSources = <String>[
      'With CP',
      'Walk-in',
      'WhatsApp Lead',
      'Hoardings',
      'Newspaper',
      'Meta',
      'Reference',
      'Google Ads',
      'Other',
    ];
    final existingCpName = (lead.channelPartnerName ??
            lead.customFields['CP_Firm_Name']?.toString() ??
            lead.customFields['channelPartnerName']?.toString() ??
            '')
        .trim();
    final existingRefName =
        (lead.referenceName ?? lead.customFields['referenceName']?.toString() ?? '').trim();
    final existingRefTypeRaw =
        (lead.referenceType ?? lead.customFields['referenceType']?.toString() ?? 'Client').trim();
    String selectedRefType =
        ['Client', 'Employee', 'B2B', 'Other'].contains(existingRefTypeRaw)
            ? existingRefTypeRaw
            : 'Client';
    final rawSource = (lead.customFields['Source'] ??
            lead.customFields['source'] ??
            lead.customFields['lead_source_type'] ??
            lead.customFields['leadSource'] ??
            lead.customFields['lead_source'] ??
            '')
        .toString()
        .trim();

    String resolveInitialSource() {
      if (existingCpName.isNotEmpty) return 'With CP';
      if (existingRefName.isNotEmpty) return 'Reference';
      final lower = rawSource.toLowerCase();
      if (lower == 'walk in' || lower == 'walk-in' || lower == 'walkin') return 'Walk-in';
      if (lower == 'with cp' || lower == 'cp') return 'With CP';
      if (lower == 'whatsapp' || lower == 'whatsapp lead') return 'WhatsApp Lead';
      if (lower == 'hoarding' || lower == 'hoardings') return 'Hoardings';
      if (lower == 'newspaper') return 'Newspaper';
      if (lower == 'meta' || lower == 'facebook') return 'Meta';
      if (lower == 'reference' || lower == 'referral') return 'Reference';
      if (lower == 'google' || lower == 'google ads') return 'Google Ads';
      if (lower == 'other') return 'Other';
      if (rawSource.isNotEmpty) return rawSource;
      if (!lead.isManual && lead.leadSource == 'META') return 'Meta';
      if (!lead.isManual && lead.leadSource == 'GOOGLE') return 'Google Ads';
      return 'Walk-in';
    }

    String selectedLeadSource = resolveInitialSource();
    final sourceItems = <String>[
      ...standardSources,
      if (!standardSources.contains(selectedLeadSource)) selectedLeadSource,
    ];
    String? selectedHubPartnerId = lead.customFields['hubPartnerId']?.toString();
    List<HubPartner> hubCps = [];
    bool hubCpsLoaded = false;
    final cpNameCtrl = TextEditingController(text: existingCpName);
    final cpPhoneRaw = (lead.customFields['channelPartnerPhone'] ?? '').toString().trim();
    final parsedCpPhone = parseCountryPhone(cpPhoneRaw, null);
    final cpCcCtrl = TextEditingController(
      text: '+${parsedCpPhone.countryCode.isNotEmpty ? parsedCpPhone.countryCode : "91"}',
    );
    final cpPhoneCtrl = TextEditingController(text: parsedCpPhone.nationalNumber);
    final refNameCtrl = TextEditingController(text: existingRefName);
    final altPhoneCtrls = lead.alternatePhoneNumbers
        .map((n) => TextEditingController(text: n))
        .toList();
    final altNameCtrls = lead.alternateNames
        .map((n) => TextEditingController(text: n))
        .toList();
    bool saving = false;
    final canEditIdentity = Permissions.isAdmin(context.read<AuthBloc>().state.user?.role);

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          if (!hubCpsLoaded) {
            hubCpsLoaded = true;
            context.read<CrmRepository>().getHubPartners(role: 'CP').then((list) {
              if (dlgCtx.mounted) setDlg(() => hubCps = list);
            }).catchError((_) {});
          }
          return AlertDialog(
            title: Text('Edit Lead · ${lead.name.isNotEmpty ? lead.name : lead.phone}'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      enabled: !saving && canEditIdentity,
                      readOnly: !canEditIdentity,
                      decoration: const InputDecoration(
                        labelText: 'Client Name *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 88,
                          child: TextField(
                            controller: ccCtrl,
                            enabled: !saving && canEditIdentity,
                            readOnly: !canEditIdentity,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
                              LengthLimitingTextInputFormatter(5),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Code',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            enabled: !saving && canEditIdentity,
                            readOnly: !canEditIdentity,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(
                                ccCtrl.text.replaceAll(RegExp(r'[^0-9]'), '') == '91' ||
                                        ccCtrl.text.trim().isEmpty
                                    ? 10
                                    : 15,
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Phone Number *',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Alternative Numbers',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: saving
                              ? null
                              : () => setDlg(() {
                                    altPhoneCtrls.add(TextEditingController());
                                  }),
                          icon: const Icon(Icons.add_call, size: 16),
                          label: const Text('Add Number', style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        ),
                      ],
                    ),
                    for (var i = 0; i < altPhoneCtrls.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: altPhoneCtrls[i],
                                enabled: !saving,
                                keyboardType: TextInputType.phone,
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s-]')),
                                  LengthLimitingTextInputFormatter(18),
                                ],
                                decoration: InputDecoration(
                                  hintText: 'Alternative number ${i + 1}',
                                  prefixIcon: const Icon(Icons.phone_outlined, size: 18),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'Remove number',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: saving
                                  ? null
                                  : () {
                                      final removed = altPhoneCtrls.removeAt(i);
                                      setDlg(() {});
                                      removed.dispose();
                                    },
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Alternative Names',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: saving
                              ? null
                              : () => setDlg(() {
                                    altNameCtrls.add(TextEditingController());
                                  }),
                          icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                          label: const Text('Add Name', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    for (var i = 0; i < altNameCtrls.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: altNameCtrls[i],
                                enabled: !saving,
                                decoration: InputDecoration(
                                  hintText: 'Alternative name ${i + 1}',
                                  prefixIcon: const Icon(Icons.person_outline, size: 18),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove name',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: saving
                                  ? null
                                  : () {
                                      final removed = altNameCtrls.removeAt(i);
                                      setDlg(() {});
                                      removed.dispose();
                                    },
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    NbDropdownButtonFormField<String>(
                      initialValue: selectedLeadSource,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Source',
                        prefixIcon: Icon(Icons.source_rounded),
                        border: OutlineInputBorder(),
                      ),
                      items: sourceItems.map((src) {
                        final label = switch (src) {
                          'With CP' => '🤝 With CP (Channel Partner)',
                          'Walk-in' => '🚶 Walk-in',
                          'WhatsApp Lead' => '💬 WhatsApp Lead',
                          'Hoardings' => '🪧 Hoardings',
                          'Newspaper' => '📰 Newspaper',
                          'Meta' => '⚡ Meta',
                          'Reference' => '👥 Reference / Referral',
                          'Google Ads' => '🔍 Google Ads',
                          'Other' => '📋 Other',
                          _ => src,
                        };
                        return DropdownMenuItem(
                          value: src,
                          child: Text(label, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: saving
                          ? null
                          : (val) {
                              if (val != null) setDlg(() => selectedLeadSource = val);
                            },
                    ),
                    if (selectedLeadSource == 'With CP') ...[
                      const SizedBox(height: 12),
                      if (hubCps.isNotEmpty) ...[
                        NbDropdownButtonFormField<String>(
                          initialValue: hubCps.any((p) => p.id == selectedHubPartnerId)
                              ? selectedHubPartnerId
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Select Registered CP Firm (Optional)',
                            prefixIcon: Icon(Icons.business_rounded, size: 20),
                            border: OutlineInputBorder(),
                          ),
                          items: hubCps.map((p) {
                            final firm = p.companyOrFirmName?.trim() ?? '';
                            final contact = p.contactPersonName?.trim() ?? '';
                            final label = firm.isNotEmpty
                                ? firm
                                : (contact.isNotEmpty ? contact : p.email);
                            return DropdownMenuItem(
                              value: p.id,
                              child: Text(label, overflow: TextOverflow.ellipsis),
                            );
                          }).toList(),
                          onChanged: saving
                              ? null
                              : (val) {
                                  if (val == null) return;
                                  final picked = hubCps.where((p) => p.id == val).firstOrNull;
                                  setDlg(() {
                                    selectedHubPartnerId = val;
                                    if (picked != null) {
                                      final firm = picked.companyOrFirmName?.trim() ?? '';
                                      final contact = picked.contactPersonName?.trim() ?? '';
                                      cpNameCtrl.text = firm.isNotEmpty ? firm : contact;
                                      final pPhone = picked.phone?.trim() ?? '';
                                      if (pPhone.isNotEmpty) {
                                        final parsed = parseCountryPhone(pPhone, null);
                                        cpCcCtrl.text =
                                            '+${parsed.countryCode.isNotEmpty ? parsed.countryCode : "91"}';
                                        cpPhoneCtrl.text = parsed.nationalNumber;
                                      }
                                    }
                                  });
                                },
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: cpNameCtrl,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'CP Firm Name *',
                          prefixIcon: Icon(Icons.badge_rounded, size: 20),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          SizedBox(
                            width: 88,
                            child: TextField(
                              controller: cpCcCtrl,
                              enabled: !saving,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Code',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: cpPhoneCtrl,
                              enabled: !saving,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Channel Partner Number',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else if (selectedLeadSource == 'Reference') ...[
                      const SizedBox(height: 12),
                      NbDropdownButtonFormField<String>(
                        initialValue: selectedRefType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Reference Type *',
                          prefixIcon: Icon(Icons.category_rounded),
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Client', child: Text('Existing Client')),
                          DropdownMenuItem(value: 'Employee', child: Text('Employee Reference')),
                          DropdownMenuItem(value: 'B2B', child: Text('B2B Partner')),
                          DropdownMenuItem(value: 'Other', child: Text('Other')),
                        ],
                        onChanged: saving
                            ? null
                            : (val) {
                                if (val != null) setDlg(() => selectedRefType = val);
                              },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: refNameCtrl,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Referrer Name *',
                          prefixIcon: Icon(Icons.person_pin_rounded, size: 20),
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      enabled: !saving,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Notes / Remarks',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dlgCtx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        final cpName = cpNameCtrl.text.trim();
                        final refName = refNameCtrl.text.trim();
                        if (name.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Client Name is required.')),
                          );
                          return;
                        }
                        if (selectedLeadSource == 'With CP' && cpName.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('CP Firm Name is required.')),
                          );
                          return;
                        }
                        if (selectedLeadSource == 'Reference' && refName.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Referrer Name is required.')),
                          );
                          return;
                        }

                        final rawP = phoneCtrl.text.trim();
                        final nationalDigits = rawP.replaceAll(RegExp(r'\D'), '');
                        final ccDigits = ccCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
                        if (!rawP.contains('*') &&
                            (ccDigits.isEmpty || ccDigits == '91') &&
                            nationalDigits.isNotEmpty &&
                            nationalDigits.length != 10) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Indian mobile numbers (+91) must be exactly 10 digits.')),
                          );
                          return;
                        }
                        final composedPhone = rawP.contains('*')
                            ? lead.phone
                            : composeInternationalPhone(
                                countryCode: ccCtrl.text,
                                nationalNumber: nationalDigits,
                              );
                        final cpPhone = composeInternationalPhone(
                          countryCode: cpCcCtrl.text,
                          nationalNumber: cpPhoneCtrl.text.replaceAll(RegExp(r'\D'), ''),
                        );

                        final customFields = Map<String, dynamic>.from(lead.customFields);
                        customFields['Notes'] = notesCtrl.text.trim();
                        customFields['Remarks'] = notesCtrl.text.trim();
                        customFields['Source'] = selectedLeadSource;
                        customFields['source'] = selectedLeadSource;
                        customFields['leadSource'] = selectedLeadSource;
                        customFields['lead_source_type'] = selectedLeadSource;
                        final altPhones = altPhoneCtrls
                            .map((c) => c.text.trim())
                            .where((s) => s.isNotEmpty)
                            .toList();
                        if (altPhones.isNotEmpty) {
                          customFields['alternateNumbers'] = altPhones;
                          customFields['altPhone'] = altPhones.first;
                        } else {
                          customFields['alternateNumbers'] = null;
                          customFields['altPhone'] = null;
                          customFields['alternatePhone'] = null;
                          customFields['Alternate Phone'] = null;
                          customFields['Secondary Phone'] = null;
                        }
                        final altNames = altNameCtrls
                            .map((c) => c.text.trim())
                            .where((s) => s.isNotEmpty)
                            .toList();
                        if (altNames.isNotEmpty) {
                          customFields['alternateNames'] = altNames;
                          customFields['altName'] = altNames.first;
                        } else {
                          customFields['alternateNames'] = null;
                          customFields['altName'] = null;
                        }

                        if (selectedLeadSource == 'With CP') {
                          customFields['CP_Firm_Name'] = cpName;
                          customFields['channelPartnerName'] = cpName;
                          if (cpPhone.isNotEmpty) {
                            customFields['channelPartnerPhone'] = cpPhone;
                          } else {
                            customFields['channelPartnerPhone'] = null;
                          }
                          if (selectedHubPartnerId != null && selectedHubPartnerId!.isNotEmpty) {
                            customFields['hubPartnerId'] = selectedHubPartnerId;
                          }
                          customFields['referenceType'] = null;
                          customFields['referenceName'] = null;
                        } else if (selectedLeadSource == 'Reference') {
                          customFields['referenceType'] = selectedRefType;
                          customFields['referenceName'] = refName;
                          customFields['CP_Firm_Name'] = null;
                          customFields['channelPartnerName'] = null;
                          customFields['channelPartnerPhone'] = null;
                          customFields['hubPartnerId'] = null;
                        } else {
                          customFields['CP_Firm_Name'] = null;
                          customFields['channelPartnerName'] = null;
                          customFields['channelPartnerPhone'] = null;
                          customFields['hubPartnerId'] = null;
                          customFields['referenceType'] = null;
                          customFields['referenceName'] = null;
                        }

                        setDlg(() => saving = true);
                        try {
                          await context.read<CrmRepository>().updateLead(lead.id, {
                            'name': canEditIdentity ? name : lead.name,
                            if (canEditIdentity && composedPhone.isNotEmpty) 'phone': composedPhone,
                            'channelPartnerName': selectedLeadSource == 'With CP' ? cpName : null,
                            'referenceType': selectedLeadSource == 'Reference' ? selectedRefType : null,
                            'referenceName': selectedLeadSource == 'Reference' ? refName : null,
                            'customFields': customFields,
                          });
                          if (!mounted) return;
                          Navigator.pop(dlgCtx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Lead updated'),
                              backgroundColor: Color(0xFF16A34A),
                            ),
                          );
                          _fetchData();
                        } catch (e) {
                          setDlg(() => saving = false);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Failed to update: $e'), backgroundColor: Colors.red),
                          );
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save Changes'),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      nameCtrl.dispose();
      ccCtrl.dispose();
      phoneCtrl.dispose();
      notesCtrl.dispose();
      cpNameCtrl.dispose();
      cpCcCtrl.dispose();
      cpPhoneCtrl.dispose();
      refNameCtrl.dispose();
      for (final c in altPhoneCtrls) {
        c.dispose();
      }
      for (final c in altNameCtrls) {
        c.dispose();
      }
    });
  }

  void _exportCsv() {
    if (_leads.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No leads to export.')),
      );
      return;
    }

    final headers = ['ID', 'Name', 'Phone', 'Campaign', 'Status', 'In Bin', 'Telecaller', 'Source', 'Date Added'];
    final rows = _leads.map((l) => [
      l.id,
      '"${l.name.replaceAll('"', '""')}"',
      '"${l.phone}"',
      '"${(l.campaignName ?? '').replaceAll('"', '""')}"',
      l.status.displayName,
      l.isDeleted ? 'YES' : 'NO',
      '"${(l.telecallerName ?? 'Unassigned').replaceAll('"', '""')}"',
      l.leadSource ?? '',
      DateFormat('yyyy-MM-dd HH:mm').format(l.createdAt.toLocal()),
    ].join(',')).toList();

    final csvContent = [headers.join(','), ...rows].join('\n');
    Clipboard.setData(ClipboardData(text: csvContent));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Exported ${_leads.length} leads to CSV (Copied to Clipboard)!'),
        backgroundColor: const Color(0xFF16A34A),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            // Header Top Bar
            _buildTopBar(isDark, cardBg, borderColor, textMuted),

            // Content Area
            Expanded(
              child: _isLoading && _leads.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _errorMessage != null && _leads.isEmpty
                      ? _buildErrorView()
                      : RefreshIndicator(
                          onRefresh: _fetchData,
                          child: SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Quick KPI Cards
                                _buildKpiGrid(isDark, cardBg, borderColor, textMuted),
                                const SizedBox(height: 16),

                                // Visual Charts (Collapsible)
                                if (_showCharts) ...[
                                  _buildChartsSection(isDark, cardBg, borderColor, textMuted),
                                  const SizedBox(height: 20),
                                ],

                                // Filter Controls Bar
                                _buildFilterBar(isDark, cardBg, borderColor, textMuted),
                                const SizedBox(height: 14),

                                // Tabular / List Data Section
                                _buildDataTableCard(isDark, cardBg, borderColor, textMuted),
                                const SizedBox(height: 16),

                                // Pagination Footer
                                _buildPaginationFooter(isDark, cardBg, borderColor, textMuted),
                                const SizedBox(height: 24),
                              ],
                            ),
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(bool isDark, Color cardBg, Color borderColor, Color textMuted) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: cardBg,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: [
          const AppBackButton(),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF8B5CF6), Color(0xFF6366F1)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.diamond_rounded, size: 20, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      'Lead Mine',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.shield_rounded, size: 12, color: Color(0xFFF59E0B)),
                          SizedBox(width: 4),
                          Text(
                            'Admin Vault',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFD97706),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Text(
                  'All-time repository of every lead in CRM including pipeline and bin archives',
                  style: TextStyle(fontSize: 11.5, color: textMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          CrmScopeSelectorWidget(isSidebar: false),
          const SizedBox(width: 8),
          Tooltip(
            message: _showCharts ? 'Hide Visual Analytics' : 'Show Visual Analytics',
            child: IconButton(
              onPressed: () => setState(() => _showCharts = !_showCharts),
              icon: Icon(
                _showCharts ? Icons.insights_rounded : Icons.bar_chart_rounded,
                color: _showCharts ? const Color(0xFF8B5CF6) : textMuted,
              ),
              visualDensity: VisualDensity.compact,
            ),
          ),
          Tooltip(
            message: 'Export Filtered Leads to CSV',
            child: OutlinedButton.icon(
              onPressed: _exportCsv,
              icon: const Icon(Icons.download_rounded, size: 15),
              label: const Text('Export CSV', style: TextStyle(fontSize: 12)),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Refresh Mine',
            onPressed: _fetchData,
            icon: const Icon(Icons.refresh_rounded, size: 20),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildKpiGrid(bool isDark, Color cardBg, Color borderColor, Color textMuted) {
    final total = (_summary['totalLeads'] as num?)?.toInt() ?? _totalCount;
    final active = (_summary['activeLeads'] as num?)?.toInt() ?? 0;
    final inBin = (_summary['binLeads'] as num?)?.toInt() ?? 0;
    final booked = (_summary['bookedLeads'] as num?)?.toInt() ?? 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;
        final isMedium = constraints.maxWidth >= 600 && constraints.maxWidth < 900;

        final items = [
          _buildKpiCard(
            title: 'Total Leads In Mine',
            value: total.toString(),
            subtitle: '100% of all CRM records',
            icon: Icons.diamond_rounded,
            gradient: const [Color(0xFF8B5CF6), Color(0xFF6366F1)],
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
          ),
          _buildKpiCard(
            title: 'Active Pipeline',
            value: active.toString(),
            subtitle: total > 0 ? '${((active / total) * 100).toStringAsFixed(1)}% active' : '0%',
            icon: Icons.check_circle_outline_rounded,
            gradient: const [Color(0xFF10B981), Color(0xFF059669)],
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
          ),
          _buildKpiCard(
            title: 'In Bin / Deleted',
            value: inBin.toString(),
            subtitle: total > 0 ? '${((inBin / total) * 100).toStringAsFixed(1)}% archived' : '0%',
            icon: Icons.delete_outline_rounded,
            gradient: const [Color(0xFFEF4444), Color(0xFFDC2626)],
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
          ),
          _buildKpiCard(
            title: 'Converted / Booked',
            value: booked.toString(),
            subtitle: total > 0 ? '${((booked / total) * 100).toStringAsFixed(1)}% conversion' : '0%',
            icon: Icons.stars_rounded,
            gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
          ),
        ];

        if (isWide) {
          return Row(
            children: items.map((w) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: w))).toList(),
          );
        } else if (isMedium) {
          return Column(
            children: [
              Row(children: [Expanded(child: items[0]), const SizedBox(width: 10), Expanded(child: items[1])]),
              const SizedBox(height: 10),
              Row(children: [Expanded(child: items[2]), const SizedBox(width: 10), Expanded(child: items[3])]),
            ],
          );
        } else {
          return Column(
            children: items.map((w) => Padding(padding: const EdgeInsets.only(bottom: 8), child: w)).toList(),
          );
        }
      },
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required List<Color> gradient,
    required Color cardBg,
    required Color borderColor,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: gradient),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 10.5, color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartsSection(bool isDark, Color cardBg, Color borderColor, Color textMuted) {
    // Process Status data
    final byStatus = (_summary['byStatus'] as Map<String, dynamic>?) ?? {};
    final statusData = byStatus.entries.map((e) {
      final label = CrmStatus.fromString(e.key).displayName;
      return _ChartData(label, e.value as num);
    }).toList();

    // Process Source data
    final bySource = (_summary['bySource'] as Map<String, dynamic>?) ?? {};
    final sourceData = bySource.entries.map((e) {
      return _ChartData(e.key, e.value as num);
    }).toList();

    // Process Top Campaigns
    final byCampaign = (_summary['byCampaign'] as List<dynamic>?) ?? [];
    final campData = byCampaign.take(5).map((e) {
      final name = e['name']?.toString() ?? 'Campaign';
      final count = (e['count'] as num?) ?? 0;
      return _ChartData(name.length > 14 ? '${name.substring(0, 12)}…' : name, count);
    }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 960;

        final chart1 = _buildChartContainer(
          title: 'Status & Pipeline Distribution',
          icon: Icons.pie_chart_outline_rounded,
          isDark: isDark,
          cardBg: cardBg,
          borderColor: borderColor,
          child: statusData.isEmpty
              ? _buildEmptyChartPlaceholder('No status data available')
              : SfCircularChart(
                  legend: Legend(
                    isVisible: true,
                    position: LegendPosition.bottom,
                    textStyle: TextStyle(fontSize: 10, color: textMuted),
                    overflowMode: LegendItemOverflowMode.wrap,
                  ),
                  tooltipBehavior: TooltipBehavior(enable: true),
                  series: <DoughnutSeries<_ChartData, String>>[
                    DoughnutSeries<_ChartData, String>(
                      dataSource: statusData,
                      xValueMapper: (_ChartData d, _) => d.x,
                      yValueMapper: (_ChartData d, _) => d.y,
                      innerRadius: '58%',
                      explode: true,
                      explodeIndex: 0,
                      dataLabelSettings: const DataLabelSettings(
                        isVisible: true,
                        labelPosition: ChartDataLabelPosition.outside,
                        textStyle: TextStyle(fontSize: 9.5),
                      ),
                    ),
                  ],
                ),
        );

        final chart2 = _buildChartContainer(
          title: 'Acquisition Channels / Sources',
          icon: Icons.bubble_chart_outlined,
          isDark: isDark,
          cardBg: cardBg,
          borderColor: borderColor,
          child: sourceData.isEmpty
              ? _buildEmptyChartPlaceholder('No source data available')
              : SfCircularChart(
                  legend: Legend(
                    isVisible: true,
                    position: LegendPosition.bottom,
                    textStyle: TextStyle(fontSize: 10, color: textMuted),
                    overflowMode: LegendItemOverflowMode.wrap,
                  ),
                  tooltipBehavior: TooltipBehavior(enable: true),
                  series: <PieSeries<_ChartData, String>>[
                    PieSeries<_ChartData, String>(
                      dataSource: sourceData,
                      xValueMapper: (_ChartData d, _) => d.x,
                      yValueMapper: (_ChartData d, _) => d.y,
                      dataLabelSettings: const DataLabelSettings(
                        isVisible: true,
                        labelPosition: ChartDataLabelPosition.inside,
                        textStyle: TextStyle(fontSize: 9.5, color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
        );

        final chart3 = _buildChartContainer(
          title: 'Top Campaigns Volume',
          icon: Icons.bar_chart_rounded,
          isDark: isDark,
          cardBg: cardBg,
          borderColor: borderColor,
          child: campData.isEmpty
              ? _buildEmptyChartPlaceholder('No campaign data available')
              : SfCartesianChart(
                  primaryXAxis: const CategoryAxis(
                    labelStyle: TextStyle(fontSize: 9.5),
                    majorGridLines: MajorGridLines(width: 0),
                  ),
                  primaryYAxis: const NumericAxis(
                    majorGridLines: MajorGridLines(dashArray: [4, 4]),
                    labelStyle: TextStyle(fontSize: 9),
                  ),
                  tooltipBehavior: TooltipBehavior(enable: true),
                  series: <CartesianSeries<_ChartData, String>>[
                    ColumnSeries<_ChartData, String>(
                      dataSource: campData,
                      xValueMapper: (_ChartData d, _) => d.x,
                      yValueMapper: (_ChartData d, _) => d.y,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF8B5CF6), Color(0xFF6366F1)],
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                      ),
                    ),
                  ],
                ),
        );

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: chart1),
              const SizedBox(width: 12),
              Expanded(child: chart2),
              const SizedBox(width: 12),
              Expanded(child: chart3),
            ],
          );
        } else {
          return Column(
            children: [
              chart1,
              const SizedBox(height: 12),
              chart2,
              const SizedBox(height: 12),
              chart3,
            ],
          );
        }
      },
    );
  }

  Widget _buildChartContainer({
    required String title,
    required IconData icon,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Widget child,
  }) {
    return Container(
      height: 250,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: const Color(0xFF8B5CF6)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(child: child),
        ],
      ),
    );
  }

  Widget _buildEmptyChartPlaceholder(String message) {
    return Center(
      child: Text(
        message,
        style: const TextStyle(fontSize: 11, color: Colors.grey, fontStyle: FontStyle.italic),
      ),
    );
  }

  Widget _buildFilterBar(bool isDark, Color cardBg, Color borderColor, Color textMuted) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Search & Bin Filter Pills
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Search field
              SizedBox(
                width: 280,
                height: 38,
                child: TextField(
                  controller: _searchController,
                  onSubmitted: _onSearchChanged,
                  decoration: InputDecoration(
                    hintText: 'Search by client name, phone...',
                    hintStyle: TextStyle(fontSize: 12, color: textMuted),
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              _onSearchChanged('');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),

              // Bin Filter Toggle
              Container(
                decoration: BoxDecoration(
                  color: isDark ? Colors.black.withValues(alpha: 0.25) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: borderColor),
                ),
                padding: const EdgeInsets.all(2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildBinFilterBtn('ALL', 'All Leads', Icons.all_inbox_rounded, isDark),
                    _buildBinFilterBtn('ACTIVE', 'Active Pipeline', Icons.check_circle_outline_rounded, isDark),
                    _buildBinFilterBtn('BIN', 'In Bin / Deleted', Icons.delete_outline_rounded, isDark),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Row 2: Dropdowns (Campaign, Status, Source)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Campaign Filter
              _buildDropdownFilter(
                label: 'Campaign',
                value: _selectedCampaignId,
                items: [
                  const DropdownMenuItem(value: 'ALL', child: Text('All Campaigns', style: TextStyle(fontSize: 11.5))),
                  ..._campaigns.map((c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(c.name, style: const TextStyle(fontSize: 11.5)),
                      )),
                ],
                onChanged: (val) {
                  setState(() {
                    _selectedCampaignId = val ?? 'ALL';
                    _currentPage = 1;
                  });
                  _fetchData();
                },
                isDark: isDark,
              ),

              // Status Filter
              _buildDropdownFilter(
                label: 'Status',
                value: _selectedStatus,
                items: [
                  const DropdownMenuItem(value: 'ALL', child: Text('All Statuses', style: TextStyle(fontSize: 11.5))),
                  ...CrmStatus.values.map((s) => DropdownMenuItem(
                        value: s.backendValue,
                        child: Text(s.displayName, style: const TextStyle(fontSize: 11.5)),
                      )),
                ],
                onChanged: (val) {
                  setState(() {
                    _selectedStatus = val ?? 'ALL';
                    _currentPage = 1;
                  });
                  _fetchData();
                },
                isDark: isDark,
              ),

              // Source Filter
              _buildDropdownFilter(
                label: 'Source',
                value: _selectedSource,
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('All Sources', style: TextStyle(fontSize: 11.5))),
                  DropdownMenuItem(value: 'META', child: Text('⚡ Meta Ads', style: TextStyle(fontSize: 11.5))),
                  DropdownMenuItem(value: 'GOOGLE', child: Text('🔍 Google Ads', style: TextStyle(fontSize: 11.5))),
                  DropdownMenuItem(value: 'EXCEL', child: Text('📊 Excel Upload', style: TextStyle(fontSize: 11.5))),
                  DropdownMenuItem(value: 'MANUAL', child: Text('✏️ Manual Entry', style: TextStyle(fontSize: 11.5))),
                ],
                onChanged: (val) {
                  setState(() {
                    _selectedSource = val ?? 'ALL';
                    _currentPage = 1;
                  });
                  _fetchData();
                },
                isDark: isDark,
              ),

              _buildDropdownFilter(
                label: 'Prospect',
                value: _selectedProspect,
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('All Prospects', style: TextStyle(fontSize: 11.5))),
                  DropdownMenuItem(value: 'HOT', child: Text('Hot', style: TextStyle(fontSize: 11.5))),
                  DropdownMenuItem(value: 'WARM', child: Text('Warm', style: TextStyle(fontSize: 11.5))),
                  DropdownMenuItem(value: 'COLD', child: Text('Cold', style: TextStyle(fontSize: 11.5))),
                  DropdownMenuItem(value: 'UNSET', child: Text('Not set', style: TextStyle(fontSize: 11.5))),
                ],
                onChanged: (val) {
                  setState(() {
                    _selectedProspect = val ?? 'ALL';
                    _currentPage = 1;
                  });
                  _fetchData();
                },
                isDark: isDark,
              ),

              // Reset filters button
              if (_searchQuery.isNotEmpty || _selectedCampaignId != 'ALL' || _selectedStatus != 'ALL' || _selectedSource != 'ALL' || _selectedProspect != 'ALL' || _binFilter != 'ALL')
                TextButton.icon(
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _binFilter = 'ALL';
                      _selectedCampaignId = 'ALL';
                      _selectedStatus = 'ALL';
                      _selectedSource = 'ALL';
                      _selectedProspect = 'ALL';
                      _currentPage = 1;
                    });
                    _fetchData();
                  },
                  icon: const Icon(Icons.filter_alt_off_rounded, size: 14),
                  label: const Text('Reset Filters', style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBinFilterBtn(String key, String label, IconData icon, bool isDark) {
    final isSelected = _binFilter == key;
    Color activeBg = const Color(0xFF6366F1);
    if (key == 'ACTIVE') activeBg = const Color(0xFF10B981);
    if (key == 'BIN') activeBg = const Color(0xFFEF4444);

    return InkWell(
      onTap: () => _onBinFilterChanged(key),
      borderRadius: BorderRadius.circular(6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isSelected ? Colors.white : (isDark ? Colors.white70 : const Color(0xFF475569)),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? Colors.white : (isDark ? Colors.white70 : const Color(0xFF475569)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDropdownFilter({
    required String label,
    required String value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
    required bool isDark,
  }) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
      ),
      child: DropdownButtonHideUnderline(
        child: NbDropdownButton<String>(
          value: value,
          items: items,
          onChanged: onChanged,
          isDense: true,
          style: TextStyle(
            fontSize: 11.5,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
          icon: const Icon(Icons.arrow_drop_down_rounded, size: 18),
        ),
      ),
    );
  }

  Widget _buildDataTableCard(bool isDark, Color cardBg, Color borderColor, Color textMuted) {
    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Table Header Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.list_alt_rounded, size: 16, color: Color(0xFF8B5CF6)),
                const SizedBox(width: 6),
                Text(
                  'Lead Records in Mine',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$_totalCount found',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6)),
                  ),
                ),
                const Spacer(),
                Text(
                  'Click row to view full lead details',
                  style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: textMuted),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          if (_selectedIds.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.18 : 0.08),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${_selectedIds.length} selected',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                  if (_leads.any((l) => _selectedIds.contains(l.id) && !l.isDeleted))
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('Move to Bin', style: TextStyle(fontSize: 12)),
                      onPressed: _handleBulkMoveToBin,
                    ),
                  if (_leads.any((l) => _selectedIds.contains(l.id) && l.isDeleted)) ...[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.restore_from_trash_rounded, size: 16),
                      label: const Text('Restore Selected', style: TextStyle(fontSize: 12)),
                      onPressed: _handleBulkRestore,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.delete_forever_rounded, size: 16),
                      label: const Text('Delete Forever', style: TextStyle(fontSize: 12)),
                      onPressed: _handleBulkPermanentDelete,
                    ),
                  ],
                  TextButton(
                    onPressed: () => setState(() => _selectedIds.clear()),
                    child: const Text('Clear', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
          ],

          // Table Content
          if (_leads.isEmpty)
            Padding(
              padding: const EdgeInsets.all(40),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.folder_open_rounded, size: 40, color: textMuted),
                    const SizedBox(height: 8),
                    Text('No leads match the current filter criteria.', style: TextStyle(color: textMuted, fontSize: 13)),
                  ],
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 800) {
                  final allSelected =
                      _leads.isNotEmpty && _leads.every((l) => _selectedIds.contains(l.id));
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: constraints.maxWidth),
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          isDark ? Colors.black.withValues(alpha: 0.2) : const Color(0xFFF8FAFC),
                        ),
                        dataRowMinHeight: 48,
                        dataRowMaxHeight: 56,
                        horizontalMargin: 16,
                        columnSpacing: 18,
                        columns: [
                          DataColumn(
                            label: Checkbox(
                              value: allSelected,
                              visualDensity: VisualDensity.compact,
                              onChanged: (v) {
                                setState(() {
                                  if (v == true) {
                                    _selectedIds.addAll(_leads.map((l) => l.id));
                                  } else {
                                    _selectedIds.clear();
                                  }
                                });
                              },
                            ),
                          ),
                          const DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Client Name', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Phone / WhatsApp', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Campaign', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Allocated Telecaller', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Pipeline Status', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Archival / Bin', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Source', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Date Added', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          const DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                        ],
                        rows: _leads.asMap().entries.map((entry) {
                          final idx = (_currentPage - 1) * _pageSize + entry.key + 1;
                          final lead = entry.value;
                          return _buildDataRow(idx, lead, isDark, textMuted);
                        }).toList(),
                      ),
                    ),
                  );
                } else {
                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _leads.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final lead = _leads[index];
                      return _buildMobileLeadItem(lead, isDark, textMuted);
                    },
                  );
                }
              },
            ),
        ],
      ),
    );
  }

  DataRow _buildDataRow(int idx, CrmLead lead, bool isDark, Color textMuted) {
    final isSelected = _selectedIds.contains(lead.id);
    return DataRow(
      onSelectChanged: (_) => _openLeadDetail(lead),
      cells: [
        DataCell(
          Checkbox(
            value: isSelected,
            visualDensity: VisualDensity.compact,
            onChanged: (v) {
              setState(() {
                if (v == true) {
                  _selectedIds.add(lead.id);
                } else {
                  _selectedIds.remove(lead.id);
                }
              });
            },
          ),
        ),
        DataCell(Text('#$idx', style: TextStyle(fontSize: 11, color: textMuted))),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(2.5),
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.25 : 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4), width: 0.8),
                ),
                child: const Icon(Icons.info_outline_rounded, size: 12.5, color: Color(0xFF6366F1)),
              ),
              Text(
                lead.name.trim().isNotEmpty ? lead.name : 'Unknown Client',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ],
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(
                lead.phone.isNotEmpty ? _displayPhone(lead.phone) : 'No Phone',
                style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Send WhatsApp',
                icon: const Icon(Icons.chat_bubble_rounded, size: 15, color: Color(0xFF22C55E)),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                onPressed: () => showSendWhatsappDialog(context, lead: lead),
              ),
            ],
          ),
        ),
        DataCell(
          Text(
            lead.campaignName ?? 'Unassigned',
            style: const TextStyle(fontSize: 11),
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                lead.displayTelecallerName != null && lead.displayTelecallerName!.isNotEmpty
                    ? Icons.headset_mic_rounded
                    : Icons.hourglass_top_rounded,
                size: 13,
                color: lead.displayTelecallerName != null && lead.displayTelecallerName!.isNotEmpty
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFD97706),
              ),
              const SizedBox(width: 4),
              Text(
                lead.displayTelecallerName ?? 'Waiting List (WL)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: lead.displayTelecallerName != null && lead.displayTelecallerName!.isNotEmpty
                      ? const Color(0xFF16A34A)
                      : const Color(0xFFD97706),
                ),
              ),
            ],
          ),
        ),
        DataCell(
          lead.isDeleted
              ? _buildStatusBadge(lead.status)
              : PopupMenuButton<CrmStatus>(
                  tooltip: 'Change Status',
                  onSelected: (s) => _updateLeadStatus(lead, s),
                  itemBuilder: (_) => CrmStatus.values
                      .map(
                        (s) => PopupMenuItem<CrmStatus>(
                          value: s,
                          child: Row(
                            children: [
                              Icon(_getStatusIcon(s), size: 15, color: _getStatusColor(s)),
                              const SizedBox(width: 8),
                              Text(s.displayName, style: const TextStyle(fontSize: 12)),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildStatusBadge(lead.status),
                      const SizedBox(width: 2),
                      Icon(Icons.arrow_drop_down_rounded, size: 16, color: textMuted),
                    ],
                  ),
                ),
        ),
        DataCell(_buildBinStatusBadge(lead)),
        DataCell(_buildSourceBadge(lead)),
        DataCell(
          Text(
            DateFormat('dd MMM yyyy, hh:mm a').format(lead.createdAt.toLocal()),
            style: TextStyle(fontSize: 10.5, color: textMuted),
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'View Full Lead Details',
                icon: const Icon(Icons.visibility_rounded, size: 17, color: Color(0xFF6366F1)),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: () => _openLeadDetail(lead),
              ),
              if (!lead.isDeleted) ...[
                IconButton(
                  tooltip: 'Call Lead',
                  icon: const Icon(Icons.phone_in_talk_rounded, size: 17, color: Color(0xFF16A34A)),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => _initiateCall(lead),
                ),
                IconButton(
                  tooltip: 'Edit Lead & Source',
                  icon: Icon(Icons.edit_outlined, size: 17, color: textMuted),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => _showEditLeadDialog(lead),
                ),
                IconButton(
                  tooltip: 'Schedule Follow-up',
                  icon: const Icon(Icons.event_repeat_rounded, size: 17, color: Color(0xFFEA580C)),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => _showFollowUpDialog(lead),
                ),
              ],
              if (lead.isDeleted)
                IconButton(
                  tooltip: 'Restore from Bin',
                  icon: const Icon(Icons.restore_from_trash_rounded, size: 17, color: Color(0xFF16A34A)),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => _handleRestoreLead(lead),
                ),
              PopupMenuButton<String>(
                tooltip: 'More actions',
                icon: Icon(Icons.more_vert_rounded, size: 17, color: textMuted),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onSelected: (val) {
                  if (val == 'assign') {
                    _showAssignDialog(lead);
                  } else if (val == 'copy') {
                    _copyPhone(_displayPhone(lead.phone));
                  } else if (val == 'bin') {
                    _handleMoveToBin(lead);
                  } else if (val == 'restore') {
                    _handleRestoreLead(lead);
                  } else if (val == 'delete') {
                    _handlePermanentDelete(lead);
                  }
                },
                itemBuilder: (_) => [
                  if (!lead.isDeleted)
                    const PopupMenuItem(
                      value: 'assign',
                      child: Row(
                        children: [
                          Icon(Icons.assignment_ind_rounded, size: 16, color: Color(0xFF6366F1)),
                          SizedBox(width: 8),
                          Text('Allocate / Assign Staff', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  if (lead.phone.trim().isNotEmpty)
                    const PopupMenuItem(
                      value: 'copy',
                      child: Row(
                        children: [
                          Icon(Icons.copy_rounded, size: 16),
                          SizedBox(width: 8),
                          Text('Copy Phone Number', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  if (!lead.isDeleted)
                    const PopupMenuItem(
                      value: 'bin',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 16, color: Colors.redAccent),
                          SizedBox(width: 8),
                          Text('Move to Bin', style: TextStyle(fontSize: 12, color: Colors.redAccent)),
                        ],
                      ),
                    )
                  else ...[
                    const PopupMenuItem(
                      value: 'restore',
                      child: Row(
                        children: [
                          Icon(Icons.restore_from_trash_rounded, size: 16, color: Color(0xFF16A34A)),
                          SizedBox(width: 8),
                          Text('Restore from Bin', style: TextStyle(fontSize: 12, color: Color(0xFF16A34A))),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_forever_rounded, size: 16, color: Color(0xFFDC2626)),
                          SizedBox(width: 8),
                          Text('Delete Permanently', style: TextStyle(fontSize: 12, color: Color(0xFFDC2626))),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileLeadItem(CrmLead lead, bool isDark, Color textMuted) {
    final isSelected = _selectedIds.contains(lead.id);
    return InkWell(
      onTap: () => _openLeadDetail(lead),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  value: isSelected,
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedIds.add(lead.id);
                      } else {
                        _selectedIds.remove(lead.id);
                      }
                    });
                  },
                ),
                Expanded(
                  child: Text(
                    lead.name.trim().isNotEmpty ? lead.name : 'Unknown Client',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                  ),
                ),
                _buildBinStatusBadge(lead),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.phone_rounded, size: 12, color: textMuted),
                const SizedBox(width: 4),
                Text(_displayPhone(lead.phone), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const Spacer(),
                if (lead.isDeleted)
                  _buildStatusBadge(lead.status)
                else
                  PopupMenuButton<CrmStatus>(
                    tooltip: 'Change Status',
                    onSelected: (s) => _updateLeadStatus(lead, s),
                    itemBuilder: (_) => CrmStatus.values
                        .map(
                          (s) => PopupMenuItem<CrmStatus>(
                            value: s,
                            child: Row(
                              children: [
                                Icon(_getStatusIcon(s), size: 15, color: _getStatusColor(s)),
                                const SizedBox(width: 8),
                                Text(s.displayName, style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildStatusBadge(lead.status),
                        Icon(Icons.arrow_drop_down_rounded, size: 16, color: textMuted),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (lead.campaignName != null)
                  _buildTagPill(lead.campaignName!, const Color(0xFF8B5CF6)),
                _buildSourceBadge(lead),
                if (lead.telecallerName != null)
                  _buildTagPill(lead.telecallerName!, const Color(0xFF16A34A)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () => _openLeadDetail(lead),
                  icon: const Icon(Icons.visibility_rounded, size: 14, color: Color(0xFF6366F1)),
                  label: const Text('Details', style: TextStyle(fontSize: 11, color: Color(0xFF6366F1))),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
                TextButton.icon(
                  onPressed: () => showSendWhatsappDialog(context, lead: lead),
                  icon: const Icon(Icons.chat_bubble_rounded, size: 14, color: Color(0xFF22C55E)),
                  label: const Text('WhatsApp', style: TextStyle(fontSize: 11, color: Color(0xFF22C55E))),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
                if (!lead.isDeleted) ...[
                  TextButton.icon(
                    onPressed: () => _initiateCall(lead),
                    icon: const Icon(Icons.phone_in_talk_rounded, size: 14, color: Color(0xFF16A34A)),
                    label: const Text('Call', style: TextStyle(fontSize: 11, color: Color(0xFF16A34A))),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                  TextButton.icon(
                    onPressed: () => _showEditLeadDialog(lead),
                    icon: const Icon(Icons.edit_outlined, size: 14),
                    label: const Text('Edit', style: TextStyle(fontSize: 11)),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                  TextButton.icon(
                    onPressed: () => _showFollowUpDialog(lead),
                    icon: const Icon(Icons.event_repeat_rounded, size: 14, color: Color(0xFFEA580C)),
                    label: const Text('Follow-up', style: TextStyle(fontSize: 11, color: Color(0xFFEA580C))),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                  TextButton.icon(
                    onPressed: () => _showAssignDialog(lead),
                    icon: const Icon(Icons.assignment_ind_rounded, size: 14, color: Color(0xFF6366F1)),
                    label: const Text('Assign', style: TextStyle(fontSize: 11, color: Color(0xFF6366F1))),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                  TextButton.icon(
                    onPressed: () => _handleMoveToBin(lead),
                    icon: const Icon(Icons.delete_outline_rounded, size: 14, color: Colors.redAccent),
                    label: const Text('Bin', style: TextStyle(fontSize: 11, color: Colors.redAccent)),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                ] else ...[
                  TextButton.icon(
                    onPressed: () => _handleRestoreLead(lead),
                    icon: const Icon(Icons.restore_from_trash_rounded, size: 14, color: Color(0xFF16A34A)),
                    label: const Text('Restore', style: TextStyle(fontSize: 11, color: Color(0xFF16A34A))),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                  TextButton.icon(
                    onPressed: () => _handlePermanentDelete(lead),
                    icon: const Icon(Icons.delete_forever_rounded, size: 14, color: Color(0xFFDC2626)),
                    label: const Text('Delete', style: TextStyle(fontSize: 11, color: Color(0xFFDC2626))),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge(CrmStatus status) {
    final color = _getStatusColor(status);
    final icon = _getStatusIcon(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 4),
          Text(
            status.displayName,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildBinStatusBadge(CrmLead lead) {
    if (lead.isDeleted) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.35)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_rounded, size: 11, color: Color(0xFFEF4444)),
            SizedBox(width: 3),
            Text(
              'IN BIN',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFEF4444)),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_rounded, size: 11, color: Color(0xFF10B981)),
          SizedBox(width: 3),
          Text(
            'ACTIVE',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF10B981)),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceBadge(CrmLead lead) {
    final cpName = lead.channelPartnerName ?? lead.customFields['channelPartnerName']?.toString();
    final refName = lead.referenceName ?? lead.customFields['referenceName']?.toString();
    final explicitSource = lead.customFields['Source']?.toString() ??
        lead.customFields['source']?.toString() ??
        lead.customFields['lead_source_type']?.toString() ??
        lead.customFields['leadSource']?.toString() ??
        lead.customFields['lead_source']?.toString();

    if (cpName != null && cpName.trim().isNotEmpty) {
      return _buildTagPill('🤝 CP: ${cpName.trim()}', const Color(0xFFD97706));
    } else if (refName != null && refName.trim().isNotEmpty) {
      return _buildTagPill('👥 Ref: ${refName.trim()}', const Color(0xFF0EA5E9));
    } else if (explicitSource != null && explicitSource.trim().isNotEmpty) {
      return _buildTagPill(explicitSource.trim(), const Color(0xFF6366F1));
    } else if (!lead.isManual && lead.leadSource == 'META') {
      return _buildTagPill('⚡ Meta', const Color(0xFF2563EB));
    } else if (!lead.isManual && lead.leadSource == 'GOOGLE') {
      return _buildTagPill('🔍 Google', const Color(0xFFEA4335));
    } else if (lead.isManual) {
      return _buildTagPill('✏️ Manual', const Color(0xFF8B5CF6));
    } else {
      return _buildTagPill('📊 Excel', const Color(0xFF16A34A));
    }
  }

  Widget _buildTagPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Widget _buildPaginationFooter(bool isDark, Color cardBg, Color borderColor, Color textMuted) {
    final totalPages = (_totalCount / _pageSize).ceil().clamp(1, 9999);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Text(
            'Showing ${(_currentPage - 1) * _pageSize + 1} - ${((_currentPage) * _pageSize).clamp(0, _totalCount)} of $_totalCount leads',
            style: TextStyle(fontSize: 11.5, color: textMuted),
          ),
          const Spacer(),
          // Page size dropdown
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Rows: ', style: TextStyle(fontSize: 11, color: textMuted)),
              DropdownButtonHideUnderline(
                child: NbDropdownButton<int>(
                  value: _pageSize,
                  items: const [
                    DropdownMenuItem(value: 25, child: Text('25', style: TextStyle(fontSize: 11))),
                    DropdownMenuItem(value: 50, child: Text('50', style: TextStyle(fontSize: 11))),
                    DropdownMenuItem(value: 100, child: Text('100', style: TextStyle(fontSize: 11))),
                    DropdownMenuItem(value: 200, child: Text('200', style: TextStyle(fontSize: 11))),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _pageSize = val;
                        _currentPage = 1;
                      });
                      _fetchData();
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            onPressed: _currentPage > 1
                ? () {
                    setState(() => _currentPage--);
                    _fetchData();
                  }
                : null,
            visualDensity: VisualDensity.compact,
          ),
          Text('Page $_currentPage of $totalPages', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded, size: 20),
            onPressed: _currentPage < totalPages
                ? () {
                    setState(() => _currentPage++);
                    _fetchData();
                  }
                : null,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48, color: Colors.red),
            const SizedBox(height: 12),
            const Text(
              'Failed to load Lead Mine records',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage ?? 'An unexpected error occurred.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _fetchData,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  void _openLeadDetail(CrmLead lead) {
    context.go('/crm/lead-mine/${lead.id}', extra: lead);
  }
}
