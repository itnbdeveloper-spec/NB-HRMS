import assert from 'node:assert/strict';
import {
  computeSmsAlertLevel,
  computeSmsSegments,
  defaultSmsSendOn,
  normalizeIndianMobile91,
  parseSmsSendOn,
  smsCrmEventAllowed,
  smsEventAllowed,
} from '../modules/crm/sms.service';

console.log('--- Running MSG91 SMS normalization & usage/alert tests ---');

assert.equal(normalizeIndianMobile91('9876543210'), '919876543210');
assert.equal(normalizeIndianMobile91('+91 98765-43210'), '919876543210');
assert.equal(normalizeIndianMobile91('09876543210'), '919876543210');
assert.equal(normalizeIndianMobile91('12345'), '');

assert.equal(computeSmsSegments('Hello!'), 1);
assert.equal(computeSmsSegments('a'.repeat(160)), 1);
assert.equal(computeSmsSegments('a'.repeat(161)), 2);

assert.equal(computeSmsAlertLevel(50, 80), 'OK');
assert.equal(computeSmsAlertLevel(80, 80), 'WARNING');
assert.equal(computeSmsAlertLevel(90, 80), 'CRITICAL');
assert.equal(computeSmsAlertLevel(100, 80), 'EXHAUSTED');

const defaults = defaultSmsSendOn();
assert.equal(defaults.visitorCheckIn, true);
assert.equal(defaults.visitorSchedule, true);
assert.equal(defaults.preSalesLead, false);
assert.equal(defaults.crmAutomation, false);

const parsed = parseSmsSendOn(null);
assert.deepEqual(parsed, defaults);
assert.equal(parseSmsSendOn('{"preSalesLead":true}').preSalesLead, true);
assert.equal(parseSmsSendOn('{"visitorCheckIn":false}').visitorCheckIn, false);

assert.equal(smsEventAllowed('TEST', defaults), true);
assert.equal(smsEventAllowed('VISITOR_CHECK_IN', defaults), true);
assert.equal(smsEventAllowed('VISITOR_ENTRY_CODE', defaults), true);
assert.equal(smsEventAllowed('LEAD_CREATED', defaults), false);
assert.equal(smsEventAllowed('LEAD_ASSIGNED', defaults), false);
assert.equal(smsEventAllowed('LEAD_CREATED', { ...defaults, preSalesLead: true }), true);
assert.equal(smsCrmEventAllowed('LEAD_CREATED', defaults), false);
assert.equal(smsCrmEventAllowed('LEAD_CREATED', { ...defaults, preSalesLead: true }), true);
assert.equal(smsCrmEventAllowed('TEST', defaults), false);
assert.equal(smsCrmEventAllowed('VISITOR_CHECK_IN', defaults), false);
assert.equal(smsCrmEventAllowed('LEAD_ASSIGNED', defaults), false);
assert.equal(smsCrmEventAllowed('LEAD_ASSIGNED', { ...defaults, crmAutomation: true }), true);

console.log('All MSG91 SMS helper & quota alert tests passed.');
