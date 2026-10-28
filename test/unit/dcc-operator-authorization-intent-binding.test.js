'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { authorizeDeveloperAction } = require('../../school-website/server/developer-operator-authorization');

const NOW = Date.parse('2026-10-27T12:00:00.000Z');
const INTENT = 'a'.repeat(64);

function baseContext(overrides = {}) {
  return {
    now: NOW,
    identity: { verified: true, userId: 'operator-1' },
    session: { revoked: false, expiresAt: '2026-10-27T13:00:00.000Z' },
    operator: {
      userId: 'operator-1',
      status: 'active',
      capabilities: ['clients.suspend'],
      scope: { type: 'platform', schoolIds: [] }
    },
    actionPolicies: {
      'clients.suspend': {
        enabled: true,
        targetRequired: true,
        requiresApproval: true
      }
    },
    approval: {
      id: 'approval-1',
      status: 'approved',
      action: 'clients.suspend',
      targetType: 'client',
      targetId: 'client-7',
      targetSchoolId: 'school-3',
      intentSha256: INTENT,
      requestedBy: 'operator-1',
      approvedBy: 'operator-2',
      consumedAt: null,
      expiresAt: '2026-10-27T12:30:00.000Z'
    },
    approvalApprover: {
      userId: 'operator-2',
      status: 'active',
      capabilities: ['approve:clients.suspend'],
      scope: { type: 'platform', schoolIds: [] }
    },
    ...overrides
  };
}

function validRequest(overrides = {}) {
  return {
    action: 'clients.suspend',
    targetSchoolId: 'school-3',
    targetType: 'client',
    targetId: 'client-7',
    intentSha256: INTENT,
    approvalId: 'approval-1',
    ...overrides
  };
}

test('disabled or missing policy cannot authorize an action even when operator has capability', () => {
  const disabled = baseContext({
    actionPolicies: { 'clients.suspend': { enabled: false, targetRequired: true, requiresApproval: true } }
  });
  assert.deepEqual(authorizeDeveloperAction(disabled, validRequest()), {
    allowed: false,
    reason: 'action_disabled'
  });

  const missing = baseContext({ actionPolicies: {} });
  assert.equal(authorizeDeveloperAction(missing, validRequest()).allowed, false);
});

test('approval must bind exact action, target type, target id, school, and intent digest', () => {
  assert.equal(authorizeDeveloperAction(baseContext(), validRequest()).allowed, true);

  for (const request of [
    validRequest({ targetType: 'subscription' }),
    validRequest({ targetId: 'client-other' }),
    validRequest({ targetSchoolId: 'school-other' }),
    validRequest({ intentSha256: 'b'.repeat(64) })
  ]) {
    assert.equal(authorizeDeveloperAction(baseContext(), request).reason, 'approval_binding_mismatch');
  }
});

test('approval requires a well-formed intent digest and exact approval id', () => {
  assert.equal(
    authorizeDeveloperAction(baseContext(), validRequest({ intentSha256: 'not-a-hash' })).reason,
    'intent_hash_required'
  );
  assert.equal(
    authorizeDeveloperAction(baseContext(), validRequest({ approvalId: 'approval-other' })).reason,
    'approval_required'
  );
});

test('approval fails closed for self-approval, unauthorized approver, consumption, and expiry', () => {
  const selfApproved = baseContext({
    approval: { ...baseContext().approval, approvedBy: 'operator-1' }
  });
  assert.equal(authorizeDeveloperAction(selfApproved, validRequest()).reason, 'independent_approval_required');

  const noGrant = baseContext({
    approvalApprover: { ...baseContext().approvalApprover, capabilities: [] }
  });
  assert.equal(authorizeDeveloperAction(noGrant, validRequest()).reason, 'approver_capability_denied');

  const consumed = baseContext({
    approval: { ...baseContext().approval, consumedAt: '2026-10-27T11:59:00.000Z' }
  });
  assert.equal(authorizeDeveloperAction(consumed, validRequest()).reason, 'approval_already_consumed');

  const expired = baseContext({
    approval: { ...baseContext().approval, expiresAt: '2026-10-27T11:59:00.000Z' }
  });
  assert.equal(authorizeDeveloperAction(expired, validRequest()).reason, 'approval_expired');
});

test('school-scoped operators cannot authorize cross-school targets', () => {
  const context = baseContext({
    operator: {
      userId: 'operator-1',
      status: 'active',
      capabilities: ['clients.suspend'],
      scope: { type: 'schools', schoolIds: ['school-3'] }
    }
  });
  assert.equal(authorizeDeveloperAction(context, validRequest({ targetSchoolId: 'school-4' })).reason, 'cross_tenant_denied');
});
