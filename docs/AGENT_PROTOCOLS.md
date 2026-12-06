# ARK Router — Protocolos Operacionais de Engenharia (Sob Demanda)

Referência operacional detalhada complementar ao `AGENTS.md` de `GitHub/luci-app-ark-router/`. Consulte a seção pertinente à tarefa antes de agir.

---

## 1. Auditoria Incremental, Contratos e QoS

- **Entrada de auditoria**: Ao iniciar ou retomar uma auditoria, leia `docs/audit/README.md` e `docs/audit/STATUS.md`; abra somente as decisões, contratos e fontes relevantes ao lote.
- **Pré-edição**: Antes de corrigir, leia a função, seus chamadores e subchamadas relevantes. Não altere padrões do produto sem decisão explícita.
- **Contratos & Fechamento**: Toda adição, alteração ou remoção funcional deve atualizar `docs/FEATURE_AUDIT_AND_REBOOT.md`, `tests/feature_contracts.yaml` e a documentação afetada, cobrindo persistência pós-reboot, idempotência, propriedade das configurações e testes de interferência entre módulos. Registre o fechamento em `docs/audit/STATUS.md`.
- **Evidência de release**: Resultados devem identificar exatamente o código/pacote testado. Texto gerado ou estado `funcional` no catálogo não comprova reboot, segurança nem aprovação de release.
- **Ajustes de QoS**: Siga integralmente `docs/QOS_TEST_PROTOCOL.md` — monitoramento simultâneo, triagem rápida no cliente e três rodadas por ferramenta (incluindo BufferSpeed no navegador e no aplicativo quando disponível). A+ em todas as rodadas é meta de aceite, não garantia; preserve falhas e investigue o gargalo antes de ajustar novamente.

---

## 2. Laboratório Virtual (UTM / VirtualBox), SFTP e Deploy

- **Infraestrutura virtual oficial**:
  - **macOS Nativo (UTM)**: imagens em `~/Downloads/OpenWrt-ARK-UTM/`, guia em `docs/MAC_UTM_TEST_ENVIRONMENT.md`.
  - **Windows (VirtualBox)**: inicialização via `tests/start_vm.ps1`, guia em `docs/VIRTUALBOX_TEST_ENVIRONMENT.md`.
  - Não reinicie o hospedeiro; valide alvo e snapshot antes dos testes.
- **Topologia e cenários que o laboratório virtual deve cobrir**:
  1. Duas ou mais interfaces WAN (balanceamento, failover e perda de conectividade).
  2. LAN, VLANs, bridges e múltiplas sub-redes.
  3. Firewall `fw3`/`iptables` e `fw4`/`nftables`; gerenciadores `opkg` e `apk`.
  4. SQM, CAKE e diferentes capacidades de conexão.
  5. Wi-Fi, mesh, roaming e recursos equivalentes ao Wi-Fi 7.
  6. Perfis de hardware legado e moderno, restrições de RAM/flash/armazenamento e falhas de serviços, interfaces e dependências.
- **Simulação e transparência**:
  - Recursos não reproduzíveis pelo hipervisor (rádio Wi-Fi real, drivers proprietários, offloading de hardware, alcance, interferência, desempenho Wi-Fi 7) devem ser simulados via mocks ou interfaces virtuais.
  - Os resultados devem distinguir explicitamente: (a) validado integralmente na VM, (b) apenas simulado/mockado, (c) pendente de teste em hardware real.
