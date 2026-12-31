import assert from 'node:assert/strict';
import {
  defaultDeskSalesManagerId,
  managerChangeRequiresReason,
  shouldSyncSalesLeadOnCheckIn,
} from '../modules/visitors/visitorSalesDesk';

console.log('--- Running visitor sales desk tests ---');

assert.equal(defaultDeskSalesManagerId({ assignedToId: 12, telecallerId: 7 }), 12);
console.log('  ✓ keeps existing sales manager');

assert.equal(defaultDeskSalesManagerId({ assignedToId: null, telecallerId: 7 }), 7);
console.log('  ✓ defaults allocated manager to telecaller');

assert.equal(defaultDeskSalesManagerId({}), null);
console.log('  ✓ returns null when neither manager nor telecaller exists');

assert.equal(
  managerChangeRequiresReason({ selectedAssignedToId: 9, currentAssignedToId: 9, telecallerId: 7 }),
  false,
);
console.log('  ✓ no reason when allocated manager stays the same');

assert.equal(
  managerChangeRequiresReason({ selectedAssignedToId: 11, currentAssignedToId: 9, telecallerId: 7 }),
  true,
);
console.log('  ✓ reason required when allocated manager changes');

assert.equal(
  managerChangeRequiresReason({ selectedAssignedToId: 11, currentAssignedToId: null, telecallerId: 7 }),
  true,
);
console.log('  ✓ reason required when first allocation differs from telecaller');

assert.equal(shouldSyncSalesLeadOnCheckIn({ isSiteVisit: true }), true);
assert.equal(shouldSyncSalesLeadOnCheckIn({ crmLeadId: 'lead-1' }), true);
assert.equal(shouldSyncSalesLeadOnCheckIn({ visitorType: 'OTHER' }), false);
console.log('  ✓ sales lead sync runs for site visits and CRM-linked visitors');

console.log('visitor sales desk tests passed');
