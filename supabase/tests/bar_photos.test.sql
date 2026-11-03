-- Bar photos: the monthly Google call cap, and that clients can't touch the counter.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

select ok(public.claim_google_call('photo', 2), 'First call under the cap is allowed');
select ok(public.claim_google_call('photo', 2), 'Second call reaches the cap and is allowed');
select ok(not public.claim_google_call('photo', 2), 'A third call is refused');
select is(
  (select calls from public.google_places_usage where kind = 'photo'), 2,
  'Refused calls are not counted'
);

set local role authenticated;
select throws_ok(
  $$select public.claim_google_call('photo', 1000)$$,
  '42501', null, 'Clients cannot claim calls'
);

select * from finish();
rollback;
