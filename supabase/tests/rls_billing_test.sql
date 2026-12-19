-- Security tests for the billing tables and policies, run against a plain
-- Postgres that imitates Supabase's roles (see supabase/tests/run.sh).
-- Every check raises an exception if the database lets something through
-- that it shouldn't.

\set ON_ERROR_STOP on

-- Two users; Alice is on Pro+, Bob is on Free.
insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.test'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.test');

-- The server (service role, bypasses RLS) records Alice's paid plan.
set role service_role;
insert into public.subscriptions (user_id, stripe_customer_id, stripe_subscription_id, plan, status)
values ('11111111-1111-1111-1111-111111111111', 'cus_alice', 'sub_alice', 'pro_plus', 'active');
reset role;

-- ---------------------------------------------------------------- as Bob
set role authenticated;
set request.jwt.claims to '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';

do $$
begin
  -- Bob can't see Alice's subscription.
  if (select count(*) from public.subscriptions) <> 0 then
    raise exception 'FAIL: Bob can read another user''s subscription';
  end if;

  -- Bob can't give himself a paid plan…
  begin
    insert into public.subscriptions (user_id, plan, status)
    values ('22222222-2222-2222-2222-222222222222', 'pro_plus', 'active');
    raise exception 'FAIL: Bob inserted a subscription row';
  exception when insufficient_privilege then null;
  end;

  -- …or change anyone's plan…
  begin
    update public.subscriptions set plan = 'free' where user_id = '11111111-1111-1111-1111-111111111111';
    raise exception 'FAIL: Bob updated a subscription row';
  exception when insufficient_privilege then null;
  end;

  -- …or delete rows.
  begin
    delete from public.subscriptions;
    raise exception 'FAIL: Bob deleted subscription rows';
  exception when insufficient_privilege then null;
  end;

  -- Usage history can't be erased to reset a daily limit.
  insert into public.generation_events (user_id, kind) values ('22222222-2222-2222-2222-222222222222', 'build');
  delete from public.generation_events;
  if (select count(*) from public.generation_events) <> 1 then
    raise exception 'FAIL: Bob erased his usage history';
  end if;

  -- And he can't record usage in someone else's name.
  begin
    insert into public.generation_events (user_id, kind) values ('11111111-1111-1111-1111-111111111111', 'build');
    raise exception 'FAIL: Bob inserted an event for Alice';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- --------------------------------------------------------------- as Alice
set role authenticated;
set request.jwt.claims to '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}';

do $$
begin
  -- Alice can read her own plan.
  if (select plan from public.subscriptions) is distinct from 'pro_plus' then
    raise exception 'FAIL: Alice can''t read her own subscription';
  end if;

  -- She can't upgrade or extend herself either.
  begin
    update public.subscriptions set current_period_end = now() + interval '10 years';
    raise exception 'FAIL: Alice changed her own subscription';
  exception when insufficient_privilege then null;
  end;

  -- With a live paid plan, the old self-delete function refuses (the server
  -- path cancels in Stripe first).
  begin
    perform public.delete_my_account();
    raise exception 'FAIL: delete_my_account ran with an active paid plan';
  exception when raise_exception then
    if sqlerrm <> 'active_subscription' then raise; end if;
  end;
end $$;
reset role;

-- ------------------------------------------------------- anonymous visitor
set role anon;
set request.jwt.claims to '{"role":"anon"}';
do $$
begin
  if (select count(*) from public.subscriptions) <> 0 then
    raise exception 'FAIL: anonymous visitors can read subscriptions';
  end if;
  begin
    insert into public.subscriptions (user_id, plan, status)
    values ('11111111-1111-1111-1111-111111111111', 'pro', 'active');
    raise exception 'FAIL: anonymous insert into subscriptions';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- ------------------------------------------- free users can still self-delete
set role authenticated;
set request.jwt.claims to '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';
select public.delete_my_account();
reset role;
do $$
begin
  if exists (select 1 from auth.users where id = '22222222-2222-2222-2222-222222222222') then
    raise exception 'FAIL: free user could not delete their account';
  end if;
  if exists (select 1 from public.generation_events where user_id = '22222222-2222-2222-2222-222222222222') then
    raise exception 'FAIL: deleted user''s usage history was left behind';
  end if;
end $$;

-- Deleting Alice's account (as the server does) removes her subscription row.
delete from auth.users where id = '11111111-1111-1111-1111-111111111111';
do $$
begin
  if exists (select 1 from public.subscriptions) then
    raise exception 'FAIL: subscription row survived account deletion';
  end if;
end $$;

-- Plans outside free/pro/pro_plus are rejected outright.
insert into auth.users (id, email) values ('33333333-3333-3333-3333-333333333333', 'c@example.test');
do $$
begin
  insert into public.subscriptions (user_id, plan, status) values ('33333333-3333-3333-3333-333333333333', 'ultra', 'active');
  raise exception 'FAIL: unknown plan accepted';
exception when check_violation then null;
end $$;

\echo 'ALL RLS BILLING TESTS PASSED'
