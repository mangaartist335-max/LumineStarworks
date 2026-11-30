-- MoneyBeats Phase 5, part 1: the commercial foundation.
--
-- Organizations (artists, labels, sponsors and other businesses), their
-- members, MoneyBeats staff roles, business terms, global commercial switches
-- and the commercial audit trail.
--
-- Security model (same as Phase 4, plus):
--   * Every write goes through a SECURITY DEFINER function that checks the
--     caller's role from server-controlled tables. Nobody can grant
--     themselves a role: organization roles come from membership rows the
--     functions write, and staff roles can only be granted by another
--     MoneyBeats administrator (or bootstrapped once from the database).
--   * Staff functions also need a second sign-in factor (MFA, `aal2`) unless
--     the `admin_mfa_required` switch is turned off.
--   * Real-money campaigns stay off until the `production_campaigns` switch
--     is turned on by an administrator, and the switch itself refuses while
--     the business terms are still a draft.
--   * Sandbox data is marked as sandbox everywhere and can't be created in a
--     production deployment.

-- New private functions aren't callable by everyone by default; each one is
-- granted explicitly where it's needed (RLS helpers to `authenticated`).
alter default privileges in schema private revoke execute on functions from public;

-- RLS policies call a few private helper functions, so signed-in users need
-- to be able to resolve the schema. Private tables have no grants, so this
-- doesn't make any data readable, and the Data API doesn't expose `private`.
grant usage on schema private to authenticated, service_role;

-- ----------------------------------------------------------- deployment

-- Which kind of deployment this database is. Defaults to the strictest
-- ("production"); local development sets "development" in seed.sql, and
-- staging projects set "staging" during setup (docs/COMMERCIAL.md).
create table private.deployment_settings (
  singleton boolean primary key default true,
  environment text not null default 'production',
  updated_at timestamptz not null default now(),
  constraint deployment_singleton check (singleton),
  constraint deployment_environment check (environment in ('development', 'staging', 'production'))
);
insert into private.deployment_settings default values;

create or replace function private.environment()
returns text
language sql
stable
set search_path = ''
as $$
  select coalesce((select environment from private.deployment_settings), 'production');
$$;

create or replace function private.sandbox_allowed()
returns boolean
language sql
stable
set search_path = ''
as $$
  select private.environment() in ('development', 'staging');
$$;

-- ------------------------------------------------------------ switches

create table private.commercial_flags (
  flag text primary key,
  enabled boolean not null,
  note text not null default '',
  updated_by uuid references auth.users (id) on delete set null,
  updated_at timestamptz not null default now(),
  constraint commercial_flags_known check (flag in (
    'production_campaigns', 'stripe_live_mode', 'partner_bitlabs', 'admin_mfa_required'
  ))
);

insert into private.commercial_flags (flag, enabled, note) values
  ('production_campaigns', false, 'Real-money campaigns stay off until commercial, legal and provider approvals exist.'),
  ('stripe_live_mode', false, 'Payments run in Stripe test mode only.'),
  ('partner_bitlabs', false, 'BitLabs is prepared but not active.'),
  ('admin_mfa_required', true, 'Staff tools need a second sign-in factor.');

create or replace function private.flag(p_flag text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((select enabled from private.commercial_flags where flag = p_flag), false);
$$;

-- ---------------------------------------------------------------- errors

-- Raises a machine-readable error. The message is a short code the apps map
-- to friendly text; the detail names the field or reason.
create or replace function private.fail(p_code text, p_detail text default null)
returns void
language plpgsql
set search_path = ''
as $$
begin
  raise exception '%', p_code using errcode = 'P0001', detail = coalesce(p_detail, '');
end;
$$;

-- The verified caller (from the access token), or an error.
create or replace function private.caller()
returns uuid
language plpgsql
volatile
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    perform private.fail('not_authenticated');
  end if;
  return uid;
end;
$$;

-- True when the caller's email is confirmed (read from Auth, not metadata).
create or replace function private.email_confirmed(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select email_confirmed_at is not null from auth.users where id = p_user), false);
$$;

-- Plain, single-line text of a sensible length.
create or replace function private.clean_text(p_value text, p_field text, p_min integer, p_max integer)
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  v text := btrim(coalesce(p_value, ''));
begin
  if char_length(v) < p_min or char_length(v) > p_max then
    perform private.fail('invalid_field', p_field);
  end if;
  if v ~ '[[:cntrl:]]' then
    perform private.fail('invalid_field', p_field);
  end if;
  return nullif(v, '');
end;
$$;

-- Multi-line text (descriptions): newlines and tabs are fine, other control
-- characters aren't.
create or replace function private.clean_paragraphs(p_value text, p_field text, p_min integer, p_max integer)
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  v text := btrim(coalesce(p_value, ''));
begin
  if char_length(v) < p_min or char_length(v) > p_max then
    perform private.fail('invalid_field', p_field);
  end if;
  if v ~ '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]' then
    perform private.fail('invalid_field', p_field);
  end if;
  return nullif(v, '');
