# ARK Router — Diretrizes de Desenvolvimento

## 1. Escopo, Versão e Arquitetura Alvo

- **Repositório**: Canônico oficial do ARK Router (OpenWrt LuCI Application & Theme).
- **Versão Ativa**: Fonte canônica em `VERSION` e `Makefile` (`PKG_VERSION`) — nunca hardcodear versão estática em docs.
- **Dual OpenWrt**: Legado (`19.07`–`21.02`: `opkg`, `iptables`/`fw3`) e Moderno (`22.03`–`25.x`: `opkg`/`apk`, `nftables`/`fw4`). Detalhes em `docs/COMPATIBILITY_MATRIX.md`.
- **Hardware Suportado**: `128 MB` RAM / `16 MB` SPI Flash (DGL-5500) até `256 MB`–`1 GB+` RAM (Cudy WR3000, Predator W6x, Filogic).

---

## 2. Invariantes Obrigatórios do Sistema

1. **Shell POSIX Puro (`/bin/sh` BusyBox `ash`)**: Proibido qualquer bashismo (`[[ ]]`, `${var//}`, `${arr[@]}`, `$RANDOM`, `type -p`). Commits UCI devem ser atômicos (`uci commit <secao>`).
2. **Isolamento Absoluto de Firewall (`fw4` vs `fw3`) e Pacotes**:
   - Detectar firewall **exclusivamente** via `/usr/lib/ark/common.sh` (`ark_firewall_engine()`, `is_fw4()`, `is_fw3()`) e pacotes via `command -v apk` / `command -v opkg`. Proibido testar `command -v iptables` / `ip6tables` (wrappers disparam tabelas legadas no kernel).
   - Em `fw4` (`22.03`–`25.x+`): operação **100% nftables + UCI firewall**; proibido invocar ou referenciar `iptables`/`ip6tables`/`iptables-save` (evita *"Legacy rules detected"* no LuCI).
   - Em `fw3` (`19.07`–`21.02`): manter retrocompatibilidade explícita via `if is_fw4; then ... elif is_fw3; then ... fi`.
3. **Orçamento de Flash, RAM e Assets Embarcados**:
   - Manter `/overlay` com **> 2 MB livres**; nunca gravar logs crescentes, CSVs ou dumps em `/etc` ou `/root` (use `/tmp` em RAM com rotação).
   - Fontes em `src/` e `root/www/...` permanecem legíveis e comentadas; deploy/empacotamento passam por `scripts/build_minified_assets.py`.
   - Orçamento combinado do tema (`CSS + JS`): **< 60 KB compactado**. Zero dependências externas de runtime npm e zero polyfills/APIs desktop incompatíveis com LuCI Vanilla JS (`L.view.extend`, `E()`, `fs.exec`).
4. **Modularização & Regra do Bundle (`< 4.000` linhas)**:
   - Fontes `.sh`, `.js` e `.css` devem permanecer abaixo de **4.000 linhas** (`root/usr/lib/ark/modules/`, `src/core/`, `src/modules/`).
   - Exceção única: `root/www/luci-static/resources/view/equipe-dashboard/overview.js` é um bundle gerado deterministicamente via `scripts/build_frontend_bundle.py` (validado com `--check`). Nunca edite `overview.js` manualmente.
5. **Preservação de Estado (Anti-Blind-Restore)**:
   - Funções `disable_*`, `revert_*`, `uninstall_*` e `toggle_*` nunca podem restaurar defaults fixos sem consultar o estado prévio do usuário.
   - Sempre salve snapshot antes (`saved_*`), restaure exatamente o valor salvo e só aplique perfil inteligente no clean slate. Valide com `python3 scripts/audit_state_preservation.py --strict`.
6. **UI LuCI, Segurança e i18n Triplo (`PT-BR` / `EN` / `ES`)**:
   - Proibido `alert()`, `confirm()` e `prompt()` síncronos. Ações destrutivas/controle usam fase de captura (`addEventListener(..., true)`) com trava visual de 2 segundos.
   - Credenciais de teste entram exclusivamente via variável de ambiente `ARK_ROUTER_TEST_PASSWORD`.
   - Desenvolva UI em **PT-BR**; sincronize `EN`/`ES` em lote antes de release com `python3 scripts/audit_i18n.py --extract` e valide com `--strict` (preservando termos técnicos universais de telecom).
   - Respeite contenção mobile `#view`/`#maincontent`, proibição de `overflow: visible !important` em `[data-tab-active="true"]`, encapsulamento de tabelas órfãs em `ark-theme.js` e layout `.cbi-page-actions` (detalhes em `docs/AGENT_PROTOCOLS.md` e `.agents/skills/ark-theme-ui/SKILL.md`).

---

## 3. Validação, Laboratório Virtual e Deploy

1. **Testes Locais Obrigatórios**: Após qualquer alteração de código ou script, execute `tests/run_local_tests.sh` (`sh -n`, `node --check`, `build_frontend_bundle.py --check`, `audit_i18n.py --strict` e testes unitários).
2. **VM Antes de Hardware Real**: Valide alterações operacionais primeiro na VM isolada (**UTM macOS** em `~/Downloads/OpenWrt-ARK-UTM/` ou **VirtualBox Windows** via `tests/start_vm.ps1`) com snapshot verificado e `openssh-sftp-server` instalado. Não reinicie o hospedeiro.
3. **Deploy Físico Manual**: Nunca instale, atualize ou altere roteadores físicos automaticamente; aprovação virtual não autoriza deploy físico, commit, push ou release. Quando o usuário solicitar explicitamente aplicar no equipamento real, esse pedido já autoriza a operação (sem palavra-chave redundante).
4. **Validação Visual Real (Zero Falso Positivo `HTTP 200`)**: Alterações em UI/LuCI/CSS exigem captura real via Playwright/CDP (`scripts/browser_test_as_user.mjs` ou `scripts/visual_capture.py`) com inspeção de screenshot e zero erros de console.
5. **Contratos, Auditoria e Pacotes Locais**: Mudanças funcionais atualizam `docs/FEATURE_AUDIT_AND_REBOOT.md`, `tests/feature_contracts.yaml` e `docs/audit/STATUS.md` (em auditoria). Gere `.ipk`/`.apk` localmente (`scripts/build-ipk-wsl.sh`, `scripts/build-apk-manual-wsl.sh`) e publique via GitHub Releases.

---

## 4. Protocolos Detalhados e Documentação sob Demanda

- 👉 **`docs/AGENT_PROTOCOLS.md`** — Protocolos completos de auditoria incremental, QoS (`docs/QOS_TEST_PROTOCOL.md`), laboratório virtual UTM/VirtualBox (cenários, mocks, registro de testes e SFTP), preservação de estado, i18n (termos intocáveis), mobile LuCI, empacotamento local e catálogo completo de documentação técnica (`docs/README.md`, `docs/CODE_MAP.md`, `docs/DEVELOPMENT_GUIDE.md`, `docs/COMPATIBILITY_MATRIX.md`).
