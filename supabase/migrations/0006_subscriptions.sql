-- Paid plans (Free / Pro / Pro+), kept in sync with Stripe.
-- Non-destructive: adds one table and replaces delete_my_account().
--
-- Security model:
-- - Users can READ their own subscription row and nothing else.
-- - There are deliberately no insert/update/delete policies: only the
--   server writes here (the verified Stripe webhook, using the secret
--   service-role key, which bypasses RLS). A user can never give
--   themselves a paid plan from the browser or the mobile app.

create table if not exists public.subscriptions (
  user_id uuid primary key references auth.users (id) on delete cascade,
  stripe_customer_id text unique,
  stripe_subscription_id text unique,
  plan text not null default 'free' check (plan in ('free', 'pro', 'pro_plus')),
  -- Stripe's subscription status (active, trialing, past_due, canceled, …),
  -- or 'none' before the first checkout.
  status text not null default 'none',
  price_id text,
  current_period_end timestamptz,
  cancel_at_period_end boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.subscriptions enable row level security;

drop policy if exists "Users can view their own subscription" on public.subscriptions;
create policy "Users can view their own subscription"
  on public.subscriptions for select
  using (auth.uid() = user_id);

-- Belt and braces on top of RLS: signed-in and anonymous clients can't write.
revoke insert, update, delete, truncate on public.subscriptions from anon, authenticated;

drop trigger if exists subscriptions_set_updated_at on public.subscriptions;
create trigger subscriptions_set_updated_at
  before update on public.subscriptions
  for each row execute procedure public.set_updated_at();

-- Account deletion from the apps goes through the server, which cancels any
-- paid subscription in Stripe first. This keeps an older app version (which
-- calls this function directly) from deleting an account while Stripe keeps
-- billing it.
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if exists (
    select 1 from public.subscriptions
    where user_id = auth.uid()
      and plan <> 'free'
      and status in ('active', 'trialing', 'past_due', 'unpaid', 'incomplete', 'paused')
  ) then
    raise exception 'active_subscription'
      using hint = 'Cancel the paid plan before deleting the account.';
  end if;
  delete from auth.users where id = auth.uid();
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
