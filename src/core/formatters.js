var _t = (typeof _t === 'function') ? _t : function(s) { return typeof translateText === 'function' ? translateText(s) : s; };
function arkEscapeHtml(val){
	return String(val == null ? '' : val)
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/>/g, '&gt;')
		.replace(/"/g, '&quot;')
		.replace(/'/g, '&#39;');
}
function _arkDictLookup(dict, key) {
	if (typeof arkI18nLookup === 'function') return arkI18nLookup(dict, key);
	if (!dict || key == null || !Object.prototype.hasOwnProperty.call(dict, key)) return undefined;
	const v = dict[key];
	return typeof v === 'string' && v ? v : undefined;
}
function translateText(value){
	let s=String(value==null?'':value);
	if (!s) return s;

	const leadMatch = s.match(/^\s*/);
	const trailMatch = s.match(/\s*$/);
	const lead = leadMatch ? leadMatch[0] : '';
	const trail = trailMatch ? trailMatch[0] : '';
	const trimmed = s.slice(lead.length, s.length - (trail ? trail.length : 0));
	if (!trimmed) return s;

	const iconMatch = trimmed.match(/^((?:[\uD800-\uDBFF][\uDC00-\uDFFF]|\uFE0F|[\u2000-\u3300]|\uD83C[\uDF00-\uDFFF]|\uD83D[\uDC00-\uDE4F]|\uD83E[\uDD00-\uDDFF]|[\u2600-\u27BF]|●|↓|↑)\s*)+/);
	const iconPrefix = iconMatch ? iconMatch[0] : '';
	const coreText = iconPrefix ? trimmed.slice(iconPrefix.length) : trimmed;
	const normCore = coreText.replace(/\u2011/g, '-');
	const normTrimmed = trimmed.replace(/\u2011/g, '-');

	const ptCore = coreText
		.replace(/^TLS_NO_CA(?:\s*[:\-]\s*(.*))?$/i, function(_, d){ return 'Certificados CA do sistema ausentes (instale ca-bundle para verificar HTTPS com segurança).' + (d ? ' (' + d.trim() + ')' : ''); })
		.replace(/^TLS_CLOCK(?:\s*[:\-]\s*(.*))?$/i, function(_, d){ return 'Relógio do roteador dessincronizado (sincronize o NTP para validar o certificado TLS).' + (d ? ' (' + d.trim() + ')' : ''); })
		.replace(/^TLS_POLICY(?:\s*[:\-]\s*(.*))?$/i, function(_, d){ return 'Bloqueio de política TLS (somente URLs HTTPS válidas sem espaços ou cabeçalhos inválidos).' + (d ? ' (' + d.trim() + ')' : ''); })
		.replace(/^HTTP_404(?:\s*[:\-]\s*(.*))?$/i, function(_, d){ return 'Pacote ou release não encontrado no GitHub (HTTP 404).' + (d ? ' (' + d.trim() + ')' : ''); })
		.replace(/^HTTP_403_RATELIMIT(?:\s*[:\-]\s*(.*))?$/i, function(_, d){ return 'Limite de requisições da API do GitHub atingido (HTTP 403). Tente novamente em alguns minutos ou use instalação manual.' + (d ? ' (' + d.trim() + ')' : ''); })
		.replace(/^UCLIENT_CSP_TIMEOUT(?:\s*[:\-]\s*(.*))?$/i, function(_, d){ return 'Falha no uclient-fetch com resposta HTTPS do GitHub; tente novamente ou use instalação manual.' + (d ? ' (' + d.trim() + ')' : ''); })
		.replace(/^NET_TIMEOUT(?:\s*[:\-]\s*(.*))?$/i, function(_, d){ return 'Tempo limite de conexão esgotado ao baixar do GitHub.' + (d ? ' (' + d.trim() + ')' : ''); })
		.replace(/^NET_ERROR(?:\s*[:\-]\s*(.*))?$/i, function(_, d){ return 'Falha de rede ao conectar ao GitHub.' + (d ? ' (' + d.trim() + ')' : ''); })
		.replace(/^Fatal error: Failed to download (.+?) with valid TLS verification \((.+)\)\.$/, 'Erro fatal: Falha ao baixar $1 com verificação TLS válida ($2).')
		.replace(/\(TLS_NO_CA(?:\s*[:\-]\s*[^)]*)?\)/gi, '(Certificados CA do sistema ausentes)')
		.replace(/\(TLS_CLOCK(?:\s*[:\-]\s*[^)]*)?\)/gi, '(Relógio do roteador dessincronizado)')
		.replace(/\(TLS_POLICY(?:\s*[:\-]\s*[^)]*)?\)/gi, '(Bloqueio de política TLS)')
		.replace(/\(HTTP_404(?:\s*[:\-]\s*[^)]*)?\)/gi, '(HTTP 404 não encontrado)')
		.replace(/\(HTTP_403_RATELIMIT(?:\s*[:\-]\s*[^)]*)?\)/gi, '(Limite da API do GitHub HTTP 403)')
		.replace(/\(UCLIENT_CSP_TIMEOUT(?:\s*[:\-]\s*[^)]*)?\)/gi, '(Falha uclient-fetch CSP HTTPS)')
		.replace(/\(NET_TIMEOUT(?:\s*[:\-]\s*[^)]*)?\)/gi, '(Tempo limite de conexão esgotado)')
		.replace(/\(NET_ERROR(?:\s*[:\-]\s*[^)]*)?\)/gi, '(Falha de rede ao conectar)')
		.replace(/^Package manager unavailable$/, 'Gerenciador de pacotes indisponível')
		.replace(/^Package asset unavailable$/, 'Arquivo de pacote indisponível')
		.replace(/^GitHub Releases unreachable$/, 'Não foi possível consultar o GitHub Releases')
		.replace(/^Update package asset unavailable$/, 'Pacote de atualização indisponível')
		.replace(/^Update failed\.$/, 'Falha na atualização.')
		.replace(/^Downgrade blocked: installed version \((.+)\) is newer than release \((.+)\)\.$/, 'Downgrade bloqueado: a versão instalada ($1) é mais recente que o release ($2).')
		.replace(/^Insufficient \/overlay flash space: only (\d+) KB free \(minimum (\d+) KB required\)\.$/, 'Espaço insuficiente na Flash (/overlay): apenas $1 KB livres (mínimo necessário: $2 KB).')
		.replace(/^Update downloaded, but installed version remains older \((.+) < (.+)\)\. Release asset may be outdated or rejected by package manager\.$/, 'Atualização baixada, mas a versão instalada continua antiga ($1 < $2). O arquivo do release pode estar desatualizado ou rejeitado pelo gerenciador.')
		.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: downgrade blocked \(installed=(.+) downloaded=(.+)\)\.$/, 'BLOQUEIO DE SEGURANÇA: downgrade bloqueado (instalada=$1 baixada=$2).')
		.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: missing resolved release tag or sha256sum for (.+) \(used_latest_fallback=(.+)\)\.$/, 'BLOQUEIO DE SEGURANÇA: tag do release ou sha256sum ausente para $1 (used_latest_fallback=$2).')
		.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: failed to download (.+) with strict TLS\.$/, 'BLOQUEIO DE SEGURANÇA: falha ao baixar $1 com TLS estrito.')
		.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: asset (.+) missing in (.+)\.$/, 'BLOQUEIO DE SEGURANÇA: asset $1 ausente em $2.')
		.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: SHA-256 mismatch for (.+) \(expected=(.+) got=(.+)\)\.$/, 'BLOQUEIO DE SEGURANÇA: SHA-256 divergente para $1 (esperado=$2 obtido=$3).')
		.replace(/^IRQ Balance is unnecessary and contraindicated on this hardware: interrupts and DMA rings are distributed natively in silicon\.$/, 'O IRQ Balance é desnecessário e contraindicado neste hardware: interrupções e anéis de DMA são distribuídos nativamente em silício.')
		.replace(/^irqbalance cannot be enabled on routers with native hardware Ethernet\/PPE queues\.$/, 'O irqbalance não pode ser ativado em roteadores com filas Ethernet/PPE nativas em hardware.')
		.replace(/^Skipping irqbalance: hardware handles queues natively in silicon\.$/, 'Ignorando irqbalance: o hardware gerencia as filas nativamente em silício.')
		.replace(/^Downloading from GitHub Release v(.+)\.\.\.$/, 'Baixando do GitHub Release v$1...')
		.replace(/^Downloading primary URL: (.+)$/, 'Baixando URL principal: $1')
		.replace(/^Fallback downloading from releases\/latest\.\.\.$/, 'Baixando fallback de releases/latest...')
		.replace(/^Downloading (.+) via GitHub Release Asset API\.\.\.$/, 'Baixando $1 via API de Assets do GitHub Release...')
		.replace(/^Installed version after update: (.+)$/, 'Versão instalada após a atualização: $1')
		.replace(/^Blocked: hardware distributes interrupts natively in silicon\.$/, 'Bloqueado: o hardware distribui interrupções nativamente em silício.')
		.replace(/^Hardware tuning applied$/, 'Calibração de hardware aplicada')
		.replace(/^QSDK coldboot busy$/, 'Rádio Qualcomm QSDK ainda inicializando (coldboot); aguarde alguns segundos')
		.replace(/^No remote IP$/, 'IP remoto não identificado')
		.replace(/^Access restricted to local LAN\/Mesh peers$/, 'Acesso restrito a dispositivos locais da rede LAN/Mesh')
		.replace(/^Cluster bearer token restricted to leases sync; open 180s pairing window on Master to export Wi-Fi\/Mesh credentials\.$/, 'Token do cluster restrito à sincronização de leases; abra a janela de pareamento de 180s no Mestre para exportar credenciais Wi-Fi/Mesh.')
		.replace(/^mesh_80211s_floor_-65dbm$/, 'Piso do backhaul Mesh 802.11s (-65 dBm)')
		.replace(/^chd_floor_locked:(.+?)dBm$/, 'Piso de potência TX travado: $1 dBm')
		.replace(/^auto_revert:\+2dB\((.+)\)$/, 'Reversão automática (+2 dB) por cliente fraco: $1')
		.replace(/^chd_boost:\+3dB\((.+)\)$/, 'Reforço emergencial (+3 dB) por cliente fraco: $1')
		.replace(/^chd_veto:(.+?)\((.+)\)$/, 'Proteção CHD ($1): $2')
		.replace(/^STA (.+?) tx_failed (.+)$/, 'STA $1 falha TX $2')
		.replace(/^STA (.+?) retries (.+)$/, 'STA $1 retentativas $2')
		.replace(/^STARTING$/, 'Iniciando')
		.replace(/^PREFLIGHT$/, 'Pré-verificação')
		.replace(/^CONNECTIVITY$/, 'Conectividade')
		.replace(/^PREPARING$/, 'Preparando')
		.replace(/^INSTALLING$/, 'Instalando')
		.replace(/^VERIFYING$/, 'Verificando')
		.replace(/^CONFIGURING$/, 'Configurando')
		.replace(/^COMPLETED$/, 'Concluído')
		.replace(/^ARK_KERNEL_NO_BTF$/, 'Kernel ARK sem suporte BTF (/sys/kernel/btf/vmlinux): Full Cone eBPF indisponível neste build (comum em roteadores 16 MB); mantendo Cone EIM + UPnP/DMZ.');

	if (typeof dashboardLanguage === 'undefined' || dashboardLanguage === 'pt-br') {
		return ptCore !== coreText ? (lead + iconPrefix + ptCore + trail) : s;
	}

	if (dashboardLanguage === 'en') {
		const dict = (typeof EN !== 'undefined' && EN) ? EN : null;
		if (dict) {
			let hit;
			if ((hit = _arkDictLookup(dict, s))) return hit;
			if ((hit = _arkDictLookup(dict, trimmed))) return lead + hit + trail;
			if ((hit = _arkDictLookup(dict, normTrimmed))) return lead + hit + trail;
			if (iconPrefix && (hit = _arkDictLookup(dict, coreText))) return lead + iconPrefix + hit + trail;
			if (iconPrefix && (hit = _arkDictLookup(dict, normCore))) return lead + iconPrefix + hit + trail;
			if (ptCore !== coreText && (hit = _arkDictLookup(dict, ptCore))) return lead + iconPrefix + hit + trail;
		}
		let t = ptCore;
		t = t
			.replace(/^Total recebido: /, 'Total received: ')
			.replace(/^Total enviado: /, 'Total sent: ')
			.replace(/^Pico /, 'Peak ')
			.replace(/ amostras • /, ' samples • ')
			.replace(/ amostra • /, ' sample • ')
			.replace(/ até agora$/, ' so far')
			.replace(/ conectado(s)? no Wi-Fi • /, ' connected on Wi-Fi • ')
			.replace(/ conectado(s)? no Wi-Fi$/, ' connected on Wi-Fi')
			.replace(/ conectado(s)?$/, ' connected')
			.replace(/ no cabo$/, ' wired')
			.replace(/ neste ponto • /, ' on this node • ')
			.replace(/ na rede$/, ' on network')
			.replace(/ no Wi-Fi • /, ' on Wi-Fi • ')
			.replace(/ no Wi-Fi$/, ' on Wi-Fi')
			.replace(/Canal /g, 'Channel ')
			.replace(/, Centro /g, ', Center ')
			.replace(/ • automático/g, ' • automatic')
			.replace(/ • manual/g, ' • manual')
			.replace(/ • ocupação /g, ' • occupancy ')
			.replace(/^Ruído:/, 'Noise:')
			.replace(/ visitantes$/, ' guests')
			.replace(/ ATIVAS?$/, ' ACTIVE')
			.replace(/^Ligado • /, 'On • ')
			.replace(/^Desligado • /, 'Off • ')
			.replace(/ canais definidos manualmente/, ' manually selected channels')
			.replace(/ o roteador escolhe os canais/, ' the router selects channels')
			.replace(/^LIGADA$/, 'ON')
			.replace(/^DESLIGADA$/, 'OFF')
			.replace(/^\s*Recolher\s*[▴▲^]?\s*$/, 'Collapse ▴')
			.replace(/^\s*Expandir\s*[▾▼v]?\s*$/, 'Expand ▾')
			.replace(/^PADRÃO$/, 'DEFAULT')
			.replace(/^Ativo • /, 'Active • ')
			.replace(/^Desativado • /, 'Disabled • ')
			.replace(/^Conectado$/, 'Connected')
			.replace(/^Ativo \((:\d+)\)$/, 'Active ($1)')
			.replace(/^(\d+) ativos \((\d+) total\)$/, '$1 active ($2 total)')
			.replace(/^Cliente VPN \(Conectado\)$/, 'VPN Client (Connected)')
			.replace(/^Túnel Cliente conectado a (.+?)\. O tráfego do roteador está protegido via VPN\.$/, 'Client tunnel connected to $1. Router traffic is protected via VPN.')
			.replace(/^WAN(\d+) limites$/, 'WAN$1 limits')
			.replace(/^Visitantes com upload limitado/, 'Guests with limited upload')
			.replace(/^ATIVO \(LOCAL\)$/, 'ACTIVE (LOCAL)')
			.replace(/^CLIENTE CONECTADO$/, 'CLIENT CONNECTED')
			.replace(/(\d+)\s+otimização ativa • toque para configurar/g, '$1 active optimization • tap to configure')
			.replace(/(\d+)\s+otimizações ativas • toque para configurar/g, '$1 active optimizations • tap to configure')
			.replace(/Controles de estabilidade e memória para eventos • toque para configurar/g, 'Stability and memory controls for events • tap to configure')
			.replace(/(\d+)\s+conexões ativas no NAT • (\d+)% da tabela/g, '$1 active NAT connections • $2% of table')
			.replace(/Controla a tabela de conexões ativas do firewall e a reciclagem de conexões mortas \(padrão de 1 hora ativo\)\./g, 'Controls the active firewall connection table and stale connection cleanup (1-hour default active).')
			.replace(/Tabela dimensionada para ([\d\.]+) conexões\./g, 'Table sized for $1 connections.')
			.replace(/Expande a tabela para ([\d\.]+) conexões simultâneas\./g, 'Expands table to $1 concurrent connections.')
			.replace(/• lista aberta/g, '• open list')
			.replace(/• lista recolhida/g, '• collapsed list')
			.replace(/• modo vigília/g, '• standby mode')
			.replace(/• modo repouso/g, '• idle mode')
			.replace(/• modo econômico/g, '• eco mode')
			.replace(/• modo turbo/g, '• turbo mode')
			.replace(/sessão de (\d+) horas • atualização a cada (\d+) segundo(s)?/g, '$1-hour session • updates every $2 second$3')
			.replace(/Encendido hace /g, 'Up for ')
			.replace(/Ligado há /g, 'Up for ')
			.replace(/(\d+)% em uso • (.+)/g, '$1% used • $2')
			.replace(/livre ([\d\.]+\s+[KMGTP]?B) \/ total ([\d\.]+\s+[KMGTP]?B)/g, '$1 free / $2 total')
			.replace(/Flash Interna • livre ([\d\.]+\s+[KMGTP]?B)/g, 'Internal Flash • $1 free')
			.replace(/ • livre ([\d\.]+\s+[KMGTP]?B)/g, ' • $1 free')
			.replace(/^CRÍTICO PARA (.*)$/, 'CRITICAL FOR $1')
			.replace(/^RECOMENDADO PARA (.*)$/, 'RECOMMENDED FOR $1')
			.replace(/^ROTEADORES <= 16MB(.*)$/, 'ROUTERS <= 16MB$1')
			.replace(/Resolução local gerenciada pelo (.+?)\. O modo All-Servers está desativado para impedir que servidores públicos recebam requisições simultâneas e burlem suas listas de filtros\./g, 'Local resolution managed by $1. All-Servers mode is disabled to prevent public servers from receiving simultaneous requests and bypassing filter lists.')
			.replace(/A distribuição já está ativa na (WAN\d*)\. Desative na \1 primeiro para ativar aqui\./g, 'IPv6 distribution is already active on $1. Disable it on $1 first to enable here.')
			.replace(/^Conectar Cliente: /, 'Connect Client: ')
			.replace(/^Excluir /, 'Delete ')
			.replace(/^Alterar senha — /, 'Change password — ')
			.replace(/^Alvo: /, 'Target: ')
			.replace(/^Tempo estimado: ~(\d+)s • Outras ações bloqueadas até concluir$/, 'Estimated time: ~$1s • Other actions locked until complete')
			.replace(/^Abrindo novo endereço: (.+)$/, 'Opening new address: $1')
			.replace(/^Código de saída (\d+)$/, 'Exit code $1')
			.replace(/^(\d+) Núcleos$/, '$1 Cores')
			.replace(/^(\d+) sensores • estável$/, '$1 sensors • stable')
			.replace(/^Repasse NDP • (.+)$/, 'NDP Relay • $1')
			.replace(/^(.+) \(Seletivo\)$/, '$1 (Selective)')
			.replace(/^(.+) \(ULA Local\)$/, '$1 (Local ULA)')
			.replace(/^Porta 2\.5 Gbps \(eth0\)/, '2.5 Gbps Port (eth0)')
			.replace(/^Porta WAN \(em LAN\)$/, 'WAN Port (in LAN)')
			.replace(/^Porta WAN Física$/, 'Physical WAN Port')
			.replace(/^PORTA WAN \(ETH1\)$/, 'WAN PORT (ETH1)')
			.replace(/^PORTA WAN$/, 'WAN PORT')
			.replace(/^Porta (\d+)$/, 'Port $1')
			.replace(/^1\/4 Criando backup de segurança do sistema\.\.\.$/, '1/4 Creating system safety backup...')
			.replace(/^2\/4 Baixando pacote (.+) do GitHub Releases\.\.\.$/, '2/4 Downloading package $1 from GitHub Releases...')
			.replace(/^2\/4 Verificando pacote e preparando instalação\.\.\.$/, '2/4 Verifying package and preparing installation...')
			.replace(/^3\/4 Instalando nova versão (.+)\.\.\.$/, '3/4 Installing new version $1...')
			.replace(/^3\/4 Instalando pacote com (.+)\.\.\.$/, '3/4 Installing package with $1...')
			.replace(/^4\/4 Limpando caches e recarregando serviços web\.\.\.$/, '4/4 Clearing caches and reloading web services...')
			.replace(/^Atualização concluída com sucesso! Versão (.+) ativa\.$/, 'Update completed successfully! Version $1 active.')
			.replace(/^Instalação concluída com sucesso! Versão (.+) ativa\.$/, 'Installation completed successfully! Version $1 active.')
			.replace(/^Instalando (.+) \((.+)\)\.\.\.$/, 'Installing $1 ($2)...')
			.replace(/^Incompativel: Speedify requer arquitetura 64-bit \(ARM64\/x86_64\)\. Este hardware possui arquitetura (.+) \(32-bit\)\.$/, 'Incompatible: Speedify requires a 64-bit architecture (ARM64/x86_64). This hardware is $1 (32-bit).')
			.replace(/^Espaço insuficiente na Flash: bridger e módulos eBPF exigem ~400 KB livres \(disponível: (\d+) KB\)\.$/, 'Insufficient Flash space: bridger and eBPF modules require ~400 KB free (available: $1 KB).')
			.replace(/^Internet Estável • Sem quedas ou oscilações relevantes$/, 'Internet Stable • No drops or significant jitter')
			.replace(/^Queda Física na Porta WAN\/Cabo \(link oscilou ou erro CRC=(\d+)\)$/, 'Physical Drop on WAN Port/Cable (link flapped or CRC error=$1)')
			.replace(/^Operadora derrubou ou renovou sessão WAN\/PPPoE \(IP atual: (.+)\)$/, 'ISP dropped or renewed WAN/PPPoE session (current IP: $1)')
			.replace(/^Queda Local \/ ONT \/ Modem \((.+) e internet externa indisponíveis juntos\)$/, 'Local / ONT / Modem Outage ($1 and external internet unreachable together)')
			.replace(/^Queda ou Perda na Operadora \(ISP\) — múltiplos alvos externos falharam juntos$/, 'ISP Outage or Packet Loss — multiple external targets failed together')
			.replace(/^Gargalo ou Bloqueio UDP\/CGNAT \(ICMP passou, mas UDP sofreu perda\)$/, 'UDP/CGNAT Bottleneck or Throttling (ICMP succeeded, but UDP dropped packets)')
			.replace(/^Oscilação por Saturação Local de Banda \(RX (.+) \/ TX (.+) Mbps\)$/, 'Jitter from Local Bandwidth Saturation (RX $1 / TX $2 Mbps)')
			.replace(/^Desvio de Rota na Operadora detectado \(alteração de saltos TTL durante oscilação\)$/, 'ISP Route Shift Detected (TTL hop count changed during instability)')
			.replace(/^Sua Internet está OK • Perda isolada apenas no servidor \((.+)\)$/, 'Your Internet is OK • Isolated packet loss on server only ($1)')
			.replace(/^Oscilação ou perda parcial detectada \(latência elevada\)$/, 'Instability or partial packet loss detected (high latency)')
			.replace(/^Oscilação ou perda parcial detectada \((.+)\)$/, 'Instability or partial packet loss detected ($1)')
			.replace(/^RAM \+ Flash Compactada \(7 dias\)$/, 'RAM + Compressed Flash (7 days)')
			.replace(/^RAM \+ USB Externo \(30 dias\)$/, 'RAM + External USB (30 days)')
			.replace(/^RAM \+ Snapshot Seguro \(48h\)$/, 'RAM + Safe Snapshot (48h)')
			.replace(/^RAM \+ Snapshot Seguro \(24h\)$/, 'RAM + Safe Snapshot (24h)')
			.replace(/^RAM Circular \(Compacto\)$/, 'Circular RAM (Compact)')
			.replace(/^RAM Circular$/, 'Circular RAM')
			.replace(/^Último salto responsivo até (.+): salto (\d+) \((.+)\)$/, 'Last responsive hop to $1: hop $2 ($3)')
			.replace(/^Arquitetura Universal Multicore \((.+)\)$/, 'Universal Multicore Architecture ($1)')
			.replace(/^Arquitetura Universal Embarcada \((.+)\)$/, 'Universal Embedded Architecture ($1)')
			.replace(/^Ultra-Leve \(< 128 MB\)$/, 'Ultra-Light (< 128 MB)')
			.replace(/^Econômica \(128 MB - 256 MB\)$/, 'Budget (128 MB - 256 MB)')
			.replace(/^Padrão \(256 MB - 512 MB\)$/, 'Standard (256 MB - 512 MB)')
			.replace(/^Alto Desempenho \(512 MB - 1 GB\)$/, 'High Performance (512 MB - 1 GB)')
			.replace(/^Extrema \(1 GB\+\)$/, 'Extreme (1 GB+)')
			.replace(/^x86_64 \/ PC \/ Servidor \/ Máquina Virtual$/, 'x86_64 / PC / Server / Virtual Machine')
			.replace(/^x86_64 \(Multiqueue NICs \+ BBR \+ Buffer Extremo\)$/, 'x86_64 (Multiqueue NICs + BBR + Extreme Buffer)')
			.replace(/^MIPS Legado \/ Recursos Compactos$/, 'Legacy MIPS / Compact Resources')
			.replace(/^MIPS Legado \(Memória Enxuta \+ Fastpath Software\)$/, 'Legacy MIPS (Lean Memory + Software Fastpath)')
			.replace(/^Modo HUB • Switch Gigabit L2 Puro$/, 'HUB Mode • Pure L2 Gigabit Switch')
			.replace(/^Ponto de Acesso \/ Ponte L2 Otimizada$/, 'Access Point / Optimized L2 Bridge')
			.replace(/^Rockchip ARM \(NanoPi \/ SBC Alta Performance\)$/, 'Rockchip ARM (NanoPi / High-Performance SBC)')
			.replace(/^Universal Embarcado \(Flowtable Software\)$/, 'Universal Embedded (Software Flowtable)')
			.replace(/^Comutação L2 Pura \(Modo HUB • Switch Gigabit dispensa Flowtable L3\)$/, 'Pure L2 Switching (HUB Mode • Gigabit Switch bypasses L3 Flowtable)')
			.replace(/^Comutação L2 Pura \(Modo Ponte \/ AP dispensa Flowtable L3\)$/, 'Pure L2 Switching (Bridge / AP Mode bypasses L3 Flowtable)')
			.replace(/^Fastpath desativado \(SQM\/CAKE ativo prioriza combate a Bufferbloat\)$/, 'Fastpath disabled (Active SQM/CAKE prioritizes anti-bufferbloat)')
			.replace(/^Fastpath desativado \(Dual-WAN mwan3 exige marcação de rotas fwmark\)$/, 'Fastpath disabled (Dual-WAN mwan3 requires fwmark route tagging)')
			.replace(/^Fastpath desativado \(Limites de banda por dispositivo ativos\)$/, 'Fastpath disabled (Per-device bandwidth limits active)')
			.replace(/^Caches reciclados\. Memoria livre recuperada para (\d+)MB\.(.*)$/, 'Caches reclaimed. Free memory recovered to $1 MB.$2')
			.replace(/^RAM critica: apenas (\d+)MB livres de (\d+)MB\.(.*)$/, 'Critical RAM: only $1 MB free of $2 MB.$3')
			.replace(/^(\d+)MB livres de (\d+)MB disponiveis\.$/, '$1 MB free of $2 MB available.')
			.replace(/^ZRAM ativo em hardware de alta capacidade \((\d+)MB RAM\)\. Desnecessario; desative para poupar CPU\.$/, 'ZRAM active on high-capacity hardware ($1 MB RAM). Unnecessary; disable to save CPU.')
			.replace(/^ZRAM ativo com swappiness alta \((\d+)\) em processador mono-core\. Risco de 100% CPU\.$/, 'ZRAM active with high swappiness ($1) on single-core CPU. Risk of 100% CPU load.')
			.replace(/^ZRAM ativo \((\d+)MB alocados, (\d+)MB em uso\) blindando o sistema contra OOM\.$/, 'ZRAM active ($1 MB allocated, $2 MB used) protecting the system against OOM.')
			.replace(/^Hardware potente \((\d+)MB RAM\)\. ZRAM desligado preservando 100% da CPU\.$/, 'Capable hardware ($1 MB RAM). ZRAM disabled, preserving 100% of CPU.')
			.replace(/^ZRAM inativo em hardware modesto \((\d+)MB livres\)\. Ative na Central se sofrer picos de RAM\.$/, 'ZRAM inactive on modest hardware ($1 MB free). Enable it in Feature Center if experiencing RAM spikes.')
			.replace(/^Espaco livre baixo: (\d+)KB\. Libere espaco pelo gerenciador de pacotes; locks e temporarios de terceiros foram preservados\.$/, 'Low free space: $1 KB. Free up space via the package manager; third-party locks and temporary files were preserved.')
			.replace(/^(\d+)MB livres no armazenamento gravavel\.$/, '$1 MB free on writable storage.')
			.replace(/^Corrigido dispositivo de '(.+)' para '(.+)'\.$/, "Corrected device from '$1' to '$2'.")
			.replace(/^Desalinhado: configurado '(.+)', esperado '(.+)'\.$/, "Mismatch: configured '$1', expected '$2'.")
			.replace(/^Fila vinculada corretamente a (.+)\.$/, 'Queue properly bound to $1.')
			.replace(/^Enquadramento ADSL\/ATM preservado \((.+), linklayer=atm, mpu=(.+)\)\.$/, 'ADSL/ATM framing preserved ($1, linklayer=atm, mpu=$2).')
			.replace(/^Overhead corrigido de '(.+)' para (.+) \((.+), mpu (.+)\) para (.+)\.$/, "Overhead corrected from '$1' to $2 ($3, mpu $4) for $5.")
			.replace(/^Desalinhado: configurado '(.+)' \((.+), mpu=(.+)\), esperado (.+) \((.+), mpu (.+)\) para (.+)\.$/, "Mismatch: configured '$1' ($2, mpu=$3), expected $4 ($5, mpu $6) for $7.")
			.replace(/^Enquadramento calibrado: (.+) \((.+), mpu (.+)\)\.$/, 'Framing calibrated: $1 ($2, mpu $3).')
			.replace(/^Opcoes CAKE \(iqdisc_opts\/eqdisc_opts\) recalibradas \((.+)\)\.$/, 'CAKE options (iqdisc_opts/eqdisc_opts) recalibrated ($1).')
			.replace(/^Opcoes CAKE \(iqdisc_opts\/eqdisc_opts\) desalinhadas em (.+) \(esperado: (.+)\)\.$/, 'CAKE options (iqdisc_opts/eqdisc_opts) misaligned on $1 (expected: $2).')
			.replace(/^Resíduo Baby Jumbo \(1508\) removido de interface (.+); porta (.+) restaurada para 1500 bytes\.$/, 'Residual Baby Jumbo (1508) removed from $1 interface; port $2 restored to 1500 bytes.')
			.replace(/^Interface (.+) opera em modo (.+), mas possui device_mtu=1508 residual de PPPoE\.$/, 'Interface $1 runs in $2 mode but has residual PPPoE device_mtu=1508.')
			.replace(/^Porta (.+) ajustada para MTU 1508 e duplicatas saneadas\.$/, 'Port $1 set to MTU 1508 and duplicates cleaned up.')
			.replace(/^Porta (.+) e interface (.+) alinhadas em 1508\/(\d+) bytes\.$/, 'Port $1 and interface $2 aligned at 1508/$3 bytes.')
			.replace(/^(\d+) dispositivo\(s\) com concessao DHCP ativa \(dnsmasq operacional\)\.$/, '$1 device(s) with active DHCP lease (dnsmasq running).')
			.replace(/^Interface\(s\) mesh residual \((.+)\) destruida do Kernel e desvinculada da bridge\.$/, 'Residual mesh interface(s) ($1) removed from kernel and unbridged.')
			.replace(/^Interface\(s\) mesh orfa \((.+)\) ativa no Kernel sem declaracao no UCI\.$/, 'Orphan mesh interface(s) ($1) active in kernel without UCI declaration.')
			.replace(/^Indicio de compatibilidade legada \((.+)\)\. Revise o servico e suas regras; arquivos, pacotes e regras foram preservados inclusive em --fix\.$/, 'Legacy compatibility trace detected ($1). Review the service and its rules; files, packages, and rules were preserved even with --fix.')
			.replace(/^Interface wan6 ausente em modo (.+)\. Criada e vinculada a @wan com DHCPv6 client ativo \(modo (.+) preservado\)\.$/, 'Missing wan6 interface in $1 mode. Created and bound to @wan with DHCPv6 client enabled ($2 mode preserved).')
			.replace(/^Modo (.+) ativo, mas interface wan6 ausente em \/etc\/config\/network \(sem requisicao DHCPv6 na WAN\)\.$/, 'Mode $1 is active, but wan6 interface is missing in /etc/config/network (no DHCPv6 request on WAN).')
			.replace(/^Conflito resolvido: MAC duplicado da porta LAN '(.+)' removido e restaurado de fábrica\.$/, "Conflict resolved: duplicate MAC on LAN port '$1' removed and restored to factory default.")
			.replace(/^Conflito crítico: Porta LAN '(.+)' compartilha MAC \((.+)\) com interface WAN\.$/, "Critical conflict: LAN port '$1' shares MAC ($2) with WAN interface.")
			.replace(/^Interface\(s\) 464xlat órfã\(s\) \((.+)\) removida\(s\) para eliminar loop de sondagem DNS ipv4only\.arpa\.$/, 'Orphan 464xlat interface(s) ($1) removed to stop ipv4only.arpa DNS probe loop.')
			.replace(/^Interface 464xlat \((.+)\) ativa em conexão IPv4\/Dual-Stack \((.+)\), gerando loop de sondagem DNS ipv4only\.arpa\.$/, '464xlat interface ($1) active on IPv4/Dual-Stack connection ($2), causing ipv4only.arpa DNS probe loop.')
			.replace(/^Anúncios RA\/DHCPv6 reativados na LAN \((.+)\) e filtro AAAA removido\.$/, 'RA/DHCPv6 announcements re-enabled on LAN ($1) and AAAA filter removed.')
			.replace(/^Modo (.+) ativo com IPv6 na WAN, mas anúncios RA\/DHCPv6 na LAN estão desativados \(blackhole de IPv6\)\.$/, 'Mode $1 active with IPv6 on WAN, but LAN RA/DHCPv6 announcements are disabled (IPv6 blackhole).')
			.replace(/^Modo (.+) em Relay IPv6 com DNSv6 gerenciado localmente \(ra=relay, dhcpv6=server, sem vazamento fe80::1\)\.$/, 'Mode $1 in IPv6 Relay with locally managed DNSv6 (ra=relay, dhcpv6=server, no fe80::1 leak).')
			.replace(/^Modo (.+) devidamente alinhado entre WAN e anúncios da LAN \((.+)\)\.$/, 'Mode $1 properly aligned between WAN and LAN announcements ($2).')
			.replace(/^Modo (.+) ativo na LAN, mas nenhuma WAN possui IPv6 configurado\.$/, 'Mode $1 active on LAN, but no WAN has IPv6 configured.')
			.replace(/^Modo (.+) preservado aguardando conectividade IPv6 na WAN\.$/, 'Mode $1 preserved while waiting for WAN IPv6 connectivity.')
			.replace(/^Fallback NAT64 requerido \((.+)\), mas pacotes kmod-jool-netfilter\/jool-tools-netfilter não puderam ser instalados offline\.$/, 'NAT64 fallback required ($1), but kmod-jool-netfilter/jool-tools-netfilter packages could not be installed offline.')
			.replace(/^Fallback NAT64\/DNS64 restaurado automaticamente para (.+) \((.+)\)\.$/, 'NAT64/DNS64 fallback automatically restored for $1 ($2).')
			.replace(/^Cenário ativo \((.+)\), mas (.+)\.$/, 'Active scenario ($1), but $2.')
			.replace(/^Cenário ativo \((.+)\) com inconsistência no NAT64\/DNS64: (.+)\.$/, 'Active scenario ($1) with NAT64/DNS64 inconsistency: $2.')
			.replace(/^Fallback NAT64 \(64:ff9b::\/96\) \+ DNS64 operacional para (.+) \(Pilha Dupla intacta\)\.$/, 'NAT64 (64:ff9b::/96) + DNS64 fallback operational for $1 (Dual-Stack intact).')
			.replace(/^Configurações órfãs do mwan3 \((.+)\) removidas e saneadas\.$/, 'Orphan mwan3 configurations ($1) removed and cleaned up.')
			.replace(/^Interfaces\/membros órfãos detectados no mwan3 \((.+)\) sem interface de rede correspondente\.$/, 'Orphan interfaces/members detected in mwan3 ($1) with no matching network interface.')
			.replace(/^SSID '(.+)' possui senhas diferentes entre as bandas\. A troca de banda desconecta os clientes\.$/, "SSID '$1' has different passwords across bands. Band switching disconnects clients.")
			.replace(/^SSID '(.+)' com seguranca divergente \((.+)\)\. Criptografia unificada para '(.+)' \(WPA2\/WPA3\), restaurando o Roaming 802\.11v suave\.$/, "SSID '$1' had mismatched security ($2). Encryption unified to '$3' (WPA2/WPA3), restoring smooth 802.11v roaming.")
			.replace(/^SSID '(.+)' com seguranca divergente \((.+)\)\. Prejudica a transição suave \(802\.11v\/roaming\) entre bandas\.$/, "SSID '$1' has mismatched security ($2). Disrupts smooth 802.11v/roaming transitions across bands.")
			.replace(/^Conflito FT-SAE corrigido \((.+) interface\(s\)\)\. 802\.11r removido em rede WPA3 \(roaming preservado via 802\.11k\/v e usteer\)\.$/, 'FT-SAE conflict fixed ($1 interface(s)). 802.11r removed on WPA3 network (roaming preserved via 802.11k/v and usteer).')
			.replace(/^802\.11r \(FT-SAE\) ativo em rede WPA3 \((.+) interface\(s\)\)\. Causa rejeição de autenticação em clientes Wi-Fi 6\/6E\/7\.$/, '802.11r (FT-SAE) enabled on WPA3 network ($1 interface(s)). Causes authentication rejections on Wi-Fi 6/6E/7 clients.')
			.replace(/^Rede Wi-Fi unificada \((.+)\) com Band Steering \(usteer\) inativo\. Aparelhos tendem a ficar presos no 2\.4GHz mais lento\.$/, 'Unified Wi-Fi network ($1) has Band Steering (usteer) inactive. Devices tend to stay stuck on slower 2.4 GHz.')
			.replace(/^Rede Wi-Fi unificada \((.+)\) sem módulo de Band Steering \(usteer\)\. Hardware suporta instalação \(~73 KB com > 1\.2MB livres em \/overlay\)\.$/, 'Unified Wi-Fi network ($1) without Band Steering module (usteer). Hardware supports installation (~73 KB with >1.2 MB free in /overlay).')
			.replace(/^Estabilidade Wi-Fi Mobile & IoT$/, 'Mobile & IoT Wi-Fi Stability')
			.replace(/^Configuração vulnerável a quedas no Galaxy S24 e IoT em repouso:(.+)\.$/, 'Configuration prone to disconnects on Galaxy S24 and sleeping IoT devices:$1.')
			.replace(/ • Rotação periódica de chave GTK ativa \((\d+) interface\(s\)\)/g, ' • Periodic GTK key rotation active ($1 interface(s))')
			.replace(/ • Proteção disassoc_low_ack ausente \((\d+) interface\(s\)\)/g, ' • Missing disassoc_low_ack protection ($1 interface(s))')
			.replace(/ • Sondagem hostapd desligada causando expulsão prematura \((\d+) interface\(s\)\)/g, ' • hostapd inactivity polling disabled causing premature disconnects ($1 interface(s))')
			.replace(/ • Inatividade Multi-AP fora do alvo 60s\/120s \((\d+) interface\(s\)\)/g, ' • Multi-AP inactivity timeout outside 60s/120s target ($1 interface(s))')
			.replace(/ • Tolerância de inatividade abaixo de 300s \((\d+) interface\(s\)\)/g, ' • Inactivity timeout below 300s ($1 interface(s))')
			.replace(/ • Otimização Multicast-to-Unicast descalibrada \((\d+) interface\(s\)\)/g, ' • Multicast-to-Unicast optimization uncalibrated ($1 interface(s))')
			.replace(/ • Sincronismo DTIM descalibrado em 2\.4G \((\d+) interface\(s\)\)/g, ' • Uncalibrated 2.4G DTIM period ($1 interface(s))')
			.replace(/ • Taxas legadas 802\.11b ativas \((\d+) rádio\(s\) 2\.4G\)/g, ' • Legacy 802.11b rates active ($1 2.4G radio(s))')
			.replace(/ • TWT Required ativo \((\d+) rádio\(s\)\)/g, ' • TWT Required active ($1 radio(s))')
			.replace(/^Imune a quedas em repouso \((.+), sono blindado 24h, skip_inactivity_poll=0, disassoc_low_ack=0, multicast_to_unicast calibrado, dtim_period=1 em 2\.4G, legacy_rates=0 e he_twt_required=0 seguro\)\.$/, 'Immune to sleep disconnects ($1, 24h sleep shield, skip_inactivity_poll=0, disassoc_low_ack=0, calibrated multicast_to_unicast, 2.4G dtim_period=1, legacy_rates=0, and safe he_twt_required=0).')
			.replace(/^Parâmetros blindados: (.+) \(fim das quedas cíclicas\), sono blindado por hardware \(skip_inactivity_poll=0, max_inactivity=(.+)\), disassoc_low_ack=0, multicast_to_unicast calibrado \(0 em 2\.4G \/ 1 em 5G\), dtim_period=1 em 2\.4G, legacy_rates=0 e he_twt_required=0 seguro\.$/, 'Hardened parameters: $1 (no cyclic drops), hardware sleep shield (skip_inactivity_poll=0, max_inactivity=$2), disassoc_low_ack=0, calibrated multicast_to_unicast (0 on 2.4G / 1 on 5G), 2.4G dtim_period=1, legacy_rates=0, and safe he_twt_required=0.')
			.replace(/\(0 em IoT 2\.4G isolado\)/g, '(0 on isolated 2.4G IoT)')
			.replace(/\(IoT 2\.4G isolado\)/g, '(isolated 2.4G IoT)')
			.replace(/\(rotação GTK desligada\/24h\)/g, '(GTK rotation disabled/24h)')
			.replace(/\(rotação GTK desligada\)/g, '(GTK rotation disabled)')
			.replace(/^Purga de nó\(s\) zumbi\(s\) concluída \((\d+) nó\(s\):(.*)\)\. Ar 2\.4 GHz liberado para câmeras e dispositivos ativos\.$/, 'Zombie node purge completed ($1 node(s):$2). 2.4 GHz airtime freed for active cameras and devices.')
			.replace(/^Nó\(s\) zumbi\(s\) IoT detectado\(s\) em 2\.4 GHz \((\d+) nó\(s\):(.*)\) inativo\(s\) há >10 min acumulando falhas contínuas de transmissão\.$/, 'IoT zombie node(s) detected on 2.4 GHz ($1 node(s):$2) idle for >10 min with continuous TX failures.')
			.replace(/^Relogio desatualizado \((.+)\)\. Isso pode invalidar certificados TLS e o LuCI\.$/, 'System clock out of sync ($1). This can invalidate TLS certificates and LuCI.')
			.replace(/^Relogio sincronizado \((.+)\)(.*)\. Certificados TLS validos\.$/, 'Clock synchronized ($1)$2. TLS certificates valid.')
			.replace(/^Saturacao alta: (\d+)\/(\d+) conexoes ativas \((\d+)% do limite\)\.$/, 'High saturation: $1/$2 active connections ($3% of limit).')
			.replace(/^(\d+) conexoes ativas de (\d+) max \((\d+)% de ocupacao\)\.$/, '$1 active connections of $2 max ($3% used).')
			.replace(/^IRQ Balance desativado\. Processador possui anéis de DMA nativos por hardware \((.+)\), eliminando jitter\.$/, 'IRQ Balance disabled. Processor has native hardware DMA rings ($1), eliminating jitter.')
			.replace(/^IRQ Balance ativo em SoC com anéis de hardware \((.+)\)\. Causa perda de afinidade e jitter desnecessário\.$/, 'IRQ Balance active on SoC with hardware DMA rings ($1). Causes affinity loss and unnecessary jitter.')
			.replace(/^IRQ Balance ativo em hardware compatível \((\d+) núcleos\)\.$/, 'IRQ Balance active on compatible hardware ($1 cores).')
			.replace(/^Processamento multicore nativo por hardware \((.+)\)\. Zero processos extras rodando\.$/, 'Native hardware multicore processing ($1). Zero extra processes running.')
			.replace(/^Distribuição de interrupções alinhada com a CPU \((\d+) núcleos\)\.$/, 'Interrupt distribution aligned with CPU ($1 cores).')
			.replace(/^Serviços exclusivos de Gateway \((.+)\) desativados no Ponto de Acesso\.$/, 'Gateway-only services ($1) disabled in Access Point mode.')
			.replace(/^Serviços exclusivos de Gateway \((.+)\) ativos em Modo Ponto de Acesso\.$/, 'Gateway-only services ($1) active in Access Point mode.')
			.replace(/^STUN Anycast ativo \((.+)\) garantindo mapeamento de portas em CGNAT e IP publico\.$/, 'STUN Anycast active ($1) ensuring port mapping under CGNAT and public IP.')
			.replace(/^WAN sob CGNAT \((.+) em 100\.64\.0\.0\/10\): operadora impede NAT Aberto \/ Full Cone de entrada; solicite IPv4 publico ou priorize IPv6\.$/, 'WAN behind CGNAT ($1 in 100.64.0.0/10): ISP blocks inbound Open NAT / Full Cone; request a public IPv4 or prioritize IPv6.')
			.replace(/^Double NAT detectado \(WAN privada (.+)\): coloque a ONT\/modem em modo Bridge ou configure DMZ na ONT\.$/, 'Double NAT detected (private WAN $1): put the ONT/modem in Bridge mode or configure DMZ on the ONT.')
			.replace(/^Full Cone ativo \((.+)\) com Flow Offloading habilitado: fast-path pode contornar o mapeamento fullcone\.$/, 'Full Cone active ($1) with Flow Offloading enabled: fast-path may bypass full-cone mapping.')
			.replace(/^WARN: Flow Offloading bloqueado enquanto (.+?) est[aá] ativo$/, 'WARN: Flow Offloading blocked while $1 is active')
			.replace(/^Full Cone NAT1 ativo via einat-ebpf \((.+)\) coexistindo com SFO pos-IFB e SQM\/CAKE\.$/, 'Full Cone NAT1 active via einat-ebpf ($1) coexisting with post-IFB SFO and SQM/CAKE.')
			.replace(/^Full Cone NAT \(einat-ebpf\) bloqueado em Double NAT \(WAN privada (.+?)\): exporia a LAN a hosts da rede upstream\. Coloque a ONT\/modem em modo Bridge ou defina ARK_EINAT_ALLOW_DOUBLE_NAT=1\.$/, 'Full Cone NAT (einat-ebpf) blocked under Double NAT (private WAN $1): would expose the LAN to upstream network hosts. Put the ONT/modem in Bridge mode or set ARK_EINAT_ALLOW_DOUBLE_NAT=1.')
			.replace(/^einat-ebpf bloqueado: menos de 1024 portas UDP livres apos reservar DNAT\/UPnP\/WireGuard\.$/, 'einat-ebpf blocked: fewer than 1024 free UDP ports remaining after carving DNAT/UPnP/WireGuard.')
			.replace(/^einat-ebpf bloqueado: menos de 1024 portas TCP livres apos reservar DNAT\/UPnP\.$/, 'einat-ebpf blocked: fewer than 1024 free TCP ports remaining after carving DNAT/UPnP.')
			.replace(/^Kernel ARK sem suporte BTF \(\/sys\/kernel\/btf\/vmlinux\): Full Cone eBPF indispon[ií]vel neste build \(comum em roteadores 16 MB\); mantendo Cone EIM \+ UPnP\/DMZ\.$/, 'ARK Kernel without BTF support (/sys/kernel/btf/vmlinux): Full Cone eBPF unavailable on this build (typical on 16 MB routers); keeping Cone EIM + UPnP/DMZ.')
			.replace(/^ARK_KERNEL_NO_BTF$/, 'ARK Kernel without BTF support (/sys/kernel/btf/vmlinux): Full Cone eBPF unavailable on this build (typical on 16 MB routers); keeping Cone EIM + UPnP/DMZ.')
			.replace(/^Full Cone NAT1 ativo no kernel via (.+)\.$/, 'Full Cone NAT1 active in kernel via $1.')
			.replace(/^NAT Aberto ativo via (.+)\.$/, 'Open NAT active via $1.')
			.replace(/^Divergência pós-upgrade detectada \((.+)\)\. Execute com --fix ou reinicie o roteador para auto-reparo\.$/, 'Post-upgrade drift detected ($1). Run with --fix or reboot the router to auto-repair.')
			.replace(/^Cache duplicado do dnsmasq \(cachesize=(\d+)\) zerado para liberar prefetch otimista do AdGuard Home\.$/, 'Duplicate dnsmasq cache (cachesize=$1) zeroed to unlock AdGuard Home optimistic prefetch.')
			.replace(/^dnsmasq esta com cachesize=(\d+) na frente do AdGuard Home \(reduz eficacia do cache otimista\)\.$/, 'dnsmasq has cachesize=$1 in front of AdGuard Home (reduces optimistic cache efficiency).')
			.replace(/^DHCP Option 6 corrigido para priorizar o roteador \((.+)\) em 1o lugar \(evitando bypass do cache RAM e DNS Turbo\)\.$/, 'DHCP Option 6 fixed to prioritize the router ($1) first (preventing RAM cache and DNS Turbo bypass).')
			.replace(/^DHCP Option 6 \(6,(.+)\) envia DNS externo antes ou fora do roteador \((.+)\), pulando o cache RAM e All-Servers\.$/, 'DHCP Option 6 (6,$1) advertises external DNS before or instead of the router ($2), bypassing RAM cache and All-Servers.')
			.replace(/^DHCP Option 6 prioriza o roteador \((.+)\) em 1o lugar na LAN\.$/, 'DHCP Option 6 prioritizes the router ($1) first on LAN.')
			.replace(/^dhcp\.lan\.dns alinhado para anunciar o ULA do roteador \((.+)\) em 1o lugar na LAN\.$/, 'dhcp.lan.dns aligned to advertise the router ULA ($1) first on LAN.')
			.replace(/^dhcp\.lan\.dns \((.+)\) anuncia DNS IPv6 externo antes do roteador \((.+)\), pulando cache RAM, All-Servers e regras locais\.$/, 'dhcp.lan.dns ($1) advertises external IPv6 DNS before the router ($2), bypassing RAM cache, All-Servers, and local rules.')
			.replace(/^RDNSS\/DHCPv6 prioriza o roteador \((.+)\) em 1o lugar na LAN\.$/, 'RDNSS/DHCPv6 prioritizes the router ($1) first on LAN.')
			.replace(/^Lista DNS reduzida de (\d+) servidores para 2 provedores distintos \((.+)\), eliminando rajadas duplicadas\.$/, 'DNS list reduced from $1 servers to 2 distinct providers ($2), eliminating duplicate query bursts.')
			.replace(/^All-Servers ativo com (\d+) servidores \(ou provedor duplicado\): gera rajadas redundantes por consulta\. Recomendado 2 provedores distintos\.$/, 'All-Servers active with $1 servers (or duplicate provider): generates redundant query bursts. 2 distinct providers recommended.')
			.replace(/^All-Servers otimizado com (\d+) provedor\(es\) distinto\(s\) sem rajada duplicada\.$/, 'All-Servers optimized with $1 distinct provider(s) and no duplicate bursts.')
			.replace(/^Transporte TCP otimizado \(Algoritmo: (.+), Low-Bufferbloat: (.+) B, TFO: (.+)\)\.$/, 'TCP transport optimized (Algorithm: $1, Low-Bufferbloat: $2 B, TFO: $3).')
			.replace(/^Transporte TCP padrao do sistema operacional \(Algoritmo: (.+)\)\.$/, 'Default OS TCP transport (Algorithm: $1).')
			.replace(/^Certificados CA do sistema ausentes \(instale ca-bundle para verificar HTTPS com segurança\)\.(.*)$/, 'System CA certificates missing (install ca-bundle to verify HTTPS securely).$1')
			.replace(/^Relógio do roteador dessincronizado \(sincronize o NTP para validar o certificado TLS\)\.(.*)$/, 'Router clock out of sync (sync NTP to validate the TLS certificate).$1')
			.replace(/^Pacote ou release não encontrado no GitHub \(HTTP 404\)\.(.*)$/, 'Package or release not found on GitHub (HTTP 404).$1')
			.replace(/^Limite de requisições da API do GitHub atingido \(HTTP 403\)\. Tente novamente em alguns minutos ou use instalação manual\.(.*)$/, 'GitHub API rate limit reached (HTTP 403). Try again in a few minutes or use manual installation.$1')
			.replace(/^Falha no uclient-fetch com resposta HTTPS do GitHub; tente novamente ou use instalação manual\.(.*)$/, 'uclient-fetch failed on GitHub HTTPS response; retry or use manual installation.$1')
			.replace(/^Vers[aã]o instalada: (.+)$/, 'Installed version: $1')
			.replace(/^Arquivo: (.+)$/, 'File: $1')
			.replace(/^Erro fatal: N[aã]o foi poss[ií]vel baixar o arquivo (.+) com verifica[cç][aã]o TLS v[aá]lida\.$/, 'Fatal error: Could not download file $1 with valid TLS verification.')
			.replace(/^Erro de seguran[cç]a TLS: apenas URLs https:\/\/ s[aã]o permitidas\.$/, 'TLS security error: only https:// URLs are allowed.')
			.replace(/^Erro de seguran[cç]a TLS: URL inv[aá]lida\.$/, 'TLS security error: invalid URL.')
			.replace(/^Erro de seguran[cç]a TLS: cabe[cç]alho HTTP inv[aá]lido\.$/, 'TLS security error: invalid HTTP header.')
			.replace(/^Erro de seguran[cç]a TLS: certificado CA ausente ou rel[oó]gio dessincronizado(.*)$/, 'TLS security error: missing CA certificate or clock out of sync$1')
			.replace(/^uclient-fetch legado sem suporte a --header; instale curl ou wget-ssl\.$/, 'Legacy uclient-fetch lacks --header support; install curl or wget-ssl.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: vers[aã]o alvo indefinida ou sha256sum ausente para validar (.+)\.$/, 'SECURITY BLOCK: target version undefined or sha256sum missing to validate $1.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: falha ao baixar (.+) com TLS v[aá]lido\.$/, 'SECURITY BLOCK: failed to download $1 with valid TLS.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: asset (.+) ausente em (.+)\.$/, 'SECURITY BLOCK: asset $1 missing in $2.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: SHA-256 divergente para (.+) \(esperado=(.+) obtido=(.+)\)\.$/, 'SECURITY BLOCK: SHA-256 mismatch for $1 (expected=$2 actual=$3).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: downgrade blocked \(installed=(.+) downloaded=(.+)\)\.$/, 'SECURITY BLOCK: downgrade blocked (installed=$1 downloaded=$2).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: missing resolved release tag or sha256sum for (.+) \(used_latest_fallback=(.+)\)\.$/, 'SECURITY BLOCK: missing resolved release tag or sha256sum for $1 (used_latest_fallback=$2).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: failed to download (.+) with strict TLS\.$/, 'SECURITY BLOCK: failed to download $1 with strict TLS.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: asset (.+) missing in (.+)\.$/, 'SECURITY BLOCK: asset $1 missing in $2.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: SHA-256 mismatch for (.+) \(expected=(.+) got=(.+)\)\.$/, 'SECURITY BLOCK: SHA-256 mismatch for $1 (expected=$2 got=$3).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: pacote contem entrada insegura(.*)$/, 'SECURITY BLOCK: package contains unsafe entry$1')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: symlink detectado no payload extraido\.$/, 'SECURITY BLOCK: symlink detected in extracted payload.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: downgrade bloqueado \(instalada=(.+) baixada=(.+)\)\.$/, 'SECURITY BLOCK: downgrade blocked (installed=$1 downloaded=$2).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: tag do release ou sha256sum ausente para (.+) \(used_latest_fallback=(.+)\)\.$/, 'SECURITY BLOCK: missing resolved release tag or sha256sum for $1 (used_latest_fallback=$2).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: falha ao baixar (.+) com TLS estrito\.$/, 'SECURITY BLOCK: failed to download $1 with strict TLS.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: asset (.+) ausente em (.+)\.$/, 'SECURITY BLOCK: asset $1 missing in $2.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: SHA-256 divergente para (.+) \(esperado=(.+) obtido=(.+)\)\.$/, 'SECURITY BLOCK: SHA-256 mismatch for $1 (expected=$2 got=$3).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: Dispositivo '(.+?)' rejeitado \(apenas particoes USB removiveis externas sao permitidas; flash interna MTD\/UBI\/eMMC\/NVMe\/Rootfs protegida\)\.$/, "SECURITY BLOCK: Device '$1' rejected (only external removable USB partitions are allowed; internal MTD/UBI/eMMC/NVMe/Rootfs flash protected).")
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: (.+)$/, 'SECURITY BLOCK: $1')
			.replace(/^SHA-256 verificado com sucesso: (.+)$/, 'SHA-256 verified successfully: $1')
			.replace(/^Atualiza[cç][aã]o baixada, mas a vers[aã]o instalada continua antiga \((.+) < (.+)\)\.$/, 'Update downloaded, but installed version remained older ($1 < $2).')
			.replace(/^Isso normalmente indica asset de release antigo\/incompleto ou pacote rejeitado pelo gerenciador\.$/, 'This usually indicates an old/incomplete release asset or a package rejected by the package manager.')
			.replace(/^Gerenciador de pacotes indispon[ií]vel para remocao$/, 'Package manager unavailable for removal')
			.replace(/^Gerenciador de pacotes indispon[ií]vel(.*)$/, 'Package manager unavailable$1')
			.replace(/^Tipo de pacote indispon[ií]vel$/, 'Package type unavailable')
			.replace(/^N[aã]o foi poss[ií]vel consultar o GitHub Releases$/, 'Could not query GitHub Releases')
			.replace(/^Nenhuma atualiza[cç][aã]o mais nova dispon[ií]vel$/, 'No newer update available')
			.replace(/^Arquivo de atualiza[cç][aã]o indispon[ií]vel$/, 'Update file unavailable')
			.replace(/^Iniciando processo de atualiza[cç][aã]o\.\.\.$/, 'Starting update process...')
			.replace(/^Falha na atualiza[cç][aã]o\.$/, 'Update failed.')
			.replace(/^Iniciando instala[cç][aã]o manual offline\.\.\.$/, 'Starting manual offline installation...')
			.replace(/^Falha na instala[cç][aã]o manual do pacote\.$/, 'Manual package installation failed.')
			.replace(/^Atualizando [ií]ndice de pacotes\.\.\.$/, 'Updating package index...')
			.replace(/^Todos os recursos leves j[aá] estavam instalados\.$/, 'All lightweight features were already installed.')
			.replace(/^Todos os recursos foram instalados com sucesso!$/, 'All features installed successfully!')
			.replace(/^Ocorreu uma falha durante a instala[cç][aã]o\. Verifique o log\.$/, 'An error occurred during installation. Check the log.')
			.replace(/^Nenhum m[oó]dulo pendente para instalar\.$/, 'No pending modules to install.')
			.replace(/^M[oó]dulos do Ark - Setup instalados com sucesso!$/, 'Ark Setup modules installed successfully!')
			.replace(/^Ocorreu uma falha ao instalar m[oó]dulos\. Verifique o log\.$/, 'An error occurred installing modules. Check the log.')
			.replace(/^Espa[cç]o insuficiente na Flash \(\/overlay\): apenas (\d+) KB livres\. O ponto de corte m[ií]nimo [eé] de (\d+) KB para garantir a integridade do sistema\.$/, 'Insufficient Flash space (/overlay): only $1 KB free. Minimum threshold is $2 KB to ensure system integrity.')
			.replace(/^Espa[cç]o insuficiente na Flash: ZeroTier exige ~8 MB livres \(dispon[ií]vel: (\d+) MB\)\. Recomendado utilizar WireGuard nativo do kernel\.$/, 'Insufficient Flash space: ZeroTier requires ~8 MB free (available: $1 MB). Kernel-native WireGuard is recommended.')
			.replace(/^Espa[cç]o insuficiente na Flash para pacotes VPN \(dispon[ií]vel: (\d+) MB\)\.$/, 'Insufficient Flash space for VPN packages (available: $1 MB).')
			.replace(/^Exclusivo para roteadores de alto desempenho \(requer no m[ií]nimo (\d+) MB de RAM total; atual: (\d+) MB\)\.$/, 'Exclusive to high-performance routers (requires at least $1 MB total RAM; current: $2 MB).')
			.replace(/^Espa[cç]o insuficiente na Flash para utilit[aá]rio de terminal \(requer ~1\.5 MB livres; dispon[ií]vel: (\d+) MB\)\.$/, 'Insufficient Flash space for terminal utility (requires ~1.5 MB free; available: $1 MB).')
			.replace(/^Espa[cç]o insuficiente na Flash para o servidor SMB e drivers de sistema de arquivos USB \(requer ~1\.2 MB livres; dispon[ií]vel: (\d+) MB\)\.$/, 'Insufficient Flash space for SMB server and USB filesystem drivers (requires ~1.2 MB free; available: $1 MB).')
			.replace(/^Espa[cç]o insuficiente na Flash: bridger e m[oó]dulos eBPF exigem ~400 KB livres \(dispon[ií]vel: (\d+) KB\)\.$/, 'Insufficient Flash space: bridger and eBPF modules require ~400 KB free (available: $1 KB).')
			.replace(/^Espa[cç]o insuficiente na Flash para instalar https-dns-proxy \(dispon[ií]vel: (\d+) KB, m[ií]nimo: (\d+) KB\)\.$/, 'Insufficient Flash space to install https-dns-proxy (available: $1 KB, minimum: $2 KB).')
			.replace(/^Espa[cç]o insuficiente na Flash para ksmbd \(dispon[ií]vel: (\d+) KB, m[ií]nimo: (\d+) KB\)$/, 'Insufficient Flash space for ksmbd (available: $1 KB, minimum: $2 KB)')
			.replace(/^Espa[cç]o insuficiente na Flash para Wake-on-LAN \(dispon[ií]vel: (\d+) KB, m[ií]nimo: (\d+) KB\)$/, 'Insufficient Flash space for Wake-on-LAN (available: $1 KB, minimum: $2 KB)')
			.replace(/^Espa[cç]o Flash em overlay insuficiente \(< 1200KB\) para instalar o usteer sem comprometer atualiza[cç][oõ]es do Ark Panel\.$/, 'Insufficient /overlay Flash space (< 1200 KB) to install usteer without risking Ark Panel updates.')
			.replace(/^Fastpath desativado \(Full Cone NAT ativo exige travessia completa de hooks NAT\)$/, 'Fastpath disabled (active Full Cone NAT requires full NAT hook traversal)')
			.replace(/^Qualcomm NSS\/ECM nativo em sil[ií]cio \(flow_offloading mantido em 0 para evitar conflito com qca-nss-ecm\)$/, 'Native Qualcomm NSS/ECM in silicon (flow_offloading kept at 0 to avoid qca-nss-ecm conflict)')
			.replace(/^Hardware PPE desativado \(T[uú]nel WAN DS-Lite\/MAP\/464XLAT ou VPN de rota padr[aã]o incompat[ií]vel com PPE\)$/, 'Hardware PPE disabled (DS-Lite/MAP/464XLAT WAN tunnel or default-route VPN incompatible with PPE)')
			.replace(/^Hardware PPE em Sil[ií]cio \(Vaz[aã]o m[aá]xima com CPU livre\)$/, 'Hardware PPE in Silicon (Maximum throughput with zero CPU load)')
			.replace(/^Software Flowtable \(Est[aá]vel e otimizado para a arquitetura\)$/, 'Software Flowtable (Stable and tuned for this architecture)')
			.replace(/^Nativo por hardware \(an[eé]is de DMA dedicados, irqbalance dispensado\)$/, 'Native hardware DMA rings (irqbalance not needed)')
			.replace(/^Desativado manualmente pelo usu[aá]rio \(irqbalance preservado\)$/, 'Manually disabled by user (irqbalance preserved)')
			.replace(/^Ativado \(distribui tarefas entre os (\d+) n[uú]cleos\)$/, 'Enabled (distributes tasks across $1 cores)')
			.replace(/^Multicore detectado \((\d+) n[uú]cleos\)$/, 'Multicore detected ($1 cores)')
			.replace(/^Desativado \(CPU de 1 n[uú]cleo dispensa troca de contexto\)$/, 'Disabled (single-core CPU avoids context switching)')
			.replace(/^Overhead corrigido para (.+?) \(linklayer=atm\) para (.+)\.$/, 'Overhead fixed to $1 (linklayer=atm) for $2.')
			.replace(/^Desalinhado: configurado '(.+?)' \((.+?)\), esperado (.+?) \(linklayer=atm\) para (.+)\.$/, "Mismatched: configured '$1' ($2), expected $3 (linklayer=atm) for $4.")
			.replace(/^Overhead corrigido de '(.+?)' para (.+?) \((.+?), mpu (\d+)\) para (.+)\.$/, "Overhead fixed from '$1' to $2 ($3, mpu $4) for $5.")
			.replace(/^Desalinhado: configurado '(.+?)' \((.+?), mpu=(.+?)\), esperado (.+?) \((.+?), mpu (\d+)\) para (.+)\.$/, "Mismatched: configured '$1' ($2, mpu=$3), expected $4 ($5, mpu $6) for $7.")
			.replace(/^Desalinhado: configurado '(.+?)', esperado '(.+?)'\.$/, "Mismatched: configured '$1', expected '$2'.")
			.replace(/Cabo DOCSIS \(enquadramento L2 18B\/mpu 64\)/g, 'DOCSIS Cable (18B L2 framing / mpu 64)')
			.replace(/Fibra FTTH\/PPPoE \(cobertura L1\/L2 anti-bufferbloat\)/g, 'FTTH Fiber/PPPoE (L1/L2 anti-bufferbloat overhead)')
			.replace(/Fibra FTTH\/IPoE \(enquadramento L1\/L2 Ethernet\)/g, 'FTTH Fiber/IPoE (Ethernet L1/L2 framing)')
			.replace(/VDSL2 PTM \(enquadramento 64\/65B \+ keyword ptm\)/g, 'VDSL2 PTM (64/65B framing + ptm keyword)')
			.replace(/ADSL ATM \(celulas 53B, linklayer=atm\)/g, 'ADSL ATM (53-byte cells, linklayer=atm)')
			.replace(/Starlink LEO \(enquadramento Ethernet L2\)/g, 'Starlink LEO (Ethernet L2 framing)')
			.replace(/4G\/5G FWA \(enquadramento portadora celular\)/g, '4G/5G FWA (cellular carrier framing)')
			.replace(/Radio Fixo \/ WISP \(enquadramento Ethernet L2\)/g, 'Fixed Wireless / WISP (Ethernet L2 framing)')
			.replace(/Ethernet Direta \/ Link Dedicado/g, 'Direct Ethernet / Dedicated Fiber')
			.replace(/Fibra GPON\/PPPoE \(cobertura total L1\/L2 anti-bufferbloat\)/g, 'GPON Fiber/PPPoE (full L1/L2 anti-bufferbloat overhead)')
			.replace(/Ethernet \/ Cabo DOCSIS \(enquadramento L2 padrao\)/g, 'Ethernet / DOCSIS Cable (standard L2 framing)')
			.replace(/^Modo Manual ativo \((.+?), linklayer=(.+?)\); preferencia do usuario preservada\.$/, 'Manual mode active ($1, linklayer=$2); user preference preserved.')
			.replace(/^Sem overhead \(0B, linklayer=none\) configurado explicitamente e preservado\.$/, 'Zero overhead (0B, linklayer=none) explicitly configured and preserved.')
			.replace(/^Enquadramento ADSL\/ATM preservado \((.+?), linklayer=atm\)\.$/, 'ADSL/ATM framing preserved ($1, linklayer=atm).')
			.replace(/^Conflito detectado\. Fastpath desativado com snapshot salvo para preservar mapeamento Full Cone NAT\.$/, 'Conflict detected. Fastpath disabled with saved snapshot to preserve Full Cone NAT mapping.')
			.replace(/^Fastpath ativo junto com Full Cone NAT: o fast-path pode contornar o mapeamento fullcone\.$/, 'Fastpath active alongside Full Cone NAT: fast-path may bypass full-cone mapping.')
			.replace(/^Conflito detectado\. Fastpath desativado com snapshot salvo para evitar quebra na traducao NAT64\.$/, 'Conflict detected. Fastpath disabled with saved snapshot to prevent breaking NAT64 translation.')
			.replace(/^Fastpath ativo junto com NAT64 \(Jool IPv6-Only\): fast-path pode quebrar traducao IPv6\/IPv4\.$/, 'Fastpath active alongside NAT64 (Jool IPv6-Only): fast-path may break IPv6/IPv4 translation.')
			.replace(/^Conflito Qualcomm QSDK detectado: flow_offloading\/xt_FLOWOFFLOAD desativado porque qca-nss-ecm\/PPE ja acelera em silicio\.$/, 'Qualcomm QSDK conflict detected: flow_offloading/xt_FLOWOFFLOAD disabled because qca-nss-ecm/PPE already accelerates in silicon.')
			.replace(/^flow_offloading ativo junto com Qualcomm qca-nss-ecm\/PPE pode causar conflito de conntrack ou instabilidade no kernel QSDK\.$/, 'flow_offloading active alongside Qualcomm qca-nss-ecm/PPE may cause conntrack conflicts or QSDK kernel instability.')
			.replace(/^Aceleracao Qualcomm NSS\/ECM nativa ativa \(flow_offloading mantido desligado para evitar conflito com qca-nss-ecm\)\.$/, 'Native Qualcomm NSS/ECM acceleration active (flow_offloading kept off to avoid qca-nss-ecm conflict).')
			.replace(/^Fastpath\/PPE mantido desativado para compatibilidade com tunel WAN \(DS-Lite\/MAP\/464XLAT\)\.$/, 'Fastpath/PPE kept disabled for WAN tunnel compatibility (DS-Lite/MAP/464XLAT).')
			.replace(/^Sem SQM, Multi-WAN ou tunel incompat[ií]vel detectado\. Fastpath e Hardware Offload religados para maxima vazao\.$/, 'No SQM, Multi-WAN, or incompatible tunnel detected. Fastpath and Hardware Offload re-enabled for maximum throughput.')
			.replace(/^Fastpath desativado, mas nao ha SQM, Multi-WAN nem tunel para justifica-lo\. Habilite-o para ganhar maxima vazao\.$/, 'Fastpath disabled, with no SQM, Multi-WAN, or tunnel requiring it. Enable it for maximum throughput.')
			.replace(/^Sem conflitos entre Fastpath, SQM, Multi-WAN, tuneis WAN, Full Cone NAT, NAT64 e Limites por Dispositivo\.$/, 'No conflicts between Fastpath, SQM, Multi-WAN, WAN tunnels, Full Cone NAT, NAT64, and Per-Device Limits.')
			.replace(/^Qualcomm qca-nss-ecm gerencia o offload nativo\. flow_offloading_hw corrigido para 0 para evitar conflito com xt_FLOWOFFLOAD\.$/, 'Qualcomm qca-nss-ecm manages native offload. flow_offloading_hw set to 0 to avoid xt_FLOWOFFLOAD conflict.')
			.replace(/^flow_offloading_hw ativado em firmware Qualcomm QSDK com qca-nss-ecm \(conflito potencial com offload nativo ECM\/PPE\)\.$/, 'flow_offloading_hw enabled on Qualcomm QSDK firmware with qca-nss-ecm (potential conflict with native ECM/PPE offload).')
			.replace(/^Tunel WAN \(DS-Lite\/MAP\/464XLAT\/WireGuard\) incompativel com Flow Offloading SW\/HW\. flow_offloading e flow_offloading_hw corrigidos para 0\.$/, 'WAN tunnel (DS-Lite/MAP/464XLAT/WireGuard) incompatible with SW/HW Flow Offloading. flow_offloading and flow_offloading_hw set to 0.')
			.replace(/^Flow Offloading SW\/HW ativo com tunel WAN \(DS-Lite\/MAP\/464XLAT\/WireGuard\) pode corromper pacotes ou quebrar NAT46\/MTU\.$/, 'SW/HW Flow Offloading active with WAN tunnel (DS-Lite/MAP/464XLAT/WireGuard) may corrupt packets or break NAT46/MTU.')
			.replace(/^Modo AP\/Ponte: residuos legados em dhcp\.lan \((.+)\) e \/tmp\/dhcp\.leases limpos \(DHCP gerenciado pelo Roteador Mestre\)\.$/, 'AP/Bridge mode: legacy entries in dhcp.lan ($1) and /tmp/dhcp.leases cleared (DHCP managed by Master Router).')
			.replace(/^Modo AP\/Ponte com opcoes DHCP legadas em dhcp\.lan \((.+)\) — dnsmasq local desligado; remova residuos para evitar conflito com o Mestre\.$/, 'AP/Bridge mode with legacy DHCP options in dhcp.lan ($1) — local dnsmasq off; remove leftovers to avoid conflicts with Master.')
			.replace(/^Modo AP\/Ponte ativo: servidor DHCP local \(dnsmasq\) desativado intencionalmente \(concessoes gerenciadas pelo Roteador Mestre\)\.$/, 'AP/Bridge mode active: local DHCP server (dnsmasq) intentionally disabled (leases managed by Master Router).')
			.replace(/^Servidor DHCP\/RA e opcoes legadas desativados no Ponto de Acesso \(AP\/HUB\) para evitar Rogue DHCP\/RA e Duplo NAT\.$/, 'DHCP/RA server and legacy options disabled on Access Point (AP/HUB) to prevent Rogue DHCP/RA and Double NAT.')
			.replace(/^Servidor DHCP\/RA ou opcoes legadas ativos em Ponto de Acesso \(AP\/HUB\) \(Risco de Rogue DHCP e Duplo NAT\)\.$/, 'DHCP/RA server or legacy options active on Access Point (AP/HUB) (Risk of Rogue DHCP and Double NAT).')
			.replace(/^Servidor DHCP local devidamente desativado \(Mestre distribui IPs\)\.$/, 'Local DHCP server properly disabled (Master assigns IPs).')
			.replace(/^Assistente usteer ativado \(perfil (.+?)\) com (.+?), band_steering=(.+?) dBm e RNR configurados\.$/, 'usteer assistant enabled ($1 profile) with $2, band_steering=$3 dBm, and RNR configured.')
			.replace(/^M[oó]dulo usteer instalado e ativado \(perfil (.+?)\) com (.+?), band_steering=(.+?) dBm e RNR configurados\.$/, 'usteer module installed and enabled ($1 profile) with $2, band_steering=$3 dBm, and RNR configured.')
			.replace(/^Rede Wi-Fi unificada sem usteer\. Falha ao baixar o pacote dos reposit[oó]rios OpenWrt\.$/, 'Unified Wi-Fi network without usteer. Failed to download package from OpenWrt repositories.')
			.replace(/^Rede Wi-Fi unificada sem usteer\. Download adiado por falta de conex[aã]o [àa] internet\.$/, 'Unified Wi-Fi network without usteer. Download deferred due to no internet connection.')
			.replace(/^WAN (.+) n[aã]o configurada$/, 'WAN $1 not configured')
			.replace(/^WAN (.+) inativa$/, 'WAN $1 inactive')
			.replace(/^Dispositivo SQM inv[aá]lido para (.+)$/, 'Invalid SQM device for $1')
			.replace(/^Dispositivo SQM n[aã]o corresponde a (.+)$/, 'SQM device does not match $1')
			.replace(/^Falha ao restaurar SQM; snapshot preservado em (.+)$/, 'Failed to restore SQM; snapshot preserved at $1')
			.replace(/^Campo (SQM|Wi-Fi|WAN|LAN) inv[aá]lido: (.+)$/, 'Invalid $1 field: $2')
			.replace(/^Campo inv[aá]lido: (.+)$/, 'Invalid field: $1')
			.replace(/^MLO bloqueado em Qualcomm QSDK \(mlo_mbssid=0\): radio (.+) possui (\d+) VAPs ativos; desative VAPs secundarios antes de habilitar MLO\.$/, 'MLO blocked on Qualcomm QSDK (mlo_mbssid=0): radio $1 has $2 active VAPs; disable secondary VAPs before enabling MLO.')
			.replace(/^802\.11h e obrigatorio no canal DFS (\d+); altere para um canal nao-DFS antes de desativar\.$/, '802.11h is required on DFS channel $1; switch to a non-DFS channel before disabling.')
			.replace(/^Endere[cç]o IPv4 do Roteador Mestre inv[aá]lido: (.+)$/, 'Invalid Master Router IPv4 address: $1')
			.replace(/^Roteador Mestre em (.+) n[aã]o respondeu ou recusou o c[oó]digo de pareamento$/, 'Master Router at $1 did not respond or rejected the pairing code')
			.replace(/^IP da ONU\/Modem inv[aá]lido: (.+)$/, 'Invalid ONT/Modem IP: $1')
			.replace(/^O IP da ONU \((.+)\) n[aã]o pode estar na mesma faixa da rede local LAN \((.+)\)$/, 'ONT IP ($1) cannot be in the same subnet as local LAN ($2)')
			.replace(/^A porta (.+) j[aá] est[aá] em uso pela interface (.+)\. Libere-a primeiro\.$/, 'Port $1 is already in use by interface $2. Release it first.')
			.replace(/^Conflito de prioridade: A interface (.+) j[aá] utiliza a m[eé]trica (.+)\. Cada WAN deve ter um peso exclusivo para evitar instabilidade de rotas\.$/, 'Priority conflict: Interface $1 already uses metric $2. Each WAN must have a unique metric to avoid routing instability.')
			.replace(/^A rede LAN \((.+)\) n[aã]o pode usar a mesma faixa da interface (.+) \((.+)\)\.$/, 'LAN subnet ($1) cannot overlap with interface $2 ($3).')
			.replace(/^Driver ou hardware n[aã]o suporta MTU (\d+) na porta (.+)$/, 'Driver or hardware does not support MTU $1 on port $2')
			.replace(/^IP (.+) j[aá] est[aá] em uso pelo dispositivo '(.+)'\. Escolha outro IP ou deixe vazio para alocacao automatica\.$/, "IP $1 is already in use by device '$2'. Choose another IP or leave empty for automatic allocation.")
			.replace(/^Atualizador de firmware via LuCI$/, 'LuCI firmware updater')
			.replace(/^Gerenciador LuCI de pacotes$/, 'LuCI package manager')
			.replace(/^IPv6 cliente\/servidor$/, 'IPv6 client/server')
			.replace(/^Tradu[cç][oõ]es dos apps LuCI extras$/, 'Extra LuCI app translations')
			.replace(/^Res[ií]duos de instala[cç][oõ]es incompletas$/, 'Leftovers from incomplete installations')
			.replace(/^Dispens[aá]vel quando o ARK Router controla atualiza[cç][aã]o\/backup\.$/, 'Optional when ARK Router manages updates and backups.')
			.replace(/^Neste firmware fica preso [àa] cole[cç][aã]o LuCI; n[aã]o [eé] seguro remover sem remover o LuCI base\.$/, 'Bundled with LuCI metapackage on this firmware; unsafe to remove without removing core LuCI.')
			.replace(/^Remove cliente\/servidor IPv6 quando presentes\. O protocolo LuCI pode ficar protegido pela cole[cç][aã]o LuCI base\.$/, 'Removes IPv6 client/server when present. LuCI protocol package may remain protected by base LuCI.')
			.replace(/^Opcional\. O ARK Router mant[eé]m ingl[eê]s fixo como fallback e usa seu pr[oó]prio idioma selecionado\.$/, 'Optional. ARK Router keeps English fallback and uses its own selected language.')
			.replace(/^Opcional\. Remova somente se n[aã]o precisa abrir portas automaticamente para consoles\/apps\.$/, 'Optional. Remove only if consoles/apps do not need automatic port forwarding.')
			.replace(/^Remove arquivos tempor[aá]rios e res[ií]duos pr[oó]prios do Speedify quando n[aã]o estiver instalado\.$/, 'Removes temporary files and Speedify leftovers when Speedify is not installed.')
			.replace(/^Bloqueio de política TLS \(somente URLs HTTPS válidas sem espaços ou cabeçalhos inválidos\)\.(.*)$/, 'TLS policy violation (only valid HTTPS URLs without spaces or invalid headers).$1')
			.replace(/^Tempo limite de conexão esgotado ao baixar do GitHub\.(.*)$/, 'Connection timed out while downloading from GitHub.$1')
			.replace(/^Falha de rede ao conectar ao GitHub\.(.*)$/, 'Network error while connecting to GitHub.$1')
			.replace(/^Erro fatal: Falha ao baixar (.+?) com verificação TLS válida \((.+)\)\.$/, 'Fatal error: Failed to download $1 with valid TLS verification ($2).')
			.replace(/\(Certificados CA do sistema ausentes\)/g, '(System CA certificates missing)')
			.replace(/\(Relógio do roteador dessincronizado\)/g, '(Router clock out of sync)')
			.replace(/\(Bloqueio de política TLS\)/g, '(TLS policy violation)')
			.replace(/\(HTTP 404 não encontrado\)/g, '(HTTP 404 not found)')
			.replace(/\(Limite da API do GitHub HTTP 403\)/g, '(GitHub API HTTP 403 rate limit)')
			.replace(/\(Falha uclient-fetch CSP HTTPS\)/g, '(uclient-fetch HTTPS CSP failure)')
			.replace(/\(Tempo limite de conexão esgotado\)/g, '(Connection timed out)')
			.replace(/\(Falha de rede ao conectar\)/g, '(Network connection failure)')
			.replace(/^Arquivo de pacote indispon[ií]vel$/, 'Package asset unavailable')
			.replace(/^Pacote de atualiza[cç][aã]o indispon[ií]vel$/, 'Update package asset unavailable')
			.replace(/^Downgrade bloqueado: a vers[aã]o instalada \((.+)\) [eé] mais recente que o release \((.+)\)\.$/, 'Downgrade blocked: installed version ($1) is newer than release ($2).')
			.replace(/^Espa[cç]o insuficiente na Flash \(\/overlay\): apenas (\d+) KB livres \(m[ií]nimo necess[aá]rio: (\d+) KB\)\.$/, 'Insufficient /overlay flash space: only $1 KB free (minimum $2 KB required).')
			.replace(/^Atualiza[cç][aã]o baixada, mas a vers[aã]o instalada continua antiga \((.+) < (.+)\)\. O arquivo do release pode estar desatualizado ou rejeitado pelo gerenciador\.$/, 'Update downloaded, but installed version remains older ($1 < $2). Release asset may be outdated or rejected by package manager.')
			.replace(/^O IRQ Balance [eé] desnecess[aá]rio e contraindicado neste hardware: interrup[cç][oõ]es e an[eé]is de DMA s[aã]o distribu[ií]dos nativamente em sil[ií]cio\.$/, 'IRQ Balance is unnecessary and contraindicated on this hardware: interrupts and DMA rings are distributed natively in silicon.')
			.replace(/^O irqbalance n[aã]o pode ser ativado em roteadores com filas Ethernet\/PPE nativas em hardware\.$/, 'irqbalance cannot be enabled on routers with native hardware Ethernet/PPE queues.')
			.replace(/^Ignorando irqbalance: o hardware gerencia as filas nativamente em sil[ií]cio\.$/, 'Skipping irqbalance: hardware handles queues natively in silicon.')
			.replace(/^Baixando do GitHub Release v(.+)\.\.\.$/, 'Downloading from GitHub Release v$1...')
			.replace(/^Baixando URL principal: (.+)$/, 'Downloading primary URL: $1')
			.replace(/^Baixando fallback de releases\/latest\.\.\.$/, 'Fallback downloading from releases/latest...')
			.replace(/^Baixando (.+) via API de Assets do GitHub Release\.\.\.$/, 'Downloading $1 via GitHub Release Asset API...')
			.replace(/^Vers[aã]o instalada ap[oó]s a atualiza[cç][aã]o: (.+)$/, 'Installed version after update: $1')
			.replace(/^Bloqueado: o hardware distribui interrup[cç][oõ]es nativamente em sil[ií]cio\.$/, 'Blocked: hardware distributes interrupts natively in silicon.')
			.replace(/^Calibra[cç][aã]o de hardware aplicada$/, 'Hardware tuning applied')
			.replace(/^R[aá]dio Qualcomm QSDK ainda inicializando \(coldboot\); aguarde alguns segundos$/, 'Qualcomm QSDK radio still initializing (coldboot); wait a few seconds')
			.replace(/^IP remoto n[aã]o identificado$/, 'No remote IP')
			.replace(/^Acesso restrito a dispositivos locais da rede LAN\/Mesh$/, 'Access restricted to local LAN/Mesh peers')
			.replace(/^Token do cluster restrito [àa] sincroniza[cç][aã]o de leases; abra a janela de pareamento de 180s no Mestre para exportar credenciais Wi-Fi\/Mesh\.$/, 'Cluster bearer token restricted to leases sync; open 180s pairing window on Master to export Wi-Fi/Mesh credentials.')
			.replace(/^Piso do backhaul Mesh 802\.11s \(-65 dBm\)$/, 'Mesh 802.11s backhaul floor (-65 dBm)')
			.replace(/^Piso de pot[eê]ncia TX travado: (.+?) dBm$/, 'TX power floor locked: $1 dBm')
			.replace(/^Revers[aã]o autom[aá]tica \(\+2 dB\) por cliente fraco: (.+)$/, 'Auto-revert (+2 dB) for weak client: $1')
			.replace(/^Refor[cç]o emergencial \(\+3 dB\) por cliente fraco: (.+)$/, 'Emergency boost (+3 dB) for weak client: $1')
			.replace(/^Prote[cç][aã]o CHD \((.+?)\): (.+)$/, 'CHD protection ($1): $2')
			.replace(/^STA (.+?) falha TX (.+)$/, 'STA $1 TX failure $2')
			.replace(/^STA (.+?) retentativas (.+)$/, 'STA $1 retries $2')
			.replace(/^STA (.+?) RSSI (.+) dBm$/, 'STA $1 signal $2 dBm')
			.replace(/^STA (.+?) MCS (.+)$/, 'STA $1 rate MCS $2')
			.replace(/^Item inv[aá]lido: (.+)$/, 'Invalid item: $1')
			.replace(/^Item protegido ou vinculado a depend[eê]ncia base: (.+)$/, 'Protected item or linked to base dependency: $1')
			.replace(/^Servidor AFTR de (.+) inv[aá]lido$/, 'Invalid AFTR server for $1')
			.replace(/^Interface tunlink de (.+) inv[aá]lida$/, 'Invalid tunlink interface for $1')
			.replace(/^Par[aâ]metro (.+?) inv[aá]lido$/, 'Invalid parameter $1')
			.replace(/^DNS WAN1 inv[aá]lido: (.+)$/, 'Invalid WAN1 DNS: $1')
			.replace(/^DNS WAN2 inv[aá]lido: (.+)$/, 'Invalid WAN2 DNS: $1')
			.replace(/^DNS WAN inv[aá]lido: (.+)$/, 'Invalid WAN DNS: $1')
			.replace(/^DNS inv[aá]lido para modo AP\/HUB: (.+)$/, 'Invalid DNS for AP/HUB mode: $1')
			.replace(/^DNS do sat[eé]lite inv[aá]lido: (.+)$/, 'Invalid satellite DNS: $1')
			.replace(/^DNS inv[aá]lido: (.+)$/, 'Invalid DNS: $1')
			.replace(/^MAC WAN inv[aá]lido: (.+)$/, 'Invalid WAN MAC: $1')
			.replace(/^MAC de (.+) inv[aá]lido$/, 'Invalid MAC for $1')
			.replace(/^IP do modem de (.+) inv[aá]lido$/, 'Invalid modem IP for $1')
			.replace(/^M[oó]dulo inv[aá]lido: (.+)$/, 'Invalid module: $1')
			.replace(/^SQM Overhead ([^()]+)$/, 'SQM Overhead ($1)')
			.replace(/^SQM CAKE ([^()]+)$/, 'SQM CAKE ($1)')
			.replace(/^SQM (?!Overhead\b|CAKE\b|\()([^()]+)$/, 'SQM ($1)')
			.replace(/^MTU Baby Jumbo \((.+)\)$/, 'Baby Jumbo MTU ($1)')
			.replace(/^Interface wan6 ausente em modo (.+?)\. Criada e vinculada a (.+?) com DHCPv6 client ativo \(modo (.+?) preservado\)\.$/, 'Interface wan6 missing in $1 mode. Created and bound to $2 with active DHCPv6 client ($3 mode preserved).')
			.replace(/^OK \(FT-SAE centralizado\): (\d+) interface\(s\) WPA3 com r0kh\/r1kh sincronizados e port[oõ]es validados\.$/, 'OK (centralized FT-SAE): $1 WPA3 interface(s) with synced r0kh/r1kh and validated gates.')
			.replace(/^Daemon usteer calibrado em modo (Multi-AP|Solo) \(perfil (.+?)\) com (.+?), ssid_list sincronizado, histerese \((.+?) dB\), roam_scan\/trigger=0\/0, band_steering=(.+?)ms\/(.+?) dBm, max_retry_band=5 e zero chutes for[cç]ados\.$/, 'usteer daemon calibrated in $1 mode ($2 profile) with $3, synced ssid_list, hysteresis ($4 dB), roam_scan/trigger=0/0, band_steering=$5ms/$6 dBm, max_retry_band=5, and zero forced kicks.')
			.replace(/^usteer ativo, mas lista ssid_list desatualizada em rela[cç][aã]o aos SSIDs LAN ativos \(impede (.+?) e band steering\)\.$/, 'usteer active, but ssid_list is out of sync with active LAN SSIDs (blocks $1 and band steering).')
			.replace(/^usteer ativo, mas par[aâ]metros de roaming \((.+?), RNR, rrm_beacon_report, auth_cache, perfil (.+?) ou anti-chute\) descalibrados\.$/, 'usteer active, but roaming parameters ($1, RNR, rrm_beacon_report, auth_cache, $2 profile, or anti-kick) are miscalibrated.')
			.replace(/^Assistente de Band Steering \(usteer\) ativo em modo (Multi-AP|Solo) \(perfil (.+?)\) com (.+?), histerese \((.+?) dB\), roam_scan\/trigger=0\/0, max_retry_band=5 e zero chutes for[cç]ados\.$/, 'Band Steering assistant (usteer) active in $1 mode ($2 profile) with $3, hysteresis ($4 dB), roam_scan/trigger=0/0, max_retry_band=5, and zero forced kicks.')
			.replace(/^Servidor NTP local\/preserva[cç][aã]o de rel[oó]gio habilitado \((.+?)\) • Intercept UDP 123 ativo\.$/, 'Local NTP server / clock preservation enabled ($1) • UDP 123 intercept active.')
			.replace(/^Servidor NTP local\/preserva[cç][aã]o de rel[oó]gio habilitado \((.+?)\)\.$/, 'Local NTP server / clock preservation enabled ($1).')
			.replace(/^Estado de packet_steering sincronizado com ark-hardware-tune \(packet_steering=(.+)\)\.$/, 'packet_steering state synchronized with ark-hardware-tune (packet_steering=$1).')
			.replace(/^packet_steering=(.+?) divergente do esperado \((.+?)\) ou servico S25packet_steering em conflito com ark-hardware-tune\.$/, 'packet_steering=$1 differs from expected ($2) or S25packet_steering service conflicts with ark-hardware-tune.')
			.replace(/^Packet Steering ainda ativo \(packet_steering=(.+?)\) apesar da preferencia do usuario por desativado\.$/, 'Packet Steering still active (packet_steering=$1) despite user preference to keep it disabled.')
			.replace(/^miniupnpd reportou NAT restritivo\/simetrico via STUN \((.+?)\) e pausou o encaminhamento de portas\. Verifique DMZ\/Bridge na ONT upstream\.$/, 'miniupnpd reported restrictive/symmetric NAT via STUN ($1) and paused port forwarding. Check DMZ/Bridge mode on the upstream ONT.')
			.replace(/^NAT Aberto ativo via (.+)\.$/, 'Open NAT active via $1.')
			.replace(/^Raiz SQM ausente ou inesperada em (.+)$/, 'Missing or unexpected SQM root qdisc on $1')
			.replace(/^Folha FQ-CoDel ausente na classe 1:(.+?) de (.+)$/, 'Missing FQ-CoDel leaf in class 1:$1 on $2')
			.replace(/^Classe HFSC 1:(.+?) ausente em (.+)$/, 'Missing HFSC class 1:$1 on $2')
			.replace(/^Redirecionamento IFB ausente em (.+)$/, 'Missing IFB redirect on $1')
			.replace(/^Dispositivo f[ií]sico inv[aá]lido para (.+)$/, 'Invalid physical device for $1')
			.replace(/^Modo inv[aá]lido: (.+?) \(use: (.+)\)$/, 'Invalid mode: $1 (use: $2)')
			.replace(/^(?:Canal|Channel) 2,4 GHz inv[aá]lido \((.+)\)$/, 'Invalid 2.4 GHz channel ($1)')
			.replace(/^(?:Canal|Channel) 5 GHz inv[aá]lido$/, 'Invalid 5 GHz channel')
			.replace(/^(?:Canal|Channel) 5 GHz (.+?) \(UNII-3\) n[aã]o autorizado para o pa[ií]s (.+)$/, '5 GHz channel $1 (UNII-3) not authorized for country $2')
			.replace(/^(?:Canal|Channel) 6 GHz inv[aá]lido \((.+)\)$/, 'Invalid 6 GHz channel ($1)')
			.replace(/^(?:Canal|Channel) 5G inv[aá]lido$/, 'Invalid 5G channel')
			.replace(/^(?:Canal|Channel) 2\.4G inv[aá]lido$/, 'Invalid 2.4G channel')
			.replace(/^Modo de canais RRM inv[aá]lido: (.+)$/, 'Invalid RRM channel mode: $1')
			.replace(/^Modo de potencia TX inv[aá]lido: (.+)$/, 'Invalid TX power mode: $1')
			.replace(/^Perfil de roaming inv[aá]lido: (.+)$/, 'Invalid roaming profile: $1')
			.replace(/^Janela silenciosa inv[aá]lida: (.+)$/, 'Invalid quiet window: $1')
			.replace(/^Par[aâ]metro allow_dfs_160 inv[aá]lido: (.+)$/, 'Invalid allow_dfs_160 parameter: $1')
			.replace(/^Pol[ií]tica 6 GHz 2-AP inv[aá]lida: (.+)$/, 'Invalid 6 GHz 2-AP policy: $1')
			.replace(/^Modo rrm-apply inv[aá]lido: (.+?) \(use now ou schedule\)$/, 'Invalid rrm-apply mode: $1 (use now or schedule)')
			.replace(/^Falha ao sincronizar cluster_token do Mestre \((.+?)\): abra a janela de 180s no Mestre e informe o c[oó]digo\.$/, 'Failed to sync cluster_token from Master ($1): open the 180s pairing window on Master and enter the code.')
			.replace(/^Comando RRM\/Cluster desconhecido: (.+)$/, 'Unknown RRM/Cluster command: $1')
			.replace(/^FT-SAE bloqueado pelo port[aã]o: (.+)$/, 'FT-SAE blocked by gate: $1')
			.replace(/^Limiar punct_acs_threshold inv[aá]lido: (.+?) \(use 0 ou 50\.\.90; padrao 75\)$/, 'Invalid punct_acs_threshold: $1 (use 0 or 50..90; default 75)')
			.replace(/^Limiar punct_acs_threshold fora da faixa segura \(50\.\.90; recomendado 75, nunca 20\): (.+)$/, 'punct_acs_threshold out of safe range (50..90; recommended 75, never 20): $1')
			.replace(/^Preamble Puncturing bloqueado: (.+)$/, 'Preamble Puncturing blocked: $1')
			.replace(/^AFC Standard Power bloqueado: (.+?) \((.+)\)$/, 'AFC Standard Power blocked: $1 ($2)')
			.replace(/^Coleta 802\.11k E-4 bloqueada: (.+)$/, '802.11k E-4 collection blocked: $1')
			.replace(/^FT-SAE ativo com port[aã]o violado \((.+)\)\.$/, 'FT-SAE active with violated gate ($1).')
			.replace(/^Puncturing removido por incompatibilidade atual \((.+)\)\.$/, 'Puncturing removed due to current incompatibility ($1).')
			.replace(/^Puncturing ativo fora das precondi[cç][oõ]es \((.+)\)\.$/, 'Puncturing active outside preconditions ($1).')
			.replace(/^AFC n[aã]o ativo em SP \(estado: (.+?)\)\. R[aá]dio protegido em LPI\.$/, 'AFC not active in SP (state: $1). Radio protected in LPI.')
			.replace(/^Comando RRM Fase 4 desconhecido: (.+)$/, 'Unknown RRM Phase 4 command: $1')
			.replace(/^Formato de pacote Speedify n[aã]o reconhecido para extra[cç][aã]o: (.+)$/, 'Unrecognized Speedify package format for extraction: $1')
			.replace(/^Espa[cç]o interno insuficiente para Speedify\. Livre: (\d+) KB; recomendado: (\d+) KB\. Use armazenamento externo\/extroot ou modo RAM experimental\.$/, 'Insufficient internal space for Speedify. Free: $1 KB; recommended: $2 KB. Use external storage/extroot or experimental RAM mode.')
			.replace(/^Usando pacote Speedify em cache: (.+)$/, 'Using cached Speedify package: $1')
			.replace(/^Runtime Speedify inv[aá]lido em (.+)\.$/, 'Invalid Speedify runtime in $1.')
			.replace(/^Destino externo inv[aá]lido: (.+)$/, 'Invalid external destination: $1')
			.replace(/^Armazenamento externo n[aã]o encontrado em (.+)\.$/, 'External storage not found at $1.')
			.replace(/^Espa[cç]o externo insuficiente em (.+)\.$/, 'Insufficient external storage space at $1.')
			.replace(/^Sem espa[cç]o suficiente para Speedify\. Interno livre: (\d+) KB, precisa (\d+) KB\. \/tmp livre: (\d+) KB, precisa (\d+) KB\. Use armazenamento externo\/extroot ou libere espa[cç]o\.$/, 'Insufficient space for Speedify. Internal free: $1 KB, needs $2 KB. /tmp free: $3 KB, needs $4 KB. Use external storage/extroot or free up space.')
			.replace(/^A[cç][aã]o Speedify desconhecida: (.+)$/, 'Unknown Speedify action: $1')
			.replace(/^IP do cliente conflita com o endere[cç]o do servidor WireGuard \((.+)\)$/, 'Client IP conflicts with WireGuard server address ($1)')
			.replace(/^IP (.+?) est[aá] fora da sub-rede do servidor WireGuard \((.+)\)$/, 'IP $1 is outside the WireGuard server subnet ($2)')
			.replace(/^IP ou faixa CIDR inv[aá]lida: (.+)$/, 'Invalid IP or CIDR range: $1')
			.replace(/^Modo de acesso VPN inv[aá]lido: (.+)$/, 'Invalid VPN access mode: $1')
			.replace(/^Endere[cç]o \(Address\) inv[aá]lido no \.conf: (.+)$/, 'Invalid Address in .conf: $1')
			.replace(/^Servidor DNS inv[aá]lido no \.conf: (.+)$/, 'Invalid DNS server in .conf: $1')
			.replace(/^Faixa AllowedIPs inv[aá]lida no \.conf: (.+)$/, 'Invalid AllowedIPs range in .conf: $1')
			.replace(/^A[cç][aã]o VPN desconhecida: (.+)$/, 'Unknown VPN action: $1')
			.replace(/^A[cç][aã]o Adblock desconhecida: (.+)$/, 'Unknown Adblock action: $1')
			.replace(/^Conectividade WAN \((.+?)\) — Online$/, 'WAN Connectivity ($1) — Online')
			.replace(/^Conectividade WAN \((.+?)\) — Sem Conex[aã]o \/ Alerta$/, 'WAN Connectivity ($1) — Offline / Alert')
			.replace(/^Conectividade WAN \((.+?)\)$/, 'WAN Connectivity ($1)')
			.replace(/^Link Ativo \((.+?)\)$/, 'Active Link ($1)')
			.replace(/^Porta LAN (\d+)$/, 'LAN Port $1')
			.replace(/^Atividade da porta local (\d+)$/, 'Local port $1 activity')
			.replace(/^Sensor de Sil[ií]cio \((.+)\)$/, 'Silicon Sensor ($1)')
			.replace(/^Modo Full Cone inv[aá]lido: (.+?) \(use 0, 1 ou 2\)$/, 'Invalid Full Cone mode: $1 (use 0, 1, or 2)')
			.replace(/^Tempo de lease DHCP inv[aá]lido: (.+?) \(use ex\.: (.+)\)$/, 'Invalid DHCP lease time: $1 (e.g.: $2)')
			.replace(/^A[cç][aã]o Sistema desconhecida: (.+)$/, 'Unknown System action: $1')
			.replace(/^Subcomando KSMBD inv[aá]lido: (.+)$/, 'Invalid KSMBD subcommand: $1')
			.replace(/^Zona de rede inv[aá]lida: (.+)$/, 'Invalid network zone: $1')
			.replace(/^A[cç][aã]o de usu[aá]rio SMB inv[aá]lida: (.+)$/, 'Invalid SMB user action: $1')
			.replace(/^Falha ao montar (.+?) em (.+)$/, 'Failed to mount $1 on $2')
			.replace(/^Sistema de arquivos inv[aá]lido: (.+)$/, 'Invalid filesystem: $1')
			.replace(/^Utilit[aá]rio (.+?) n[aã]o instalado\. Instale e2fsprogs\/exfat-mkfs\/dosfstools\.$/, 'Utility $1 not installed. Install e2fsprogs/exfat-mkfs/dosfstools.')
			.replace(/^Falha ao formatar em (.+)$/, 'Failed to format as $1')
			.replace(/^A[cç][aã]o de disco inv[aá]lida: (.+)$/, 'Invalid disk action: $1')
			.replace(/^Endere[cç]o MAC inv[aá]lido: (.+)$/, 'Invalid MAC address: $1')
			.replace(/^Interface de rede inv[aá]lida: (.+)$/, 'Invalid network interface: $1')
			.replace(/^Interface de rede n[aã]o encontrada: (.+)$/, 'Network interface not found: $1')
			.replace(/^Falha ao enviar Magic Packet via (.+?) na interface (.+)\.$/, 'Failed to send Magic Packet via $1 on interface $2.')
			.replace(/^Comando storage\/wol desconhecido: (.+)$/, 'Unknown storage/wol command: $1')
			.replace(/^Valor inv[aá]lido \(caracteres de controle bloqueados\) para (.+)$/, 'Invalid value (control characters blocked) for $1')
			.replace(/^Par[aâ]metro desconhecido: (.+)$/, 'Unknown parameter: $1')
			.replace(/^Relat[oó]rio executivo enviado com sucesso!(.*)$/, 'Executive report sent successfully!$1')
			.replace(/^A[cç][aã]o Starlink desconhecida: (.*)$/, 'Unknown Starlink action: $1')
			.replace(/^Sem resposta nos saltos iniciais at[eé] (.+)$/, 'No response on initial hops to $1')
			.replace(/^Modo inv[aá]lido: (.+)$/, 'Invalid mode: $1')
			.replace(/^Dura[cç][aã]o inv[aá]lida: (.+)$/, 'Invalid duration: $1')
			.replace(/^Intervalo inv[aá]lido \(cad[eê]ncia fixa de 1s\): (.+)$/, 'Invalid interval (fixed 1s cadence): $1')
			.replace(/^Modo de sonda inv[aá]lido \(use both ou icmp\): (.+)$/, 'Invalid probe mode (use both or icmp): $1')
			.replace(/^Comando netwatch desconhecido: (.+)$/, 'Unknown netwatch command: $1')
			.replace(/^A antena (.+?) est[aá] sendo consultada\. Tente novamente\.$/, 'Dish $1 is currently being queried. Try again.')
			.replace(/^Interface (.+?) n[aã]o encontrada\.$/, 'Interface $1 not found.')
			.replace(/^Interface (.+?) est[aá] offline\.$/, 'Interface $1 is offline.')
			.replace(/^Dispositivo f[ií]sico de (.+?) n[aã]o identificado\.$/, 'Physical device for $1 not identified.')
			.replace(/^A antena n[aã]o respondeu pela WAN (.+?) \(porta (.+?)\) em (\d+)s\.$/, 'Dish did not respond via WAN $1 (port $2) within $3s.')
			.replace(/^Uso: (.+?) <comando> \[args\.\.\.\]$/, 'Usage: $1 <command> [args...]')
			.replace(/^Uso: (.+?) <comando> \[argumentos\.\.\.\]$/, 'Usage: $1 <command> [arguments...]')
			.replace(/^Comando desconhecido: (.+)$/, 'Unknown command: $1')
			.replace(/^Falha ao iniciar o runtime do Speedify \((.+)\)\.$/, 'Failed to start Speedify runtime ($1).')
			.replace(/^Aviso: pacotes permaneceram na Flash \(protegidos por depend[eê]ncia reversa de DEPENDS\): (.+)$/, 'Warning: packages remained in Flash (protected by reverse DEPENDS): $1')
			.replace(/^M[oó]dulo (.+?) desativado \(user_disabled=1\), mas os pacotes permaneceram na Flash \(protegidos por depend[eê]ncia reversa de DEPENDS\): (.+)$/, 'Module $1 disabled (user_disabled=1), but packages remained in Flash (protected by reverse DEPENDS): $2')
			.replace(/^M[oó]dulo (.+?) desativado \(user_disabled=1\), mas houve falha ao remover pacotes da Flash\.$/, 'Module $1 disabled (user_disabled=1), but failed to remove packages from Flash.')
			.replace(/^ARK Shaper v2 bloqueado [—-] depend[eê]ncias ausentes: (.+)$/, 'ARK Shaper v2 blocked — missing dependencies: $1')
			.replace(/^ARK Cone bloqueado [—-] depend[eê]ncias ausentes: (.+)$/, 'ARK Cone blocked — missing dependencies: $1')
			.replace(/^Zona WAN exposta \((.+?)\): a internet\/rede upstream alcan[cç]a o roteador \(LuCI\/SSH\/DNS\) e a LAN\. Corrija com: (.+?) \(input nunca [eé] alterado automaticamente: anti-lockout\)\.(.*)$/, 'Exposed WAN zone ($1): internet/upstream network can reach the router (LuCI/SSH/DNS) and LAN. Fix with: $2 (input is never auto-changed: anti-lockout).$3')
			.replace(/^Pol[ií]tica permissiva \((.+?)\): convidados alcan[cç]am o roteador\/LAN ou interfaces sem zona s[aã]o encaminhadas livremente\. Recomendado input\/forward='REJECT' \(mantendo regras DHCP\/DNS da rede de convidados\)\.$/, 'Permissive policy ($1): guests can reach the router/LAN or zoneless interfaces forward freely. Recommended input/forward=\'REJECT\' (keeping guest DHCP/DNS rules).')
			.replace(/^SSID '(.+?)' duplicado no mesmo r[aá]dio (.+?) \((.+?)\): VAPs (.+?) com senhas diferentes(.*?)\. Clientes alternam entre BSSIDs e falham na autentica[cç][aã]o \(AP-STA-POSSIBLE-PSK-MISMATCH\): desative ou renomeie a VAP extra\.$/, 'Duplicate SSID \'$1\' on radio $2 ($3): VAPs $4 have different passwords$5. Clients roam across BSSIDs and fail auth (AP-STA-POSSIBLE-PSK-MISMATCH): disable or rename the extra VAP.')
			.replace(/^SSID '(.+?)' anunciado 2x no mesmo r[aá]dio (.+?) \((.+?)\) pelas VAPs (.+?): beacons duplicados desperdi[cç]am airtime e confundem o roaming; mantenha uma VAP por SSID em cada r[aá]dio\.$/, 'SSID \'$1\' advertised twice on radio $2 ($3) by VAPs $4: duplicate beacons waste airtime and confuse roaming; keep one VAP per SSID per radio.')
			.replace(/^SSID '(.+?)' com PMF\/802\.11w ou wpa_key_mgmt divergente \(ieee80211w:(.+?)\): clientes alternam entre WPA-PSK e WPA-PSK-SHA256 e falham no roaming\. Alinhe ieee80211w manualmente \(PMF nunca [eé] alterado automaticamente\)\.$/, 'SSID \'$1\' has mismatched PMF/802.11w or wpa_key_mgmt (ieee80211w:$2): clients bounce between WPA-PSK and WPA-PSK-SHA256 and fail roaming. Align ieee80211w manually (PMF is never auto-changed).')
			.replace(/^beacon_rate convertido de kbps para unidades de 100 kbps \((.+?)\); o hostapd abortava o r[aá]dio com 'invalid legacy beacon_rate'\.$/, 'beacon_rate converted from kbps to 100 kbps units ($1); hostapd aborted the radio with \'invalid legacy beacon_rate\'.')
			.replace(/^beacon_rate em unidade errada \((.+?)\): a UCI usa 100 kbps \(120 = 12 Mbps\), n[aã]o kbps como basic_rate \(12000\)\. O hostapd aborta o r[aá]dio com 'invalid legacy beacon_rate'\.$/, 'beacon_rate uses wrong unit ($1): UCI expects 100 kbps (120 = 12 Mbps), not kbps like basic_rate (12000). hostapd aborts the radio with \'invalid legacy beacon_rate\'.')
			.replace(/^QoS Ingress \((.+?)\)$/, 'QoS Ingress ($1)')
			.replace(/^Download operando com seguran[cç]a em Best Effort \(guard pref 1 skbedit\): kmod-sched-act-pedit\/act-csum ausentes, limpeza DSCP da WAN desativada\. N[AÃ]O instale esses kmods nesta flash SPI-NOR de 16 MB \((.+?) KB livres em \/overlay\): risco de ENOSPC e zero ganho de velocidade ou bufferbloat \(o CAKE continua controlando a fila\)\.$/, 'Download running safely in Best Effort (guard pref 1 skbedit): kmod-sched-act-pedit/act-csum absent, WAN DSCP wash disabled. Do NOT install these kmods on this 16 MB SPI-NOR flash ($1 KB free on /overlay): ENOSPC risk and zero speed/bufferbloat gain (CAKE still shapes the queue).')
			.replace(/^Coer[eê]ncia MTU WAN\/RA \((.+?)\)$/, 'WAN/RA MTU Coherence ($1)')
			.replace(/^dhcp\.lan\.ra_mtu alinhado a (.+?) \(MTU real da WAN (.+?)\); porta Ethernet WAN preservada sem alterar MTU [aà]s cegas\.(.*)$/, 'dhcp.lan.ra_mtu aligned to $1 (real WAN MTU on $2); WAN Ethernet port left untouched without blind MTU changes.$3')
			.replace(/^WAN (.+?) em MTU (.+?) \(sonda=(.+?), UCI device=(.+?)\) com ra_mtu=(.+?) coerente; MSS clamping cobre o TCP\.(.*)$/, 'WAN $1 at MTU $2 (probe=$3, UCI device=$4) with matching ra_mtu=$5; MSS clamping covers TCP.$6')
			.replace(/^WAN (.+?) \((.+?)\) e ra_mtu \((.+?)\) alinhados\.$/, 'WAN $1 ($2) and ra_mtu ($3) are aligned.')
			.replace(/^netdev_budget_usecs=(.+?) abaixo do piso de 2 jiffies \((.+?) us com CONFIG_HZ=(.+?)\): o softirq de rede encerra antes da hora e derruba vaz[aã]o\. Reaplique o Ajuste de Hardware \(ark-hardware-tune\)\.$/, 'netdev_budget_usecs=$1 is below the 2-jiffy floor ($2 us at CONFIG_HZ=$3): network softirq yields too early and hurts throughput. Reapply Hardware Tune (ark-hardware-tune).')
			.replace(/^Todas as IRQs Ethernet \((.+?)\) na mesma CPU \(m[aá]scara (.+?)\) e RPS desligado em todas as filas, com SQM de (.+?) Mbps em (.+?) n[uú]cleos: CAKE e softirq disputam um [uú]nico n[uú]cleo\. Ative o Ajuste de Hardware \(ark-hardware-tune\)\.$/, 'All Ethernet IRQs ($1) pinned to the same CPU (mask $2) and RPS disabled on all queues with $3 Mbps SQM across $4 cores: CAKE and softirq contend on one core. Enable Hardware Tune (ark-hardware-tune).')
			.replace(/^IRQs Ethernet \((.+?)\) e RPS em (.+?) fila\(s\) coerentes com (.+?) n[uú]cleos \(pinagem manual preservada\)\.$/, 'Ethernet IRQs ($1) and RPS on $2 queue(s) aligned with $3 cores (manual pinning preserved).');
		return t !== coreText ? (lead + iconPrefix + t + trail) : s;
	}
	if (dashboardLanguage === 'es') {
		const dict = (typeof ES !== 'undefined' && ES) ? ES : null;
		if (dict) {
			let hit;
			if ((hit = _arkDictLookup(dict, s))) return hit;
			if ((hit = _arkDictLookup(dict, trimmed))) return lead + hit + trail;
			if ((hit = _arkDictLookup(dict, normTrimmed))) return lead + hit + trail;
			if (iconPrefix && (hit = _arkDictLookup(dict, coreText))) return lead + iconPrefix + hit + trail;
			if (iconPrefix && (hit = _arkDictLookup(dict, normCore))) return lead + iconPrefix + hit + trail;
			if (ptCore !== coreText && (hit = _arkDictLookup(dict, ptCore))) return lead + iconPrefix + hit + trail;
		}
		let t = ptCore;
		t = t
			.replace(/^Total recebido: /, 'Total recibido: ')
			.replace(/^Total enviado: /, 'Total enviado: ')
			.replace(/^Pico /, 'Pico ')
			.replace(/ amostras • /, ' muestras • ')
			.replace(/ amostra • /, ' muestra • ')
			.replace(/ até agora$/, ' hasta ahora')
			.replace(/ conectado(s)? no Wi-Fi • /, ' conectado(s) en Wi-Fi • ')
			.replace(/ conectado(s)? no Wi-Fi$/, ' conectado(s) en Wi-Fi')
			.replace(/ conectado(s)?$/, ' conectado(s)')
			.replace(/ no cabo$/, ' por cable')
			.replace(/ neste ponto • /, ' en este nodo • ')
			.replace(/ na rede$/, ' en red')
			.replace(/ no Wi-Fi • /, ' en Wi-Fi • ')
			.replace(/ no Wi-Fi$/, ' en Wi-Fi')
			.replace(/Canal /g, 'Canal ')
			.replace(/, Centro /g, ', Centro ')
			.replace(/ • automático/g, ' • automático')
			.replace(/ • manual/g, ' • manual')
			.replace(/ • ocupação /g, ' • ocupación ')
			.replace(/^Ruído:/, 'Ruido:')
			.replace(/ visitantes$/, ' invitados')
			.replace(/ ATIVAS$/, ' ACTIVAS')
			.replace(/ ATIVA$/, ' ACTIVA')
			.replace(/^Ligado • /, 'Encendido • ')
			.replace(/^Desligado • /, 'Apagado • ')
			.replace(/ canais definidos manualmente/, ' canales seleccionados manualmente')
			.replace(/ o roteador escolhe os canais/, ' el router elige los canales')
			.replace(/^LIGADA$/, 'ACTIVADA')
			.replace(/^DESLIGADA$/, 'DESACTIVADA')
			.replace(/^\s*Recolher\s*[▴▲^]?\s*$/, 'Colapsar ▴')
			.replace(/^\s*Expandir\s*[▾▼v]?\s*$/, 'Expandir ▾')
			.replace(/^PADRÃO$/, 'POR DEFECTO')
			.replace(/^Ativo • /, 'Activo • ')
			.replace(/^Desativado • /, 'Desactivado • ')
			.replace(/^Conectado$/, 'Conectado')
			.replace(/^Ativo \((:\d+)\)$/, 'Activo ($1)')
			.replace(/^(\d+) ativos \((\d+) total\)$/, '$1 activos ($2 total)')
			.replace(/^Cliente VPN \(Conectado\)$/, 'Cliente VPN (Conectado)')
			.replace(/^Túnel Cliente conectado a (.+?)\. O tráfego do roteador está protegido via VPN\.$/, 'Túnel Cliente conectado a $1. El tráfico del enrutador está protegido vía VPN.')
			.replace(/^WAN(\d+) limites$/, 'Límites WAN$1')
			.replace(/^Visitantes com upload limitado/, 'Invitados con subida limitada')
			.replace(/^ATIVO \(LOCAL\)$/, 'ACTIVO (LOCAL)')
			.replace(/^CLIENTE CONECTADO$/, 'CLIENTE CONECTADO')
			.replace(/(\d+)\s+otimização ativa • toque para configurar/g, '$1 optimización activa • toque para configurar')
			.replace(/(\d+)\s+otimizações ativas • toque para configurar/g, '$1 optimizaciones activas • toque para configurar')
			.replace(/Controles de estabilidade e memória para eventos • toque para configurar/g, 'Controles de estabilidad y memoria para eventos • toque para configurar')
			.replace(/(\d+)\s+conexões ativas no NAT • (\d+)% da tabela/g, '$1 conexiones activas en NAT • $2% de la tabla')
			.replace(/Controla a tabela de conexões ativas do firewall e a reciclagem de conexões mortas \(padrão de 1 hora ativo\)\./g, 'Controla la tabla de conexiones activas del cortafuegos y el reciclaje de conexiones muertas (estándar de 1 hora activo).')
			.replace(/Tabela dimensionada para ([\d\.]+) conexões\./g, 'Tabla dimensionada para $1 conexiones.')
			.replace(/Expande a tabela para ([\d\.]+) conexões simultâneas\./g, 'Expande la tabla a $1 conexiones simultáneas.')
			.replace(/• lista aberta/g, '• lista abierta')
			.replace(/• lista recolhida/g, '• lista plegada')
			.replace(/• modo vigília/g, '• modo vigilia')
			.replace(/• modo repouso/g, '• modo reposo')
			.replace(/• modo econômico/g, '• modo económico')
			.replace(/• modo turbo/g, '• modo turbo')
			.replace(/sessão de (\d+) horas • atualização a cada (\d+) segundo(s)?/g, 'sesión de $1 horas • actualización cada $2 segundo$3')
			.replace(/Ligado há /g, 'Encendido hace ')
			.replace(/(\d+)% em uso • (.+)/g, '$1% en uso • $2')
			.replace(/livre ([\d\.]+\s+[KMGTP]?B) \/ total ([\d\.]+\s+[KMGTP]?B)/g, 'libre $1 / total $2')
			.replace(/Flash Interna • livre ([\d\.]+\s+[KMGTP]?B)/g, 'Flash Interna • libre $1')
			.replace(/ • livre ([\d\.]+\s+[KMGTP]?B)/g, ' • libre $1')
			.replace(/^CRÍTICO PARA (.*)$/, 'CRÍTICO PARA $1')
			.replace(/^RECOMENDADO PARA (.*)$/, 'RECOMENDADO PARA $1')
			.replace(/^ROTEADORES <= 16MB(.*)$/, 'ENRUTADORES <= 16MB$1')
			.replace(/Resolução local gerenciada pelo (.+?)\. O modo All-Servers está desativado para impedir que servidores públicos recebam requisições simultâneas e burlem suas listas de filtros\./g, 'Resolución local gestionada por $1. El modo All-Servers está desactivado para evitar que servidores públicos reciban solicitudes simultáneas y evadan sus listas de filtros.')
			.replace(/A distribuição já está ativa na (WAN\d*)\. Desative na \1 primeiro para ativar aqui\./g, 'La distribución ya está activa en $1. Desactívela en $1 primero para activarla aquí.')
			.replace(/^Conectar Cliente: /, 'Conectar Cliente: ')
			.replace(/^Excluir /, 'Eliminar ')
			.replace(/^Alterar senha — /, 'Cambiar contraseña — ')
			.replace(/^Alvo: /, 'Destino: ')
			.replace(/^Tempo estimado: ~(\d+)s • Outras ações bloqueadas até concluir$/, 'Tiempo estimado: ~$1s • Otras acciones bloqueadas hasta concluir')
			.replace(/^Abrindo novo endereço: (.+)$/, 'Abriendo nueva dirección: $1')
			.replace(/^Código de saída (\d+)$/, 'Código de salida $1')
			.replace(/^(\d+) Núcleos$/, '$1 Núcleos')
			.replace(/^(\d+) sensores • estável$/, '$1 sensores • estable')
			.replace(/^Repasse NDP • (.+)$/, 'Reenvío NDP • $1')
			.replace(/^(.+) \(Seletivo\)$/, '$1 (Selectivo)')
			.replace(/^(.+) \(ULA Local\)$/, '$1 (ULA Local)')
			.replace(/^Porta 2\.5 Gbps \(eth0\)/, 'Puerto 2.5 Gbps (eth0)')
			.replace(/^Porta WAN \(em LAN\)$/, 'Puerto WAN (en LAN)')
			.replace(/^Porta WAN Física$/, 'Puerto WAN Físico')
			.replace(/^PORTA WAN \(ETH1\)$/, 'PUERTO WAN (ETH1)')
			.replace(/^PORTA WAN$/, 'PUERTO WAN')
			.replace(/^Porta (\d+)$/, 'Puerto $1')
			.replace(/^1\/4 Criando backup de segurança do sistema\.\.\.$/, '1/4 Creando copia de seguridad del sistema...')
			.replace(/^2\/4 Baixando pacote (.+) do GitHub Releases\.\.\.$/, '2/4 Descargando paquete $1 de GitHub Releases...')
			.replace(/^2\/4 Verificando pacote e preparando instalação\.\.\.$/, '2/4 Verificando paquete y preparando instalación...')
			.replace(/^3\/4 Instalando nova versão (.+)\.\.\.$/, '3/4 Instalando nueva versión $1...')
			.replace(/^3\/4 Instalando pacote com (.+)\.\.\.$/, '3/4 Instalando paquete con $1...')
			.replace(/^4\/4 Limpando caches e recarregando serviços web\.\.\.$/, '4/4 Limpiando cachés y recargando servicios web...')
			.replace(/^Atualização concluída com sucesso! Versão (.+) ativa\.$/, '¡Actualización completada con éxito! Versión $1 activa.')
			.replace(/^Instalação concluída com sucesso! Versão (.+) ativa\.$/, '¡Instalación completada con éxito! Versión $1 activa.')
			.replace(/^Instalando (.+) \((.+)\)\.\.\.$/, 'Instalando $1 ($2)...')
			.replace(/^Incompativel: Speedify requer arquitetura 64-bit \(ARM64\/x86_64\)\. Este hardware possui arquitetura (.+) \(32-bit\)\.$/, 'Incompatible: Speedify requiere arquitectura de 64 bits (ARM64/x86_64). Este hardware tiene arquitectura $1 (32 bits).')
			.replace(/^Espaço insuficiente na Flash: bridger e módulos eBPF exigem ~400 KB livres \(disponível: (\d+) KB\)\.$/, 'Espacio insuficiente en Flash: bridger y los módulos eBPF requieren ~400 KB libres (disponible: $1 KB).')
			.replace(/^Internet Estável • Sem quedas ou oscilações relevantes$/, 'Internet Estable • Sin caídas ni oscilaciones relevantes')
			.replace(/^Queda Física na Porta WAN\/Cabo \(link oscilou ou erro CRC=(\d+)\)$/, 'Caída Física en Puerto WAN/Cable (enlace osciló o error CRC=$1)')
			.replace(/^Operadora derrubou ou renovou sessão WAN\/PPPoE \(IP atual: (.+)\)$/, 'El ISP cortó o renovó la sesión WAN/PPPoE (IP actual: $1)')
			.replace(/^Queda Local \/ ONT \/ Modem \((.+) e internet externa indisponíveis juntos\)$/, 'Caída Local / ONT / Módem ($1 e internet externa no disponibles juntos)')
			.replace(/^Queda ou Perda na Operadora \(ISP\) — múltiplos alvos externos falharam juntos$/, 'Caída o Pérdida en el Operador (ISP) — múltiples destinos externos fallaron juntos')
			.replace(/^Gargalo ou Bloqueio UDP\/CGNAT \(ICMP passou, mas UDP sofreu perda\)$/, 'Cuello de Botella o Bloqueo UDP/CGNAT (ICMP pasó, pero UDP sufrió pérdida)')
			.replace(/^Oscilação por Saturação Local de Banda \(RX (.+) \/ TX (.+) Mbps\)$/, 'Oscilación por Saturación Local de Banda (RX $1 / TX $2 Mbps)')
			.replace(/^Desvio de Rota na Operadora detectado \(alteração de saltos TTL durante oscilação\)$/, 'Desvío de Ruta en el Operador detectado (cambio de saltos TTL durante oscilación)')
			.replace(/^Sua Internet está OK • Perda isolada apenas no servidor \((.+)\)$/, 'Tu Internet está OK • Pérdida aislada solo en el servidor ($1)')
			.replace(/^Oscilação ou perda parcial detectada \(latência elevada\)$/, 'Oscilación o pérdida parcial detectada (latencia elevada)')
			.replace(/^Oscilação ou perda parcial detectada \((.+)\)$/, 'Oscilación o pérdida parcial detectada ($1)')
			.replace(/^RAM \+ Flash Compactada \(7 dias\)$/, 'RAM + Flash Comprimida (7 días)')
			.replace(/^RAM \+ USB Externo \(30 dias\)$/, 'RAM + USB Externo (30 días)')
			.replace(/^RAM \+ Snapshot Seguro \(48h\)$/, 'RAM + Snapshot Seguro (48h)')
			.replace(/^RAM \+ Snapshot Seguro \(24h\)$/, 'RAM + Snapshot Seguro (24h)')
			.replace(/^RAM Circular \(Compacto\)$/, 'RAM Circular (Compacto)')
			.replace(/^RAM Circular$/, 'RAM Circular')
			.replace(/^Último salto responsivo até (.+): salto (\d+) \((.+)\)$/, 'Último salto responsivo hasta $1: salto $2 ($3)')
			.replace(/^Arquitetura Universal Multicore \((.+)\)$/, 'Arquitectura Universal Multicore ($1)')
			.replace(/^Arquitetura Universal Embarcada \((.+)\)$/, 'Arquitectura Universal Embebida ($1)')
			.replace(/^Ultra-Leve \(< 128 MB\)$/, 'Ultraligera (< 128 MB)')
			.replace(/^Econômica \(128 MB - 256 MB\)$/, 'Económica (128 MB - 256 MB)')
			.replace(/^Padrão \(256 MB - 512 MB\)$/, 'Estándar (256 MB - 512 MB)')
			.replace(/^Alto Desempenho \(512 MB - 1 GB\)$/, 'Alto Rendimiento (512 MB - 1 GB)')
			.replace(/^Extrema \(1 GB\+\)$/, 'Extrema (1 GB+)')
			.replace(/^x86_64 \/ PC \/ Servidor \/ Máquina Virtual$/, 'x86_64 / PC / Servidor / Máquina Virtual')
			.replace(/^x86_64 \(Multiqueue NICs \+ BBR \+ Buffer Extremo\)$/, 'x86_64 (NICs Multiqueue + BBR + Buffer Extremo)')
			.replace(/^MIPS Legado \/ Recursos Compactos$/, 'MIPS Legado / Recursos Compactos')
			.replace(/^MIPS Legado \(Memória Enxuta \+ Fastpath Software\)$/, 'MIPS Legado (Memoria Compacta + Fastpath por Software)')
			.replace(/^Modo HUB • Switch Gigabit L2 Puro$/, 'Modo HUB • Switch Gigabit L2 Puro')
			.replace(/^Ponto de Acesso \/ Ponte L2 Otimizada$/, 'Punto de Acceso / Puente L2 Optimizado')
			.replace(/^Rockchip ARM \(NanoPi \/ SBC Alta Performance\)$/, 'Rockchip ARM (NanoPi / SBC Alto Rendimiento)')
			.replace(/^Universal Embarcado \(Flowtable Software\)$/, 'Universal Embebido (Flowtable por Software)')
			.replace(/^Comutação L2 Pura \(Modo HUB • Switch Gigabit dispensa Flowtable L3\)$/, 'Conmutación L2 Pura (Modo HUB • Switch Gigabit prescinde de Flowtable L3)')
			.replace(/^Comutação L2 Pura \(Modo Ponte \/ AP dispensa Flowtable L3\)$/, 'Conmutación L2 Pura (Modo Puente / AP prescinde de Flowtable L3)')
			.replace(/^Fastpath desativado \(SQM\/CAKE ativo prioriza combate a Bufferbloat\)$/, 'Fastpath desactivado (SQM/CAKE activo prioriza combate al Bufferbloat)')
			.replace(/^Fastpath desativado \(Dual-WAN mwan3 exige marcação de rotas fwmark\)$/, 'Fastpath desactivado (Dual-WAN mwan3 requiere marcado de rutas fwmark)')
			.replace(/^Fastpath desativado \(Limites de banda por dispositivo ativos\)$/, 'Fastpath desactivado (Límites de banda por dispositivo activos)')
			.replace(/^Caches reciclados\. Memoria livre recuperada para (\d+)MB\.(.*)$/, 'Cachés recicladas. Memoria libre recuperada a $1 MB.$2')
			.replace(/^RAM critica: apenas (\d+)MB livres de (\d+)MB\.(.*)$/, 'RAM crítica: solo $1 MB libres de $2 MB.$3')
			.replace(/^(\d+)MB livres de (\d+)MB disponiveis\.$/, '$1 MB libres de $2 MB disponibles.')
			.replace(/^ZRAM ativo em hardware de alta capacidade \((\d+)MB RAM\)\. Desnecessario; desative para poupar CPU\.$/, 'ZRAM activo en hardware de alta capacidad ($1 MB RAM). Innecesario; desactívelo para ahorrar CPU.')
			.replace(/^ZRAM ativo com swappiness alta \((\d+)\) em processador mono-core\. Risco de 100% CPU\.$/, 'ZRAM activo con swappiness alta ($1) en procesador mono-core. Riesgo de 100% CPU.')
			.replace(/^ZRAM ativo \((\d+)MB alocados, (\d+)MB em uso\) blindando o sistema contra OOM\.$/, 'ZRAM activo ($1 MB asignados, $2 MB en uso) protegiendo el sistema contra OOM.')
			.replace(/^Hardware potente \((\d+)MB RAM\)\. ZRAM desligado preservando 100% da CPU\.$/, 'Hardware potente ($1 MB RAM). ZRAM desactivado preservando el 100% de la CPU.')
			.replace(/^ZRAM inativo em hardware modesto \((\d+)MB livres\)\. Ative na Central se sofrer picos de RAM\.$/, 'ZRAM inactivo en hardware modesto ($1 MB libres). Actívelo en el Centro de Funciones si sufre picos de RAM.')
			.replace(/^Espaco livre baixo: (\d+)KB\. Libere espaco pelo gerenciador de pacotes; locks e temporarios de terceiros foram preservados\.$/, 'Poco espacio libre: $1 KB. Libere espacio en el gestor de paquetes; los bloqueos y temporales de terceros se preservaron.')
			.replace(/^(\d+)MB livres no armazenamento gravavel\.$/, '$1 MB libres en almacenamiento grabable.')
			.replace(/^Corrigido dispositivo de '(.+)' para '(.+)'\.$/, "Dispositivo corregido de '$1' a '$2'.")
			.replace(/^Desalinhado: configurado '(.+)', esperado '(.+)'\.$/, "Desalineado: configurado '$1', esperado '$2'.")
			.replace(/^Fila vinculada corretamente a (.+)\.$/, 'Cola vinculada correctamente a $1.')
			.replace(/^Enquadramento ADSL\/ATM preservado \((.+), linklayer=atm, mpu=(.+)\)\.$/, 'Encuadre ADSL/ATM preservado ($1, linklayer=atm, mpu=$2).')
			.replace(/^Overhead corrigido de '(.+)' para (.+) \((.+), mpu (.+)\) para (.+)\.$/, "Overhead corregido de '$1' a $2 ($3, mpu $4) para $5.")
			.replace(/^Desalinhado: configurado '(.+)' \((.+), mpu=(.+)\), esperado (.+) \((.+), mpu (.+)\) para (.+)\.$/, "Desalineado: configurado '$1' ($2, mpu=$3), esperado $4 ($5, mpu $6) para $7.")
			.replace(/^Enquadramento calibrado: (.+) \((.+), mpu (.+)\)\.$/, 'Encuadre calibrado: $1 ($2, mpu $3).')
			.replace(/^Opcoes CAKE \(iqdisc_opts\/eqdisc_opts\) recalibradas \((.+)\)\.$/, 'Opciones CAKE (iqdisc_opts/eqdisc_opts) recalibradas ($1).')
			.replace(/^Opcoes CAKE \(iqdisc_opts\/eqdisc_opts\) desalinhadas em (.+) \(esperado: (.+)\)\.$/, 'Opciones CAKE (iqdisc_opts/eqdisc_opts) desalineadas en $1 (esperado: $2).')
			.replace(/^Resíduo Baby Jumbo \(1508\) removido de interface (.+); porta (.+) restaurada para 1500 bytes\.$/, 'Residuo Baby Jumbo (1508) eliminado de interfaz $1; puerto $2 restaurado a 1500 bytes.')
			.replace(/^Interface (.+) opera em modo (.+), mas possui device_mtu=1508 residual de PPPoE\.$/, 'La interfaz $1 opera en modo $2 pero tiene device_mtu=1508 residual de PPPoE.')
			.replace(/^Porta (.+) ajustada para MTU 1508 e duplicatas saneadas\.$/, 'Puerto $1 ajustado a MTU 1508 y duplicados saneados.')
			.replace(/^Porta (.+) e interface (.+) alinhadas em 1508\/(\d+) bytes\.$/, 'Puerto $1 e interfaz $2 alineados en 1508/$3 bytes.')
			.replace(/^(\d+) dispositivo\(s\) com concessao DHCP ativa \(dnsmasq operacional\)\.$/, '$1 dispositivo(s) con concesión DHCP activa (dnsmasq operativo).')
			.replace(/^Interface\(s\) mesh residual \((.+)\) destruida do Kernel e desvinculada da bridge\.$/, 'Interfaz(ces) mesh residual(es) ($1) eliminada(s) del kernel y desvinculada(s) del puente.')
			.replace(/^Interface\(s\) mesh orfa \((.+)\) ativa no Kernel sem declaracao no UCI\.$/, 'Interfaz(ces) mesh huérfana(s) ($1) activa(s) en kernel sin declaración UCI.')
			.replace(/^Indicio de compatibilidade legada \((.+)\)\. Revise o servico e suas regras; arquivos, pacotes e regras foram preservados inclusive em --fix\.$/, 'Indicio de compatibilidad heredada ($1). Revise el servicio y sus reglas; archivos, paquetes y reglas se preservaron incluso con --fix.')
			.replace(/^Interface wan6 ausente em modo (.+)\. Criada e vinculada a @wan com DHCPv6 client ativo \(modo (.+) preservado\)\.$/, 'Interfaz wan6 ausente en modo $1. Creada y vinculada a @wan con cliente DHCPv6 activo (modo $2 preservado).')
			.replace(/^Modo (.+) ativo, mas interface wan6 ausente em \/etc\/config\/network \(sem requisicao DHCPv6 na WAN\)\.$/, 'Modo $1 activo, pero falta la interfaz wan6 en /etc/config/network (sin solicitud DHCPv6 en WAN).')
			.replace(/^Conflito resolvido: MAC duplicado da porta LAN '(.+)' removido e restaurado de fábrica\.$/, "Conflicto resuelto: MAC duplicada del puerto LAN '$1' eliminada y restaurada de fábrica.")
			.replace(/^Conflito crítico: Porta LAN '(.+)' compartilha MAC \((.+)\) com interface WAN\.$/, "Conflicto crítico: Puerto LAN '$1' comparte MAC ($2) con la interfaz WAN.")
			.replace(/^Interface\(s\) 464xlat órfã\(s\) \((.+)\) removida\(s\) para eliminar loop de sondagem DNS ipv4only\.arpa\.$/, 'Interfaz(ces) 464xlat huérfana(s) ($1) eliminada(s) para detener bucle DNS ipv4only.arpa.')
			.replace(/^Interface 464xlat \((.+)\) ativa em conexão IPv4\/Dual-Stack \((.+)\), gerando loop de sondagem DNS ipv4only\.arpa\.$/, 'Interfaz 464xlat ($1) activa en conexión IPv4/Dual-Stack ($2), generando bucle DNS ipv4only.arpa.')
			.replace(/^Anúncios RA\/DHCPv6 reativados na LAN \((.+)\) e filtro AAAA removido\.$/, 'Anuncios RA/DHCPv6 reactivados en LAN ($1) y filtro AAAA eliminado.')
			.replace(/^Modo (.+) ativo com IPv6 na WAN, mas anúncios RA\/DHCPv6 na LAN estão desativados \(blackhole de IPv6\)\.$/, 'Modo $1 activo con IPv6 en WAN, pero anuncios RA/DHCPv6 en LAN están desactivados (blackhole IPv6).')
			.replace(/^Modo (.+) em Relay IPv6 com DNSv6 gerenciado localmente \(ra=relay, dhcpv6=server, sem vazamento fe80::1\)\.$/, 'Modo $1 en Relay IPv6 con DNSv6 gestionado localmente (ra=relay, dhcpv6=server, sin fuga fe80::1).')
			.replace(/^Modo (.+) devidamente alinhado entre WAN e anúncios da LAN \((.+)\)\.$/, 'Modo $1 debidamente alineado entre WAN y anuncios de LAN ($2).')
			.replace(/^Modo (.+) ativo na LAN, mas nenhuma WAN possui IPv6 configurado\.$/, 'Modo $1 activo en LAN, pero ninguna WAN tiene IPv6 configurado.')
			.replace(/^Modo (.+) preservado aguardando conectividade IPv6 na WAN\.$/, 'Modo $1 preservado esperando conectividad IPv6 en WAN.')
			.replace(/^Fallback NAT64 requerido \((.+)\), mas pacotes kmod-jool-netfilter\/jool-tools-netfilter não puderam ser instalados offline\.$/, 'Fallback NAT64 requerido ($1), pero los paquetes kmod-jool-netfilter/jool-tools-netfilter no pudieron instalarse sin conexión.')
			.replace(/^Fallback NAT64\/DNS64 restaurado automaticamente para (.+) \((.+)\)\.$/, 'Fallback NAT64/DNS64 restaurado automáticamente para $1 ($2).')
			.replace(/^Cenário ativo \((.+)\), mas (.+)\.$/, 'Escenario activo ($1), pero $2.')
			.replace(/^Cenário ativo \((.+)\) com inconsistência no NAT64\/DNS64: (.+)\.$/, 'Escenario activo ($1) con inconsistencia en NAT64/DNS64: $2.')
			.replace(/^Fallback NAT64 \(64:ff9b::\/96\) \+ DNS64 operacional para (.+) \(Pilha Dupla intacta\)\.$/, 'Fallback NAT64 (64:ff9b::/96) + DNS64 operativo para $1 (Doble Pila intacta).')
			.replace(/^Configurações órfãs do mwan3 \((.+)\) removidas e saneadas\.$/, 'Configuraciones huérfanas de mwan3 ($1) eliminadas y saneadas.')
			.replace(/^Interfaces\/membros órfãos detectados no mwan3 \((.+)\) sem interface de rede correspondente\.$/, 'Interfaces/miembros huérfanos detectados en mwan3 ($1) sin interfaz de red correspondiente.')
			.replace(/^SSID '(.+)' possui senhas diferentes entre as bandas\. A troca de banda desconecta os clientes\.$/, "SSID '$1' tiene contraseñas diferentes entre bandas. El cambio de banda desconecta clientes.")
			.replace(/^SSID '(.+)' com seguranca divergente \((.+)\)\. Criptografia unificada para '(.+)' \(WPA2\/WPA3\), restaurando o Roaming 802\.11v suave\.$/, "SSID '$1' con seguridad divergente ($2). Cifrado unificado a '$3' (WPA2/WPA3), restaurando el roaming 802.11v fluido.")
			.replace(/^SSID '(.+)' com seguranca divergente \((.+)\)\. Prejudica a transição suave \(802\.11v\/roaming\) entre bandas\.$/, "SSID '$1' con seguridad divergente ($2). Perjudica la transición fluida (802.11v/roaming) entre bandas.")
			.replace(/^Conflito FT-SAE corrigido \((.+) interface\(s\)\)\. 802\.11r removido em rede WPA3 \(roaming preservado via 802\.11k\/v e usteer\)\.$/, 'Conflicto FT-SAE corregido ($1 interfaz(ces)). 802.11r eliminado en red WPA3 (roaming preservado vía 802.11k/v y usteer).')
			.replace(/^802\.11r \(FT-SAE\) ativo em rede WPA3 \((.+) interface\(s\)\)\. Causa rejeição de autenticação em clientes Wi-Fi 6\/6E\/7\.$/, '802.11r (FT-SAE) activo en red WPA3 ($1 interfaz(ces)). Causa rechazo de autenticación en clientes Wi-Fi 6/6E/7.')
			.replace(/^Rede Wi-Fi unificada \((.+)\) com Band Steering \(usteer\) inativo\. Aparelhos tendem a ficar presos no 2\.4GHz mais lento\.$/, 'Red Wi-Fi unificada ($1) con Band Steering (usteer) inactivo. Los dispositivos tienden a quedarse en 2.4 GHz.')
			.replace(/^Rede Wi-Fi unificada \((.+)\) sem módulo de Band Steering \(usteer\)\. Hardware suporta instalação \(~73 KB com > 1\.2MB livres em \/overlay\)\.$/, 'Red Wi-Fi unificada ($1) sin módulo Band Steering (usteer). El hardware admite instalación (~73 KB con >1.2 MB libres en /overlay).')
			.replace(/^Estabilidade Wi-Fi Mobile & IoT$/, 'Estabilidad Wi-Fi Móvil e IoT')
			.replace(/^Configuração vulnerável a quedas no Galaxy S24 e IoT em repouso:(.+)\.$/, 'Configuración vulnerable a desconexiones en Galaxy S24 e IoT en reposo:$1.')
			.replace(/ • Rotação periódica de chave GTK ativa \((\d+) interface\(s\)\)/g, ' • Rotación periódica de clave GTK activa ($1 interfaz(ces))')
			.replace(/ • Proteção disassoc_low_ack ausente \((\d+) interface\(s\)\)/g, ' • Protección disassoc_low_ack ausente ($1 interfaz(ces))')
			.replace(/ • Sondagem hostapd desligada causando expulsão prematura \((\d+) interface\(s\)\)/g, ' • Sondeo hostapd desactivado causando expulsión prematura ($1 interfaz(ces))')
			.replace(/ • Inatividade Multi-AP fora do alvo 60s\/120s \((\d+) interface\(s\)\)/g, ' • Inactividad Multi-AP fuera del objetivo 60s/120s ($1 interfaz(ces))')
			.replace(/ • Tolerância de inatividade abaixo de 300s \((\d+) interface\(s\)\)/g, ' • Tolerancia de inactividad inferior a 300s ($1 interfaz(ces))')
			.replace(/ • Otimização Multicast-to-Unicast descalibrada \((\d+) interface\(s\)\)/g, ' • Optimización Multicast-to-Unicast descalibrada ($1 interfaz(ces))')
			.replace(/ • Sincronismo DTIM descalibrado em 2\.4G \((\d+) interface\(s\)\)/g, ' • Sincronismo DTIM descalibrado en 2.4G ($1 interfaz(ces))')
			.replace(/ • Taxas legadas 802\.11b ativas \((\d+) rádio\(s\) 2\.4G\)/g, ' • Tasas heredadas 802.11b activas ($1 radio(s) 2.4G)')
			.replace(/ • TWT Required ativo \((\d+) rádio\(s\)\)/g, ' • TWT Required activo ($1 radio(s))')
			.replace(/^Imune a quedas em repouso \((.+), sono blindado 24h, skip_inactivity_poll=0, disassoc_low_ack=0, multicast_to_unicast calibrado, dtim_period=1 em 2\.4G, legacy_rates=0 e he_twt_required=0 seguro\)\.$/, 'Inmune a desconexiones en reposo ($1, reposo blindado 24h, skip_inactivity_poll=0, disassoc_low_ack=0, multicast_to_unicast calibrado, dtim_period=1 en 2.4G, legacy_rates=0 y he_twt_required=0 seguro).')
			.replace(/^Parâmetros blindados: (.+) \(fim das quedas cíclicas\), sono blindado por hardware \(skip_inactivity_poll=0, max_inactivity=(.+)\), disassoc_low_ack=0, multicast_to_unicast calibrado \(0 em 2\.4G \/ 1 em 5G\), dtim_period=1 em 2\.4G, legacy_rates=0 e he_twt_required=0 seguro\.$/, 'Parámetros blindados: $1 (fin de caídas cíclicas), reposo blindado por hardware (skip_inactivity_poll=0, max_inactivity=$2), disassoc_low_ack=0, multicast_to_unicast calibrado (0 en 2.4G / 1 en 5G), dtim_period=1 en 2.4G, legacy_rates=0 y he_twt_required=0 seguro.')
			.replace(/\(0 em IoT 2\.4G isolado\)/g, '(0 en IoT 2.4G aislado)')
			.replace(/\(IoT 2\.4G isolado\)/g, '(IoT 2.4G aislado)')
			.replace(/\(rotação GTK desligada\/24h\)/g, '(rotación GTK desactivada/24h)')
			.replace(/\(rotação GTK desligada\)/g, '(rotación GTK desactivada)')
			.replace(/^Purga de nó\(s\) zumbi\(s\) concluída \((\d+) nó\(s\):(.*)\)\. Ar 2\.4 GHz liberado para câmeras e dispositivos ativos\.$/, 'Purga de nodo(s) zombi completada ($1 nodo(s):$2). Aire 2.4 GHz liberado para cámaras y dispositivos activos.')
			.replace(/^Nó\(s\) zumbi\(s\) IoT detectado\(s\) em 2\.4 GHz \((\d+) nó\(s\):(.*)\) inativo\(s\) há >10 min acumulando falhas contínuas de transmissão\.$/, 'Nodo(s) zombi IoT detectado(s) en 2.4 GHz ($1 nodo(s):$2) inactivo(s) >10 min acumulando fallos continuos de transmisión.')
			.replace(/^Relogio desatualizado \((.+)\)\. Isso pode invalidar certificados TLS e o LuCI\.$/, 'Reloj desactualizado ($1). Esto puede invalidar certificados TLS y LuCI.')
			.replace(/^Relogio sincronizado \((.+)\)(.*)\. Certificados TLS validos\.$/, 'Reloj sincronizado ($1)$2. Certificados TLS válidos.')
			.replace(/^Saturacao alta: (\d+)\/(\d+) conexoes ativas \((\d+)% do limite\)\.$/, 'Saturación alta: $1/$2 conexiones activas ($3% del límite).')
			.replace(/^(\d+) conexoes ativas de (\d+) max \((\d+)% de ocupacao\)\.$/, '$1 conexiones activas de $2 máx ($3% de ocupación).')
			.replace(/^IRQ Balance desativado\. Processador possui anéis de DMA nativos por hardware \((.+)\), eliminando jitter\.$/, 'IRQ Balance desactivado. El procesador posee anillos DMA nativos por hardware ($1), eliminando jitter.')
			.replace(/^IRQ Balance ativo em SoC com anéis de hardware \((.+)\)\. Causa perda de afinidade e jitter desnecessário\.$/, 'IRQ Balance activo en SoC con anillos de hardware ($1). Causa pérdida de afinidad y jitter innecesario.')
			.replace(/^IRQ Balance ativo em hardware compatível \((\d+) núcleos\)\.$/, 'IRQ Balance activo en hardware compatible ($1 núcleos).')
			.replace(/^Processamento multicore nativo por hardware \((.+)\)\. Zero processos extras rodando\.$/, 'Procesamiento multicore nativo por hardware ($1). Cero procesos adicionales.')
			.replace(/^Distribuição de interrupções alinhada com a CPU \((\d+) núcleos\)\.$/, 'Distribución de interrupciones alineada con la CPU ($1 núcleos).')
			.replace(/^Serviços exclusivos de Gateway \((.+)\) desativados no Ponto de Acesso\.$/, 'Servicios exclusivos de Gateway ($1) desactivados en el Punto de Acceso.')
			.replace(/^Serviços exclusivos de Gateway \((.+)\) ativos em Modo Ponto de Acesso\.$/, 'Servicios exclusivos de Gateway ($1) activos en Modo Punto de Acceso.')
			.replace(/^STUN Anycast ativo \((.+)\) garantindo mapeamento de portas em CGNAT e IP publico\.$/, 'STUN Anycast activo ($1) garantizando mapeo de puertos en CGNAT e IP pública.')
			.replace(/^WAN sob CGNAT \((.+) em 100\.64\.0\.0\/10\): operadora impede NAT Aberto \/ Full Cone de entrada; solicite IPv4 publico ou priorize IPv6\.$/, 'WAN bajo CGNAT ($1 en 100.64.0.0/10): el operador impide NAT Abierto / Full Cone entrante; solicite IPv4 pública o priorice IPv6.')
			.replace(/^Double NAT detectado \(WAN privada (.+)\): coloque a ONT\/modem em modo Bridge ou configure DMZ na ONT\.$/, 'Double NAT detectado (WAN privada $1): ponga la ONT/módem en modo Puente o configure DMZ en la ONT.')
			.replace(/^Full Cone ativo \((.+)\) com Flow Offloading habilitado: fast-path pode contornar o mapeamento fullcone\.$/, 'Full Cone activo ($1) con Flow Offloading habilitado: fast-path puede omitir el mapeo fullcone.')
			.replace(/^WARN: Flow Offloading bloqueado enquanto (.+?) est[aá] ativo$/, 'WARN: Flow Offloading bloqueado mientras $1 está activo')
			.replace(/^Full Cone NAT1 ativo via einat-ebpf \((.+)\) coexistindo com SFO pos-IFB e SQM\/CAKE\.$/, 'Full Cone NAT1 activo vía einat-ebpf ($1) coexistiendo con SFO post-IFB y SQM/CAKE.')
			.replace(/^Full Cone NAT \(einat-ebpf\) bloqueado em Double NAT \(WAN privada (.+?)\): exporia a LAN a hosts da rede upstream\. Coloque a ONT\/modem em modo Bridge ou defina ARK_EINAT_ALLOW_DOUBLE_NAT=1\.$/, 'Full Cone NAT (einat-ebpf) bloqueado en Double NAT (WAN privada $1): expondría la LAN a equipos de la red upstream. Ponga la ONT/módem en modo Puente o defina ARK_EINAT_ALLOW_DOUBLE_NAT=1.')
			.replace(/^einat-ebpf bloqueado: menos de 1024 portas UDP livres apos reservar DNAT\/UPnP\/WireGuard\.$/, 'einat-ebpf bloqueado: menos de 1024 puertos UDP libres tras reservar DNAT/UPnP/WireGuard.')
			.replace(/^einat-ebpf bloqueado: menos de 1024 portas TCP livres apos reservar DNAT\/UPnP\.$/, 'einat-ebpf bloqueado: menos de 1024 puertos TCP libres tras reservar DNAT/UPnP.')
			.replace(/^Kernel ARK sem suporte BTF \(\/sys\/kernel\/btf\/vmlinux\): Full Cone eBPF indispon[ií]vel neste build \(comum em roteadores 16 MB\); mantendo Cone EIM \+ UPnP\/DMZ\.$/, 'Kernel ARK sin soporte BTF (/sys/kernel/btf/vmlinux): Full Cone eBPF no disponible en esta compilación (habitual en routers de 16 MB); se mantiene Cone EIM + UPnP/DMZ.')
			.replace(/^ARK_KERNEL_NO_BTF$/, 'Kernel ARK sin soporte BTF (/sys/kernel/btf/vmlinux): Full Cone eBPF no disponible en esta compilación (habitual en routers de 16 MB); se mantiene Cone EIM + UPnP/DMZ.')
			.replace(/^Full Cone NAT1 ativo no kernel via (.+)\.$/, 'Full Cone NAT1 activo en kernel vía $1.')
			.replace(/^NAT Aberto ativo via (.+)\.$/, 'NAT Abierto activo vía $1.')
			.replace(/^Divergência pós-upgrade detectada \((.+)\)\. Execute com --fix ou reinicie o roteador para auto-reparo\.$/, 'Divergencia post-actualización detectada ($1). Ejecute con --fix o reinicie el router para autorreparar.')
			.replace(/^Cache duplicado do dnsmasq \(cachesize=(\d+)\) zerado para liberar prefetch otimista do AdGuard Home\.$/, 'Caché duplicada de dnsmasq (cachesize=$1) puesta a cero para liberar prefetch optimista de AdGuard Home.')
			.replace(/^dnsmasq esta com cachesize=(\d+) na frente do AdGuard Home \(reduz eficacia do cache otimista\)\.$/, 'dnsmasq tiene cachesize=$1 delante de AdGuard Home (reduce la eficacia de la caché optimista).')
			.replace(/^DHCP Option 6 corrigido para priorizar o roteador \((.+)\) em 1o lugar \(evitando bypass do cache RAM e DNS Turbo\)\.$/, 'DHCP Option 6 corregida para priorizar el router ($1) primero (evitando bypass de caché RAM y DNS Turbo).')
			.replace(/^DHCP Option 6 \(6,(.+)\) envia DNS externo antes ou fora do roteador \((.+)\), pulando o cache RAM e All-Servers\.$/, 'DHCP Option 6 (6,$1) anuncia DNS externo antes o fuera del router ($2), omitiendo caché RAM y All-Servers.')
			.replace(/^DHCP Option 6 prioriza o roteador \((.+)\) em 1o lugar na LAN\.$/, 'DHCP Option 6 prioriza el router ($1) en primer lugar en LAN.')
			.replace(/^dhcp\.lan\.dns alinhado para anunciar o ULA do roteador \((.+)\) em 1o lugar na LAN\.$/, 'dhcp.lan.dns alineado para anunciar la ULA del router ($1) primero en LAN.')
			.replace(/^dhcp\.lan\.dns \((.+)\) anuncia DNS IPv6 externo antes do roteador \((.+)\), pulando cache RAM, All-Servers e regras locais\.$/, 'dhcp.lan.dns ($1) anuncia DNS IPv6 externo antes del router ($2), omitiendo caché RAM, All-Servers y reglas locales.')
			.replace(/^RDNSS\/DHCPv6 prioriza o roteador \((.+)\) em 1o lugar na LAN\.$/, 'RDNSS/DHCPv6 prioriza el router ($1) en primer lugar en LAN.')
			.replace(/^Lista DNS reduzida de (\d+) servidores para 2 provedores distintos \((.+)\), eliminando rajadas duplicadas\.$/, 'Lista DNS reducida de $1 servidores a 2 proveedores distintos ($2), eliminando ráfagas duplicadas.')
			.replace(/^All-Servers ativo com (\d+) servidores \(ou provedor duplicado\): gera rajadas redundantes por consulta\. Recomendado 2 provedores distintos\.$/, 'All-Servers activo con $1 servidores (o proveedor duplicado): genera ráfagas redundantes por consulta. Se recomiendan 2 proveedores distintos.')
			.replace(/^All-Servers otimizado com (\d+) provedor\(es\) distinto\(s\) sem rajada duplicada\.$/, 'All-Servers optimizado con $1 proveedor(es) distinto(s) sin ráfagas duplicadas.')
			.replace(/^Transporte TCP otimizado \(Algoritmo: (.+), Low-Bufferbloat: (.+) B, TFO: (.+)\)\.$/, 'Transporte TCP optimizado (Algoritmo: $1, Low-Bufferbloat: $2 B, TFO: $3).')
			.replace(/^Transporte TCP padrao do sistema operacional \(Algoritmo: (.+)\)\.$/, 'Transporte TCP estándar del sistema operativo (Algoritmo: $1).')
			.replace(/^Certificados CA do sistema ausentes \(instale ca-bundle para verificar HTTPS com segurança\)\.(.*)$/, 'Faltan certificados CA del sistema (instale ca-bundle para verificar HTTPS de forma segura).$1')
			.replace(/^Relógio do roteador dessincronizado \(sincronize o NTP para validar o certificado TLS\)\.(.*)$/, 'Reloj del router desincronizado (sincronice NTP para validar el certificado TLS).$1')
			.replace(/^Pacote ou release não encontrado no GitHub \(HTTP 404\)\.(.*)$/, 'Paquete o versión no encontrada en GitHub (HTTP 404).$1')
			.replace(/^Limite de requisições da API do GitHub atingido \(HTTP 403\)\. Tente novamente em alguns minutos ou use instalação manual\.(.*)$/, 'Límite de solicitudes de la API de GitHub alcanzado (HTTP 403). Intente de nuevo en unos minutos o use la instalación manual.$1')
			.replace(/^Falha no uclient-fetch com resposta HTTPS do GitHub; tente novamente ou use instalação manual\.(.*)$/, 'Error de uclient-fetch con la respuesta HTTPS de GitHub; reintente o use instalación manual.$1')
			.replace(/^Backup: (.+)$/, 'Respaldo: $1')
			.replace(/^Downloading from GitHub Release v(.+)\.\.\.$/, 'Descargando desde GitHub Release v$1...')
			.replace(/^Downloading primary URL: (.+)$/, 'Descargando URL principal: $1')
			.replace(/^Fallback downloading from releases\/latest\.\.\.$/, 'Descargando respaldo desde releases/latest...')
			.replace(/^Downloading (.+) via GitHub Release Asset API\.\.\.$/, 'Descargando $1 mediante API de Release Assets de GitHub...')
			.replace(/^Installed version after update: (.+)$/, 'Versión instalada tras actualizar: $1')
			.replace(/^Vers[aã]o instalada: (.+)$/, 'Versión instalada: $1')
			.replace(/^Arquivo: (.+)$/, 'Archivo: $1')
			.replace(/^Erro fatal: N[aã]o foi poss[ií]vel baixar o arquivo (.+) com verifica[cç][aã]o TLS v[aá]lida\.$/, 'Error fatal: No se pudo descargar el archivo $1 con verificación TLS válida.')
			.replace(/^Erro de seguran[cç]a TLS: apenas URLs https:\/\/ s[aã]o permitidas\.$/, 'Error de seguridad TLS: solo se permiten URLs https://.')
			.replace(/^Erro de seguran[cç]a TLS: URL inv[aá]lida\.$/, 'Error de seguridad TLS: URL no válida.')
			.replace(/^Erro de seguran[cç]a TLS: cabe[cç]alho HTTP inv[aá]lido\.$/, 'Error de seguridad TLS: encabezado HTTP no válido.')
			.replace(/^Erro de seguran[cç]a TLS: certificado CA ausente ou rel[oó]gio dessincronizado(.*)$/, 'Error de seguridad TLS: falta certificado CA o reloj desincronizado$1')
			.replace(/^uclient-fetch legado sem suporte a --header; instale curl ou wget-ssl\.$/, 'uclient-fetch heredado sin soporte para --header; instale curl o wget-ssl.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: vers[aã]o alvo indefinida ou sha256sum ausente para validar (.+)\.$/, 'BLOQUEO DE SEGURIDAD: versión objetivo indefinida o falta sha256sum para validar $1.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: falha ao baixar (.+) com TLS v[aá]lido\.$/, 'BLOQUEO DE SEGURIDAD: error al descargar $1 con TLS válido.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: asset (.+) ausente em (.+)\.$/, 'BLOQUEO DE SEGURIDAD: recurso $1 ausente en $2.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: SHA-256 divergente para (.+) \(esperado=(.+) obtido=(.+)\)\.$/, 'BLOQUEO DE SEGURIDAD: SHA-256 no coincide para $1 (esperado=$2 obtenido=$3).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: downgrade blocked \(installed=(.+) downloaded=(.+)\)\.$/, 'BLOQUEO DE SEGURIDAD: downgrade bloqueado (instalado=$1 descargado=$2).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: missing resolved release tag or sha256sum for (.+) \(used_latest_fallback=(.+)\)\.$/, 'BLOQUEO DE SEGURIDAD: falta etiqueta resuelta o sha256sum para $1 (used_latest_fallback=$2).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: failed to download (.+) with strict TLS\.$/, 'BLOQUEO DE SEGURIDAD: error al descargar $1 con TLS estricto.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: asset (.+) missing in (.+)\.$/, 'BLOQUEO DE SEGURIDAD: recurso $1 ausente en $2.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: SHA-256 mismatch for (.+) \(expected=(.+) got=(.+)\)\.$/, 'BLOQUEO DE SEGURIDAD: SHA-256 no coincide para $1 (esperado=$2 obtenido=$3).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: pacote contem entrada insegura(.*)$/, 'BLOQUEO DE SEGURIDAD: el paquete contiene una entrada insegura$1')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: symlink detectado no payload extraido\.$/, 'BLOQUEO DE SEGURIDAD: enlace simbólico detectado en el paquete extraído.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: downgrade bloqueado \(instalada=(.+) baixada=(.+)\)\.$/, 'BLOQUEO DE SEGURIDAD: downgrade bloqueado (instalado=$1 descargado=$2).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: tag do release ou sha256sum ausente para (.+) \(used_latest_fallback=(.+)\)\.$/, 'BLOQUEO DE SEGURIDAD: falta etiqueta resuelta o sha256sum para $1 (used_latest_fallback=$2).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: falha ao baixar (.+) com TLS estrito\.$/, 'BLOQUEO DE SEGURIDAD: error al descargar $1 con TLS estricto.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: asset (.+) ausente em (.+)\.$/, 'BLOQUEO DE SEGURIDAD: recurso $1 ausente en $2.')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: SHA-256 divergente para (.+) \(esperado=(.+) obtido=(.+)\)\.$/, 'BLOQUEO DE SEGURIDAD: SHA-256 no coincide para $1 (esperado=$2 obtenido=$3).')
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: Dispositivo '(.+?)' rejeitado \(apenas particoes USB removiveis externas sao permitidas; flash interna MTD\/UBI\/eMMC\/NVMe\/Rootfs protegida\)\.$/, "BLOQUEO DE SEGURIDAD: Dispositivo '$1' rechazado (solo se permiten particiones USB extraíbles externas; flash interna MTD/UBI/eMMC/NVMe/Rootfs protegida).")
			.replace(/^BLOQUEIO DE SEGURAN[CÇ]A: (.+)$/, 'BLOQUEO DE SEGURIDAD: $1')
			.replace(/^SHA-256 verificado com sucesso: (.+)$/, 'SHA-256 verificado correctamente: $1')
			.replace(/^Atualiza[cç][aã]o baixada, mas a vers[aã]o instalada continua antiga \((.+) < (.+)\)\.$/, 'Actualización descargada, pero la versión instalada sigue siendo anterior ($1 < $2).')
			.replace(/^Isso normalmente indica asset de release antigo\/incompleto ou pacote rejeitado pelo gerenciador\.$/, 'Esto suele indicar un archivo de release antiguo/incompleto o un paquete rechazado por el gestor.')
			.replace(/^Gerenciador de pacotes indispon[ií]vel para remocao$/, 'Gestor de paquetes no disponible para eliminación')
			.replace(/^Gerenciador de pacotes indispon[ií]vel(.*)$/, 'Gestor de paquetes no disponible$1')
			.replace(/^Tipo de pacote indispon[ií]vel$/, 'Tipo de paquete no disponible')
			.replace(/^N[aã]o foi poss[ií]vel consultar o GitHub Releases$/, 'No se pudo consultar GitHub Releases')
			.replace(/^Nenhuma atualiza[cç][aã]o mais nova dispon[ií]vel$/, 'No hay ninguna actualización más nueva disponible')
			.replace(/^Arquivo de atualiza[cç][aã]o indispon[ií]vel$/, 'Archivo de actualización no disponible')
			.replace(/^Iniciando processo de atualiza[cç][aã]o\.\.\.$/, 'Iniciando proceso de actualización...')
			.replace(/^Falha na atualiza[cç][aã]o\.$/, 'Error en la actualización.')
			.replace(/^Iniciando instala[cç][aã]o manual offline\.\.\.$/, 'Iniciando instalación manual sin conexión...')
			.replace(/^Falha na instala[cç][aã]o manual do pacote\.$/, 'Error en la instalación manual del paquete.')
			.replace(/^Atualizando [ií]ndice de pacotes\.\.\.$/, 'Actualizando índice de paquetes...')
			.replace(/^Todos os recursos leves j[aá] estavam instalados\.$/, 'Todas las funciones ligeras ya estaban instaladas.')
			.replace(/^Todos os recursos foram instalados com sucesso!$/, '¡Todas las funciones se instalaron correctamente!')
			.replace(/^Ocorreu uma falha durante a instala[cç][aã]o\. Verifique o log\.$/, 'Ocurrió un error durante la instalación. Revise el registro.')
			.replace(/^Nenhum m[oó]dulo pendente para instalar\.$/, 'No hay módulos pendientes por instalar.')
			.replace(/^M[oó]dulos do Ark - Setup instalados com sucesso!$/, '¡Módulos de Ark Setup instalados correctamente!')
			.replace(/^Ocorreu uma falha ao instalar m[oó]dulos\. Verifique o log\.$/, 'Ocurrió un error al instalar los módulos. Revise el registro.')
			.replace(/^Espa[cç]o insuficiente na Flash \(\/overlay\): apenas (\d+) KB livres\. O ponto de corte m[ií]nimo [eé] de (\d+) KB para garantir a integridade do sistema\.$/, 'Espacio insuficiente en Flash (/overlay): solo $1 KB libres. El umbral mínimo es de $2 KB para garantizar la integridad del sistema.')
			.replace(/^Espa[cç]o insuficiente na Flash: ZeroTier exige ~8 MB livres \(dispon[ií]vel: (\d+) MB\)\. Recomendado utilizar WireGuard nativo do kernel\.$/, 'Espacio insuficiente en Flash: ZeroTier requiere ~8 MB libres (disponible: $1 MB). Se recomienda usar WireGuard nativo del kernel.')
			.replace(/^Espa[cç]o insuficiente na Flash para pacotes VPN \(dispon[ií]vel: (\d+) MB\)\.$/, 'Espacio insuficiente en Flash para paquetes VPN (disponible: $1 MB).')
			.replace(/^Exclusivo para roteadores de alto desempenho \(requer no m[ií]nimo (\d+) MB de RAM total; atual: (\d+) MB\)\.$/, 'Exclusivo para routers de alto rendimiento (requiere al menos $1 MB de RAM total; actual: $2 MB).')
			.replace(/^Espa[cç]o insuficiente na Flash para utilit[aá]rio de terminal \(requer ~1\.5 MB livres; dispon[ií]vel: (\d+) MB\)\.$/, 'Espacio insuficiente en Flash para la utilidad de terminal (requiere ~1.5 MB libres; disponible: $1 MB).')
			.replace(/^Espa[cç]o insuficiente na Flash para o servidor SMB e drivers de sistema de arquivos USB \(requer ~1\.2 MB livres; dispon[ií]vel: (\d+) MB\)\.$/, 'Espacio insuficiente en Flash para el servidor SMB y controladores USB (requiere ~1.2 MB libres; disponible: $1 MB).')
			.replace(/^Espa[cç]o insuficiente na Flash: bridger e m[oó]dulos eBPF exigem ~400 KB livres \(dispon[ií]vel: (\d+) KB\)\.$/, 'Espacio insuficiente en Flash: bridger y módulos eBPF requieren ~400 KB libres (disponible: $1 KB).')
			.replace(/^Espa[cç]o insuficiente na Flash para instalar https-dns-proxy \(dispon[ií]vel: (\d+) KB, m[ií]nimo: (\d+) KB\)\.$/, 'Espacio insuficiente en Flash para instalar https-dns-proxy (disponible: $1 KB, mínimo: $2 KB).')
			.replace(/^Espa[cç]o insuficiente na Flash para ksmbd \(dispon[ií]vel: (\d+) KB, m[ií]nimo: (\d+) KB\)$/, 'Espacio insuficiente en Flash para ksmbd (disponible: $1 KB, mínimo: $2 KB)')
			.replace(/^Espa[cç]o insuficiente na Flash para Wake-on-LAN \(dispon[ií]vel: (\d+) KB, m[ií]nimo: (\d+) KB\)$/, 'Espacio insuficiente en Flash para Wake-on-LAN (disponible: $1 KB, mínimo: $2 KB)')
			.replace(/^Espa[cç]o Flash em overlay insuficiente \(< 1200KB\) para instalar o usteer sem comprometer atualiza[cç][oõ]es do Ark Panel\.$/, 'Espacio Flash insuficiente en /overlay (< 1200 KB) para instalar usteer sin comprometer actualizaciones de Ark Panel.')
			.replace(/^Fastpath desativado \(Full Cone NAT ativo exige travessia completa de hooks NAT\)$/, 'Fastpath desactivado (Full Cone NAT activo exige recorrido completo de hooks NAT)')
			.replace(/^Qualcomm NSS\/ECM nativo em sil[ií]cio \(flow_offloading mantido em 0 para evitar conflito com qca-nss-ecm\)$/, 'Qualcomm NSS/ECM nativo en silicio (flow_offloading mantenido en 0 para evitar conflicto con qca-nss-ecm)')
			.replace(/^Hardware PPE desativado \(T[uú]nel WAN DS-Lite\/MAP\/464XLAT ou VPN de rota padr[aã]o incompat[ií]vel com PPE\)$/, 'PPE por hardware desactivado (Túnel WAN DS-Lite/MAP/464XLAT o VPN de ruta predeterminada incompatible con PPE)')
			.replace(/^Hardware PPE em Sil[ií]cio \(Vaz[aã]o m[aá]xima com CPU livre\)$/, 'PPE por hardware en silicio (Máximo rendimiento sin carga de CPU)')
			.replace(/^Software Flowtable \(Est[aá]vel e otimizado para a arquitetura\)$/, 'Flowtable por software (Estable y optimizado para esta arquitectura)')
			.replace(/^Nativo por hardware \(an[eé]is de DMA dedicados, irqbalance dispensado\)$/, 'Anillos DMA nativos por hardware (no requiere irqbalance)')
			.replace(/^Desativado manualmente pelo usu[aá]rio \(irqbalance preservado\)$/, 'Desactivado manualmente por el usuario (irqbalance conservado)')
			.replace(/^Ativado \(distribui tarefas entre os (\d+) n[uú]cleos\)$/, 'Activado (distribuye tareas entre los $1 núcleos)')
			.replace(/^Multicore detectado \((\d+) n[uú]cleos\)$/, 'Multinúcleo detectado ($1 núcleos)')
			.replace(/^Desativado \(CPU de 1 n[uú]cleo dispensa troca de contexto\)$/, 'Desactivado (CPU de 1 núcleo evita cambios de contexto)')
			.replace(/^Overhead corrigido para (.+?) \(linklayer=atm\) para (.+)\.$/, 'Overhead corregido a $1 (linklayer=atm) para $2.')
			.replace(/^Desalinhado: configurado '(.+?)' \((.+?)\), esperado (.+?) \(linklayer=atm\) para (.+)\.$/, "Desalineado: configurado '$1' ($2), esperado $3 (linklayer=atm) para $4.")
			.replace(/^Overhead corrigido de '(.+?)' para (.+?) \((.+?), mpu (\d+)\) para (.+)\.$/, "Overhead corregido de '$1' a $2 ($3, mpu $4) para $5.")
			.replace(/^Desalinhado: configurado '(.+?)' \((.+?), mpu=(.+?)\), esperado (.+?) \((.+?), mpu (\d+)\) para (.+)\.$/, "Desalineado: configurado '$1' ($2, mpu=$3), esperado $4 ($5, mpu $6) para $7.")
			.replace(/^Desalinhado: configurado '(.+?)', esperado '(.+?)'\.$/, "Desalineado: configurado '$1', esperado '$2'.")
			.replace(/Cabo DOCSIS \(enquadramento L2 18B\/mpu 64\)/g, 'Cable DOCSIS (encuadre L2 18B / mpu 64)')
			.replace(/Fibra FTTH\/PPPoE \(cobertura L1\/L2 anti-bufferbloat\)/g, 'Fibra FTTH/PPPoE (encuadre L1/L2 anti-bufferbloat)')
			.replace(/Fibra FTTH\/IPoE \(enquadramento L1\/L2 Ethernet\)/g, 'Fibra FTTH/IPoE (encuadre Ethernet L1/L2)')
			.replace(/VDSL2 PTM \(enquadramento 64\/65B \+ keyword ptm\)/g, 'VDSL2 PTM (encuadre 64/65B + palabra clave ptm)')
			.replace(/ADSL ATM \(celulas 53B, linklayer=atm\)/g, 'ADSL ATM (celdas 53B, linklayer=atm)')
			.replace(/Starlink LEO \(enquadramento Ethernet L2\)/g, 'Starlink LEO (encuadre Ethernet L2)')
			.replace(/4G\/5G FWA \(enquadramento portadora celular\)/g, '4G/5G FWA (encuadre de operador celular)')
			.replace(/Radio Fixo \/ WISP \(enquadramento Ethernet L2\)/g, 'Radio fijo / WISP (encuadre Ethernet L2)')
			.replace(/Ethernet Direta \/ Link Dedicado/g, 'Ethernet directo / Enlace dedicado')
			.replace(/Fibra GPON\/PPPoE \(cobertura total L1\/L2 anti-bufferbloat\)/g, 'Fibra GPON/PPPoE (encuadre total L1/L2 anti-bufferbloat)')
			.replace(/Ethernet \/ Cabo DOCSIS \(enquadramento L2 padrao\)/g, 'Ethernet / Cable DOCSIS (encuadre L2 estándar)')
			.replace(/^Modo Manual ativo \((.+?), linklayer=(.+?)\); preferencia do usuario preservada\.$/, 'Modo manual activo ($1, linklayer=$2); preferencia del usuario conservada.')
			.replace(/^Sem overhead \(0B, linklayer=none\) configurado explicitamente e preservado\.$/, 'Sin overhead (0B, linklayer=none) configurado explícitamente y conservado.')
			.replace(/^Enquadramento ADSL\/ATM preservado \((.+?), linklayer=atm\)\.$/, 'Encuadre ADSL/ATM conservado ($1, linklayer=atm).')
			.replace(/^Conflito detectado\. Fastpath desativado com snapshot salvo para preservar mapeamento Full Cone NAT\.$/, 'Conflicto detectado. Fastpath desactivado con respaldo guardado para preservar el mapeo Full Cone NAT.')
			.replace(/^Fastpath ativo junto com Full Cone NAT: o fast-path pode contornar o mapeamento fullcone\.$/, 'Fastpath activo junto con Full Cone NAT: fast-path puede omitir el mapeo full-cone.')
			.replace(/^Conflito detectado\. Fastpath desativado com snapshot salvo para evitar quebra na traducao NAT64\.$/, 'Conflicto detectado. Fastpath desactivado con respaldo guardado para evitar fallos en la traducción NAT64.')
			.replace(/^Fastpath ativo junto com NAT64 \(Jool IPv6-Only\): fast-path pode quebrar traducao IPv6\/IPv4\.$/, 'Fastpath activo junto con NAT64 (Jool solo IPv6): fast-path puede romper la traducción IPv6/IPv4.')
			.replace(/^Conflito Qualcomm QSDK detectado: flow_offloading\/xt_FLOWOFFLOAD desativado porque qca-nss-ecm\/PPE ja acelera em silicio\.$/, 'Conflicto Qualcomm QSDK detectado: flow_offloading/xt_FLOWOFFLOAD desactivado porque qca-nss-ecm/PPE ya acelera en silicio.')
			.replace(/^flow_offloading ativo junto com Qualcomm qca-nss-ecm\/PPE pode causar conflito de conntrack ou instabilidade no kernel QSDK\.$/, 'flow_offloading activo junto con Qualcomm qca-nss-ecm/PPE puede causar conflicto de conntrack o inestabilidad en el kernel QSDK.')
			.replace(/^Aceleracao Qualcomm NSS\/ECM nativa ativa \(flow_offloading mantido desligado para evitar conflito com qca-nss-ecm\)\.$/, 'Aceleración Qualcomm NSS/ECM nativa activa (flow_offloading mantenido apagado para evitar conflicto con qca-nss-ecm).')
			.replace(/^Fastpath\/PPE mantido desativado para compatibilidade com tunel WAN \(DS-Lite\/MAP\/464XLAT\)\.$/, 'Fastpath/PPE mantenido desactivado por compatibilidad con túnel WAN (DS-Lite/MAP/464XLAT).')
			.replace(/^Sem SQM, Multi-WAN ou tunel incompat[ií]vel detectado\. Fastpath e Hardware Offload religados para maxima vazao\.$/, 'No se detectó SQM, Multi-WAN ni túnel incompatible. Fastpath y descarga por hardware reactivados para máximo rendimiento.')
			.replace(/^Fastpath desativado, mas nao ha SQM, Multi-WAN nem tunel para justifica-lo\. Habilite-o para ganhar maxima vazao\.$/, 'Fastpath desactivado, sin SQM, Multi-WAN ni túnel que lo justifique. Actívelo para obtener máximo rendimiento.')
			.replace(/^Sem conflitos entre Fastpath, SQM, Multi-WAN, tuneis WAN, Full Cone NAT, NAT64 e Limites por Dispositivo\.$/, 'Sin conflictos entre Fastpath, SQM, Multi-WAN, túneles WAN, Full Cone NAT, NAT64 y límites por dispositivo.')
			.replace(/^Qualcomm qca-nss-ecm gerencia o offload nativo\. flow_offloading_hw corrigido para 0 para evitar conflito com xt_FLOWOFFLOAD\.$/, 'Qualcomm qca-nss-ecm gestiona la descarga nativa. flow_offloading_hw ajustado a 0 para evitar conflicto con xt_FLOWOFFLOAD.')
			.replace(/^flow_offloading_hw ativado em firmware Qualcomm QSDK com qca-nss-ecm \(conflito potencial com offload nativo ECM\/PPE\)\.$/, 'flow_offloading_hw activado en firmware Qualcomm QSDK con qca-nss-ecm (posible conflicto con descarga nativa ECM/PPE).')
			.replace(/^Tunel WAN \(DS-Lite\/MAP\/464XLAT\/WireGuard\) incompativel com Flow Offloading SW\/HW\. flow_offloading e flow_offloading_hw corrigidos para 0\.$/, 'Túnel WAN (DS-Lite/MAP/464XLAT/WireGuard) incompatible con Flow Offloading SW/HW. flow_offloading y flow_offloading_hw ajustados a 0.')
			.replace(/^Flow Offloading SW\/HW ativo com tunel WAN \(DS-Lite\/MAP\/464XLAT\/WireGuard\) pode corromper pacotes ou quebrar NAT46\/MTU\.$/, 'Flow Offloading SW/HW activo con túnel WAN (DS-Lite/MAP/464XLAT/WireGuard) puede corromper paquetes o romper NAT46/MTU.')
			.replace(/^Modo AP\/Ponte: residuos legados em dhcp\.lan \((.+)\) e \/tmp\/dhcp\.leases limpos \(DHCP gerenciado pelo Roteador Mestre\)\.$/, 'Modo AP/Puente: residuos heredados en dhcp.lan ($1) y /tmp/dhcp.leases limpiados (DHCP gestionado por el Router Maestro).')
			.replace(/^Modo AP\/Ponte com opcoes DHCP legadas em dhcp\.lan \((.+)\) — dnsmasq local desligado; remova residuos para evitar conflito com o Mestre\.$/, 'Modo AP/Puente con opciones DHCP heredadas en dhcp.lan ($1) — dnsmasq local apagado; elimine residuos para evitar conflictos con el Maestro.')
			.replace(/^Modo AP\/Ponte ativo: servidor DHCP local \(dnsmasq\) desativado intencionalmente \(concessoes gerenciadas pelo Roteador Mestre\)\.$/, 'Modo AP/Puente activo: servidor DHCP local (dnsmasq) desactivado intencionalmente (concesiones gestionadas por el Router Maestro).')
			.replace(/^Servidor DHCP\/RA e opcoes legadas desativados no Ponto de Acesso \(AP\/HUB\) para evitar Rogue DHCP\/RA e Duplo NAT\.$/, 'Servidor DHCP/RA y opciones heredadas desactivados en el Punto de Acceso (AP/HUB) para evitar DHCP/RA no autorizado y Doble NAT.')
			.replace(/^Servidor DHCP\/RA ou opcoes legadas ativos em Ponto de Acesso \(AP\/HUB\) \(Risco de Rogue DHCP e Duplo NAT\)\.$/, 'Servidor DHCP/RA u opciones heredadas activos en Punto de Acceso (AP/HUB) (Riesgo de DHCP no autorizado y Doble NAT).')
			.replace(/^Servidor DHCP local devidamente desativado \(Mestre distribui IPs\)\.$/, 'Servidor DHCP local debidamente desactivado (el Maestro asigna IPs).')
			.replace(/^Assistente usteer ativado \(perfil (.+?)\) com (.+?), band_steering=(.+?) dBm e RNR configurados\.$/, 'Asistente usteer activado (perfil $1) con $2, band_steering=$3 dBm y RNR configurados.')
			.replace(/^M[oó]dulo usteer instalado e ativado \(perfil (.+?)\) com (.+?), band_steering=(.+?) dBm e RNR configurados\.$/, 'Módulo usteer instalado y activado (perfil $1) con $2, band_steering=$3 dBm y RNR configurados.')
			.replace(/^Rede Wi-Fi unificada sem usteer\. Falha ao baixar o pacote dos reposit[oó]rios OpenWrt\.$/, 'Red Wi-Fi unificada sin usteer. Error al descargar el paquete desde los repositorios OpenWrt.')
			.replace(/^Rede Wi-Fi unificada sem usteer\. Download adiado por falta de conex[aã]o [àa] internet\.$/, 'Red Wi-Fi unificada sin usteer. Descarga aplazada por falta de conexión a internet.')
			.replace(/^WAN (.+) n[aã]o configurada$/, 'WAN $1 no configurada')
			.replace(/^WAN (.+) inativa$/, 'WAN $1 inactiva')
			.replace(/^Dispositivo SQM inv[aá]lido para (.+)$/, 'Dispositivo SQM no válido para $1')
			.replace(/^Dispositivo SQM n[aã]o corresponde a (.+)$/, 'El dispositivo SQM no coincide con $1')
			.replace(/^Falha ao restaurar SQM; snapshot preservado em (.+)$/, 'Error al restaurar SQM; respaldo conservado en $1')
			.replace(/^Campo (SQM|Wi-Fi|WAN|LAN) inv[aá]lido: (.+)$/, 'Campo $1 no válido: $2')
			.replace(/^Campo inv[aá]lido: (.+)$/, 'Campo no válido: $1')
			.replace(/^MLO bloqueado em Qualcomm QSDK \(mlo_mbssid=0\): radio (.+) possui (\d+) VAPs ativos; desative VAPs secundarios antes de habilitar MLO\.$/, 'MLO bloqueado en Qualcomm QSDK (mlo_mbssid=0): radio $1 tiene $2 VAPs activos; desactive VAPs secundarios antes de activar MLO.')
			.replace(/^802\.11h e obrigatorio no canal DFS (\d+); altere para um canal nao-DFS antes de desativar\.$/, '802.11h es obligatorio en el canal DFS $1; cambie a un canal no-DFS antes de desactivar.')
			.replace(/^Endere[cç]o IPv4 do Roteador Mestre inv[aá]lido: (.+)$/, 'Dirección IPv4 del Router Maestro no válida: $1')
			.replace(/^Roteador Mestre em (.+) n[aã]o respondeu ou recusou o c[oó]digo de pareamento$/, 'El Router Maestro en $1 no respondió o rechazó el código de emparejamiento')
			.replace(/^IP da ONU\/Modem inv[aá]lido: (.+)$/, 'IP de la ONT/Módem no válida: $1')
			.replace(/^O IP da ONU \((.+)\) n[aã]o pode estar na mesma faixa da rede local LAN \((.+)\)$/, 'La IP de la ONT ($1) no puede estar en la misma subred que la LAN local ($2)')
			.replace(/^A porta (.+) j[aá] est[aá] em uso pela interface (.+)\. Libere-a primeiro\.$/, 'El puerto $1 ya está en uso por la interfaz $2. Libérelo primero.')
			.replace(/^Conflito de prioridade: A interface (.+) j[aá] utiliza a m[eé]trica (.+)\. Cada WAN deve ter um peso exclusivo para evitar instabilidade de rotas\.$/, 'Conflicto de prioridad: La interfaz $1 ya usa la métrica $2. Cada WAN debe tener una métrica exclusiva para evitar inestabilidad de rutas.')
			.replace(/^A rede LAN \((.+)\) n[aã]o pode usar a mesma faixa da interface (.+) \((.+)\)\.$/, 'La subred LAN ($1) no puede solaparse con la interfaz $2 ($3).')
			.replace(/^Driver ou hardware n[aã]o suporta MTU (\d+) na porta (.+)$/, 'El controlador o hardware no admite MTU $1 en el puerto $2')
			.replace(/^IP (.+) j[aá] est[aá] em uso pelo dispositivo '(.+)'\. Escolha outro IP ou deixe vazio para alocacao automatica\.$/, "La IP $1 ya está en uso por el dispositivo '$2'. Elija otra IP o déjela vacía para asignación automática.")
			.replace(/^Atualizador de firmware via LuCI$/, 'Actualizador de firmware vía LuCI')
			.replace(/^Gerenciador LuCI de pacotes$/, 'Gestor de paquetes LuCI')
			.replace(/^IPv6 cliente\/servidor$/, 'Cliente/servidor IPv6')
			.replace(/^Tradu[cç][oõ]es dos apps LuCI extras$/, 'Traducciones de apps LuCI adicionales')
			.replace(/^Res[ií]duos de instala[cç][oõ]es incompletas$/, 'Residuos de instalaciones incompletas')
			.replace(/^Dispens[aá]vel quando o ARK Router controla atualiza[cç][aã]o\/backup\.$/, 'Opcional cuando ARK Router gestiona actualizaciones y respaldos.')
			.replace(/^Neste firmware fica preso [àa] cole[cç][aã]o LuCI; n[aã]o [eé] seguro remover sem remover o LuCI base\.$/, 'En este firmware está vinculado al metapaquete LuCI; no es seguro eliminarlo sin eliminar LuCI base.')
			.replace(/^Remove cliente\/servidor IPv6 quando presentes\. O protocolo LuCI pode ficar protegido pela cole[cç][aã]o LuCI base\.$/, 'Elimina cliente/servidor IPv6 si están presentes. El paquete de protocolo LuCI puede permanecer protegido por LuCI base.')
			.replace(/^Opcional\. O ARK Router mant[eé]m ingl[eê]s fixo como fallback e usa seu pr[oó]prio idioma selecionado\.$/, 'Opcional. ARK Router mantiene inglés de respaldo y usa su propio idioma seleccionado.')
			.replace(/^Opcional\. Remova somente se n[aã]o precisa abrir portas automaticamente para consoles\/apps\.$/, 'Opcional. Elimínelo solo si no necesita abrir puertos automáticamente para consolas/apps.')
			.replace(/^Remove arquivos tempor[aá]rios e res[ií]duos pr[oó]prios do Speedify quando n[aã]o estiver instalado\.$/, 'Elimina archivos temporales y residuos propios de Speedify cuando no está instalado.')
			.replace(/^Bloqueio de política TLS \(somente URLs HTTPS válidas sem espaços ou cabeçalhos inválidos\)\.(.*)$/, 'Violación de política TLS (solo se permiten URLs HTTPS válidas sin espacios ni encabezados inválidos).$1')
			.replace(/^Tempo limite de conexão esgotado ao baixar do GitHub\.(.*)$/, 'Tiempo de espera agotado al descargar desde GitHub.$1')
			.replace(/^Falha de rede ao conectar ao GitHub\.(.*)$/, 'Error de red al conectar con GitHub.$1')
			.replace(/^Erro fatal: Falha ao baixar (.+?) com verificação TLS válida \((.+)\)\.$/, 'Error fatal: Error al descargar $1 con verificación TLS válida ($2).')
			.replace(/\(Certificados CA do sistema ausentes\)/g, '(Faltan certificados CA del sistema)')
			.replace(/\(Relógio do roteador dessincronizado\)/g, '(Reloj del router desincronizado)')
			.replace(/\(Bloqueio de política TLS\)/g, '(Violación de política TLS)')
			.replace(/\(HTTP 404 não encontrado\)/g, '(HTTP 404 no encontrado)')
			.replace(/\(Limite da API do GitHub HTTP 403\)/g, '(Límite de API de GitHub HTTP 403)')
			.replace(/\(Falha uclient-fetch CSP HTTPS\)/g, '(Error uclient-fetch CSP HTTPS)')
			.replace(/\(Tempo limite de conexão esgotado\)/g, '(Tiempo de espera agotado)')
			.replace(/\(Falha de rede ao conectar\)/g, '(Error de red al conectar)')
			.replace(/^Arquivo de pacote indispon[ií]vel$/, 'Archivo de paquete no disponible')
			.replace(/^Pacote de atualiza[cç][aã]o indispon[ií]vel$/, 'Paquete de actualización no disponible')
			.replace(/^Downgrade bloqueado: a vers[aã]o instalada \((.+)\) [eé] mais recente que o release \((.+)\)\.$/, 'Downgrade bloqueado: la versión instalada ($1) es más reciente que el release ($2).')
			.replace(/^Espa[cç]o insuficiente na Flash \(\/overlay\): apenas (\d+) KB livres \(m[ií]nimo necess[aá]rio: (\d+) KB\)\.$/, 'Espacio insuficiente en Flash (/overlay): solo $1 KB libres (mínimo requerido: $2 KB).')
			.replace(/^Atualiza[cç][aã]o baixada, mas a vers[aã]o instalada continua antiga \((.+) < (.+)\)\. O arquivo do release pode estar desatualizado ou rejeitado pelo gerenciador\.$/, 'Actualización descargada, pero la versión instalada sigue siendo anterior ($1 < $2). El paquete del release puede estar desactualizado o rechazado por el gestor.')
			.replace(/^O IRQ Balance [eé] desnecess[aá]rio e contraindicado neste hardware: interrup[cç][oõ]es e an[eé]is de DMA s[aã]o distribu[ií]dos nativamente em sil[ií]cio\.$/, 'IRQ Balance es innecesario y contraindicado en este hardware: las interrupciones y anillos DMA se distribuyen de forma nativa en silicio.')
			.replace(/^O irqbalance n[aã]o pode ser ativado em roteadores com filas Ethernet\/PPE nativas em hardware\.$/, 'irqbalance no puede activarse en routers con colas Ethernet/PPE nativas por hardware.')
			.replace(/^Ignorando irqbalance: o hardware gerencia as filas nativamente em sil[ií]cio\.$/, 'Omitiendo irqbalance: el hardware gestiona las colas de forma nativa en silicio.')
			.replace(/^Baixando do GitHub Release v(.+)\.\.\.$/, 'Descargando desde GitHub Release v$1...')
			.replace(/^Baixando URL principal: (.+)$/, 'Descargando URL principal: $1')
			.replace(/^Baixando fallback de releases\/latest\.\.\.$/, 'Descargando respaldo desde releases/latest...')
			.replace(/^Baixando (.+) via API de Assets do GitHub Release\.\.\.$/, 'Descargando $1 mediante API de Release Assets de GitHub...')
			.replace(/^Vers[aã]o instalada ap[oó]s a atualiza[cç][aã]o: (.+)$/, 'Versión instalada tras actualizar: $1')
			.replace(/^Bloqueado: o hardware distribui interrup[cç][oõ]es nativamente em sil[ií]cio\.$/, 'Bloqueado: el hardware distribuye interrupciones de forma nativa en silicio.')
			.replace(/^Calibra[cç][aã]o de hardware aplicada$/, 'Calibración de hardware aplicada')
			.replace(/^R[aá]dio Qualcomm QSDK ainda inicializando \(coldboot\); aguarde alguns segundos$/, 'Radio Qualcomm QSDK aún inicializándose (coldboot); espere unos segundos')
			.replace(/^IP remoto n[aã]o identificado$/, 'IP remota no identificada')
			.replace(/^Acesso restrito a dispositivos locais da rede LAN\/Mesh$/, 'Acceso restringido a dispositivos locales de la red LAN/Mesh')
			.replace(/^Token do cluster restrito [àa] sincroniza[cç][aã]o de leases; abra a janela de pareamento de 180s no Mestre para exportar credenciais Wi-Fi\/Mesh\.$/, 'Token del clúster restringido a la sincronización de concesiones; abra la ventana de emparejamiento de 180s en el Maestro para exportar credenciales Wi-Fi/Mesh.')
			.replace(/^Piso do backhaul Mesh 802\.11s \(-65 dBm\)$/, 'Piso del backhaul Mesh 802.11s (-65 dBm)')
			.replace(/^Piso de pot[eê]ncia TX travado: (.+?) dBm$/, 'Piso de potencia TX bloqueado: $1 dBm')
			.replace(/^Revers[aã]o autom[aá]tica \(\+2 dB\) por cliente fraco: (.+)$/, 'Reversión automática (+2 dB) por cliente débil: $1')
			.replace(/^Refor[cç]o emergencial \(\+3 dB\) por cliente fraco: (.+)$/, 'Refuerzo de emergencia (+3 dB) por cliente débil: $1')
			.replace(/^Prote[cç][aã]o CHD \((.+?)\): (.+)$/, 'Protección CHD ($1): $2')
			.replace(/^STA (.+?) falha TX (.+)$/, 'STA $1 fallo TX $2')
			.replace(/^STA (.+?) retentativas (.+)$/, 'STA $1 reintentos $2')
			.replace(/^STA (.+?) RSSI (.+) dBm$/, 'STA $1 señal $2 dBm')
			.replace(/^STA (.+?) MCS (.+)$/, 'STA $1 tasa MCS $2')
			.replace(/^Item inv[aá]lido: (.+)$/, 'Elemento no válido: $1')
			.replace(/^Item protegido ou vinculado a depend[eê]ncia base: (.+)$/, 'Elemento protegido o vinculado a dependencia base: $1')
			.replace(/^Servidor AFTR de (.+) inv[aá]lido$/, 'Servidor AFTR de $1 no válido')
			.replace(/^Interface tunlink de (.+) inv[aá]lida$/, 'Interfaz tunlink de $1 no válida')
			.replace(/^Par[aâ]metro (.+?) inv[aá]lido$/, 'Parámetro $1 no válido')
			.replace(/^DNS WAN1 inv[aá]lido: (.+)$/, 'DNS WAN1 no válido: $1')
			.replace(/^DNS WAN2 inv[aá]lido: (.+)$/, 'DNS WAN2 no válido: $1')
			.replace(/^DNS WAN inv[aá]lido: (.+)$/, 'DNS WAN no válido: $1')
			.replace(/^DNS inv[aá]lido para modo AP\/HUB: (.+)$/, 'DNS no válido para modo AP/HUB: $1')
			.replace(/^DNS do sat[eé]lite inv[aá]lido: (.+)$/, 'DNS del satélite no válido: $1')
			.replace(/^DNS inv[aá]lido: (.+)$/, 'DNS no válido: $1')
			.replace(/^MAC WAN inv[aá]lido: (.+)$/, 'MAC WAN no válida: $1')
			.replace(/^MAC de (.+) inv[aá]lido$/, 'MAC de $1 no válida')
			.replace(/^IP do modem de (.+) inv[aá]lido$/, 'IP del módem de $1 no válida')
			.replace(/^M[oó]dulo inv[aá]lido: (.+)$/, 'Módulo no válido: $1')
			.replace(/^SQM Overhead ([^()]+)$/, 'Overhead SQM ($1)')
			.replace(/^SQM CAKE ([^()]+)$/, 'SQM CAKE ($1)')
			.replace(/^SQM (?!Overhead\b|CAKE\b|\()([^()]+)$/, 'SQM ($1)')
			.replace(/^MTU Baby Jumbo \((.+)\)$/, 'MTU Baby Jumbo ($1)')
			.replace(/^Interface wan6 ausente em modo (.+?)\. Criada e vinculada a (.+?) com DHCPv6 client ativo \(modo (.+?) preservado\)\.$/, 'Interfaz wan6 ausente en modo $1. Creada y vinculada a $2 con cliente DHCPv6 activo (modo $3 conservado).')
			.replace(/^OK \(FT-SAE centralizado\): (\d+) interface\(s\) WPA3 com r0kh\/r1kh sincronizados e port[oõ]es validados\.$/, 'OK (FT-SAE centralizado): $1 interfaz(ces) WPA3 con r0kh/r1kh sincronizadas y puertas validadas.')
			.replace(/^Daemon usteer calibrado em modo (Multi-AP|Solo) \(perfil (.+?)\) com (.+?), ssid_list sincronizado, histerese \((.+?) dB\), roam_scan\/trigger=0\/0, band_steering=(.+?)ms\/(.+?) dBm, max_retry_band=5 e zero chutes for[cç]ados\.$/, 'Demonio usteer calibrado en modo $1 (perfil $2) con $3, ssid_list sincronizada, histéresis ($4 dB), roam_scan/trigger=0/0, band_steering=$5ms/$6 dBm, max_retry_band=5 y cero expulsiones forzadas.')
			.replace(/^usteer ativo, mas lista ssid_list desatualizada em rela[cç][aã]o aos SSIDs LAN ativos \(impede (.+?) e band steering\)\.$/, 'usteer activo, pero la lista ssid_list está desactualizada respecto a los SSID LAN activos (impide $1 y band steering).')
			.replace(/^usteer ativo, mas par[aâ]metros de roaming \((.+?), RNR, rrm_beacon_report, auth_cache, perfil (.+?) ou anti-chute\) descalibrados\.$/, 'usteer activo, pero los parámetros de roaming ($1, RNR, rrm_beacon_report, auth_cache, perfil $2 o anti-expulsión) están descalibrados.')
			.replace(/^Assistente de Band Steering \(usteer\) ativo em modo (Multi-AP|Solo) \(perfil (.+?)\) com (.+?), histerese \((.+?) dB\), roam_scan\/trigger=0\/0, max_retry_band=5 e zero chutes for[cç]ados\.$/, 'Asistente de Band Steering (usteer) activo en modo $1 (perfil $2) con $3, histéresis ($4 dB), roam_scan/trigger=0/0, max_retry_band=5 y cero expulsiones forzadas.')
			.replace(/^Servidor NTP local\/preserva[cç][aã]o de rel[oó]gio habilitado \((.+?)\) • Intercept UDP 123 ativo\.$/, 'Servidor NTP local / preservación de reloj habilitado ($1) • Intercepción UDP 123 activa.')
			.replace(/^Servidor NTP local\/preserva[cç][aã]o de rel[oó]gio habilitado \((.+?)\)\.$/, 'Servidor NTP local / preservación de reloj habilitado ($1).')
			.replace(/^Estado de packet_steering sincronizado com ark-hardware-tune \(packet_steering=(.+)\)\.$/, 'Estado de packet_steering sincronizado con ark-hardware-tune (packet_steering=$1).')
			.replace(/^packet_steering=(.+?) divergente do esperado \((.+?)\) ou servico S25packet_steering em conflito com ark-hardware-tune\.$/, 'packet_steering=$1 difiere de lo esperado ($2) o el servicio S25packet_steering entra en conflicto con ark-hardware-tune.')
			.replace(/^Packet Steering ainda ativo \(packet_steering=(.+?)\) apesar da preferencia do usuario por desativado\.$/, 'Packet Steering sigue activo (packet_steering=$1) a pesar de la preferencia del usuario de mantenerlo desactivado.')
			.replace(/^miniupnpd reportou NAT restritivo\/simetrico via STUN \((.+?)\) e pausou o encaminhamento de portas\. Verifique DMZ\/Bridge na ONT upstream\.$/, 'miniupnpd informó NAT restrictivo/simétrico vía STUN ($1) y pausó el reenvío de puertos. Verifique el modo DMZ/Bridge en la ONT upstream.')
			.replace(/^NAT Aberto ativo via (.+)\.$/, 'NAT abierto activo mediante $1.')
			.replace(/^Raiz SQM ausente ou inesperada em (.+)$/, 'Raíz SQM ausente o inesperada en $1')
			.replace(/^Folha FQ-CoDel ausente na classe 1:(.+?) de (.+)$/, 'Hoja FQ-CoDel ausente en clase 1:$1 de $2')
			.replace(/^Classe HFSC 1:(.+?) ausente em (.+)$/, 'Clase HFSC 1:$1 ausente en $2')
			.replace(/^Redirecionamento IFB ausente em (.+)$/, 'Redirección IFB ausente en $1')
			.replace(/^Dispositivo f[ií]sico inv[aá]lido para (.+)$/, 'Dispositivo físico no válido para $1')
			.replace(/^Modo inv[aá]lido: (.+?) \(use: (.+)\)$/, 'Modo no válido: $1 (use: $2)')
			.replace(/^Canal 2,4 GHz inv[aá]lido \((.+)\)$/, 'Canal de 2,4 GHz no válido ($1)')
			.replace(/^Canal 5 GHz inv[aá]lido$/, 'Canal de 5 GHz no válido')
			.replace(/^Canal 5 GHz (.+?) \(UNII-3\) n[aã]o autorizado para o pa[ií]s (.+)$/, 'Canal 5 GHz $1 (UNII-3) no autorizado para el país $2')
			.replace(/^Canal 6 GHz inv[aá]lido \((.+)\)$/, 'Canal de 6 GHz no válido ($1)')
			.replace(/^Canal 5G inv[aá]lido$/, 'Canal 5G no válido')
			.replace(/^Canal 2\.4G inv[aá]lido$/, 'Canal 2.4G no válido')
			.replace(/^Modo de canais RRM inv[aá]lido: (.+)$/, 'Modo de canales RRM no válido: $1')
			.replace(/^Modo de potencia TX inv[aá]lido: (.+)$/, 'Modo de potencia TX no válido: $1')
			.replace(/^Perfil de roaming inv[aá]lido: (.+)$/, 'Perfil de roaming no válido: $1')
			.replace(/^Janela silenciosa inv[aá]lida: (.+)$/, 'Ventana silenciosa no válida: $1')
			.replace(/^Par[aâ]metro allow_dfs_160 inv[aá]lido: (.+)$/, 'Parámetro allow_dfs_160 no válido: $1')
			.replace(/^Pol[ií]tica 6 GHz 2-AP inv[aá]lida: (.+)$/, 'Política 6 GHz 2-AP no válida: $1')
			.replace(/^Modo rrm-apply inv[aá]lido: (.+?) \(use now ou schedule\)$/, 'Modo rrm-apply no válido: $1 (use now o schedule)')
			.replace(/^Falha ao sincronizar cluster_token do Mestre \((.+?)\): abra a janela de 180s no Mestre e informe o c[oó]digo\.$/, 'Error al sincronizar cluster_token del Maestro ($1): abra la ventana de 180s en el Maestro e ingrese el código.')
			.replace(/^Comando RRM\/Cluster desconhecido: (.+)$/, 'Comando RRM/Cluster desconocido: $1')
			.replace(/^FT-SAE bloqueado pelo port[aã]o: (.+)$/, 'FT-SAE bloqueado por puerta: $1')
			.replace(/^Limiar punct_acs_threshold inv[aá]lido: (.+?) \(use 0 ou 50\.\.90; padrao 75\)$/, 'Umbral punct_acs_threshold no válido: $1 (use 0 o 50..90; predeterminado 75)')
			.replace(/^Limiar punct_acs_threshold fora da faixa segura \(50\.\.90; recomendado 75, nunca 20\): (.+)$/, 'Umbral punct_acs_threshold fuera del rango seguro (50..90; recomendado 75, nunca 20): $1')
			.replace(/^Preamble Puncturing bloqueado: (.+)$/, 'Preamble Puncturing bloqueado: $1')
			.replace(/^AFC Standard Power bloqueado: (.+?) \((.+)\)$/, 'AFC Standard Power bloqueado: $1 ($2)')
			.replace(/^Coleta 802\.11k E-4 bloqueada: (.+)$/, 'Recopilación 802.11k E-4 bloqueada: $1')
			.replace(/^FT-SAE ativo com port[aã]o violado \((.+)\)\.$/, 'FT-SAE activo con puerta violada ($1).')
			.replace(/^Puncturing removido por incompatibilidade atual \((.+)\)\.$/, 'Puncturing eliminado por incompatibilidad actual ($1).')
			.replace(/^Puncturing ativo fora das precondi[cç][oõ]es \((.+)\)\.$/, 'Puncturing activo fuera de las precondiciones ($1).')
			.replace(/^AFC n[aã]o ativo em SP \(estado: (.+?)\)\. R[aá]dio protegido em LPI\.$/, 'AFC no activo en SP (estado: $1). Radio protegido en LPI.')
			.replace(/^Comando RRM Fase 4 desconhecido: (.+)$/, 'Comando RRM Fase 4 desconocido: $1')
			.replace(/^Formato de pacote Speedify n[aã]o reconhecido para extra[cç][aã]o: (.+)$/, 'Formato de paquete Speedify no reconocido para extracción: $1')
			.replace(/^Espa[cç]o interno insuficiente para Speedify\. Livre: (\d+) KB; recomendado: (\d+) KB\. Use armazenamento externo\/extroot ou modo RAM experimental\.$/, 'Espacio interno insuficiente para Speedify. Libre: $1 KB; recomendado: $2 KB. Use almacenamiento externo/extroot o modo RAM experimental.')
			.replace(/^Usando pacote Speedify em cache: (.+)$/, 'Usando paquete Speedify en caché: $1')
			.replace(/^Runtime Speedify inv[aá]lido em (.+)\.$/, 'Runtime Speedify no válido en $1.')
			.replace(/^Destino externo inv[aá]lido: (.+)$/, 'Destino externo no válido: $1')
			.replace(/^Armazenamento externo n[aã]o encontrado em (.+)\.$/, 'Almacenamiento externo no encontrado en $1.')
			.replace(/^Espa[cç]o externo insuficiente em (.+)\.$/, 'Espacio externo insuficiente en $1.')
			.replace(/^Sem espa[cç]o suficiente para Speedify\. Interno livre: (\d+) KB, precisa (\d+) KB\. \/tmp livre: (\d+) KB, precisa (\d+) KB\. Use armazenamento externo\/extroot ou libere espa[cç]o\.$/, 'Sin espacio suficiente para Speedify. Interno libre: $1 KB, requiere $2 KB. /tmp libre: $3 KB, requiere $4 KB. Use almacenamiento externo/extroot o libere espacio.')
			.replace(/^A[cç][aã]o Speedify desconhecida: (.+)$/, 'Acción Speedify desconocida: $1')
			.replace(/^IP do cliente conflita com o endere[cç]o do servidor WireGuard \((.+)\)$/, 'La IP del cliente entra en conflicto con la dirección del servidor WireGuard ($1)')
			.replace(/^IP (.+?) est[aá] fora da sub-rede do servidor WireGuard \((.+)\)$/, 'La IP $1 está fuera de la subred del servidor WireGuard ($2)')
			.replace(/^IP ou faixa CIDR inv[aá]lida: (.+)$/, 'IP o rango CIDR no válido: $1')
			.replace(/^Modo de acesso VPN inv[aá]lido: (.+)$/, 'Modo de acceso VPN no válido: $1')
			.replace(/^Endere[cç]o \(Address\) inv[aá]lido no \.conf: (.+)$/, 'Dirección (Address) no válida en .conf: $1')
			.replace(/^Servidor DNS inv[aá]lido no \.conf: (.+)$/, 'Servidor DNS no válido en .conf: $1')
			.replace(/^Faixa AllowedIPs inv[aá]lida no \.conf: (.+)$/, 'Rango AllowedIPs no válido en .conf: $1')
			.replace(/^A[cç][aã]o VPN desconhecida: (.+)$/, 'Acción VPN desconocida: $1')
			.replace(/^A[cç][aã]o Adblock desconhecida: (.+)$/, 'Acción Adblock desconocida: $1')
			.replace(/^Conectividade WAN \((.+?)\) — Online$/, 'Conectividad WAN ($1) — En línea')
			.replace(/^Conectividade WAN \((.+?)\) — Sem Conex[aã]o \/ Alerta$/, 'Conectividad WAN ($1) — Sin conexión / Alerta')
			.replace(/^Conectividade WAN \((.+?)\)$/, 'Conectividad WAN ($1)')
			.replace(/^Link Ativo \((.+?)\)$/, 'Enlace activo ($1)')
			.replace(/^Porta LAN (\d+)$/, 'Puerto LAN $1')
			.replace(/^Atividade da porta local (\d+)$/, 'Actividad del puerto local $1')
			.replace(/^Sensor de Sil[ií]cio \((.+)\)$/, 'Sensor de silicio ($1)')
			.replace(/^Modo Full Cone inv[aá]lido: (.+?) \(use 0, 1 ou 2\)$/, 'Modo Full Cone no válido: $1 (use 0, 1 o 2)')
			.replace(/^Tempo de lease DHCP inv[aá]lido: (.+?) \(use ex\.: (.+)\)$/, 'Tiempo de concesión DHCP no válido: $1 (ej.: $2)')
			.replace(/^A[cç][aã]o Sistema desconhecida: (.+)$/, 'Acción de Sistema desconocida: $1')
			.replace(/^Subcomando KSMBD inv[aá]lido: (.+)$/, 'Subcomando KSMBD no válido: $1')
			.replace(/^Zona de rede inv[aá]lida: (.+)$/, 'Zona de red no válida: $1')
			.replace(/^A[cç][aã]o de usu[aá]rio SMB inv[aá]lida: (.+)$/, 'Acción de usuario SMB no válida: $1')
			.replace(/^Falha ao montar (.+?) em (.+)$/, 'Error al montar $1 en $2')
			.replace(/^Sistema de arquivos inv[aá]lido: (.+)$/, 'Sistema de archivos no válido: $1')
			.replace(/^Utilit[aá]rio (.+?) n[aã]o instalado\. Instale e2fsprogs\/exfat-mkfs\/dosfstools\.$/, 'Utilidad $1 no instalada. Instale e2fsprogs/exfat-mkfs/dosfstools.')
			.replace(/^Falha ao formatar em (.+)$/, 'Error al formatear en $1')
			.replace(/^A[cç][aã]o de disco inv[aá]lida: (.+)$/, 'Acción de disco no válida: $1')
			.replace(/^Endere[cç]o MAC inv[aá]lido: (.+)$/, 'Dirección MAC no válida: $1')
			.replace(/^Interface de rede inv[aá]lida: (.+)$/, 'Interfaz de red no válida: $1')
			.replace(/^Interface de rede n[aã]o encontrada: (.+)$/, 'Interfaz de red no encontrada: $1')
			.replace(/^Falha ao enviar Magic Packet via (.+?) na interface (.+)\.$/, 'Error al enviar Magic Packet mediante $1 en la interfaz $2.')
			.replace(/^Comando storage\/wol desconhecido: (.+)$/, 'Comando storage/wol desconocido: $1')
			.replace(/^Valor inv[aá]lido \(caracteres de controle bloqueados\) para (.+)$/, 'Valor no válido (caracteres de control bloqueados) para $1')
			.replace(/^Par[aâ]metro desconhecido: (.+)$/, 'Parámetro desconocido: $1')
			.replace(/^Relat[oó]rio executivo enviado com sucesso!(.*)$/, '¡Informe ejecutivo enviado con éxito!$1')
			.replace(/^A[cç][aã]o Starlink desconhecida: (.*)$/, 'Acción Starlink desconocida: $1')
			.replace(/^Sem resposta nos saltos iniciais at[eé] (.+)$/, 'Sin respuesta en los saltos iniciales hasta $1')
			.replace(/^Modo inv[aá]lido: (.+)$/, 'Modo no válido: $1')
			.replace(/^Dura[cç][aã]o inv[aá]lida: (.+)$/, 'Duración no válida: $1')
			.replace(/^Intervalo inv[aá]lido \(cad[eê]ncia fixa de 1s\): (.+)$/, 'Intervalo no válido (cadencia fija de 1s): $1')
			.replace(/^Modo de sonda inv[aá]lido \(use both ou icmp\): (.+)$/, 'Modo de sondeo no válido (use both o icmp): $1')
			.replace(/^Comando netwatch desconhecido: (.+)$/, 'Comando netwatch desconocido: $1')
			.replace(/^A antena (.+?) est[aá] sendo consultada\. Tente novamente\.$/, 'La antena $1 está siendo consultada. Inténtelo de nuevo.')
			.replace(/^Interface (.+?) n[aã]o encontrada\.$/, 'Interfaz $1 no encontrada.')
			.replace(/^Interface (.+?) est[aá] offline\.$/, 'Interfaz $1 está sin conexión.')
			.replace(/^Dispositivo f[ií]sico de (.+?) n[aã]o identificado\.$/, 'Dispositivo físico de $1 no identificado.')
			.replace(/^A antena n[aã]o respondeu pela WAN (.+?) \(porta (.+?)\) em (\d+)s\.$/, 'La antena no respondió por WAN $1 (puerto $2) en $3s.')
			.replace(/^Uso: (.+?) <comando> \[args\.\.\.\]$/, 'Uso: $1 <comando> [args...]')
			.replace(/^Uso: (.+?) <comando> \[argumentos\.\.\.\]$/, 'Uso: $1 <comando> [argumentos...]')
			.replace(/^Comando desconhecido: (.+)$/, 'Comando desconocido: $1')
			.replace(/^Falha ao iniciar o runtime do Speedify \((.+)\)\.$/, 'Error al iniciar el runtime de Speedify ($1).')
			.replace(/^Aviso: pacotes permaneceram na Flash \(protegidos por depend[eê]ncia reversa de DEPENDS\): (.+)$/, 'Aviso: permanecieron paquetes en Flash (protegidos por dependencia inversa DEPENDS): $1')
			.replace(/^M[oó]dulo (.+?) desativado \(user_disabled=1\), mas os pacotes permaneceram na Flash \(protegidos por depend[eê]ncia reversa de DEPENDS\): (.+)$/, 'Módulo $1 desactivado (user_disabled=1), pero permanecieron paquetes en Flash (protegidos por dependencia inversa DEPENDS): $2')
			.replace(/^M[oó]dulo (.+?) desativado \(user_disabled=1\), mas houve falha ao remover pacotes da Flash\.$/, 'Módulo $1 desactivado (user_disabled=1), pero falló la eliminación de paquetes en Flash.')
			.replace(/^ARK Shaper v2 bloqueado [—-] depend[eê]ncias ausentes: (.+)$/, 'ARK Shaper v2 bloqueado — dependencias ausentes: $1')
			.replace(/^ARK Cone bloqueado [—-] depend[eê]ncias ausentes: (.+)$/, 'ARK Cone bloqueado — dependencias ausentes: $1')
			.replace(/^Zona WAN exposta \((.+?)\): a internet\/rede upstream alcan[cç]a o roteador \(LuCI\/SSH\/DNS\) e a LAN\. Corrija com: (.+?) \(input nunca [eé] alterado automaticamente: anti-lockout\)\.(.*)$/, 'Zona WAN expuesta ($1): internet/red upstream alcanza el router (LuCI/SSH/DNS) y la LAN. Corrija con: $2 (input nunca se cambia automáticamente: anti-lockout).$3')
			.replace(/^Pol[ií]tica permissiva \((.+?)\): convidados alcan[cç]am o roteador\/LAN ou interfaces sem zona s[aã]o encaminhadas livremente\. Recomendado input\/forward='REJECT' \(mantendo regras DHCP\/DNS da rede de convidados\)\.$/, 'Política permisiva ($1): invitados alcanzan el router/LAN o interfaces sin zona se reenvían libremente. Recomendado input/forward=\'REJECT\' (manteniendo reglas DHCP/DNS de invitados).')
			.replace(/^SSID '(.+?)' duplicado no mesmo r[aá]dio (.+?) \((.+?)\): VAPs (.+?) com senhas diferentes(.*?)\. Clientes alternam entre BSSIDs e falham na autentica[cç][aã]o \(AP-STA-POSSIBLE-PSK-MISMATCH\): desative ou renomeie a VAP extra\.$/, 'SSID \'$1\' duplicado en la radio $2 ($3): VAPs $4 con contraseñas diferentes$5. Los clientes alternan entre BSSIDs y fallan al autenticar (AP-STA-POSSIBLE-PSK-MISMATCH): desactive o renombre la VAP extra.')
			.replace(/^SSID '(.+?)' anunciado 2x no mesmo r[aá]dio (.+?) \((.+?)\) pelas VAPs (.+?): beacons duplicados desperdi[cç]am airtime e confundem o roaming; mantenha uma VAP por SSID em cada r[aá]dio\.$/, 'SSID \'$1\' anunciado 2x en la radio $2 ($3) por VAPs $4: beacons duplicados desperdician airtime y confunden el roaming; mantenga una VAP por SSID en cada radio.')
			.replace(/^SSID '(.+?)' com PMF\/802\.11w ou wpa_key_mgmt divergente \(ieee80211w:(.+?)\): clientes alternam entre WPA-PSK e WPA-PSK-SHA256 e falham no roaming\. Alinhe ieee80211w manualmente \(PMF nunca [eé] alterado automaticamente\)\.$/, 'SSID \'$1\' con PMF/802.11w o wpa_key_mgmt divergente (ieee80211w:$2): los clientes alternan entre WPA-PSK y WPA-PSK-SHA256 y fallan el roaming. Alinee ieee80211w manualmente (PMF nunca se altera automáticamente).')
			.replace(/^beacon_rate convertido de kbps para unidades de 100 kbps \((.+?)\); o hostapd abortava o r[aá]dio com 'invalid legacy beacon_rate'\.$/, 'beacon_rate convertido de kbps a unidades de 100 kbps ($1); hostapd abortaba la radio con \'invalid legacy beacon_rate\'.')
			.replace(/^beacon_rate em unidade errada \((.+?)\): a UCI usa 100 kbps \(120 = 12 Mbps\), n[aã]o kbps como basic_rate \(12000\)\. O hostapd aborta o r[aá]dio com 'invalid legacy beacon_rate'\.$/, 'beacon_rate en unidad errónea ($1): UCI usa 100 kbps (120 = 12 Mbps), no kbps como basic_rate (12000). hostapd aborta la radio con \'invalid legacy beacon_rate\'.')
			.replace(/^QoS Ingress \((.+?)\)$/, 'QoS Ingress ($1)')
			.replace(/^Download operando com seguran[cç]a em Best Effort \(guard pref 1 skbedit\): kmod-sched-act-pedit\/act-csum ausentes, limpeza DSCP da WAN desativada\. N[AÃ]O instale esses kmods nesta flash SPI-NOR de 16 MB \((.+?) KB livres em \/overlay\): risco de ENOSPC e zero ganho de velocidade ou bufferbloat \(o CAKE continua controlando a fila\)\.$/, 'Descarga operando de forma segura en Best Effort (guard pref 1 skbedit): faltan kmod-sched-act-pedit/act-csum, limpieza DSCP de WAN desactivada. NO instale estos kmods en esta flash SPI-NOR de 16 MB ($1 KB libres en /overlay): riesgo de ENOSPC y cero ganancia de velocidad o bufferbloat (CAKE sigue controlando la cola).')
			.replace(/^Coer[eê]ncia MTU WAN\/RA \((.+?)\)$/, 'Coherencia MTU WAN/RA ($1)')
			.replace(/^dhcp\.lan\.ra_mtu alinhado a (.+?) \(MTU real da WAN (.+?)\); porta Ethernet WAN preservada sem alterar MTU [aà]s cegas\.(.*)$/, 'dhcp.lan.ra_mtu alineado a $1 (MTU real de WAN $2); puerto Ethernet WAN preservado sin cambiar MTU a ciegas.$3')
			.replace(/^WAN (.+?) em MTU (.+?) \(sonda=(.+?), UCI device=(.+?)\) com ra_mtu=(.+?) coerente; MSS clamping cobre o TCP\.(.*)$/, 'WAN $1 en MTU $2 (sonda=$3, UCI device=$4) con ra_mtu=$5 coherente; MSS clamping cubre TCP.$6')
			.replace(/^WAN (.+?) \((.+?)\) e ra_mtu \((.+?)\) alinhados\.$/, 'WAN $1 ($2) y ra_mtu ($3) alineados.')
			.replace(/^netdev_budget_usecs=(.+?) abaixo do piso de 2 jiffies \((.+?) us com CONFIG_HZ=(.+?)\): o softirq de rede encerra antes da hora e derruba vaz[aã]o\. Reaplique o Ajuste de Hardware \(ark-hardware-tune\)\.$/, 'netdev_budget_usecs=$1 por debajo del piso de 2 jiffies ($2 us con CONFIG_HZ=$3): softirq de red termina antes de tiempo y reduce el rendimiento. Reaplique Ajuste de Hardware (ark-hardware-tune).')
			.replace(/^Todas as IRQs Ethernet \((.+?)\) na mesma CPU \(m[aá]scara (.+?)\) e RPS desligado em todas as filas, com SQM de (.+?) Mbps em (.+?) n[uú]cleos: CAKE e softirq disputam um [uú]nico n[uú]cleo\. Ative o Ajuste de Hardware \(ark-hardware-tune\)\.$/, 'Todas las IRQs Ethernet ($1) en la misma CPU (máscara $2) y RPS desactivado en todas las colas con SQM de $3 Mbps en $4 núcleos: CAKE y softirq compiten por un único núcleo. Active Ajuste de Hardware (ark-hardware-tune).')
			.replace(/^IRQs Ethernet \((.+?)\) e RPS em (.+?) fila\(s\) coerentes com (.+?) n[uú]cleos \(pinagem manual preservada\)\.$/, 'IRQs Ethernet ($1) y RPS en $2 cola(s) coherentes con $3 núcleos (asignación manual preservada).');
		return t !== coreText ? (lead + iconPrefix + t + trail) : s;
	}
	return s;
}
function arkTranslateBackendText(text){
	return translateText(text);
}

