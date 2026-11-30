-- Golden Point initial schema.
--
-- Daily rugby league trivia. Two modes (modern, heritage), seven prompts
-- in a set, one attempt per user per set. The server uses the service
-- role. Row level security is enabled and forced, with no policies, so
-- anon and authenticated are denied.
--
-- Rarity share, computed in the application and stored on the submission:
--   (answer_count + seed_weight) / (response_count + total_seed_weight)
-- response_count and answer_count include the submission being scored.
-- total_seed_weight is the sum of prompt_valid_answers.seed_weight at
-- that moment. Points and tier are then immutable.
--
-- play_date and streaks.last_played_on are Australia/Sydney calendar
-- dates. The application computes them with
-- (timezone('Australia/Sydney', now()))::date.
-- The 25 second answer window matches lib/scoring/rules.ts.

create schema if not exists private;

revoke all on schema private from public;
grant usage on schema private to service_role;

comment on schema private is
  'Trigger helpers for Golden Point. Not part of the Data API.';

create type public.game_mode as enum ('modern', 'heritage');

create type public.prompt_format as enum ('rarity', 'single', 'pick3');

create type public.daily_set_status as enum ('draft', 'published', 'closed');

create type public.rarity_tier as enum (
  'common',
  'uncommon',
  'rare',
  'epic',
  'legendary'
);

comment on type public.game_mode is
  'modern is the 2022-2026 seasons. heritage is pre-2022.';

comment on type public.rarity_tier is
  'common >= 20%, uncommon >= 8%, rare >= 3%, epic >= 1%, else legendary. Boundary shares use the more common tier.';

create or replace function private.set_updated_at()
returns trigger
language plpgsql
set search_path = public
as $fn$
begin
  new.updated_at = now();
  return new;
end;
$fn$;

create or replace function private.assert_answer_alias_key_available()
returns trigger
language plpgsql
set search_path = public
as $fn$
begin
  if exists (
    select 1
    from public.prompt_valid_answers as prompt_valid_answer
    where prompt_valid_answer.prompt_id = new.prompt_id
      and prompt_valid_answer.normalized_key = new.normalized_key
  ) then
    raise exception
      'alias key "%" is already a valid answer on this prompt',
      new.normalized_key
      using errcode = 'unique_violation';
  end if;

  return new;
end;
$fn$;

create or replace function private.assert_valid_answer_key_available()
returns trigger
language plpgsql
set search_path = public
as $fn$
begin
  if exists (
    select 1
    from public.answer_aliases as answer_alias
    where answer_alias.prompt_id = new.prompt_id
      and answer_alias.normalized_key = new.normalized_key
  ) then
    raise exception
      'answer key "%" is already an alias on this prompt',
      new.normalized_key
      using errcode = 'unique_violation';
  end if;

  return new;
end;
$fn$;

create or replace function private.assert_prompt_answer_shape()
returns trigger
language plpgsql
set search_path = public
as $fn$
declare
  target_prompt uuid;
  answer_format public.prompt_format;
  answer_rows integer;
  correct_rows integer;
begin
  target_prompt := coalesce(new.prompt_id, old.prompt_id);

  -- Skip when the prompt row is already gone (delete cascades to answers).
  select prompts.format
  into answer_format
  from public.prompts as prompts
  where prompts.id = target_prompt;

  if answer_format is null then
    return null;
  end if;

  select
    count(*),
    count(*) filter (where prompt_valid_answer.is_correct)
  into answer_rows, correct_rows
  from public.prompt_valid_answers as prompt_valid_answer
  where prompt_valid_answer.prompt_id = target_prompt;

  if answer_format = 'single' and (answer_rows <> 1 or correct_rows <> 1) then
    raise exception 'a single prompt needs exactly one correct answer'
      using errcode = 'check_violation';
  elsif answer_format = 'pick3' and (answer_rows <> 3 or correct_rows <> 1) then
    raise exception 'a pick3 prompt needs three options and one correct answer'
      using errcode = 'check_violation';
  elsif
    answer_format = 'rarity'
    and (answer_rows < 1 or correct_rows <> answer_rows)
  then
    raise exception 'a rarity prompt needs correct answers only'
      using errcode = 'check_violation';
  end if;

  return null;
