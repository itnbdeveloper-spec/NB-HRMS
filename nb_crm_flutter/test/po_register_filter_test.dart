import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/features/erp/domain/po_register_filter.dart';
import 'package:nb_crm_flutter/features/erp/domain/purchase_models.dart';

ErpPoRegisterItem _po(
  String no, {
  String vendor = 'Vendor A',
  String project = 'P1',
  String projectStatus = 'ACTIVE',
  List<ErpPoRegisterLine> lines = const [],
}) =>
    ErpPoRegisterItem(
      source: 'SYSTEM',
      id: no,
      poNumber: no,
      vendorName: vendor,
      projectId: project,
      projectName: project,
      projectStatus: projectStatus,
      projectActive: true,
      status: 'OPEN',
      orderDate: DateTime(2026, 12, 20),
      totalAmount: 100,
      lines: lines,
    );

void main() {
  const tmt = ErpPoRegisterLine(
    id: '1',
    itemName: 'TMT Bar 12mm',
    categoryCode: 'STEEL',
    categoryName: 'Steel',
    qty: 10,
  );
  const cement = ErpPoRegisterLine(
    id: '2',
    itemName: 'OPC Cement',
    categoryCode: 'CEMENT',
    categoryName: 'Cement',
    qty: 5,
  );
  final items = [
    _po('PO/1', lines: [tmt, cement]),
    _po('PO/2', vendor: 'Shubh Hardware', project: 'P2', lines: [cement]),
    _po('PO/3', project: 'P3', projectStatus: 'COMPLETED', lines: [tmt]),
  ];

  test('searches material across ongoing projects', () {
    const f = PoRegisterFilter(query: 'tmt', ongoingOnly: true);
    final r = f.apply(items);
    expect(r.map((e) => e.id), ['PO/1']);
    expect(f.matchedLines(r.first), [tmt]);
  });

  test('scopes search and combines filters', () {
    expect(const PoRegisterFilter(query: 'PO/2', scope: PoSearchScope.poNumber).apply(items).single.id, 'PO/2');
    expect(const PoRegisterFilter(query: 'shubh', scope: PoSearchScope.vendor).apply(items).single.id, 'PO/2');
    expect(const PoRegisterFilter(query: 'P3', scope: PoSearchScope.project).apply(items).single.id, 'PO/3');
    expect(const PoRegisterFilter(categoryCode: 'STEEL').apply(items).length, 2);
    expect(const PoRegisterFilter(categoryCode: 'CEMENT', projectKey: 'P2').apply(items).single.id, 'PO/2');
    expect(PoRegisterFilter(from: DateTime(2026, 12, 21)).apply(items), isEmpty);
  });

  test('groups by material type', () {
    final g = groupPoRegister(items, PoGroupBy.category);
    expect(g.map((e) => e.label), ['Cement', 'Steel']);
    expect(g.last.items.length, 2);
  });
}
