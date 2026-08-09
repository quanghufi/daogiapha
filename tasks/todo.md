# AncestorTree Production Hardening

- [in_progress] Gate 1 — test harness và canonical database (static complete; DB runtime blocked: Docker/Podman unavailable)
- [in_progress] Gate 2 — authorization, privacy và application flow (security expand/lockdown + core data layer in review)
- [pending] Gate 2B — storage privacy
- [pending] Gate 3 — runtime, lint và admin data safety
- [pending] Gate 4 — CI, tài liệu và bàn giao production
- [pending] Full verification và final code review

## Quality gates

- [ ] `pnpm lint` — 0 error, 0 warning
- [ ] `pnpm typecheck`
- [ ] `pnpm test:unit --run`
- [ ] `pnpm db:reset`
- [ ] `pnpm test:db`
- [ ] `pnpm build`
- [ ] `pnpm test:e2e`
- [ ] `git diff --check`
- [ ] Không track secret hoặc `task_artifacts/`