const ARK_TRANSLATE_ATTRS = ['title', 'placeholder', 'aria-label', 'label'];
const ARK_TRANSLATE_OBSERVER_OPTS = {
	subtree: true,
	childList: true,
	characterData: true,
	attributes: true,
	attributeFilter: ARK_TRANSLATE_ATTRS
};
let _arkTranslatingDom = false;

function translateAttributes(el){
	if(!el||el.nodeType!==Node.ELEMENT_NODE)return;
	const origMap = el._arkOrigAttrs || (el._arkOrigAttrs = {});
	if(el.hasAttribute('title')){
		const cur=el.getAttribute('title'), src=(origMap.title!==undefined)?origMap.title:cur, t=translateText(src);
		if(t!==cur){if(origMap.title===undefined)origMap.title=cur;el.setAttribute('title',t);}
	}
	if(el.hasAttribute('placeholder')){
		const cur=el.getAttribute('placeholder'), src=(origMap.placeholder!==undefined)?origMap.placeholder:cur, p=translateText(src);
		if(p!==cur){if(origMap.placeholder===undefined)origMap.placeholder=cur;el.setAttribute('placeholder',p);}
	}
	if(el.hasAttribute('aria-label')){
		const cur=el.getAttribute('aria-label'), src=(origMap['aria-label']!==undefined)?origMap['aria-label']:cur, a=translateText(src);
		if(a!==cur){if(origMap['aria-label']===undefined)origMap['aria-label']=cur;el.setAttribute('aria-label',a);}
	}
	if(/^OPTGROUP$/i.test(el.tagName||'')&&el.hasAttribute('label')){
		const cur=el.getAttribute('label'), src=(origMap.label!==undefined)?origMap.label:cur, lbl=translateText(src);
		if(lbl!==cur){if(origMap.label===undefined)origMap.label=cur;el.setAttribute('label',lbl);}
	}
	if(el.tagName === 'INPUT' && /^(button|submit|reset)$/i.test(el.type) && el.value){
		const cur=el.value, src=(origMap.value!==undefined)?origMap.value:cur, v=translateText(src);
		if(v!==cur){if(origMap.value===undefined)origMap.value=cur;el.value=v;}
	}
}
function restoreOriginalAttributes(el){
	if(!el||el.nodeType!==Node.ELEMENT_NODE||!el._arkOrigAttrs)return;
	const origMap=el._arkOrigAttrs;
	if(origMap.title!==undefined&&el.hasAttribute&&el.hasAttribute('title'))el.setAttribute('title',origMap.title);
	if(origMap.placeholder!==undefined&&el.hasAttribute&&el.hasAttribute('placeholder'))el.setAttribute('placeholder',origMap.placeholder);
	if(origMap['aria-label']!==undefined&&el.hasAttribute&&el.hasAttribute('aria-label'))el.setAttribute('aria-label',origMap['aria-label']);
	if(origMap.label!==undefined&&/^OPTGROUP$/i.test(el.tagName||'')&&el.hasAttribute&&el.hasAttribute('label'))el.setAttribute('label',origMap.label);
	if(origMap.value!==undefined&&el.tagName==='INPUT'&&/^(button|submit|reset)$/i.test(el.type))el.value=origMap.value;
	delete el._arkOrigAttrs;
}
function restoreOriginalTree(root){
	if(!root)return;
	const ownGuard=!_arkTranslatingDom;
	if(ownGuard)_arkTranslatingDom=true;
	try{
		if(root.nodeType===Node.TEXT_NODE){
			if(root._arkOrigText!==undefined){
				root.nodeValue=root._arkOrigText;
				delete root._arkOrigText;
			}
			return;
		}
		if(root.nodeType===Node.ELEMENT_NODE){
			restoreOriginalAttributes(root);
			if(typeof root.querySelectorAll==='function'){
				const tagged=root.querySelectorAll('[title],[placeholder],[aria-label],optgroup[label],input[type="button"],input[type="submit"],input[type="reset"]');
				for(let i=0;i<tagged.length;i++)restoreOriginalAttributes(tagged[i]);
			}
		}
		if(typeof document==='undefined'||typeof document.createTreeWalker!=='function')return;
		const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);
		let n;
		while((n=walker.nextNode())){
			if(n._arkOrigText!==undefined){
				n.nodeValue=n._arkOrigText;
				delete n._arkOrigText;
			}
		}
	}finally{
		if(ownGuard){
			if(typeof translationObserver!=='undefined'&&translationObserver&&typeof translationObserver.takeRecords==='function'){
				translationObserver.takeRecords();
			}
			_arkTranslatingDom=false;
		}
	}
}
function translateTree(root){
	if(typeof dashboardLanguage==='undefined'||dashboardLanguage==='pt-br'||!root)return;
	const ownGuard=!_arkTranslatingDom;
	if(ownGuard)_arkTranslatingDom=true;
	try{
		if(root.nodeType===Node.TEXT_NODE){
			if(!root.parentNode||!/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(root.parentNode.nodeName)){
				const src=(root._arkOrigText!==undefined)?root._arkOrigText:root.nodeValue;
				const v=translateText(src);
				if(v!==root.nodeValue){
					if(root._arkOrigText===undefined)root._arkOrigText=root.nodeValue;
					root.nodeValue=v;
				}
			}
			return;
		}
		if(root.nodeType===Node.ELEMENT_NODE){
			translateAttributes(root);
			if(root.querySelectorAll){
				const tagged=root.querySelectorAll('[title],[placeholder],[aria-label],optgroup[label],input[type="button"],input[type="submit"],input[type="reset"]');
				for(let i=0;i<tagged.length;i++)translateAttributes(tagged[i]);
			}
		}
		if(typeof document==='undefined'||typeof document.createTreeWalker!=='function')return;
		const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);
		let n;
		while((n=walker.nextNode())){
			if(n.parentNode&&/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(n.parentNode.nodeName))continue;
			const src=(n._arkOrigText!==undefined)?n._arkOrigText:n.nodeValue;
			const v=translateText(src);
			if(v!==n.nodeValue){
				if(n._arkOrigText===undefined)n._arkOrigText=n.nodeValue;
				n.nodeValue=v;
			}
		}
	}finally{
		if(ownGuard){
			if(typeof translationObserver!=='undefined'&&translationObserver&&typeof translationObserver.takeRecords==='function'){
				translationObserver.takeRecords();
			}
			_arkTranslatingDom=false;
		}
	}
}
function enableTranslation(){
	if(typeof dashboardLanguage==='undefined'||dashboardLanguage==='pt-br')return;
	if(typeof document==='undefined'||!document.body)return;
	translateTree(document.body);
	if(typeof translationObserver!=='undefined'&&translationObserver)return;
	if(typeof MutationObserver==='undefined')return;
	translationObserver=new MutationObserver(function(records){
		if(_arkTranslatingDom||typeof dashboardLanguage==='undefined'||dashboardLanguage==='pt-br')return;
		_arkTranslatingDom=true;
		try{
			records.forEach(function(r){
				if(r.type==='childList'){
					r.addedNodes.forEach(function(n){translateTree(n);});
				}else if(r.type==='characterData'&&r.target){
					if(r.target.parentNode&&/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(r.target.parentNode.nodeName))return;
					r.target._arkOrigText=r.target.nodeValue;
					const v=translateText(r.target.nodeValue);
					if(v!==r.target.nodeValue)r.target.nodeValue=v;
				}else if(r.type==='attributes'&&r.target&&r.target.nodeType===Node.ELEMENT_NODE){
					if(/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(r.target.nodeName))return;
					if(r.target._arkOrigAttrs&&r.attributeName)delete r.target._arkOrigAttrs[r.attributeName];
					translateAttributes(r.target);
				}
			});
		}finally{
			if(translationObserver&&typeof translationObserver.takeRecords==='function'){
				translationObserver.takeRecords();
			}
			_arkTranslatingDom=false;
		}
	});
	translationObserver.observe(document.body,ARK_TRANSLATE_OBSERVER_OPTS);
}

