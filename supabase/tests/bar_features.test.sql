-- Bar features (feedback round 1): terrace and football, set or corrected by any signed-in user.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A');
insert into public.bars (id, name, lat, lng) values
  ('b1000000-0000-0000-0000-000000000001', 'The Tara', 52.37, 4.89);

select is(
  (select row(has_terrace, shows_football) from public.bars where id = 'b1000000-0000-0000-0000-000000000001')::text,
  row(null::boolean, null::boolean)::text,
  'A new bar has no feature data yet'
);

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select is(
  (public.set_bar_feature('b1000000-0000-0000-0000-000000000001', 'football', true)).shows_football, true,
  'A user marks that the bar shows football'
);
select is(
  (public.set_bar_feature('b1000000-0000-0000-0000-000000000001', 'terrace', false)).has_terrace, false,
  'and that it has no terrace'
);
select results_eq(
  $$select shows_football, features_updated_by from public.bars where id = 'b1000000-0000-0000-0000-000000000001'$$,
  $$values (true, 'a0000000-0000-0000-0000-00000000000a'::uuid)$$,
  'Setting one feature leaves the other, and records who changed it'
);
select is(
  (public.set_bar_feature('b1000000-0000-0000-0000-000000000001', 'football', null)).shows_football, null,
  'Null sets it back to unknown'
);
select throws_ok(
  $$select public.set_bar_feature('b1000000-0000-0000-0000-000000000001', 'darts', true)$$,
  'P0001', 'invalid_feature', 'Only terrace and football'
);
select throws_ok(
  $$select public.set_bar_feature(gen_random_uuid(), 'terrace', true)$$,
  'P0001', 'bar_not_found', 'An unknown bar is an error'
);

select * from finish();
rollback;
