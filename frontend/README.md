# 🌳 AncestorTree – Đào tộc Ninh thôn

## 🚀 Quick Start

### Prerequisites

- Node.js 22+
- pnpm 10.30.3
- Docker Desktop (for the local Supabase stack)
- A Supabase project for hosted deployments

### Production topology

Vercel runs the Next.js application and Supabase Cloud provides Auth,
PostgreSQL, and Storage. No production virtual machine is required. Docker or
Podman is only used by local/CI database reset and pgTAP tests.

### Installation

```bash
# Install dependencies
pnpm install

# Copy environment file
cp .env.local.example .env.local

# Edit .env.local with your Supabase credentials
```

### Development

```bash
pnpm dev
```

Open [http://localhost:4000](http://localhost:4000)

### Build

```bash
pnpm build
```

## 🗄️ Database Setup

From `frontend/`, start and rebuild the local database with the checked-in scripts:

```bash
pnpm db:start
pnpm db:reset
```

`pnpm db:reset` applies the ordered files in `supabase/migrations/`, then loads
the deterministic local fixtures from `supabase/seed.sql`. The chain uses the
expand → deploy application → table lockdown → storage lockdown flow; the
admin safety migration is applied after the application is ready.

`frontend/supabase/legacy/` is a historical archive, not a migration source. Never run those files, and never run `pnpm db:reset` against production. Production changes must use a reviewed, forward-only migration deployment.

## 📁 Project Structure

```
src/
├── app/
│   ├── (auth)/          # Auth pages (login, register)
│   ├── (main)/          # Main app with sidebar
│   │   ├── tree/        # Family tree view
│   │   ├── people/      # People management
│   │   ├── directory/   # Contact directory
│   │   ├── events/      # Memorial calendar
│   │   └── admin/       # Admin panel
│   └── layout.tsx       # Root layout
├── components/
│   ├── ui/              # shadcn/ui components
│   ├── layout/          # Layout components
│   ├── auth/            # Auth components
│   └── ...
├── lib/
│   ├── supabase.ts      # Supabase client
│   ├── supabase-data.ts # Data operations
│   └── utils.ts         # Utilities
├── hooks/               # React hooks
└── types/               # Shared domain and capability types
```

## 🛠️ Tech Stack

- **Framework:** Next.js 16
- **Language:** TypeScript
- **Styling:** Tailwind CSS 4
- **UI Components:** shadcn/ui
- **State:** TanStack React Query (no Zustand)
- **Database:** Supabase (PostgreSQL)
- **Auth:** Supabase Auth

## 📋 Features

### Sprint 1 (Current) ✅
- [x] Project scaffolding
- [x] Database schema
- [x] Auth (login/register)
- [x] Layout with sidebar
- [x] Homepage

### Sprint 2 (Coming)
- [ ] People CRUD
- [ ] Family relationships
- [ ] Basic tree view
- [ ] Search & filter

### Sprint 3+
- [ ] Interactive tree
- [ ] Admin panel
- [ ] Memorial calendar
- [ ] GEDCOM export

## 📝 License

MIT - Open source for Vietnamese families

---

*Gìn giữ tinh hoa - Tiếp bước cha ông*