function safe(promise, fallback, timeoutMs) {
	if (!promise || typeof promise.then !== 'function') return Promise.resolve(fallback);
	var timeout = timeoutMs || 12000;
	var timer = null;
	var timeoutPromise = new Promise(function(_, reject) {
		timer = window.setTimeout(function() {
			reject(new Error('Operation timed out'));
		}, timeout);
	});
	return L.resolveDefault(
		Promise.race([promise, timeoutPromise]).finally(function() {
			if (timer) window.clearTimeout(timer);
		}),
		fallback
	);
}

function getDeviceIcon(name) {
	const n = String(name || '').toLowerCase();
	if (n.indexOf('gamer') >= 0 || n.indexOf('playstation') >= 0 || n.indexOf('ps5') >= 0 || n.indexOf('ps4') >= 0 || n.indexOf('xbox') >= 0 || n.indexOf('nintendo') >= 0 || n.indexOf('switch') >= 0 || n.indexOf('game') >= 0) return '🎮';
	if (n.indexOf('tv') >= 0 || n.indexOf('box') >= 0 || n.indexOf('chromecast') >= 0 || n.indexOf('roku') >= 0 || n.indexOf('fire') >= 0 || n.indexOf('smart') >= 0) return '📺';
	if (n.indexOf('pc') >= 0 || n.indexOf('desktop') >= 0 || n.indexOf('computador') >= 0 || n.indexOf('notebook') >= 0 || n.indexOf('macbook') >= 0 || n.indexOf('laptop') >= 0 || n.indexOf('dell') >= 0 || n.indexOf('lenovo') >= 0) return '💻';
	if (n.indexOf('iphone') >= 0 || n.indexOf('ipad') >= 0 || n.indexOf('galaxy') >= 0 || n.indexOf('s23') >= 0 || n.indexOf('celular') >= 0 || n.indexOf('phone') >= 0 || n.indexOf('redmi') >= 0 || n.indexOf('xiaomi') >= 0 || n.indexOf('motorola') >= 0 || n.indexOf('apple') >= 0) return '📱';
	if (n.indexOf('alexa') >= 0 || n.indexOf('echo') >= 0 || n.indexOf('sound') >= 0 || n.indexOf('som') >= 0) return '🔊';
	if (n.indexOf('camera') >= 0 || n.indexOf('câmera') >= 0 || n.indexOf('porteiro') >= 0 || n.indexOf('intelbras') >= 0 || n.indexOf('icomm') >= 0) return '📹';
	if (n.indexOf('lamp') >= 0 || n.indexOf('luz') >= 0 || n.indexOf('apagador') >= 0 || n.indexOf('tomada') >= 0 || n.indexOf('medidor') >= 0) return '💡';
	return '🖥️';
}