- **Registro obrigatório por ciclo de testes**: topologia utilizada, versões do OpenWrt, recursos simulados, comandos e testes executados, resultados esperados vs. observados, logs/evidências, limitações da emulação e procedimento de restauração/rollback. Mantenha o laboratório organizado, reproduzível e versionado por scripts/docs.
- **Garantia de SFTP (`openssh-sftp-server`)**: Em qualquer VM ou roteador em homologação autorizada, verifique se `openssh-sftp-server` (`/usr/lib/sftp-server` ou `/usr/libexec/sftp-server`) está instalado. Se ausente, instale imediatamente (`apk add openssh-sftp-server` ou `opkg update && opkg install openssh-sftp-server`) para manter o subsistema SFTP do Dropbear ativo.
- **Regra de implantação física**:
  - Nunca instale, publique, atualize ou altere roteadores físicos automaticamente.
  - Aprovação virtual não autoriza implantação física, commit, push ou publicação.
  - Quando o usuário solicitar explicitamente aplicar ou validar no roteador real, esse pedido direto já constitui autorização — não exija palavra-chave (`SIM`) nem confirmação redundante.

---

## 3. Preservação de Estado (Tríade Anti-Blind-Restore)

- **Proibição**: `disable_*`, `revert_*`, `uninstall_*` e `toggle_*` nunca podem atribuir defaults fixos (`'192.168.1.1'`, `'1.1.1.1'`, `'1'`, `'0'`) sem consultar a configuração prévia do usuário.
- **Tríade obrigatória**:
  1. **Antes da mutação**: capturar e salvar a configuração anterior em chaves `saved_*`.
  2. **Na restauração**: restaurar estritamente o valor salvo no snapshot.
  3. **No Clean Slate (sem histórico)**: somente na ausência total de histórico, aplicar a decisão baseada no perfil de hardware (ex.: `192.168.73.1` em modelos modernos) ou modo padrão de alto rendimento (ex.: DNS Turbo `allservers='1'`).
- **Scanner obrigatório**: `python3 scripts/audit_state_preservation.py --strict`.

---

## 4. Internacionalização Tripla (PT-BR / EN / ES) & Pre-Release Gate

- **Desenvolvimento Token-Efficient**: Crie, prototipe e refatore código/telas em `src/modules/` **100% em PT-BR** (idioma padrão). Não traduza componentes intermediários ou experimentais antes de estabilizarem.
- **Pre-Release Translation Gate**: Imediatamente antes do fechamento de versão/publicação, execute `python3 scripts/audit_i18n.py --extract` para exportar strings pendentes e integrá-las em lote aos catálogos `po/pt-br/ark.po`, `po/en/ark.po` e `po/es/ark.po`.
- **Termos Técnicos Universais Intocáveis** (manter sem tradução forçada em todos os idiomas):
  `Bufferbloat`, `Failover`, `Load Balancing`, `Throughput`, `Ping`, `Jitter`, `Full Duplex`, `Lease`, `CAKE`, `SQM`, `DHCP`, `DNS`, `IPv4`, `IPv6`, `DSCP`, `UPnP`, `WPA3`, `SSID`, `MAC`, `MTU`, `VLAN`, `Starlink`, `Speedify`, `WireGuard`, `OpenVPN`, `ZeroTier`, `Modo Gamer`.
- **Qualidade nativa**: Inglês com terminologia internacional de telecomunicações (*Port Forwarding*, *Traffic Rules*, *Reboot*); espanhol neutro (América Latina e internacional, sem regionalismos restritos).
- **Trava contínua**: `python3 scripts/audit_i18n.py --strict` roda em `tests/run_local_tests.sh` e bloqueia conclusão/deploy se faltar string crítica em EN ou ES. Guia completo: `docs/I18N_TRANSLATION_GUIDE.md`.

---

## 5. Padrão Arquitetural Mobile & Validação Visual no LuCI

