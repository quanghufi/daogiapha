# AncestorTree Production Hardening Implementation Plan

## Mục tiêu và nguyên tắc

Đóng các lỗ hổng RLS/privacy, sửa lỗi runtime/lint, bảo đảm backup–restore an toàn và bổ sung test/CI để AncestorTree sẵn sàng production. Supabase/PostgreSQL là security boundary; UI chỉ phản ánh capability do database trả về. Database rollout dùng hai migration `expand → deploy app → lockdown`; chỉ cung cấp migration, kiểm thử và runbook, không chạy migration trên production.

Tech stack: Next.js 16, React 19, TypeScript, Supabase Auth/Postgres/Storage, Vitest/RTL, pgTAP, Playwright, GitHub Actions, pnpm 10.30.3.

## Hợp đồng quyền đã khóa

| Vai trò | Mức 0–1 | Mức 2 | Trường nhạy cảm | Sửa trực tiếp | Đề xuất |
|---|---|---|---|---|---|
| Guest | Chỉ mức 0, thông tin cơ bản | Không thấy | Không | Không | Không |
| Viewer đã xác minh | Đầy đủ | Thông tin cơ bản | Chỉ mức 0–1 | Không | Có |
| Viewer liên kết chính mình | Đầy đủ | Đầy đủ hồ sơ của mình | Có với hồ sơ mình | Không | Có |
| Editor theo nhánh | Đầy đủ trong nhánh | Đầy đủ trong nhánh | Có trong nhánh | Trong subtree | Có |
| Editor toàn cục | Đầy đủ | Đầy đủ | Có | Toàn cây | Có |
| Admin | Đầy đủ | Đầy đủ | Có | Toàn bộ, gồm xóa | Có |
| Chưa xác minh/bị khóa | Như guest | Không | Không | Không | Không |

Trường nhạy cảm: `phone`, `email`, `zalo`, `facebook`, `address`, `notes`. Thông tin cơ bản gồm tên, giới tính, đời, chi, quan hệ, năm/ngày sinh–mất, quê quán, nghề nghiệp và tiểu sử.

Viewer không được sửa trực tiếp, kể cả hồ sơ đã liên kết; mọi chỉnh sửa đi qua Đề xuất chỉnh sửa và admin duyệt.

Editor theo nhánh chỉ sửa người/quan hệ trong subtree. Tạo người mới phải có ít nhất một neo hợp lệ trong subtree (cha, mẹ, vợ/chồng hoặc người đang được thêm con). Một cha hoặc mẹ có thể `NULL`; nếu chọn hai người tồn tại thì cả hai phải trong phạm vi. Chỉ admin/editor toàn cục được tạo người không có neo.

## Canonical database và interface

Canonical migrations nằm tại `frontend/supabase/migrations/`:

- `20260224000000_baseline.sql`: schema hiện tại từ `full-migration.sql`.
- `20260301000000_sprint8.sql`.
- `20260301000001_signup_hotfix.sql`.
- `20260302000000_guest_access.sql`: guest document/settings/storage update.
- `202608020001_security_expand.sql`: views, helpers, RPC, storage paths, audit, backup bucket.
- `202608020002_security_lockdown.sql`: revoke table grants and drop policy rộng; keeps the temporary media compatibility policy.
- `202608020003_storage_lockdown.sql`: private media/documents buckets, signed-URL capability policies, and legacy document-path compatibility.
- `202608020004_admin_safety.sql`: transactional backup restore/reset RPCs and
  session-bound admin data safety. It preserves media objects and deletes
  non-admin Auth users only inside the reset transaction.

SQL cũ giữ trong `frontend/supabase/legacy/` và ghi rõ không còn là nguồn migration chính.

Helpers/RPC cố định:

`is_active_member()`, `is_current_user_admin()`, `can_edit_person(target_person_id uuid)`, `can_view_sensitive_person(target_person_id uuid)`, `get_my_profile()`, `update_own_profile(full_name text, avatar_url text, avatar_path text)`, `get_person_capabilities(person_id uuid)`, `admin_list_profiles()`, `admin_update_user_role(user_id uuid, role text)`, `admin_set_user_status(user_id uuid, verified boolean, suspended boolean, reason text)`, `admin_set_user_mapping(user_id uuid, linked_person_id uuid, edit_root_id uuid)`, `create_root_person(person_data jsonb)`, `create_child_person(person_data jsonb, father_id uuid, mother_id uuid)`, `create_spouse_person(person_data jsonb, anchor_person_id uuid)`, `link_existing_child(family_id uuid, child_id uuid, sort_order integer)`, `link_existing_spouse(anchor_id uuid, spouse_id uuid)`, `update_person_secure(person_id uuid, patch jsonb)`, `create_contribution(target_id uuid, change_type text, changes jsonb, reason text)`, `admin_review_contribution(contribution_id uuid, status text, review_notes text)`, `admin_restore_backup(backup jsonb, replace_tables text[])`, `admin_reset_all_data()`.

Views security-barrier: `people_visible`, `profiles_visible`, `families_visible`, `children_visible`.

Mọi `SECURITY DEFINER` dùng schema-qualified names, fixed `search_path`, actor từ `auth.uid()`, allowlist JSON, `REVOKE ALL FROM PUBLIC`, grant execute đúng role và tự kiểm tra active/verified/suspended/role. Lockdown thu hồi CRUD trực tiếp trên `people`, `profiles`, `families`, `children` khỏi `anon`/`authenticated`; client chỉ đọc views và ghi RPC.

## TypeScript và API

Thêm:

```ts
interface PersonCapabilities {
  canViewSensitive: boolean;
  canSuggest: boolean;
  canEdit: boolean;
  canDelete: boolean;
}

interface UpdateOwnProfileInput {
  full_name?: string;
  avatar_url?: string | null;
  avatar_path?: string | null;
}

interface PeoplePage {
  items: Person[];
  nextCursor: string | null;
}

interface BackupFileV2 {
  version: "2.0";
  exported_at: string;
  included_tables: BackupTable[];
  counts: Record<BackupTable, number>;
  tables: Partial<Record<BackupTable, Record<string, unknown>[]>>;
  checksum_sha256: string;
}
```

`Person` giữ shape hiện tại, trường nhạy cảm nullable. Thay `updateProfile(userId, Partial<Profile>)` bằng `updateOwnProfile(UpdateOwnProfileInput)`. Role/status/mapping dùng RPC admin.

Admin routes:

- `POST /api/admin/backup`: không body; signed download URL + metadata.
- `POST /api/admin/restore/upload-url`: signed upload URL/path trong private `backups`.
- `POST /api/admin/restore`: `{ objectPath, password, confirmation: "KHÔI PHỤC DỮ LIỆU" }`.
- `POST /api/admin/reset`: `{ password, confirmation: "XÓA TOÀN BỘ DỮ LIỆU" }`.
- `GET /api/admin/media-orphans`: preview, số file, dung lượng, fingerprint.
- `DELETE /api/admin/media-orphans`: `{ password, confirmation: "XÓA FILE MỒ CÔI", fingerprint }`.

Routes kiểm tra same-origin, cookie session, admin active và re-auth đúng email trong session; không nhận email từ body.

## Gate 1 — Test harness và canonical database

- Tạo worktree/branch; chỉ `task_artifacts/` được untracked và không sửa/commit.
- Thêm `packageManager: pnpm@10.30.3` và scripts `typecheck`, `test:unit`, `test:db`, `test:e2e`, `db:start`, `db:reset`, `db:stop`, `ci`.
- Cài Vitest, RTL, jest-dom, user-event, jsdom, Playwright và Supabase CLI; commit lockfile.
- Tạo `vitest.config.ts`, `src/test/setup.ts`, `playwright.config.ts`, `supabase/config.toml`.
- Dựng canonical migration chain và seed deterministic cho anon/viewer/editor/admin.
- Viết năm pgTAP contract suites trước hardening, tổng 279 TAP assertions: `001_profile_authorization.sql` (6), `002_people_visibility.sql` (149), `003_scoped_editor.sql` (28), `004_admin_operations.sql` (24), và `005_table_lockdown.sql` (72) để khóa ma trận direct CRUD trên các base table.
- Chứng minh test privilege escalation, level-2 masking và scoped editor fail trước patch.
- Chạy `pnpm db:start`, `pnpm db:reset`, `pnpm test:db`; reset sạch không migration error.

