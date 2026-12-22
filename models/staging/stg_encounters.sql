select
    id                                            as encounter_id,
    patient                                       as patient_id,
    payer                                         as payer_id,
    encounterclass                                as encounter_class,
    try_to_timestamp_ntz("START"::string)::date   as encounter_date,
    total_claim_cost,
    payer_coverage
from {{ source('raw', 'encounters') }}
