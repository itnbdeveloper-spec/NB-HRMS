import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/open_url.dart';
import '../../../../core/utils/platform_file_picker.dart';
import '../../../../core/widgets/nb_searchable_dropdown.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/purchase_repository.dart';
import '../../domain/po_register_filter.dart';
import '../../domain/purchase_models.dart';

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _qty = NumberFormat('#,##0.###', 'en_IN');

class PurchaseOrdersRegisterTab extends StatefulWidget {
  const PurchaseOrdersRegisterTab({super.key});

  @override
  State<PurchaseOrdersRegisterTab> createState() => PurchaseOrdersRegisterTabState();
}

class PurchaseOrdersRegisterTabState extends State<PurchaseOrdersRegisterTab>
    with SingleTickerProviderStateMixin {
  late final TabController _sourceTabs;

  bool get _isUploadedTab => _sourceTabs.index == 1;

  void _onSourceTabChanged() {
    if (mounted) setState(() {});
  }
  ErpPoRegister? _register;
  bool _loading = true;
  String? _error;
  bool _uploading = false;
  String? _downloadingId;

  final _searchCtrl = TextEditingController();
  PoSearchScope _scope = PoSearchScope.all;
  PoGroupBy _groupBy = PoGroupBy.date;
  String? _category;
  String? _project;
  String? _vendor;
  String? _status;
  bool _ongoingOnly = false;
  DateTimeRange? _range;
  bool _showFilters = false;

  PoSearchScope get _effectiveScope => _isUploadedTab &&
          (_scope == PoSearchScope.material || _scope == PoSearchScope.project)
      ? PoSearchScope.all
      : _scope;

  PoGroupBy get _effectiveGroupBy =>
      _isUploadedTab && (_groupBy == PoGroupBy.category || _groupBy == PoGroupBy.project)
          ? PoGroupBy.date
          : _groupBy;

  PoRegisterFilter _filterFor({required bool uploaded}) => PoRegisterFilter(
        query: _searchCtrl.text,
        scope: uploaded && (_scope == PoSearchScope.material || _scope == PoSearchScope.project)
            ? PoSearchScope.all
            : _scope,
        categoryCode: uploaded ? null : _category,
        projectKey: uploaded ? null : _project,
        vendor: _vendor,
        status: uploaded ? null : _status,
        ongoingOnly: !uploaded && _ongoingOnly,
        from: _range?.start,
        to: _range?.end,
      );

  int get _activeFilterCount => [
        if (!_isUploadedTab) ...[
          _category != null,
          _project != null,
          _status != null,
          _ongoingOnly,
        ],
        _vendor != null,
        _range != null,
      ].where((v) => v).length;

  @override
  void initState() {
    super.initState();
    _sourceTabs = TabController(length: 2, vsync: this)..addListener(_onSourceTabChanged);
    reload();
  }

  @override
  void dispose() {
    _sourceTabs
      ..removeListener(_onSourceTabChanged)
      ..dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _clearFilters() {
    setState(() {
      _searchCtrl.clear();
      _scope = PoSearchScope.all;
      _category = null;
      _project = null;
      _vendor = null;
      _status = null;
      _ongoingOnly = false;
      _range = null;
    });
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1990),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: _range,
    );
    if (picked != null && mounted) setState(() => _range = picked);
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final register = await context.read<PurchaseRepository>().listPurchaseOrderRegister();
      if (!mounted) return;
      setState(() {
        _register = register;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> silentReload() async {
    try {
      final register = await context.read<PurchaseRepository>().listPurchaseOrderRegister();
      if (!mounted) return;
      setState(() => _register = register);
    } catch (_) {}
  }

  bool get _canWrite {
    final auth = context.read<AuthBloc>().state;
    return Permissions.canWritePurchase(auth.permissions, auth.user?.role) ||
        Permissions.canApprovePurchase(auth.permissions, auth.user?.role);
  }

  Future<void> _upload() async {
    final picked = await pickFileFromDevice(
      imagesOnly: false,
      extensions: const ['pdf', 'xls', 'xlsx'],
    );
    if (picked == null || !mounted) return;

    final poCtrl = TextEditingController();
    final vendorCtrl = TextEditingController();
    final remarksCtrl = TextEditingController();
    DateTime orderDate = DateTime.now();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: const Text('Upload old PO'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(picked.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: poCtrl,
                      decoration: const InputDecoration(
                        labelText: 'PO number (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: vendorCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Vendor (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () async {
                        final pickedDate = await showDatePicker(
                          context: ctx,
                          initialDate: orderDate,
                          firstDate: DateTime(1990),
                          lastDate: DateTime.now().add(const Duration(days: 365)),
                        );
                        if (pickedDate != null) setLocal(() => orderDate = pickedDate);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'PO date',
                          border: OutlineInputBorder(),
                        ),
                        child: Text(DateFormat('dd/MM/yyyy').format(orderDate)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: remarksCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Remarks (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Upload')),
              ],
            );
          },
        );
      },
    );

    final poNumber = poCtrl.text;
    final vendorName = vendorCtrl.text;
    final remarks = remarksCtrl.text;
    poCtrl.dispose();
    vendorCtrl.dispose();
    remarksCtrl.dispose();
    if (confirmed != true || !mounted) return;

    setState(() => _uploading = true);
    try {
      await context.read<PurchaseRepository>().uploadHistoricalPurchaseOrder(
            bytes: picked.bytes,
            filename: picked.name,
            poNumber: poNumber,
            vendorName: vendorName,
            orderDate: DateFormat('yyyy-MM-dd').format(orderDate),
            remarks: remarks,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Old PO uploaded')),
      );
      _sourceTabs.index = 1;
      await reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _openSystemPo(ErpPoRegisterItem po) async {
    final format = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Download PDF'),
              onTap: () => Navigator.pop(ctx, 'pdf'),
            ),
            ListTile(
              leading: const Icon(Icons.table_view_outlined),
              title: const Text('Download Excel'),
              onTap: () => Navigator.pop(ctx, 'xlsx'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (format == null || !mounted) return;
    try {
      final repo = context.read<PurchaseRepository>();
      final bytes = format == 'pdf'
          ? await repo.exportPurchaseOrderPdf(po.id)
          : await repo.exportPurchaseOrderExcel(po.id);
      final safe = po.displayNumber.replaceAll(RegExp(r'[^\w.-]+'), '_');
      await downloadBytes(
        bytes,
        'PO_$safe.${format == 'pdf' ? 'pdf' : 'xlsx'}',
        mimeType: format == 'pdf'
            ? 'application/pdf'
            : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _downloadUploaded(ErpPoRegisterItem po) async {
    if (_downloadingId != null) return;
    setState(() => _downloadingId = po.id);
    try {
      final file = await context.read<PurchaseRepository>().downloadUploadedPurchaseOrder(
            po.id,
            fallbackFileName: po.fileName,
            fallbackMimeType: po.mimeType,
          );
      await downloadBytes(file.bytes, file.fileName, mimeType: file.mimeType);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  Future<void> _deleteUploaded(ErpPoRegisterItem po) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove uploaded PO?'),
        content: Text(po.displayNumber),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<PurchaseRepository>().deleteUploadedPurchaseOrder(po.id);
      await reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: reload, child: const Text('Retry')),
          ],
        ),
      );
    }

    final allSystem = _register?.system ?? const <ErpPoRegisterItem>[];
    final allUploaded = _register?.uploaded ?? const <ErpPoRegisterItem>[];
    final systemFilter = _filterFor(uploaded: false);
    final uploadedFilter = _filterFor(uploaded: true);
    final system = systemFilter.apply(allSystem);
    final uploaded = uploadedFilter.apply(allUploaded);
    final canWrite = _canWrite;
    final theme = Theme.of(context);
    final totalValue = system.fold<double>(0, (s, p) => s + (p.totalAmount ?? 0));
    final matchedValue = system.fold<double>(
      0,
      (s, p) => s + systemFilter.matchedLines(p).fold<double>(0, (a, l) => a + _lineAmount(l)),
    );

    final systemList = ListView(
      key: const PageStorageKey('po-system-list'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _StatChip(label: 'Purchase orders', value: '${system.length}', color: const Color(0xFF0F766E)),
            _StatChip(
              label: 'PO value',
              value: _money.format(totalValue),
              color: const Color(0xFF7C3AED),
            ),
            if (matchedValue > 0)
              _StatChip(
                label: 'Matched material value',
                value: _money.format(matchedValue),
                color: const Color(0xFFB45309),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (system.isEmpty)
          _EmptyState(
            icon: Icons.receipt_long_outlined,
            text: systemFilter.isActive
                ? 'No purchase orders match these filters.'
                : 'No system-generated purchase orders yet.',
          )
        else
          ..._groupedSystem(system, theme, systemFilter),
      ],
    );

    final uploadedList = ListView(
      key: const PageStorageKey('po-uploaded-list'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF212F3D),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Old purchase orders uploaded as Excel or PDF. They download with the original file name.',
                  style: TextStyle(color: Color(0xFFD6DEE8), fontSize: 13),
                ),
              ),
              if (canWrite) ...[
                const SizedBox(width: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC5A059),
                    foregroundColor: const Color(0xFF212F3D),
                  ),
                  onPressed: _uploading ? null : _upload,
                  icon: _uploading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file),
                  label: const Text('Upload old PO'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (uploaded.isEmpty)
          _EmptyState(
            icon: Icons.folder_open_outlined,
            text: uploadedFilter.isActive
                ? 'No uploaded purchase orders match these filters.'
                : 'No uploaded purchase orders yet. Use Upload old PO to add Excel or PDF files.',
          )
        else
          ..._groupedUploaded(uploaded, canWrite, uploadedFilter),
      ],
    );

    return Column(
      children: [
        Material(
          color: theme.colorScheme.surface,
          child: TabBar(
            controller: _sourceTabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.receipt_long_outlined, size: 18),
                    const SizedBox(width: 6),
                    Text('System POs (${system.length})'),
                  ],
                ),
              ),
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.folder_open_outlined, size: 18),
                    const SizedBox(width: 6),
                    Text('Uploaded POs (${uploaded.length})'),
                  ],
                ),
              ),
            ],
          ),
        ),
        _buildFilterBar(
          _isUploadedTab ? allUploaded : allSystem,
          _isUploadedTab ? uploadedFilter : systemFilter,
          _isUploadedTab ? uploaded.length : system.length,
        ),
        Expanded(
          child: TabBarView(
            controller: _sourceTabs,
            children: [systemList, uploadedList],
          ),
        ),
      ],
    );
  }

  double _lineAmount(ErpPoRegisterLine l) => l.amount ?? (l.qty * (l.rate ?? 0));

  List<MapEntry<String, String>> _sortedOptions(Map<String, String> map) =>
      map.entries.toList()..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));

  Widget _dropdown({
    required String label,
    required String allLabel,
    required String? value,
    required List<MapEntry<String, String>> options,
    required ValueChanged<String?> onChanged,
  }) {
    final present = value == null || options.any((o) => o.key == value);
    return NbDropdownButtonFormField<String?>(
      key: ValueKey('$label-$value'),
      value: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text(allLabel)),
        if (!present) DropdownMenuItem<String?>(value: value, child: Text(value)),
        for (final o in options)
          DropdownMenuItem<String?>(
            value: o.key,
            child: Text(o.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => setState(() => onChanged(v)),
    );
  }

  Widget _buildFilterBar(
    List<ErpPoRegisterItem> all,
    PoRegisterFilter filter,
    int resultCount,
  ) {
    final uploadedTab = _isUploadedTab;
    final categories = <String, String>{};
    final projects = <String, String>{};
    final vendors = <String, String>{};
    final statuses = <String, String>{};
    for (final po in all) {
      for (final l in po.lines) {
        categories.putIfAbsent(
          PoRegisterFilter.categoryKeyOf(l),
          () => PoRegisterFilter.categoryLabelOf(l),
        );
      }
      final pk = PoRegisterFilter.projectKeyOf(po);
      if (pk != null) projects.putIfAbsent(pk, () => po.projectName?.trim() ?? pk);
      final v = PoRegisterFilter.vendorKeyOf(po);
      if (v.isNotEmpty && !vendors.keys.any((k) => k.toLowerCase() == v.toLowerCase())) {
        vendors[v] = v;
      }
      final s = (po.status ?? '').toUpperCase();
      if (s.isNotEmpty) statuses[s] = s.replaceAll('_', ' ');
    }

    final scopeLabels = {
      PoSearchScope.all: 'All fields',
      if (!uploadedTab) PoSearchScope.material: 'Material',
      PoSearchScope.poNumber: 'PO number',
      PoSearchScope.vendor: 'Vendor',
      if (!uploadedTab) PoSearchScope.project: 'Project',
    };
    final groupLabels = {
      PoGroupBy.date: 'Date',
      if (!uploadedTab) PoGroupBy.project: 'Project',
      PoGroupBy.vendor: 'Vendor',
      if (!uploadedTab) PoGroupBy.category: 'Material type',
    };
    final theme = Theme.of(context);
    final fmt = DateFormat('dd MMM yyyy');

    return Material(
      color: theme.colorScheme.surface,
      elevation: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              final cols = w >= 1100 ? 4 : w >= 720 ? 3 : w >= 420 ? 2 : 1;
              final cellW = (w - (cols - 1) * 10) / cols;
              final wide = w >= 720;

              final search = TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: _effectiveScope != PoSearchScope.all
                      ? 'Search by ${scopeLabels[_effectiveScope]!.toLowerCase()}…'
                      : uploadedTab
                          ? 'Search PO number, vendor, file name or remarks…'
                          : 'Search material (e.g. TMT), PO number, vendor, project…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_searchCtrl.clear),
                        ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              );
              final scope = NbDropdownButtonFormField<PoSearchScope>(
                key: ValueKey('scope-$uploadedTab-$_effectiveScope'),
                value: _effectiveScope,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Search in',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final e in scopeLabels.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _scope = v ?? PoSearchScope.all),
              );
              final group = NbDropdownButtonFormField<PoGroupBy>(
                key: ValueKey('group-$uploadedTab-$_effectiveGroupBy'),
                value: _effectiveGroupBy,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Group by',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final e in groupLabels.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _groupBy = v ?? PoGroupBy.date),
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wide)
                    Row(
                      children: [
                        Expanded(child: search),
                        const SizedBox(width: 10),
                        SizedBox(width: 160, child: scope),
                        const SizedBox(width: 10),
                        SizedBox(width: 160, child: group),
                      ],
                    )
                  else ...[
                    search,
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: scope),
                        const SizedBox(width: 10),
                        Expanded(child: group),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilterChip(
                        avatar: const Icon(Icons.tune, size: 16),
                        label: Text(_activeFilterCount == 0 ? 'Filters' : 'Filters ($_activeFilterCount)'),
                        selected: _showFilters,
                        showCheckmark: false,
                        onSelected: (v) => setState(() => _showFilters = v),
                      ),
                      if (!uploadedTab)
                        FilterChip(
                          label: const Text('Ongoing projects'),
                          selected: _ongoingOnly,
                          onSelected: (v) => setState(() => _ongoingOnly = v),
                        ),
                      if (filter.isActive) ...[
                        Text(
                          '$resultCount of ${all.length} POs',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextButton.icon(
                          onPressed: _clearFilters,
                          icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                          label: const Text('Clear all'),
                        ),
                      ],
                    ],
                  ),
                  if (_showFilters) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        if (!uploadedTab)
                        SizedBox(
                          width: cellW,
                          child: _dropdown(
                            label: 'Material type',
                            allLabel: 'All material types',
                            value: _category,
                            options: _sortedOptions(categories),
                            onChanged: (v) => _category = v,
                          ),
                        ),
                        if (!uploadedTab)
                        SizedBox(
                          width: cellW,
                          child: _dropdown(
                            label: 'Project',
                            allLabel: 'All projects',
                            value: _project,
                            options: _sortedOptions(projects),
                            onChanged: (v) => _project = v,
                          ),
                        ),
                        SizedBox(
                          width: cellW,
                          child: _dropdown(
                            label: 'Vendor',
                            allLabel: 'All vendors',
                            value: _vendor,
                            options: _sortedOptions(vendors),
                            onChanged: (v) => _vendor = v,
                          ),
                        ),
                        if (!uploadedTab)
                        SizedBox(
                          width: cellW,
                          child: _dropdown(
                            label: 'PO status',
                            allLabel: 'All statuses',
                            value: _status,
                            options: _sortedOptions(statuses),
                            onChanged: (v) => _status = v,
                          ),
                        ),
                        SizedBox(
                          width: cellW,
                          child: InkWell(
                            onTap: _pickRange,
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'PO date',
                                border: const OutlineInputBorder(),
                                isDense: true,
                                suffixIcon: _range == null
                                    ? const Icon(Icons.date_range_outlined)
                                    : IconButton(
                                        tooltip: 'Clear dates',
                                        icon: const Icon(Icons.close),
                                        onPressed: () => setState(() => _range = null),
                                      ),
                              ),
                              child: Text(
                                _range == null
                                    ? 'Any date'
                                    : '${fmt.format(_range!.start)} – ${fmt.format(_range!.end)}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _groupedUploaded(
    List<ErpPoRegisterItem> items,
    bool canWrite,
    PoRegisterFilter filter,
  ) {
    return _grouped(
      items,
      filter,
      (po) => _UploadedPoCard(
        po: po,
        downloading: _downloadingId == po.id,
        canWrite: canWrite,
        onDownload: () => _downloadUploaded(po),
        onDelete: () => _deleteUploaded(po),
      ),
    );
  }

  List<Widget> _groupedSystem(
    List<ErpPoRegisterItem> items,
    ThemeData theme,
    PoRegisterFilter filter,
  ) {
    return _grouped(items, filter, (po) {
      final matched = filter.matchedLines(po);
      final shown = matched.isNotEmpty ? matched : po.lines;
      final preview = shown.take(matched.isNotEmpty ? 6 : 3).toList();
      final date = po.orderDate ?? po.createdAt;
      return Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.7)),
        ),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: const Color(0xFF0F766E).withValues(alpha: 0.12),
            child: const Icon(Icons.receipt_long_outlined, color: Color(0xFF0F766E)),
          ),
          title: Text(po.displayNumber, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  if (_groupBy != PoGroupBy.date && date != null) DateFormat('dd MMM yyyy').format(date),
                  if ((po.vendorName ?? '').trim().isNotEmpty) po.vendorName!.trim(),
                  if ((po.projectName ?? '').trim().isNotEmpty) po.projectName!.trim(),
                  if ((po.status ?? '').trim().isNotEmpty) po.status!.trim(),
                  if (po.totalAmount != null) _money.format(po.totalAmount),
                ].join(' · '),
              ),
              if (preview.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final l in preview)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: (matched.isNotEmpty ? const Color(0xFFC5A059) : const Color(0xFF64748B))
                              .withValues(alpha: matched.isNotEmpty ? 0.18 : 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${l.label} — ${_qty.format(l.qty)}${(l.unitCode ?? '').isEmpty ? '' : ' ${l.unitCode}'}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: matched.isNotEmpty ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                    if (shown.length > preview.length)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                          '+${shown.length - preview.length} more',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
          trailing: const Icon(Icons.download_outlined),
          onTap: () => _openSystemPo(po),
        ),
      );
    });
  }

  List<Widget> _grouped(
    List<ErpPoRegisterItem> items,
    PoRegisterFilter filter,
    Widget Function(ErpPoRegisterItem po) builder,
  ) {
    final groupBy = items.isNotEmpty &&
            items.first.isUploaded &&
            (_groupBy == PoGroupBy.category || _groupBy == PoGroupBy.project)
        ? PoGroupBy.date
        : _groupBy;
    if (groupBy == PoGroupBy.date) {
      return _groupedByDate(items, builder, expandAll: filter.isActive);
    }
    final groups = groupPoRegister(items, groupBy, filter: filter);
    return [
      for (final g in groups)
        Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
          ),
          child: ExpansionTile(
            key: PageStorageKey('po-${_groupBy.name}-${g.label}-${filter.isActive}-${items.first.source}'),
            initiallyExpanded: filter.isActive || groups.length <= 3,
            title: Text(g.label, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(
              '${g.items.length} PO${g.items.length == 1 ? '' : 's'}'
              '${g.total > 0 ? ' · ${_money.format(g.total)}' : ''}',
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            children: [for (final po in g.items) builder(po)],
          ),
        ),
    ];
  }

  List<Widget> _groupedByDate(
    List<ErpPoRegisterItem> items,
    Widget Function(ErpPoRegisterItem po) builder, {
    bool expandAll = false,
  }) {
    final byYear = <int, Map<int, Map<int, List<ErpPoRegisterItem>>>>{};
    for (final po in items) {
      final d = po.orderDate ?? po.createdAt ?? DateTime.now();
      byYear.putIfAbsent(d.year, () => {});
      byYear[d.year]!.putIfAbsent(d.month, () => {});
      byYear[d.year]![d.month]!.putIfAbsent(d.day, () => []);
      byYear[d.year]![d.month]![d.day]!.add(po);
    }
    final years = byYear.keys.toList()..sort((a, b) => b.compareTo(a));
    final widgets = <Widget>[];
    for (final year in years) {
      final months = byYear[year]!.keys.toList()..sort((a, b) => b.compareTo(a));
      widgets.add(
        Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
          ),
          child: ExpansionTile(
            key: PageStorageKey('po-y-$year-$expandAll-${items.first.source}'),
            initiallyExpanded: expandAll || year == years.first,
            title: Text('$year', style: const TextStyle(fontWeight: FontWeight.w800)),
            children: [
              for (final month in months)
                ExpansionTile(
                  key: PageStorageKey('po-m-$year-$month-$expandAll-${items.first.source}'),
                  initiallyExpanded: expandAll || (year == years.first && month == months.first),
                  title: Text(
                    DateFormat('MMMM').format(DateTime(year, month)),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  children: [
                    for (final day in (byYear[year]![month]!.keys.toList()..sort((a, b) => b.compareTo(a))))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6, top: 4),
                              child: Text(
                                DateFormat('dd MMM yyyy').format(DateTime(year, month, day)),
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            for (final po in byYear[year]![month]![day]!) builder(po),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    return widgets;
  }
}

class _UploadedPoCard extends StatelessWidget {
  const _UploadedPoCard({
    required this.po,
    required this.downloading,
    required this.canWrite,
    required this.onDownload,
    required this.onDelete,
  });

  final ErpPoRegisterItem po;
  final bool downloading;
  final bool canWrite;
  final VoidCallback onDownload;
  final VoidCallback onDelete;

  bool get _isPdf => (po.fileName ?? '').toLowerCase().endsWith('.pdf');

  @override
  Widget build(BuildContext context) {
    final accent = _isPdf ? const Color(0xFFB91C1C) : const Color(0xFF047857);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accent.withValues(alpha: 0.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: accent.withValues(alpha: 0.12),
              child: Icon(
                _isPdf ? Icons.picture_as_pdf_outlined : Icons.table_view_outlined,
                color: accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(po.displayNumber, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if ((po.vendorName ?? '').trim().isNotEmpty) po.vendorName!.trim(),
                      if ((po.fileName ?? '').trim().isNotEmpty) po.fileName!.trim(),
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12),
                  ),
                  if ((po.remarks ?? '').trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        po.remarks!.trim(),
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text(_isPdf ? 'PDF' : 'Excel'),
              backgroundColor: accent.withValues(alpha: 0.1),
              labelStyle: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 11),
            ),
            IconButton(
              tooltip: 'Download original file',
              onPressed: downloading ? null : onDownload,
              icon: downloading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_outlined),
            ),
            if (canWrite)
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
              ),
          ],
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
          Text(value, style: TextStyle(fontSize: 18, color: color, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55)),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
