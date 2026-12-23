'use strict';
'require view';
'require fs';
'require ui';
'require poll';

var CTL_BIN = '/usr/sbin/ark-shaper-ui-ctl';
var ASSET_VER = '2.2.0';

var _ARK_LANG = 'pt-br';
var I18N_DICT = {
	en: {"Gamer e Chamadas": "Gaming & Calls", "Menor Ping": "Lowest Ping", "Meta 2,5 ms | Teto 12 ms | TX 20 µs": "Target 2.5 ms | Cap 12 ms | TX 20 µs", "Freia uploads pesados bem cedo para manter o ping travado em +0/+1 ms em jogos competitivos e reuniões de vídeo.": "Throttles heavy uploads early to keep ping locked at +0/+1 ms in competitive games and video calls.", "Equilibrado": "Balanced", "Recomendado": "Recommended", "Meta 5,0 ms | Teto 25 ms | TX 25 µs": "Target 5.0 ms | Cap 25 ms | TX 25 µs", "Ponto ideal para casa ou escritório: entrega a velocidade cheia da fibra com fila curta e zero engasgos.": "Sweet spot for home or office: full fiber speed with short queues and zero stutter.", "Velocidade Máxima": "Max Speed", "Nuvem e Backups": "Cloud & Backups", "Meta 8,0 ms | Teto 35 ms | TX 40 µs": "Target 8.0 ms | Cap 35 ms | TX 40 µs", "Deixa a fila respirar um pouco mais para espremer o máximo de velocidade em backups pesados e envios longos.": "Allows slightly deeper queues to squeeze maximum throughput on heavy backups and uploads.", "Personalizado": "Custom", "Manual": "Manual", "Ajuste livre de cada controle": "Free control over every parameter", "Selecionado automaticamente quando você escolhe valores próprios nos campos abaixo.": "Selected automatically when you set custom values in the fields below.", "Informar velocidade manual (campos abaixo)": "Enter manual speed (fields below)", "300 / 150 Mbps (320 / 160 brutos)": "300 / 150 Mbps (320 / 160 raw)", "500 / 250 Mbps (535 / 270 brutos)": "500 / 250 Mbps (535 / 270 raw)", "600 / 300 Mbps (640 / 325 brutos)": "600 / 300 Mbps (640 / 325 raw)", "Fibra 800 / 700 Calibrado (855 / 775 brutos - Atual)": "Fiber 800 / 700 Calibrated (855 / 775 raw - Current)", "Fibra 800 / 690 Ultra-Estável (800 / 690 brutos)": "Fiber 800 / 690 Ultra-Stable (800 / 690 raw)", "1 Giga / 500 Mega (940 / 535 brutos)": "1 Gig / 500 Mbps (940 / 535 raw)", "2.5 Giga / 1.25 Giga (2400 / 1200 brutos)": "2.5 Gig / 1.25 Gig (2400 / 1200 raw)", "5 Giga / 2.5 Giga (4800 / 2400 brutos)": "5 Gig / 2.5 Gig (4800 / 2400 raw)", "10 Giga / 5 Giga (9600 / 4800 brutos)": "10 Gig / 5 Gig (9600 / 4800 raw)", "Automático pela WAN (PPPoE=44B / Fibra DHCP=36B / VLAN=22B / Cabo=18B)": "Auto from WAN (PPPoE=44B / Fiber DHCP=36B / VLAN=22B / Cable=18B)", "44 bytes: Fibra Óptica PPPoE GPON (Recomendado Brasil)": "44 bytes: GPON Fiber PPPoE (Recommended)", "36 bytes: Fibra Óptica DHCP / IP Direto (sem PPPoE)": "36 bytes: Fiber DHCP / Direct IP (no PPPoE)", "26 bytes: Ethernet PPPoE (Cabo / Rádio)": "26 bytes: Ethernet PPPoE (Cable / WISP)", "18 bytes: Ethernet Pura / Cabo DOCSIS": "18 bytes: Pure Ethernet / DOCSIS Cable", "0 bytes: Sem desconto extra de cabeçalho": "0 bytes: No extra framing overhead", "2,0 ms: Competitivo Extremo (eSports)": "2.0 ms: Extreme Competitive (eSports)", "2,5 ms: Gamer e Videochamadas": "2.5 ms: Gaming & Video Calls", "3,0 ms: Ultra-Responsivo": "3.0 ms: Ultra-Responsive", "5,0 ms: Equilibrado (Recomendado)": "5.0 ms: Balanced (Recommended)", "8,0 ms: Uploads Longos / Nuvem": "8.0 ms: Long Uploads / Cloud", "15,0 ms: Link Distante / Satélite": "15.0 ms: High-Latency / Satellite", "12,0 ms: Corte Rápido Anti-Pico (Gamer)": "12.0 ms: Fast Anti-Spike Cut (Gaming)", "15,0 ms: Firme contra rajadas": "15.0 ms: Firm against bursts", "25,0 ms: Equilibrado (Recomendado)": "25.0 ms: Balanced (Recommended)", "35,0 ms: Tolerante a rajadas grandes": "35.0 ms: Tolerant of large bursts", "60,0 ms: Rádio / 4G / 5G / Wi-Fi WAN": "60.0 ms: WISP / 4G / 5G / Wi-Fi WAN", "Automático por velocidade (16 KB até 1.2G | 32 KB em 2.5G | 64 KB em 5G+)": "Auto by speed (16 KB up to 1.2G | 32 KB at 2.5G | 64 KB at 5G+)", "8192 B (8 KB): Links abaixo de 200 Mbps": "8192 B (8 KB): Links below 200 Mbps", "16384 B (16 KB): Fibra até 1 Giga": "16384 B (16 KB): Fiber up to 1 Gig", "32768 B (32 KB): Fibra Multi-Gigabit 2.5G": "32768 B (32 KB): Multi-Gigabit 2.5G Fiber", "65536 B (64 KB): Links 5G e 10G": "65536 B (64 KB): 5G and 10G Links", "1600 bytes: Quadro completo / Full-MTU (Recomendado)": "1600 bytes: Full-MTU frame (Recommended)", "600 bytes: Apenas pacotes médios e pequenos": "600 bytes: Medium & small packets only", "300 bytes: Somente pings, DNS e voz pura": "300 bytes: Pings, DNS & pure voice only", "96%: Recomendado (evita gargalo 2.5G -> 1G com perda zero)": "96%: Recommended (avoids 2.5G -> 1G drop bottleneck)", "94%: Conservador (folga extra para switches cheios)": "94%: Conservative (extra headroom for busy switches)", "98%: Agressivo (teto mais próximo de 1000 Mbps)": "98%: Aggressive (closer to 1000 Mbps ceiling)", "0%: Desativado (padrão de fábrica sem limite no switch)": "0%: Disabled (stock switch without rate cap)", "Automático por porta (64 KB em 1G | 160 KB em 2.5G | 640 KB em 10G - Recomendado)": "Auto per port (64 KB at 1G | 160 KB at 2.5G | 640 KB at 10G - Recommended)", "Fixo 32 KB: Fila ultra-curta": "Fixed 32 KB: Ultra-short queue", "Fixo 64 KB: Ideal para portas 1 Giga": "Fixed 64 KB: Ideal for 1 Gig ports", "Fixo 160 KB: Ideal para portas 2.5 Giga": "Fixed 160 KB: Ideal for 2.5 Gig ports", "Desativado (limite padrão do Linux)": "Disabled (default Linux limit)", "25 µs: Baixa latência equilibrada (Recomendado)": "25 µs: Balanced low latency (Recommended)", "15 µs: Resposta ultra-rápida (Gamer)": "15 µs: Ultra-fast response (Gaming)", "50 µs: Economia extra de CPU": "50 µs: Extra CPU savings", "0 µs: Padrão de fábrica do driver MediaTek": "0 µs: Stock MediaTek driver default", "100 ms: Reação rápida (10 leituras/seg)": "100 ms: Fast reaction (10 samples/sec)", "200 ms: Equilibrado (5 leituras/seg - Recomendado)": "200 ms: Balanced (5 samples/sec - Recommended)", "500 ms: Suave (2 leituras/seg)": "500 ms: Smooth (2 samples/sec)", "Informar valor manual...": "Enter manual value...", "Carregando...": "Loading...", "Atualizar leitura": "Refresh telemetry", "Painel visual de controle de latência, prioridade de tráfego e aceleração multi-core. Escolha opções prontas ou informe valores manuais: as mudanças são aplicadas ao vivo sem desconectar a internet.": "Visual control panel for latency, traffic priority, and multi-core acceleration. Pick presets or enter manual values: changes apply live without dropping your connection.", "Telemetria em Tempo Real": "Real-Time Telemetry", "Leitura direta do motor eBPF no kernel a cada 2,5 segundos. Mostra quanto tempo real os pacotes esperam na fila de upload e se o switch está livre de engasgos.": "Direct readout from the kernel eBPF engine every 2.5 seconds. Shows actual upload queue delay and whether the switch is free of congestion.", "Atraso Médio da Fila (Upload)": "Avg Queue Delay (Upload)", "Pacotes VIP Acelerados": "Accelerated VIP Packets", "Pausas no Switch (Hardware)": "Switch Pause Frames (HW)", "Distribuição do Tempo de Espera dos Pacotes Enviados": "Upload Packet Wait-Time Distribution", "Distribuição percentual do atraso na fila": "Percentage distribution of queue delay", "1. Perfil Rápido de Comportamento": "1. Quick Behavior Profile", "Clique em um perfil pronto para preencher automaticamente os tempos em ms e prioridades. Depois você ainda pode alterar qualquer campo manualmente.": "Click a preset profile to auto-fill millisecond targets and priorities. You can still tweak any field manually afterwards.", "2. Velocidade da Fibra e Motor de Fila": "2. Line Speed & Queue Engine", "Defina o limite que mantém o controle da fila dentro do seu roteador (e não no equipamento da operadora). Você pode escolher um plano pronto ou digitar a velocidade manual.": "Set the limit that keeps queue control inside your router (not the ISP modem). Choose a preset plan or enter speeds manually.", "Atalho de Plano (Predefinido ou Manual)": "Plan Shortcut (Preset or Manual)", "0,1 Mbps até 100 Gbps": "0.1 Mbps to 100 Gbps", "O que faz: ": "What it does: ", "Quando baixar: ": "When to lower: ", "Download Bruto (Mbps)": "Gross Download (Mbps)", "Upload Bruto (Mbps)": "Gross Upload (Mbps)", "Compensar cabeçalho (+7,5% DL / +9,5% UL)": "Compensate overhead (+7.5% DL / +9.5% UL)", "Cabeçalho da Operadora (Overhead)": "ISP Framing Overhead", "bytes (-64 a 256)": "bytes (-64 to 256)", "Motor de Upload": "Upload Engine", "Troca ao vivo": "Live switch", "ARK Shaper v2 (eBPF + Rust 4 Pistas - Menor CPU e Anti-Torrent - Recomendado)": "ARK Shaper v2 (eBPF + Rust 4-Lane - Lower CPU & Anti-Torrent - Recommended)", "CAKE Multi-Fila (4 Pistas Clássico no Upload e Download)": "CAKE Multi-Queue (Classic 4-Lane on Upload & Download)", "3. Controle de Latência (ms) e Prioridades do ARK Shaper": "3. Latency Control (ms) & ARK Shaper Priorities", "Ajustes ao vivo do motor eBPF. Qualquer mudança aqui entra em vigor em 1 microssegundo no roteador, sem derrubar chamadas ou uploads em andamento.": "Live eBPF engine controls. Every change takes effect in 1 microsecond without dropping active calls or uploads.", "Meta de Ping da Fila (target_ms)": "Queue Ping Target (target_ms)", "Teto Corta-Pico de Emergência (max_ms)": "Emergency Spike Cap (max_ms)", "Tamanho Máximo na Via Expressa VIP": "Max VIP Express-Lane Packet Size", "Tamanho do Vagão de Pacotes (GSO)": "Packet Batch Size (GSO)", "Via Expressa VIP (Sparse Boost)": "VIP Express Lane (Sparse Boost)", "Escudo Anti-Torrent e Enxame (Swarm Shield)": "Anti-Torrent Swarm Shield", "Freio Suave sem Perda (ECN)": "Lossless Soft Brake (ECN)", "4. Aceleração Multi-Core e Switch Multi-Gigabit (Kernel ark7)": "4. Multi-Core & Multi-Gigabit Switch Acceleration (ark7 Kernel)", "Controles exclusivos compilados dentro do seu kernel novo: distribuição de upload nos 4 núcleos e proteção de hardware do switch MediaTek (10M até 10G).": "Exclusive controls built into your custom kernel: 4-core upload distribution and MediaTek switch hardware protection (10M to 10G).", "Pistas de Upload PPPoE (Filas TX)": "PPPoE Upload Lanes (TX Queues)", "Alterar reconecta WAN (~5s)": "Changing reconnects WAN (~5s)", "4 Pistas: Distribui o upload nos 4 núcleos da CPU (Recomendado)": "4 Lanes: Spreads upload across 4 CPU cores (Recommended)", "2 Pistas: Divide em 2 núcleos": "2 Lanes: Splits across 2 cores", "1 Pista: Padrão antigo do OpenWrt (concentra tudo no Núcleo 0)": "1 Lane: Legacy OpenWrt default (everything on Core 0)", "Caminho Direto PPPoE sem Trava (Lockless Fast-Path)": "Lockless PPPoE Fast-Path", "Margem Anti-Gargalo do Switch (2.5G -> 1G / Multi-Gig)": "Switch Anti-Bottleneck Margin (2.5G -> 1G / Multi-Gig)", "Limite de Fila da Placa de Rede (Switch BQL)": "NIC Queue Limit (Switch BQL)", "Tempo de Resposta de Interrupção TX (tx_dim_max_us)": "TX Interrupt Coalescing Cap (tx_dim_max_us)", "5. Piloto Automático de Banda (Autorate - Opcional)": "5. Automatic Bandwidth Pilot (Autorate - Optional)", "Sobe e desce automaticamente o limite de upload conforme a folga real da conexão. Ideal para links que mudam de velocidade ao longo do dia.": "Automatically raises and lowers the upload limit based on live headroom. Ideal for variable links throughout the day.", "Ativar Piloto Automático de Velocidade (Autorate)": "Enable Automatic Speed Pilot (Autorate)", "Upload Mínimo Garantido (Mbps)": "Guaranteed Minimum Upload (Mbps)", "Upload Base de Repouso (Mbps)": "Idle Baseline Upload (Mbps)", "Upload Máximo de Teto (Mbps)": "Maximum Upload Ceiling (Mbps)", "Intervalo de Leitura do Autorate": "Autorate Polling Interval", "Restaurar Recomendado": "Restore Recommended", "Descartar": "Discard", "Salvar e Aplicar Ao Vivo (Sem Queda)": "Save & Apply Live (Zero Drop)", "Configuração sincronizada com o roteador.": "Settings synchronized with router.", "Todos os parâmetros estão sincronizados e ativos no roteador.": "All parameters are synchronized and active on the router.", "Existem alterações pendentes. Aplicar agora atualiza ao vivo sem derrubar sua conexão.": "Pending changes detected. Applying updates live without dropping your connection.", "Telemetria atualizada com sucesso.": "Telemetry refreshed successfully.", "Valores recomendados preenchidos no formulário. Clique em \"Salvar e Aplicar Ao Vivo\" para ativar.": "Recommended values loaded into the form. Click \"Save & Apply Live\" to activate.", "Taxa bruta estimada aplicada nos campos (compensação de cabeçalho PPPoE/TCP). Clique em \"Salvar e Aplicar\" para ativar.": "Estimated gross rate applied (PPPoE/TCP framing compensation). Click \"Save & Apply\" to activate.", "Aplicando ao vivo...": "Applying live...", "Aplicando e reconectando...": "Applying & reconnecting...", "Configuração salva e aplicada ao vivo com zero queda de conexão!": "Settings saved and applied live with zero connection drop!", "Configuração salva e PPPoE reconectado com as novas pistas.": "Settings saved and PPPoE reconnected with the new lanes.", "Corrija os campos destacados em vermelho antes de aplicar.": "Fix the highlighted fields before applying.", "Cancelar": "Cancel", "Confirmar e Reconectar PPPoE": "Confirm & Reconnect PPPoE", "Reconectar PPPoE para alterar pistas?": "Reconnect PPPoE to change lanes?", "preenche rapidamente os campos de Download e Upload abaixo. O controle atua na taxa bruta do cabo (com cabeçalhos); por isso, para bater ~800/700 Mbps reais em testes, a taxa bruta costuma ficar entre 855/775 Mbps.": "quickly fills the Download and Upload fields below. Shaping works on gross wire rate (including headers); to hit ~800/700 Mbps real, gross rate is typically around 855/775 Mbps.", "se o ping subir durante downloads pesados, reduza 15 a 30 Mbps para ficar abaixo do teto real da operadora.": "if ping rises during heavy downloads, reduce by 15 to 30 Mbps to stay below your ISP's real ceiling.", "se o ping oscilar durante envios para a nuvem (Drive, YouTube, backup), reduza 15 a 25 Mbps.": "if ping fluctuates during cloud uploads (Drive, YouTube, backups), reduce by 15 to 25 Mbps.", "Dica: se você digitou sua velocidade real desejada (ex: 800 / 700), clique ao lado uma vez para converter para taxa bruta com cabeçalho.": "Tip: if you typed your desired real speed (e.g. 800 / 700), click beside it once to convert to gross rate with framing overhead.", "No modo Automático, lê o tipo da WAN (PPPoE, Fibra DHCP, VLAN ou Cabo) e ajusta sozinho os bytes de cabeçalho no upload e download quando a WAN muda.": "In Auto mode, reads your WAN type (PPPoE, Fiber DHCP, VLAN or Cable) and automatically adjusts framing overhead on upload and download whenever WAN changes.", "Auto WAN ativo:": "Auto WAN active:", "define quanto tempo de fila um upload pesado pode acumular antes do motor pisar no freio. Menor (2,5–3 ms): ping +0/+1 ms. Maior (5–8 ms): mais folga para arquivos grandes.": "sets how much queue delay a heavy upload can build before the shaper brakes. Lower (2.5–3 ms): ping +0/+1 ms. Higher (5–8 ms): extra headroom for large transfers.", "é o limite máximo que um pacote pesado pode esperar na fila antes do descarte imediato para evitar picos de ping. Recomendado: 25 ms (ou 12 ms no Gamer).": "maximum time a bulk packet may wait in queue before being dropped to prevent ping spikes. Recommended: 25 ms (or 12 ms for Gaming).", "define até qual tamanho de pacote um aplicativo leve (jogos, voz, cliques) pode usar a faixa VIP sem fila. 1600 bytes protege quadros inteiros.": "sets the max packet size eligible for the zero-queue VIP lane. 1600 bytes protects full-MTU frames for calls and tests.", "controla o tamanho máximo de cada bloco enviado pelo kernel. Automático usa 16 KB até 1.2G, 32 KB em 2.5G e 64 KB em 5G/10G.": "controls the max packet batch sent by the kernel. Auto uses 16 KB up to 1.2G, 32 KB at 2.5G and 64 KB at 5G/10G.", "identifica tráfego interativo leve (jogos online, WhatsApp/Zoom, DNS, abertura de páginas) e faz esses pacotes passarem imediatamente na frente de uploads pesados.": "identifies light interactive traffic (online games, voice/video calls, DNS, browsing) and lets it jump straight ahead of heavy uploads.", "detecta programas que abrem dezenas de conexões simultâneas pela mesma porta (BitTorrent, uTP, DHT, P2P) e rebaixa automaticamente para a fila de fundo, sem travar quem joga ou trabalha.": "detects apps opening dozens of simultaneous connections on the same port (BitTorrent, uTP, DHT, P2P) and demotes them to background without affecting games or calls.", "marca um aviso no pacote pedindo ao aplicativo para reduzir o ritmo suavemente antes de descartar dados. Reduz retransmissões em navegadores e servidores modernos.": "marks a congestion hint asking modern apps to slow down smoothly before dropping packets, reducing retransmissions.", "cria múltiplas pistas paralelas na discagem PPPoE para impedir que o Núcleo 0 bata 100% no upload. Alterar o número de pistas pede confirmação pois reconecta o PPPoE por alguns segundos.": "creates multiple parallel PPPoE transmit lanes to prevent Core 0 from hitting 100% on upload. Changing lane count asks confirmation since it reconnects PPPoE briefly.", "permite que os 4 núcleos enviem pacotes PPPoE ao mesmo tempo sem esperar na mesma fila interna de trava do Linux. Reduz drasticamente o uso do Núcleo 0.": "allows all 4 CPU cores to transmit PPPoE packets simultaneously without waiting on Linux's single global lock, drastically cutting Core 0 load.", "impede que o chip principal (2.5 Gbps interno) empurre rajadas mais rápidas do que as portas LAN de 1 Gbps conseguem escoar, eliminando quadros de pausa (RxPause) e picos no teste combinado. Escala automaticamente para portas 10M, 100M, 1G, 2.5G, 5G e 10G.": "prevents the internal 2.5 Gbps conduit from bursting faster than 1 Gbps LAN ports can drain, eliminating RxPause frames and spikes. Scales automatically for 10M–10G ports.", "trava o tamanho máximo de dados acumulados no hardware antes do switch. Em Automático, o kernel escolhe 64 KB para porta 1G, 160 KB para 2.5G, 320 KB para 5G e 640 KB para 10G.": "caps hardware-buffered bytes ahead of the switch. Auto selects 64 KB for 1G, 160 KB for 2.5G, 320 KB for 5G, and 640 KB for 10G.", "limita quanto tempo a placa de rede espera antes de avisar a CPU que concluiu um envio. Valores baixos (25 µs) deixam o jitter mais estável; 0 volta ao atraso dinâmico de fábrica.": "limits how long the NIC waits before raising a TX completion IRQ. Low values (25 µs) stabilize jitter; 0 restores stock dynamic coalescing.", "mantenha desligado em fibra óptica estável. Ative apenas se a sua internet oscila muito ao longo do dia (4G/5G, Starlink, rádio ou operadora congestionada à noite).": "keep disabled on stable fiber. Enable only if your link speed varies significantly throughout the day (4G/5G, Starlink, WISP, or evening congestion).", "Piso mínimo que o piloto automático nunca reduz abaixo, mesmo em horários de pico.": "Minimum floor Autorate will never go below, even during peak congestion.", "Velocidade para a qual o motor retorna suavemente quando a rede fica ociosa.": "Speed the engine smoothly returns to when the link goes idle.", "Limite máximo que o piloto automático tenta alcançar quando a fibra está totalmente livre.": "Maximum ceiling Autorate probes up to when the link is completely clear.", "de quanto em quanto tempo o piloto automático mede o atraso da fila para decidir se aumenta ou reduz o limite de upload.": "how often Autorate measures queue delay to decide whether to raise or lower the upload limit.", "Shaper Inativo": "Shaper Inactive", "CAKE Multi-Fila 4Q Ativo": "CAKE Multi-Queue 4Q Active", "Desligado": "Off", "Mude para ARK Shaper v2 para telemetria detalhada em microssegundos.": "Switch to ARK Shaper v2 for detailed microsecond telemetry.", "Ativo no motor ARK Shaper v2": "Active on ARK Shaper v2 engine", "Padrão": "Default", "0 Pausas": "0 Pauses", "Pausas": "Pauses", "Pistas": "Lanes", "Rápidos": "Fast", "Lentos": "Slow", "Desde o boot": "Since boot", "Fila agora": "Queue now", "Meta": "Target", "Teto": "Cap", "Enxames Torrent contidos": "Torrent swarms contained", "pacotes enviados": "packets sent", "enviados": "sent", "pacotes": "packets", "1 a 5 ms": "1 to 5 ms", "ARK Shaper v2 Ativo": "ARK Shaper v2 Active", "Ativo": "Active", "5 a 15 ms": "5 to 15 ms", "1 a 5 ms: --%": "1 to 5 ms: --%", "5 a 15 ms: --%": "5 to 15 ms: --%", "Pista": "Lane", "Pausa": "Pause", "pppoe-wan 4 Pistas": "pppoe-wan 4 Lanes", "Fila atual: -- ms": "Queue now: -- ms", "Enxames Torrent contidos: --": "Torrent swarms contained: --", "Caminho direto lockless: --": "Lockless fast-path: --", "Limite BQL da porta: --": "Port BQL limit: --", "-- pacotes enviados": "-- packets sent", "ARK Shaper v2 bloqueado — dependências ausentes:": "ARK Shaper v2 locked — missing dependencies:"},
	es: {"Gamer e Chamadas": "Juegos y Llamadas", "Menor Ping": "Menor Ping", "Meta 2,5 ms | Teto 12 ms | TX 20 µs": "Meta 2,5 ms | Límite 12 ms | TX 20 µs", "Freia uploads pesados bem cedo para manter o ping travado em +0/+1 ms em jogos competitivos e reuniões de vídeo.": "Frena subidas pesadas temprano para mantener el ping en +0/+1 ms en juegos competitivos y videollamadas.", "Equilibrado": "Equilibrado", "Recomendado": "Recomendado", "Meta 5,0 ms | Teto 25 ms | TX 25 µs": "Meta 5,0 ms | Límite 25 ms | TX 25 µs", "Ponto ideal para casa ou escritório: entrega a velocidade cheia da fibra com fila curta e zero engasgos.": "Punto ideal para hogar u oficina: velocidad completa de fibra con cola corta y sin tirones.", "Velocidade Máxima": "Velocidad Máxima", "Nuvem e Backups": "Nube y Copias", "Meta 8,0 ms | Teto 35 ms | TX 40 µs": "Meta 8,0 ms | Límite 35 ms | TX 40 µs", "Deixa a fila respirar um pouco mais para espremer o máximo de velocidade em backups pesados e envios longos.": "Permite un poco más de cola para exprimir el máximo rendimiento en copias y subidas pesadas.", "Personalizado": "Personalizado", "Manual": "Manual", "Ajuste livre de cada controle": "Ajuste libre de cada control", "Selecionado automaticamente quando você escolhe valores próprios nos campos abaixo.": "Seleccionado automáticamente al elegir valores propios en los campos inferiores.", "Informar velocidade manual (campos abaixo)": "Introducir velocidad manual (campos abajo)", "300 / 150 Mbps (320 / 160 brutos)": "300 / 150 Mbps (320 / 160 brutos)", "500 / 250 Mbps (535 / 270 brutos)": "500 / 250 Mbps (535 / 270 brutos)", "600 / 300 Mbps (640 / 325 brutos)": "600 / 300 Mbps (640 / 325 brutos)", "Fibra 800 / 700 Calibrado (855 / 775 brutos - Atual)": "Fibra 800 / 700 Calibrada (855 / 775 brutos - Actual)", "Fibra 800 / 690 Ultra-Estável (800 / 690 brutos)": "Fibra 800 / 690 Ultra-Estable (800 / 690 brutos)", "1 Giga / 500 Mega (940 / 535 brutos)": "1 Giga / 500 Mega (940 / 535 brutos)", "2.5 Giga / 1.25 Giga (2400 / 1200 brutos)": "2.5 Giga / 1.25 Giga (2400 / 1200 brutos)", "5 Giga / 2.5 Giga (4800 / 2400 brutos)": "5 Giga / 2.5 Giga (4800 / 2400 brutos)", "10 Giga / 5 Giga (9600 / 4800 brutos)": "10 Giga / 5 Giga (9600 / 4800 brutos)", "Automático pela WAN (PPPoE=44B / Fibra DHCP=36B / VLAN=22B / Cabo=18B)": "Automático según WAN (PPPoE=44B / Fibra DHCP=36B / VLAN=22B / Cable=18B)", "44 bytes: Fibra Óptica PPPoE GPON (Recomendado Brasil)": "44 bytes: Fibra Óptica PPPoE GPON (Recomendado)", "36 bytes: Fibra Óptica DHCP / IP Direto (sem PPPoE)": "36 bytes: Fibra Óptica DHCP / IP Directa (sin PPPoE)", "26 bytes: Ethernet PPPoE (Cabo / Rádio)": "26 bytes: Ethernet PPPoE (Cable / Radio)", "18 bytes: Ethernet Pura / Cabo DOCSIS": "18 bytes: Ethernet Pura / Cable DOCSIS", "0 bytes: Sem desconto extra de cabeçalho": "0 bytes: Sin sobrecarga extra de encabezado", "2,0 ms: Competitivo Extremo (eSports)": "2,0 ms: Competitivo Extremo (eSports)", "2,5 ms: Gamer e Videochamadas": "2,5 ms: Juegos y Videollamadas", "3,0 ms: Ultra-Responsivo": "3,0 ms: Ultra-Responsivo", "5,0 ms: Equilibrado (Recomendado)": "5,0 ms: Equilibrado (Recomendado)", "8,0 ms: Uploads Longos / Nuvem": "8,0 ms: Subidas Largas / Nube", "15,0 ms: Link Distante / Satélite": "15,0 ms: Enlace Distante / Satélite", "12,0 ms: Corte Rápido Anti-Pico (Gamer)": "12,0 ms: Corte Rápido Anti-Pico (Juegos)", "15,0 ms: Firme contra rajadas": "15,0 ms: Firme contra ráfagas", "25,0 ms: Equilibrado (Recomendado)": "25,0 ms: Equilibrado (Recomendado)", "35,0 ms: Tolerante a rajadas grandes": "35,0 ms: Tolerante a ráfagas grandes", "60,0 ms: Rádio / 4G / 5G / Wi-Fi WAN": "60,0 ms: Radio / 4G / 5G / Wi-Fi WAN", "Automático por velocidade (16 KB até 1.2G | 32 KB em 2.5G | 64 KB em 5G+)": "Automático por velocidad (16 KB hasta 1.2G | 32 KB en 2.5G | 64 KB en 5G+)", "8192 B (8 KB): Links abaixo de 200 Mbps": "8192 B (8 KB): Enlaces bajo 200 Mbps", "16384 B (16 KB): Fibra até 1 Giga": "16384 B (16 KB): Fibra hasta 1 Giga", "32768 B (32 KB): Fibra Multi-Gigabit 2.5G": "32768 B (32 KB): Fibra Multi-Gigabit 2.5G", "65536 B (64 KB): Links 5G e 10G": "65536 B (64 KB): Enlaces 5G y 10G", "1600 bytes: Quadro completo / Full-MTU (Recomendado)": "1600 bytes: Trama completa / Full-MTU (Recomendado)", "600 bytes: Apenas pacotes médios e pequenos": "600 bytes: Solo paquetes medianos y pequeños", "300 bytes: Somente pings, DNS e voz pura": "300 bytes: Solo pings, DNS y voz pura", "96%: Recomendado (evita gargalo 2.5G -> 1G com perda zero)": "96%: Recomendado (evita cuello 2.5G -> 1G sin pérdidas)", "94%: Conservador (folga extra para switches cheios)": "94%: Conservador (margen extra para switches saturados)", "98%: Agressivo (teto mais próximo de 1000 Mbps)": "98%: Agresivo (límite más cercano a 1000 Mbps)", "0%: Desativado (padrão de fábrica sem limite no switch)": "0%: Desactivado (predeterminado sin límite en switch)", "Automático por porta (64 KB em 1G | 160 KB em 2.5G | 640 KB em 10G - Recomendado)": "Automático por puerto (64 KB en 1G | 160 KB en 2.5G | 640 KB en 10G - Recomendado)", "Fixo 32 KB: Fila ultra-curta": "Fijo 32 KB: Cola ultra-corta", "Fixo 64 KB: Ideal para portas 1 Giga": "Fijo 64 KB: Ideal para puertos 1 Giga", "Fixo 160 KB: Ideal para portas 2.5 Giga": "Fijo 160 KB: Ideal para puertos 2.5 Giga", "Desativado (limite padrão do Linux)": "Desactivado (límite estándar de Linux)", "25 µs: Baixa latência equilibrada (Recomendado)": "25 µs: Baja latencia equilibrada (Recomendado)", "15 µs: Resposta ultra-rápida (Gamer)": "15 µs: Respuesta ultra-rápida (Juegos)", "50 µs: Economia extra de CPU": "50 µs: Ahorro extra de CPU", "0 µs: Padrão de fábrica do driver MediaTek": "0 µs: Predeterminado de fábrica MediaTek", "100 ms: Reação rápida (10 leituras/seg)": "100 ms: Reacción rápida (10 lecturas/seg)", "200 ms: Equilibrado (5 leituras/seg - Recomendado)": "200 ms: Equilibrado (5 lecturas/seg - Recomendado)", "500 ms: Suave (2 leituras/seg)": "500 ms: Suave (2 lecturas/seg)", "Informar valor manual...": "Introducir valor manual...", "Carregando...": "Cargando...", "Atualizar leitura": "Actualizar lectura", "Painel visual de controle de latência, prioridade de tráfego e aceleração multi-core. Escolha opções prontas ou informe valores manuais: as mudanças são aplicadas ao vivo sem desconectar a internet.": "Panel visual de control de latencia, prioridad de tráfico y aceleración multi-núcleo. Elige opciones predefinidas o valores manuales: los cambios se aplican en vivo sin desconectar internet.", "Telemetria em Tempo Real": "Telemetría en Tiempo Real", "Leitura direta do motor eBPF no kernel a cada 2,5 segundos. Mostra quanto tempo real os pacotes esperam na fila de upload e se o switch está livre de engasgos.": "Lectura directa del motor eBPF en el kernel cada 2,5 segundos. Muestra el tiempo real de espera en subida y si el switch está libre de congestión.", "Atraso Médio da Fila (Upload)": "Retardo Medio de Cola (Subida)", "Pacotes VIP Acelerados": "Paquetes VIP Acelerados", "Pausas no Switch (Hardware)": "Pausas en Switch (Hardware)", "Distribuição do Tempo de Espera dos Pacotes Enviados": "Distribución del Tiempo de Espera de Paquetes Enviados", "Distribuição percentual do atraso na fila": "Distribución porcentual del retardo en cola", "1. Perfil Rápido de Comportamento": "1. Perfil Rápido de Comportamiento", "Clique em um perfil pronto para preencher automaticamente os tempos em ms e prioridades. Depois você ainda pode alterar qualquer campo manualmente.": "Haz clic en un perfil para rellenar automáticamente los tiempos en ms y prioridades. Después puedes ajustar cualquier campo manualmente.", "2. Velocidade da Fibra e Motor de Fila": "2. Velocidad del Enlace y Motor de Cola", "Defina o limite que mantém o controle da fila dentro do seu roteador (e não no equipamento da operadora). Você pode escolher um plano pronto ou digitar a velocidade manual.": "Define el límite que mantiene el control de la cola en tu router (no en el equipo del operador). Elige un plan o escribe la velocidad manual.", "Atalho de Plano (Predefinido ou Manual)": "Atajo de Plan (Predefinido o Manual)", "0,1 Mbps até 100 Gbps": "0,1 Mbps hasta 100 Gbps", "O que faz: ": "Qué hace: ", "Quando baixar: ": "Cuándo bajar: ", "Download Bruto (Mbps)": "Descarga Bruta (Mbps)", "Upload Bruto (Mbps)": "Subida Bruta (Mbps)", "Compensar cabeçalho (+7,5% DL / +9,5% UL)": "Compensar encabezado (+7,5% DL / +9,5% UL)", "Cabeçalho da Operadora (Overhead)": "Encabezado del Operador (Overhead)", "bytes (-64 a 256)": "bytes (-64 a 256)", "Motor de Upload": "Motor de Subida", "Troca ao vivo": "Cambio en vivo", "ARK Shaper v2 (eBPF + Rust 4 Pistas - Menor CPU e Anti-Torrent - Recomendado)": "ARK Shaper v2 (eBPF + Rust 4 Carriles - Menor CPU y Anti-Torrent - Recomendado)", "CAKE Multi-Fila (4 Pistas Clássico no Upload e Download)": "CAKE Multi-Cola (4 Carriles Clásico en Subida y Descarga)", "3. Controle de Latência (ms) e Prioridades do ARK Shaper": "3. Control de Latencia (ms) y Prioridades de ARK Shaper", "Ajustes ao vivo do motor eBPF. Qualquer mudança aqui entra em vigor em 1 microssegundo no roteador, sem derrubar chamadas ou uploads em andamento.": "Ajustes en vivo del motor eBPF. Cada cambio entra en vigor en 1 microsegundo sin cortar llamadas ni subidas.", "Meta de Ping da Fila (target_ms)": "Meta de Ping de Cola (target_ms)", "Teto Corta-Pico de Emergência (max_ms)": "Tope Corta-Picos de Emergencia (max_ms)", "Tamanho Máximo na Via Expressa VIP": "Tamaño Máximo en Vía Rápida VIP", "Tamanho do Vagão de Pacotes (GSO)": "Tamaño del Lote de Paquetes (GSO)", "Via Expressa VIP (Sparse Boost)": "Vía Rápida VIP (Sparse Boost)", "Escudo Anti-Torrent e Enxame (Swarm Shield)": "Escudo Anti-Torrent y Enjambre (Swarm Shield)", "Freio Suave sem Perda (ECN)": "Freno Suave sin Pérdida (ECN)", "4. Aceleração Multi-Core e Switch Multi-Gigabit (Kernel ark7)": "4. Aceleración Multi-Núcleo y Switch Multi-Gigabit (Kernel ark7)", "Controles exclusivos compilados dentro do seu kernel novo: distribuição de upload nos 4 núcleos e proteção de hardware do switch MediaTek (10M até 10G).": "Controles exclusivos en tu kernel nuevo: reparto de subida en 4 núcleos y protección del switch MediaTek (10M a 10G).", "Pistas de Upload PPPoE (Filas TX)": "Carriles de Subida PPPoE (Colas TX)", "Alterar reconecta WAN (~5s)": "Cambiar reconecta WAN (~5s)", "4 Pistas: Distribui o upload nos 4 núcleos da CPU (Recomendado)": "4 Carriles: Reparte la subida en 4 núcleos (Recomendado)", "2 Pistas: Divide em 2 núcleos": "2 Carriles: Divide en 2 núcleos", "1 Pista: Padrão antigo do OpenWrt (concentra tudo no Núcleo 0)": "1 Carril: Predeterminado antiguo (todo en Núcleo 0)", "Caminho Direto PPPoE sem Trava (Lockless Fast-Path)": "Ruta Directa PPPoE sin Bloqueo (Lockless Fast-Path)", "Margem Anti-Gargalo do Switch (2.5G -> 1G / Multi-Gig)": "Margen Anti-Cuello del Switch (2.5G -> 1G / Multi-Gig)", "Limite de Fila da Placa de Rede (Switch BQL)": "Límite de Cola de Red (Switch BQL)", "Tempo de Resposta de Interrupção TX (tx_dim_max_us)": "Tiempo de Interrupción TX (tx_dim_max_us)", "5. Piloto Automático de Banda (Autorate - Opcional)": "5. Piloto Automático de Banda (Autorate - Opcional)", "Sobe e desce automaticamente o limite de upload conforme a folga real da conexão. Ideal para links que mudam de velocidade ao longo do dia.": "Sube y baja automáticamente el límite de subida según la holgura real. Ideal para enlaces variables.", "Ativar Piloto Automático de Velocidade (Autorate)": "Activar Piloto Automático de Velocidad (Autorate)", "Upload Mínimo Garantido (Mbps)": "Subida Mínima Garantizada (Mbps)", "Upload Base de Repouso (Mbps)": "Subida Base en Reposo (Mbps)", "Upload Máximo de Teto (Mbps)": "Subida Máxima de Techo (Mbps)", "Intervalo de Leitura do Autorate": "Intervalo de Lectura de Autorate", "Restaurar Recomendado": "Restaurar Recomendado", "Descartar": "Descartar", "Salvar e Aplicar Ao Vivo (Sem Queda)": "Guardar y Aplicar en Vivo (Sin Cortes)", "Configuração sincronizada com o roteador.": "Configuración sincronizada con el router.", "Todos os parâmetros estão sincronizados e ativos no roteador.": "Todos los parámetros están sincronizados y activos en el router.", "Existem alterações pendentes. Aplicar agora atualiza ao vivo sem derrubar sua conexão.": "Hay cambios pendientes. Aplicar ahora actualiza en vivo sin cortar tu conexión.", "Telemetria atualizada com sucesso.": "Telemetría actualizada con éxito.", "Valores recomendados preenchidos no formulário. Clique em \"Salvar e Aplicar Ao Vivo\" para ativar.": "Valores recomendados cargados. Haz clic en \"Guardar y Aplicar en Vivo\" para activar.", "Taxa bruta estimada aplicada nos campos (compensação de cabeçalho PPPoE/TCP). Clique em \"Salvar e Aplicar\" para ativar.": "Tasa bruta estimada aplicada (compensación PPPoE/TCP). Haz clic en \"Guardar y Aplicar\" para activar.", "Aplicando ao vivo...": "Aplicando en vivo...", "Aplicando e reconectando...": "Aplicando y reconectando...", "Configuração salva e aplicada ao vivo com zero queda de conexão!": "¡Configuración guardada y aplicada en vivo sin cortes!", "Configuração salva e PPPoE reconectado com as novas pistas.": "Configuración guardada y PPPoE reconectado con los nuevos carriles.", "Corrija os campos destacados em vermelho antes de aplicar.": "Corrige los campos resaltados en rojo antes de aplicar.", "Cancelar": "Cancelar", "Confirmar e Reconectar PPPoE": "Confirmar y Reconectar PPPoE", "Reconectar PPPoE para alterar pistas?": "¿Reconectar PPPoE para cambiar carriles?", "No modo Automático, lê o tipo da WAN (PPPoE, Fibra DHCP, VLAN ou Cabo) e ajusta sozinho os bytes de cabeçalho no upload e download quando a WAN muda.": "En modo Automático, detecta el tipo de WAN (PPPoE, Fibra DHCP, VLAN o Cable) y ajusta los bytes de encabezado en subida y descarga cuando cambia la WAN.", "Auto WAN ativo:": "Auto WAN activo:", "Shaper Inativo": "Shaper Inactivo", "CAKE Multi-Fila 4Q Ativo": "CAKE Multi-Cola 4Q Activo", "Desligado": "Desactivado", "Mude para ARK Shaper v2 para telemetria detalhada em microssegundos.": "Cambia a ARK Shaper v2 para telemetría detallada en microsegundos.", "Ativo no motor ARK Shaper v2": "Activo en motor ARK Shaper v2", "Padrão": "Estándar", "0 Pausas": "0 Pausas", "Pausas": "Pausas", "Pistas": "Carriles", "Rápidos": "Rápidos", "Lentos": "Lentos", "Desde o boot": "Desde el arranque", "Fila agora": "Cola ahora", "Meta": "Meta", "Teto": "Límite", "Enxames Torrent contidos": "Enjambres Torrent contenidos", "pacotes enviados": "paquetes enviados", "enviados": "enviados", "pacotes": "paquetes", "1 a 5 ms": "1 a 5 ms", "ARK Shaper v2 Ativo": "ARK Shaper v2 Activo", "Ativo": "Activo", "5 a 15 ms": "5 a 15 ms", "1 a 5 ms: --%": "1 a 5 ms: --%", "5 a 15 ms: --%": "5 a 15 ms: --%", "Pista": "Carril", "Pausa": "Pausa", "pppoe-wan 4 Pistas": "pppoe-wan 4 Carriles", "Fila atual: -- ms": "Cola ahora: -- ms", "Enxames Torrent contidos: --": "Enjambres Torrent contenidos: --", "Caminho direto lockless: --": "Ruta directa lockless: --", "Limite BQL da porta: --": "Límite BQL del puerto: --", "-- pacotes enviados": "-- paquetes enviados", "ARK Shaper v2 bloqueado — dependências ausentes:": "ARK Shaper v2 bloqueado — dependencias faltantes:"}
};
function _mapArkLang(raw) {
	var s = String(raw || '').trim().toLowerCase();
	if (!s || s === 'auto') return '';
	if (s.indexOf('en') === 0) return 'en';
	if (s.indexOf('es') === 0) return 'es';
	if (s.indexOf('pt') === 0) return 'pt-br';
	return '';
}
function _parseUciOpt(txt, secName, optName) {
	if (!txt) return '';
	var lines = String(txt).split(/\r?\n/);
	var inSec = false;
	for (var i = 0; i < lines.length; i++) {
		var ln = lines[i].trim();
		var mSec = ln.match(/^config\s+\S+\s+'?([^'\s]+)'?/);
		if (mSec) { inSec = (mSec[1] === secName); continue; }
		if (inSec) {
			var re = new RegExp("^option\\s+" + optName + "\\s+['\"]?([^'\"\\s]+)['\"]?");
			var mOpt = ln.match(re);
			if (mOpt) return mOpt[1];
		}
	}
	return '';
}
function t(s) {
	if (_ARK_LANG === 'pt-br' || s == null) return s;
	var dict = I18N_DICT[_ARK_LANG];
	if (dict && Object.prototype.hasOwnProperty.call(dict, s)) return dict[s];
	return s;
}
function tNode(node) {
	if (_ARK_LANG === 'pt-br' || !node) return node;
	if (node.nodeType === 3) {
		var raw = node.nodeValue || '';
		var tr = raw.trim();
		if (tr && I18N_DICT[_ARK_LANG] && Object.prototype.hasOwnProperty.call(I18N_DICT[_ARK_LANG], tr)) {
			node.nodeValue = raw.replace(tr, I18N_DICT[_ARK_LANG][tr]);
		}
		return node;
	}
	if (node.nodeType === 1) {
		if (node.tagName !== 'SCRIPT' && node.tagName !== 'STYLE') {
			var al = node.getAttribute && node.getAttribute('aria-label');
			if (al) node.setAttribute('aria-label', t(al));
			for (var c = 0; c < node.childNodes.length; c++) tNode(node.childNodes[c]);
		}
	}
	return node;
}


