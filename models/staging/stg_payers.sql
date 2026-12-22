select
    id   as payer_id,
    name as payer_name
from {{ source('raw', 'payers') }}
where upper(name) <> 'NO_INSURANCE'