end;
$fn$;

create or replace function private.assert_daily_prompt_mode()
returns trigger
language plpgsql
set search_path = public
as $fn$
declare
  set_mode public.game_mode;
  prompt_mode public.game_mode;
begin
  select daily_sets.mode
  into set_mode
  from public.daily_sets as daily_sets
  where daily_sets.id = new.daily_set_id;

  select prompts.mode
  into prompt_mode
  from public.prompts as prompts
  where prompts.id = new.prompt_id;

  if set_mode is null or prompt_mode is null or set_mode <> prompt_mode then
    raise exception 'prompt mode does not match the daily set mode'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$fn$;

create or replace function private.protect_published_daily_set_prompts()
returns trigger
language plpgsql
set search_path = public
as $fn$
declare
  set_id uuid;
  set_status public.daily_set_status;
begin
  set_id := case
    when tg_op = 'DELETE' then old.daily_set_id
    else new.daily_set_id
  end;

  select daily_sets.status
  into set_status
  from public.daily_sets as daily_sets
  where daily_sets.id = set_id;

  -- A missing parent means the set itself is being deleted.
  if set_status = 'published' then
    raise exception 'prompts in a published daily set are frozen'
      using errcode = 'check_violation';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;

  return new;
end;
$fn$;

create or replace function private.assert_daily_set_publishable()
returns trigger
language plpgsql
set search_path = public
as $fn$
declare
  prompt_count integer;
  missing_notes integer;
begin
  select count(*)
  into prompt_count
  from public.daily_set_prompts as daily_set_prompt
  where daily_set_prompt.daily_set_id = new.id;

  if prompt_count <> 7 then
    raise exception
      'a published daily set needs 7 prompts, found %',
      prompt_count
      using errcode = 'check_violation';
  end if;

  select count(*)
  into missing_notes
  from public.daily_set_prompts as daily_set_prompt
  join public.prompts as prompts on prompts.id = daily_set_prompt.prompt_id
  where daily_set_prompt.daily_set_id = new.id
    and (
      prompts.source_note is null
      or length(btrim(prompts.source_note)) = 0
    );

  if missing_notes <> 0 then
    raise exception 'every prompt in a published daily set needs a source note'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$fn$;

create or replace function private.protect_daily_set_identity()
returns trigger
language plpgsql
set search_path = public
as $fn$
begin
  if old.status = 'published'
    and (
      new.play_date is distinct from old.play_date
      or new.mode is distinct from old.mode
    ) then
    raise exception 'a published daily set cannot change date or mode'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$fn$;

create or replace function private.assert_attempt_on_published_set()
returns trigger
language plpgsql
set search_path = public
as $fn$
declare
  set_status public.daily_set_status;
begin
  select daily_sets.status
  into set_status
  from public.daily_sets as daily_sets
  where daily_sets.id = new.daily_set_id;

  if set_status is distinct from 'published' then
    raise exception 'attempts are only allowed on a published daily set'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$fn$;

create or replace function private.protect_prompt_identity()
returns trigger
language plpgsql
set search_path = public
as $fn$
begin
  if new.mode is distinct from old.mode and exists (
    select 1
    from public.daily_set_prompts as daily_set_prompt
    where daily_set_prompt.prompt_id = old.id
  ) then
    raise exception 'cannot change the mode of a prompt that is in a daily set'
      using errcode = 'check_violation';
  end if;

  if new.format is distinct from old.format and exists (
    select 1
    from public.prompt_valid_answers as prompt_valid_answer
    where prompt_valid_answer.prompt_id = old.id
  ) then
    raise exception 'cannot change the format of a prompt that already has answers'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$fn$;