end;
$$;

-- ------------------------------------------------------------ audit trail

-- Append-only. Details never hold card data, secrets or listening content.
create table private.commercial_audit_events (
  event_id bigint generated always as identity primary key,
  actor_id uuid,
  actor_role text not null,
  organization_id uuid,
  action_type text not null,
  resource_type text not null,
  resource_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  constraint audit_actor_role check (actor_role in (
    'listener', 'business_owner', 'business_manager', 'business_analyst',
    'moneybeats_admin', 'campaign_reviewer', 'finance_admin',
    'server', 'payment_provider', 'partner_provider', 'system'
  )),
  constraint audit_details_object check (
    jsonb_typeof(details) = 'object' and pg_column_size(details) <= 8192
  )
);

create index commercial_audit_org on private.commercial_audit_events (organization_id, created_at desc);
create index commercial_audit_resource on private.commercial_audit_events (resource_type, resource_id);
create index commercial_audit_time on private.commercial_audit_events (created_at desc);

create or replace function private.forbid_changes()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'append_only' using errcode = '42501', detail = tg_table_name;
end;
$$;

create trigger commercial_audit_append_only
  before update or delete on private.commercial_audit_events
  for each row execute function private.forbid_changes();

create or replace function private.audit(
  p_actor uuid,
  p_actor_role text,
  p_org uuid,
  p_action text,
  p_resource_type text,
  p_resource_id text,
  p_details jsonb default '{}'::jsonb
)
returns void
language sql
set search_path = ''
as $$
  insert into private.commercial_audit_events (
    actor_id, actor_role, organization_id, action_type, resource_type, resource_id, details
  ) values (p_actor, p_actor_role, p_org, p_action, p_resource_type, p_resource_id, coalesce(p_details, '{}'::jsonb));
$$;

-- ------------------------------------------------------------ staff roles

create table private.platform_roles (
  role_grant_id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null,
  granted_by uuid references auth.users (id) on delete set null,
  granted_at timestamptz not null default now(),
  revoked_by uuid references auth.users (id) on delete set null,
  revoked_at timestamptz,
  constraint platform_roles_known check (role in ('moneybeats_admin', 'campaign_reviewer', 'finance_admin')),
  constraint platform_roles_revoked_after check (revoked_at is null or revoked_at >= granted_at)
);

create unique index platform_roles_one_active on private.platform_roles (user_id, role) where revoked_at is null;

create or replace function private.has_platform_role(p_user uuid, p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from private.platform_roles
    where user_id = p_user and role = any (p_roles) and revoked_at is null
  );
$$;

