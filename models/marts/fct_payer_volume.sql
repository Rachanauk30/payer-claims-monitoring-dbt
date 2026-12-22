{{ config(materialized='incremental', unique_key=['payer_id', 'period_start']) }}

select
    e.payer_id,
    date_trunc('{{ var("time_grain") }}', e.encounter_date) as period_start,
    count(*)                                                as claim_count,
    sum(e.total_claim_cost)                                 as total_cost
from {{ ref('stg_encounters') }} e
inner join {{ ref('stg_payers') }} p
    on e.payer_id = p.payer_id
{% if is_incremental() %}
where date_trunc('{{ var("time_grain") }}', e.encounter_date) >=
      (select dateadd('{{ var("time_grain") }}', -2, max(period_start)) from {{ this }})
{% endif %}
group by 1, 2