create or replace function private.protect_published_source_note()
returns trigger
language plpgsql
set search_path = public
as $fn$
begin
  if new.source_note is null or length(btrim(new.source_note)) = 0 then
    if exists (
      select 1
      from public.daily_set_prompts as daily_set_prompt
      join public.daily_sets as daily_sets
        on daily_sets.id = daily_set_prompt.daily_set_id
      where daily_set_prompt.prompt_id = new.id
        and daily_sets.status = 'published'
    ) then
      raise exception 'a prompt in a published daily set needs a source note'
        using errcode = 'check_violation';
    end if;
  end if;

  return new;
end;
$fn$;

create or replace function private.freeze_answers_on_published_prompt()
returns trigger
language plpgsql
set search_path = public
as $fn$
declare
  target_prompt uuid;
begin
  target_prompt := case
    when tg_op = 'DELETE' then old.prompt_id
    else new.prompt_id
  end;

  if exists (
    select 1
    from public.daily_set_prompts as daily_set_prompt
    join public.daily_sets as daily_sets
      on daily_sets.id = daily_set_prompt.daily_set_id
    where daily_set_prompt.prompt_id = target_prompt
      and daily_sets.status = 'published'
  ) then
    raise exception 'answers for a published prompt are frozen'
      using errcode = 'check_violation';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;

  return new;
end;
$fn$;

create or replace function private.assert_submission_shape()
returns trigger
language plpgsql
set search_path = public
as $fn$
declare
  prompt_id uuid;
  prompt_format public.prompt_format;
  answer_prompt_id uuid;
  answer_key text;
begin
  select daily_set_prompt.prompt_id, prompts.format
  into prompt_id, prompt_format
  from public.attempts as attempts
  join public.daily_set_prompts as daily_set_prompt
    on daily_set_prompt.daily_set_id = attempts.daily_set_id
    and daily_set_prompt.id = new.daily_set_prompt_id
  join public.prompts as prompts on prompts.id = daily_set_prompt.prompt_id
  where attempts.id = new.attempt_id;

  if prompt_id is null then
    raise exception 'submission prompt is not part of this attempt'
      using errcode = 'check_violation';
  end if;

  if prompt_format <> 'rarity' and new.tier is not null then
    raise exception 'only rarity prompts store a tier'
      using errcode = 'check_violation';
  end if;

  if new.valid_answer_id is null then
    if prompt_format = 'rarity' and new.tier is not null then
      raise exception 'an unmatched rarity answer has no tier'
        using errcode = 'check_violation';
    end if;

    return new;
  end if;

  select prompt_valid_answer.prompt_id, prompt_valid_answer.normalized_key
  into answer_prompt_id, answer_key
  from public.prompt_valid_answers as prompt_valid_answer
  where prompt_valid_answer.id = new.valid_answer_id;

  if answer_prompt_id is distinct from prompt_id then
    raise exception 'valid answer does not belong to this prompt'
      using errcode = 'check_violation';
  end if;

  if new.normalized_key is distinct from answer_key then
    raise exception 'normalized_key must be the matched answer key'
      using errcode = 'check_violation';
  end if;

  if prompt_format = 'rarity' and new.tier is null then
    raise exception 'a matched rarity answer needs a tier'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$fn$;

create or replace function private.prevent_submission_mutation()
returns trigger
language plpgsql
set search_path = public
as $fn$
begin
  raise exception 'submissions are immutable; points and tier are locked at insert'
    using errcode = 'check_violation';
end;
$fn$;

create table public.users (
  id uuid primary key default gen_random_uuid(),
  guest_token text,
  auth_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint users_guest_token_key unique (guest_token),
  constraint users_auth_id_key unique (auth_id),
  constraint users_identity_present check (
    guest_token is not null or auth_id is not null
  ),
  constraint users_guest_token_shape check (
    guest_token is null
    or (
      guest_token = btrim(guest_token)
      and char_length(guest_token) >= 16
    )
  ),
  constraint users_auth_id_fkey
    foreign key (auth_id) references auth.users (id) on delete restrict
);