function formatRate(bits) {
	bits = Number(bits) || 0;
	if (bits >= 1000000000) return (bits / 1000000000).toFixed(bits >= 10000000000 ? 1 : 2) + ' Gbps';
	if (bits >= 1000000) return (bits / 1000000).toFixed(bits >= 10000000 ? 1 : 2) + ' Mbps';
	if (bits >= 1000) return (bits / 1000).toFixed(1) + ' Kbps';
	return bits.toFixed(0) + ' bps';
}
function kbpsToMbpsInput(kbps) {
	if (kbps == null || String(kbps).trim() === '') return '';
	const value = Number(kbps);
	if (!isFinite(value) || value <= 0) return '0';
	return String(Math.round(value) / 1000);
}
function mbpsToKbps(value) {
	if (value == null || String(value).trim() === '') return '';
	const rate = Number(value);
	if (!isFinite(rate) || rate < 0) return null;
	return String(Math.round(rate * 1000));
}
function formatBytes(bytes) {
	bytes = Number(bytes) || 0;
	const units = [ 'B', 'KB', 'MB', 'GB', 'TB' ]; let unit = 0;
	while (bytes >= 1024 && unit < units.length - 1) { bytes /= 1024; unit++; }
	return bytes.toFixed(unit > 1 ? 1 : 0) + ' ' + units[unit];
}
if (!String.prototype.format) {
	String.prototype.format = function() {
		var args = arguments;
		var i = 0;
		return this.replace(/%[sdh]/g, function() { return args[i++]; });
	};
}
function formatUptime(seconds) {
	seconds = Math.max(0, Number(seconds) || 0);
	const d = Math.floor(seconds / 86400), h = Math.floor((seconds % 86400) / 3600), m = Math.floor((seconds % 3600) / 60);
	return d ? (d + 'd ' + h + 'h ' + m + 'm') : (h ? (h + 'h ' + m + 'm') : (m + 'm'));
}
function text(id, value) { const n = document.getElementById(id); if (n) n.textContent = value == null ? '—' : String(value); }
function setPill(id, state, label) { const n = document.getElementById(id); if (n) { n.className = 'ex-pill ' + state; n.textContent = label; } }

