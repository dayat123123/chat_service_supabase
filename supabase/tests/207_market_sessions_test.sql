begin;
select plan(27);

select tests.create_agent('Sinta Bursa', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Rina Bursa', '{cs_agent}') as rina \gset

delete from cs.holidays where day between '2026-12-03' and '2026-12-07';

select is(cs.setting('market.sessions') -> '5', '[["08:45", "11:30"], ["14:00", "16:00"]]'::jsonb,
  'Jumat bawaan: sesi I 08.45–11.30, sesi II 14.00–16.00');
select is(cs.setting('market.sessions') -> '6', '[]'::jsonb, 'Sabtu bawaan tanpa sesi');
select is((select count(*)::int from cs.market_sessions('2026-12-04')), 2, 'Jumat punya dua sesi');

select ok(cs.is_trading_session('2026-12-04 10:00+07'), 'Jumat 10.00 di dalam sesi I');
select ok(not cs.is_trading_session('2026-12-04 12:00+07'), 'Jumat 12.00 istirahat siang');
select ok(cs.is_trading_session('2026-12-04 14:30+07'), 'Jumat 14.30 di dalam sesi II');
select ok(not cs.is_trading_session('2026-12-03 12:30+07') and cs.is_trading_session('2026-12-03 13:30+07'),
  'Kamis istirahat 12.00–13.30');
select ok(cs.is_trading_session('2026-12-04 15:55+07') and not cs.is_trading_session('2026-12-04 16:00+07'),
  'Sesi II bawaan berakhir pukul 16.00');
select ok(not cs.is_trading_session('2026-12-05 10:00+07'), 'Sabtu tidak ada sesi');
select ok(cs.is_market_hours('2026-12-04 12:00+07'), 'Jam bursa untuk prioritas tiket tetap 09.00–16.00');

insert into cs.holidays (day, name, kind) values ('2026-12-03', 'Libur uji', 'exchange');
select ok(not cs.is_trading_session('2026-12-03 10:00+07'), 'Hari libur tidak ada sesi');

select is(cs.market_status('2026-12-04 10:00+07') ->> 'state', 'open', 'Status buka di dalam sesi');
select is((cs.market_status('2026-12-04 10:00+07') ->> 'closes_at')::timestamptz, '2026-12-04 11:30+07'::timestamptz,
  'Status buka menyebut jam sesi berakhir');
select is(cs.market_status('2026-12-04 12:00+07') ->> 'state', 'break', 'Status istirahat di antara sesi');
select is((cs.market_status('2026-12-04 12:00+07') ->> 'next_open_at')::timestamptz, '2026-12-04 14:00+07'::timestamptz,
  'Saat istirahat, sesi berikutnya pukul 14.00');
select is(cs.market_status('2026-12-04 17:00+07') ->> 'state', 'closed', 'Status tutup setelah sesi terakhir');
select is((cs.market_status('2026-12-04 17:00+07') ->> 'next_open_at')::timestamptz, '2026-12-07 09:00+07'::timestamptz,
  'Setelah Jumat tutup, bursa buka lagi Senin 09.00');
select is(cs.market_status('2026-12-04 08:00+07') ->> 'state', 'closed', 'Sebelum sesi I dianggap tutup, bukan istirahat');

select ok(not cs.market_feed_overdue('2026-12-04 11:30+07', 3, '2026-12-04 13:00+07'),
  'Tidak ada peringatan saat istirahat siang');
select ok(not cs.market_feed_overdue('2026-12-04 11:30+07', 3, '2026-12-04 14:02+07'),
  'Ada jeda beberapa menit setelah sesi II dibuka');
select ok(cs.market_feed_overdue('2026-12-04 11:30+07', 3, '2026-12-04 14:04+07'),
  'Peringatan muncul bila kiriman belum masuk lewat jeda');
select ok(not cs.market_feed_overdue('2026-12-04 14:03+07', 3, '2026-12-04 14:04+07'), 'Kiriman baru menghapus peringatan');
select ok(cs.market_feed_overdue(null, 3, '2026-12-04 10:00+07'), 'Belum pernah ada kiriman di tengah sesi memicu peringatan');

select tests.authenticate_agent(:'sinta');
select lives_ok($$select cs_api.admin_set_setting('market.sessions',
  '{"1": [["09:00", "12:00"], ["13:30", "15:50"]], "2": [["09:00", "12:00"], ["13:30", "15:50"]],
    "3": [["09:00", "12:00"], ["13:30", "15:50"]], "4": [["09:00", "12:00"], ["13:30", "15:50"]],
    "5": [["09:00", "11:30"]], "6": [], "7": []}')$$, 'Super Admin bisa mengubah sesi perdagangan');
select throws_ok($$select cs_api.admin_set_setting('market.sessions',
  '{"1": [["09:00", "12:00"], ["11:00", "15:50"]], "2": [], "3": [], "4": [], "5": [], "6": [], "7": []}')$$,
  'PT400', null, 'Sesi bertumpuk ditolak');
select throws_ok($$select cs_api.admin_set_setting('market.sessions',
  '{"1": [["9:00", "12:00"]], "2": [], "3": [], "4": [], "5": [], "6": []}')$$,
  'PT400', null, 'Hari yang hilang atau jam tanpa format HH:MM ditolak');
reset role;

select tests.authenticate_agent(:'rina', 'aal1');
select throws_ok($$select cs_api.admin_set_setting('market.sessions', '{}')$$, null, null,
  'Agen biasa tidak bisa mengubah sesi perdagangan');
reset role;

select * from finish();
rollback;
