# Golden Point

Daily rugby league trivia. Each Sydney day has seven open prompts in Modern
(2022–2026) and seven in Heritage (before 2022). Players type answers against
a 25 second timer. This repository is milestone M0: the app shell, local
Supabase config, and the database. There is no game to play yet.

The wordmark is original. Golden Point does not use NRL or club logos.

## Requirements

- Node.js 20.19 or newer (22 is what this project was set up with)
- npm
- Docker, plus the [Supabase CLI](https://supabase.com/docs/guides/local-development), when you want the local database

## Setup

```bash
npm install
cp .env.example .env.local
```

Fill `.env.local` from the local Supabase stack. Start it from the repo root:

```bash
npx supabase start
npx supabase status
```

Copy the API URL into `SUPABASE_URL`, the anon key into `SUPABASE_ANON_KEY`,
and the service role key into `SUPABASE_SERVICE_ROLE_KEY`. The service role
key bypasses row level security. Keep it on the server. Do not prefix it with
`NEXT_PUBLIC_` and do not commit `.env.local`.

`npx supabase start` applies `supabase/migrations` and the SQL in
`supabase/seed`. To reapply both from scratch:

```bash
npx supabase db reset
```

## Run

```bash
npm run dev
```

Open [http://127.0.0.1:3000](http://127.0.0.1:3000). The home page is a
placeholder.

## Scripts

```bash
npm run dev         # Next.js dev server
npm run build       # production build
npm run lint        # ESLint
npm run typecheck   # route types, then tsc --noEmit
npm run test        # Vitest
npm run format      # Prettier write
```

## Layout

```text
app/                         Next.js App Router
components/                  UI
lib/scoring                  tunable rules (classifier arrives in M1)
lib/normalize                M1
lib/streaks                  M1
lib/db                       server-side Supabase config reader
supabase/config.jsonc        local Supabase stack
supabase/migrations          schema
supabase/seed                hand-curated data, empty for now
tests/                       Vitest
```

See `PROJECT_NOTES.md` for product decisions and what M1 should do.
