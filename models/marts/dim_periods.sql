with bounds as (
    select
        date_trunc('{{ var("time_grain") }}',
                   dateadd('year', -{{ var("history_years") }}, max(encounter_date))) as start_period,
        date_trunc('{{ var("time_grain") }}', max(encounter_date))                     as end_period
    from {{ ref('stg_encounters') }}
),
numbers as (
    select row_number() over (order by seq4()) - 1 as n
    from table(generator(rowcount => 1000))
)
select dateadd('{{ var("time_grain") }}', n, start_period) as period_start
from bounds
cross join numbers
where dateadd('{{ var("time_grain") }}', n, start_period) <= end_period
