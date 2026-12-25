# ARK Router — Mapa Mestre de Documentação Técnica e Navegação (`.md`)

> **Versão Homologada**: [`3.0.2`](../VERSION) | **Status**: Ativo & Validado  
> **Finalidade**: Catálogo mestre e índice de navegação de alta eficiência de toda a documentação técnica do ARK Router. Organizado em **5 Camadas Estritas** para garantir que desenvolvedores e agentes de IA encontrem imediatamente as fontes de verdade canônicas sem queimar contexto com relatórios históricos ou estudos datados.

---

## ⚡ Comece Aqui: Desenvolvimento Rápido & O Que Funciona

Para iniciar qualquer tarefa de desenvolvimento ou manutenção sem perder tempo, consulte diretamente:

1. **Guia Canônico de Desenvolvimento**: 👉 **[`docs/DEVELOPMENT_GUIDE.md`](DEVELOPMENT_GUIDE.md)**  
   *(Contratos vivos, matriz dos 23 recursos, comandos rápidos de 1 linha, mapa de onde mexer no código e regras inegociáveis).*
2. **Mapa Determinístico de Código (Fast-Path & Linhas)**: 👉 **[`docs/CODE_MAP.md`](CODE_MAP.md)**  
   *(Indexa `StartLine`–`EndLine` de todas as funções `.sh`, métodos `.js` e rotas RPC; nunca leia módulos inteiros).*
3. **Quadro Operacional Atual**: 👉 [`TASK.md`](../../../TASK.md) *(<= 60 linhas)* e [`docs/audit/STATUS.md`](audit/STATUS.md).

---

## 🧭 Camada 1: Governança, Regras de IA e Mapas de Execução

| Documento | Escopo e Diretriz de Leitura |
| :--- | :--- |
| **[`docs/DEVELOPMENT_GUIDE.md`](DEVELOPMENT_GUIDE.md)** | **Ponto de entrada do desenvolvedor**: O que funciona, comandos rápidos de compilação/teste e matriz de arquivos fonte vs gerados. |
| [`AGENTS.md`](../AGENTS.md) *(Repo)*, [`docs/AGENT_PROTOCOLS.md`](AGENT_PROTOCOLS.md) & `AGENTS.md` *(Workspace)* | Regras universais de segurança, protocolos detalhados de execução (`fw4`/`fw3`, i18n, VM), preservação de estado e protocolo anti-amnésia. |
| **[`docs/audit/full-v2.2.31/AUDIT_MASTER_SUMMARY.md`](audit/full-v2.2.31/AUDIT_MASTER_SUMMARY.md)** | **Auditoria Completa Exaustiva (`v2.2.31`, Fase 0 + Lotes 1–7)**: 826 achados embasados em fontes primárias (932 URLs) e plano de correção por ondas (Onda 0 concluída). |
| `PLAYBOOK.md` *(Raiz do Workspace)* | Tabela de Armadilhas Proibidas `DO-NOT-REPEAT` (`ARK-01` a `ARK-11`) e 18 lições homologadas indexadas por linha. |
| `TASK.md` *(Raiz do Workspace)* | Checkpoint operacional ativo (< 60 linhas). Histórico anterior arquivado em `tasks/done/`. |
| **[`docs/CODE_MAP.md`](CODE_MAP.md)** | **Mapa Determinístico de Código e Execução**: Mapeamento exato de linhas de funções shell, métodos JS e rotas RPC. |
| **[`docs/AUDIT_REPORT.md`](AUDIT_REPORT.md)** | **Relatório de Auditoria Estática (`AUD-001`–`AUD-011`)**: Achados verificados de segurança, POSIX shell, variáveis indefinidas, código morto e orçamento do tema. |
| [`docs/audit/README.md`](audit/README.md) & [`docs/audit/STATUS.md`](audit/STATUS.md) | Ponto de entrada da auditoria incremental, lotes de verificação (000 a 034) e regras de controle de contexto. |
| [`docs/audit/DECISIONS.md`](audit/DECISIONS.md) & [`docs/audit/INVENTORY.md`](audit/INVENTORY.md) | Decisões de produto aprovadas, cadeia de execução e matriz de propriedade/interferência. |
| [`docs/audit/PLAN.md`](audit/PLAN.md), [`CORRECTION_AND_VALIDATION.md`](audit/CORRECTION_AND_VALIDATION.md), [`DEFAULTS_AND_INSTALLATION.md`](audit/DEFAULTS_AND_INSTALLATION.md), [`POLICIES_AND_EXCEPTIONS.md`](audit/POLICIES_AND_EXCEPTIONS.md), [`VIRTUAL_LAB.md`](audit/VIRTUAL_LAB.md) | Procedimentos formais de auditoria, padrões de instalação e políticas de exceção. |

