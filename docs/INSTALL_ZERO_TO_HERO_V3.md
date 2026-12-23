# Guia de Instalação do Zero — ARK Router v3.0 & ROM `25.12.7-ark7`

Este guia reúne o passo a passo exato e validado para instalar o **ARK Router v3.0** do zero em qualquer cenário: desde um roteador recém-saído da caixa até uma instalação leve apenas do painel sobre o **OpenWrt `25.12.7` oficial** ou em **APs Satélites / Mesh**.

> [!CAUTION]
> **Regras Anti-Brick (leia antes de gravar qualquer firmware):**
> 1. **NUNCA** envie um arquivo `*-squashfs-sysupgrade.bin` diretamente pela interface OEM de fábrica (Acer ou Cudy). Faça sempre o desbloqueio inicial para o OpenWrt primeiro.
> 2. **NUNCA** misture layouts de partição (`acer,predator-w6x-stock` só atualiza para `-stock`; nunca para `-ubootmod`).
> 3. **NUNCA** use `sysupgrade -F` (forçar gravação) e **NUNCA** envolva o comando com `nohup`.
> 4. **NUNCA** grave ou substitua o bootloader (U-Boot/BL2/FIP) sem acesso serial UART validado.
> 5. Tenha sempre um **backup** (`sysupgrade -b`) e a imagem oficial do OpenWrt `25.12.7` salva no PC para retorno rápido.

---

## Qual Cenário é o Seu?

