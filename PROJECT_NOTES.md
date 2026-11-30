# Golden Point project notes

## Product

Golden Point is an original daily rugby league trivia game. It is not an NRL
product and does not use official marks.

Each Australia/Sydney day, a player gets seven open-ended prompts in a mode.
There are two modes:

- Modern: the 2022–2026 seasons
- Heritage: pre-2022

The player types an answer. The server enforces a 25 second window from
`served_at` to `answered_at` and clamps a late answer to that window before
insert. One attempt per user per day per mode.

Three prompt formats:

- Rarity: any accepted answer scores by how uncommon it was
- Single: one accepted answer, flat score plus a speed bonus
- Pick3: three options, one of them right, flat score plus a speed bonus

Rarity tiers and points (tunable, see `lib/scoring/rules.ts`):

| Tier      | Share           | Points |
| --------- | --------------- | ------ |
| Common    | >= 20%          | 10     |
| Uncommon  | >= 8% and < 20% | 25     |
| Rare      | >= 3% and < 8%  | 50     |
| Epic      | >= 1% and < 3%  | 100    |
| Legendary | < 1%            | 200    |

A share on a boundary uses the more common tier. 20% is Common.

The share is locked at submit time:

```text
(count + seed_weight) / (players + total_seed_weight)
```

`count` is how many scored submissions matched that valid answer, including
the one being scored. `players` is how many scored submissions the prompt
has, including misses. `seed_weight` is a prior pseudo-count on each valid
answer so the first players are not scored on a tiny sample.
`total_seed_weight` is the sum of those priors. Later answers do not change
a score that has already been stored.

Guest play comes first. Supabase Auth is later. Streaks, results, the share
card, and leaderboards are later milestones. The home page in M0 is only a
placeholder.

## Decisions

- Next.js App Router, TypeScript `strict`, Tailwind CSS, ESLint, Prettier,
  and Vitest. The dev server and production build use Turbopack, which is
  the Next.js 16 default. Cache Components stay on because that is the
  current App Router starter.
- The daily boundary is midnight `Australia/Sydney`. `daily_sets.play_date`
  and `streaks.last_played_on` are `date` values in that zone, not UTC.
- `users` is the app account. A guest row has `guest_token` and a null
  `auth_id`. Linking an auth user fills `auth_id`; a row may have both. At
  least one identity is required. Guest play does not use Supabase anonymous
  sign-in. `auth_id` references `auth.users` and blocks deletion of that
  auth user until the link is removed.
- Player aliases are globally unique on `normalized_key`, so one key resolves
  to one player. Ambiguous nicknames are not stored.
- Answer aliases are unique per prompt and cannot reuse a valid answer key.
  A submission stores the canonical answer key, not the alias that matched.
- Pick3 options live in `prompt_valid_answers`. Exactly one of the three has
  `is_correct`. Single prompts have one correct row. Rarity prompts have one
  or more rows and every row is correct. The database checks this at commit,
  so a pick3 prompt's three options are inserted in one transaction.
- Rarity counts are lifetime totals on the prompt, not a fresh tally each
  day. `prompts.response_count` is `players`. `answer_counts.answer_count`
  is `count`. `total_seed_weight` is calculated from `seed_weight` when the
  score is written and is not stored.
- The player's own answer is included before the share is calculated.
- Submissions cannot be updated. That is the lock.
- A daily set is unique on `(play_date, mode)`. It can be published only
  with seven prompts, each with a source note. Published prompt lists and
  answers stay frozen. Closing a set allows curator edits again; stored
  submissions do not change. Attempts can be created only for a published
  set.
- Prompt mode must match the set mode. Mode and format are fixed once the
  prompt is in use.
- Server code uses the service role. Every game table has row level security
  enabled and forced, and no policies. Privileges are revoked from `anon`
  and `authenticated`. Trigger helpers live in the `private` schema, which
  is not in the Data API.
- Questions are hand-curated. The app does not scrape NRL.com or SuperCoach.
  A published prompt must have a `source_note`.
- Branding is original. No official NRL club logos. Those are trademarks.
  When a later milestone shows a club, it uses an original badge in that
  club's colours. M0 only has the gold diamond mark.
- Secrets stay in `.env.local`. `.env.example` has placeholders only.
- Normalisation, the rarity classifier, the speed bonus, and streak
  transitions are not implemented yet. M0 only records the tunable table.

## Current status

M0 is the setup milestone.

- Placeholder home page with the Golden Point name. No answer box, timer, or
  scoring UI.
- Package scripts: `dev`, `build`, `lint`, `typecheck`, `test`.
- One Vitest test locks the tunable rules.
- Local Supabase config is `supabase/config.jsonc`. The first migration is
  `supabase/migrations/20261130120000_init_golden_point.sql`.
- `supabase/seed` is present and empty of rows.
- `@supabase/supabase-js` is not installed. `lib/db` only reads the server
  environment when a later milestone opens a connection.

## Open questions

- Stats licensing. NRL.com and SuperCoach are out, including scraping.
  Questions will be written by hand and each one will keep a source note.
  Which other published sources are acceptable (books, newspapers, club
  sites, Wikipedia) still needs a decision before the first question set is
  written.
- Club marks. Official NRL club logos are trademarks and will not be used.
  Later club graphics will be original badges drawn in club colours. The
  exact colour values and badge shapes are not designed yet.
- Single and pick3 scoring. They get a flat score plus a speed bonus, but
  the flat amount, the bonus curve, and whether a miss scores zero are not
  decided. Rarity points above are decided. The submissions table therefore
  does not cap `points`.
- Streaks. The table stores `current_streak`, `longest_streak`, and
  `last_played_on` per user per mode. It is not decided whether a completed
  zero-score day extends a streak, or whether an unfinished attempt counts
  as playing that day. M1 should not invent that rule silently.

## Next steps

M1: normalisation, aliases, rarity scoring, and streak logic as pure tested
functions. No new game UI.

1. Normaliser for typed answers: case, punctuation, and whitespace. It
   should resolve player aliases and answer aliases to a canonical key.
2. Rarity function that takes `count`, `seed_weight`, `players`, and
   `total_seed_weight`, returns the share, tier, and points, and includes
   the current answer in the counts. Cover the boundaries at 20%, 8%, 3%,
   and 1%, plus a first-player case that is mostly prior weight.
3. Streak transition from the previous `last_played_on` and today's Sydney
   date, once the open question above is settled.
4. Keep single and pick3 bonus math out of M1 until the amounts are chosen.
