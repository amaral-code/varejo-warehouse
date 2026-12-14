#!/usr/bin/env bash
# Prova que o incremental não perde nem duplica nada: depois de um backfill (cargas
# sucessivas com dados atrasados), guarda os fatos, reconstrói com --full-refresh sobre
# o MESMO histórico de snapshots e compara linha a linha. Saída 1 se houver diferença.
#   ./scripts/verificar_incremental.sh            # usa o warehouse atual
set -euo pipefail
cd "$(dirname "$0")/.."
export DBT_PROFILES_DIR="${DBT_PROFILES_DIR:-$PWD}"
db="${DBT_DUCKDB_PATH:-warehouse.duckdb}"
carga_ate=${1:-2025-12-31}
fatos=(fct_itens_pedido fct_pedidos)

for f in "${fatos[@]}"; do
    python3 -c "import duckdb,sys; duckdb.connect('$db').execute('create or replace table main.inc_$f as select * from marts.$f')"
done
dbt run -q --full-refresh --select "${fatos[@]}" --vars "{carga_ate: '$carga_ate'}"

python3 - "$db" "${fatos[@]}" <<'PY'
import sys, duckdb
db, *fatos = sys.argv[1:]
c = duckdb.connect(db)
falhou = False
for f in fatos:
    so_inc = c.sql(f"select count(*) from (from main.inc_{f} except all from marts.{f})").fetchall()[0][0]
    so_full = c.sql(f"select count(*) from (from marts.{f} except all from main.inc_{f})").fetchall()[0][0]
    total = c.sql(f"select count(*) from marts.{f}").fetchall()[0][0]
    print(f"{f}: {total:,} linhas | só no incremental: {so_inc} | só no full-refresh: {so_full}")
    falhou |= bool(so_inc or so_full)
    c.execute(f"drop table main.inc_{f}")
sys.exit(1 if falhou else 0)
PY
