# ARK Router — Gemini Directives

## 1. Identificação do Projeto
- **Nome**: ARK Router (`luci-app-ark-router`).
- **Versão Ativa**: Fonte canônica em `VERSION` e `Makefile` (`PKG_VERSION`).
- **Ambiente**: Dual OpenWrt (19.07 a 25.x). Backend em BusyBox `ash` (`/bin/sh`) e frontend em LuCI JavaScript SPA nativo.
- **Repositório Canônico**: Este repositório (`GitHub/luci-app-ark-router/`).

## 2. Diretrizes e Regras Canônicas
Consulte obrigatoriamente:
- 👉 `AGENTS.md` para os invariantes de arquitetura, `fw4`/`fw3`, preservação de estado, modularização (`< 4.000` linhas), i18n e validação.
- 👉 `docs/AGENT_PROTOCOLS.md` para protocolos detalhados de auditoria, QoS, laboratório virtual (UTM macOS / VirtualBox Windows), mobile LuCI e catálogo de docs.
