-- =====================================================================
-- inject_anomalies.sql
-- Purpose: plant two known problems in the raw claims data to test the
--          anomaly model (fct_payer_volume_anomalies) built in dbt.
-- Synthetic data only. Do NOT run against real data: it deletes and
-- duplicates rows.
-- Safe to rerun: always resets from the clean backup first.
-- =====================================================================

-- 1. Safety copy of the clean data (created once, never overwritten)
create table if not exists payer_project.raw.encounters_original
    clone payer_project.raw.encounters;

-- 2. Reset to clean data, so rerunning never stacks injections
create or replace table payer_project.raw.encounters
    clone payer_project.raw.encounters_original;

-- 3. Pick the two largest real payers, using the CLEAN backup so the
--    choice is the same every run (stg_payers excludes NO_INSURANCE)
set payer_a = (
    select e.payer
    from payer_project.raw.encounters_original e
    join payer_project.dev.stg_payers p on e.payer = p.payer_id
    group by 1 order by count(*) desc limit 1);

set payer_b = (
    select e.payer
    from payer_project.raw.encounters_original e
    join payer_project.dev.stg_payers p on e.payer = p.payer_id
    group by 1 order by count(*) desc limit 1 offset 1);

-- 4. Fixed start date: calm period, well before the 2021 surge
set d = '2019-03-01'::date;

-- 5. PROBLEM 1, connectivity outage: payer A sends nothing for
--    March and April 2019
delete from payer_project.raw.encounters
where payer = $payer_a
  and try_to_timestamp_ntz("START"::string)::date >= $d
  and try_to_timestamp_ntz("START"::string)::date <  dateadd('month', 2, $d);

-- 6. PROBLEM 2, duplicate submission: payer B's September 2019 claims
--    arrive 3 times (original + 2 copies, inserted in one statement)
insert into payer_project.raw.encounters
select e.*
from payer_project.raw.encounters_original e
cross join (select 1 as n union all select 2) copies
where e.payer = $payer_b
  and try_to_timestamp_ntz(e."START"::string)::date >= dateadd('month', 6, $d)
  and try_to_timestamp_ntz(e."START"::string)::date <  dateadd('month', 7, $d);

-- =====================================================================
-- CHECKS: confirm the problems were planted correctly
-- =====================================================================

-- Which payers were picked
select $payer_a as payer_a, $payer_b as payer_b;

-- Payer A should have 0 claims in March-April 2019
select count(*) as a_rows_in_outage            -- expect 0
from payer_project.raw.encounters
where payer = $payer_a
  and try_to_timestamp_ntz("START"::string)::date between '2019-03-01' and '2019-04-30';

-- Payer B's September 2019 should be exactly 3x the original
select
  (select count(*) from payer_project.raw.encounters
    where payer = $payer_b
      and try_to_timestamp_ntz("START"::string)::date between '2019-09-01' and '2019-09-30') as now_rows,
  (select count(*) from payer_project.raw.encounters_original
    where payer = $payer_b
      and try_to_timestamp_ntz("START"::string)::date between '2019-09-01' and '2019-09-30')