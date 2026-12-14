-- Calendário fixo de 2023 a 2027. Nomes em português sem depender do locale do servidor.
with dias as (
    select unnest(generate_series(date '2023-01-01', date '2027-12-31', interval 1 day))::date as data  -- noqa: RF04
)

select
    data,
    (strftime(data, '%Y%m%d'))::integer                          as data_sk,
    year(data)                                                         as ano,
    quarter(data)                                                      as trimestre,
    month(data)                                                        as mes,
    (['jan','fev','mar','abr','mai','jun','jul','ago','set','out','nov','dez'])[month(data)] as mes_abrev,
    isodow(data)                                                       as dia_semana,
    (['seg','ter','qua','qui','sex','sáb','dom'])[isodow(data)]        as dia_semana_abrev,
    isodow(data) >= 6                                                  as fim_de_semana,
    date_trunc('week', data)::date                                     as semana_inicio,
    date_trunc('month', data)::date                                    as mes_inicio,
    -- Black Friday: 4ª sexta-feira de novembro
    month(data) = 11 and isodow(data) = 5 and day(data) between 22 and 28 as black_friday
from dias