---

## 🏛️ Camada 2: Fontes Canônicas Vivas por Domínio Técnico (O Que Funciona)

| Domínio Técnico | Documento Canônico Oficial | Descrição e Escopo |
| :--- | :--- | :--- |
| **Arquitetura & RPC** | [`docs/ARCHITECTURE.md`](ARCHITECTURE.md) | Subsistemas, despachante RPC (`/usr/sbin/equipe-dashboard-control`), handlers e daemons. |
| **Manual Exaustivo de Subsistemas** | [`docs/ARK_ROUTER_EXHAUSTIVE_COMMANDS_AND_SUBSYSTEMS_MANUAL.md`](ARK_ROUTER_EXHAUSTIVE_COMMANDS_AND_SUBSYSTEMS_MANUAL.md) | Referência detalhada de comandos RPC, módulos shell (`network_ipv6_mwan`, `storage_wol`, `system_hardware_leds`) e fluxos V2. |
| **Super Manual & Estudo dos 74 Recursos (`v2.2.15`)** | [`docs/SUPER_MANUAL_ESTUDO_RECURSOS_ARK_PANEL.md`](SUPER_MANUAL_ESTUDO_RECURSOS_ARK_PANEL.md) | Estudo completo com fontes primárias (OpenWrt `19.07`–`25.12`, Linux `6.12`, RFCs), ordem mestra de execução (`uci-defaults`/`init.d`/hotplugs/locks), matriz de conflitos e backlog auditado (`P0`–`P3`). |
| **Instalação do Zero (`v3.0.0` + `ark7`)** | [`docs/INSTALL_ZERO_TO_HERO_V3.md`](INSTALL_ZERO_TO_HERO_V3.md) | Passo a passo completo: OEM→OpenWrt, `25.12.7-ark7`, painel sobre Stock OpenWrt e modo AP/Mesh. |
| **Compatibilidade OpenWrt** | [`docs/COMPATIBILITY_MATRIX.md`](COMPATIBILITY_MATRIX.md) | Limites oficiais entre `fw3` (`<= 21.02`) e `fw4` (`>= 22.03`), `opkg` (`<= 24.10`) e `apk` (`>= 25.12`). |
| **Contratos e Persistência Reboot** | [`docs/FEATURE_AUDIT_AND_REBOOT.md`](FEATURE_AUDIT_AND_REBOOT.md) | Catálogo vivo dos 74 contratos funcionais (`tests/feature_contracts.yaml`), idempotência e não-interferência. |
| **Ciclo de Vida (Install/Uninstall)** | [`docs/LIFECYCLE_INSTALL_AND_UNINSTALL_GUIDE.md`](LIFECYCLE_INSTALL_AND_UNINSTALL_GUIDE.md) | Matriz dos 23 recursos (14 removíveis com desinstalação destrutiva e rollback testados em VM), preservação de estado e snapshots UCI. |
| **Enciclopédia Master de QoS (Kernel)** | [`docs/ENCICLOPEDIA_MASTER_QOS_KERNEL_LINUX_ARK_2026.md`](ENCICLOPEDIA_MASTER_QOS_KERNEL_LINUX_ARK_2026.md) | Arquitetura multicore RPS/IRQ/NAPI, BQL físico, `CAKE` vs `HFSC + FQ-CoDel Turbo`, L4S e eliminação de Pause Frames. |
| **Tratado Científico de QoS & AQM** | [`docs/TRATADO_DEFINITIVO_QOS_AQM_LINUX_OPENWRT.md`](TRATADO_DEFINITIVO_QOS_AQM_LINUX_OPENWRT.md) | Fundamentação de baixo nível net/sched, RFC 8290/8289/9332 (L4S), CAKE, FQ-CoDel e modelos de latência zero. |
| **Engenharia QoS Dual-Engine & MTU** | [`docs/ENGENHARIA_QOS_DUAL_ENGINE_E_MTU_2026_11.md`](ENGENHARIA_QOS_DUAL_ENGINE_E_MTU_2026_11.md) | Filtros Real-Time `<= 511B`, promoção UDP `<= 256B` com guarda porta 443, exclusão STUN e MTU inteligente por perfil WAN. |
| **Engenharia de Rede & Checklist** | [`docs/NETWORK_ENGINEERING_FIXES_AND_TEST_CHECKLIST.md`](NETWORK_ENGINEERING_FIXES_AND_TEST_CHECKLIST.md) | Correções oficiais de Baby Jumbo 1508 (RFC 4638), VLAN 802.1Q, `ra_mtu`, Conntrack RFC 5382 e DoT 853. |
| **Wi-Fi 6/7, WPAD & Roaming** | [`docs/WPAD_UPGRADE_AND_WIFI6_ROAMING.md`](WPAD_UPGRADE_AND_WIFI6_ROAMING.md) | Migração atômica para `wpad-mbedtls`, roaming `802.11k/v` (`bss_transition=1`, `rnr=1`), `usteer` consultivo, `ark-roam-rebind.uc` e armadilha FT-SAE (`T-039`). |
| **Plano Mestre Smart RRM & Roaming 2.0** | [`docs/ARK_SMART_RRM_AND_ROAMING_PLAN.md`](ARK_SMART_RRM_AND_ROAMING_PLAN.md) | Arquitetura RRM Multi-AP em 4 camadas (`ark-cluster`, Smart Auto Channel 2.0, Auto-TPC com CHD IoT, Roaming 2.0), Fase 4 Opt-In (FT-SAE centralizado, Preamble Puncturing, 802.11k E-4, AFC Readiness) e 3º sabor `luci-app-ark-router-ap`. |
| **AmneziaWG & Anti-DPI VPN** | [`docs/AMNEZIAWG_FEASIBILITY_AND_COMPILATION_GUIDE.md`](AMNEZIAWG_FEASIBILITY_AND_COMPILATION_GUIDE.md) | Estudo de viabilidade, compilação de kmod e integração LuCI para túneis ofuscados WireGuard. |
| **Design System, UI & Mobile QA** | [`docs/UI_DESIGN_SYSTEM_AND_QA.md`](UI_DESIGN_SYSTEM_AND_QA.md) & [`docs/ark-ui-rules.md`](ark-ui-rules.md) | Padrões DOM LuCI, contenção mobile (`360px`–`390px`), modais, touch targets de `40px+` e validação visual obrigatória. |
| **Internacionalização (i18n Triplo)** | [`docs/I18N_TRANSLATION_GUIDE.md`](I18N_TRANSLATION_GUIDE.md) & [`docs/I18N_CATALOG_SUMMARY.md`](I18N_CATALOG_SUMMARY.md) | Fluxo de desenvolvimento em PT-BR, Pre-Release Gate (`audit_i18n.py --strict`) e catálogos gettext `po/{pt-br,en,es}/ark.po` sincronizados (100% PT-BR/EN/ES). |
| **Diagnósticos & Ark Doctor** | [`docs/network-diagnostics.md`](network-diagnostics.md) & [`docs/DOCTOR_SAFETY_MODEL.md`](DOCTOR_SAFETY_MODEL.md) | Checagens de integridade e autocura do `ark-doctor`, política de reparo seguro e resolução de anomalias. |
| **Uso Prático & Troubleshooting** | [`docs/USAGE_AND_TROUBLESHOOTING.md`](USAGE_AND_TROUBLESHOOTING.md) | Guia prático de operação do painel, estados de serviço e restauração de parâmetros. |
| **Catálogo de Whitelist AdBlock** | [`docs/ADBLOCK_WHITELIST_CATALOG.md`](ADBLOCK_WHITELIST_CATALOG.md) | Domínios essenciais protegidos (bancos, pagamentos, governo, streaming e jogos). |
| **Segurança & ACLs** | [`docs/SECURITY.md`](SECURITY.md) & [`docs/security-rules.md`](security-rules.md) | Políticas de segurança, sanitização de inputs POSIX, tokens efêmeros em `/tmp` e ACLs `rpcd`. |
| **Perfis de Hardware & Orçamento** | [`docs/MODULES_AND_HARDWARE_PROFILES.md`](MODULES_AND_HARDWARE_PROFILES.md) & [`docs/hardware-budget.md`](hardware-budget.md) | Matriz de hardware (128 MB MIPS até 1 GB+ Filogic/IPQ), limites de RAM e proteção de `/overlay`. |
| **Perfis de Pacote (Lite vs Full vs AP)** | [`docs/PACKAGE_PROFILES.md`](PACKAGE_PROFILES.md) | Limiares de seleção dos 3 sabores (`luci-app-ark-router`, `-full`, `-ap`), dependências e orçamento de armazenamento flash. |