comment on table public.users is
  'A player account. Guests have guest_token and a null auth_id. Linking Supabase Auth fills auth_id. A row may have both.';

comment on column public.users.guest_token is
  'Unguessable guest id minted by the server. Not a Supabase anonymous user.';

comment on column public.users.auth_id is
  'Nullable until the guest links a Supabase Auth user. Deleting that auth user is restricted while this row points at it.';

create table public.players (
  id uuid primary key default gen_random_uuid(),
  canonical_name text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint players_canonical_name_trimmed check (
    canonical_name = btrim(canonical_name)
    and char_length(canonical_name) > 0
  )
);

create unique index players_canonical_name_lower_idx
  on public.players (lower(canonical_name));

comment on table public.players is
  'Canonical rugby league player names. Optional link target for a valid answer.';

create table public.player_aliases (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null,
  alias text not null,
  normalized_key text not null,
  created_at timestamptz not null default now(),
  constraint player_aliases_player_id_fkey
    foreign key (player_id) references public.players (id) on delete cascade,
  constraint player_aliases_alias_trimmed check (
    alias = btrim(alias) and char_length(alias) > 0
  ),
  constraint player_aliases_key_trimmed check (
    normalized_key = btrim(normalized_key)
    and char_length(normalized_key) > 0
  ),
  constraint player_aliases_player_key_key unique (player_id, normalized_key),
  constraint player_aliases_normalized_key_key unique (normalized_key)
);

comment on table public.player_aliases is
  'One normalized key maps to one player, so lookup is unambiguous. Ambiguous nicknames are not stored.';

create table public.prompts (
  id uuid primary key default gen_random_uuid(),
  text text not null,
  mode public.game_mode not null,
  format public.prompt_format not null,
  category text not null,
  source_note text,
  response_count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint prompts_text_trimmed check (
    text = btrim(text) and char_length(text) > 0
  ),
  constraint prompts_category_trimmed check (
    category = btrim(category) and char_length(category) > 0
  ),
  constraint prompts_source_note_trimmed check (
    source_note is null
    or (source_note = btrim(source_note) and char_length(source_note) > 0)
  ),
  constraint prompts_response_count_nonnegative check (response_count >= 0)
);

comment on table public.prompts is
  'A reusable question. mode is assigned by the curator, not inferred from a season column.';

comment on column public.prompts.text is
  'The prompt shown to the player.';

comment on column public.prompts.response_count is
  'The players term in the rarity formula. Incremented once per scored submission, including answers that match nothing.';

comment on column public.prompts.source_note is
  'Where the curator checked the fact. Required before the prompt can be part of a published daily set. No NRL.com or SuperCoach scrapes.';

create table public.prompt_valid_answers (
  id uuid primary key default gen_random_uuid(),
  prompt_id uuid not null,
  normalized_key text not null,
  display_name text not null,
  seed_weight numeric(12, 4) not null default 0,
  player_id uuid,
  is_correct boolean not null default true,
  sort_order smallint,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint prompt_valid_answers_prompt_id_fkey
    foreign key (prompt_id) references public.prompts (id) on delete cascade,
  constraint prompt_valid_answers_player_id_fkey
    foreign key (player_id) references public.players (id) on delete set null,
  constraint prompt_valid_answers_key_trimmed check (
    normalized_key = btrim(normalized_key)
    and char_length(normalized_key) > 0
  ),
  constraint prompt_valid_answers_display_trimmed check (
    display_name = btrim(display_name) and char_length(display_name) > 0
  ),
  constraint prompt_valid_answers_seed_weight_nonnegative check (seed_weight >= 0),
  constraint prompt_valid_answers_sort_order_positive check (
    sort_order is null or sort_order >= 1
  ),
  constraint prompt_valid_answers_prompt_key_key unique (prompt_id, normalized_key),
  constraint prompt_valid_answers_id_prompt_key unique (id, prompt_id)
);