var GLOBAL_PRESETS = {
	gamer: {
		id: 'gamer',
		name: 'Gamer e Chamadas',
		tag: 'Menor Ping',
		summary: 'Meta 2,5 ms | Teto 12 ms | TX 20 \u00b5s',
		desc: 'Freia uploads pesados bem cedo para manter o ping travado em +0/+1 ms em jogos competitivos e reuni\u00f5es de v\u00eddeo.',
		values: {
			target_ms: '2.5',
			max_ms: '12.0',
			sparse_boost: true,
			sparse_max_pkt: 1600,
			swarm_shield: true,
			ecn: true,
			tx_dim_max_us: 20
		}
	},
	balanced: {
		id: 'balanced',
		name: 'Equilibrado',
		tag: 'Recomendado',
		summary: 'Meta 5,0 ms | Teto 25 ms | TX 25 \u00b5s',
		desc: 'Ponto ideal para casa ou escrit\u00f3rio: entrega a velocidade cheia da fibra com fila curta e zero engasgos.',
		values: {
			target_ms: '5.0',
			max_ms: '25.0',
			sparse_boost: true,
			sparse_max_pkt: 1600,
			swarm_shield: true,
			ecn: true,
			tx_dim_max_us: 25
		}
	},
	maxspeed: {
		id: 'maxspeed',
		name: 'Velocidade M\u00e1xima',
		tag: 'Nuvem e Backups',
		summary: 'Meta 8,0 ms | Teto 35 ms | TX 40 \u00b5s',
		desc: 'Deixa a fila respirar um pouco mais para espremer o m\u00e1ximo de velocidade em backups pesados e envios longos.',
		values: {
			target_ms: '8.0',
			max_ms: '35.0',
			sparse_boost: true,
			sparse_max_pkt: 1600,
			swarm_shield: true,
			ecn: true,
			tx_dim_max_us: 40
		}
	},
	custom: {
		id: 'custom',
		name: 'Personalizado',
		tag: 'Manual',
		summary: 'Ajuste livre de cada controle',
		desc: 'Selecionado automaticamente quando voc\u00ea escolhe valores pr\u00f3prios nos campos abaixo.',
		values: null
	}
};

