"""Gerador determinístico da landing zone do varejo: dados com a sujeira de um ERP real.

    python gerador/gerar.py --pedidos 5000000 --saida data/landing
    python gerador/gerar.py --pedidos 50000 --saida data/landing   # CI

Simula o export diário (CDC) de um e-commerce: cada partição `dt=AAAA-MM-DD` traz as
linhas CRIADAS ou ALTERADAS naquele dia, como um sistema de origem exportaria.

Aleatoriedade: hash(id, campo, seed). Mesmo resultado em qualquer máquina e com
qualquer número de threads (random() com paralelismo não é reprodutível).

Sujeira intencional (cada item vira um teste ou uma regra no staging):
  - versões: o pedido reaparece a cada mudança de status (criado -> pago -> enviado -> entregue)
  - atraso: 5% das alterações chegam 1-3 dias depois; 0,2% chegam 5-10 dias depois
  - duplicatas exatas (export reenviado): ~0,5% das linhas de pedido
  - texto: canal em caixa variada, cupom '' vs NULL, e-mail com espaço e maiúscula, UF minúscula
  - formatos: 2% das datas em 'DD/MM/AAAA HH:MI' (canal legado); preço como 'R$ 1.234,56'
  - integridade: itens com quantidade <= 0 e produto inexistente; pagamentos divergentes
"""
from __future__ import annotations

import argparse
import shutil
import time
from pathlib import Path

import duckdb