---

## 🛠️ Camada 3: Guias Operacionais, Laboratório Virtual, Firmware & Instalação

| Categoria | Documento | Finalidade |
| :--- | :--- | :--- |
| **Instalação & Primeiro Boot** | [`docs/INSTALL.md`](INSTALL.md) | Guia passo a passo de instalação `.apk`/`.ipk` e assistente inicial. |
| **Laboratório Virtual (VMs)** | [`docs/VIRTUALBOX_TEST_ENVIRONMENT.md`](VIRTUALBOX_TEST_ENVIRONMENT.md), [`docs/VIRTUAL_LAB.md`](VIRTUAL_LAB.md) & [`docs/MAC_UTM_TEST_ENVIRONMENT.md`](MAC_UTM_TEST_ENVIRONMENT.md) | Configuração reproduzível de VMs OpenWrt no VirtualBox, QEMU (`:8085`/`:2225`) e UTM no macOS para testes destrutivos. |
| **Protocolo de Testes QoS** | [`docs/QOS_TEST_PROTOCOL.md`](QOS_TEST_PROTOCOL.md) | Metodologia rigorosa de testes de latência sob carga, bufferspeed e coletores Python. |
| **Firmware & Recuperação TFTP** | [`docs/CUDY_WR3000_TFTP_RECOVERY.md`](CUDY_WR3000_TFTP_RECOVERY.md) & [`docs/firmware-runbook.md`](firmware-runbook.md) | Procedimento TFTP para Cudy WR3000 v1, verificação de hashes `Firmware/sha256sums` e sysupgrade seguro. |
| **Atualização de Pacotes** | [`docs/ARK_ROUTER_PACKAGES_UPDATE_GUIDE.md`](ARK_ROUTER_PACKAGES_UPDATE_GUIDE.md) | Fluxo de self-update, upload manual de pacotes e verificação de integridade. |
| **Empacotamento & Publicação** | [`docs/PUBLISHING.md`](PUBLISHING.md) & [`docs/RELEASES.md`](RELEASES.md) | Geração local de pacotes (`.apk`/`.ipk`) e publicação em GitHub Releases. |
| **Changelogs & Roadmap** | [`CHANGELOG.md`](../CHANGELOG.md), [`docs/LATEST_CHANGELOG.md`](LATEST_CHANGELOG.md), [`docs/CHANGELOG-COMPLETO.md`](CHANGELOG-COMPLETO.md) & [`docs/ROADMAP.md`](ROADMAP.md) | Notas de versão ativas, histórico cumulativo de releases e planejamento evolutivo. |