var SPEED_PLANS = [
	{ value: 'custom', label: 'Informar velocidade manual (campos abaixo)', dl: null, ul: null },
	{ value: '300_150', label: '300 / 150 Mbps (320 / 160 brutos)', dl: '320', ul: '160' },
	{ value: '500_250', label: '500 / 250 Mbps (535 / 270 brutos)', dl: '535', ul: '270' },
	{ value: '600_300', label: '600 / 300 Mbps (640 / 325 brutos)', dl: '640', ul: '325' },
	{ value: '800_700_cal', label: 'Fibra 800 / 700 Calibrado (855 / 775 brutos - Atual)', dl: '855', ul: '775' },
	{ value: '800_690_safe', label: 'Fibra 800 / 690 Ultra-Est\u00e1vel (800 / 690 brutos)', dl: '800', ul: '690' },
	{ value: '1000_500', label: '1 Giga / 500 Mega (940 / 535 brutos)', dl: '940', ul: '535' },
	{ value: '2500_1250', label: '2.5 Giga / 1.25 Giga (2400 / 1200 brutos)', dl: '2400', ul: '1200' },
	{ value: '5000_2500', label: '5 Giga / 2.5 Giga (4800 / 2400 brutos)', dl: '4800', ul: '2400' },
	{ value: '10000_5000', label: '10 Giga / 5 Giga (9600 / 4800 brutos)', dl: '9600', ul: '4800' }
];