def gerar(pedidos: int, saida: Path, inicio: str, dias: int, seed: int, threads: int | None) -> dict[str, int]:
    clientes = max(1000, pedidos // 25)
    produtos = 2000
    con = duckdb.connect()
    if threads:
        con.execute(f"SET threads = {threads}")
    con.execute("SET preserve_insertion_order = false")
    # r(k, campo) ∈ [0, 1): pseudoaleatório determinístico por chave e campo
    con.execute(f"CREATE MACRO r(k, campo) AS (hash(k, campo, {seed}) % 1000003) / 1000003.0")
    con.execute(f"CREATE MACRO ts0() AS TIMESTAMP '{inicio} 00:00:00'")
    con.execute(f"CREATE MACRO fim() AS TIMESTAMP '{inicio} 00:00:00' + INTERVAL {dias} DAY")
    # atraso do export: 95% no dia, 4,8% em 1-3 dias, 0,2% em 5-10 dias (fora do lookback)
    con.execute("""CREATE MACRO atraso(k, campo) AS CASE
        WHEN r(k, campo) < 0.950 THEN 0
        WHEN r(k, campo) < 0.998 THEN 1 + floor(r(k, campo || 'd') * 3)::int
        ELSE 5 + floor(r(k, campo || 'd') * 6)::int END""")

    # ---------------------------------------------------------------- produtos (com histórico de preço)
    con.execute(f"""
    CREATE TABLE prod_versoes AS
    WITH base AS (
        SELECT p AS produto_id,
               (ARRAY['Eletrônicos','Casa','Moda','Esporte','Beleza','Livros','Brinquedos','Mercado'])
                   [1 + floor(r(p, 'cat') * 8)::int] AS categoria,
               round(5 + pow(r(p, 'preco'), 2) * 3000, 2)::DECIMAL(12, 2) AS preco_base,
               ts0() - INTERVAL 400 DAY + to_days(floor(r(p, 'cad') * 300)::int) AS cadastro
        FROM range(1, {produtos} + 1) t(p)
    ), versoes AS (
        SELECT produto_id, categoria, 0 AS v, preco_base AS preco, cadastro AS atualizado_em FROM base
        UNION ALL   -- 30% mudam de preço uma vez, 10% duas
        SELECT produto_id, categoria, 1, round(preco_base * (0.85 + r(produto_id, 'p1') * 0.35), 2)::DECIMAL(12, 2),
               ts0() + to_days(floor(r(produto_id, 'd1') * {dias} * 0.6)::int) + INTERVAL 9 HOUR
        FROM base WHERE r(produto_id, 'm1') < 0.30
        UNION ALL
        SELECT produto_id, categoria, 2, round(preco_base * (0.80 + r(produto_id, 'p2') * 0.50), 2)::DECIMAL(12, 2),
               ts0() + to_days(floor({dias} * 0.6 + r(produto_id, 'd2') * {dias} * 0.39)::int) + INTERVAL 9 HOUR
        FROM base WHERE r(produto_id, 'm1') < 0.10
    )
    SELECT *, lead(atualizado_em, 1, TIMESTAMP '9999-12-31') OVER (PARTITION BY produto_id ORDER BY v) AS ate
    FROM versoes
    """)

    # ---------------------------------------------------------------- pedidos e seu ciclo de vida
    # Dia do pedido: crescimento ao longo do período (sqrt) + 2% concentrados na Black Friday.
    con.execute(f"""
    CREATE TABLE ped AS
    SELECT pedido_id,
           1 + floor(pow(r(pedido_id, 'cli'), 1.6) * {clientes})::int AS cliente_id,
           CASE WHEN r(pedido_id, 'bf') < 0.02
                THEN make_timestamp(year(ts0()) + floor(r(pedido_id, 'bfy') * ({dias} / 365.0))::int, 11, 28, 0, 0, 0)
                     + to_minutes(floor(r(pedido_id, 'min') * 1440)::int)
                ELSE ts0() + to_minutes(floor(sqrt(r(pedido_id, 'dia')) * {dias} * 1440)::int)
           END AS criado_em,
           (ARRAY['app','site','marketplace','loja'])[1 + floor(pow(r(pedido_id, 'canal'), 1.3) * 4)::int] AS canal,
           CASE WHEN r(pedido_id, 'cup') < 0.12 THEN (ARRAY['BEMVINDO10','FRETEGRATIS','BLACK20'])[1 + floor(r(pedido_id, 'cupk') * 3)::int] END AS cupom,
           r(pedido_id, 'destino') AS destino
    FROM range(1, {pedidos} + 1) t(pedido_id)
    """)
    con.execute("DELETE FROM ped WHERE criado_em >= fim()")

    # Versões de status: criado -> (pago | cancelado) -> enviado -> (entregue | cancelado/estorno)
    con.execute("""
    CREATE TABLE ped_versoes AS
    WITH t AS (
        SELECT *,
               criado_em + to_minutes(6 + floor(r(pedido_id, 't2') * 1800)::int) AS t_pago,
               criado_em + to_minutes(60 + floor(r(pedido_id, 't2c') * 2800)::int) AS t_cancel,
               criado_em + to_hours(24 + floor(r(pedido_id, 't3') * 72)::int) AS t_envio,
               criado_em + to_hours(96 + floor(r(pedido_id, 't4') * 240)::int) AS t_entrega
        FROM ped
    )
    SELECT pedido_id, cliente_id, criado_em, canal, cupom, 'criado' AS status, criado_em AS atualizado_em FROM t
    UNION ALL SELECT pedido_id, cliente_id, criado_em, canal, cupom, 'cancelado', t_cancel FROM t WHERE destino < 0.08
    UNION ALL SELECT pedido_id, cliente_id, criado_em, canal, cupom, 'pago', t_pago FROM t WHERE destino >= 0.08
    UNION ALL SELECT pedido_id, cliente_id, criado_em, canal, cupom, 'enviado', t_envio FROM t WHERE destino >= 0.11
    UNION ALL SELECT pedido_id, cliente_id, criado_em, canal, cupom, 'cancelado', t_envio + INTERVAL 30 HOUR
              FROM t WHERE destino >= 0.08 AND destino < 0.11          -- estorno depois de pago
    UNION ALL SELECT pedido_id, cliente_id, criado_em, canal, cupom, 'entregue', t_entrega FROM t WHERE destino >= 0.11
    """)
    con.execute("DELETE FROM ped_versoes WHERE atualizado_em >= fim()")

    # ---------------------------------------------------------------- landing: pedidos
    con.execute(f"""
    CREATE TABLE l_pedidos AS
    WITH v AS (
        SELECT *, hash(pedido_id, status) AS k FROM ped_versoes
    ), linhas AS (
        SELECT pedido_id::VARCHAR AS pedido_id,
               cliente_id::VARCHAR AS cliente_id,
               CASE WHEN r(pedido_id, 'fmt') < 0.02 THEN strftime(criado_em, '%d/%m/%Y %H:%M')
                    ELSE strftime(criado_em, '%Y-%m-%d %H:%M:%S') || '-03' END AS criado_em,
               CASE floor(r(k, 'cx') * 4)::int WHEN 0 THEN upper(canal) WHEN 1 THEN canal || ' '
                    WHEN 2 THEN upper(canal[1]) || canal[2:] ELSE canal END AS canal,
               CASE WHEN cupom IS NULL AND r(k, 'vazio') < 0.5 THEN '' ELSE cupom END AS cupom,
               status,
               strftime(atualizado_em, '%Y-%m-%d %H:%M:%S') || '-03' AS atualizado_em,
               (atualizado_em::DATE + atraso(k, 'lag'))::VARCHAR AS dt,
               k
        FROM v
    )
    SELECT * EXCLUDE (k) FROM linhas
    UNION ALL   -- export reenviado: duplicata exata na mesma partição
    SELECT * EXCLUDE (k) FROM linhas WHERE r(k, 'dup') < 0.005
    """)

    # ---------------------------------------------------------------- landing: itens (exportados com o pedido)
    con.execute(f"""
    CREATE TABLE itens AS
    WITH base AS (
        SELECT p.pedido_id, p.criado_em, s.item_seq,
               1 + floor(pow(r(p.pedido_id * 10 + s.item_seq, 'prod'), 2.2) * {produtos})::int AS produto_id,
               1 + floor(r(p.pedido_id * 10 + s.item_seq, 'qtd') * 3)::int AS quantidade,
               p.pedido_id * 10 + s.item_seq AS k
        FROM ped p, range(1, 6) s(item_seq)
        WHERE s.item_seq <= 1 + floor(r(p.pedido_id, 'nitens') * 4)
    )
    SELECT b.pedido_id, b.item_seq, b.produto_id, b.quantidade, b.criado_em, b.k, pv.preco
    FROM base b
    JOIN prod_versoes pv ON pv.produto_id = b.produto_id
                        AND b.criado_em >= pv.atualizado_em AND b.criado_em < pv.ate
    """)
    con.execute(f"""
    CREATE TABLE l_itens AS
    SELECT pedido_id::VARCHAR AS pedido_id,
           item_seq::VARCHAR AS item_seq,
           CASE WHEN r(k, 'orfao') < 0.0005 THEN '999999' ELSE produto_id::VARCHAR END AS produto_id,
           CASE WHEN r(k, 'qneg') < 0.001 THEN (-quantidade)::VARCHAR
                WHEN r(k, 'qneg') < 0.0015 THEN '0' ELSE quantidade::VARCHAR END AS quantidade,
           CASE WHEN r(k, 'virg') < 0.20 THEN replace(printf('%.2f', preco), '.', ',')
                ELSE printf('%.2f', preco) END AS preco_unitario,
           CASE WHEN r(k, 'desc') < 0.15 THEN printf('%.2f', round(preco * quantidade * 0.1, 2)) ELSE '0' END AS desconto,
           (criado_em::DATE + atraso(k, 'lagi'))::VARCHAR AS dt
    FROM itens
    """)

    # ---------------------------------------------------------------- landing: pagamentos
    con.execute(f"""
    CREATE TABLE l_pagamentos AS
    WITH tot AS (
        SELECT pedido_id, sum(quantidade * preco) - sum(CASE WHEN r(k, 'desc') < 0.15 THEN round(preco * quantidade * 0.1, 2)::DECIMAL(12, 2) ELSE 0 END)::DECIMAL(14, 2) AS total  -- DECIMAL: soma de double depende da ordem
        FROM itens GROUP BY 1
    ), pagos AS (
        SELECT v.pedido_id, v.atualizado_em AS pago_em, t.total
        FROM ped_versoes v JOIN tot t USING (pedido_id) WHERE v.status = 'pago'
    ), parcelas AS (   -- 10% dos pedidos pagos em 2 meios de pagamento
        SELECT p.*, s.n, CASE WHEN r(pedido_id, 'split') < 0.10 THEN 2 ELSE 1 END AS partes
        FROM pagos p, range(1, 3) s(n)
        WHERE s.n <= CASE WHEN r(pedido_id, 'split') < 0.10 THEN 2 ELSE 1 END
    )
    SELECT (pedido_id * 10 + n)::VARCHAR AS pagamento_id,
           pedido_id::VARCHAR AS pedido_id,
           (ARRAY['pix','cartao','boleto','carteira'])[1 + floor(pow(r(pedido_id * 10 + n, 'met'), 1.4) * 4)::int] AS metodo,
           CASE WHEN r(pedido_id, 'div') < 0.01 THEN 'R$ ' || replace(printf('%.2f', round(total / partes, 2) - 5), '.', ',')
                WHEN r(pedido_id * 10 + n, 'rs') < 0.30 THEN 'R$ ' || replace(printf('%.2f', round(total / partes, 2)), '.', ',')
                ELSE printf('%.2f', round(total / partes, 2)) END AS valor,
           strftime(pago_em, '%Y-%m-%d %H:%M:%S') || '-03' AS pago_em,
           (pago_em::DATE + atraso(pedido_id * 10 + n, 'lagp'))::VARCHAR AS dt
    FROM parcelas
    """)

    # ---------------------------------------------------------------- landing: clientes (SCD: mudança de cidade, e-mail)
    con.execute(f"""
    CREATE TABLE l_clientes AS
    WITH primeiro AS (
        SELECT cliente_id, min(criado_em) AS primeira FROM ped GROUP BY 1
    ), base AS (
        SELECT c AS cliente_id,
               coalesce(pr.primeira, fim() - INTERVAL 1 DAY) - to_days(floor(r(c, 'cad') * 200)::int) AS cadastro,
               floor(r(c, 'cid') * 12)::int AS cid
        FROM range(1, {clientes} + 1) t(c) LEFT JOIN primeiro pr ON pr.cliente_id = c
    ), cidades(i, cidade, uf) AS (
        VALUES (0,'São Paulo','SP'),(1,'Rio de Janeiro','RJ'),(2,'Belo Horizonte','MG'),(3,'Curitiba','PR'),
               (4,'Porto Alegre','RS'),(5,'Salvador','BA'),(6,'Recife','PE'),(7,'Fortaleza','CE'),
               (8,'Brasília','DF'),(9,'Campinas','SP'),(10,'Goiânia','GO'),(11,'Florianópolis','SC')
    ), versoes AS (
        SELECT cliente_id, cadastro, cid, 0 AS v, cadastro AS atualizado_em, 'cliente' || cliente_id || '@email.com' AS email FROM base
        UNION ALL   -- 15% mudam de cidade
        SELECT cliente_id, cadastro, (cid + 1 + floor(r(cliente_id, 'nova') * 10)::int) % 12, 1,
               cadastro + to_days(30 + floor(r(cliente_id, 'mud') * {dias})::int), 'cliente' || cliente_id || '@email.com'
        FROM base WHERE r(cliente_id, 'muda') < 0.15
        UNION ALL   -- 3% trocam de e-mail depois
        SELECT cliente_id, cadastro, (cid + 1 + floor(r(cliente_id, 'nova') * 10)::int) % 12, 2,
               cadastro + to_days(60 + floor(r(cliente_id, 'mud') * {dias})::int + floor(r(cliente_id, 'mud2') * 90)::int),
               'novo.cliente' || cliente_id || '@email.com'
        FROM base WHERE r(cliente_id, 'muda') < 0.03
    )
    SELECT v.cliente_id::VARCHAR AS cliente_id,
           '  Cliente ' || v.cliente_id || ' ' AS nome,
           CASE WHEN r(v.cliente_id * 10 + v.v, 'mail') < 0.10 THEN ' ' || upper(v.email) ELSE v.email END AS email,
           c.cidade,
           CASE WHEN r(v.cliente_id * 10 + v.v, 'uf') < 0.05 THEN lower(c.uf) ELSE c.uf END AS uf,
           strftime(v.cadastro, '%Y-%m-%d') AS data_cadastro,
           strftime(v.atualizado_em, '%Y-%m-%d %H:%M:%S') || '-03' AS atualizado_em,
           (v.atualizado_em::DATE + atraso(v.cliente_id * 10 + v.v, 'lagc'))::VARCHAR AS dt
    FROM versoes v JOIN cidades c ON c.i = v.cid
    WHERE v.atualizado_em < fim()
    """)

    con.execute("""
    CREATE TABLE l_produtos AS
    SELECT produto_id::VARCHAR AS produto_id,
           'SKU-' || lpad(produto_id::VARCHAR, 6, '0') AS sku,
           'Produto ' || produto_id AS nome,
           CASE WHEN r(produto_id * 10 + v, 'catcx') < 0.2 THEN upper(categoria) ELSE categoria END AS categoria,
           CASE WHEN r(produto_id * 10 + v, 'rs') < 0.3 THEN 'R$ ' || replace(printf('%.2f', preco), '.', ',')
                ELSE printf('%.2f', preco) END AS preco,
           strftime(atualizado_em, '%Y-%m-%d %H:%M:%S') || '-03' AS atualizado_em,
           greatest(atualizado_em::DATE, ts0()::DATE)::VARCHAR AS dt
    FROM prod_versoes
    WHERE atualizado_em < fim()
    """)

    if saida.exists():
        shutil.rmtree(saida)
    contagens = {}
    for tabela in ("clientes", "produtos", "pedidos", "itens", "pagamentos"):
        destino = saida / tabela
        destino.mkdir(parents=True)
        con.execute(f"""COPY (SELECT * FROM l_{tabela} WHERE dt < fim()::DATE::VARCHAR ORDER BY dt)
                        TO '{destino}' (FORMAT parquet, PARTITION_BY (dt), COMPRESSION zstd)""")
        contagens[tabela] = con.execute(f"SELECT count(*) FROM l_{tabela} WHERE dt < fim()::DATE::VARCHAR").fetchone()[0]
    return contagens


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--pedidos", type=int, default=5_000_000)
    ap.add_argument("--saida", type=Path, default=Path("data/landing"))
    ap.add_argument("--inicio", default="2024-01-01")
    ap.add_argument("--dias", type=int, default=731)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--threads", type=int)
    a = ap.parse_args()
    t0 = time.perf_counter()
    n = gerar(a.pedidos, a.saida, a.inicio, a.dias, a.seed, a.threads)
    print(" ".join(f"{k}={v:,}".replace(",", ".") for k, v in n.items()), f"em {time.perf_counter() - t0:.1f}s -> {a.saida}")


if __name__ == "__main__":
    main()
