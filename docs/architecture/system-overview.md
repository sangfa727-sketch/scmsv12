# SCMS v12 System Architecture Overview

## Purpose

SCMS is a multi-tenant School Class Management System. Each school is a tenant boundary. Data access must be restricted by school, user role, assigned classes/subjects, explicit permissions, and record ownership.

## Application surfaces

- Main school web application: `index.html`.
- Parent-facing web application: `parent.html`.
- Admission workflows: integrated into the school application and supporting APIs.
- Telegram Native/TWA: deliberately disabled and out of current scope.
- AI workflows: retained as future product scope; implementation is deferred until the manual system is production-ready.

## Trust boundaries

1. Browser: untrusted client. Any request can be replayed or modified through DevTools or direct HTTP.
2. Authentication: establishes identity/session; it does not by itself authorize access to every school record.
3. RPC/API: validates session, role, school, class/subject assignment, permission, and target record.
4. PostgreSQL: owns tenant and record authorization, constraints, and transaction integrity.
5. Storage: private-by-default for sensitive assets; object access must be authorized and short-lived.
6. Edge Functions: validate caller identity and authorization before privileged service-role operations.

## Mandatory invariants

- School A cannot read or modify School B data.
- Teachers can access only their assigned classes and authorized subjects.
- Direct RPC/API calls must enforce the same rules as the UI.
- Parent sessions are limited to linked student records and explicitly permitted parent workflows.
- Admission and student photos must not be returned as long-lived public URLs in browser RPC payloads.
- Authorization failures must fail closed.
- Privileged functions must pin `search_path`, use least-privilege grants, and validate inputs.
- Native/TWA entry points remain disabled unless a separately scoped future project explicitly authorizes them.

## Change review

Every database or authorization change requires:
- before/after permission behavior;
- tenant/class/subject negative tests;
- direct API/RPC bypass tests;
- grant and SECURITY DEFINER review;
- data minimization review;
- migration ordering and rollback/recovery analysis.