var OVERHEAD_OPTIONS = [
	{ value: 'auto', label: 'Automático pela WAN (PPPoE=44B / Fibra DHCP=36B / VLAN=22B / Cabo=18B)' },
	{ value: '44', label: '44 bytes: Fibra \u00d3ptica PPPoE GPON (Recomendado Brasil)' },
	{ value: '36', label: '36 bytes: Fibra \u00d3ptica DHCP / IP Direto (sem PPPoE)' },
	{ value: '26', label: '26 bytes: Ethernet PPPoE (Cabo / R\u00e1dio)' },
	{ value: '18', label: '18 bytes: Ethernet Pura / Cabo DOCSIS' },
	{ value: '0', label: '0 bytes: Sem desconto extra de cabe\u00e7alho' }
];

var TARGET_MS_OPTIONS = [
	{ value: '2.0', label: '2,0 ms: Competitivo Extremo (eSports)' },
	{ value: '2.5', label: '2,5 ms: Gamer e Videochamadas' },
	{ value: '3.0', label: '3,0 ms: Ultra-Responsivo' },
	{ value: '5.0', label: '5,0 ms: Equilibrado (Recomendado)' },
	{ value: '8.0', label: '8,0 ms: Uploads Longos / Nuvem' },
	{ value: '15.0', label: '15,0 ms: Link Distante / Sat\u00e9lite' }
];

var MAX_MS_OPTIONS = [
	{ value: '12.0', label: '12,0 ms: Corte R\u00e1pido Anti-Pico (Gamer)' },
	{ value: '15.0', label: '15,0 ms: Firme contra rajadas' },
	{ value: '25.0', label: '25,0 ms: Equilibrado (Recomendado)' },
	{ value: '35.0', label: '35,0 ms: Tolerante a rajadas grandes' },
	{ value: '60.0', label: '60,0 ms: R\u00e1dio / 4G / 5G / Wi-Fi WAN' }
];

var GSO_OPTIONS = [
	{ value: '0', label: 'Autom\u00e1tico por velocidade (16 KB at\u00e9 1.2G | 32 KB em 2.5G | 64 KB em 5G+)' },
	{ value: '8192', label: '8192 B (8 KB): Links abaixo de 200 Mbps' },
	{ value: '16384', label: '16384 B (16 KB): Fibra at\u00e9 1 Giga' },
	{ value: '32768', label: '32768 B (32 KB): Fibra Multi-Gigabit 2.5G' },
	{ value: '65536', label: '65536 B (64 KB): Links 5G e 10G' }
];

var SPARSE_PKT_OPTIONS = [
	{ value: '1600', label: '1600 bytes: Quadro completo / Full-MTU (Recomendado)' },
	{ value: '600', label: '600 bytes: Apenas pacotes m\u00e9dios e pequenos' },
	{ value: '300', label: '300 bytes: Somente pings, DNS e voz pura' }
];

var DSA_MARGIN_OPTIONS = [
	{ value: '96', label: '96%: Recomendado (evita gargalo 2.5G -> 1G com perda zero)' },
	{ value: '94', label: '94%: Conservador (folga extra para switches cheios)' },
	{ value: '98', label: '98%: Agressivo (teto mais pr\u00f3ximo de 1000 Mbps)' },
	{ value: '0', label: '0%: Desativado (padr\u00e3o de f\u00e1brica sem limite no switch)' }
];

var DSA_BQL_OPTIONS = [
	{ value: 'auto', label: 'Autom\u00e1tico por porta (64 KB em 1G | 160 KB em 2.5G | 640 KB em 10G - Recomendado)' },
	{ value: '32768', label: 'Fixo 32 KB: Fila ultra-curta' },
	{ value: '65536', label: 'Fixo 64 KB: Ideal para portas 1 Giga' },
	{ value: '163840', label: 'Fixo 160 KB: Ideal para portas 2.5 Giga' },
	{ value: 'off', label: 'Desativado (limite padr\u00e3o do Linux)' }
];

var TX_DIM_OPTIONS = [
	{ value: '25', label: '25 \u00b5s: Baixa lat\u00eancia equilibrada (Recomendado)' },
	{ value: '15', label: '15 \u00b5s: Resposta ultra-r\u00e1pida (Gamer)' },
	{ value: '50', label: '50 \u00b5s: Economia extra de CPU' },
	{ value: '0', label: '0 \u00b5s: Padr\u00e3o de f\u00e1brica do driver MediaTek' }
];

var AUTORATE_INTERVAL_OPTIONS = [
	{ value: '100', label: '100 ms: Rea\u00e7\u00e3o r\u00e1pida (10 leituras/seg)' },
	{ value: '200', label: '200 ms: Equilibrado (5 leituras/seg - Recomendado)' },
	{ value: '500', label: '500 ms: Suave (2 leituras/seg)' }
];

function loadCss() {
	if (typeof document === 'undefined') return;
	var head = document.head || document.documentElement;
	if (!head || document.querySelector('link[data-arks-css="1"]')) return;
	var href = ((typeof L !== 'undefined' && L.resource)
		? L.resource('view/ark-shaper/ark-shaper.css')
		: '/luci-static/resources/view/ark-shaper/ark-shaper.css') + '?v=' + ASSET_VER;
	var link = document.createElement('link');
	link.rel = 'stylesheet';
	link.type = 'text/css';
	link.href = href;
	link.setAttribute('data-arks-css', '1');
	head.appendChild(link);
}

function makeSvg(pathD) {
	var ns = 'http://www.w3.org/2000/svg';
	var svg = document.createElementNS(ns, 'svg');
	svg.setAttribute('viewBox', '0 0 24 24');
	svg.setAttribute('fill', 'none');
	svg.setAttribute('stroke', 'currentColor');
	svg.setAttribute('stroke-width', '2');
	svg.setAttribute('stroke-linecap', 'round');
	svg.setAttribute('stroke-linejoin', 'round');
	svg.setAttribute('class', 'arks-section-icon');
	svg.setAttribute('aria-hidden', 'true');
	var p = document.createElementNS(ns, 'path');
	p.setAttribute('d', pathD);
	svg.appendChild(p);
	return svg;
}

function fmtInt(n) {
	var num = Number(n) || 0;
	return num.toLocaleString('pt-BR');
}

function fmtDec(n, digits) {
	var num = Number(n);
	if (!isFinite(num)) num = 0;
	return num.toFixed(digits != null ? digits : 2).replace('.', ',');
}

function fmtBytes(bytes) {
	var b = Number(bytes) || 0;
	if (b >= 1073741824) return (b / 1073741824).toFixed(2).replace('.', ',') + ' GB';
	if (b >= 1048576) return (b / 1048576).toFixed(1).replace('.', ',') + ' MB';
	if (b >= 1024) return (b / 1024).toFixed(0) + ' KB';
	return b + ' B';
}

function normNumStr(val, decimals) {
	var n = parseFloat(String(val).replace(',', '.'));
	if (!isFinite(n)) return '';
	if (decimals === 0) return String(Math.round(n));
	return n.toFixed(decimals);
}

function execCtl(args) {
	return fs.exec(CTL_BIN, args).then(function(res) {
		var raw = (res && res.stdout) ? res.stdout.trim() : '';
		var parsed = null;
		try {
			parsed = raw ? JSON.parse(raw) : null;
		} catch (e) {
			parsed = null;
		}
		if (!parsed) {
			var errTxt = (res && res.stderr) ? res.stderr.trim() : ('C\u00f3digo ' + (res ? res.code : '?'));
			return { ok: false, error: errTxt || 'Resposta inv\u00e1lida do controlador.' };
		}
		return parsed;
	}).catch(function(err) {
		return { ok: false, error: String(err && err.message ? err.message : err) };
	});
}

function buildPresetOrManualField(opts) {
	var idBase = 'arks-f-' + opts.key;
	var errId = idBase + '-err';
	var selectEl = E('select', {
		id: idBase + '-sel',
		class: 'arks-select',
		'aria-label': opts.label
	});

	for (var i = 0; i < opts.options.length; i++) {
		selectEl.appendChild(E('option', { value: opts.options[i].value }, [ opts.options[i].label ]));
	}
	selectEl.appendChild(E('option', { value: '__manual__' }, [ 'Informar valor manual...' ]));

	var inputEl = E('input', {
		id: idBase + '-inp',
		type: 'number',
		class: 'arks-input is-hidden',
		min: String(opts.min),
		max: String(opts.max),
		step: String(opts.step || '1'),
		placeholder: opts.placeholder || '',
		'aria-label': opts.label + ' (valor manual)',
		'aria-describedby': errId
	});

	var errEl = E('p', { id: errId, class: 'arks-error-msg' }, []);

	function syncManualVis() {
		var isMan = (selectEl.value === '__manual__');
		inputEl.classList.toggle('is-hidden', !isMan);
		if (!isMan) {
			inputEl.classList.remove('is-invalid');
			errEl.classList.remove('is-visible');
		}
	}

	function validate() {
		if (selectEl.value !== '__manual__') {
			inputEl.classList.remove('is-invalid');
			errEl.classList.remove('is-visible');
			return true;
		}
		var raw = String(inputEl.value || '').trim().replace(',', '.');
		var num = Number(raw);
		if (raw === '' || !isFinite(num) || num < opts.min || num > opts.max) {
			inputEl.classList.add('is-invalid');
			errEl.textContent = 'Informe um n\u00famero entre ' + opts.min + ' e ' + opts.max + (opts.unit ? (' ' + opts.unit) : '') + '.';
			errEl.classList.add('is-visible');
			return false;
		}
		inputEl.classList.remove('is-invalid');
		errEl.classList.remove('is-visible');
		return true;
	}

	selectEl.addEventListener('change', function() {
		syncManualVis();
		if (selectEl.value === '__manual__' && !inputEl.value && opts.defaultManual != null) {
			inputEl.value = String(opts.defaultManual);
		}
		if (opts.onChange) opts.onChange();
	});

	inputEl.addEventListener('blur', validate);
	inputEl.addEventListener('input', function() {
		if (inputEl.classList.contains('is-invalid')) validate();
		if (opts.onChange) opts.onChange();
	});

	var fieldNode = E('div', { class: 'arks-field' + (opts.full ? ' arks-field-full' : '') }, [
		E('div', { class: 'arks-label-row' }, [
			E('label', { class: 'arks-label', 'for': idBase + '-sel' }, [ opts.label ]),
			opts.unitHint ? E('span', { class: 'arks-unit-hint' }, [ opts.unitHint ]) : null
		]),
		E('div', { class: 'arks-control-pair' }, [ selectEl, inputEl ]),
		errEl,
		E('p', { class: 'arks-help' }, opts.helpNodes)
	]);

	return {
		node: fieldNode,
		selectEl: selectEl,
		inputEl: inputEl,
		validate: validate,
		setValue: function(val) {
			var str = String(val == null ? '' : val);
			var matched = false;
			for (var k = 0; k < opts.options.length; k++) {
				var optVal = opts.options[k].value;
				if (optVal === str || (opts.numericCompare && isFinite(Number(optVal)) && isFinite(Number(str)) && Number(optVal) === Number(str))) {
					selectEl.value = optVal;
					inputEl.value = optVal;
					matched = true;
					break;
				}
			}
			if (!matched) {
				selectEl.value = '__manual__';
				inputEl.value = str;
			}
			syncManualVis();
		},
		getValue: function() {
			if (selectEl.value === '__manual__') {
				return String(inputEl.value || '').trim().replace(',', '.');
			}
			return selectEl.value;
		}
	};
}