create or replace function private.is_staff(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.has_platform_role(p_user, array['moneybeats_admin', 'campaign_reviewer', 'finance_admin']);
$$;

-- The caller's strongest matching staff role, after checking MFA. Raises
-- 'forbidden' or 'mfa_required'.
create or replace function private.require_staff(p_roles text[])
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  matched text;
begin
  select role into matched from private.platform_roles
  where user_id = uid and role = any (p_roles) and revoked_at is null
  order by array_position(array['moneybeats_admin', 'finance_admin', 'campaign_reviewer'], role)
  limit 1;
  if matched is null then
    perform private.fail('forbidden', 'staff_role_required');
  end if;
  if private.flag('admin_mfa_required') and coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then
    perform private.fail('mfa_required');
  end if;
  return matched;
end;
$$;

-- One-time bootstrap: makes the first MoneyBeats administrator. Only works
-- while no administrator exists, and only from a privileged database
-- session (SQL editor / service role), never from the apps.
create or replace function private.bootstrap_platform_admin(p_email text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  target uuid;
begin
  if exists (select 1 from private.platform_roles where role = 'moneybeats_admin' and revoked_at is null) then
    perform private.fail('admin_exists');
  end if;
  select id into target from auth.users where lower(email) = lower(btrim(p_email)) and email_confirmed_at is not null;
  if target is null then
    perform private.fail('not_found', 'user');
  end if;
  insert into private.platform_roles (user_id, role) values (target, 'moneybeats_admin');
  perform private.audit(null, 'system', null, 'platform_role_bootstrapped', 'platform_role', target::text,
    jsonb_build_object('role', 'moneybeats_admin'));
  return target;
end;
$$;

-- ---------------------------------------------------------- organizations

create table public.organizations (
  organization_id uuid primary key default gen_random_uuid(),
  organization_name text not null,
  organization_type text not null,
  country_code text not null,
  website text,
  description text,
  verification_status text not null default 'pending_review',
  review_note text,
  reviewed_by uuid references auth.users (id) on delete set null,
  reviewed_at timestamptz,
  is_sandbox boolean not null default false,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint organizations_name check (
    char_length(btrim(organization_name)) between 2 and 80 and organization_name !~ '[[:cntrl:]]'
  ),
  constraint organizations_type check (organization_type in (
    'independent_artist', 'record_label', 'commercial_sponsor', 'audio_manufacturer',
    'music_technology', 'market_research', 'entertainment', 'other'
  )),
  constraint organizations_country check (country_code ~ '^[A-Z]{2}$'),
  constraint organizations_website check (
    website is null or (website ~ '^https://[A-Za-z0-9.-]+(/[^[:space:]]*)?$' and char_length(website) <= 200)
  ),
  constraint organizations_description check (description is null or char_length(description) <= 1000),
  constraint organizations_status check (verification_status in (
    'pending_review', 'approved', 'changes_requested', 'rejected', 'suspended'
  )),
  constraint organizations_review_note check (review_note is null or char_length(review_note) <= 1000)
);

create trigger organizations_touch
  before update on public.organizations
  for each row execute function private.touch_updated_at();

create table public.organization_members (
  organization_id uuid not null references public.organizations (organization_id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  organization_role text not null,
  membership_status text not null default 'active',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (organization_id, user_id),
  constraint members_role check (organization_role in ('owner', 'manager', 'analyst')),
  constraint members_status check (membership_status in ('active', 'removed'))
);

create index organization_members_user on public.organization_members (user_id) where membership_status = 'active';

create trigger organization_members_touch
  before update on public.organization_members
  for each row execute function private.touch_updated_at();

-- The caller's active role in an organization, or null.
create or replace function private.org_role(p_org uuid, p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select organization_role from public.organization_members
  where organization_id = p_org and user_id = p_user and membership_status = 'active';
$$;

create or replace function private.is_org_member(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.org_role(p_org, auth.uid()) is not null;
$$;

-- Checks the caller holds one of [p_roles] in the organization. Returns the
-- role as an audit actor role (e.g. 'business_owner').
create or replace function private.require_org_role(p_org uuid, p_roles text[])
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor text := private.org_role(p_org, private.caller());
begin
  if actor is null or not (actor = any (p_roles)) then
    perform private.fail('forbidden', 'organization_role_required');
  end if;
  return 'business_' || actor;
end;
$$;

-- Invitations: the owner shares a one-time code; it only works for the
-- invited email address, once confirmed. Only a hash of the code is stored.
create table public.organization_invitations (
  invitation_id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (organization_id) on delete cascade,
  invited_email text not null,
  organization_role text not null,
  token_hash text not null unique,
  invited_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  accepted_by uuid references auth.users (id) on delete set null,
  accepted_at timestamptz,
  revoked_at timestamptz,
  constraint invitations_email check (invited_email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' and char_length(invited_email) <= 254),
  constraint invitations_role check (organization_role in ('manager', 'analyst', 'owner')),
  constraint invitations_hash check (token_hash ~ '^[a-f0-9]{64}$')
);

create index organization_invitations_org on public.organization_invitations (organization_id, created_at desc);

-- -------------------------------------------------------- business terms

-- Versions of the MoneyBeats Business terms. The first one is a draft
-- placeholder: real-money campaigns can't be switched on while the current
-- terms are a draft (they need legal review first).
create table private.business_terms (
  terms_version text primary key,
  title text not null,
  summary text not null,
  is_draft boolean not null default true,
  is_current boolean not null default false,
  published_at timestamptz not null default now(),
  constraint business_terms_version check (terms_version ~ '^[A-Za-z0-9._-]{1,40}$')
);
create unique index business_terms_one_current on private.business_terms (is_current) where is_current;

insert into private.business_terms (terms_version, title, summary, is_draft, is_current) values (
  'business-terms-2026-11-draft',
  'MoneyBeats Business campaign terms (draft)',
  'Campaign purchases buy commercial campaign services. Listener reward budgets are only used for '
  || 'accepted completions of your campaign. MoneyBeats keeps the service allocation shown on each quote. '
  || 'Unused reward budget can be refunded. Results are activity records and voluntary feedback; they '
  || 'can''t prove attention and don''t guarantee reviews, placements or streams. '
  || 'This is a development draft awaiting legal review.',
  true, true
);

create table public.commercial_agreements (
  agreement_id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (organization_id) on delete cascade,
  terms_version text not null,
  accepted_by uuid references auth.users (id) on delete set null,
  accepted_at timestamptz not null default now(),
  agreement_status text not null default 'active',
  constraint agreements_status check (agreement_status in ('active', 'superseded', 'terminated')),
  constraint agreements_version check (terms_version ~ '^[A-Za-z0-9._-]{1,40}$')
);

create unique index commercial_agreements_one_per_version
  on public.commercial_agreements (organization_id, terms_version) where agreement_status = 'active';

create or replace function private.current_terms()
returns private.business_terms
language sql
stable
set search_path = ''
as $$
  select * from private.business_terms where is_current limit 1;
$$;

create or replace function private.has_current_agreement(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.commercial_agreements a
    where a.organization_id = p_org
      and a.agreement_status = 'active'
      and a.terms_version = (select terms_version from private.business_terms where is_current limit 1)
  );
$$;

-- --------------------------------------------------------------- policies

alter table public.organizations enable row level security;
alter table public.organization_members enable row level security;
alter table public.organization_invitations enable row level security;
alter table public.commercial_agreements enable row level security;

create policy "Organizations: members and staff read"
  on public.organizations for select to authenticated
  using (private.is_org_member(organization_id) or private.is_staff((select auth.uid())));

create policy "Members: colleagues and staff read"
  on public.organization_members for select to authenticated
  using (private.is_org_member(organization_id) or private.is_staff((select auth.uid())));

create policy "Invitations: owners read"
  on public.organization_invitations for select to authenticated
  using (private.org_role(organization_id, (select auth.uid())) = 'owner');

create policy "Agreements: members and staff read"
  on public.commercial_agreements for select to authenticated
  using (private.is_org_member(organization_id) or private.is_staff((select auth.uid())));

revoke all on table public.organizations, public.organization_members,
  public.organization_invitations, public.commercial_agreements from anon, authenticated;
grant select on table public.organizations, public.organization_members, public.commercial_agreements to authenticated;
grant select (invitation_id, organization_id, invited_email, organization_role, invited_by,
  created_at, expires_at, accepted_by, accepted_at, revoked_at)
  on table public.organization_invitations to authenticated;

grant execute on function private.is_org_member(uuid) to authenticated;
grant execute on function private.is_staff(uuid) to authenticated;
grant execute on function private.org_role(uuid, uuid) to authenticated;

-- ------------------------------------------------- rate limits (database)

-- Rate limits for functions people call directly (shares Phase 4's table).
create or replace function private.rate_limit(p_bucket text, p_max integer, p_window_seconds integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.consume_rate_limit(private.caller(), p_bucket, p_max, p_window_seconds) then
    perform private.fail('rate_limited', p_bucket);
  end if;
end;
$$;

-- ----------------------------------------------- organization functions

-- Registers a business: creates the organization with the caller as owner.
-- Production organizations wait for MoneyBeats review. Sandbox
-- organizations (development and staging only) are approved at once and can
-- only ever run sandbox campaigns.
create or replace function public.business_create_organization(
  p_name text,
  p_type text,
  p_country text,
  p_website text default null,
  p_description text default null,
  p_sandbox boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  org uuid;
  sandbox boolean := coalesce(p_sandbox, false);
begin
  perform private.rate_limit('business-create-org', 5, 86400);
  if not private.email_confirmed(uid) then
    perform private.fail('email_not_confirmed');
  end if;
  if sandbox and not private.sandbox_allowed() then
    perform private.fail('sandbox_unavailable');
  end if;

  insert into public.organizations (
    organization_name, organization_type, country_code, website, description,
    verification_status, is_sandbox, created_by, reviewed_at, review_note
  ) values (
    private.clean_text(p_name, 'organization_name', 2, 80),
    p_type,
    upper(btrim(coalesce(p_country, ''))),
    private.clean_text(p_website, 'website', 0, 200),
    private.clean_paragraphs(p_description, 'description', 0, 1000),
    case when sandbox then 'approved' else 'pending_review' end,
    sandbox,
    uid,
    case when sandbox then now() end,
    case when sandbox then 'Sandbox organization: approved automatically, test campaigns only.' end
  ) returning organization_id into org;

  insert into public.organization_members (organization_id, user_id, organization_role)
  values (org, uid, 'owner');

  perform private.audit(uid, 'business_owner', org, 'organization_registered', 'organization', org::text,
    jsonb_build_object('type', p_type, 'sandbox', sandbox));
  return org;
exception
  when check_violation then
    perform private.fail('invalid_field', 'organization');
    return null;
end;
$$;

-- Owners and managers can edit the profile. The name and type are fixed once
-- MoneyBeats has approved them (changing them needs a new review by staff).
create or replace function public.business_update_organization(
  p_org uuid,
  p_name text default null,
  p_type text default null,
  p_country text default null,
  p_website text default null,
  p_description text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor text := private.require_org_role(p_org, array['owner', 'manager']);
  org public.organizations;
begin
  select * into org from public.organizations where organization_id = p_org for update;
  if org.verification_status in ('approved', 'suspended', 'rejected')
    and ((p_name is not null and btrim(p_name) <> org.organization_name)
      or (p_type is not null and p_type <> org.organization_type)) then
    perform private.fail('locked_after_review', 'organization_name');
  end if;

  update public.organizations set
    organization_name = coalesce(private.clean_text(p_name, 'organization_name', 2, 80), organization_name),
    organization_type = coalesce(p_type, organization_type),
    country_code = coalesce(upper(nullif(btrim(p_country), '')), country_code),
    website = case when p_website is null then website else private.clean_text(p_website, 'website', 0, 200) end,
    description = case when p_description is null then description
                       else private.clean_paragraphs(p_description, 'description', 0, 1000) end,
    verification_status = case when verification_status = 'changes_requested' then 'pending_review'
                               else verification_status end
  where organization_id = p_org;

  perform private.audit(auth.uid(), actor, p_org, 'organization_updated', 'organization', p_org::text);
exception
  when check_violation then
    perform private.fail('invalid_field', 'organization');
end;
$$;

-- Creates an invitation and returns the one-time code to share. Owners only.
create or replace function public.business_invite_member(p_org uuid, p_email text, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor text := private.require_org_role(p_org, array['owner']);
  token text := translate(encode(extensions.gen_random_bytes(24), 'base64'), '+/=', '-_');
  invite public.organization_invitations;
begin
  perform private.rate_limit('business-invite', 30, 86400);
  insert into public.organization_invitations (
    organization_id, invited_email, organization_role, token_hash, invited_by, expires_at
  ) values (
    p_org, lower(btrim(coalesce(p_email, ''))), p_role,
    encode(extensions.digest(token, 'sha256'), 'hex'), auth.uid(), now() + interval '7 days'
  ) returning * into invite;

  perform private.audit(auth.uid(), actor, p_org, 'member_invited', 'invitation', invite.invitation_id::text,
    jsonb_build_object('role', p_role));
  return jsonb_build_object(
    'invitation_id', invite.invitation_id,
    'token', token,
    'expires_at', invite.expires_at
  );
exception
  when check_violation then
    perform private.fail('invalid_field', 'invitation');
    return null;
end;
$$;

create or replace function public.business_revoke_invitation(p_invitation uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  invite public.organization_invitations;
  actor text;
begin
  select * into invite from public.organization_invitations where invitation_id = p_invitation for update;
  if not found then
    perform private.fail('not_found', 'invitation');
  end if;
  actor := private.require_org_role(invite.organization_id, array['owner']);
  update public.organization_invitations set revoked_at = coalesce(revoked_at, now())
  where invitation_id = p_invitation;
  perform private.audit(auth.uid(), actor, invite.organization_id, 'invitation_revoked', 'invitation', p_invitation::text);
end;
$$;

-- Accepts an invitation. The signed-in account's confirmed email (from Auth,
-- not editable metadata) must match the invitation.
create or replace function public.accept_organization_invitation(p_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  invite public.organization_invitations;
  account_email text;
begin
  perform private.rate_limit('accept-invitation', 20, 3600);
  select * into invite from public.organization_invitations
  where token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  for update;
  if not found or invite.revoked_at is not null or invite.accepted_at is not null or invite.expires_at < now() then
    perform private.fail('invitation_invalid');
  end if;

  select lower(email) into account_email from auth.users where id = uid and email_confirmed_at is not null;
  if account_email is null or account_email <> invite.invited_email then
    perform private.fail('invitation_wrong_account');
  end if;

  insert into public.organization_members (organization_id, user_id, organization_role)
  values (invite.organization_id, uid, invite.organization_role)
  on conflict (organization_id, user_id) do update
    set organization_role = excluded.organization_role, membership_status = 'active';

  update public.organization_invitations
  set accepted_by = uid, accepted_at = now()
  where invitation_id = invite.invitation_id;

  perform private.audit(uid, 'business_' || invite.organization_role, invite.organization_id,
    'invitation_accepted', 'invitation', invite.invitation_id::text);
  return invite.organization_id;
end;
$$;

create or replace function private.active_owner_count(p_org uuid)
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from public.organization_members
  where organization_id = p_org and organization_role = 'owner' and membership_status = 'active';
$$;

create or replace function public.business_update_member_role(p_org uuid, p_user uuid, p_role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor text := private.require_org_role(p_org, array['owner']);
  member_role text := private.org_role(p_org, p_user);
begin
  if member_role is null then
    perform private.fail('not_found', 'member');
  end if;
  if p_role not in ('owner', 'manager', 'analyst') then
    perform private.fail('invalid_field', 'organization_role');
  end if;
  if member_role = 'owner' and p_role <> 'owner' and private.active_owner_count(p_org) <= 1 then
    perform private.fail('last_owner');
  end if;
  update public.organization_members set organization_role = p_role
  where organization_id = p_org and user_id = p_user;
  perform private.audit(auth.uid(), actor, p_org, 'member_role_changed', 'member', p_user::text,
    jsonb_build_object('from', member_role, 'to', p_role));
end;
$$;

-- Owners remove members; anyone can leave. The last owner can't leave.
create or replace function public.business_remove_member(p_org uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  actor text;
  target_role text := private.org_role(p_org, p_user);
begin
  if p_user = uid then
    actor := 'business_' || coalesce(target_role, 'analyst');
    if target_role is null then
      perform private.fail('not_found', 'member');
    end if;
  else
    actor := private.require_org_role(p_org, array['owner']);
  end if;
  if target_role is null then
    perform private.fail('not_found', 'member');
  end if;
  if target_role = 'owner' and private.active_owner_count(p_org) <= 1 then
    perform private.fail('last_owner');
  end if;
  update public.organization_members set membership_status = 'removed'
  where organization_id = p_org and user_id = p_user;
  perform private.audit(uid, actor, p_org, 'member_removed', 'member', p_user::text);
end;
$$;

-- Team list with names and emails, for colleagues only.
create or replace function public.business_members(p_org uuid)
returns table (
  user_id uuid,
  organization_role text,
  display_name text,
  email text,
  joined_at timestamptz,
  is_you boolean
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_org_role(p_org, array['owner', 'manager', 'analyst']);
  return query
    select m.user_id, m.organization_role, p.display_name, u.email::text, m.created_at, m.user_id = auth.uid()
    from public.organization_members m
    join auth.users u on u.id = m.user_id
    left join public.profiles p on p.id = m.user_id
    where m.organization_id = p_org and m.membership_status = 'active'
    order by array_position(array['owner', 'manager', 'analyst'], m.organization_role), m.created_at;
end;
$$;

create or replace function public.business_accept_terms(p_org uuid, p_terms_version text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor text := private.require_org_role(p_org, array['owner']);
  terms private.business_terms := private.current_terms();
begin
  if terms.terms_version is null or terms.terms_version <> p_terms_version then
    perform private.fail('terms_outdated');
  end if;
  update public.commercial_agreements set agreement_status = 'superseded'
  where organization_id = p_org and agreement_status = 'active' and terms_version <> p_terms_version;
  insert into public.commercial_agreements (organization_id, terms_version, accepted_by)
  values (p_org, p_terms_version, auth.uid())
  on conflict do nothing;
  perform private.audit(auth.uid(), actor, p_org, 'terms_accepted', 'agreement', p_terms_version);
end;
$$;

-- What the signed-in person can do commercially: their organizations,
-- staff roles and whether MFA is satisfied. Used by MoneyBeats Business to
-- decide what to show (the database still checks every action).
create or replace function public.my_commercial_access()
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  terms private.business_terms := private.current_terms();
begin
  return jsonb_build_object(
    'user_id', uid,
    'email_confirmed', private.email_confirmed(uid),
    'environment', private.environment(),
    'sandbox_allowed', private.sandbox_allowed(),
    'production_campaigns_enabled', private.flag('production_campaigns'),
    'staff_roles', coalesce((
      select jsonb_agg(role order by role) from private.platform_roles
      where user_id = uid and revoked_at is null
    ), '[]'::jsonb),
    'mfa_required_for_staff', private.flag('admin_mfa_required'),
    'aal', coalesce(auth.jwt() ->> 'aal', 'aal1'),
    'current_terms', jsonb_build_object(
      'version', terms.terms_version, 'title', terms.title, 'summary', terms.summary, 'is_draft', terms.is_draft
    ),
    'organizations', coalesce((
      select jsonb_agg(jsonb_build_object(
        'organization_id', o.organization_id,
        'organization_name', o.organization_name,
        'organization_type', o.organization_type,
        'verification_status', o.verification_status,
        'is_sandbox', o.is_sandbox,
        'role', m.organization_role,
        'has_current_agreement', private.has_current_agreement(o.organization_id)
      ) order by o.created_at)
      from public.organization_members m
      join public.organizations o using (organization_id)
      where m.user_id = uid and m.membership_status = 'active'
    ), '[]'::jsonb)
  );
end;
$$;

-- ------------------------------------------------------- staff: roles

create or replace function public.admin_grant_platform_role(p_email text, p_role text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin']);
  target uuid;
begin
  select id into target from auth.users
  where lower(email) = lower(btrim(coalesce(p_email, ''))) and email_confirmed_at is not null;
  if target is null then
    perform private.fail('not_found', 'user');
  end if;
  if target = auth.uid() then
    perform private.fail('forbidden', 'self_grant');
  end if;
  if p_role not in ('moneybeats_admin', 'campaign_reviewer', 'finance_admin') then
    perform private.fail('invalid_field', 'role');
  end if;
  insert into private.platform_roles (user_id, role, granted_by)
  values (target, p_role, auth.uid())
  on conflict do nothing;
  perform private.audit(auth.uid(), actor_role, null, 'platform_role_granted', 'platform_role', target::text,
    jsonb_build_object('role', p_role));
  return target;
end;
$$;

create or replace function public.admin_revoke_platform_role(p_user uuid, p_role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin']);
begin
  if p_user = auth.uid() then
    perform private.fail('forbidden', 'self_revoke');
  end if;
  update private.platform_roles set revoked_at = now(), revoked_by = auth.uid()
  where user_id = p_user and role = p_role and revoked_at is null;
  if not found then
    perform private.fail('not_found', 'role');
  end if;
  perform private.audit(auth.uid(), actor_role, null, 'platform_role_revoked', 'platform_role', p_user::text,
    jsonb_build_object('role', p_role));
end;
$$;

create or replace function public.admin_list_platform_roles()
returns table (user_id uuid, email text, role text, granted_at timestamptz)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin']);
  return query
    select r.user_id, u.email::text, r.role, r.granted_at
    from private.platform_roles r join auth.users u on u.id = r.user_id
    where r.revoked_at is null
    order by u.email, r.role;
end;
$$;

-- Staff review of organizations.
create or replace function public.admin_review_organization(p_org uuid, p_decision text, p_note text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin', 'campaign_reviewer']);
  org public.organizations;
  next_status text;
begin
  select * into org from public.organizations where organization_id = p_org for update;
  if not found then
    perform private.fail('not_found', 'organization');
  end if;
  if private.org_role(p_org, auth.uid()) is not null then
    perform private.fail('conflict_of_interest');
  end if;
  next_status := case p_decision
    when 'approve' then 'approved'
    when 'request_changes' then 'changes_requested'
    when 'reject' then 'rejected'
    when 'suspend' then 'suspended'
    when 'reinstate' then 'approved'
  end;
  if next_status is null then
    perform private.fail('invalid_field', 'decision');
  end if;
  if p_decision in ('suspend', 'reinstate') and actor_role <> 'moneybeats_admin' then
    perform private.fail('forbidden', 'admin_only');
  end if;
  if p_decision = 'reinstate' and org.verification_status <> 'suspended' then
    perform private.fail('invalid_state', org.verification_status);
  end if;
  if p_decision in ('approve', 'request_changes', 'reject')
    and org.verification_status not in ('pending_review', 'changes_requested') then
    perform private.fail('invalid_state', org.verification_status);
  end if;

  update public.organizations set
    verification_status = next_status,
    review_note = private.clean_paragraphs(p_note, 'note', 0, 1000),
    reviewed_by = auth.uid(),
    reviewed_at = now()
  where organization_id = p_org;

  perform private.audit(auth.uid(), actor_role, p_org, 'organization_' || p_decision, 'organization', p_org::text,
    jsonb_build_object('from', org.verification_status, 'to', next_status));
  return next_status;
end;
$$;

create or replace function public.admin_list_organizations(p_status text default null)
returns table (
  organization_id uuid,
  organization_name text,
  organization_type text,
  country_code text,
  website text,
  description text,
  verification_status text,
  review_note text,
  is_sandbox boolean,
  member_count integer,
  created_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'campaign_reviewer', 'finance_admin']);
  return query
    select o.organization_id, o.organization_name, o.organization_type, o.country_code, o.website,
           o.description, o.verification_status, o.review_note, o.is_sandbox,
           (select count(*)::integer from public.organization_members m
            where m.organization_id = o.organization_id and m.membership_status = 'active'),
           o.created_at
    from public.organizations o
    where p_status is null or o.verification_status = p_status
    order by (o.verification_status = 'pending_review') desc, o.created_at desc
    limit 500;
end;
$$;

-- Global switches. Administrators only; every change is audited. Turning on
-- real-money campaigns is refused while the business terms are a draft or
-- outside a production deployment.
create or replace function public.admin_set_flag(p_flag text, p_enabled boolean, p_note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin']);
  v_note text := private.clean_paragraphs(p_note, 'note', 10, 500);
begin
  if not exists (select 1 from private.commercial_flags where flag = p_flag) then
    perform private.fail('not_found', 'flag');
  end if;
  if p_enabled and p_flag in ('production_campaigns', 'stripe_live_mode') then
    if private.environment() <> 'production' then
      perform private.fail('production_only');
    end if;
    if (private.current_terms()).is_draft then
      perform private.fail('terms_are_draft');
    end if;
  end if;
  update private.commercial_flags
  set enabled = p_enabled, note = v_note, updated_by = auth.uid(), updated_at = now()
  where flag = p_flag;
  perform private.audit(auth.uid(), actor_role, null, 'flag_changed', 'flag', p_flag,
    jsonb_build_object('enabled', p_enabled, 'note', v_note));
end;
$$;

create or replace function public.admin_list_flags()
returns table (flag text, enabled boolean, note text, updated_at timestamptz)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'campaign_reviewer', 'finance_admin']);
  return query select f.flag, f.enabled, f.note, f.updated_at from private.commercial_flags f order by f.flag;
end;
$$;

create or replace function public.admin_audit_log(
  p_org uuid default null,
  p_resource_type text default null,
  p_limit integer default 200
)
returns table (
  event_id bigint,
  actor_id uuid,
  actor_email text,
  actor_role text,
  organization_id uuid,
  action_type text,
  resource_type text,
  resource_id text,
  details jsonb,
  created_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'finance_admin', 'campaign_reviewer']);
  return query
    select e.event_id, e.actor_id, u.email::text, e.actor_role, e.organization_id, e.action_type,
           e.resource_type, e.resource_id, e.details, e.created_at
    from private.commercial_audit_events e
    left join auth.users u on u.id = e.actor_id
    where (p_org is null or e.organization_id = p_org)
      and (p_resource_type is null or e.resource_type = p_resource_type)
    order by e.event_id desc
    limit least(greatest(coalesce(p_limit, 200), 1), 1000);
end;
$$;

-- An organization's own activity log (owners), without staff identities.
create or replace function public.business_audit_log(p_org uuid, p_limit integer default 100)
returns table (
  event_id bigint,
  actor_role text,
  action_type text,
  resource_type text,
  resource_id text,
  created_at timestamptz,
  by_you boolean
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_org_role(p_org, array['owner']);
  return query
    select e.event_id,
           case when e.actor_role in ('moneybeats_admin', 'campaign_reviewer', 'finance_admin')
                then 'moneybeats_staff' else e.actor_role end,
           e.action_type, e.resource_type, e.resource_id, e.created_at, e.actor_id = auth.uid()
    from private.commercial_audit_events e
    where e.organization_id = p_org
    order by e.event_id desc
    limit least(greatest(coalesce(p_limit, 100), 1), 500);
end;
$$;

-- ---------------------------------------------------------------- grants

revoke all on function public.business_create_organization(text, text, text, text, text, boolean) from public, anon;
revoke all on function public.business_update_organization(uuid, text, text, text, text, text) from public, anon;
revoke all on function public.business_invite_member(uuid, text, text) from public, anon;
revoke all on function public.business_revoke_invitation(uuid) from public, anon;
revoke all on function public.accept_organization_invitation(text) from public, anon;
revoke all on function public.business_update_member_role(uuid, uuid, text) from public, anon;
revoke all on function public.business_remove_member(uuid, uuid) from public, anon;
revoke all on function public.business_members(uuid) from public, anon;
revoke all on function public.business_accept_terms(uuid, text) from public, anon;
revoke all on function public.my_commercial_access() from public, anon;
revoke all on function public.admin_grant_platform_role(text, text) from public, anon;
revoke all on function public.admin_revoke_platform_role(uuid, text) from public, anon;
revoke all on function public.admin_list_platform_roles() from public, anon;
revoke all on function public.admin_review_organization(uuid, text, text) from public, anon;
revoke all on function public.admin_list_organizations(text) from public, anon;
revoke all on function public.admin_set_flag(text, boolean, text) from public, anon;
revoke all on function public.admin_list_flags() from public, anon;
revoke all on function public.admin_audit_log(uuid, text, integer) from public, anon;
revoke all on function public.business_audit_log(uuid, integer) from public, anon;

grant execute on function public.business_create_organization(text, text, text, text, text, boolean) to authenticated;
grant execute on function public.business_update_organization(uuid, text, text, text, text, text) to authenticated;
grant execute on function public.business_invite_member(uuid, text, text) to authenticated;
grant execute on function public.business_revoke_invitation(uuid) to authenticated;
grant execute on function public.accept_organization_invitation(text) to authenticated;
grant execute on function public.business_update_member_role(uuid, uuid, text) to authenticated;
grant execute on function public.business_remove_member(uuid, uuid) to authenticated;
grant execute on function public.business_members(uuid) to authenticated;
grant execute on function public.business_accept_terms(uuid, text) to authenticated;
grant execute on function public.my_commercial_access() to authenticated;
grant execute on function public.admin_grant_platform_role(text, text) to authenticated;
grant execute on function public.admin_revoke_platform_role(uuid, text) to authenticated;
grant execute on function public.admin_list_platform_roles() to authenticated;
grant execute on function public.admin_review_organization(uuid, text, text) to authenticated;
grant execute on function public.admin_list_organizations(text) to authenticated;
grant execute on function public.admin_set_flag(text, boolean, text) to authenticated;
grant execute on function public.admin_list_flags() to authenticated;
grant execute on function public.admin_audit_log(uuid, text, integer) to authenticated;
grant execute on function public.business_audit_log(uuid, integer) to authenticated;

-- The bootstrap only runs from a privileged database session.
revoke all on function private.bootstrap_platform_admin(text) from public, anon, authenticated, service_role;