Commit: `test: add reproducible Supabase security harness`.

## Gate 2 — Authorization, privacy và application flow

- Viết `security_expand` helpers/views/RPC nhưng chưa revoke policy cũ.
- AuthProvider đọc `get_my_profile()`; settings gọi `update_own_profile`; admin users gọi RPC admin.
- Mọi đọc người dùng `people_visible`; cursor pagination 100 bản ghi; filter tại database; projection tối giản cho dropdown/admin/tree.
- Mọi ghi `people/families/children` qua RPC giao dịch nguyên tử.
- `create_child_person` cho phép một cha hoặc mẹ `NULL` nhưng scoped editor phải có anchor.
- Contribution review là một RPC nguyên tử và rollback nếu update người thất bại.
- UI capability tách `canSuggest/canEdit/canDelete`; viewer chỉ thấy Gửi đề xuất.
- Link hồ sơ tới `/contributions?person=<uuid>&open=1`, dialog xác minh UUID và visibility.
- Proxy fail closed; route users/settings/contributions chỉ admin; trang quản trị nội dung cho admin/editor; bỏ Map rate limiter memory.
- Password Settings tối thiểu 8 ký tự.
- Viết `security_lockdown` drop policy rộng và revoke grants; chạy pgTAP sau expand + lockdown.

Commits:

- `fix(security): restrict profile mutations to trusted RPCs`
- `fix(security): enforce visible people privacy contract`
- `fix(security): enforce subtree genealogy writes`
- `fix(security): make contribution review atomic`

## Gate 2B — Storage privacy

- Thêm `avatar_path` cho people/profiles, `storage_path` cho media, `file_path` cho clan_documents.
- Backfill path từ Supabase public URL; URL ngoài Supabase giữ external fallback.
- Upload helper trả object path, không dùng `getPublicUrl()`.
- Batch signed URL resolver, TTL một giờ, React Query cache.
- Bucket media private trong lockdown.
- Storage policies theo privacy/member/linked/editor/admin; upload/update/delete theo capability.
- Test public URL cũ 400/403 sau lockdown và signed URL hợp lệ mở được.

Commit: `fix(security): protect genealogy media with signed URLs`.

## Gate 3 — Runtime, lint và admin data safety

- Tách `PersonCard`; hooks trước early return; test rerender mini/compact/full/mini không Hook-order error.
- Tách `TreeMappingDialog`; initial state lúc mount/key theo user; bỏ synchronous setState trong effect.
- Xử lý đủ 21 warning: useWatch, dependencies, biến/import/parameter thừa, next/image.
- Tách Supabase clients: `browser.ts`, `server-session.ts`, `service-role.ts` (`import "server-only"`); `supabase.ts` chỉ re-export browser.
- Tạo `admin-auth.ts`, `backup-format.ts`, `backup-service.ts`; Zod và canonical JSON SHA-256.
- Backup v2 đủ bảng nội dung, gồm clan_documents/clan_settings; normalize v1 và cảnh báo partial.
- Bucket backups private; path theo admin UUID; URL TTL 10 phút; dọn file tạm sau restore và file cũ >24 giờ.
- `admin_restore_backup` và `admin_reset_all_data` transaction; reset xóa non-admin Auth users; không xóa media.
- `admin_audit_log`: actor/action/status/counts/error code/timestamp; không password/signed URL/backup content.
- Orphan cleanup preview trước; DELETE chỉ fingerprint preview mới nhất.
- Fault-injection restore test chứng minh rollback toàn transaction.

Commits:

- `fix(ui): repair tree hooks and clear lint findings`
- `fix(admin): secure session-bound admin routes`
- `fix(admin): make backup restore and reset transactional`
- `feat(admin): add safe orphaned-media cleanup`

## Gate 4 — CI, tài liệu và bàn giao