function buildSwitch(opts) {
	var id = 'arks-sw-' + opts.key;
	var cb = E('input', {
		id: id,
		type: 'checkbox',
		checked: opts.checked ? 'checked' : null
	});
	if (opts.onChange) {
		cb.addEventListener('change', opts.onChange);
	}
	var node = E('label', { class: 'arks-switch-row', 'for': id }, [
		E('div', { class: 'arks-switch-copy' }, [
			E('div', { class: 'arks-switch-title' }, [ opts.title ]),
			E('div', { class: 'arks-switch-desc' }, opts.descNodes)
		]),
		E('span', { class: 'arks-toggle' }, [
			cb,
			E('span', { class: 'arks-toggle-track' }, [
				E('span', { class: 'arks-toggle-thumb' }, [])
			])
		])
	]);
	return {
		node: node,
		input: cb,
		setValue: function(v) { cb.checked = !!v; },
		getValue: function() { return !!cb.checked; }
	};
}

return view.extend({
	load: function() {
		loadCss();
		return Promise.all([
			execCtl(['status']),
			fs.read('/etc/config/luci').catch(function() { return ''; }),
			fs.read('/etc/config/equipe_dashboard').catch(function() { return ''; })
		]).then(function(res) {
			var l1 = _mapArkLang(_parseUciOpt(res[1], 'main', 'lang'));
			var l2 = _mapArkLang(_parseUciOpt(res[2], 'main', 'language'));
			var l3 = _mapArkLang(typeof document !== 'undefined' ? document.documentElement.lang : '');
			_ARK_LANG = l1 || l2 || l3 || 'pt-br';
			return res[0];
		});
	},

	render: function(initialData) {
		var self = this;
		this._data = initialData || {};
		this._dirty = false;
		this._busy = false;
		this._controls = {};
		this._presetBtns = {};
		this._telemetryRefs = {};
		this._activePreset = (this._data.config && this._data.config.preset) || 'balanced';

		var cfg = this._data.config || {};
		var kern = this._data.kernel || {};

		var bannerEl = E('div', { class: 'arks-banner', role: 'status', 'aria-live': 'polite' }, []);
		this._bannerEl = bannerEl;

		function showBanner(kind, text) {
			bannerEl.className = 'arks-banner is-visible arks-banner-' + kind;
			bannerEl.textContent = text;
		}

		function hideBanner() {
			bannerEl.className = 'arks-banner';
			bannerEl.textContent = '';
		}

		function markDirty(fromPreset) {
			self._dirty = true;
			if (!fromPreset) {
				self._detectMatchingPreset();
			}
			self._updateActionNote();
		}

		// --- 1. Header ---
		var badgeEngine = E('span', { class: 'arks-badge arks-badge-ok' }, [
			E('span', { class: 'arks-dot' }, []),
			E('span', {}, [ 'Carregando...' ])
		]);
		var badgeKernel = E('span', { class: 'arks-badge arks-badge-accent' }, [
			kern.ark_rev ? ('Kernel ark' + kern.ark_rev + '-lab') : 'Kernel OpenWrt'
		]);
		var refreshBtn = E('button', {
			type: 'button',
			class: 'arks-btn arks-btn-sm',
			click: function() {
				self._refreshTelemetry(true);
			}
		}, [ 'Atualizar leitura' ]);

		this._telemetryRefs.badgeEngine = badgeEngine;
		this._telemetryRefs.badgeKernel = badgeKernel;

		var header = E('div', { class: 'arks-header' }, [
			E('div', { class: 'arks-title-wrap' }, [
				E('div', { class: 'arks-title-row' }, [
					E('h2', { class: 'arks-title' }, [ 'ARK Shaper QoS' ]),
					badgeEngine,
					badgeKernel
				]),
				E('p', { class: 'arks-subtitle' }, [
					'Painel visual de controle de lat\u00eancia, prioridade de tr\u00e1fego e acelera\u00e7\u00e3o multi-core. Escolha op\u00e7\u00f5es prontas ou informe valores manuais: as mudan\u00e7as s\u00e3o aplicadas ao vivo sem desconectar a internet.'
				])
			]),
			E('div', { class: 'arks-header-actions' }, [ refreshBtn ])
		]);

		// --- 2. Live Telemetry Section ---
		var mAvgVal = E('div', { class: 'arks-metric-value' }, [ '-- ms' ]);
		var mAvgSub = E('div', { class: 'arks-metric-sub' }, [ 'Fila atual: -- ms' ]);
		var mVipVal = E('div', { class: 'arks-metric-value' }, [ '--' ]);
		var mVipSub = E('div', { class: 'arks-metric-sub' }, [ 'Enxames Torrent contidos: --' ]);
		var mPppVal = E('div', { class: 'arks-metric-value' }, [ '--' ]);
		var mPppSub = E('div', { class: 'arks-metric-sub' }, [ 'Caminho direto lockless: --' ]);
		var mSwVal = E('div', { class: 'arks-metric-value' }, [ '--' ]);
		var mSwSub = E('div', { class: 'arks-metric-sub' }, [ 'Limite BQL da porta: --' ]);

		var segLt1 = E('div', { class: 'arks-hist-seg arks-seg-lt1', style: 'flex-basis:0%' }, []);
		var seg1_5 = E('div', { class: 'arks-hist-seg arks-seg-1_5', style: 'flex-basis:0%' }, []);
		var seg5_15 = E('div', { class: 'arks-hist-seg arks-seg-5_15', style: 'flex-basis:0%' }, []);
		var segGt15 = E('div', { class: 'arks-hist-seg arks-seg-gt15', style: 'flex-basis:0%' }, []);
		var histMeta = E('span', { class: 'arks-hist-meta' }, [ '-- pacotes enviados' ]);
		var legLt1 = E('span', {}, [ '< 1 ms: --%' ]);
		var leg1_5 = E('span', {}, [ '1 a 5 ms: --%' ]);
		var leg5_15 = E('span', {}, [ '5 a 15 ms: --%' ]);
		var legGt15 = E('span', {}, [ '> 15 ms: --%' ]);

		this._telemetryRefs.mAvgVal = mAvgVal;
		this._telemetryRefs.mAvgSub = mAvgSub;
		this._telemetryRefs.mVipVal = mVipVal;
		this._telemetryRefs.mVipSub = mVipSub;
		this._telemetryRefs.mPppVal = mPppVal;
		this._telemetryRefs.mPppSub = mPppSub;
		this._telemetryRefs.mSwVal = mSwVal;
		this._telemetryRefs.mSwSub = mSwSub;
		this._telemetryRefs.segLt1 = segLt1;
		this._telemetryRefs.seg1_5 = seg1_5;
		this._telemetryRefs.seg5_15 = seg5_15;
		this._telemetryRefs.segGt15 = segGt15;
		this._telemetryRefs.histMeta = histMeta;
		this._telemetryRefs.legLt1 = legLt1;
		this._telemetryRefs.leg1_5 = leg1_5;
		this._telemetryRefs.leg5_15 = leg5_15;
		this._telemetryRefs.legGt15 = legGt15;

		var telemetrySection = E('section', { class: 'arks-section' }, [
			E('div', { class: 'arks-section-head' }, [
				E('div', { class: 'arks-section-title-wrap' }, [
					E('h3', { class: 'arks-section-title' }, [
						makeSvg('M3 12h4l3-9 4 18 3-9h4'),
						'Telemetria em Tempo Real'
					]),
					E('p', { class: 'arks-section-desc' }, [
						'Leitura direta do motor eBPF no kernel a cada 2,5 segundos. Mostra quanto tempo real os pacotes esperam na fila de upload e se o switch est\u00e1 livre de engasgos.'
					])
				])
			]),
			E('div', { class: 'arks-metrics-grid' }, [
				E('div', { class: 'arks-metric' }, [
					E('div', { class: 'arks-metric-label' }, [ 'Atraso M\u00e9dio da Fila (Upload)' ]),
					mAvgVal,
					mAvgSub
				]),
				E('div', { class: 'arks-metric' }, [
					E('div', { class: 'arks-metric-label' }, [ 'Pacotes VIP Acelerados' ]),
					mVipVal,
					mVipSub
				]),
				E('div', { class: 'arks-metric' }, [
					E('div', { class: 'arks-metric-label' }, [ 'PPPoE Multi-Core' ]),
					mPppVal,
					mPppSub
				]),
				E('div', { class: 'arks-metric' }, [
					E('div', { class: 'arks-metric-label' }, [ 'Pausas no Switch (Hardware)' ]),
					mSwVal,
					mSwSub
				])
			]),
			E('div', { class: 'arks-hist-wrap' }, [
				E('div', { class: 'arks-hist-head' }, [
					E('span', { class: 'arks-hist-title' }, [ 'Distribui\u00e7\u00e3o do Tempo de Espera dos Pacotes Enviados' ]),
					histMeta
				]),
				E('div', { class: 'arks-hist-bar', role: 'img', 'aria-label': 'Distribui\u00e7\u00e3o percentual do atraso na fila' }, [
					segLt1, seg1_5, seg5_15, segGt15
				]),
				E('div', { class: 'arks-hist-legend' }, [
					E('span', { class: 'arks-legend-item' }, [ E('span', { class: 'arks-legend-swatch arks-seg-lt1' }), legLt1 ]),
					E('span', { class: 'arks-legend-item' }, [ E('span', { class: 'arks-legend-swatch arks-seg-1_5' }), leg1_5 ]),
					E('span', { class: 'arks-legend-item' }, [ E('span', { class: 'arks-legend-swatch arks-seg-5_15' }), leg5_15 ]),
					E('span', { class: 'arks-legend-item' }, [ E('span', { class: 'arks-legend-swatch arks-seg-gt15' }), legGt15 ])
				])
			])
		]);

		// --- 3. Quick Profile Presets ---
		var presetOrder = ['gamer', 'balanced', 'maxspeed', 'custom'];
		var presetCards = [];
		for (var pi = 0; pi < presetOrder.length; pi++) {
			(function(pid) {
				var p = GLOBAL_PRESETS[pid];
				var btn = E('button', {
					type: 'button',
					class: 'arks-preset-btn',
					'aria-pressed': 'false',
					click: function() {
						self._applyGlobalPreset(pid);
					}
				}, [
					E('div', { class: 'arks-preset-top' }, [
						E('span', { class: 'arks-preset-name' }, [ p.name ]),
						E('span', { class: 'arks-preset-tag' }, [ p.tag ])
					]),
					E('div', { class: 'arks-preset-vals' }, [ p.summary ]),
					E('div', { class: 'arks-preset-desc' }, [ p.desc ])
				]);
				self._presetBtns[pid] = btn;
				presetCards.push(btn);
			})(presetOrder[pi]);
		}

		var presetSection = E('section', { class: 'arks-section' }, [
			E('div', { class: 'arks-section-head' }, [
				E('div', { class: 'arks-section-title-wrap' }, [
					E('h3', { class: 'arks-section-title' }, [
						makeSvg('M12 2L2 7l10 5 10-5-10-5zM2 17l10 5 10-5M2 12l10 5 10-5'),
						'1. Perfil R\u00e1pido de Comportamento'
					]),
					E('p', { class: 'arks-section-desc' }, [
						'Clique em um perfil pronto para preencher automaticamente os tempos em ms e prioridades. Depois voc\u00ea ainda pode alterar qualquer campo manualmente.'
					])
				])
			]),
			E('div', { class: 'arks-presets-grid' }, presetCards)
		]);

		// --- 4. Speed, Framing & Engine Section ---
		var planSelect = E('select', { id: 'arks-speed-plan', class: 'arks-select', 'aria-label': 'Plano de velocidade predefinido' });
		for (var si = 0; si < SPEED_PLANS.length; si++) {
			planSelect.appendChild(E('option', { value: SPEED_PLANS[si].value }, [ SPEED_PLANS[si].label ]));
		}

		var dlInput = E('input', {
			id: 'arks-dl-mbps',
			type: 'number',
			class: 'arks-input arks-input-wide',
			min: '1',
			max: '100000',
			step: '1',
			placeholder: '855'
		});
		var ulInput = E('input', {
			id: 'arks-ul-mbps',
			type: 'number',
			class: 'arks-input arks-input-wide',
			min: '1',
			max: '100000',
			step: '1',
			placeholder: '775'
		});

		var dlErr = E('p', { id: 'arks-dl-err', class: 'arks-error-msg' }, []);
		var ulErr = E('p', { id: 'arks-ul-err', class: 'arks-error-msg' }, []);

		planSelect.addEventListener('change', function() {
			for (var j = 0; j < SPEED_PLANS.length; j++) {
				if (SPEED_PLANS[j].value === planSelect.value && SPEED_PLANS[j].dl) {
					dlInput.value = SPEED_PLANS[j].dl;
					ulInput.value = SPEED_PLANS[j].ul;
					markDirty(true);
					break;
				}
			}
		});

		function onSpeedManualInput() {
			var matched = 'custom';
			for (var j = 0; j < SPEED_PLANS.length; j++) {
				if (SPEED_PLANS[j].dl && String(dlInput.value) === SPEED_PLANS[j].dl && String(ulInput.value) === SPEED_PLANS[j].ul) {
					matched = SPEED_PLANS[j].value;
					break;
				}
			}
			planSelect.value = matched;
			markDirty(true);
		}
		dlInput.addEventListener('input', onSpeedManualInput);
		ulInput.addEventListener('input', onSpeedManualInput);

		var calcBtn = E('button', {
			type: 'button',
			class: 'arks-btn arks-btn-sm',
			click: function() {
				var curDl = parseFloat(String(dlInput.value).replace(',', '.'));
				var curUl = parseFloat(String(ulInput.value).replace(',', '.'));
				if (isFinite(curDl) && curDl > 0) dlInput.value = String(Math.round(curDl * 1.075));
				if (isFinite(curUl) && curUl > 0) ulInput.value = String(Math.round(curUl * 1.095));
				onSpeedManualInput();
				showBanner('ok', t('Taxa bruta estimada aplicada nos campos (compensa\u00e7\u00e3o de cabe\u00e7alho PPPoE/TCP). Clique em "Salvar e Aplicar" para ativar.'));
			}
		}, [ 'Compensar cabe\u00e7alho (+7,5% DL / +9,5% UL)' ]);

		var engineSelect = E('select', { id: 'arks-engine', class: 'arks-select', 'aria-label': 'Motor de controle de fila' }, [
			E('option', { value: 'ark_shaper' }, [ 'ARK Shaper v2 (eBPF + Rust 4 Pistas - Menor CPU e Anti-Torrent - Recomendado)' ]),
			E('option', { value: 'cake_mq' }, [ 'CAKE Multi-Fila (4 Pistas Cl\u00e1ssico no Upload e Download)' ])
		]);
		engineSelect.addEventListener('change', function() { markDirty(true); });

		var overheadField = buildPresetOrManualField({
			key: 'overhead_bytes',
			label: 'Cabe\u00e7alho da Operadora (Overhead)',
			unitHint: 'bytes (-64 a 256)',
			unit: 'bytes',
			min: -64,
			max: 256,
			step: 1,
			defaultManual: 44,
			numericCompare: true,
			options: OVERHEAD_OPTIONS,
			onChange: function() { markDirty(true); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'No modo Automático, lê o tipo da WAN (PPPoE, Fibra DHCP, VLAN ou Cabo) e ajusta sozinho os bytes de cabeçalho no upload e download quando a WAN muda.',
				' ',
				E('span', { id: 'arks-ov-auto-hint', style: 'font-weight:600;color:#38bdf8;' }, [])
			]
		});

		this._controls.planSelect = planSelect;
		this._controls.dlInput = dlInput;
		this._controls.ulInput = ulInput;
		this._controls.dlErr = dlErr;
		this._controls.ulErr = ulErr;
		this._controls.engineSelect = engineSelect;
		this._controls.overhead_bytes = overheadField;

		var speedSection = E('section', { class: 'arks-section' }, [
			E('div', { class: 'arks-section-head' }, [
				E('div', { class: 'arks-section-title-wrap' }, [
					E('h3', { class: 'arks-section-title' }, [
						makeSvg('M13 2L3 14h9l-1 8 10-12h-9l1-8z'),
						'2. Velocidade da Fibra e Motor de Fila'
					]),
					E('p', { class: 'arks-section-desc' }, [
						'Defina o limite que mant\u00e9m o controle da fila dentro do seu roteador (e n\u00e3o no equipamento da operadora). Voc\u00ea pode escolher um plano pronto ou digitar a velocidade manual.'
					])
				])
			]),
			E('div', { class: 'arks-fields-grid' }, [
				E('div', { class: 'arks-field arks-field-full' }, [
					E('div', { class: 'arks-label-row' }, [
						E('label', { class: 'arks-label', 'for': 'arks-speed-plan' }, [ 'Atalho de Plano (Predefinido ou Manual)' ]),
						E('span', { class: 'arks-unit-hint' }, [ '0,1 Mbps at\u00e9 100 Gbps' ])
					]),
					E('div', { class: 'arks-control-pair' }, [ planSelect ]),
					E('p', { class: 'arks-help' }, [
						E('strong', {}, [ 'O que faz: ' ]),
						'preenche rapidamente os campos de Download e Upload abaixo. O controle atua na taxa bruta do cabo (com cabe\u00e7alhos); por isso, para bater ~800/700 Mbps reais em testes, a taxa bruta costuma ficar entre 855/775 Mbps.'
					])
				]),
				E('div', { class: 'arks-field' }, [
					E('div', { class: 'arks-label-row' }, [
						E('label', { class: 'arks-label', 'for': 'arks-dl-mbps' }, [ 'Download Bruto (Mbps)' ]),
						E('span', { class: 'arks-unit-hint' }, [ 'ifb4pppoe-wan CAKE 4Q' ])
					]),
					E('div', { class: 'arks-control-pair' }, [ dlInput ]),
					dlErr,
					E('p', { class: 'arks-help' }, [
						E('strong', {}, [ 'Quando baixar: ' ]),
						'se o ping subir durante downloads pesados, reduza 15 a 30 Mbps para ficar abaixo do teto real da operadora.'
					])
				]),
				E('div', { class: 'arks-field' }, [
					E('div', { class: 'arks-label-row' }, [
						E('label', { class: 'arks-label', 'for': 'arks-ul-mbps' }, [ 'Upload Bruto (Mbps)' ]),
						E('span', { class: 'arks-unit-hint' }, [ 'pppoe-wan 4 Pistas' ])
					]),
					E('div', { class: 'arks-control-pair' }, [ ulInput ]),
					ulErr,
					E('p', { class: 'arks-help' }, [
						E('strong', {}, [ 'Quando baixar: ' ]),
						'se o ping oscilar durante envios para a nuvem (Drive, YouTube, backup), reduza 15 a 25 Mbps.'
					])
				]),
				E('div', { class: 'arks-field arks-field-full' }, [
					E('div', { class: 'arks-helper-row' }, [
						E('span', { class: 'arks-helper-text' }, [
							'Dica: se voc\u00ea digitou sua velocidade real desejada (ex: 800 / 700), clique ao lado uma vez para converter para taxa bruta com cabe\u00e7alho.'
						]),
						calcBtn
					])
				]),
				overheadField.node,
				E('div', { class: 'arks-field' }, [
					E('div', { class: 'arks-label-row' }, [
						E('label', { class: 'arks-label', 'for': 'arks-engine' }, [ 'Motor de Upload' ]),
						E('span', { class: 'arks-unit-hint' }, [ 'Troca ao vivo' ])
					]),
					E('div', { class: 'arks-control-pair' }, [ engineSelect ]),
					E('p', { class: 'arks-help' }, [
						E('strong', {}, [ 'O que faz: ' ]),
						'o ',
						E('strong', {}, [ 'ARK Shaper v2' ]),
						' roda direto em eBPF no kernel com menos CPU, via expressa VIP e escudo anti-Torrent. O ',
						E('strong', {}, [ 'CAKE Multi-Fila' ]),
						' \u00e9 a alternativa cl\u00e1ssica caso queira comparar lado a lado.'
					])
				])
			])
		]);

		// --- 5. Latency (ms) & Priorities Section ---
		var targetMsField = buildPresetOrManualField({
			key: 'target_ms',
			label: 'Meta de Ping da Fila (target_ms)',
			unitHint: 'ms (0,5 a 100)',
			unit: 'ms',
			min: 0.5,
			max: 100,
			step: 0.5,
			defaultManual: 3.0,
			numericCompare: true,
			options: TARGET_MS_OPTIONS,
			onChange: function() { markDirty(false); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'define quanto tempo de fila um upload pesado pode acumular antes do motor pisar no freio. ',
				E('strong', {}, [ 'Menor (2,5 a 3 ms): ' ]),
				'ping colado em +0/+1 ms em jogos e chamadas. ',
				E('strong', {}, [ 'Maior (5 a 8 ms): ' ]),
				'd\u00e1 mais folga para arquivos gigantes. O tempo de rea\u00e7\u00e3o ajusta sozinho (4x a meta).'
			]
		});

		var maxMsField = buildPresetOrManualField({
			key: 'max_ms',
			label: 'Teto Corta-Pico de Emerg\u00eancia (max_ms)',
			unitHint: 'ms (5 a 500)',
			unit: 'ms',
			min: 5,
			max: 500,
			step: 1,
			defaultManual: 20,
			numericCompare: true,
			options: MAX_MS_OPTIONS,
			onChange: function() { markDirty(false); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'\u00e9 o limite m\u00e1ximo que um pacote de tr\u00e1fego pesado pode esperar na fila. Se dezenas de conex\u00f5es explodirem juntas, o excesso acima desse teto \u00e9 descartado na hora para impedir picos altos de ping. ',
				E('strong', {}, [ 'Recomendado: ' ]),
				'25 ms (ou 12 ms no perfil Gamer).'
			]
		});

		var sparsePktField = buildPresetOrManualField({
			key: 'sparse_max_pkt',
			label: 'Tamanho M\u00e1ximo na Via Expressa VIP',
			unitHint: 'bytes (128 a 1800)',
			unit: 'bytes',
			min: 128,
			max: 1800,
			step: 10,
			defaultManual: 1600,
			numericCompare: true,
			options: SPARSE_PKT_OPTIONS,
			onChange: function() { markDirty(false); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'define at\u00e9 qual tamanho de pacote um aplicativo leve (jogos, voz, cliques, sondas de teste) pode usar a faixa VIP sem fila. Deixar em ',
				E('strong', {}, [ '1600 bytes (quadro completo)' ]),
				' protege tanto pacotes pequenos quanto quadros inteiros de videochamada e testes.'
			]
		});

		var gsoField = buildPresetOrManualField({
			key: 'gso_max_bytes',
			label: 'Tamanho do Vag\u00e3o de Pacotes (GSO)',
			unitHint: 'bytes (0=Auto ou 1500 a 65536)',
			unit: 'bytes',
			min: 1500,
			max: 65536,
			step: 1024,
			defaultManual: 16384,
			numericCompare: true,
			options: GSO_OPTIONS,
			onChange: function() { markDirty(true); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'controla o tamanho m\u00e1ximo de cada bloco que o kernel envia de uma vez para o cabo. Em ',
				E('strong', {}, [ 'Autom\u00e1tico' ]),
				', usa 16 KB at\u00e9 1.2G (evita micro-engasgos), 32 KB em 2.5G e 64 KB em 5G/10G (menos uso de CPU).'
			]
		});

		var swSparse = buildSwitch({
			key: 'sparse_boost',
			title: 'Via Expressa VIP (Sparse Boost)',
			descNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'identifica tr\u00e1fego interativo leve (jogos online, WhatsApp/Zoom, DNS, abertura de p\u00e1ginas) e faz esses pacotes passarem imediatamente na frente de uploads pesados.'
			],
			onChange: function() { markDirty(false); }
		});

		var swSwarm = buildSwitch({
			key: 'swarm_shield',
			title: 'Escudo Anti-Torrent e Enxame (Swarm Shield)',
			descNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'detecta programas que abrem dezenas de conex\u00f5es simult\u00e2neas pela mesma porta (BitTorrent, uTP, DHT, P2P) e rebaixa automaticamente para a fila de fundo, sem travar quem joga ou trabalha.'
			],
			onChange: function() { markDirty(false); }
		});

		var swEcn = buildSwitch({
			key: 'ecn',
			title: 'Freio Suave sem Perda (ECN)',
			descNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'marca um aviso no pacote pedindo ao aplicativo para reduzir o ritmo suavemente antes de descartar dados. Reduz retransmiss\u00f5es em navegadores e servidores modernos.'
			],
			onChange: function() { markDirty(false); }
		});

		this._controls.target_ms = targetMsField;
		this._controls.max_ms = maxMsField;
		this._controls.sparse_max_pkt = sparsePktField;
		this._controls.gso_max_bytes = gsoField;
		this._controls.sparse_boost = swSparse;
		this._controls.swarm_shield = swSwarm;
		this._controls.ecn = swEcn;

		var latencySection = E('section', { class: 'arks-section' }, [
			E('div', { class: 'arks-section-head' }, [
				E('div', { class: 'arks-section-title-wrap' }, [
					E('h3', { class: 'arks-section-title' }, [
						makeSvg('M12 6v6l4 2M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z'),
						'3. Controle de Lat\u00eancia (ms) e Prioridades do ARK Shaper'
					]),
					E('p', { class: 'arks-section-desc' }, [
						'Ajustes ao vivo do motor eBPF. Qualquer mudan\u00e7a aqui entra em vigor em 1 microssegundo no roteador, sem derrubar chamadas ou uploads em andamento.'
					])
				])
			]),
			E('div', { class: 'arks-fields-grid' }, [
				targetMsField.node,
				maxMsField.node,
				sparsePktField.node,
				gsoField.node
			]),
			E('div', { class: 'arks-switches-list' }, [
				swSparse.node,
				swSwarm.node,
				swEcn.node
			])
		]);

		// --- 6. Kernel ark7-lab Multi-Core & Multi-Gigabit Hardware Section ---
		var pppTxqSelect = E('select', { id: 'arks-ppp-txq', class: 'arks-select', 'aria-label': 'N\u00famero de pistas do PPPoE' }, [
			E('option', { value: '4' }, [ '4 Pistas: Distribui o upload nos 4 n\u00facleos da CPU (Recomendado)' ]),
			E('option', { value: '2' }, [ '2 Pistas: Divide em 2 n\u00facleos' ]),
			E('option', { value: '1' }, [ '1 Pista: Padr\u00e3o antigo do OpenWrt (concentra tudo no N\u00facleo 0)' ])
		]);
		pppTxqSelect.addEventListener('change', function() { markDirty(true); });

		var swPppFast = buildSwitch({
			key: 'ppp_fast_xmit',
			title: 'Caminho Direto PPPoE sem Trava (Lockless Fast-Path)',
			descNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'permite que os 4 n\u00facleos enviem pacotes PPPoE ao mesmo tempo sem esperar na mesma fila interna de trava do Linux. Reduz drasticamente o uso do N\u00facleo 0.'
			],
			onChange: function() { markDirty(true); }
		});

		var dsaMarginField = buildPresetOrManualField({
			key: 'dsa_qtx_margin_pct',
			label: 'Margem Anti-Gargalo do Switch (2.5G -> 1G / Multi-Gig)',
			unitHint: '% (0 ou 50 a 100)',
			unit: '%',
			min: 50,
			max: 100,
			step: 1,
			defaultManual: 96,
			numericCompare: true,
			options: DSA_MARGIN_OPTIONS,
			onChange: function() { markDirty(true); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'impede que o chip principal (2.5 Gbps interno) empurre rajadas mais r\u00e1pidas do que as portas LAN de 1 Gbps conseguem escoar, eliminando quadros de pausa (RxPause) e picos no teste combinado. Escala automaticamente para portas 10M, 100M, 1G, 2.5G, 5G e 10G.'
			]
		});

		var dsaBqlField = buildPresetOrManualField({
			key: 'dsa_bql',
			label: 'Limite de Fila da Placa de Rede (Switch BQL)',
			unitHint: 'bytes (Auto ou 16384 a 1048576)',
			unit: 'bytes',
			min: 16384,
			max: 1048576,
			step: 4096,
			defaultManual: 65536,
			numericCompare: false,
			options: DSA_BQL_OPTIONS,
			onChange: function() { markDirty(true); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'trava o tamanho m\u00e1ximo de dados acumulados no hardware antes do switch. Em ',
				E('strong', {}, [ 'Autom\u00e1tico' ]),
				', o kernel escolhe 64 KB para porta 1G, 160 KB para 2.5G, 320 KB para 5G e 640 KB para 10G.'
			]
		});

		var txDimField = buildPresetOrManualField({
			key: 'tx_dim_max_us',
			label: 'Tempo de Resposta de Interrup\u00e7\u00e3o TX (tx_dim_max_us)',
			unitHint: 'microssegundos (0 a 250)',
			unit: '\u00b5s',
			min: 0,
			max: 250,
			step: 5,
			defaultManual: 25,
			numericCompare: true,
			options: TX_DIM_OPTIONS,
			onChange: function() { markDirty(false); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'limita quanto tempo a placa de rede espera antes de avisar a CPU que concluiu um envio. Valores baixos (',
				E('strong', {}, [ '25 \u00b5s' ]),
				') deixam o jitter mais est\u00e1vel; 0 volta ao atraso din\u00e2mico de f\u00e1brica.'
			]
		});

		this._controls.ppp_tx_queues = pppTxqSelect;
		this._controls.ppp_fast_xmit = swPppFast;
		this._controls.dsa_qtx_margin_pct = dsaMarginField;
		this._controls.dsa_bql = dsaBqlField;
		this._controls.tx_dim_max_us = txDimField;

		var hwSection = E('section', { class: 'arks-section' }, [
			E('div', { class: 'arks-section-head' }, [
				E('div', { class: 'arks-section-title-wrap' }, [
					E('h3', { class: 'arks-section-title' }, [
						makeSvg('M4 4h16v16H4zM9 9h6v6H9zM9 1v3M15 1v3M9 20v3M15 20v3M20 9h3M20 14h3M1 9h3M1 14h3'),
						'4. Acelera\u00e7\u00e3o Multi-Core e Switch Multi-Gigabit (Kernel ark7)'
					]),
					E('p', { class: 'arks-section-desc' }, [
						'Controles exclusivos compilados dentro do seu kernel novo: distribui\u00e7\u00e3o de upload nos 4 n\u00facleos e prote\u00e7\u00e3o de hardware do switch MediaTek (10M at\u00e9 10G).'
					])
				])
			]),
			E('div', { class: 'arks-fields-grid' }, [
				E('div', { class: 'arks-field' }, [
					E('div', { class: 'arks-label-row' }, [
						E('label', { class: 'arks-label', 'for': 'arks-ppp-txq' }, [ 'Pistas de Upload PPPoE (Filas TX)' ]),
						E('span', { class: 'arks-unit-hint' }, [ 'Alterar reconecta WAN (~5s)' ])
					]),
					E('div', { class: 'arks-control-pair' }, [ pppTxqSelect ]),
					E('p', { class: 'arks-help' }, [
						E('strong', {}, [ 'O que faz: ' ]),
						'cria m\u00faltiplas pistas paralelas na discagem PPPoE para impedir que o N\u00facleo 0 bata 100% no upload. Alterar o n\u00famero de pistas pede confirma\u00e7\u00e3o pois reconecta o PPPoE por alguns segundos.'
					])
				]),
				txDimField.node,
				dsaMarginField.node,
				dsaBqlField.node
			]),
			E('div', { class: 'arks-switches-list' }, [ swPppFast.node ])
		]);

		// --- 7. Autorate Section ---
		var swAutorate = buildSwitch({
			key: 'autorate_enabled',
			title: 'Ativar Piloto Autom\u00e1tico de Velocidade (Autorate)',
			descNodes: [
				E('strong', {}, [ 'Quando usar: ' ]),
				'mantenha ',
				E('strong', {}, [ 'desligado' ]),
				' em fibra \u00f3ptica est\u00e1vel. Ative apenas se a sua internet oscila muito ao longo do dia (4G/5G, Starlink, r\u00e1dio ou operadora congestionada \u00e0 noite).'
			],
			onChange: function() {
				self._syncAutorateState();
				markDirty(true);
			}
		});

		var arMinInput = E('input', { id: 'arks-ar-min', type: 'number', class: 'arks-input arks-input-wide', min: '1', max: '100000', step: '1' });
		var arBaseInput = E('input', { id: 'arks-ar-base', type: 'number', class: 'arks-input arks-input-wide', min: '1', max: '100000', step: '1' });
		var arMaxInput = E('input', { id: 'arks-ar-max', type: 'number', class: 'arks-input arks-input-wide', min: '1', max: '100000', step: '1' });
		arMinInput.addEventListener('input', function() { markDirty(true); });
		arBaseInput.addEventListener('input', function() { markDirty(true); });
		arMaxInput.addEventListener('input', function() { markDirty(true); });

		var arIntervalField = buildPresetOrManualField({
			key: 'autorate_interval_ms',
			label: 'Intervalo de Leitura do Autorate',
			unitHint: 'ms (50 a 5000)',
			unit: 'ms',
			min: 50,
			max: 5000,
			step: 50,
			defaultManual: 200,
			numericCompare: true,
			options: AUTORATE_INTERVAL_OPTIONS,
			onChange: function() { markDirty(true); },
			helpNodes: [
				E('strong', {}, [ 'O que faz: ' ]),
				'de quanto em quanto tempo o piloto autom\u00e1tico mede o atraso da fila para decidir se aumenta ou reduz o limite de upload.'
			]
		});

		var autorateFieldsWrap = E('div', { class: 'arks-fields-grid arks-autorate-fields', style: 'margin-top:14px;' }, [
			E('div', { class: 'arks-field' }, [
				E('div', { class: 'arks-label-row' }, [
					E('label', { class: 'arks-label', 'for': 'arks-ar-min' }, [ 'Upload M\u00ednimo Garantido (Mbps)' ])
				]),
				E('div', { class: 'arks-control-pair' }, [ arMinInput ]),
				E('p', { class: 'arks-help' }, [ 'Piso m\u00ednimo que o piloto autom\u00e1tico nunca reduz abaixo, mesmo em hor\u00e1rios de pico.' ])
			]),
			E('div', { class: 'arks-field' }, [
				E('div', { class: 'arks-label-row' }, [
					E('label', { class: 'arks-label', 'for': 'arks-ar-base' }, [ 'Upload Base de Repouso (Mbps)' ])
				]),
				E('div', { class: 'arks-control-pair' }, [ arBaseInput ]),
				E('p', { class: 'arks-help' }, [ 'Velocidade para a qual o motor retorna suavemente quando a rede fica ociosa.' ])
			]),
			E('div', { class: 'arks-field' }, [
				E('div', { class: 'arks-label-row' }, [
					E('label', { class: 'arks-label', 'for': 'arks-ar-max' }, [ 'Upload M\u00e1ximo de Teto (Mbps)' ])
				]),
				E('div', { class: 'arks-control-pair' }, [ arMaxInput ]),
				E('p', { class: 'arks-help' }, [ 'Limite m\u00e1ximo que o piloto autom\u00e1tico tenta alcan\u00e7ar quando a fibra est\u00e1 totalmente livre.' ])
			]),
			arIntervalField.node
		]);

		this._controls.autorate_enabled = swAutorate;
		this._controls.autorate_min_mbps = arMinInput;
		this._controls.autorate_base_mbps = arBaseInput;
		this._controls.autorate_max_mbps = arMaxInput;
		this._controls.autorate_interval_ms = arIntervalField;
		this._autorateWrap = autorateFieldsWrap;

		var autorateSection = E('section', { class: 'arks-section' }, [
			E('div', { class: 'arks-section-head' }, [
				E('div', { class: 'arks-section-title-wrap' }, [
					E('h3', { class: 'arks-section-title' }, [
						makeSvg('M12 2v4M12 18v4M4.93 4.93l2.83 2.83M16.24 16.24l2.83 2.83M2 12h4M18 12h4M4.93 19.07l2.83-2.83M16.24 7.76l2.83-2.83'),
						'5. Piloto Autom\u00e1tico de Banda (Autorate - Opcional)'
					]),
					E('p', { class: 'arks-section-desc' }, [
						'Sobe e desce automaticamente o limite de upload conforme a folga real da conex\u00e3o. Ideal para links que mudam de velocidade ao longo do dia.'
					])
				])
			]),
			swAutorate.node,
			autorateFieldsWrap
		]);

		// --- 8. Sticky Action Bar ---
		var actionNote = E('div', { class: 'arks-action-note' }, [ 'Configura\u00e7\u00e3o sincronizada com o roteador.' ]);
		var resetBtn = E('button', {
			type: 'button',
			class: 'arks-btn',
			click: function() {
				self._restoreDefaults();
				showBanner('ok', t('Valores recomendados preenchidos no formul\u00e1rio. Clique em "Salvar e Aplicar Ao Vivo" para ativar.'));
			}
		}, [ 'Restaurar Recomendado' ]);
		var discardBtn = E('button', {
			type: 'button',
			class: 'arks-btn',
			click: function() {
				hideBanner();
				self._populateForm(self._data.config || {});
				self._dirty = false;
				self._updateActionNote();
			}
		}, [ 'Descartar' ]);
		var applyBtn = E('button', {
			type: 'button',
			class: 'arks-btn arks-btn-primary',
			click: function() {
				self._handleApply(showBanner);
			}
		}, [ 'Salvar e Aplicar Ao Vivo (Sem Queda)' ]);

		this._actionNote = actionNote;
		this._applyBtn = applyBtn;

		var actionBar = E('div', { class: 'arks-action-bar' }, [
			actionNote,
			E('div', { class: 'arks-action-buttons' }, [ resetBtn, discardBtn, applyBtn ])
		]);

		var root = E('div', { class: 'arks-page' }, [
			header,
			bannerEl,
			telemetrySection,
			presetSection,
			speedSection,
			latencySection,
			hwSection,
			autorateSection,
			actionBar
		]);

		// Initial populate + live telemetry paint
		this._populateForm(cfg);
		this._updateTelemetryDOM(this._data);
		if (!this._data.ok) {
			showBanner('err', 'N\u00e3o foi poss\u00edvel ler o controlador do ARK Shaper: ' + (this._data.error || 'erro desconhecido'));
		}

		// Live telemetry polling every 2.5s without touching form inputs
		poll.add(L.bind(function() {
			return this._refreshTelemetry(false);
		}, this), 2.5);

		tNode(root);
		return root;
	},

	_syncAutorateState: function() {
		if (!this._autorateWrap || !this._controls.autorate_enabled) return;
		var on = this._controls.autorate_enabled.getValue();
		this._autorateWrap.classList.toggle('is-disabled', !on);
	},

	_setPresetHighlight: function(pid) {
		this._activePreset = pid;
		var keys = Object.keys(this._presetBtns);
		for (var i = 0; i < keys.length; i++) {
			var k = keys[i];
			var active = (k === pid);
			this._presetBtns[k].classList.toggle('is-active', active);
			this._presetBtns[k].setAttribute('aria-pressed', active ? 'true' : 'false');
		}
	},

	_applyGlobalPreset: function(pid) {
		var p = GLOBAL_PRESETS[pid];
		this._setPresetHighlight(pid);
		if (!p || !p.values) {
			this._dirty = true;
			this._updateActionNote();
			return;
		}
		var v = p.values;
		this._controls.target_ms.setValue(v.target_ms);
		this._controls.max_ms.setValue(v.max_ms);
		this._controls.sparse_boost.setValue(v.sparse_boost);
		this._controls.sparse_max_pkt.setValue(v.sparse_max_pkt);
		this._controls.swarm_shield.setValue(v.swarm_shield);
		this._controls.ecn.setValue(v.ecn);
		this._controls.tx_dim_max_us.setValue(v.tx_dim_max_us);
		this._dirty = true;
		this._updateActionNote();
	},

	_detectMatchingPreset: function() {
		var t = parseFloat(this._controls.target_ms.getValue());
		var m = parseFloat(this._controls.max_ms.getValue());
		var sp = this._controls.sparse_boost.getValue();
		var spk = parseInt(this._controls.sparse_max_pkt.getValue(), 10);
		var sw = this._controls.swarm_shield.getValue();
		var ecn = this._controls.ecn.getValue();
		var tx = parseInt(this._controls.tx_dim_max_us.getValue(), 10);

		var checkList = ['gamer', 'balanced', 'maxspeed'];
		for (var i = 0; i < checkList.length; i++) {
			var pid = checkList[i];
			var v = GLOBAL_PRESETS[pid].values;
			if (Math.abs(t - parseFloat(v.target_ms)) < 0.05 &&
				Math.abs(m - parseFloat(v.max_ms)) < 0.1 &&
				sp === v.sparse_boost &&
				spk === v.sparse_max_pkt &&
				sw === v.swarm_shield &&
				ecn === v.ecn &&
				tx === v.tx_dim_max_us) {
				this._setPresetHighlight(pid);
				return;
			}
		}
		this._setPresetHighlight('custom');
	},

	_populateForm: function(c) {
		var dl = String(c.download_mbps != null ? c.download_mbps : '855');
		var ul = String(c.upload_mbps != null ? c.upload_mbps : '775');
		this._controls.dlInput.value = dl;
		this._controls.ulInput.value = ul;

		var planMatch = 'custom';
		for (var i = 0; i < SPEED_PLANS.length; i++) {
			if (SPEED_PLANS[i].dl === dl && SPEED_PLANS[i].ul === ul) {
				planMatch = SPEED_PLANS[i].value;
				break;
			}
		}
		this._controls.planSelect.value = planMatch;
		this._controls.engineSelect.value = c.engine || 'ark_shaper';
		var ovMode = c.overhead_mode || 'auto';
		if (ovMode === 'auto') {
			this._controls.overhead_bytes.setValue('auto');
		} else {
			this._controls.overhead_bytes.setValue(c.overhead_bytes != null ? c.overhead_bytes : 44);
		}
		var ovHint = (typeof document !== 'undefined') ? document.getElementById('arks-ov-auto-hint') : null;
		if (ovHint && c.detected_overhead_bytes != null) {
			ovHint.textContent = (ovMode === 'auto')
				? ('[' + t('Auto WAN ativo:') + ' ' + c.detected_overhead_bytes + ' B (' + String(c.detected_wan_proto || 'wan').toUpperCase() + ')]')
				: '';
		}
		this._controls.target_ms.setValue(c.target_ms != null ? normNumStr(c.target_ms, 1) : '5.0');
		this._controls.max_ms.setValue(c.max_ms != null ? normNumStr(c.max_ms, 1) : '25.0');
		this._controls.sparse_max_pkt.setValue(c.sparse_max_pkt != null ? c.sparse_max_pkt : 1600);
		this._controls.gso_max_bytes.setValue(c.gso_max_bytes != null ? c.gso_max_bytes : 0);
		this._controls.sparse_boost.setValue(c.sparse_boost !== false);
		this._controls.swarm_shield.setValue(c.swarm_shield !== false);
		this._controls.ecn.setValue(c.ecn !== false);

		this._controls.ppp_tx_queues.value = String(c.ppp_tx_queues || 4);
		this._controls.ppp_fast_xmit.setValue(c.ppp_fast_xmit !== false);
		this._controls.dsa_qtx_margin_pct.setValue(c.dsa_qtx_margin_pct != null ? c.dsa_qtx_margin_pct : 96);

		var bqlMode = c.dsa_bql_mode || 'auto';
		if (bqlMode === 'auto' || bqlMode === 'off') {
			this._controls.dsa_bql.setValue(bqlMode);
		} else {
			this._controls.dsa_bql.setValue(String(c.dsa_bql_max_bytes || 65536));
		}
		this._controls.tx_dim_max_us.setValue(c.tx_dim_max_us != null ? c.tx_dim_max_us : 25);

		this._controls.autorate_enabled.setValue(!!c.autorate_enabled);
		this._controls.autorate_min_mbps.value = String(c.autorate_min_mbps || '400');
		this._controls.autorate_base_mbps.value = String(c.autorate_base_mbps || ul);
		this._controls.autorate_max_mbps.value = String(c.autorate_max_mbps || '820');
		this._controls.autorate_interval_ms.setValue(c.autorate_interval_ms || 200);
		this._syncAutorateState();

		this._detectMatchingPreset();
	},

	_restoreDefaults: function() {
		this._populateForm({
			engine: 'ark_shaper',
			preset: 'balanced',
			download_mbps: this._controls.dlInput.value || '855',
			upload_mbps: this._controls.ulInput.value || '775',
			overhead_mode: 'auto',
			overhead_bytes: 44,
			target_ms: '5.0',
			max_ms: '25.0',
			gso_max_bytes: 0,
			sparse_boost: true,
			sparse_max_pkt: 1600,
			swarm_shield: true,
			ecn: true,
			autorate_enabled: false,
			autorate_min_mbps: '400',
			autorate_base_mbps: this._controls.ulInput.value || '775',
			autorate_max_mbps: '820',
			autorate_interval_ms: 200,
			ppp_tx_queues: 4,
			ppp_fast_xmit: true,
			dsa_qtx_margin_pct: 96,
			dsa_bql_mode: 'auto',
			dsa_bql_max_bytes: 65536,
			tx_dim_max_us: 25
		});
		this._dirty = true;
		this._updateActionNote();
	},

	_updateActionNote: function() {
		if (!this._actionNote) return;
		var liveTxq = (this._data.live && this._data.live.ppp_active_txq) || 4;
		var wantTxq = parseInt(this._controls.ppp_tx_queues.value, 10) || 4;
		if (this._dirty) {
			if (wantTxq !== liveTxq) {
				this._actionNote.textContent = 'Voc\u00ea alterou as pistas do PPPoE (' + liveTxq + ' -> ' + wantTxq + '). Ser\u00e1 pedida confirma\u00e7\u00e3o pois isso reconecta a WAN por ~5 segundos.';
			} else {
				this._actionNote.textContent = t('Existem alterações pendentes. Aplicar agora atualiza ao vivo sem derrubar sua conexão.');
			}
		} else {
			this._actionNote.textContent = t('Todos os parâmetros estão sincronizados e ativos no roteador.');
		}
	},

	_updateTelemetryDOM: function(data) {
		if (!data || !data.live) return;
		var lv = data.live;
		var kn = data.kernel || {};
		var r = this._telemetryRefs;

		var engLabel = lv.engine_active === 'ark_shaper'
			? (t('ARK Shaper v2 Ativo') + ' (' + fmtDec(lv.dl_rate_mbps || 0, 0) + ' / ' + fmtDec(lv.rate_mbps || 0, 0) + ' Mbps)')
			: (lv.engine_active === 'cake_mq' ? t('CAKE Multi-Fila 4Q Ativo') : t('Shaper Inativo'));
		r.badgeEngine.className = 'arks-badge ' + (lv.engine_active === 'none' ? 'arks-badge-warn' : 'arks-badge-ok');
		r.badgeEngine.textContent = '';
		r.badgeEngine.appendChild(E('span', { class: 'arks-dot' }, []));
		r.badgeEngine.appendChild(document.createTextNode(engLabel));

		r.badgeKernel.textContent = kn.ark_rev
			? ('Kernel ark' + kn.ark_rev + (kn.pppoe_mq_lockless ? ' | 4P In-Tree' : ''))
			: ('Kernel ' + (kn.release || 'OpenWrt'));

		if (kn.dependencies_ok === false && this._bannerEl) {
			this._bannerEl.className = 'arks-banner is-visible arks-banner-err';
			this._bannerEl.textContent = t('ARK Shaper v2 bloqueado — dependências ausentes:') + ' ' + (kn.missing_dependencies || 'ark-shaperd');
		}

		if (lv.engine_active === 'ark_shaper') {
			r.mAvgVal.textContent = fmtDec(lv.avg_sojourn_ms, 2) + ' ms';
			r.mAvgSub.textContent = t('Fila agora') + ': ' + fmtDec(lv.edt_backlog_ms, 2) + ' ms | ' + t('Meta') + ': ' + fmtDec(lv.target_ms, 1) + ' ms / ' + t('Teto') + ': ' + fmtDec(lv.max_ms, 0) + ' ms';
			r.mVipVal.textContent = fmtInt(lv.sparse_boosted);
			r.mVipSub.textContent = t('Enxames Torrent contidos') + ': ' + fmtInt(lv.swarm_demoted) + ' | ECN: ' + fmtInt(lv.ecn_marks);
		} else {
			r.mAvgVal.textContent = lv.engine_active === 'cake_mq' ? 'CAKE 4Q' : t('Desligado');
			r.mAvgSub.textContent = t('Mude para ARK Shaper v2 para telemetria detalhada em microssegundos.');
			r.mVipVal.textContent = '--';
			r.mVipSub.textContent = t('Ativo no motor ARK Shaper v2');
		}

		var fastP = Number(lv.ppp_fast_pkts) || 0;
		var slowP = Number(lv.ppp_slow_pkts) || 0;
		var totP = fastP + slowP;
		var pctFast = totP > 0 ? ((fastP * 100) / totP) : 100;
		var activeTxq = Number(lv.ppp_active_txq) || 1;
		r.mPppVal.textContent = activeTxq + ' ' + (activeTxq === 1 ? t('Pista') : t('Pistas')) + ' (' + fmtDec(pctFast, 2) + '%)';
		r.mPppSub.textContent = t('Rápidos') + ': ' + fmtInt(fastP) + ' | ' + t('Lentos') + ': ' + fmtInt(slowP);

		var rxP = Number(lv.switch_rx_pause) || 0;
		var txP = Number(lv.switch_tx_pause) || 0;
		var totPauses = rxP + txP;
		r.mSwVal.textContent = totPauses === 0 ? t('0 Pausas') : (fmtInt(totPauses) + ' ' + (totPauses === 1 ? t('Pausa') : t('Pausas')));
		var bqlLim = Number(lv.eth0_tx6_bql_limit) || 0;
		var bqlTxt = (bqlLim > 0 && bqlLim < 10000000) ? fmtBytes(bqlLim) : t('Padrão');
		r.mSwSub.textContent = t('Desde o boot') + ': RxPause ' + fmtInt(rxP) + ' | TxPause ' + fmtInt(txP) + ' | BQL: ' + bqlTxt;

		var h = lv.histogram || {};
		var h1 = Number(h.lt_1ms) || 0;
		var h2 = Number(h.ms_1_5) || 0;
		var h3 = Number(h.ms_5_15) || 0;
		var h4 = Number(h.gt_15ms) || 0;
		var hSum = h1 + h2 + h3 + h4;
		r.histMeta.textContent = fmtInt(lv.tx_pkts || 0) + ' ' + t('pacotes') + ' (' + fmtBytes(lv.wire_bytes || 0) + ' ' + t('enviados') + ')';
		if (hSum > 0) {
			var p1 = (h1 * 100) / hSum;
			var p2 = (h2 * 100) / hSum;
			var p3 = (h3 * 100) / hSum;
			var p4 = (h4 * 100) / hSum;
			r.segLt1.style.flexBasis = p1.toFixed(2) + '%';
			r.seg1_5.style.flexBasis = p2.toFixed(2) + '%';
			r.seg5_15.style.flexBasis = p3.toFixed(2) + '%';
			r.segGt15.style.flexBasis = p4.toFixed(2) + '%';
			r.legLt1.textContent = '< 1 ms: ' + fmtDec(p1, 1) + '%';
			r.leg1_5.textContent = t('1 a 5 ms') + ': ' + fmtDec(p2, 1) + '%';
			r.leg5_15.textContent = t('5 a 15 ms') + ': ' + fmtDec(p3, 1) + '%';
			r.legGt15.textContent = '> 15 ms: ' + fmtDec(p4, 1) + '%';
		}
	},

	_refreshTelemetry: function(forceNotice) {
		var self = this;
		return execCtl(['status']).then(function(res) {
			if (res && res.ok) {
				self._data = res;
				self._updateTelemetryDOM(res);
				if (forceNotice) {
					ui.addNotification(null, E('p', {}, [ t('Telemetria atualizada com sucesso.') ]), 'info');
				}
			}
		});
	},

	_validateAll: function() {
		var ok = true;
		var dl = parseFloat(String(this._controls.dlInput.value).replace(',', '.'));
		var ul = parseFloat(String(this._controls.ulInput.value).replace(',', '.'));

		if (!isFinite(dl) || dl < 1 || dl > 100000) {
			this._controls.dlInput.classList.add('is-invalid');
			this._controls.dlErr.textContent = 'Informe um Download entre 1 e 100000 Mbps.';
			this._controls.dlErr.classList.add('is-visible');
			ok = false;
		} else {
			this._controls.dlInput.classList.remove('is-invalid');
			this._controls.dlErr.classList.remove('is-visible');
		}

		if (!isFinite(ul) || ul < 1 || ul > 100000) {
			this._controls.ulInput.classList.add('is-invalid');
			this._controls.ulErr.textContent = 'Informe um Upload entre 1 e 100000 Mbps.';
			this._controls.ulErr.classList.add('is-visible');
			ok = false;
		} else {
			this._controls.ulInput.classList.remove('is-invalid');
			this._controls.ulErr.classList.remove('is-visible');
		}

		var fields = ['overhead_bytes', 'target_ms', 'max_ms', 'sparse_max_pkt', 'gso_max_bytes', 'dsa_qtx_margin_pct', 'dsa_bql', 'tx_dim_max_us', 'autorate_interval_ms'];
		for (var i = 0; i < fields.length; i++) {
			if (!this._controls[fields[i]].validate()) ok = false;
		}

		var tVal = parseFloat(this._controls.target_ms.getValue());
		var mVal = parseFloat(this._controls.max_ms.getValue());
		if (isFinite(tVal) && isFinite(mVal) && mVal < tVal) {
			ok = false;
			if (this._bannerEl) {
				this._bannerEl.className = 'arks-banner is-visible arks-banner-err';
				this._bannerEl.textContent = 'O Teto Corta-Pico (max_ms) precisa ser maior ou igual \u00e0 Meta de Ping (target_ms).';
			}
		}

		return ok;
	},

	_collectApplyArgs: function(allowReconnect) {
		var bqlRaw = this._controls.dsa_bql.getValue();
		var bqlMode = 'manual';
		var bqlBytes = '65536';
		if (bqlRaw === 'auto') {
			bqlMode = 'auto';
			bqlBytes = '65536';
		} else if (bqlRaw === 'off') {
			bqlMode = 'off';
			bqlBytes = '0';
		} else {
			bqlMode = 'manual';
			bqlBytes = String(Math.round(Number(bqlRaw) || 65536));
		}

		return [
			'apply',
			'enabled=1',
			'engine=' + this._controls.engineSelect.value,
			'preset=' + this._activePreset,
			'download_mbps=' + normNumStr(this._controls.dlInput.value, 0),
			'upload_mbps=' + normNumStr(this._controls.ulInput.value, 0),
			'overhead_mode=' + (this._controls.overhead_bytes.getValue() === 'auto' ? 'auto' : 'manual'),
			'overhead_bytes=' + (this._controls.overhead_bytes.getValue() === 'auto' ? 'auto' : normNumStr(this._controls.overhead_bytes.getValue(), 0)),
			'target_ms=' + normNumStr(this._controls.target_ms.getValue(), 1),
			'max_ms=' + normNumStr(this._controls.max_ms.getValue(), 1),
			'gso_max_bytes=' + normNumStr(this._controls.gso_max_bytes.getValue(), 0),
			'sparse_boost=' + (this._controls.sparse_boost.getValue() ? '1' : '0'),
			'sparse_max_pkt=' + normNumStr(this._controls.sparse_max_pkt.getValue(), 0),
			'swarm_shield=' + (this._controls.swarm_shield.getValue() ? '1' : '0'),
			'ecn=' + (this._controls.ecn.getValue() ? '1' : '0'),
			'autorate_enabled=' + (this._controls.autorate_enabled.getValue() ? '1' : '0'),
			'autorate_min_mbps=' + normNumStr(this._controls.autorate_min_mbps.value || '400', 0),
			'autorate_base_mbps=' + normNumStr(this._controls.autorate_base_mbps.value || this._controls.ulInput.value, 0),
			'autorate_max_mbps=' + normNumStr(this._controls.autorate_max_mbps.value || '820', 0),
			'autorate_interval_ms=' + normNumStr(this._controls.autorate_interval_ms.getValue(), 0),
			'ppp_tx_queues=' + this._controls.ppp_tx_queues.value,
			'ppp_fast_xmit=' + (this._controls.ppp_fast_xmit.getValue() ? '1' : '0'),
			'dsa_qtx_margin_pct=' + normNumStr(this._controls.dsa_qtx_margin_pct.getValue(), 0),
			'dsa_bql_mode=' + bqlMode,
			'dsa_bql_max_bytes=' + bqlBytes,
			'tx_dim_max_us=' + normNumStr(this._controls.tx_dim_max_us.getValue(), 0),
			'allow_reconnect=' + (allowReconnect ? '1' : '0')
		];
	},

	_confirmReconnectModal: function(fromTxq, toTxq, onConfirm) {
		var sec = 2;
		var confirmBtn = E('button', {
			type: 'button',
			class: 'arks-btn arks-btn-primary',
			disabled: 'disabled',
			click: function() {
				ui.hideModal();
				onConfirm();
			}
		}, [ 'Confirmar (' + sec + 's)...' ]);

		var timer = window.setInterval(function() {
			sec -= 1;
			if (sec <= 0) {
				window.clearInterval(timer);
				confirmBtn.disabled = false;
				confirmBtn.textContent = 'Confirmar e Reconectar PPPoE';
			} else {
				confirmBtn.textContent = 'Confirmar (' + sec + 's)...';
			}
		}, 1000);

		ui.showModal('Reconectar PPPoE para alterar pistas?', [
			E('p', { style: 'margin:0 0 12px; line-height:1.5;' }, [
				'Voc\u00ea alterou as pistas de upload do PPPoE de ',
				E('strong', {}, [ String(fromTxq) ]),
				' para ',
				E('strong', {}, [ String(toTxq) ]),
				'. Essa mudan\u00e7a exige recriar a interface PPPoE, pausando a internet por cerca de 5 segundos.'
			]),
			E('div', { style: 'display:flex; gap:8px; justify-content:flex-end; margin-top:16px;' }, [
				E('button', {
					type: 'button',
					class: 'arks-btn',
					click: function() {
						window.clearInterval(timer);
						ui.hideModal();
					}
				}, [ 'Cancelar' ]),
				confirmBtn
			])
		]);
	},

	_handleApply: function(showBanner) {
		var self = this;
		if (this._busy) return;
		if (this._controls.engineSelect.value === 'ark_shaper' && this._data && this._data.kernel && this._data.kernel.dependencies_ok === false) {
			showBanner('err', t('ARK Shaper v2 bloqueado — dependências ausentes:') + ' ' + (this._data.kernel.missing_dependencies || 'ark-shaperd'));
			return;
		}
		if (!this._validateAll()) {
			showBanner('err', t('Corrija os campos destacados em vermelho antes de aplicar.'));
			return;
		}

		var liveTxq = (this._data.live && this._data.live.ppp_active_txq) || 4;
		var wantTxq = parseInt(this._controls.ppp_tx_queues.value, 10) || 4;

		if (wantTxq !== liveTxq) {
			this._confirmReconnectModal(liveTxq, wantTxq, function() {
				self._executeApply(true, showBanner);
			});
			return;
		}
		this._executeApply(false, showBanner);
	},

	_executeApply: function(allowReconnect, showBanner) {
		var self = this;
		this._busy = true;
		this._applyBtn.disabled = true;
		this._applyBtn.textContent = allowReconnect ? 'Aplicando e reconectando...' : 'Aplicando ao vivo...';

		execCtl(this._collectApplyArgs(allowReconnect)).then(function(res) {
			self._busy = false;
			self._applyBtn.disabled = false;
			self._applyBtn.textContent = t('Salvar e Aplicar Ao Vivo (Sem Queda)');

			if (!res || !res.ok) {
				showBanner('err', 'Erro ao aplicar: ' + ((res && res.error) ? res.error : 'falha desconhecida'));
				return;
			}
			self._data = res;
			self._dirty = false;
			self._populateForm(res.config || {});
			self._updateTelemetryDOM(res);
			self._updateActionNote();
			showBanner('ok', t(allowReconnect
				? 'Configuração salva e PPPoE reconectado com as novas pistas.'
				: 'Configuração salva e aplicada ao vivo com zero queda de conexão!'));
		});
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
