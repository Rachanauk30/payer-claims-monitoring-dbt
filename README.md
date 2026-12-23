# Payer Claims Volume Monitoring (dbt + Snowflake)

A monitoring pipeline that flags unusual drops and spikes in claim volume by payer, built with dbt Core on Snowflake. It uses synthetic data only (Synthea). No real patient, payer or employer data is involved.

## The problem

Healthcare clearinghouses receive claims from many payers. When a payer's connection breaks, its claim volume quietly falls to zero; when a system resends a batch, volume jumps. Both are easy to miss in a monthly report. This project detects them automatically and separates payer-specific problems from market-wide events.

## How it works

![Lineage graph](docs/images/lineage.png)

| Layer | Model | What it does |
| --- | --- | --- |
| Staging | `stg_payers`, `stg_encounters` | Rename and clean the raw Synthea tables; drop the "no insurance" payer |
| Marts | `dim_periods` | Calendar of complete months, built from the latest data |
| Marts | `fct_payer_volume` | Claims and cost per payer per month (incremental, with a 2-period lookback) |
| Marts | `fct_payer_volume_anomalies` | Compares each month with the payer's trailing 8 months and flags unusual ones |

Key design choices:

- **Incremental fact table** keyed on payer and month, so each run only reprocesses recent periods.
- **Trailing 8-month z-score**, requiring a minimum average volume so tiny payers don't create noise.
- **Size rule:** a spike must be more than double the trailing average, and a drop must fall below half. The z-score alone could not tell a real outage from normal wobble.
- **Scope label:** if three or more payers flag in the same direction in the same month, the flags are marked `market_wide`; otherwise `payer_specific`.
- **12 data tests** (unique, not null, relationships, unique combinations via `dbt_utils`).

## Testing the detector

Real data doesn't come labelled, so I planted two known problems in a copy of the synthetic data (`scripts/inject_anomalies.sql`):

1. **Connectivity outage:** the largest payer (Medicare) sends no claims for March and April 2019.
2. **Duplicate submission:** the second largest payer (Blue Cross Blue Shield) has its September 2019 claims tripled.

| | Scope label only | Plus size rule |
| --- | --- | --- |
| Planted problems caught | 2 of 2 | 2 of 2 |
| Other payer-specific alerts | 8 | 1 |
| Payer-specific alerts in total | 10 | 3 |
| Market-wide flags | 10 | 5 |

![Flagged payer-months](docs/images/alerts-chart.png)

## What I found

- A z-score alone could not separate the real outage (z = -3.9) from a harmless wobble (z = +3.9), so I added the size rule and the scope label.
- The detector also found something I did not plant: a surge across all payers in early 2021. Outpatient visits rose from about 50 a month to 338 by April 2021, and vaccine administration made up about 83% of outpatient visits in March and April. Medicare led it, with 63 vaccine visits in February against 9 or fewer for any other payer. This is consistent with a COVID-19 vaccination rollout that reached older adults first; the visit description in the data is generic, so I have not verified it is that vaccine specifically.
- The one remaining extra payer-specific alert (Medicare, February 2021) comes from that same wave.

## Limitations

- The second outage month (April 2019) is not flagged: the zeros in March distort the trailing average.
- The baseline absorbs lasting shifts, so the surge that continued into May 2021 produced no flags.
- The rule was tuned on the same data it is scored on, which flatters the result. In production I would tune on one period and verify on another.

## Run it yourself

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install dbt-snowflake
dbt deps
dbt build
```

You need a Snowflake account (the free trial works), a `payer_project` profile in `~/.dbt/profiles.yml`, and the Synthea `payers.csv` and `encounters.csv` loaded into `payer_project.raw`. To reproduce the test, run `scripts/inject_anomalies.sql` in Snowflake, then:

```bash
dbt run --full-refresh -s fct_payer_volume
dbt build -s fct_payer_volume_anomalies
```

The injection script deletes and duplicates rows. Use it on synthetic data only. (The staging unique test fails after duplicates are inserted, by design, so build only the downstream models.)

## Stack

dbt Core, Snowflake, dbt_utils, Synthea synthetic data, Git/GitHub.