if (typeof window !== 'undefined' && !window._arkTxState) {
	window._arkTxState = {
		activeCount: 0,
		epoch: 0,
		cooldownUntil: 0,
		currentCmd: null,
		startedAt: 0,
		watchdogTimer: null,
		escapeTimer: null,
		reloadPending: false,
		lastBusyToastAt: 0
	};
}

function isMutationLocked() {
	if (typeof window === 'undefined' || !window._arkTxState) return false;
	const st = window._arkTxState;
	if (st.activeCount > 0 && st.startedAt > 0 && (Date.now() - st.startedAt > 45000)) {
		forceReleaseMutationLock('watchdog_safety_cap');
		return false;
	}
	return st.activeCount > 0;
}

function isPollingSuppressed() {
	if (typeof window === 'undefined' || !window._arkTxState) return false;
	const st = window._arkTxState;
	return isMutationLocked() || Date.now() < (st.cooldownUntil || 0) || !!st.reloadPending;
}

function forceReleaseMutationLock(reason) {
	if (typeof window === 'undefined' || !window._arkTxState) return;
	const st = window._arkTxState;
	const now = Date.now();
	st.activeCount = 0;
	st.currentCmd = null;
	st.startedAt = 0;
	st.reloadPending = false;
	// L6A-P1-04: preservar cooldown ativo de mutacao real (nao sobrescrever nem estender)
	if (!st.cooldownUntil || st.cooldownUntil <= now) {
		if (reason && reason !== 'completed' && reason !== 'manual_escape') {
			st.cooldownUntil = now + 800;
		}
	}
	if (st.watchdogTimer) { window.clearTimeout(st.watchdogTimer); st.watchdogTimer = null; }
	if (st.escapeTimer) { window.clearTimeout(st.escapeTimer); st.escapeTimer = null; }
	if (typeof document !== 'undefined' && document.body) {
		document.body.classList.remove('ark-mutation-busy');
		const banner = document.getElementById('ark-tx-banner');
		if (banner) banner.classList.remove('is-visible');
	}
}