comment on table public.prompt_valid_answers is
  'Accepted answers. pick3 stores all three options here; exactly one has is_correct. single stores one correct row. rarity stores every accepted answer with is_correct true. Shape is checked at commit.';

comment on column public.prompt_valid_answers.seed_weight is
  'Prior pseudo-count for rarity smoothing. total_seed_weight is the sum across the prompt and is not stored.';

comment on column public.prompt_valid_answers.is_correct is
  'True for every rarity or single answer. For pick3, true on the one right option.';

create table public.answer_aliases (
  id uuid primary key default gen_random_uuid(),
  prompt_id uuid not null,
  valid_answer_id uuid not null,
  alias text not null,
  normalized_key text not null,
  created_at timestamptz not null default now(),
  constraint answer_aliases_answer_fkey
    foreign key (valid_answer_id, prompt_id)
    references public.prompt_valid_answers (id, prompt_id)
    on update cascade
    on delete cascade,
  constraint answer_aliases_alias_trimmed check (
    alias = btrim(alias) and char_length(alias) > 0
  ),
  constraint answer_aliases_key_trimmed check (
    normalized_key = btrim(normalized_key)
    and char_length(normalized_key) > 0
  ),
  constraint answer_aliases_prompt_key_key unique (prompt_id, normalized_key)
);

comment on table public.answer_aliases is
  'Alternate spellings for one valid answer. The normalized key is unique per prompt and cannot collide with a valid answer key. Submissions store the canonical answer key, not the alias.';

create table public.daily_sets (
  id uuid primary key default gen_random_uuid(),
  play_date date not null,
  mode public.game_mode not null,
  status public.daily_set_status not null default 'draft',
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint daily_sets_play_date_mode_key unique (play_date, mode),
  constraint daily_sets_published_at_matches_status check (
    status <> 'published' or published_at is not null
  )
);

comment on table public.daily_sets is
  'One set per Sydney calendar date per mode. Publish only after seven prompts with source notes are attached.';

comment on column public.daily_sets.play_date is
  'Australia/Sydney calendar date. This is the daily reset boundary, not a UTC date.';

create table public.daily_set_prompts (
  id uuid primary key default gen_random_uuid(),
  daily_set_id uuid not null,
  prompt_id uuid not null,
  position smallint not null,
  created_at timestamptz not null default now(),
  constraint daily_set_prompts_daily_set_id_fkey
    foreign key (daily_set_id) references public.daily_sets (id) on delete cascade,
  constraint daily_set_prompts_prompt_id_fkey
    foreign key (prompt_id) references public.prompts (id) on delete restrict,
  constraint daily_set_prompts_position_range check (position between 1 and 7),
  constraint daily_set_prompts_set_position_key unique (daily_set_id, position),
  constraint daily_set_prompts_set_prompt_key unique (daily_set_id, prompt_id)
);

comment on table public.daily_set_prompts is
  'The seven positions in a daily set. Position is unique, and a prompt appears once per set. The prompt mode must match the set.';

create table public.attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  daily_set_id uuid not null,
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint attempts_user_id_fkey
    foreign key (user_id) references public.users (id) on delete cascade,
  constraint attempts_daily_set_id_fkey
    foreign key (daily_set_id) references public.daily_sets (id) on delete restrict,
  constraint attempts_user_set_key unique (user_id, daily_set_id),
  constraint attempts_completed_after_start check (
    completed_at is null or completed_at >= started_at
  )
);

comment on table public.attempts is
  'One attempt per user per daily set, which is one attempt per user per Sydney day per mode. Only published sets accept attempts.';