- **Contenção de viewport (`#view`, `#maincontent`)**: Declarar `max-width: 100% !important; box-sizing: border-box !important;`. Nenhuma página ou tabela pode estourar a viewport móvel (`360px`–`390px`).
- **Abas ativas & scroll horizontal**: Jamais aplicar `overflow: visible !important` em `[data-tab-active="true"]` (quebra scroll de tabelas internas `.cbi-tblsection`). Contêineres de tabela em abas devem usar alta especificidade com `overflow-x: auto !important; -webkit-overflow-scrolling: touch !important;`.
- **Tabelas órfãs no LuCI (`ark-theme.js`)**: Tabelas injetadas diretamente sob `#view` sem wrapper (ex.: `#wifi_assoclist_table`) devem ser detectadas em `applyPageTransforms()` e encapsuladas em cartões `.ark-assoclist-card` com subtítulo, contador dinâmico e dica tátil `.ark-table-swipe-hint`.
- **Barra de ações mobile (`.cbi-page-actions`, `<= 854px`)**: Botão principal ("Salvar e Aplicar") ocupa 100% na linha superior (`min-height: 44px`); botões secundários ("Salvar" / "Descartar") dividem a linha inferior em 50%/50% (`min-height: 42px`). Detalhes em `.agents/skills/ark-theme-ui/SKILL.md`.
- **Validação Visual & DOM Real (Proibido atestar só por `HTTP 200`)**:
  - Ao alterar UI, LuCI JS ou CSS, execute automação headless/CDP (`scripts/browser_test_as_user.mjs` ou `scripts/visual_capture.py --mode offline --strict` / `--mode live --url <VM>`), capture screenshots reais (Desktop + Mobile), inspecione os PNGs e confirme zero erros no console (`Runtime.exceptionThrown`, `console.error`, `Uncaught ReferenceError`, `TypeError`).
  - Se apenas documentação, regras de IA ou scripts locais de teste forem alterados, registre justificadamente que a validação visual LuCI não se aplica.

---

## 6. Empacotamento Local e GitHub Releases

- Não aguarde o workflow lento do GitHub Actions como método primário de geração de pacotes.
- Gere `.ipk` e `.apk` localmente via `scripts/build-ipk-wsl.sh`, `scripts/build-apk-manual-wsl.sh` ou utilitários locais do host (lembrando `COPYFILE_DISABLE=1` e `--uid 0 --gid 0` no macOS).
- Suba os binários já validados localmente nas Releases do GitHub (`gh release upload`).

---

## 7. Catálogo Completo de Documentação Especializada (Sob Demanda)

- **Guia Canônico de Desenvolvimento**: `docs/DEVELOPMENT_GUIDE.md`
- **Catálogo Mestre em 5 Camadas**: `docs/README.md`
- **Mapa Determinístico de Código, Funções e Rotas RPC (`StartLine`–`EndLine`)**: `docs/CODE_MAP.md` (`scripts/generate_code_map.py`)
- **Matriz de Compatibilidade Dual OpenWrt**: `docs/COMPATIBILITY_MATRIX.md`
- **Auditoria de Funcionalidades, Reboot e Contratos**: `docs/FEATURE_AUDIT_AND_REBOOT.md`
- **Laboratório Virtual e Topologias**: `docs/VIRTUAL_LAB.md`, `docs/MAC_UTM_TEST_ENVIRONMENT.md`, `docs/VIRTUALBOX_TEST_ENVIRONMENT.md`
- **Design System, Modais, Scroll e QA**: `docs/UI_DESIGN_SYSTEM_AND_QA.md`
- **Arquitetura Técnica e Dispatcher RPC**: `docs/ARCHITECTURE.md`
- **Hardware e Perfis de Módulos/Pacotes**: `docs/MODULES_AND_HARDWARE_PROFILES.md`, `docs/PACKAGE_PROFILES.md`, `docs/hardware-budget.md`
- **Segurança, POSIX e Diagnóstico de Rede**: `docs/security-rules.md`, `docs/SECURITY.md`, `docs/network-diagnostics.md`, `docs/QOS_TEST_PROTOCOL.md`
- **Firmware SquashFS, Hashes e Sysupgrade**: `docs/firmware-runbook.md`
- **i18n e Publicação**: `docs/I18N_TRANSLATION_GUIDE.md`, `docs/PUBLISHING.md`, `CHANGELOG.md` (não carregar no Turno 1).
