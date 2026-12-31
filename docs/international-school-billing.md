# International School Billing — Service Billing Foundation

## Status
This is the additive database foundation only. It is not yet the complete service billing workflow and must not be described as Production-ready until the follow-on RPC, UI, payment lifecycle, and end-to-end tests are complete.

## Default policy
- Optional monthly services use **Next-Month Start + Prepaid Full-Month**.
- A request made during June starts on July 1; July is billed as a full month.
- No mid-month proration is performed.
- Existing tuition, annual enrollment, term fees, invoices, and payments retain their current behavior.
- Service enrollment state is separate from invoice/payment state.
- Cancellation takes effect at a paid-period boundary; refunds/credits require an explicit financial adjustment workflow, not deletion of payment rows.

## Data model
- `fee_items`: existing fee catalog extended with billing frequency, optional-service flag, approval requirement, and service category.
- `student_service_enrollments`: student-level service agreement, start/end dates, frozen price/quantity/frequency, lifecycle status, and cancellation intent.
- `service_billing_periods`: one immutable monthly/term/annual period per enrollment, with unique period and invoice linkage.
- `invoice_items.service_billing_period_id`: ties an existing invoice line to the exact service period.

## Safety invariants
- Existing invoices/payments are not rewritten.
- Fee catalog rows are not deleted; deactivation is preferred.
- No direct browser table access is granted; RLS is enabled and direct privileges are revoked.
- Unique enrollment+period and invoice-item period constraints prevent duplicate period billing.
- Invoice deletion is restricted while a service period references it.
- Cross-school ownership must be enforced by every follow-on SECURITY DEFINER RPC using the server-bound web session school, not client-supplied school IDs.
- Payment reversals/refunds must be additive ledger records; never physically delete historical payments.

## Follow-on implementation gates
1. Session-bound RPCs for service request/approval, period invoice generation, cancellation, suspension/reactivation, and read models.
2. UI for catalog configuration, student service enrollment, period preview, invoice/payment status, cancellation and history.
3. Payment integration and service activation/renewal rules; no automatic service activation based only on invoice creation.
4. Refund/credit-note ledger and reconciliation.
5. Transport route/seat-capacity integration and meal plan/usage rules.
6. Isolated PostgreSQL runtime tests, frontend regression tests, cross-school authorization tests, CI green, then PR review.
7. Production preflight and separate explicit approval before any Production migration.