create table public.submissions (
  id uuid primary key default gen_random_uuid(),
  attempt_id uuid not null,
  daily_set_prompt_id uuid not null,
  raw_input text not null,
  normalized_key text,
  served_at timestamptz not null,
  answered_at timestamptz not null,
  points integer not null,
  tier public.rarity_tier,
  valid_answer_id uuid,
  created_at timestamptz not null default now(),
  constraint submissions_attempt_id_fkey
    foreign key (attempt_id) references public.attempts (id) on delete cascade,
  constraint submissions_daily_set_prompt_id_fkey
    foreign key (daily_set_prompt_id) references public.daily_set_prompts (id) on delete restrict,
  constraint submissions_valid_answer_id_fkey
    foreign key (valid_answer_id) references public.prompt_valid_answers (id) on delete restrict,
  constraint submissions_attempt_prompt_key unique (attempt_id, daily_set_prompt_id),
  constraint submissions_points_nonnegative check (points >= 0),
  constraint submissions_normalized_key_trimmed check (
    normalized_key is null
    or (
      normalized_key = btrim(normalized_key)
      and char_length(normalized_key) > 0
    )
  ),
  constraint submissions_answer_window check (
    answered_at >= served_at
    and answered_at <= served_at + interval '25 seconds'
  )
);

comment on table public.submissions is
  'One answer for one prompt in an attempt. points and tier are written at insert and cannot be updated. The server clamps answered_at to served_at plus 25 seconds.';

comment on column public.submissions.raw_input is
  'Exactly what the player typed. Empty string is a timeout or a blank submit.';

comment on column public.submissions.points is
  'Locked score. Rarity uses the tier points. single and pick3 use a flat score plus a speed bonus; those amounts are not fixed yet, so points has no upper bound.';

create table public.answer_counts (
  id uuid primary key default gen_random_uuid(),
  prompt_id uuid not null,
  valid_answer_id uuid not null,
  normalized_key text not null,
  answer_count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint answer_counts_answer_fkey
    foreign key (valid_answer_id, prompt_id)
    references public.prompt_valid_answers (id, prompt_id)
    on update cascade
    on delete cascade,
  constraint answer_counts_key_trimmed check (
    normalized_key = btrim(normalized_key)
    and char_length(normalized_key) > 0
  ),
  constraint answer_counts_answer_count_nonnegative check (answer_count >= 0),
  constraint answer_counts_valid_answer_id_key unique (valid_answer_id),
  constraint answer_counts_prompt_key_key unique (prompt_id, normalized_key)
);

comment on table public.answer_counts is
  'Lifetime match counts per valid answer, not per day. answer_count is the count term in the rarity formula. The player being scored is included before the share is calculated.';

create table public.streaks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  mode public.game_mode not null,
  current_streak integer not null default 0,
  longest_streak integer not null default 0,
  last_played_on date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint streaks_user_id_fkey
    foreign key (user_id) references public.users (id) on delete cascade,
  constraint streaks_user_mode_key unique (user_id, mode),
  constraint streaks_current_nonnegative check (current_streak >= 0),
  constraint streaks_longest_nonnegative check (longest_streak >= 0),
  constraint streaks_longest_gte_current check (longest_streak >= current_streak)
);

comment on table public.streaks is
  'One streak row per user per mode. last_played_on is an Australia/Sydney date. The transition rule is M1.';

create index prompt_valid_answers_player_id_idx
  on public.prompt_valid_answers (player_id)
  where player_id is not null;

create index answer_aliases_valid_answer_id_idx
  on public.answer_aliases (valid_answer_id);

create index daily_sets_published_play_date_idx
  on public.daily_sets (play_date)
  where status = 'published';

create index daily_set_prompts_prompt_id_idx
  on public.daily_set_prompts (prompt_id);

create index attempts_daily_set_id_idx
  on public.attempts (daily_set_id);

create index attempts_user_started_idx
  on public.attempts (user_id, started_at desc);

create index submissions_daily_set_prompt_id_idx
  on public.submissions (daily_set_prompt_id);

