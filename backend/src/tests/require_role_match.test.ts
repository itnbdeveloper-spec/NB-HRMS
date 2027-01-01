import assert from 'node:assert/strict';
import { roleMatchesAllowed } from '../middleware/rbac';

console.log('--- Running requireRole match tests ---');

assert.equal(roleMatchesAllowed('Admin', ['HR', 'ADMIN', 'HOI']), true);
console.log('  ✓ Admin matches ADMIN');

assert.equal(roleMatchesAllowed('Superadmin', ['HR', 'ADMIN', 'HOI']), true);
console.log('  ✓ Superadmin matches ADMIN routes');

assert.equal(roleMatchesAllowed('System Administrator', ['HR', 'ADMIN', 'HOI']), true);
console.log('  ✓ System Administrator matches ADMIN routes');

assert.equal(roleMatchesAllowed('ITADMIN', ['HR', 'ADMIN', 'HOI']), true);
console.log('  ✓ ITADMIN matches ADMIN routes');

assert.equal(roleMatchesAllowed('HR & Admin', ['HR', 'ADMIN', 'HOI']), true);
console.log('  ✓ HR & Admin matches HR routes');

assert.equal(roleMatchesAllowed('Employee', ['HR', 'ADMIN', 'HOI']), false);
console.log('  ✓ Employee is rejected');

assert.equal(roleMatchesAllowed('ADMIN', ['ADMIN']), true);
console.log('  ✓ legacy ADMIN code still matches');

console.log('requireRole match tests passed');
