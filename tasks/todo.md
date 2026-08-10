# AncestorTree Production Hardening

- [completed] Gate 1 — test harness và canonical database (279 pgTAP assertions; runtime blocked here because Docker/Podman is unavailable)
- [completed] Gate 2 — authorization, privacy và application flow (expand/lockdown RPC/view boundary, capability UI, cursor pagination)
- [completed] Gate 2B — storage privacy (object paths, signed URLs, private media/documents, orphan preview/delete)
- [completed] Gate 3 — runtime, lint và admin data safety (tree hooks, client split, transactional backup/restore/reset, admin audit)
- [completed] Gate 4 — CI, tài liệu và bàn giao production (CI workflow, active test plan, rollout runbook, smoke E2E)
- [in_progress] Full verification và final code review (local database/E2E runtime still requires Docker/Podman)

## Quality gates

- [x] `pnpm lint` — 0 error, 0 warning
- [x] `pnpm typecheck`
- [x] `pnpm test:unit --run`
- [blocked] `pnpm db:reset` — Docker/Podman unavailable in this environment
- [blocked] `pnpm test:db` — local Supabase endpoint unavailable
- [x] `pnpm build`
- [blocked] `pnpm test:e2e` — local Supabase is unavailable and this machine has no Playwright Chromium binary; `pnpm exec playwright test --list` lists all 9 smoke/privacy tests
- [x] `git diff --check`
- [x] Không track secret hoặc `task_artifacts/`

## Handoff notes

- No Supabase production credentials were requested, searched for, or used.
- Apply the canonical migrations only through the production runbook; never run
  `full-migration.sql` or local reset against production.
- Before merge/release, rerun the blocked database and E2E gates on a machine
  with Docker or Podman and local Supabase available; do not mark them green
  from static checks alone.