function classifyArkMutation(cmd, args) {
	if (String(cmd || '').indexOf('equipe-dashboard-control') === -1) {
		return { readOnly: true };
	}
	const act = String((args && args[0]) || '');
	const sub = String((args && args[1]) || '');
	if (act === 'audit-system' || act === 'ark-doctor') {
		const isFix = Array.isArray(args) && args.slice(1).some(function(a) {
			return /^(--auto|auto|--fix|fix|fix-run|doctor-fix|fix=1)$/.test(String(a || ''));
		});
		if (!isFix) return { readOnly: true };
		return { readOnly: false, estSec: 12, ttlMs: 40000, cooldownMs: 2800, label: _t('Executando operação de sistema (~10–15s)…') };
	}
	if (
		!act ||
		/(-status|-status-.*|-get|-list|-check|-audit|-info|-discover|-fingerprints|-stations|-processes|-logs|-log|-telemetry|-qr|-stage)$/.test(act) ||
		/^(features|fast-targets|doctor-run|card-state-save|starlink-telemetry|autowan-can-convert|autowan-can-convert-wan|speedify-user|led-detect-topology|led-calibrate-curves|update-wan-led|update-led-alert|nat-stun-probe|rpc-disconnect-test)$/.test(act) ||
		/^netwatch-(status|history|export|probe-once)$/.test(act) ||
		/^speedtest-(status|result|start|stop)$/.test(act) ||
		(act === 'ksmbd-disk-action' && (sub === 'format-prepare' || sub === 'benchmark')) ||
		/^(status|get|list|check|scan|discover|audit|info)$/.test(sub)
	) {
		return { readOnly: true };
	}
	if (/^(doctor-fix|fix-run|adblock-install|adblock-uninstall|feature-install|feature-remove|self-update-apply|manual-update-apply|ez-setup-|transmission-install|speedify|reboot-|safe-storage-reboot)/.test(act)) {
		return { readOnly: false, estSec: 12, ttlMs: 40000, cooldownMs: 2800, label: _t('Executando operação de sistema (~10–15s)…') };
	}
	if (/^(wifi|channels|country|wan-|lan-|mwan|autowan-|system-network-mode-|pppoe-|ipv6-|sync-ipv6-firewall|system-hardware-tune)/.test(act) && !/^wifi-(iot-optimize|dfs-optimize|toggle|wps|roaming|txpower)/.test(act)) {
		return { readOnly: false, estSec: 6, ttlMs: 24000, cooldownMs: 2200, label: _t('Sincronizando rádio / interfaces de rede (~5–8s)…') };
	}
	if (/^(sqm-|speedtest-apply|asu-check-toggle|irqbalance-|dns-turbo|adblock|zram-|dmz|upnp-|nat-fullcone-|network-capacity|profile|zerotier|wireguard|ntp-|time-|clock-|wifi-)/.test(act)) {
		return { readOnly: false, estSec: 4, ttlMs: 18000, cooldownMs: 1800, label: _t('Aplicando regras e reiniciando serviço (~3–5s)…') };
	}
	return { readOnly: false, estSec: 2, ttlMs: 12000, cooldownMs: 1200, label: _t('Aplicando configuração (~1–2s)…') };
}

