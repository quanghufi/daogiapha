---
project: AncestorTree
path: docs/05-test/TEST-PLAN.md
type: test
version: 2.0.0
updated: 2026-02-24
owner: "@tester"
status: active
---

# Test Plan

## Overview

This document is the active verification contract for AncestorTree production
hardening. It intentionally lists only scripts that exist in
`frontend/package.json`.

Production topology is Vercel plus Supabase Cloud (Auth, PostgreSQL, and
Storage). Docker/Podman referenced by the database commands below is only the
local/CI Supabase test harness and is not a production hosting requirement.

## Test Categories

### 1. Unit Tests
- Component rendering
- Utility functions
- Form validation
- Storage path and signed-URL resolution
- Backup v1/v2 normalization, checksums, and admin route contracts

### 2. Integration Tests  
- API integration with Supabase
- Authentication flow
- Data fetching

### 3. E2E Tests
- User registration/login
- Tree navigation
- Member CRUD operations
- Viewer privacy masking and contribution deep-link
- Tree zoom and mapping dialog remount
- Admin backup/restore/reset and orphan preview flows

### 4. Database contracts
- pgTAP role/profile authorization
- people visibility and six-field masking
- scoped-editor subtree/anchor writes
- contribution review atomicity and admin operations
- direct table/storage access lockdown

## Test Checklist

### Frontend
- [ ] `pnpm lint` (0 errors, 0 warnings)
- [ ] `pnpm typecheck`
- [ ] `pnpm test:unit --run`
- [ ] `pnpm build`
- [ ] `pnpm test:e2e`

### Authentication
- [ ] Registration form
- [ ] Login form
- [ ] Session persistence
- [ ] Protected routes

### Tree View
- [ ] Tree rendering
- [ ] Node interaction
- [ ] Zoom/pan controls

## Tools

- **Framework:** Vitest
- **E2E:** Playwright
- **Coverage:** V8

## Running Tests

```bash
cd frontend
pnpm install --frozen-lockfile
pnpm db:start
pnpm db:reset
pnpm lint
pnpm typecheck
pnpm test:unit --run
pnpm test:db
pnpm build
pnpm test:e2e
pnpm db:stop
```

`db:start`, `db:reset`, `test:db`, and the local E2E run require Docker or
Podman. If the runtime is unavailable, record the exact command and error; do
not mark the database or E2E gate as passed.

`supabase/seed.sql` provisions local-only accounts for the Playwright privacy
matrix (`viewer@example.test`, `linked-viewer@example.test`,
`scoped-editor@example.test`, and `admin@example.test`). They all use the
deterministic password in the seed; set `E2E_PASSWORD` only when overriding it
for a local test run. These identities and the password must never be used in
production.