---

## 📜 Camada 4: Arquivo Histórico & Diagnósticos Datados (Consulta Sob Demanda)

> [!WARNING]
> **DIRETRIZ DE ECONOMIA DE CONTEXTO**: Os documentos desta seção são **registros históricos de investigações concluídas e medições datadas**.  
> **NÃO** os carregue na inicialização de turnos de IA nem em fluxos normais de desenvolvimento. Consulte-os **apenas** quando for expressamente necessário investigar a causa raiz histórica de um incidente documentado.

| Arquivo Datado | Contexto Histórico / Escopo Original da Investigação |
| :--- | :--- |
| [`docs/archive/ANALISE_HARDWARE_WIFI_W6X_2026_11_05.md`](archive/ANALISE_HARDWARE_WIFI_W6X_2026_11_05.md) | Diagnóstico pontual de hardware e Wi-Fi do W6x em 05/11/2026. |
| [`docs/archive/ANALISE_MULTICORE_W6X_2026_11_02.md`](archive/ANALISE_MULTICORE_W6X_2026_11_02.md) | Auditoria somente-leitura de distribuição CPU/IRQ/NAPI/RPS no Acer W6x (`T-081`). |
| [`docs/archive/ANALISE_WIFI_CELULARES_2026_11_02.md`](archive/ANALISE_WIFI_CELULARES_2026_11_02.md) | Investigação de limites de vazão Wi-Fi em smartphones no W6x (`T-080`). |
| [`docs/archive/REGISTRO_SESSAO_WIFI_MULTICORE_2026_11_02.md`](archive/REGISTRO_SESSAO_WIFI_MULTICORE_2026_11_02.md) | Consolidação de testes de sessão Wi-Fi e multicore pós-`T-083` (`T-084`). |
| [`docs/archive/OTIMIZACAO_MULTICORE_T083.md`](archive/OTIMIZACAO_MULTICORE_T083.md) | Registro da serialização de jobs (`serialized-job.sh`) e cache quente (`T-083`). |
| [`docs/archive/DIAGNOSTICO_ONT_HUAWEI_2026_10_29.md`](archive/DIAGNOSTICO_ONT_HUAWEI_2026_10_29.md) | Telemetria óptica GPON da ONT Huawei EG8145X6-10 (`T-075`/`T-076`). |
| [`docs/archive/DIAGNOSTICO_W6X_MONITORADO_2026_10_29.md`](archive/DIAGNOSTICO_W6X_MONITORADO_2026_10_29.md) | Correlação de amostras de CPU/CAKE, ICMP e UDP sob carga (`T-072`). |
| [`docs/archive/DIAGNOSTICO_W6X_SONDAS_WAN_2026_10_29.md`](archive/DIAGNOSTICO_W6X_SONDAS_WAN_2026_10_29.md) | Captura ICMP WAN e análise de eventos ociosos (`T-073`/`T-074`). |
| [`docs/archive/MIGRACAO_TP_LINK_XZ005_G6_2026_10_29.md`](archive/MIGRACAO_TP_LINK_XZ005_G6_2026_10_29.md) | Notas de preparação para ponte óptica TP-Link XZ005-G6 2.5GbE (`T-077`). |
| [`docs/archive/MANUAL_ACESSO_E_COMANDOS_ONT_TPLINK_XZ005_G6.md`](archive/MANUAL_ACESSO_E_COMANDOS_ONT_TPLINK_XZ005_G6.md) | Manual técnico de acesso Telnet, CLI e Data Model HTTP (/cgi?9) da ONT TP-Link XZ005-G6. |
| [`docs/archive/TESTE_WAVEFORM_CABO_2026_10_29.md`](archive/TESTE_WAVEFORM_CABO_2026_10_29.md) | Medições comparativas de Bufferbloat Waveform via cabo Ethernet (`T-071`). |
| [`docs/archive/ESTUDO_TCP_BBR_TFO_DNS_STALE_CACHE.md`](archive/ESTUDO_TCP_BBR_TFO_DNS_STALE_CACHE.md) | Fundamentação RFC/Kernel de TCP BBR, TFO, `tcp_notsent_lowat` e DNS Stale Cache (`T-066`). |
| [`docs/archive/ESTUDO_W6X_OPENWRT_25_12_5_LATENCIA.md`](archive/ESTUDO_W6X_OPENWRT_25_12_5_LATENCIA.md) | Recorte de latência e WED no Filogic 830 / OpenWrt 25.12.5 (`T-064`). |
| [`docs/archive/ESTUDO_WIFI_LATENCIA_BUFFERBLOAT.md`](archive/ESTUDO_WIFI_LATENCIA_BUFFERBLOAT.md) | Estudo de AQL, airtime fairness e bufferbloat Wi-Fi (`T-064`). |
| [`docs/archive/REVISAO_ESTUDOS_WIFI_ARK_2_1_6.md`](archive/REVISAO_ESTUDOS_WIFI_ARK_2_1_6.md) | Revisão consolidada dos parâmetros Wi-Fi após a release `v2.1.6` (`T-070`). |

## Pesquisa QoS de 18/11/2026

- [Fontes primárias Linux/OpenWrt](audit/batches/035-qos-primary-sources-2026-11-18.md).
- [Verificação das alegações RPS, cake_mq e HFSC](audit/batches/036-qos-claims-review-2026-11-18.md).
