# 0003: incremental pela data de chegada, com lookback

- Status: aceito
- Data: 2026-12-14

## Contexto
A origem exporta com atraso: 95 % no mesmo dia, 4,8 % com 1 a 3 dias, 0,2 % com 5 a 10
dias. Um pedido criado em março pode ter o status "entregue" chegando em abril com
`atualizado_em` de março. O filtro clássico `where atualizado_em > max(atualizado_em)`
perde essas linhas para sempre.

## Decisão
- A marca d'água dos fatos é `dt_ultima_carga` (dia em que a novidade **chegou**), não o
  instante do evento. Uma versão atrasada tem evento velho, mas chegada nova: entra.
- Estratégia `delete+insert` por `unique_key` (`[pedido_id, item_seq]` e `pedido_id`):
  o pedido inteiro é recalculado quando qualquer parte dele muda.
- `var('lookback_dias')` = 3 de folga sobre a marca d'água, para partições reenviadas.
- `fct_pedidos` também é disparado por pagamento novo.
- Item que chega antes do cabeçalho do pedido vai para a quarentena
  (`pedido_sem_cabecalho`) e sai sozinho quando o cabeçalho chega, porque a chegada do
  pedido dispara o incremental.
- `var('incremental_por') = 'evento'` mantém o filtro ingênuo, só para medir a perda.

## Verificação
`scripts/verificar_incremental.sh` roda depois do backfill de 24 cargas mensais, guarda os
fatos, faz `--full-refresh` sobre o mesmo histórico e compara com `EXCEPT ALL`.
Resultado no README. O CI da `main` repete a prova a cada push.

## Consequências
- Depende de a origem nunca reescrever uma partição com mais de `lookback_dias` de idade.
  Se acontecer, o teste `reconciliacao_itens` falha e o remédio é `--full-refresh`.