create index submissions_valid_answer_id_idx
  on public.submissions (valid_answer_id)
  where valid_answer_id is not null;

create trigger users_set_updated_at
before update on public.users
for each row
execute function private.set_updated_at();

create trigger players_set_updated_at
before update on public.players
for each row
execute function private.set_updated_at();

create trigger prompts_set_updated_at
before update on public.prompts
for each row
execute function private.set_updated_at();

create trigger prompt_valid_answers_set_updated_at
before update on public.prompt_valid_answers
for each row
execute function private.set_updated_at();

create trigger daily_sets_set_updated_at
before update on public.daily_sets
for each row
execute function private.set_updated_at();

create trigger attempts_set_updated_at
before update on public.attempts
for each row
execute function private.set_updated_at();

create trigger answer_counts_set_updated_at
before update on public.answer_counts
for each row
execute function private.set_updated_at();

create trigger streaks_set_updated_at
before update on public.streaks
for each row
execute function private.set_updated_at();

create trigger answer_aliases_key_available
before insert or update on public.answer_aliases
for each row
execute function private.assert_answer_alias_key_available();

create trigger prompt_valid_answers_key_available
before insert or update on public.prompt_valid_answers
for each row
execute function private.assert_valid_answer_key_available();

create constraint trigger prompt_valid_answers_shape
after insert or update or delete on public.prompt_valid_answers
deferrable initially deferred
for each row
execute function private.assert_prompt_answer_shape();

create trigger prompt_valid_answers_frozen_when_published
before insert or update or delete on public.prompt_valid_answers
for each row
execute function private.freeze_answers_on_published_prompt();

create trigger answer_aliases_frozen_when_published
before insert or update or delete on public.answer_aliases
for each row
execute function private.freeze_answers_on_published_prompt();

create trigger prompts_protect_identity
before update on public.prompts
for each row
execute function private.protect_prompt_identity();

create trigger prompts_protect_source_note
before update on public.prompts
for each row
execute function private.protect_published_source_note();

create trigger daily_set_prompts_match_mode
before insert or update on public.daily_set_prompts
for each row
execute function private.assert_daily_prompt_mode();

create trigger daily_set_prompts_frozen_when_published
before insert or update or delete on public.daily_set_prompts
for each row
execute function private.protect_published_daily_set_prompts();

create trigger daily_sets_publishable
after insert or update of status on public.daily_sets
for each row
when (new.status = 'published')
execute function private.assert_daily_set_publishable();

create trigger daily_sets_protect_identity
before update on public.daily_sets
for each row
execute function private.protect_daily_set_identity();

create trigger attempts_require_published_set
before insert or update of daily_set_id on public.attempts
for each row
execute function private.assert_attempt_on_published_set();

create trigger submissions_shape
before insert on public.submissions
for each row
execute function private.assert_submission_shape();

create trigger submissions_immutable
before update on public.submissions
for each row
execute function private.prevent_submission_mutation();

-- Deny by default. No policies are created for anon or authenticated.
-- service_role has BYPASSRLS, so the Next.js server can still read and write.
-- FORCE makes a non-bypass table owner subject to the same denial.
do $rls$
declare
  game_table text;
begin
  foreach game_table in array array[
    'users',
    'players',
    'player_aliases',
    'prompts',
    'prompt_valid_answers',
    'answer_aliases',
    'daily_sets',
    'daily_set_prompts',
    'attempts',
    'submissions',
    'answer_counts',
    'streaks'
  ]
  loop
    execute format(
      'alter table public.%I enable row level security',
      game_table
    );
    execute format(
      'alter table public.%I force row level security',
      game_table
    );
    execute format(
      'revoke all on table public.%I from public, anon, authenticated',
      game_table
    );
    execute format(
      'grant all on table public.%I to service_role',
      game_table
    );
  end loop;
end;
$rls$;

revoke all on all functions in schema private from public, anon, authenticated;
grant execute on all functions in schema private to service_role;
