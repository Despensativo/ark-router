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
	if (typeof dashboardLanguage === 'undefined' || dashboardLanguage === 'pt-br' || !s) return s;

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

	if (dashboardLanguage === 'en') {
		const dict = (typeof EN !== 'undefined' && EN) ? EN : null;
		if (dict) {
			let hit;
			if ((hit = _arkDictLookup(dict, s))) return hit;
			if ((hit = _arkDictLookup(dict, trimmed))) return lead + hit + trail;
			if ((hit = _arkDictLookup(dict, normTrimmed))) return lead + hit + trail;
			if (iconPrefix && (hit = _arkDictLookup(dict, coreText))) return lead + iconPrefix + hit + trail;
			if (iconPrefix && (hit = _arkDictLookup(dict, normCore))) return lead + iconPrefix + hit + trail;
		}
		let t = coreText;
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
			.replace(/Recolher\s*[▴▲^]?/g, 'Collapse ▴')
			.replace(/Expandir\s*[▾▼v]?/g, 'Expand ▾')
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
			.replace(/^Configuração vulnerável a quedas no Galaxy S24 e IoT em repouso:(.+)\.$/, 'Configuration prone to disconnects on Galaxy S24 and sleeping IoT devices:$1.')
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
			.replace(/^Transporte TCP padrao do sistema operacional \(Algoritmo: (.+)\)\.$/, 'Default OS TCP transport (Algorithm: $1).');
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
		}
		let t = coreText;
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
			.replace(/Recolher\s*[▴▲^]?/g, 'Colapsar ▴')
			.replace(/Expandir\s*[▾▼v]?/g, 'Expandir ▾')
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
			.replace(/^Configuração vulnerável a quedas no Galaxy S24 e IoT em repouso:(.+)\.$/, 'Configuración vulnerable a desconexiones en Galaxy S24 e IoT en reposo:$1.')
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
			.replace(/^Transporte TCP padrao do sistema operacional \(Algoritmo: (.+)\)\.$/, 'Transporte TCP estándar del sistema operativo (Algoritmo: $1).');
		return t !== coreText ? (lead + iconPrefix + t + trail) : s;
	}
	return s;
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
	if(el.hasAttribute('title')){
		const orig=el.getAttribute('title'), t=translateText(orig);
		if(t!==orig)el.setAttribute('title',t);
	}
	if(el.hasAttribute('placeholder')){
		const orig=el.getAttribute('placeholder'), p=translateText(orig);
		if(p!==orig)el.setAttribute('placeholder',p);
	}
	if(el.hasAttribute('aria-label')){
		const orig=el.getAttribute('aria-label'), a=translateText(orig);
		if(a!==orig)el.setAttribute('aria-label',a);
	}
	if(/^OPTGROUP$/i.test(el.tagName||'')&&el.hasAttribute('label')){
		const orig=el.getAttribute('label'), lbl=translateText(orig);
		if(lbl!==orig)el.setAttribute('label',lbl);
	}
	if(el.tagName === 'INPUT' && /^(button|submit|reset)$/i.test(el.type) && el.value){
		const v=translateText(el.value);
		if(v!==el.value)el.value=v;
	}
}
function translateTree(root){
	if(typeof dashboardLanguage==='undefined'||dashboardLanguage==='pt-br'||!root)return;
	const ownGuard=!_arkTranslatingDom;
	if(ownGuard)_arkTranslatingDom=true;
	try{
		if(root.nodeType===Node.TEXT_NODE){
			if(!root.parentNode||!/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(root.parentNode.nodeName)){
				const v=translateText(root.nodeValue);
				if(v!==root.nodeValue)root.nodeValue=v;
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
			const v=translateText(n.nodeValue);
			if(v!==n.nodeValue)n.nodeValue=v;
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
					const v=translateText(r.target.nodeValue);
					if(v!==r.target.nodeValue)r.target.nodeValue=v;
				}else if(r.type==='attributes'&&r.target&&r.target.nodeType===Node.ELEMENT_NODE){
					if(/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(r.target.nodeName))return;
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
		/^(features|fast-targets|doctor-run|card-state-save|starlink-telemetry|autowan-can-convert|autowan-can-convert-wan|speedify-user|led-detect-topology|led-calibrate-curves|update-wan-led|update-led-alert|nat-stun-probe)$/.test(act) ||
		/^netwatch-(status|history|export|probe-once|start|stop|clear|config-set|flush)$/.test(act) ||
		/^speedtest-(status|result|start|stop)$/.test(act) ||
		(act === 'ksmbd-disk-action' && sub === 'format-prepare') ||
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
				const hasContains = typeof document !== 'undefined' && document.body && document.body.classList && typeof document.body.classList.contains === 'function';
				const bodyHasModal = hasContains && document.body.classList.contains('modal-overlay-active');
				const startModalOpen = !!((st && st.modalOpen) || bodyHasModal);
				const startModalSeq = (st && st.modalSeq) || 0;
				return origExec.apply(this, arguments).then(function(res) {
					const nowBodyModal = hasContains ? document.body.classList.contains('modal-overlay-active') : !!(st && st.modalOpen);
					if (startModalOpen && st && (!nowBodyModal || !st.modalOpen || st.modalSeq !== startModalSeq)) {
						st.staleModalCallbackDepth = (st.staleModalCallbackDepth || 0) + 1;
						if (typeof window !== 'undefined' && window.setTimeout) {
							window.setTimeout(function() {
								st.staleModalCallbackDepth = Math.max(0, (st.staleModalCallbackDepth || 1) - 1);
							}, 0);
						}
					}
					return res;
				});
			}
			const now = Date.now();
			if (isMutationLocked() && (now - st.startedAt > 120)) {
				if (now - (st.lastBusyToastAt || 0) > 1500 && typeof ui !== 'undefined' && ui.addNotification) {
					st.lastBusyToastAt = now;
					ui.addNotification(null, E('p', {}, [_t('⏳ Aguarde a operação atual concluir antes de enviar outra alteração.')]), 'warning');
				}
				return Promise.reject(new Error(_t('Operação em andamento. Aguarde concluir.')));
			}
			if (st.activeCount === 0) {
				st.startedAt = now;
				st.currentCmd = String((args && args[0]) || 'config');
				ensureArkTxBanner(profile);
				if (st.escapeTimer) window.clearTimeout(st.escapeTimer);
				st.escapeTimer = window.setTimeout(function() {
					const unlockBtn = typeof document !== 'undefined' && document.getElementById('ark-tx-unlock-btn');
					if (unlockBtn && isMutationLocked()) unlockBtn.style.display = 'inline-block';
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

			return origExec.apply(this, arguments).then(
				function(res) { finalize(); return res; },
				function(err) { finalize(); throw err; }
			);
		};
	}

	if (typeof document !== 'undefined' && typeof document.addEventListener === 'function' && !window._arkDomGuardInstalled) {
		window._arkDomGuardInstalled = true;
		const guardHandler = function(ev) {
			if (!isMutationLocked()) return;
			const st = window._arkTxState;
			if (!st || (Date.now() - st.startedAt <= 120)) return;
			const t = ev && ev.target;
			if (!t || typeof t.closest !== 'function') return;
			if (t.closest('#ark-tx-banner, .ex-toast-close, .ex-accordion-toggle-btn, .cbi-button-neutral, .ex-doctor-tab-btn, #ark-emulator-bar, .ex-v2-sidebar, .ex-v2-nav-btn, .ex-v2-quick-pill, .ex-v2-modules-wrap, .modal, #modal_overlay, [role="dialog"], .cbi-modal, .ark-modal-backdrop')) return;
			const interactive = t.closest('button, input[type="checkbox"], input[type="radio"], .cbi-button, .ex-mini-button, .ex-switch');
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
	if (st) {
		st.reloadPending = true;
		st.cooldownUntil = Date.now() + waitMs + 5000;
		ensureArkTxBanner({ estSec: Math.max(2, Math.ceil(waitMs / 1000) + 1), label: _t('Sincronizando painel com o roteador…') });
	}
	window.setTimeout(function() {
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
				attempts++;
				Promise.resolve(window._arkViewInstance.triggerImmediateRefresh(null, 'info', true, true))
					.then(function(synced) {
						if (synced !== true) throw new Error(_t('Estado ainda não confirmado'));
						forceReleaseMutationLock('hot_sync_ok');
						ui.addNotification(null, E('p', {}, [uncertain ? _t('Painel sincronizado. Confira o estado antes de repetir a ação.') : (message ? _t(message) : _t('Painel atualizado com sucesso.'))]), 'info');
					})
					.catch(function() {
						if (attempts < 5) {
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
	if (typeof res.stdout === 'string' && res.stdout.trim().charAt(0) === '{') {
		let parsed = null;
		try {
			parsed = JSON.parse(res.stdout.trim());
		} catch (e) {
			parsed = null;
		}
		if (parsed && (parsed.ok === false || parsed.status === 'error' || parsed.error)) {
			throw new Error(_t(parsed.error || parsed.message || fallbackErrorMsg || 'Erro retornado pelo roteador.'));
		}
	}
	return res;
}

installArkTransactionCoordinator();

if (typeof window !== 'undefined') {
	window.translateText = translateText;
	window.translateTree = translateTree;
	window.enableTranslation = enableTranslation;
	window.isMutationLocked = isMutationLocked;
	window.isPollingSuppressed = isPollingSuppressed;
	window.forceReleaseMutationLock = forceReleaseMutationLock;
	window.installArkTransactionCoordinator = installArkTransactionCoordinator;
	window.checkControlResult = checkControlResult;
}

