with maxd as (
    select max(encounter_date) as max_date
    from {{ ref('stg_encounters') }}
),
bounds as (
    select
        case
            when max_date = last_day(max_date, '{{ var("time_grain") }}')
                then date_trunc('{{ var("time_grain") }}', max_date)
            else dateadd('{{ var("time_grain") }}', -1,
                         date_trunc('{{ var("time_grain") }}', max_date))
        end as end_period
    from maxd
),
starts as (
    select
        end_period,
        date_trunc('{{ var("time_grain") }}',
                   dateadd('year', -{{ var("history_years") }}, end_period)) as start_period
    from bounds
),
numbers as (
    select row_number() over (order by seq4()) - 1 as n
    from table(generator(rowcount => 1000))
)
select dateadd('{{ var("time_grain") }}', n, start_period) as period_start
from starts
cross join numbers
where dateadd('{{ var("time_grain") }}', n, start_period) <= end_period
