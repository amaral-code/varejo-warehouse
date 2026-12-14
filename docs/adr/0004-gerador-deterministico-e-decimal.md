# 0004: gerador determinístico por hash e dinheiro em DECIMAL

- Status: aceito
- Data: 2026-12-14

## Contexto
Os testes, os números do README e a prova do incremental precisam dar o mesmo resultado em
qualquer máquina e com qualquer número de threads.

## Decisão
- Todo sorteio do gerador é `hash(chave, campo, seed) % 1000003 / 1000003`: depende só da
  chave e da semente, nunca da ordem de execução. `random()` foi descartado.
- Valores monetários são `DECIMAL(12,2)` (e `DECIMAL(14,2)` nas somas). Soma de `DOUBLE` em
  paralelo depende da ordem e mudava o último centavo entre execuções.
- Verificado: as 5 tabelas da landing dão o mesmo md5 com `threads=1` e com o padrão.

## Consequências
- Mudar a semente ou a fórmula muda todos os números do README: eles são regenerados.
- A sujeira (duplicatas, datas legadas, `R$ 1.234,56`, UF minúscula, órfãos) é injetada
  pelo mesmo mecanismo, então os testes de qualidade sabem exatamente o que esperar.
