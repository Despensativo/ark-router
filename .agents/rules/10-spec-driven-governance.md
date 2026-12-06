---
trigger: model_decision
description: Governança arquitetural, anti-duplicação, análise de impacto multi-arquivo, padrão visual LuCI e revisão offline do ARK Router. Consulte antes de mudanças arquiteturais, refatorações multi-arquivo, alterações em módulos compartilhados ou trabalho de UI no LuCI.
---

# Governança Arquitetural & Anti-Duplicação — ARK Router

## 1. Invariantes Arquiteturais

- **Backend Shell (`root/usr/lib/ark/`, `root/usr/sbin/`, `root/etc/`)**: POSIX `/bin/sh` puro (BusyBox `ash`), zero bashismos (`[[ ]]`, arrays, `${var//}`, `$RANDOM`, `type -p`, `for f in $(ls ...)`). Funções compartilhadas em `root/usr/lib/ark/` usam prefixo `ark_*` (ou prefixo do módulo) com variáveis internas `local`.
- **Dual Firewall & Pacotes**: Detectar firewall via `ark_firewall_engine()`, `is_fw4()`, `is_fw3()` (`common.sh`) e pacotes via `command -v apk` / `command -v opkg`.
- **Preservação de Estado**: Nunca restaurar defaults fixos em `disable_*`/`revert_*`/`toggle_*`; salvar em `saved_*` e validar com `python3 scripts/audit_state_preservation.py --strict`.
- **Frontend SPA (`src/`)**: Editar apenas `src/core/` e `src/modules/` e regerar `overview.js` via `python3 scripts/build_frontend_bundle.py`. Proibido editar `overview.js` diretamente, duplicar código em `overview_v2.*` ou usar `alert()`/`confirm()`/`prompt()`.
- **Teto Modular**: Fontes `.sh`, `.js`, `.css` abaixo de 4.000 linhas e núcleo minificado do tema (`ark-theme.js` + `cascade.css` + `mobile.css`) abaixo de 60 KB.

## 2. Regra de Ouro Anti-Duplicação (Shell, JS e Templates)

Antes de criar função, helper, handler DOM, listener `Escape` ou `<script>` inline:
1. Consulte `docs/CODE_MAP.md` (Fast-Path, Matriz RPC e Índice de Funções).
2. Busque no repositório com `rg -n "<termo>" root/usr/lib/ark/ src/ root/www/luci-static/ark/ root/usr/share/ucode/ root/usr/lib/lua/`.
3. **Propriedade do Tema**: Lógica global de navegação/modal/teclado pertence exclusivamente a `root/www/luci-static/ark/ark-theme.js` — nunca duplique em `footer.ut` ou `footer.htm`.

## 3. Análise de Impacto (Mudanças Arquiteturais, Multi-Arquivo ou Módulos Core)

Ao alterar módulos compartilhados (`common.sh`, `equipe-dashboard-control`, `hw-tune.sh`, `led.sh`, `src/core/*`, `ark-theme.js`, `Makefile`) ou executar refatorações multi-arquivo, verifique antes de editar:
- **Alvo e Chamadores**: Trecho exato (`docs/CODE_MAP.md` / `rg -n`), chamadores RPC/shell e efeitos em caches/serviços/UCI.
- **Contratos e Compatibilidade**: IDs `ARK-*` afetados em `tests/feature_contracts.yaml`, isolamento `fw4`/`fw3`, `saved_*` e suporte `19.07`–`25.x`.
- **Anti-Duplicação & Verificação Alvo**: Confirmar ausência de helper reutilizável e definir o comando exato de verificação pós-edição (`shellcheck -s sh`, `tests/run_local_tests.sh`, teste focal e captura visual/VM UTM quando tocar UI ou runtime).

Para template completo de impacto arquitetural, consulte `.agents/skills/ark-spec-impact/SKILL.md`.

## 4. Padrão Visual LuCI & Verificação por Screenshot Real

- Toda alteração visual no LuCI deve respeitar `.agents/skills/ark-theme-ui/SKILL.md` (DOM LuCI, touch targets `>= 40px`, `< 60 KiB` gzip no núcleo do tema, contraste WCAG `4.5:1` e verificação Desktop + Mobile), evitando vícios visuais de IA (sombras inchadas, degradês clichês, emojis como ícones e bugs de grid).
- **Zero Stub Sintético**: Proibido usar HTML mockado/vazio (sem `overview.js` real) como evidência visual. Use `scripts/visual_capture.py` (`--mode offline --strict` renderizando `overview.js` + CSS reais em HiDPI `2x`, ou `--mode live --url <VM/roteador>` somente leitura) capturando Desktop (`1440×900`), Mobile (`390×844` + drawer), modais e páginas nativas LuCI, e inspecione os PNGs gerados via `read_file`.

## 5. Revisão Contínua Offline

- Use `sh scripts/offline-review.sh` (`--staged`, `--working`, `--range A..B`, `--full`, `--with-tests`) para auditoria local determinística de segurança, segredos, sintaxe POSIX/JS e orçamento de tema.
- Hooks Git versionados residem em `.githooks/` (`pre-commit` e `pre-push`), ativáveis com `git config core.hooksPath .githooks`.