function ensureArkTxBanner(profile) {
	if (typeof document === 'undefined' || !document.body || typeof document.createElement !== 'function') return;
	if (!document.getElementById('ark-tx-style') && document.head && typeof document.head.appendChild === 'function') {
		const styleEl = document.createElement('style');
		styleEl.id = 'ark-tx-style';
		styleEl.textContent =
			'.ark-tx-banner{position:fixed;top:50%;left:50%;transform:translate(-50%,-50%) scale(0.92);z-index:2147483640;min-width:280px;width:min(480px,calc(100vw - 28px));box-sizing:border-box;background:rgba(15,23,42,0.96);border:1px solid rgba(56,189,248,0.5);border-radius:16px;box-shadow:0 24px 64px rgba(0,0,0,0.75),0 0 0 1px rgba(56,189,248,0.2);padding:18px 22px;color:#f8fafc;opacity:0;pointer-events:none;transition:opacity .24s cubic-bezier(0.16,1,0.3,1),transform .24s cubic-bezier(0.16,1,0.3,1);backdrop-filter:blur(16px);-webkit-backdrop-filter:blur(16px);}' +
			'.ark-tx-banner.is-visible{opacity:1;transform:translate(-50%,-50%) scale(1);pointer-events:auto;}' +
			'.ark-tx-banner-row{display:flex;align-items:center;gap:14px;justify-content:space-between;}' +
			'.ark-tx-spinner{width:22px;height:22px;border:2.5px solid rgba(56,189,248,0.22);border-top-color:#38bdf8;border-radius:50%;animation:arkTxSpin .75s linear infinite;flex:0 0 auto;}' +
			'@keyframes arkTxSpin{to{transform:rotate(360deg);}}' +
			'.ark-tx-copy{flex:1 1 auto;min-width:0;}' +
			'.ark-tx-title{font-size:13.5px;font-weight:700;color:#f0f9ff;line-height:1.3;letter-spacing:-0.01em;}' +
			'.ark-tx-sub{font-size:11.5px;color:#94a3b8;margin-top:3px;line-height:1.35;}' +
			'.ark-tx-unlock-btn{background:rgba(245,158,11,0.18);border:1px solid rgba(245,158,11,0.5);color:#fbbf24;border-radius:8px;padding:4px 10px;font-size:11.5px;font-weight:700;cursor:pointer;flex:0 0 auto;transition:background .15s ease;}' +
			'.ark-tx-unlock-btn:hover{background:rgba(245,158,11,0.3);}' +
			'.ark-tx-track{height:4px;background:rgba(148,163,184,0.18);border-radius:4px;overflow:hidden;margin-top:12px;}' +
			'.ark-tx-bar{height:100%;width:10%;background:linear-gradient(90deg,#38bdf8,#10b981);border-radius:4px;}' +
			'body.ark-mutation-busy::after{content:"";position:fixed;inset:0;background:rgba(0,0,0,0.38);backdrop-filter:blur(2px);-webkit-backdrop-filter:blur(2px);z-index:2147483630;pointer-events:none;animation:arkTxFadeIn .2s ease forwards;}' +
			'@keyframes arkTxFadeIn{from{opacity:0;}to{opacity:1;}}' +
			'body.ark-mutation-busy .cbi-button:not(#ark-tx-unlock-btn),body.ark-mutation-busy .ex-mini-button:not(#ark-tx-unlock-btn),body.ark-mutation-busy .ex-hero-feature-button,body.ark-mutation-busy .ex-switch{opacity:0.68;cursor:wait;}';
		document.head.appendChild(styleEl);
	}
	let banner = document.getElementById('ark-tx-banner');
	if (!banner) {
		banner = E('div', { id: 'ark-tx-banner', class: 'ark-tx-banner', role: 'status', 'aria-live': 'polite' }, [
			E('div', { class: 'ark-tx-banner-row' }, [
				E('span', { class: 'ark-tx-spinner' }),
				E('div', { class: 'ark-tx-copy' }, [
					E('div', { id: 'ark-tx-title', class: 'ark-tx-title' }, [_t('Aplicando alterações…')]),
					E('div', { id: 'ark-tx-eta', class: 'ark-tx-sub' }, [_t('Aguarde concluir para evitar conflitos')])
				]),
				E('button', {
					type: 'button',
					id: 'ark-tx-unlock-btn',
					class: 'ark-tx-unlock-btn',
					style: 'display:none;',
					click: function(ev) {
						if (ev && ev.stopPropagation) ev.stopPropagation();
						forceReleaseMutationLock('manual_escape');
						if (typeof ui !== 'undefined' && ui.addNotification) {
							ui.addNotification(null, E('p', {}, [_t('Interface destravada manualmente.')]), 'info');
						}
					}
				}, [_t('Destravar')])
			]),
			E('div', { class: 'ark-tx-track' }, [
				E('div', { id: 'ark-tx-bar', class: 'ark-tx-bar' })
			])
		]);
		document.body.appendChild(banner);
	}
	const titleEl = document.getElementById('ark-tx-title');
	const etaEl = document.getElementById('ark-tx-eta');
	const barEl = document.getElementById('ark-tx-bar');
	const unlockBtn = document.getElementById('ark-tx-unlock-btn');
	if (titleEl) titleEl.textContent = (profile && profile.label) ? _t(profile.label) : _t('Aplicando alterações…');
	if (etaEl) etaEl.textContent = _t('Tempo estimado: ~%ss • Outras ações bloqueadas até concluir').replace('%s', String((profile && profile.estSec) || 3));
	if (unlockBtn) unlockBtn.style.display = 'none';
	if (barEl && barEl.style) {
		barEl.style.transition = 'none';
		barEl.style.width = '10%';
		if (typeof window !== 'undefined' && window.setTimeout) {
			window.setTimeout(function() {
				if (barEl && barEl.style) {
					barEl.style.transition = 'width ' + (((profile && profile.estSec) || 3) * 1000) + 'ms cubic-bezier(0.22, 1, 0.36, 1)';
					barEl.style.width = '92%';
				}
			}, 30);
		}
	}
	if (banner.classList) banner.classList.add('is-visible');
	if (document.body.classList) document.body.classList.add('ark-mutation-busy');
}

