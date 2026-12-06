# Protocolo Comum — Auditoria Completa ARK Router v2.2.31 (swarm)

Todos os membros do swarm DEVEM ler este arquivo inteiro antes de começar.

## Contexto

- Repositório canônico: `/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router` (sempre aspas duplas no shell — o caminho tem espaços).
- Versão: `2.2.31` (`VERSION`, `Makefile` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8 ARK_ROUTER_VERSION`). Confirme e reporte divergências.
- Pasta de saída: `docs/audit/full-v2.2.31/` (este diretório). Cada autor escreve SOMENTE os seus próprios arquivos `AUDIT_*.md`. Nunca edite o arquivo de outro membro.
- Regras do projeto que valem para você: `AGENTS.md` da raiz (`/Users/user/Desktop/FEITOS COM IA/Ark-Router/AGENTS.md`), `GitHub/luci-app-ark-router/AGENTS.md`, `.agents/rules/00-aprendizados-ativos.md` e `.agents/rules/10-spec-driven-governance.md` (guardrails AL-ARK-001..027 — use-os como fatos conhecidos do projeto e confira se o código os respeita).
- Índice inicial: `docs/CODE_MAP.md`. Use-o para localizar, mas SEMPRE leia o código real antes de avaliar.

## Travas inegociáveis

1. **SOMENTE LEITURA do código.** É uma auditoria: proibido editar código, rodar build que altere arquivos versionados, tocar roteadores físicos, a VM ou fazer commits/push. Você só cria seus arquivos `AUDIT_*.md` (e rascunhos em `docs/audit/full-v2.2.31/scratch/<seu-nome>/` se precisar).
2. **Proibido omitir ou agrupar.** Proibido "etc.", "as demais funções seguem o mesmo padrão", "entre outras", pular helpers. No topo de cada arquivo auditado: `Funções encontradas: N | Funções auditadas: N/N`. Conte as funções com comando real e mostre o comando usado (ex.: shell `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' arquivo`; ucode `rg -n '^\s*(function\s+\w+|let\s+\w+\s*=\s*function|\w+\s*:\s*function)'`; JS idem incluindo métodos de objeto e arrow functions atribuídas). Scripts sem funções (hotplug, uci-defaults) recebem ficha por script inteiro + bloco lógico.
3. **Não leia bundles gerados como fonte:** `root/www/luci-static/resources/view/equipe-dashboard/overview.js` e `po/*/ark.po` estão fora da análise de lógica.
4. **Leitura cirúrgica de arquivos grandes:** para arquivos >= 300 linhas, leia por janelas (≤ 100–150 linhas por leitura) guiadas por `rg -n`. Mesmo assim, TODA função precisa ser lida.
5. **Pesquisa obrigatória em fontes primárias antes de opinar** (use `search_web` e, quando útil, `curl -sL` de páginas públicas raw como `https://git.kernel.org/.../plain/...`, `https://raw.githubusercontent.com/openwrt/...`, `https://git.openwrt.org/...`). Fontes aceitas: git.kernel.org / docs.kernel.org, git.openwrt.org / github.com/openwrt / openwrt.org/docs, ucode.mein.io / github.com/jow-/ucode, datatracker.ietf.org / rfc-editor.org, IEEE, man pages oficiais, repositórios upstream dos pacotes (sqm-scripts, usteer, mwan3, jool, miniupnpd, odhcpd, dnsmasq, AdGuardHome, https-dns-proxy, apk-tools). Cada referência citada DEVE ter URL completa + caminho no código upstream (e branch/tag: ex. `openwrt-24.10`, `openwrt-25.12`, `v6.12`). Se não conseguir verificar uma fonte, marque `[REF NÃO VERIFICADA]` — nunca invente URL, linha ou comportamento.
6. **Zero bajulação / zero falso positivo.** Toda crítica DEVE ter: (a) `arquivo:Lx-Ly` exato, (b) mecanismo real no kernel/userspace, (c) referência primária com URL, (d) código corrigido sugerido (Antes/Depois). Se algo está correto, diga que está correto e por quê — não fabrique problemas. Severidade honesta: `P0` (bug real/segurança/corrida comprovada), `P1` (alto impacto arquitetural/perf), `P2` (limpeza/teste).
7. **Sem segredos:** nunca copie senhas, tokens, `ARK_ROUTER_TEST_PASSWORD`, chaves ou PII para os relatórios.
8. **Idioma:** relatórios em português (PT-BR), identificadores e código no original.

## Ficha obrigatória por função / script

```
### `nome_da_funcao()` (`caminho/arquivo:L_inicio-L_fim`) — Nota: [S/A/B/C/D]
- **O que faz e Papel arquitetural:** 1–2 linhas.
- **Contrato / forma correta de chamar:** argumentos ($1, $2… ou flags), globais/env lidas (ARK_ROOT, ARK_LIB_DIR…), `source` prévio exigido, locks (ark_mutation.lock / serialized-job.sh), saída e exit code.
- **Chamadores reais e ordem:** (RPC / CLI / boot / hotplug / UI) com `arquivo:linha`; aponte chamador com argumentos em ordem/tipo errado.
- **Auditoria de engenharia:** POSIX/BusyBox ash (local, quoting, bashisms, forks no fast-path) | Segurança (injection, traversal, symlink /tmp, segredos, ACL rpcd) | Concorrência/idempotência/preservação de estado (saved_*, mv atômico, nft -f, falha parcial, reconexão PPPoE/DFS).
- **Confronto com upstream:** cada comando/flag/sysctl/opção UCI validado contra a versão exata (Kernel 6.6/6.12, OpenWrt 19.07…25.12, fw4, ucode, mt76, RFC) com URL + caminho no código.
- **Sugestão (se Nota < S):** problema -> Antes/Depois -> impacto (CPU/RAM/Flash/segurança/latência).
```

Escala de nota: **S** = exemplar, nada a melhorar; **A** = correto, melhoria menor; **B** = funciona mas tem defeito/risco real moderado; **C** = defeito sério ou fragilidade comprovada; **D** = quebrado/inseguro.

## Formato de cada relatório de lote

1. Cabeçalho: escopo, versão, lista de arquivos com `Funções encontradas | auditadas`, comandos de contagem usados.
2. Fichas por arquivo (na ordem da lista do brief).
3. Seção final `## Achados do Lote` com tabela `ID | Sev (P0/P1/P2) | arquivo:linhas | resumo | referência`. IDs: `L<n>-P0-01`, `L<n>-P1-03`… (Fase 0 usa `F0-…`, Lote 5 parte A usa `L5A-…`).
4. Seção `## Referências consultadas` com todas as URLs efetivamente abertas.

Se o relatório ficar grande demais para um único arquivo, divida em `AUDIT_LOTE_<n>_parte<k>.md` e mantenha `AUDIT_LOTE_<n>.md` como índice com a tabela de achados consolidada.

## Helpers

Se seu escopo for grande, você PODE adicionar no máximo 2 helpers (`swarm add`, `workspace` padrão inherit) para fatias do seu lote, cada um escrevendo seu próprio arquivo `AUDIT_LOTE_<n>_parte<k>.md` e seguindo este protocolo. Você continua responsável por integrar o índice e reportar. Mate seus helpers quando terminarem.

## Protocolo do board

- Autor terminou o lote -> poste `@<seu-verificador> [review] <arquivos gerados + totais de funções>`. NÃO marque `@coordinator` ainda.
- Verificador encontrou problema -> `@<autor> <lista objetiva>`; autor corrige e re-posta ao verificador.
- Verificador aprovou -> `@coordinator [done] <lote> aprovado: <arquivos, contagens, nº de P0/P1/P2>`.
- Bloqueio real ou decisão necessária -> `@coordinator [blocked] ...`.
- Cite posts anteriores pelo número `#N`; não copie relatórios de outros no board.