- `.github/workflows/ci.yml`: Node 22, pnpm 10.30.3, frozen install, lint/typecheck/unit/build, Supabase reset + pgTAP, Playwright, secret scan, high/critical dependency audit.
- Không sửa keep-alive ngoài chuyển URL/ref sang GitHub Variables nếu cần; anon key dùng GitHub Secret.
- `.env.local.example` chỉ placeholder cho Supabase URL/anon/service role server-only.
- Đồng bộ README: Đào tộc – Ninh thôn, port 4000, pnpm, 15 bảng, không Zustand, migration flow.
- Cập nhật role/privacy matrix, hướng dẫn viewer gửi đề xuất.
- Tạo `docs/runbooks/supabase-production-hardening.md` gồm preflight, expand, deploy, lockdown, smoke, rollback.
- Test Plan từ draft sang active và chỉ lệnh tồn tại.

Commits:

- `ci: enforce production readiness gates`
- `docs: add Supabase security rollout runbook`

## Acceptance commands

```powershell
pnpm lint
pnpm typecheck
pnpm test:unit --run
pnpm db:reset
pnpm test:db
pnpm build
pnpm test:e2e
git status --short
```

Bắt buộc: ESLint 0 error/0 warning; TypeScript exit 0; unit, pgTAP, Playwright 100% pass; production build exit 0; đủ route; không thay đổi ngoài phạm vi/secret tracked.

## RLS/UI acceptance scenarios

- Viewer không đổi role, verification, suspension, linked/edit root.
- REST trực tiếp vào bảng gốc bị từ chối.
- Viewer thấy level 0–1 và level 2 null đúng sáu trường nhạy cảm.
- Linked viewer thấy level 2 của mình nhưng không update trực tiếp.
- Scoped editor update trong nhánh thành công, ngoài nhánh thất bại.
- Scoped editor tạo con chỉ cha hoặc chỉ mẹ thành công.
- Scoped editor tạo root/liên kết hai người ngoài phạm vi thất bại.
- Admin/global editor giữ quyền chính xác.
- Viewer tạo contribution với author giả bị từ chối; server dùng `auth.uid()`.
- Contribution approval lỗi giữa chừng rollback.
- Suspended/unverified không có quyền member.
- Viewer level 2 chỉ thông tin cơ bản và nút Gửi đề xuất; direct edit URL bị chặn.
- Tree mọi zoom không crash; mapping dialog không giữ stale state.
- Backup v2 signed download; restore v1 partial warning; restore lỗi giữ nguyên dữ liệu.
- Reset giữ admin, xóa non-admin Auth users, giữ media.
- Orphan preview/delete cùng fingerprint; fingerprint cũ bị từ chối.

## Production rollout (chủ dự án tự thực hiện)

1. Chạy CI đầy đủ.
2. Dump schema/data hoặc backup hiện tại ngoài Supabase.
3. Chạy preflight SQL; dừng nếu schema production khác dự kiến.
4. Áp dụng `security_expand.sql`, chưa revoke policy cũ.
5. Deploy app và smoke admin/viewer/scoped editor trong khi compatibility policies còn hiệu lực.
6. Áp dụng `security_lockdown.sql` (revoke table grants; media còn compatibility policy).
7. Áp dụng `202608020003_storage_lockdown.sql` để private media/documents và buộc signed URL.
8. Áp dụng `202608020004_admin_safety.sql` để admin routes có RPC giao dịch.
9. Smoke role matrix lần hai và kiểm tra audit log.
10. Theo dõi API/Auth/Storage ít nhất một chu kỳ sử dụng.
11. Chỉ rollback lockdown khi smoke thất bại; hiểu rằng rollback mở lại rủi ro.
12. Không chạy `full-migration.sql` hoặc reset database trên production.

## Điều kiện dừng

- Không có production credentials: không yêu cầu, tìm hoặc giả lập.
- Canonical database không reset sạch: dừng và sửa migration chain.
- Production preflight không khớp: bàn giao diff, không đoán SQL.
- Không đánh dấu hoàn tất nếu lint/test/build/pgTAP/Playwright chưa cùng xanh.
- Không refactor lớn ngoài security, pagination và Hook fix.