function installArkTransactionCoordinator() {
	if (typeof window === 'undefined') return;
	const stInit = window._arkTxState;
	if (stInit && typeof stInit.modalSeq !== 'number') {
		stInit.modalSeq = 0;
		stInit.modalOpen = false;
		stInit.staleModalCallbackDepth = 0;
	}
	const uiObj = (typeof ui !== 'undefined' && ui) || (window.L && window.L.ui) || window.ui;
	if (uiObj && typeof uiObj.showModal === 'function' && !uiObj._arkModalSeqWrapped) {
		uiObj._arkModalSeqWrapped = true;
		const origShowModal = uiObj.showModal;
		const origHideModal = uiObj.hideModal;
		uiObj.showModal = function() {
			const st = window._arkTxState;
			if (st && st.staleModalCallbackDepth > 0) {
				return null;
			}
			if (st) {
				st.modalOpen = true;
				st.modalSeq = (st.modalSeq || 0) + 1;
			}
			return origShowModal.apply(this, arguments);
		};
		if (typeof origHideModal === 'function') {
			uiObj.hideModal = function() {
				const st = window._arkTxState;
				if (st) {
					st.modalOpen = false;
					st.modalSeq = (st.modalSeq || 0) + 1;
					st.staleModalCallbackDepth = 0;
				}
				return origHideModal.apply(this, arguments);
			};
		}
	}
	if (typeof fs !== 'undefined' && fs && typeof fs.exec === 'function' && !fs._arkTxWrapped) {
		const origExec = fs.exec;
		fs._arkTxWrapped = true;
		fs.exec = function(cmd, args) {
			const profile = classifyArkMutation(cmd, args);
			const st = window._arkTxState;
			if (profile.readOnly) {
				return origExec.apply(this, arguments);
			}
			const now = Date.now();
			const actName = String((args && args[0]) || 'config');
			if (isMutationLocked() && ((now - st.startedAt > 120) || (st.currentCmd && st.currentCmd === actName))) {
				if (now - (st.lastBusyToastAt || 0) > 1500 && typeof ui !== 'undefined' && ui.addNotification) {
					st.lastBusyToastAt = now;
					ui.addNotification(null, E('p', {}, [_t('⏳ Aguarde a operação atual concluir antes de enviar outra alteração.')]), 'warning');
				}
				return Promise.reject(new Error(_t('Operação em andamento. Aguarde concluir.')));
			}
			const hasContains = typeof document !== 'undefined' && document.body && document.body.classList && typeof document.body.classList.contains === 'function';
			const bodyHasModal = hasContains && document.body.classList.contains('modal-overlay-active');
			const startModalOpen = !!((st && st.modalOpen) || bodyHasModal);
			const startModalSeq = (st && st.modalSeq) || 0;
			if (st.activeCount === 0) {
				st.startedAt = now;
				st.currentCmd = actName;
				ensureArkTxBanner(profile);
				if (st.escapeTimer) window.clearTimeout(st.escapeTimer);
				st.escapeTimer = window.setTimeout(function() {
					const unlockBtn = typeof document !== 'undefined' && document.getElementById('ark-tx-unlock-btn');
					if (unlockBtn && (isMutationLocked() || st.reloadPending)) unlockBtn.style.display = 'inline-block';
				}, Math.max(6000, profile.estSec * 1500));
			}
			st.activeCount++;
			st.epoch++;
			if (st.watchdogTimer) window.clearTimeout(st.watchdogTimer);
			st.watchdogTimer = window.setTimeout(function() {
				forceReleaseMutationLock('watchdog_ttl');
			}, profile.ttlMs || 25000);

			const finalize = function() {
				st.activeCount = Math.max(0, st.activeCount - 1);
				st.epoch++;
				st.cooldownUntil = Math.max(st.cooldownUntil || 0, Date.now() + (profile.cooldownMs || 1500));
				if (st.activeCount === 0 && !st.reloadPending) {
					if (st.watchdogTimer) { window.clearTimeout(st.watchdogTimer); st.watchdogTimer = null; }
					if (st.escapeTimer) { window.clearTimeout(st.escapeTimer); st.escapeTimer = null; }
					const barEl = typeof document !== 'undefined' && document.getElementById('ark-tx-bar');
					if (barEl && barEl.style) {
						barEl.style.transition = 'width 180ms ease';
						barEl.style.width = '100%';
					}
					window.setTimeout(function() {
						if (!isMutationLocked() && !st.reloadPending) {
							forceReleaseMutationLock('completed');
						}
					}, 220);
				}
			};
			const markIfModalStale = function() {
				const nowBodyModal = hasContains ? document.body.classList.contains('modal-overlay-active') : !!(st && st.modalOpen);
				if (startModalOpen && st && (!nowBodyModal || !st.modalOpen || st.modalSeq !== startModalSeq)) {
					st.staleModalCallbackDepth = (st.staleModalCallbackDepth || 0) + 1;
					if (typeof window !== 'undefined' && window.setTimeout) {
						window.setTimeout(function() {
							st.staleModalCallbackDepth = Math.max(0, (st.staleModalCallbackDepth || 1) - 1);
						}, 0);
					}
				}
			};

			return origExec.apply(this, arguments).then(
				function(res) { finalize(); markIfModalStale(); return res; },
				function(err) { finalize(); markIfModalStale(); throw err; }
			);
		};
	}

	if (typeof document !== 'undefined' && typeof document.addEventListener === 'function' && !window._arkDomGuardInstalled) {
		window._arkDomGuardInstalled = true;
		const guardHandler = function(ev) {
			const st = window._arkTxState;
			const t = ev && ev.target;
			if (!t || typeof t.closest !== 'function') return;
			const interactive = t.closest('button, input[type="checkbox"], input[type="radio"], .cbi-button, .ex-mini-button, .ex-switch');
			if (!isMutationLocked()) {
				if (st && ev.type === 'click' && interactive) {
					st.lastGuardEl = interactive;
				}
				return;
			}
			const isSameBtnRepeat = !!(interactive && ev.type === 'click' && st && st.lastGuardEl === interactive && t.type !== 'checkbox' && t.type !== 'radio');
			if (!st || (!isSameBtnRepeat && (Date.now() - st.startedAt <= 120))) return;
			if (t.closest('#ark-tx-banner, .ex-toast-close, .ex-accordion-toggle-btn, .cbi-button-neutral, .ex-doctor-tab-btn, #ark-emulator-bar, .ex-v2-sidebar, .ex-v2-nav-btn, .ex-v2-quick-pill, .ex-v2-modules-wrap, .modal, #modal_overlay, [role="dialog"], .cbi-modal, .ark-modal-backdrop')) return;
			if (interactive) {
				if (ev.type === 'change' && (t.type === 'checkbox' || t.type === 'radio')) {
					t.checked = !t.checked;
				}
				if (ev.preventDefault) ev.preventDefault();
				if (ev.stopPropagation) ev.stopPropagation();
				const now = Date.now();
				if (now - (st.lastBusyToastAt || 0) > 1500 && typeof ui !== 'undefined' && ui.addNotification) {
					st.lastBusyToastAt = now;
					ui.addNotification(null, E('p', {}, [_t('⏳ Uma configuração está sendo aplicada no roteador. Aguarde concluir para evitar conflitos.')]), 'warning');
				}
			}
		};
		document.addEventListener('click', guardHandler, true);
		document.addEventListener('change', guardHandler, true);
	}
}

function reloadSoon(message, delay, uncertain, structural) {
	ui.addNotification(null, E('p', {}, [ _t('Sincronizando o painel com o roteador…') ]), 'info');
	const st = (typeof window !== 'undefined' && window._arkTxState) || null;
	const waitMs = delay || 800;
	const syncDeadline = Date.now() + Math.max(25000, waitMs + 22000);
	if (st) {
		st.reloadPending = true;
		st.cooldownUntil = Date.now() + waitMs + 5000;
		ensureArkTxBanner({ estSec: Math.max(2, Math.ceil(waitMs / 1000) + 1), label: _t('Sincronizando painel com o roteador…') });
		if (st.escapeTimer) window.clearTimeout(st.escapeTimer);
		st.escapeTimer = window.setTimeout(function() {
			const unlockBtn = typeof document !== 'undefined' && document.getElementById('ark-tx-unlock-btn');
			if (unlockBtn && (st.reloadPending || isMutationLocked())) unlockBtn.style.display = 'inline-block';
		}, Math.min(15000, Math.max(6000, waitMs + 5000)));
		if (st.watchdogTimer) window.clearTimeout(st.watchdogTimer);
		st.watchdogTimer = window.setTimeout(function() {
			if (st.reloadPending) {
				forceReleaseMutationLock('hot_sync_timeout');
				ui.addNotification(null, E('p', {}, [_t('Não foi possível confirmar o estado no roteador. Verifique a conexão antes de repetir a ação.')]), 'warning');
			}
		}, Math.max(26000, waitMs + 23000));
	}
	window.setTimeout(function() {
		if (st && !st.reloadPending) return;
		if (structural) {
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			forceReleaseMutationLock('structural_reload');
			window.location.reload();
			return;
		}
		// Se a instância ativa do painel suportar Hot State Refresh, sincroniza sem piscar a tela nem cair em ERR_CONNECTION_REFUSED
		if (typeof window !== 'undefined' && window._arkViewInstance && typeof window._arkViewInstance.triggerImmediateRefresh === 'function') {
			let attempts = 0;
			const tryHotSync = function() {
				if (st && !st.reloadPending) return;
				attempts++;
				Promise.resolve(window._arkViewInstance.triggerImmediateRefresh(null, 'info', true, true))
					.then(function(synced) {
						if (st && !st.reloadPending) return;
						if (synced !== true) throw new Error(_t('Estado ainda não confirmado'));
						forceReleaseMutationLock('hot_sync_ok');
						ui.addNotification(null, E('p', {}, [uncertain ? _t('Painel sincronizado. Confira o estado antes de repetir a ação.') : (message ? _t(message) : _t('Painel atualizado com sucesso.'))]), 'info');
					})
					.catch(function() {
						if (st && !st.reloadPending) return;
						if (attempts < 5 && Date.now() < syncDeadline) {
							window.setTimeout(tryHotSync, 800);
						} else {
							forceReleaseMutationLock('hot_sync_fallback');
							ui.addNotification(null, E('p', {}, [_t('Não foi possível confirmar o estado no roteador. Verifique a conexão antes de repetir a ação.')]), 'warning');
						}
					});
			};
			tryHotSync();
			return;
		}
		try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
		forceReleaseMutationLock('hard_reload');
		window.location.reload();
	}, waitMs);
}
function isExpectedApplyDisconnect(e) { return /xhr|timeout|timed out|network|failed to fetch|request/i.test(String((e && e.message) || e || '')); }
function reloadAfterExpectedDisconnect(e, message, delay) {
	if (!isExpectedApplyDisconnect(e)) return false;
	try { ui.hideModal(); } catch (err) {}
	reloadSoon(null, delay || 1500, true);
	return true;
}
function closeModal(ev) {
	if (ev && ev.preventDefault) ev.preventDefault();
	if (ev && ev.stopPropagation) ev.stopPropagation();
	if (typeof window !== 'undefined' && window._arkTxState) {
		window._arkTxState.modalOpen = false;
		window._arkTxState.modalSeq = (window._arkTxState.modalSeq || 0) + 1;
		window._arkTxState.staleModalCallbackDepth = 0;
	}
	try { ui.hideModal(); } catch (e) {}
	document.body.classList.remove('modal-open');
	document.body.classList.remove('modal-overlay-active');
	if (window.ArkTheme && typeof window.ArkTheme.restoreScroll === 'function') {
		window.ArkTheme.restoreScroll();
	}
}
function redirectToRouter(ip, message, delay) {
	const path = window.location.pathname || '/cgi-bin/luci/admin/equipe-dashboard';
	ui.addNotification(null, E('p', {}, [ message ? _t(message) : _t('Abrindo novo endereço: %s').replace('%s', ip) ]));
	window.setTimeout(function() { window.location.href = window.location.protocol + '//' + ip + path; }, delay || 1000);
}

function checkControlResult(res, fallbackErrorMsg) {
	if (!res) {
		throw new Error(fallbackErrorMsg ? _t(fallbackErrorMsg) : _t('Falha na comunicação com o roteador.'));
	}
	if (typeof res.code === 'number' && res.code !== 0) {
		const detail = (res.stderr && res.stderr.trim()) || (res.stdout && res.stdout.trim()) || _t('Código de saída %s').replace('%s', String(res.code));
		throw new Error((fallbackErrorMsg ? _t(fallbackErrorMsg) + ': ' : '') + _t(detail));
	}
	if (typeof res.stdout === 'string') {
		const trimmed = res.stdout.trim();
		if (trimmed) {
			let jsonCandidate = null;
			if (trimmed.charAt(0) === '{') {
				jsonCandidate = trimmed;
			} else {
				const lines = trimmed.split(/\r?\n/);
				for (let i = lines.length - 1; i >= 0; i--) {
					if (lines[i].trim().charAt(0) === '{') {
						jsonCandidate = lines.slice(i).join('\n').trim();
						break;
					}
				}
				if (jsonCandidate === null) {
					const objIdx = trimmed.lastIndexOf('{"');
					if (objIdx >= 0) jsonCandidate = trimmed.slice(objIdx);
				}
			}
			if (jsonCandidate !== null) {
				let parsed = null;
				try {
					parsed = JSON.parse(jsonCandidate);
				} catch (e) {
					throw new Error((fallbackErrorMsg ? _t(fallbackErrorMsg) + ': ' : '') + _t('Resposta JSON inválida do roteador.'));
				}
				if (parsed && (parsed.ok === false || parsed.status === 'error' || parsed.error)) {
					throw new Error(_t(parsed.error || parsed.message || fallbackErrorMsg || 'Erro retornado pelo roteador.'));
				}
			}
		}
	}
	return res;
}

installArkTransactionCoordinator();

if (typeof window !== 'undefined') {
	window.translateText = translateText;
	window.arkTranslateBackendText = arkTranslateBackendText;
	window.translateTree = translateTree;
	window.restoreOriginalTree = restoreOriginalTree;
	window.enableTranslation = enableTranslation;
	window.isMutationLocked = isMutationLocked;
	window.isPollingSuppressed = isPollingSuppressed;
	window.forceReleaseMutationLock = forceReleaseMutationLock;
	window.installArkTransactionCoordinator = installArkTransactionCoordinator;
	window.checkControlResult = checkControlResult;
}