| Cenário | Descrição | Ir para |
| :--- | :--- | :---: |
| **Cenário 1** | Roteador **novo de fábrica (OEM)** — Acer Predator Connect W6x (`-stock`) ou Cudy WR3000 v1 (`16 MB`) | [Ir ao Cenário 1](#cenário-1--roteador-novo-de-fábrica-oem--rom-25127-ark7) |
| **Cenário 2** | Roteador **já rodando OpenWrt `25.12.7`** que quer a **ROM completa `25.12.7-ark7`** | [Ir ao Cenário 2](#cenário-2--openwrt-25127--rom-completa-25127-ark7) |
| **Cenário 3** | Roteador com **OpenWrt `25.12.7` oficial (qualquer modelo)** que quer **SÓ o Painel ARK v3.0 + eBPF**, sem trocar o kernel | [Ir ao Cenário 3](#cenário-3--openwrt-25127-oficial--só-o-painel-ark-v30-sem-trocar-o-kernel) |
| **Cenário 4** | **Roteador Secundário / AP Mesh** (`ARK_ROUTER_PROFILE=ap` ou Cudy WR3000 em Modo AP) | [Ir ao Cenário 4](#cenário-4--roteador-secundário--ap-mesh) |
| **Comparativo** | O que funciona no **Kernel Oficial** vs. ganhos exclusivos do **Kernel `ark7`** | [Ver Tabela Comparativa](#o-que-funciona-em-cada-modo-kernel-oficial-vs-rom-25127-ark7) |

---

## Cenário 1 — Roteador Novo de Fábrica (OEM) → ROM `25.12.7-ark7`

O processo sempre tem **3 passos claros**:
1. **Desbloquear o roteador OEM** para o OpenWrt base;
2. **Gravar a ROM `25.12.7-ark7` limpa** (`sysupgrade -n -v`);
3. **Configurar tudo em `http://192.168.1.1`** usando o assistente **Ark - Setup**.

### 1A. Acer Predator Connect W6x (Layout `-stock` — 1 GB RAM / 256 MB NAND)

#### Passo 1 — Desbloqueio Inicial (OEM Acer → OpenWrt `-stock`)
1. Conecte o computador por cabo a uma porta **LAN** do Acer W6x.
2. Siga o procedimento oficial do OpenWrt para o perfil **`acer_predator-w6x-stock`** (instalação inicial via imagem oficial OpenWrt `25.12.7` para layout `-stock`, preservando o bootloader e as partições UBI originais — **sem** converter para `-ubootmod`).
3. Ao finalizar o primeiro boot do OpenWrt, confirme acesso via navegador em `http://192.168.1.1` e via SSH (`ssh root@192.168.1.1`).
4. Confirme o identificador da placa antes de prosseguir:
   ```sh
   ubus call system board | grep board_name
   # Deve retornar exatamente: "board_name": "acer,predator-w6x-stock"
   ```

#### Passo 2 — Gravar a ROM `25.12.7-ark7` Limpa (`sysupgrade -n`)
1. Copie a imagem **`openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin`** e o arquivo **`SHA256SUMS`** para `/tmp` no roteador (ex.: via `scp`):
   ```sh
   scp openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin SHA256SUMS root@192.168.1.1:/tmp/
   ```
2. No SSH do roteador, valide a integridade criptográfica e o teste de compatibilidade antes de gravar:
   ```sh
   cd /tmp
   grep 'acer_predator-w6x-stock-squashfs-sysupgrade.bin' SHA256SUMS | sha256sum -c -
   sysupgrade -T /tmp/openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin
   ```
3. Somente após `OK` nos dois comandos acima, execute a gravação limpa (sem `-F` e sem `nohup`):
   ```sh
   sysupgrade -n -v /tmp/openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin
   ```
4. **Não desligue o roteador da tomada.** Aguarde **60 a 90 segundos** até ele reiniciar com a ROM `25.12.7-ark7`.

#### Passo 3 — Primeiro Acesso (`192.168.1.1` / Ark - Setup)
1. Com o computador em DHCP na porta LAN, abra **`http://192.168.1.1`** (usuário `root`, sem senha no primeiro boot).
2. Defina uma senha forte de administrador em **Sistema → Administração** (ou no aviso inicial do LuCI).
3. Abra o menu **ARK Router → Ark - Setup** e preencha:
   - **Papel do roteador:** *Roteador Principal (Gateway)*;
   - **Internet (WAN):** PPPoE (usuário/senha/VLAN do provedor) ou DHCP/IP estático;
   - **Velocidade do plano (SQM / ARK Shaper v2):** informe ~95% do seu Download e Upload reais (o *overhead* detecta a WAN automaticamente no modo `auto`);
   - **Wi-Fi:** nome da rede (SSID), senha WPA2/WPA3 e país (`BR`).
4. Clique em **Salvar e Aplicar** e finalize rodando o **Ark Doctor** no painel (ou `/usr/sbin/ark-doctor` no SSH) — deve fechar com **0 alertas**.

---

### 1B. Cudy WR3000 v1 (16 MB SPI-NOR / 256 MB RAM — Dual-Role Principal ou AP)

#### Passo 1 — Desbloqueio Inicial (OEM Cudy → OpenWrt)
O painel de fábrica da Cudy rejeita arquivos genéricos do OpenWrt com *"O arquivo está inválido"*. Use o firmware intermediário assinado pela Cudy (`Firmware/cudy_recovery.zip`):

1. Conecte o PC por cabo em uma porta **LAN** (preta) do Cudy WR3000 v1, com IP automático (DHCP).
2. Acesse o painel original da Cudy em **`http://192.168.10.1`** (ou `http://cudy.net`) e conclua o assistente rápido.
3. Extraia o arquivo **`openwrt-mediatek-filogic-cudy_wr3000-v1-sysupgrade.bin`** de dentro do `openwrt-mediatek-filogic-cudy_wr3000-v1-sysupgrade.zip` (incluso no kit `Firmware/cudy_recovery.zip`).
4. No painel da Cudy, vá em **Advanced Settings → System → Firmware**, selecione o `.bin` intermediário assinado e clique em **Update / Upgrade**.
5. Aguarde o reinício (2–3 minutos). O roteador subirá no OpenWrt em **`http://192.168.1.1`**.
   *(Se precisar de recuperação TFTP algum dia, use o `recovery.bin` + `tftpd64` com IP estático `192.168.1.88` segurando RESET por 6–8 s ao ligar.)*
6. Confirme via SSH:
   ```sh
   ubus call system board | grep board_name
   # Deve retornar exatamente: "board_name": "cudy,wr3000-v1"
   ```

#### Passo 2 — Gravar a ROM `25.12.7-ark7` Limpa (`sysupgrade -n`)
1. Copie **`openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin`** e **`SHA256SUMS`** para `/tmp`:
   ```sh
   scp openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin SHA256SUMS root@192.168.1.1:/tmp/
   ```
2. Valide SHA-256 e compatibilidade no SSH do WR3000:
   ```sh
   cd /tmp
   grep 'cudy_wr3000-v1-squashfs-sysupgrade.bin' SHA256SUMS | sha256sum -c -
   sysupgrade -T /tmp/openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin
   ```
3. Grave de forma limpa (sem `-F` e sem `nohup`):
   ```sh
   sysupgrade -n -v /tmp/openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin
   ```
4. Aguarde **60 a 90 segundos** sem desligar a energia.

#### Passo 3 — Primeiro Acesso (`192.168.1.1` / Ark - Setup)
1. Acesse **`http://192.168.1.1`**, crie a senha `root` e abra **ARK Router → Ark - Setup**.
2. Escolha se o WR3000 v1 vai operar como:
   - **Roteador Principal:** ativa SQM/ARK Shaper v2 e ARK Cone v1.0 (`BTF=n`) normalmente;
   - **Modo AP / Satélite Mesh:** coloca `ark-shaper`, `ark-cone` e `miniupnpd` em dormência automática (`0% CPU / 0 RAM`), ativando `bridger` eBPF JIT + `wed_enable=N` + `usteer` (`802.11k/v/r`).
3. Confira no **Ark Doctor** (`0 alertas`) e espaço livre no `/overlay` (`~2,3 MB` livres).

---

## Cenário 2 — OpenWrt `25.12.7` → ROM Completa `25.12.7-ark7`

Para quem **já está rodando OpenWrt `25.12.7`** em um modelo homologado (`acer,predator-w6x-stock` ou `cudy,wr3000-v1`) e quer migrar para o kernel cirúrgico `ark7` com todo o ecossistema ARK v3.0 pré-embutido no `/rom`.

### Passo 1 — Backup e Pré-Check Anti-Brick (`check.sh`)
Antes de baixar ou gravar, salve um backup das suas configurações no seu computador e rode o pré-check somente leitura no roteador:

```sh
# No seu PC (salva backup completo de /etc/config):
ssh root@192.168.1.1 'sysupgrade -b -' > backup-openwrt-$(date +%Y%m%d).tar.gz

# No SSH do roteador (100% somente leitura — valida board_name, layout e kmods):
wget -qO- https://despensativo.github.io/ark-router-kernel/check.sh | sh
```

### Passo 2 — Baixar a ROM, Validar `SHA256SUMS` e Rodar `sysupgrade -T`
Coloque o arquivo `.bin` correto do seu modelo e o `SHA256SUMS` em `/tmp` do roteador e valide ambos:

```sh
cd /tmp

# Exemplo para Acer Predator W6x (-stock):
IMG="openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin"
# (Para Cudy WR3000 v1, use: IMG="openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin")

# 1. Conferir SHA-256 oficial
grep "$IMG" SHA256SUMS | sha256sum -c -

# 2. (Opcional) Conferir também com o check.sh apontando para o arquivo
wget -qO /tmp/ark-check.sh https://despensativo.github.io/ark-router-kernel/check.sh
sh /tmp/ark-check.sh "/tmp/$IMG"

# 3. Teste de integridade e compatibilidade do próprio OpenWrt
sysupgrade -T "/tmp/$IMG"
```

### Passo 3 — Gravar (`sysupgrade -v` mantendo config OU `-n` zerado)
Escolha **uma** das opções abaixo (sem `-F` e sem `nohup`):

- **Manter configurações atuais** (Wi-Fi, PPPoE, DHCP, portas, senhas):
  ```sh
  sysupgrade -v "/tmp/$IMG"
  ```
- **Instalação limpa do zero** (apaga configurações anteriores e inicia no `192.168.1.1` limpo):
  ```sh
  sysupgrade -n -v "/tmp/$IMG"
  ```

Aguarde **60 a 90 segundos** até o roteador reiniciar.

### Passo 4 — Conferência Pós-Boot (1 Minuto)
```sh
uname -a
cat /sys/kernel/ark_caps
cat /usr/share/ark-router/VERSION
df -h /overlay
/usr/sbin/ark-doctor
dmesg | grep -iE "BUG:|Oops:|Call Trace:|panic|taint" || echo "DMESG_CLEAN"
```

> [!TIP]
> **Rollback para OpenWrt Stock em < 2 minutos:** se quiser voltar ao OpenWrt `25.12.7` oficial, basta fazer `sysupgrade -v` com a imagem stock oficial do seu modelo (mantendo configurações). O painel ARK detecta automaticamente o kernel stock sem deixar resíduos.

---

## Cenário 3 — OpenWrt `25.12.7` Oficial → SÓ o Painel ARK v3.0 (Sem Trocar o Kernel)

Ideal para **qualquer roteador** rodando **OpenWrt `25.12.7` oficial** (MediaTek Filogic, Qualcomm, ARM64 genérico, x86_64, Raspberry Pi, NanoPi, MIPS, etc.) que queira o **Painel ARK v3.0** + otimizações + **motores eBPF** mantendo o kernel oficial assinado do OpenWrt.

### Comando Único de Instalação (via SSH como `root`)

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | sh
```

*(Caso queira forçar manualmente o perfil em vez da detecção automática: `ARK_ROUTER_PROFILE=full sh` para roteadores com >= 512 MB RAM e >= 35 MB livres no `/overlay`, ou `ARK_ROUTER_PROFILE=lite sh` para roteadores de 16 MB Flash / 128–256 MB RAM.)*

### O que o `install.sh` v3.0 Faz Automaticamente no OpenWrt `25.12.7` (`apk 3.0.5`)

1. **Pré-check de relógio e TLS:** sincroniza data/hora (NTP/HTTP Date) e garante `ca-bundle` + cliente HTTPS estrito antes de baixar os pacotes.
2. **Seleção segura de perfil e proteção de espaço em Flash:** verifica RAM e espaço livre em `/overlay` e faz backup automático das configurações atuais em `/tmp`.
3. **Atualização limpa do índice RAM (`apk update`):** evita falhas falsas no primeiro boot do OpenWrt `25.12.7`.
4. **Proteção anti-sequestro do `mwan3` (`apk 3.0.5`):** no perfil `full`, pré-instala e desabilita imediatamente o serviço `mwan3` antes do `luci-app-mwan3`, impedindo que o hook de instalação derrube o link durante o download.
5. **Dependências oficiais assinadas do OpenWrt:** puxa automaticamente do repositório oficial do seu OpenWrt `25.12.7` os módulos de kernel assinados **`kmod-sched`**, **`kmod-sched-bpf`**, **`kmod-sched-cake`**, **`kmod-ifb`**, **`tc-full`** e **`sqm-scripts`**.
6. **Instalação automática dos motores eBPF em ARM64 (`ark-ebpf-engines-aarch64.apk`):**
   - Em roteadores **64-bit ARM (`aarch64`)** com **kernel `>= 6.6`** (perfis `lite` e `full`), o instalador baixa e instala automaticamente o pacote complementar **`ark-ebpf-engines-aarch64.apk`**, trazendo **`/usr/sbin/ark-shaperd`** (**ARK Shaper v2**) e **`/usr/sbin/ark-coned`** (**ARK Cone v1.0**, compatível com `BTF=n`).
   - Em roteadores 32-bit ou não-ARM64 (`x86_64`, `mips`, `armv7`), esse pacote complementar é pulado com segurança e o painel opera perfeitamente com **CAKE** e **HFSC + FQ-CoDel Turbo**.
   - Caso queira pular explicitamente os motores eBPF: execute com `ARK_SKIP_EBPF_ENGINES=1`.
7. **Ajustes imediatos de pós-instalação:** aplica `uhttpd` turbo (`max_requests=16`, `http_keepalive=20`), gera os defaults seguros de `ark_shaper` e `ark_cone` (*fail-closed* — desativados até você informar a velocidade do seu plano no painel ou **Ark - Setup**, sem nunca limitar uma conexão de 1G/2.5G por acidente) e reinicia `rpcd` e `uhttpd` preservando todas as suas configurações existentes.

Ao terminar, basta recarregar o LuCI (`Ctrl+Shift+R`) em `http://<IP-DO-ROTEADOR>/` e abrir **ARK Router**.

---

## Cenário 4 — Roteador Secundário / AP Mesh

Um Access Point / Satélite Mesh **não** precisa rodar SQM, NAT Full-Cone, Multi-WAN nem firewall de borda — esses serviços devem ficar desligados para economizar RAM, Flash e CPU. Há dois caminhos homologados:

### Opção 4A — Qualquer Roteador com OpenWrt `25.12.7` Oficial (Perfil AP Enxuto)

Conecte-se via SSH no roteador secundário e execute:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_PROFILE=ap sh
```

- Instala **`luci-app-ark-router-ap`** (sem `mwan3`, sem `zerotier`, sem `owut`, sem baixar `ark-ebpf-engines-aarch64.apk`).
- Desativa automaticamente daemons de roteador principal (`ark-shaper`, `ark-cone`, `ark-firewall-guard`, `ark-pppoe-early`, `ark-zerotier-ram`).
- Aplica `uhttpd` turbo e todas as otimizações de Wi-Fi (`AQL`, `usteer` 802.11k/v/r, `tx_burst`, `MU-EDCA`).

### Opção 4B — Cudy WR3000 v1 com a ROM `25.12.7-ark7-wr3000` em Modo AP

1. Siga o [Cenário 1B](#1b-cudy-wr3000-v1-16-mb-spi-nor--256-mb-ram--dual-role-principal-ou-ap) (ou [Cenário 2](#cenário-2--openwrt-25127--rom-completa-25127-ark7)) gravando `openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin`.
2. No primeiro acesso em `http://192.168.1.1`, abra **ARK Router → Ark - Setup** e selecione **Modo AP / Satélite Mesh**:
   - Defina um IP estático fora do pool DHCP do roteador principal (ex.: se o principal é `192.168.1.1`, use `192.168.1.2`);
   - Informe o gateway/DNS apontando para o roteador principal;
   - Configure o mesmo SSID, senha e `mobility_domain` para roaming **802.11k/v/r (`usteer`)**.
3. A ROM `wr3000` coloca automaticamente `ark-shaper`, `ark-cone` e `miniupnpd` em **dormência total (`0% CPU / 0 RAM`)**, entrega **`~2,3 MB` livres no `/overlay`** e ainda garante o conjunto **`mt76 -r5` + firmware Wi-Fi `20260515` + `wed_enable=N` + `bridger` eBPF JIT** (eliminando o gargalo `WED WO RRO` de upload Wi-Fi no `MT7981B`).

---

## O Que Funciona em Cada Modo (Kernel Oficial vs. ROM `25.12.7-ark7`)

| Recurso / Benefício | OpenWrt `25.12.7` Oficial + Painel ARK v3.0 (`install.sh`) | ROM Completa `25.12.7-ark7` (W6x / WR3000) | Modo AP / Satélite (`-ap` ou WR3000 AP) |
| :--- | :---: | :---: | :---: |
| **Painel ARK UI v3 Turbo** (`ucode` fast-path, 5 abas mobile-first, PT-BR/EN/ES, `Ark Doctor`, `Ark Setup`) | ✅ Completo | ✅ Completo (no `/rom`) | ✅ Completo (visão AP) |
| **SQM `CAKE` + `HFSC + FQ-CoDel Turbo`** (controle de bufferbloat tradicional) | ✅ Completo | ✅ Completo + Acelerado | ➖ Dormência (`0%` CPU) |
| **ARK Shaper v2 (eBPF EDT + Rust `#![no_std]`, Swarm Shield, Hybrid Autorate)** | ✅ Em ARM64 (`kernel >= 6.6` via `ark-ebpf-engines-aarch64.apk` + `kmod-sched-bpf` oficial) | ✅ Embutido no `/rom` | ➖ Dormência (`0%` CPU) |
| **ARK Cone v1.0 (Full-Cone NAT eBPF + Anti-Port-Sweep, `BTF=n`)** | ✅ Em ARM64 (`kernel >= 6.6` via `ark-ebpf-engines-aarch64.apk`) | ✅ Embutido no `/rom` | ➖ Dormência (`0%` CPU) |
| **DNS Turbo / Dual-DoH, UPnP Seguro, ZRAM, WireGuard, AdGuard Home (`Full`)** | ✅ Completo | ✅ Completo | ✅ Wi-Fi / `usteer` / DNS local |
| **PPPoE Multi-Core Lockless (`4Q` auto CPU-scaling + `direct_xmit`)** | ❌ Limitado a 1 fila/núcleo no kernel stock | ✅ **Exclusivo `ark7`** (quebra gargalo CPU0 em Fibra 500M–2G+) | ➖ Não aplicável (L2) |
| **`cake_mq` Multi-Núcleo + SFO pós-`ifb` + `timer_slack` cacheado (`701-08..10`)** | ❌ `CAKE` single-queue no kernel stock | ✅ **Exclusivo `ark7`** (0% bypass do SQM, `-77%` `arch_timer`) | ➖ Não aplicável (L2) |
| **`mtk_eth_soc` DSA BQL automático (`16K..640K`) + `dsa_qtx_margin_pct=96` + `dsa_gro=1`** | ❌ Kernel stock sem BQL/guard DSA Filogic | ✅ **Exclusivo `ark7`** (`-99,5%` `drop_overmemory`, `0` `RxPause`) | ✅ `dsa_gro=1` + `rx_dim_max_us=0` (ROM WR3000) |
| **Kernel `HZ=250` + `PREEMPT_VOLUNTARY=y` + fix `spi-mt65xx`** | ❌ Stock usa `HZ=100` (`budget >= 20 ms`) | ✅ **Exclusivo `ark7`** (`budget 8 ms`, zero erro SPI1) | ✅ Na ROM WR3000 `ark7` |
| **Wi-Fi `mt76 -r5` (14 patches) + firmware `20260515` + `bridger` eBPF JIT (`wed_enable=N`)** | ❌ Driver/firmware stock da release | ✅ **Exclusivo `ark7`** (roaming limpo, Wi-Fi 6 A+) | ✅ Na ROM WR3000 `ark7` |
| **Feed `kmods` oficial OpenWrt sem restrição de `vermagic`** | ✅ 100% feed oficial OpenWrt | ✅ Feed assinado ECDSA `ark7` + userspace oficial | ✅ Feed oficial (ou ECDSA na ROM WR3000) |
| **Blindagem Anti-Downgrade (`Kernel OTA`) & `/rom` otimizado** | ✅ Proteção no painel | ✅ Embutido no `/rom` (`~46 MB` W6x / `~2,3 MB` WR3000 livres) | ✅ Leve em 16 MB Flash |

---

## Verificação Rápida Pós-Instalação (Todos os Cenários)

Execute via SSH para confirmar que o sistema está saudável:

```sh
# 1. Versão instalada e saúde geral (esperado: 0 alertas)
cat /usr/share/ark-router/VERSION
/usr/sbin/ark-doctor

# 2. Espaço livre no /overlay
df -h /overlay

# 3. Em roteador principal ARM64 (kernel >= 6.6): conferir motores eBPF instalados
ls -lh /usr/sbin/ark-shaperd /usr/sbin/ark-coned 2>/dev/null || echo "eBPF engines nao aplicaveis neste perfil/arquitetura"

# 4. Na ROM ark7: conferir contrato de kernel ativo
[ -r /sys/kernel/ark_caps ] && cat /sys/kernel/ark_caps || echo "Rodando sobre kernel oficial OpenWrt"
```
