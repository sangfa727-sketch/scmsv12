# OWIS-aligned International School Billing

## Reference policy and scope
Primary reference: One World International School Singapore official fee schedule, official school-bus guidance, and the OWIS Digital Campus Student Handbook 2025-26. These sources are campus- and academic-year-specific. The system must store policy versions by school/campus/academic year and must not hard-code OWIS SGD amounts or Singapore GST into another school's ledger.

This is a workflow implementation reference, not a claim that SCMS is affiliated with OWIS or that every OWIS campus uses identical terms.

## Verified reference rules (OWIS Digital Campus / Punggol, 2025-26 unless noted)
- Academic-year school fees are split into three fee instalments and three invoices:
  - August-November: invoice/payment window June 1-25; withdrawal cutoff 30 days before course commencement.
  - December-March: invoice/payment window October 1-25; withdrawal cutoff September 30.
  - April-July: invoice/payment window February 1-25; withdrawal cutoff January 31.
  - New contracts generated after the published first instalment window use the contract/invoice date as the due date.
- Fees are due by the date on the invoice/student contract.
- Late fee is charged for each month or part-month outstanding, as specified in the applicable contract.
- After enrolment, school-fee payment is generally via Interbank GIRO; first enrolment payments have additional permitted methods.
- Non-GIRO and dishonoured payment surcharges are contract/schedule-driven.
- Application fee refundability is governed by the published contract exception.
- School bus is optional and zone/route priced. Campus fee tables differ (Nanyang/Punggol/Newton; one-way/two-way availability differs).
- Punggol handbook: bus start request requires five working days; cancellation requires one calendar month's notice; reapplication and reactivation charges may apply; mid-semester zone changes/cancellation do not automatically produce adjustment/refund. Refunds are governed by the signed Student Contract.
- Refunds/withdrawals must follow the signed Student Contract and its refund schedule; never infer refund eligibility from payment status alone.

## Product requirements
1. Versioned school/campus/academic-year fee schedules.
2. Student fee contract lifecycle: draft, issued, signed, superseded, cancelled; preserve immutable accepted fee terms and due-date rules.
3. Academic fee instalment schedule with service period, invoice window, due date rule, withdrawal cutoff and campus.
4. Fee catalogue supports annual, semester, term, monthly, one-time and custom frequencies. Legacy `is_recurring` is not enough to infer an exact cadence; migrate ambiguous legacy recurring items as `custom` for review.
5. Optional service enrollment has request, approval, start, stop, suspension and reactivation workflow.
6. Transport pricing supports campus-specific zone, distance band, route, one-way/two-way where offered, capacity and start lead time.
7. Bus cancellation notice, cut-off dates, no-adjustment rules and reactivation fee must be policy-versioned and contract-bound.
8. Invoice schedule is idempotent. A single student contract/installment or service period cannot be invoiced twice.
9. Payment channels and payment reconciliation are recorded. Subsequent payment method restrictions are policy-controlled; do not assume GIRO is available in every country.
10. Late fee, returned-payment fee, non-GIRO surcharge and taxes are separate configurable charge rules, never hard-coded as SGD.
11. Refunds, credit notes and payment reversals are separate ledger entries. Never physically delete payment history.
12. Service activation is separate from invoice issuance. A bus assignment also requires route/seat approval and effective dates.
13. Role permissions, school/campus tenant isolation, audit log and parent-facing statements are mandatory.

## Current PR scope
This PR adds the additive database foundation:
- Fee catalogue metadata with safe legacy cadence mapping.
- Student service enrolment and service billing period records supporting term/semester/annual/custom periods (not monthly-only).
- Student fee contract snapshots.
- Campus-specific academic fee instalment schedule.
- Invoice item to service-period linkage.
- RLS and browser-role privilege restrictions.
- Isolated PostgreSQL runtime test.

## Explicitly not complete yet
Session-bound RPCs, finance UI, contract issue/sign flow, invoice generation, GIRO/payment gateway integration, late-fee automation, refund schedule engine, bus-zone pricing/assignment, parent portal workflows, accounting ledger/reconciliation and full E2E are follow-on implementation work. Do not mark Billing Production Ready until all are implemented and verified.
