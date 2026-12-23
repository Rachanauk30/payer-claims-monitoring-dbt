with grid as (
    select p.payer_id, p.payer_name, d.period_start
    from {{ ref('stg_payers') }} p
    cross join {{ ref('dim_periods') }} d
),
joined as (
    select
        g.payer_id,
        g.payer_name,
        g.period_start,
        coalesce(f.claim_count, 0) as claim_count,
        coalesce(f.total_cost, 0)  as total_cost
    from grid g
    left join {{ ref('fct_payer_volume') }} f
        on g.payer_id = f.payer_id
       and g.period_start = f.period_start
),
scored as (
    select *,
        avg(claim_count)    over (partition by payer_id order by period_start
                                  rows between 8 preceding and 1 preceding) as trailing_avg,
        stddev(claim_count) over (partition by payer_id order by period_start
                                  rows between 8 preceding and 1 preceding) as trailing_std,
        count(*)            over (partition by payer_id order by period_start
                                  rows between 8 preceding and 1 preceding) as periods_of_history
    from joined
),
final as (
    select *,
        (claim_count - trailing_avg) / nullif(trailing_std, 0) as z_score
    from scored
),
flagged as (
    select *,
        case when periods_of_history = 8
              and trailing_avg >= {{ var('min_avg_claims') }}
              and abs(z_score) > {{ var('z_threshold', 3) }}
             then true else false end as is_stat_flag,
        case when z_score < 0 then 'drop' else 'spike' end as anomaly_type
    from final
),
scoped as (
    select *,
        sum(case when is_stat_flag then 1 else 0 end)
            over (partition by period_start, anomaly_type) as payers_flagged_in_period
    from flagged
)
select *,
    case when is_stat_flag
          and ( (anomaly_type = 'spike' and claim_count > trailing_avg * {{ var('spike_ratio', 2.0) }})
             or (anomaly_type = 'drop'  and claim_count < trailing_avg * {{ var('drop_ratio', 0.5) }}) )
         then true else false end as is_anomaly,
    case
        when not is_stat_flag then null
        when payers_flagged_in_period >= {{ var('market_wide_min_payers', 3) }} then 'market_wide'
        else 'payer_specific'
    end as anomaly_scope
from scoped
