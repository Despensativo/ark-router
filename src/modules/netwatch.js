// /src/modules/netwatch.js - ARK Router Monitor Contínuo 1s ICMP/UDP, Jitter & Quedas
const netwatchMethods = {
	_netwatchParseTargets: function(raw) {
		if (!raw) return [
			{ host: '1.1.1.1', label: 'Cloudflare', proto: 'both', port: 53 },
			{ host: '8.8.8.8', label: 'Google DNS', proto: 'both', port: 53 }
		];
		return String(raw).split(';').filter(Boolean).map(function(entry) {
			const p = entry.split('|');
			return {
				host: (p[0] || '').trim(),
				label: (p[1] || p[0] || '').trim(),
				proto: (p[2] || 'both').trim(),
				port: Number(p[3] || 53) || 53
			};
		}).filter(function(t) { return !!t.host; });
	},
	_netwatchSerializeTargets: function(list) {
		return (list || []).map(function(t) {
			return [
				String(t.host || '').trim(),
				String(t.label || t.host || '').replace(/[|;\\\r\n"]/g, ' ').trim(),
				String(t.proto || 'both').trim(),
				String(Number(t.port) || 53)
			].join('|');
		}).join(';');
	},
	_netwatchFmtSec: function(sec) {
		const s = Math.max(0, Math.round(Number(sec) || 0));
		if (s < 60) return s + 's';
		if (s < 3600) {
			const m = Math.floor(s / 60), r = s % 60;
			return r ? (m + 'm ' + r + 's') : (m + 'm');
		}
		const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60);
		return m ? (h + 'h ' + m + 'm') : (h + 'h');
	},
	_netwatchVerdictMeta: function(code, totalIncidents, running) {
		const _t = (typeof window !== 'undefined' && typeof window._t === 'function')
			? window._t
			: (typeof globalThis !== 'undefined' && typeof globalThis._t === 'function' ? globalThis._t : function(s) { return s; });
		const map = {
			'LOCAL_LINK_FLAP': { cls: 'danger', icon: '🔌', badge: _t('FALHA FÍSICA') },
			'PPPOE_SESSION_RESET': { cls: 'danger', icon: '🔄', badge: _t('QUEDA SESSÃO') },
			'ONT_GATEWAY_DOWN': { cls: 'danger', icon: '📡', badge: _t('FALHA ONT/MODEM') },
			'ISP_OUTAGE': { cls: 'danger', icon: '🔴', badge: _t('QUEDA OPERADORA') },
			'UDP_THROTTLE_CGNAT': { cls: 'warn', icon: '🟠', badge: _t('GARGALO UDP') },
			'LOCAL_BUFFERBLOAT': { cls: 'warn', icon: '🔵', badge: _t('SATURAÇÃO LOCAL') },
			'ROUTE_SHIFT': { cls: 'warn', icon: '🔀', badge: _t('DESVIO DE ROTA') },
			'TARGET_ONLY': { cls: 'warn', icon: '🟡', badge: _t('FALHA NO SERVIDOR') },
			'DEGRADED': { cls: 'warn', icon: '⚠️', badge: _t('INSTABILIDADE') },
			'HEALTHY': { cls: 'ok', icon: '🟢', badge: running ? _t('MONITORANDO 1s') : _t('ESTÁVEL') },
			'IDLE': { cls: 'idle', icon: '⏸️', badge: _t('PRONTO') }
		};
		const meta = map[code] || map.IDLE;
		if (code === 'HEALTHY' && Number(totalIncidents) > 0 && !running) {
			return { cls: 'warn', icon: '📊', badge: (totalIncidents === 1 ? _t('%s EVENTO') : _t('%s EVENTOS')).replace('%s', totalIncidents) };
		}
		return meta;
	},
	_netwatchComputeAppProfiles: function(targets) {
		const _t = (typeof window !== 'undefined' && typeof window._t === 'function')
			? window._t
			: (typeof globalThis !== 'undefined' && typeof globalThis._t === 'function' ? globalThis._t : function(s) { return s; });
		const externals = (targets || []).filter(function(t) { return !t.is_gateway; });
		const ref = externals.length ? externals : (targets || []);
		const metrics = ref.map(function(t) {
			const hasRecent = (t.recent_samples !== undefined && Number(t.recent_samples) > 0);
			const rSamples = hasRecent ? (Number(t.recent_samples) || 0) : (Number(t.samples) || 0);
			const loss = hasRecent ? (Number(t.recent_loss_pct) || 0) : Math.max(Number(t.icmp_loss_pct) || 0, Number(t.udp_loss_pct) || 0);
			const drops = hasRecent ? (Number(t.recent_drops) || 0) : Math.round((loss * rSamples) / 100);
			const streak = (t.streak !== undefined) ? (Number(t.streak) || 0) : (t.state === 'down' ? 1 : 0);
			const icmpLat = Number(t.icmp_ms) || 0;
			const udpLat = Number(t.udp_ms) || 0;
			return {
				t: t,
				rSamples: rSamples,
				loss: loss,
				drops: drops,
				streak: streak,
				rtLat: Math.max(icmpLat, udpLat),
				tcpLat: icmpLat > 0 ? icmpLat : udpLat,
				jit: Number(t.jitter_ms) || 0
			};
		});
		const maxSamples = metrics.reduce(function(acc, m) { return Math.max(acc, m.rSamples); }, 0);
		const allDownStreak = metrics.length > 0 && metrics.every(function(m) {
			return m.streak >= 3 || (m.t.state === 'down' && m.rSamples >= 3);
		});
		if (!metrics.length || (maxSamples < 5 && !allDownStreak)) {
			return [
				{ id: 'gaming', label: _t('🎮 Jogos'), cls: 'standby', state: _t('Aguardando') },
				{ id: 'calls', label: _t('🎙️ Chamadas'), cls: 'standby', state: _t('Aguardando') },
				{ id: 'stream', label: _t('📺 Streaming'), cls: 'standby', state: _t('Aguardando') }
			];
		}

		function aggPool(pool) {
			if (!pool.length) {
				return { samples: 0, loss: 0, drops: 0, activeStreak: 0, maxStreak: 0, rtLat: 0, tcpLat: 0, jit: 0 };
			}
			let sumLoss = 0, sumDrops = 0, minStreak = Infinity, maxStreak = 0, maxJit = 0, samples = 0;
			let sumRt = 0, cntRt = 0, sumTcp = 0, cntTcp = 0;
			pool.forEach(function(m) {
				if (m.rSamples > samples) samples = m.rSamples;
				sumLoss += m.loss;
				sumDrops += m.drops;
				if (m.streak < minStreak) minStreak = m.streak;
				if (m.streak > maxStreak) maxStreak = m.streak;
				if (m.jit > maxJit) maxJit = m.jit;
				if (m.rtLat > 0) { sumRt += m.rtLat; cntRt += 1; }
				if (m.tcpLat > 0) { sumTcp += m.tcpLat; cntTcp += 1; }
			});
			return {
				samples: samples,
				loss: sumLoss / pool.length,
				drops: pool.length > 1 ? Math.ceil(sumDrops / pool.length) : sumDrops,
				activeStreak: minStreak === Infinity ? 0 : minStreak,
				maxStreak: maxStreak,
				rtLat: cntRt > 0 ? (sumRt / cntRt) : 0,
				tcpLat: cntTcp > 0 ? (sumTcp / cntTcp) : 0,
				jit: maxJit
			};
		}

		function canGoRed(m, minDrops, minLoss, minStreak, maxJit, maxLat, latVal) {
			if (m.activeStreak >= minStreak) return true;
			if (m.samples >= 10 && m.drops >= minDrops && m.loss >= minLoss) return true;
			if (m.samples >= 5 && ((maxJit > 0 && m.jit > maxJit) || latVal > maxLat)) return true;
			return false;
		}

		const anchors = metrics.filter(function(m) { return !!m.t.is_anchor; });
		const customs = metrics.filter(function(m) { return !m.t.is_anchor; });
		const base = anchors.length ? aggPool(anchors) : aggPool(metrics);
		const c = base;
		const s = base;
		let g = base;
		if (anchors.length && customs.length) {
			const cPool = aggPool(customs);
			g = {
				samples: Math.max(base.samples, cPool.samples),
				loss: Math.max(base.loss, cPool.loss),
				drops: Math.max(base.drops, cPool.drops),
				activeStreak: Math.max(base.activeStreak, cPool.activeStreak),
				maxStreak: Math.max(base.maxStreak, cPool.maxStreak),
				rtLat: Math.max(base.rtLat, cPool.rtLat),
				tcpLat: Math.max(base.tcpLat, cPool.tcpLat),
				jit: Math.max(base.jit, cPool.jit)
			};
		}

		const gamingOk = (g.drops === 0 && g.loss <= 0.5 && g.maxStreak === 0 && g.jit <= 15 && g.rtLat <= 75);
		const gamingRed = !gamingOk && canGoRed(g, 3, 3.5, 3, 30, 130, g.rtLat);
		const callsOk = (c.drops <= 1 && c.loss <= 2.0 && c.activeStreak <= 1 && c.jit <= 25 && c.rtLat <= 150);
		const callsRed = !callsOk && canGoRed(c, 4, 5.0, 4, 50, 250, c.rtLat);
		const streamOk = (s.drops <= 2 && s.loss <= 3.5 && s.activeStreak <= 2 && s.tcpLat <= 200);
		const streamRed = !streamOk && canGoRed(s, 5, 8.0, 5, 0, 350, s.tcpLat);
		return [
			{ id: 'gaming', label: _t('🎮 Jogos'), cls: gamingOk ? 'online' : (gamingRed ? 'offline' : 'standby'), state: gamingOk ? _t('Ótimo') : (gamingRed ? _t('Ruim') : _t('Oscilando')) },
			{ id: 'calls', label: _t('🎙️ Chamadas'), cls: callsOk ? 'online' : (callsRed ? 'offline' : 'standby'), state: callsOk ? _t('Liso') : (callsRed ? _t('Cortando') : _t('Instável')) },
			{ id: 'stream', label: _t('📺 Streaming'), cls: streamOk ? 'online' : (streamRed ? 'offline' : 'standby'), state: streamOk ? _t('Fluido') : (streamRed ? _t('Travando') : _t('Oscilando')) }
		];
	},
	_netwatchAnalyzeDrops: function(points, incidents) {
		const pts = Array.isArray(points) ? points : [];
		const clusters = [];
		let cur = null;
		let totalDrops = 0;
		let activeSamples = 0;
		let activeSlots = 0;
		let lastDropLabel = '';

		pts.forEach(function(pt, idx) {
			const code = String(pt.code || 'HEALTHY');
			if (code === 'NO_DATA') return;
			const scnt = Number(pt.samples);
			if (scnt === 0) return;
			activeSlots += 1;
			activeSamples += (scnt > 0 ? scnt : 1);

			const loss = Number(pt.loss_pct) || 0;
			const drp = (pt.drops !== undefined) ? (Number(pt.drops) || 0) : (loss > 0 ? 1 : 0);
			totalDrops += drp;
			const isDrop = (drp > 0 || loss > 0 || (code !== 'HEALTHY' && code !== 'IDLE'));
			if (isDrop) {
				lastDropLabel = pt.label || lastDropLabel;
				if (!cur) {
					cur = {
						startIdx: idx,
						endIdx: idx,
						startTs: Number(pt.ts) || 0,
						startLabel: pt.label || '—',
						maxLoss: loss,
						drops: drp,
						worstCode: code
					};
				} else {
					cur.endIdx = idx;
					cur.drops += drp;
					if (loss > cur.maxLoss) cur.maxLoss = loss;
				}
			} else if (cur) {
				clusters.push(cur);
				cur = null;
			}
		});
		if (cur) clusters.push(cur);

		// Compute true 1s incident cadence from incidents list when available; fallback to micro-clusters
		const gaps = [];
		const incArr = Array.isArray(incidents) ? incidents.slice().filter(function(e) { return Number(e.start_ts) > 0; }).sort(function(a, b) { return a.start_ts - b.start_ts; }) : [];
		if (incArr.length >= 2) {
			for (let i = 1; i < incArr.length; i++) {
				const dt = Number(incArr[i].start_ts) - Number(incArr[i - 1].start_ts);
				if (dt > 0) gaps.push(dt);
			}
		} else {
			for (let i = 1; i < clusters.length; i++) {
				const dt = (clusters[i].startTs || 0) - (clusters[i - 1].startTs || 0);
				if (dt > 0) {
					clusters[i].gapFromPrevSec = dt;
					gaps.push(dt);
				}
			}
		}
		for (let i = 1; i < clusters.length; i++) {
			const dt = (clusters[i].startTs || 0) - (clusters[i - 1].startTs || 0);
			if (dt > 0) clusters[i].gapFromPrevSec = dt;
		}
		let medianGapSec = 0;
		if (gaps.length) {
			const sorted = gaps.slice().sort(function(a, b) { return a - b; });
			medianGapSec = sorted[Math.floor(sorted.length / 2)];
		}
		return {
			totalClusters: clusters.length,
			clusters: clusters,
			totalDrops: totalDrops,
			activeSamples: activeSamples,
			activeSlots: activeSlots,
			lastLabel: lastDropLabel || (clusters.length ? clusters[clusters.length - 1].startLabel : ''),
			medianGapSec: medianGapSec
		};
	},
	_netwatchIsAggregated: function(pts, slotSec) {
		if (Number(slotSec) >= 15) return true;
		return Array.isArray(pts) && pts.some(function(p) { return (Number(p.samples) || 0) >= 15; });
	},
	_netwatchLossColor: function(loss) {
		const l = Number(loss) || 0;
		if (l >= 15) return '#ef4444';
		if (l >= 3) return '#f97316';
		return '#f59e0b';
	},
	_netwatchFmtClock: function(epoch, withSec) {
		const ep = Number(epoch);
		if (!Number.isFinite(ep) || ep <= 0) return '—';
		const d = new Date(ep * 1000);
		if (Number.isNaN(d.getTime())) return '—';
		const pad = function(n) { return n < 10 ? '0' + n : String(n); };
		return pad(d.getHours()) + ':' + pad(d.getMinutes()) + (withSec ? (':' + pad(d.getSeconds())) : '');
	},
	_netwatchAnalyzeCadence: function(rawEvents, fallbackIncidents) {
		const evList = [];
		const pushEv = function(ts, dur, tp) {
			const t = Number(ts);
			if (!Number.isFinite(t) || t <= 0) return;
			evList.push({ ts: t, dur: Math.max(1, Number(dur) || 1), type: tp === 'I' ? 'I' : 'W' });
		};
		if (Array.isArray(rawEvents) && rawEvents.length) {
			rawEvents.forEach(function(e) {
				if (Array.isArray(e)) pushEv(e[0], e[1], e[2]);
				else if (e && typeof e === 'object') {
					const tp = (e.type === 'I' || e.code === 'ISP_OUTAGE' || e.code === 'ONT_GATEWAY_DOWN' || e.code === 'LOCAL_LINK_FLAP' || e.code === 'PPPOE_SESSION_RESET') ? 'I' : 'W';
					pushEv(e.ts || e.start_ts, e.dur || e.duration_sec, tp);
				}
			});
		} else if (Array.isArray(fallbackIncidents) && fallbackIncidents.length) {
			fallbackIncidents.forEach(function(e) {
				const tp = (e.code === 'ISP_OUTAGE' || e.code === 'ONT_GATEWAY_DOWN' || e.code === 'LOCAL_LINK_FLAP' || e.code === 'PPPOE_SESSION_RESET') ? 'I' : 'W';
				pushEv(e.start_ts, e.duration_sec, tp);
			});
		}
		evList.sort(function(a, b) { return a.ts - b.ts; });
		const sevEvents = evList.filter(function(e) { return e.type === 'I'; });
		const cadenceEvents = sevEvents.length >= 2 ? sevEvents : evList;
		const intervals = [];
		const durs = cadenceEvents.map(function(e) { return e.dur; }).sort(function(a, b) { return a - b; });
		for (let i = 1; i < cadenceEvents.length; i++) {
			const dt = cadenceEvents[i].ts - cadenceEvents[i - 1].ts;
			if (dt > 0) intervals.push(dt);
		}
		let medianDt = 0;
		if (intervals.length) {
			const sInt = intervals.slice().sort(function(a, b) { return a - b; });
			medianDt = sInt[Math.floor(sInt.length / 2)];
		}
		const typicalDurSec = durs.length ? durs[Math.floor(durs.length / 2)] : 0;
		const tol1 = Math.max(5, medianDt * 0.08);
		const tol2 = Math.max(8, medianDt * 0.10);
		let fundamentalHits = 0;
		let harmonic2Hits = 0;
		const dtPoints = [];
		for (let i = 1; i < cadenceEvents.length; i++) {
			const dt = cadenceEvents[i].ts - cadenceEvents[i - 1].ts;
			if (dt <= 0) continue;
			const isFund = medianDt > 0 && Math.abs(dt - medianDt) <= tol1;
			const isHarmonic = medianDt > 0 && Math.abs(dt - 2 * medianDt) <= tol2;
			if (isFund) fundamentalHits++;
			else if (isHarmonic) harmonic2Hits++;
			dtPoints.push({
				ts: cadenceEvents[i].ts,
				dt: dt,
				dur: cadenceEvents[i].dur,
				isFund: isFund,
				isHarmonic: isHarmonic
			});
		}
		const periodicLockPct = intervals.length ? Math.round(((fundamentalHits + harmonic2Hits) * 100) / intervals.length) : 0;
		return {
			evList: evList,
			sevEvents: sevEvents,
			cadenceEvents: cadenceEvents,
			dtPoints: dtPoints,
			totalEvents: cadenceEvents.length,
			totalIntervals: intervals.length,
			medianDt: medianDt,
			typicalDurSec: typicalDurSec,
			fundamentalHits: fundamentalHits,
			harmonic2Hits: harmonic2Hits,
			periodicLockPct: periodicLockPct
		};
	},
	_netwatchGetLoupeRange: function(pts, cadence, histObj) {
		const winSec = Number(histObj && histObj.window_sec) || 3600;
		const loupeSpan = (winSec <= 3600) ? 300 : 600;
		const dataEndTs = Number(histObj && histObj.timestamp) || (pts.length ? Number(pts[pts.length - 1].ts) : 0);
		const dataStartTs = dataEndTs - winSec;
		let zoomEnd = dataEndTs;
		let zoomStart = Math.max(dataStartTs, dataEndTs - loupeSpan);
		let isCustom = false;
		const zc = Number(this._netwatchZoomCenterTs) || 0;
		if (zc > 0 && zc >= dataStartTs && zc <= dataEndTs) {
			isCustom = true;
			zoomStart = Math.max(dataStartTs, Math.round(zc - loupeSpan * 0.5));
			zoomEnd = Math.min(dataEndTs, zoomStart + loupeSpan);
			if (zoomEnd - zoomStart < loupeSpan) zoomStart = Math.max(dataStartTs, zoomEnd - loupeSpan);
		} else if (cadence && cadence.cadenceEvents && cadence.cadenceEvents.length) {
			const hasRecent = cadence.cadenceEvents.some(function(e) { return e.ts >= zoomStart && e.ts <= zoomEnd; });
			if (!hasRecent) {
				const lastEvTs = cadence.cadenceEvents[cadence.cadenceEvents.length - 1].ts;
				zoomEnd = Math.min(dataEndTs, lastEvTs + Math.round(loupeSpan * 0.15));
				zoomStart = Math.max(dataStartTs, zoomEnd - loupeSpan);
			}
		}
		return {
			dataStartTs: dataStartTs,
			dataEndTs: dataEndTs,
			winSpan: Math.max(1, dataEndTs - dataStartTs),
			zoomStart: zoomStart,
			zoomEnd: zoomEnd,
			loupeSpan: Math.max(1, zoomEnd - zoomStart),
			isCustom: isCustom
		};
	},
	_netwatchRenderTimelineSvg: function(points, inspectEl, slotSec, histObj) {
		const _t = (typeof window !== 'undefined' && typeof window._t === 'function')
			? window._t
			: (typeof globalThis !== 'undefined' && typeof globalThis._t === 'function' ? globalThis._t : function(s) { return s; });
		const pts = Array.isArray(points) ? points : [];
		if (!pts.length) {
			return E('div', { class: 'ex-netwatch-empty-chart' }, [_t('Aguardando amostras em 1s para desenhar a linha do tempo de interrupções.')]);
		}
		const W = 760, padL = 48, padR = 18;
		const plotW = W - padL - padR, n = pts.length;
		const isAgg = this._netwatchIsAggregated(pts, slotSec);
		const rawEvents = (histObj && Array.isArray(histObj.events)) ? histObj.events : [];
		const fallbackInc = (this._netwatchLastStatus && Array.isArray(this._netwatchLastStatus.incidents)) ? this._netwatchLastStatus.incidents : [];
		const cadence = this._netwatchAnalyzeCadence(rawEvents, fallbackInc);
		const useLoupe = (isAgg && cadence.evList.length > 0 && (Number(histObj && histObj.timestamp) > 0 || pts.length > 0));
		const ns = 'http://www.w3.org/2000/svg';
		const svg = document.createElementNS(ns, 'svg');
		svg.setAttribute('class', 'ex-netwatch-timeline-svg');

		if (useLoupe) {
			const H = 82, topPad = 20, plotH = 38, baseY = topPad + plotH;
			svg.setAttribute('viewBox', '0 0 ' + W + ' ' + H);
			const rng = this._netwatchGetLoupeRange(pts, cadence, histObj);
			const span = rng.loupeSpan;
			const inLoupe = cadence.evList.filter(function(e) { return e.ts + e.dur >= rng.zoomStart && e.ts <= rng.zoomEnd; });
			const inLoupeSev = inLoupe.filter(function(e) { return e.type === 'I'; });
			const calloutEvs = inLoupeSev.length >= 2 ? inLoupeSev : inLoupe;

			const hdrL = document.createElementNS(ns, 'text');
			hdrL.setAttribute('x', String(padL));
			hdrL.setAttribute('y', '12');
			hdrL.setAttribute('fill', '#38bdf8');
			hdrL.setAttribute('font-size', '10');
			hdrL.setAttribute('font-weight', '700');
			hdrL.textContent = (rng.isCustom
				? _t('🔍 Lupa 1s (%s–%s) • Horário selecionado')
				: _t('🔍 Lupa 1s (%s–%s) • Recorte ao vivo')
			).replace('%s', this._netwatchFmtClock(rng.zoomStart, false)).replace('%s', this._netwatchFmtClock(rng.zoomEnd, false));
			svg.appendChild(hdrL);

			const hdrR = document.createElementNS(ns, 'text');
			hdrR.setAttribute('x', String(W - padR));
			hdrR.setAttribute('y', '12');
			hdrR.setAttribute('text-anchor', 'end');
			hdrR.setAttribute('fill', '#fde68a');
			hdrR.setAttribute('font-size', '9.5');
			hdrR.setAttribute('font-weight', '600');
			hdrR.textContent = (calloutEvs.length === 1 ? _t('%s pausa no recorte') : _t('%s pausas no recorte')).replace('%s', calloutEvs.length) + (cadence.medianDt ? (' • ' + _t('intervalo ~%ss').replace('%s', cadence.medianDt)) : '');
			svg.appendChild(hdrR);

			const g1 = document.createElementNS(ns, 'text');
			g1.setAttribute('x', String(padL - 6));
			g1.setAttribute('y', String(topPad + 17));
			g1.setAttribute('text-anchor', 'end');
			g1.setAttribute('fill', '#38bdf8');
			g1.setAttribute('font-size', '9');
			g1.setAttribute('font-weight', '700');
			g1.textContent = _t('Lupa');
			svg.appendChild(g1);

			const g2 = document.createElementNS(ns, 'text');
			g2.setAttribute('x', String(padL - 6));
			g2.setAttribute('y', String(topPad + 29));
			g2.setAttribute('text-anchor', 'end');
			g2.setAttribute('fill', '#94a3b8');
			g2.setAttribute('font-size', '9');
			g2.textContent = '1s';
			svg.appendChild(g2);

			// Continuous 1s healthy green baseline
			const baseBar = document.createElementNS(ns, 'rect');
			baseBar.setAttribute('x', String(padL));
			baseBar.setAttribute('y', String(topPad + 19));
			baseBar.setAttribute('width', String(plotW));
			baseBar.setAttribute('height', String(plotH - 19));
			baseBar.setAttribute('rx', '2');
			baseBar.setAttribute('fill', 'rgba(16,185,129,0.36)');
			svg.appendChild(baseBar);

			const self = this;
			// Dimension callouts between consecutive drops (drawn before pillars so pillars stay crisp on top)
			for (let i = 1; i < calloutEvs.length; i++) {
				const prevEv = calloutEvs[i - 1];
				const curEv = calloutEvs[i];
				const dt = curEv.ts - prevEv.ts;
				const x1 = padL + ((prevEv.ts - rng.zoomStart) / span) * plotW;
				const x2 = padL + ((curEv.ts - rng.zoomStart) / span) * plotW;
				const gapPx = x2 - x1;
				if (gapPx < 28 || dt <= 0) continue;

				const line = document.createElementNS(ns, 'line');
				line.setAttribute('x1', Math.max(padL, x1 + 4).toFixed(1));
				line.setAttribute('x2', Math.min(W - padR, x2 - 4).toFixed(1));
				line.setAttribute('y1', String(topPad + 10));
				line.setAttribute('y2', String(topPad + 10));
				line.setAttribute('stroke', '#f59e0b');
				line.setAttribute('stroke-width', '1.1');
				line.setAttribute('stroke-dasharray', '3 2');
				svg.appendChild(line);

				const lblStr = dt + 's';
				const pw = Math.max(24, lblStr.length * 5.8 + 8);
				const xm = (x1 + x2) * 0.5;
				const px = Math.min(W - padR - pw, Math.max(padL, xm - pw * 0.5));
				const pill = document.createElementNS(ns, 'rect');
				pill.setAttribute('x', px.toFixed(1));
				pill.setAttribute('y', String(topPad + 3));
				pill.setAttribute('width', pw.toFixed(1));
				pill.setAttribute('height', '13');
				pill.setAttribute('rx', '3.5');
				pill.setAttribute('fill', 'rgba(15,23,42,0.92)');
				pill.setAttribute('stroke', '#f59e0b');
				pill.setAttribute('stroke-width', '0.9');
				svg.appendChild(pill);

				const ptTxt = document.createElementNS(ns, 'text');
				ptTxt.setAttribute('x', (px + pw * 0.5).toFixed(1));
				ptTxt.setAttribute('y', String(topPad + 12.5));
				ptTxt.setAttribute('text-anchor', 'middle');
				ptTxt.setAttribute('fill', '#fde68a');
				ptTxt.setAttribute('font-size', '8.5');
				ptTxt.setAttribute('font-weight', '700');
				ptTxt.textContent = lblStr;
				svg.appendChild(ptTxt);
			}

			// Draw individual 1s event pillars + exact timestamps
			let lastClkRight = padL + 42;
			inLoupe.forEach(function(ev) {
				const rawX = padL + ((ev.ts - rng.zoomStart) / span) * plotW;
				const barW = Math.max(ev.type === 'I' ? 4.5 : 3.0, (ev.dur / span) * plotW);
				const barX = Math.min(W - padR - barW, Math.max(padL, rawX));
				const barH = ev.type === 'I' ? plotH : Math.round(plotH * 0.58);
				const barY = baseY - barH;
				const rect = document.createElementNS(ns, 'rect');
				rect.setAttribute('x', barX.toFixed(2));
				rect.setAttribute('y', String(barY));
				rect.setAttribute('width', barW.toFixed(2));
				rect.setAttribute('height', String(barH));
				rect.setAttribute('rx', '1');
				rect.setAttribute('fill', ev.type === 'I' ? '#ef4444' : '#f59e0b');
				svg.appendChild(rect);

				const clk = self._netwatchFmtClock(ev.ts, true);
				const desc = _t('%s • %s • Duração: %ss')
					.replace('%s', clk)
					.replace('%s', ev.type === 'I' ? _t('Queda total/ISP') : _t('Oscilação/UDP'))
					.replace('%s', ev.dur);
				const titleEl = document.createElementNS(ns, 'title');
				titleEl.textContent = desc;
				rect.appendChild(titleEl);
				const showInspect = function() {
					if (inspectEl) inspectEl.textContent = desc;
				};
				rect.addEventListener('mouseenter', showInspect);
				rect.addEventListener('click', showInspect);

				if (ev.type === 'I' && barX >= lastClkRight && barX <= (W - padR - 46)) {
					const tLbl = document.createElementNS(ns, 'text');
					tLbl.setAttribute('x', (barX + barW * 0.5).toFixed(1));
					tLbl.setAttribute('y', String(H - 6));
					tLbl.setAttribute('text-anchor', 'middle');
					tLbl.setAttribute('fill', '#fca5a5');
					tLbl.setAttribute('font-size', '8.5');
					tLbl.setAttribute('font-weight', '600');
					tLbl.textContent = clk;
					svg.appendChild(tLbl);
					lastClkRight = barX + 54;
				}
			});

			// Corner start/end exact clocks
			[
				{ x: padL, anchor: 'start', txt: this._netwatchFmtClock(rng.zoomStart, true) },
				{ x: W - padR, anchor: 'end', txt: this._netwatchFmtClock(rng.zoomEnd, true) }
			].forEach(function(c) {
				const lbl = document.createElementNS(ns, 'text');
				lbl.setAttribute('x', String(c.x));
				lbl.setAttribute('y', String(H - 6));
				lbl.setAttribute('text-anchor', c.anchor);
				lbl.setAttribute('fill', '#94a3b8');
				lbl.setAttribute('font-size', '9');
				lbl.textContent = c.txt;
				svg.appendChild(lbl);
			});

			return svg;
		}

		// Fallback / Fine mode (5m / 15m or aggregated with zero events)
		const H = 62, topPad = 8, plotH = 34, segW = plotW / n;
		const lossColor = this._netwatchLossColor;
		svg.setAttribute('viewBox', '0 0 ' + W + ' ' + H);

		const gutLbl = document.createElementNS(ns, 'text');
		gutLbl.setAttribute('x', String(padL - 6));
		gutLbl.setAttribute('y', String(topPad + Math.round(plotH * 0.5) + 3));
		gutLbl.setAttribute('text-anchor', 'end');
		gutLbl.setAttribute('fill', '#94a3b8');
		gutLbl.setAttribute('font-size', '9.5');
		gutLbl.setAttribute('font-weight', '600');
		gutLbl.textContent = isAgg ? _t('Uptime') : '1s';
		svg.appendChild(gutLbl);

		let avgLossAgg = 0;
		if (isAgg) {
			let sumL = 0, cntL = 0;
			pts.forEach(function(p) {
				if (p.code === 'NO_DATA' || Number(p.samples) === 0) return;
				sumL += Number(p.loss_pct) || 0;
				cntL += 1;
			});
			avgLossAgg = cntL ? (sumL / cntL) : 0;
		}

		const _tlTParts = (this._netwatchLastStatus && this._netwatchLastStatus.targets_raw)
			? String(this._netwatchLastStatus.targets_raw).split(';').filter(Boolean).map(function(e) { return (e.split('|')[0] || '').trim(); }).filter(Boolean)
			: [];
		const _p1Lbl = _tlTParts[0] || '1.1.1.1';
		const _p2Lbl = _tlTParts[1] || '8.8.8.8';

		pts.forEach(function(pt, idx) {
			const code = String(pt.code || 'HEALTHY');
			const loss = Number(pt.loss_pct) || 0;
			const jit = Number(pt.jitter_ms) || 0;
			const scnt = Number(pt.samples) || 0;
			const drp = (pt.drops !== undefined) ? (Number(pt.drops) || 0) : (loss > 0 ? 1 : 0);
			const isNoData = (code === 'NO_DATA' || scnt === 0);
			const xSlot = padL + idx * segW;
			const baseW = Math.max(1.8, segW - 0.8);

			if (isNoData) {
				const nr = document.createElementNS(ns, 'rect');
				const nh = Math.round(plotH * 0.24);
				nr.setAttribute('x', xSlot.toFixed(2));
				nr.setAttribute('y', String(topPad + (plotH - nh)));
				nr.setAttribute('width', Math.max(1.5, segW - 0.8).toFixed(2));
				nr.setAttribute('height', String(nh));
				nr.setAttribute('rx', '0.8');
				nr.setAttribute('fill', 'rgba(148,163,184,0.20)');
				nr.setAttribute('opacity', '0.55');
				svg.appendChild(nr);
			} else if (isAgg) {
				if (loss <= 0 && drp <= 0) {
					const gh = Math.round(plotH * 0.62);
					const gr = document.createElementNS(ns, 'rect');
					gr.setAttribute('x', xSlot.toFixed(2));
					gr.setAttribute('y', String(topPad + (plotH - gh)));
					gr.setAttribute('width', baseW.toFixed(2));
					gr.setAttribute('height', String(gh));
					gr.setAttribute('rx', '0.8');
					gr.setAttribute('fill', '#10b981');
					gr.setAttribute('opacity', '0.80');
					svg.appendChild(gr);
				} else {
					const lossBandH = Math.max(5, Math.min(plotH, Math.round((Math.min(100, Math.max(loss, 0.5)) / 100) * plotH) + 4));
					const okH = plotH - lossBandH;
					if (okH >= 3) {
						const okRect = document.createElementNS(ns, 'rect');
						okRect.setAttribute('x', xSlot.toFixed(2));
						okRect.setAttribute('y', String(topPad + lossBandH));
						okRect.setAttribute('width', baseW.toFixed(2));
						okRect.setAttribute('height', String(okH));
						okRect.setAttribute('rx', '0.6');
						okRect.setAttribute('fill', loss < 15 ? 'rgba(16,185,129,0.42)' : 'rgba(16,185,129,0.22)');
						svg.appendChild(okRect);
					}
					const lRect = document.createElementNS(ns, 'rect');
					lRect.setAttribute('x', xSlot.toFixed(2));
					lRect.setAttribute('y', String(topPad));
					lRect.setAttribute('width', baseW.toFixed(2));
					lRect.setAttribute('height', String(lossBandH));
					lRect.setAttribute('rx', '0.8');
					lRect.setAttribute('fill', lossColor(loss));
					lRect.setAttribute('opacity', (avgLossAgg > 0 && loss >= avgLossAgg * 1.5) ? '1' : '0.88');
					svg.appendChild(lRect);
				}
			} else {
				const isDrop = (drp > 0 || loss > 0 || code === 'ISP_OUTAGE' || code === 'ONT_GATEWAY_DOWN' || code === 'LOCAL_LINK_FLAP' || code === 'PPPOE_SESSION_RESET');
				const isWarn = (!isDrop && (code !== 'HEALTHY' || jit >= 25));
				let fill = '#10b981';
				let barH = Math.round(plotH * 0.44);
				let barW = Math.max(2, segW - 0.8);
				let barX = xSlot;
				let op = '0.78';
				if (isDrop) {
					fill = '#ef4444';
					barH = (drp >= 2 || loss >= 25) ? plotH : Math.round(plotH * 0.80);
					barW = Math.min(Math.max(2.6, segW - 0.5), Math.max(4.5, segW * 1.15));
					barX = Math.min(W - padR - barW, Math.max(padL, xSlot - (barW - segW) * 0.5));
					op = '1';
				} else if (isWarn) {
					fill = '#f59e0b';
					barH = Math.round(plotH * 0.72);
					barW = Math.max(2.4, segW - 0.6);
					op = '0.96';
				}
				const rect = document.createElementNS(ns, 'rect');
				rect.setAttribute('x', barX.toFixed(2));
				rect.setAttribute('y', String(topPad + (plotH - barH)));
				rect.setAttribute('width', barW.toFixed(2));
				rect.setAttribute('height', String(barH));
				rect.setAttribute('rx', isDrop ? '1' : '0.8');
				rect.setAttribute('fill', fill);
				rect.setAttribute('opacity', op);
				svg.appendChild(rect);
				if (isDrop && (drp >= 2 || loss >= 25)) {
					const cap = document.createElementNS(ns, 'rect');
					cap.setAttribute('x', barX.toFixed(2));
					cap.setAttribute('y', '3');
					cap.setAttribute('width', barW.toFixed(2));
					cap.setAttribute('height', '2.5');
					cap.setAttribute('rx', '1');
					cap.setAttribute('fill', '#fca5a5');
					svg.appendChild(cap);
				}
			}

			const i2Part = (Number(pt.icmp2_ms) > 0) ? (' • ' + _p2Lbl + ' ' + Number(pt.icmp2_ms).toFixed(1) + 'ms') : '';
			const uPart = (Number(pt.udp_ms) > 0) ? (' • UDP ' + Number(pt.udp_ms).toFixed(1) + 'ms') : '';
			const drpPart = drp > 0 ? (' ' + _t('(%ss perdidos)').replace('%s', drp)) : '';
			const desc = isNoData
				? _t('%s • Sem coleta neste horário').replace('%s', pt.label || '—')
				: ((pt.label || '—') + ' • ' + code + ' • ' + _p1Lbl + ' ' + (Number(pt.icmp_ms) || 0).toFixed(1) + 'ms' + i2Part + uPart + ' • ' + _t('Jitter %sms • Perda %s%').replace('%s', jit.toFixed(1)).replace('%s', loss) + drpPart);
			const hitSlot = document.createElementNS(ns, 'rect');
			hitSlot.setAttribute('x', xSlot.toFixed(2));
			hitSlot.setAttribute('y', '0');
			hitSlot.setAttribute('width', Math.max(2, segW).toFixed(2));
			hitSlot.setAttribute('height', String(topPad + plotH + 4));
			hitSlot.setAttribute('fill', 'transparent');
			const titleEl = document.createElementNS(ns, 'title');
			titleEl.textContent = desc;
			hitSlot.appendChild(titleEl);
			const showInspect = function() {
				if (inspectEl) inspectEl.textContent = desc;
			};
			hitSlot.addEventListener('mouseenter', showInspect);
			hitSlot.addEventListener('click', showInspect);
			svg.appendChild(hitSlot);
		});

		// Fine mode Δt callouts between drop clusters
		if (!isAgg) {
			const fineAnalysis = this._netwatchAnalyzeDrops(pts);
			for (let i = 1; i < fineAnalysis.clusters.length; i++) {
				const cPrev = fineAnalysis.clusters[i - 1];
				const cCur = fineAnalysis.clusters[i];
				const dt = cCur.gapFromPrevSec;
				if (!dt) continue;
				const x1 = padL + (((cPrev.startIdx + cPrev.endIdx) * 0.5) / Math.max(1, n - 1)) * plotW;
				const x2 = padL + (((cCur.startIdx + cCur.endIdx) * 0.5) / Math.max(1, n - 1)) * plotW;
				if (x2 - x1 < 34) continue;
				const lblStr = dt + 's';
				const pw = Math.max(24, lblStr.length * 5.8 + 8);
				const xm = (x1 + x2) * 0.5;
				const pill = document.createElementNS(ns, 'rect');
				pill.setAttribute('x', (xm - pw * 0.5).toFixed(1));
				pill.setAttribute('y', '4');
				pill.setAttribute('width', pw.toFixed(1));
				pill.setAttribute('height', '13');
				pill.setAttribute('rx', '3.5');
				pill.setAttribute('fill', 'rgba(15,23,42,0.90)');
				pill.setAttribute('stroke', '#f59e0b');
				pill.setAttribute('stroke-width', '0.9');
				svg.appendChild(pill);
				const ptTxt = document.createElementNS(ns, 'text');
				ptTxt.setAttribute('x', xm.toFixed(1));
				ptTxt.setAttribute('y', '13.5');
				ptTxt.setAttribute('text-anchor', 'middle');
				ptTxt.setAttribute('fill', '#fde68a');
				ptTxt.setAttribute('font-size', '8.5');
				ptTxt.setAttribute('font-weight', '700');
				ptTxt.textContent = lblStr;
				svg.appendChild(ptTxt);
			}
		}

		[0, 0.25, 0.5, 0.75, 1].forEach(function(frac, ti) {
			const idx = Math.min(n - 1, Math.round(frac * (n - 1)));
			if (!pts[idx]) return;
			const lbl = document.createElementNS(ns, 'text');
			const xPos = padL + (idx / Math.max(1, n - 1)) * plotW;
			lbl.setAttribute('x', xPos.toFixed(1));
			lbl.setAttribute('y', String(H - 4));
			lbl.setAttribute('text-anchor', ti === 0 ? 'start' : (ti === 4 ? 'end' : 'middle'));
			lbl.setAttribute('fill', '#94a3b8');
			lbl.setAttribute('font-size', '9.5');
			lbl.textContent = pts[idx].label || '';
			svg.appendChild(lbl);
		});

		return svg;
	},
	_netwatchRenderChartSvg: function(points, mode, probeMode, inspectEl, slotSec, histObj, onSelectTs) {
		const self = this;
		const _t = (typeof window !== 'undefined' && typeof window._t === 'function')
			? window._t
			: (typeof globalThis !== 'undefined' && typeof globalThis._t === 'function' ? globalThis._t : function(s) { return s; });
		const pts = Array.isArray(points) ? points : [];
		const activePts = pts.filter(function(p) { return p.code !== 'NO_DATA' && Number(p.samples) !== 0; });
		if (pts.length < 2 || activePts.length < 2) {
			return E('div', { class: 'ex-netwatch-empty-chart' }, [_t('Colete ao menos 2 amostras para visualizar o gráfico de latência e perdas.')]);
		}
		const W = 760, padL = 48, padR = 18;
		const plotW = W - padL - padR;
		const isAgg = this._netwatchIsAggregated(pts, slotSec);
		const lossColor = this._netwatchLossColor;
		const rawEvents = (histObj && Array.isArray(histObj.events)) ? histObj.events : [];
		const fallbackInc = (this._netwatchLastStatus && Array.isArray(this._netwatchLastStatus.incidents)) ? this._netwatchLastStatus.incidents : [];
		const cadence = this._netwatchAnalyzeCadence(rawEvents, fallbackInc);
		const hasCadenceTrack = (isAgg && cadence.dtPoints.length >= 2);
		const loupeRng = (isAgg && (hasCadenceTrack || cadence.evList.length > 0)) ? this._netwatchGetLoupeRange(pts, cadence, histObj) : null;

		const H = hasCadenceTrack ? 324 : 266;
		const padT = hasCadenceTrack ? 22 : 24;
		const band1H = hasCadenceTrack ? 114 : 138;
		const bDtTop = 156, bDtH = 62, bDtBot = bDtTop + bDtH;
		const b2Top = hasCadenceTrack ? 240 : 180;
		const b2H = hasCadenceTrack ? 54 : 56;
		const b2Bot = b2Top + b2H;

		const ns = 'http://www.w3.org/2000/svg';
		const svg = document.createElementNS(ns, 'svg');
		svg.setAttribute('viewBox', '0 0 ' + W + ' ' + H);
		svg.setAttribute('class', 'ex-netwatch-chart-svg');

		// Smart P98 Y-axis ceiling for Band 1 (Latency / Jitter)
		const vals = [];
		activePts.forEach(function(pt) {
			if (mode === 'jitter') {
				const j = Number(pt.jitter_ms) || 0;
				if (j > 0) vals.push(j);
			} else {
				const i1 = Number(pt.icmp_ms) || 0;
				const i2 = Number(pt.icmp2_ms) || 0;
				const u = Number(pt.udp_ms) || 0;
				if (i1 > 0) vals.push(i1);
				if (i2 > 0) vals.push(i2);
				if (probeMode !== 'icmp' && u > 0) vals.push(u);
			}
		});
		vals.sort(function(a, b) { return a - b; });
		const p98 = vals.length ? vals[Math.min(vals.length - 1, Math.floor(vals.length * 0.98))] : 25;
		const trueMax = vals.length ? vals[vals.length - 1] : 25;
		let maxVal = Math.ceil((p98 * 1.35) / 5) * 5;
		if (maxVal < 25) maxVal = 25;

		[0, 0.5, 1].forEach(function(frac) {
			const y = padT + band1H * (1 - frac);
			const line = document.createElementNS(ns, 'line');
			line.setAttribute('x1', String(padL));
			line.setAttribute('x2', String(W - padR));
			line.setAttribute('y1', y.toFixed(1));
			line.setAttribute('y2', y.toFixed(1));
			line.setAttribute('stroke', 'rgba(148,163,184,0.16)');
			line.setAttribute('stroke-dasharray', '3 3');
			svg.appendChild(line);

			const lbl = document.createElementNS(ns, 'text');
			lbl.setAttribute('x', String(padL - 6));
			lbl.setAttribute('y', (y + 3).toFixed(1));
			lbl.setAttribute('text-anchor', 'end');
			lbl.setAttribute('fill', '#94a3b8');
			lbl.setAttribute('font-size', '10');
			lbl.textContent = Math.round(maxVal * frac) + 'ms';
			svg.appendChild(lbl);
		});

		const n = pts.length;
		const xFor = function(i) { return padL + (i / Math.max(1, n - 1)) * plotW; };
		const yFor = function(v) {
			const clamped = Math.max(0, Math.min(maxVal, Number(v) || 0));
			return padT + band1H * (1 - clamped / maxVal);
		};
		const xForTs = function(ts) {
			if (!loupeRng) return padL;
			const f = Math.max(0, Math.min(1, (ts - loupeRng.dataStartTs) / loupeRng.winSpan));
			return padL + f * plotW;
		};

		// Unmonitored NO_DATA shading
		pts.forEach(function(pt, idx) {
			if (pt.code === 'NO_DATA' || Number(pt.samples) === 0) {
				const sw = plotW / Math.max(1, n - 1);
				const nr = document.createElementNS(ns, 'rect');
				nr.setAttribute('x', Math.max(padL, xFor(idx) - sw * 0.5).toFixed(1));
				nr.setAttribute('y', String(padT));
				nr.setAttribute('width', Math.max(2, sw).toFixed(1));
				nr.setAttribute('height', String(band1H));
				nr.setAttribute('fill', 'rgba(15,23,42,0.42)');
				svg.appendChild(nr);
			}
		});

		// Band 1 severe-outage highlights
		const band1Clusters = [];
		if (isAgg) {
			let curSev = null;
			pts.forEach(function(pt, idx) {
				const scnt = Number(pt.samples) || 0;
				const loss = Number(pt.loss_pct) || 0;
				const isSevSlot = (pt.code !== 'NO_DATA' && scnt > 0 && loss >= 20);
				if (isSevSlot) {
					if (!curSev) {
						curSev = { startIdx: idx, endIdx: idx, startTs: Number(pt.ts) || 0, startLabel: pt.label || '—', maxLoss: loss, worstCode: pt.code };
					} else {
						curSev.endIdx = idx;
						if (loss > curSev.maxLoss) curSev.maxLoss = loss;
					}
				} else if (curSev) {
					band1Clusters.push(curSev);
					curSev = null;
				}
			});
			if (curSev) band1Clusters.push(curSev);
		} else {
			const analysis = this._netwatchAnalyzeDrops(pts);
			analysis.clusters.forEach(function(c) { band1Clusters.push(c); });
		}
		const showBand1PillOverlay = (band1Clusters.length > 0 && band1Clusters.length <= 6);
		let lastBadgeRightPx = -999;

		band1Clusters.forEach(function(cl) {
			const xStart = xFor(cl.startIdx);
			const xEnd = xFor(cl.endIdx);
			const xMid = (xStart + xEnd) * 0.5;
			const bw = Math.max(6, (xEnd - xStart) + Math.max(4, plotW / n));
			const isSevere = (cl.maxLoss >= 50 || cl.worstCode === 'ISP_OUTAGE' || cl.worstCode === 'ONT_GATEWAY_DOWN');

			if (showBand1PillOverlay || isSevere) {
				const band = document.createElementNS(ns, 'rect');
				band.setAttribute('x', Math.max(padL, xMid - bw * 0.5).toFixed(1));
				band.setAttribute('y', String(padT));
				band.setAttribute('width', bw.toFixed(1));
				band.setAttribute('height', String(band1H));
				band.setAttribute('fill', isSevere ? 'rgba(239,68,68,0.22)' : 'rgba(245,158,11,0.16)');
				svg.appendChild(band);
			}

			if (showBand1PillOverlay) {
				const vLine = document.createElementNS(ns, 'line');
				vLine.setAttribute('x1', xMid.toFixed(1));
				vLine.setAttribute('x2', xMid.toFixed(1));
				vLine.setAttribute('y1', String(padT - 5));
				vLine.setAttribute('y2', String(padT + band1H));
				vLine.setAttribute('stroke', isSevere ? '#ef4444' : '#f59e0b');
				vLine.setAttribute('stroke-width', '1.6');
				vLine.setAttribute('stroke-dasharray', '4 2');
				svg.appendChild(vLine);

				const badgeTxt = '✕ ' + cl.startLabel + (cl.gapFromPrevSec ? (' (Δ' + cl.gapFromPrevSec + 's)') : '');
				const txtW = Math.min(136, badgeTxt.length * 5.8 + 12);
				const bx = Math.min(W - padR - txtW, Math.max(padL, xMid - txtW * 0.5));
				if (bx >= lastBadgeRightPx + 12) {
					const pill = document.createElementNS(ns, 'rect');
					pill.setAttribute('x', bx.toFixed(1));
					pill.setAttribute('y', '3');
					pill.setAttribute('width', txtW.toFixed(1));
					pill.setAttribute('height', '15');
					pill.setAttribute('rx', '4');
					pill.setAttribute('fill', isSevere ? 'rgba(239,68,68,0.94)' : 'rgba(245,158,11,0.92)');
					svg.appendChild(pill);

					const pTxt = document.createElementNS(ns, 'text');
					pTxt.setAttribute('x', (bx + txtW * 0.5).toFixed(1));
					pTxt.setAttribute('y', '13.5');
					pTxt.setAttribute('text-anchor', 'middle');
					pTxt.setAttribute('fill', '#ffffff');
					pTxt.setAttribute('font-size', '9');
					pTxt.setAttribute('font-weight', '700');
					pTxt.textContent = badgeTxt;
					svg.appendChild(pTxt);
					lastBadgeRightPx = bx + txtW;
				}
			}
		});

		const addPath = function(key, stroke, width, dashed, breakOnOutage) {
			let d = '';
			let openSeg = false;
			pts.forEach(function(pt, i) {
				if (pt.code === 'NO_DATA' || Number(pt.samples) === 0) {
					openSeg = false;
					return;
				}
				const v = Number(pt[key]) || 0;
				const loss = Number(pt.loss_pct) || 0;
				if (breakOnOutage && v <= 0 && (loss >= 50 || pt.code === 'ISP_OUTAGE' || pt.code === 'ONT_GATEWAY_DOWN' || i > 0)) {
					openSeg = false;
					return;
				}
				d += (openSeg ? ' L' : ' M') + xFor(i).toFixed(1) + ',' + yFor(v).toFixed(1);
				openSeg = true;
			});
			if (!d) return;
			const path = document.createElementNS(ns, 'path');
			path.setAttribute('d', d.trim());
			path.setAttribute('fill', 'none');
			path.setAttribute('stroke', stroke);
			path.setAttribute('stroke-width', String(width || 2));
			path.setAttribute('stroke-linecap', 'round');
			path.setAttribute('stroke-linejoin', 'round');
			if (dashed) path.setAttribute('stroke-dasharray', '5 4');
			svg.appendChild(path);
		};

		const hasIcmp2 = activePts.some(function(p) { return (Number(p.icmp2_ms) || 0) > 0; });
		const hasUdp = (probeMode !== 'icmp' && activePts.some(function(p) { return (Number(p.udp_ms) || 0) > 0; }));
		if (mode === 'jitter') {
			addPath('jitter_ms', '#f59e0b', 2.2, false, false);
		} else {
			addPath('icmp_ms', '#38bdf8', 2.2, false, true);
			if (hasIcmp2) addPath('icmp2_ms', '#34d399', 1.8, false, true);
			if (hasUdp) addPath('udp_ms', '#a855f7', 1.7, true, true);
		}

		// Cyan Loupe Lens showing active 10m slice on Band 1
		let lensLabelLeftX = W - padR;
		if (loupeRng && cadence.evList.length > 0) {
			const lx1 = xForTs(loupeRng.zoomStart);
			const lx2 = xForTs(loupeRng.zoomEnd);
			const lw = Math.max(8, lx2 - lx1);
			const lx = Math.min(W - padR - lw, Math.max(padL, lx1));
			const lensRect = document.createElementNS(ns, 'rect');
			lensRect.setAttribute('x', lx.toFixed(1));
			lensRect.setAttribute('y', String(padT));
			lensRect.setAttribute('width', lw.toFixed(1));
			lensRect.setAttribute('height', String(band1H));
			lensRect.setAttribute('fill', 'rgba(56,189,248,0.09)');
			lensRect.setAttribute('stroke', 'rgba(56,189,248,0.58)');
			lensRect.setAttribute('stroke-width', '1');
			lensRect.setAttribute('stroke-dasharray', '3 2');
			svg.appendChild(lensRect);

			const lensLbl = document.createElementNS(ns, 'text');
			const nearRight = (lx + lw * 0.5 > W - padR - 36);
			const lblX = nearRight ? (W - padR) : Math.max(padL + 22, lx + lw * 0.5);
			lensLbl.setAttribute('x', lblX.toFixed(1));
			lensLbl.setAttribute('y', String(padT - 6));
			lensLbl.setAttribute('text-anchor', nearRight ? 'end' : 'middle');
			lensLbl.setAttribute('fill', '#38bdf8');
			lensLbl.setAttribute('font-size', '8.5');
			lensLbl.setAttribute('font-weight', '700');
			lensLbl.textContent = _t('🔍 Lupa');
			svg.appendChild(lensLbl);
			lensLabelLeftX = nearRight ? (lblX - 48) : (lblX - 24);
		}

		// Track 2: Cadence Δt (s) scatter plot across the whole window
		if (hasCadenceTrack) {
			const med = cadence.medianDt || 93;
			const targetDtCeil = Math.max(120, med * 2.2);
			const dtSteps = [120, 150, 200, 250, 300, 400, 600, 900, 1200, 1800, 3600];
			let dtAxisMax = 3600;
			for (let si = 0; si < dtSteps.length; si++) {
				if (dtSteps[si] >= targetDtCeil) { dtAxisMax = dtSteps[si]; break; }
			}
			const yForDt = function(v) {
				const c = Math.max(0, Math.min(dtAxisMax, Number(v) || 0));
				return bDtBot - (c / dtAxisMax) * (bDtH - 4);
			};

			const dtSep = document.createElementNS(ns, 'line');
			dtSep.setAttribute('x1', String(padL));
			dtSep.setAttribute('x2', String(W - padR));
			dtSep.setAttribute('y1', String(bDtTop - 4));
			dtSep.setAttribute('y2', String(bDtTop - 4));
			dtSep.setAttribute('stroke', 'rgba(148,163,184,0.18)');
			svg.appendChild(dtSep);

			const dtTopLine = document.createElementNS(ns, 'line');
			dtTopLine.setAttribute('x1', String(padL));
			dtTopLine.setAttribute('x2', String(W - padR));
			dtTopLine.setAttribute('y1', String(bDtTop));
			dtTopLine.setAttribute('y2', String(bDtTop));
			dtTopLine.setAttribute('stroke', 'rgba(148,163,184,0.12)');
			dtTopLine.setAttribute('stroke-dasharray', '3 3');
			svg.appendChild(dtTopLine);

			const dtBaseLine = document.createElementNS(ns, 'line');
			dtBaseLine.setAttribute('x1', String(padL));
			dtBaseLine.setAttribute('x2', String(W - padR));
			dtBaseLine.setAttribute('y1', String(bDtBot));
			dtBaseLine.setAttribute('y2', String(bDtBot));
			dtBaseLine.setAttribute('stroke', 'rgba(148,163,184,0.25)');
			svg.appendChild(dtBaseLine);

			const yMed = yForDt(med);
			const medLine = document.createElementNS(ns, 'line');
			medLine.setAttribute('x1', String(padL));
			medLine.setAttribute('x2', String(W - padR));
			medLine.setAttribute('y1', yMed.toFixed(1));
			medLine.setAttribute('y2', yMed.toFixed(1));
			medLine.setAttribute('stroke', '#f59e0b');
			medLine.setAttribute('stroke-width', '1.1');
			medLine.setAttribute('stroke-dasharray', '4 3');
			medLine.setAttribute('opacity', '0.68');
			svg.appendChild(medLine);

			if (med * 2 < dtAxisMax) {
				const y2Med = yForDt(med * 2);
				const h2Line = document.createElementNS(ns, 'line');
				h2Line.setAttribute('x1', String(padL));
				h2Line.setAttribute('x2', String(W - padR));
				h2Line.setAttribute('y1', y2Med.toFixed(1));
				h2Line.setAttribute('y2', y2Med.toFixed(1));
				h2Line.setAttribute('stroke', 'rgba(56,189,248,0.28)');
				h2Line.setAttribute('stroke-dasharray', '3 4');
				svg.appendChild(h2Line);
			}

			const dtMaxLbl = document.createElementNS(ns, 'text');
			dtMaxLbl.setAttribute('x', String(padL - 6));
			dtMaxLbl.setAttribute('y', String(bDtTop + 7));
			dtMaxLbl.setAttribute('text-anchor', 'end');
			dtMaxLbl.setAttribute('fill', '#94a3b8');
			dtMaxLbl.setAttribute('font-size', '9');
			dtMaxLbl.textContent = dtAxisMax + 's';
			svg.appendChild(dtMaxLbl);

			const dtMedLbl = document.createElementNS(ns, 'text');
			dtMedLbl.setAttribute('x', String(padL - 6));
			dtMedLbl.setAttribute('y', (yMed + 3).toFixed(1));
			dtMedLbl.setAttribute('text-anchor', 'end');
			dtMedLbl.setAttribute('fill', '#fde68a');
			dtMedLbl.setAttribute('font-size', '9.5');
			dtMedLbl.setAttribute('font-weight', '700');
			dtMedLbl.textContent = med + 's';
			svg.appendChild(dtMedLbl);

			if (yMed < bDtBot - 13) {
				const dtBotLbl = document.createElementNS(ns, 'text');
				dtBotLbl.setAttribute('x', String(padL - 6));
				dtBotLbl.setAttribute('y', String(bDtBot + 2));
				dtBotLbl.setAttribute('text-anchor', 'end');
				dtBotLbl.setAttribute('fill', '#cbd5e1');
				dtBotLbl.setAttribute('font-size', '8.5');
				dtBotLbl.setAttribute('font-weight', '600');
				dtBotLbl.textContent = _t('Ritmo');
				svg.appendChild(dtBotLbl);
			}

			const dtHdr = document.createElementNS(ns, 'text');
			dtHdr.setAttribute('x', String(W - padR));
			dtHdr.setAttribute('y', String(bDtTop - 6));
			dtHdr.setAttribute('text-anchor', 'end');
			dtHdr.setAttribute('fill', '#fde68a');
			dtHdr.setAttribute('font-size', '9');
			dtHdr.setAttribute('font-weight', '600');
			dtHdr.textContent = _t('Ciclo ~%ss (%s% regular • %s quedas)').replace('%s', med).replace('%s', cadence.periodicLockPct).replace('%s', cadence.totalEvents);
			svg.appendChild(dtHdr);

			cadence.dtPoints.forEach(function(dp) {
				const cx = xForTs(dp.ts);
				const cy = yForDt(dp.dt);
				const dot = document.createElementNS(ns, 'circle');
				dot.setAttribute('cx', cx.toFixed(1));
				dot.setAttribute('cy', cy.toFixed(1));
				dot.setAttribute('r', dp.isFund ? '2.1' : '2.0');
				dot.setAttribute('fill', dp.isFund ? '#f59e0b' : (dp.isHarmonic ? '#38bdf8' : '#94a3b8'));
				dot.setAttribute('opacity', dp.isFund ? '0.90' : '0.78');
				svg.appendChild(dot);
			});
		}

		// Track 3 (or Band 2): P95 Linear Loss Histogram (prevents single spike from crushing 1.3% baseline bars)
		let trueMaxLoss = 0;
		let sumSlotLoss = 0;
		const lossArr = [];
		activePts.forEach(function(pt) {
			const l = Number(pt.loss_pct) || 0;
			if (l > trueMaxLoss) trueMaxLoss = l;
			sumSlotLoss += l;
			lossArr.push(l);
		});
		lossArr.sort(function(a, b) { return a - b; });
		const p95Loss = lossArr.length ? lossArr[Math.min(lossArr.length - 1, Math.floor((lossArr.length - 1) * 0.95))] : 0;
		const avgLoss = activePts.length ? (sumSlotLoss / activePts.length) : 0;
		let maxLossAxis = 100;
		if (isAgg) {
			const refLoss = p95Loss > 0 ? p95Loss : trueMaxLoss;
			const targetCeil = Math.max(2, refLoss * 1.45);
			const steps = [2, 3, 5, 10, 20, 50, 100];
			for (let si = 0; si < steps.length; si++) {
				if (steps[si] >= targetCeil) { maxLossAxis = steps[si]; break; }
			}
		} else {
			maxLossAxis = trueMaxLoss <= 25 ? 25 : (trueMaxLoss <= 50 ? 50 : 100);
		}

		const sep = document.createElementNS(ns, 'line');
		sep.setAttribute('x1', String(padL));
		sep.setAttribute('x2', String(W - padR));
		sep.setAttribute('y1', String(b2Top - 2));
		sep.setAttribute('y2', String(b2Top - 2));
		sep.setAttribute('stroke', 'rgba(148,163,184,0.18)');
		svg.appendChild(sep);

		const b2TopLine = document.createElementNS(ns, 'line');
		b2TopLine.setAttribute('x1', String(padL));
		b2TopLine.setAttribute('x2', String(W - padR));
		b2TopLine.setAttribute('y1', String(b2Top));
		b2TopLine.setAttribute('y2', String(b2Top));
		b2TopLine.setAttribute('stroke', 'rgba(148,163,184,0.14)');
		b2TopLine.setAttribute('stroke-dasharray', '3 3');
		svg.appendChild(b2TopLine);

		const b2MidLine = document.createElementNS(ns, 'line');
		b2MidLine.setAttribute('x1', String(padL));
		b2MidLine.setAttribute('x2', String(W - padR));
		b2MidLine.setAttribute('y1', String(b2Top + Math.round(b2H * 0.5)));
		b2MidLine.setAttribute('y2', String(b2Top + Math.round(b2H * 0.5)));
		b2MidLine.setAttribute('stroke', 'rgba(148,163,184,0.10)');
		b2MidLine.setAttribute('stroke-dasharray', '3 3');
		svg.appendChild(b2MidLine);

		const b2Base = document.createElementNS(ns, 'line');
		b2Base.setAttribute('x1', String(padL));
		b2Base.setAttribute('x2', String(W - padR));
		b2Base.setAttribute('y1', String(b2Bot));
		b2Base.setAttribute('y2', String(b2Bot));
		b2Base.setAttribute('stroke', 'rgba(148,163,184,0.28)');
		svg.appendChild(b2Base);

		const b2MaxLbl = document.createElementNS(ns, 'text');
		b2MaxLbl.setAttribute('x', String(padL - 6));
		b2MaxLbl.setAttribute('y', String(b2Top + 6));
		b2MaxLbl.setAttribute('text-anchor', 'end');
		b2MaxLbl.setAttribute('fill', '#94a3b8');
		b2MaxLbl.setAttribute('font-size', '9');
		b2MaxLbl.textContent = maxLossAxis + '%';
		svg.appendChild(b2MaxLbl);

		const b2Lbl = document.createElementNS(ns, 'text');
		b2Lbl.setAttribute('x', String(padL - 6));
		b2Lbl.setAttribute('y', String(b2Top + Math.round(b2H * 0.5) + 3));
		b2Lbl.setAttribute('text-anchor', 'end');
		b2Lbl.setAttribute('fill', '#cbd5e1');
		b2Lbl.setAttribute('font-size', '9.5');
		b2Lbl.setAttribute('font-weight', '600');
		b2Lbl.textContent = _t('Perda');
		svg.appendChild(b2Lbl);

		const b2ZeroLbl = document.createElementNS(ns, 'text');
		b2ZeroLbl.setAttribute('x', String(padL - 6));
		b2ZeroLbl.setAttribute('y', String(b2Bot + 3));
		b2ZeroLbl.setAttribute('text-anchor', 'end');
		b2ZeroLbl.setAttribute('fill', '#94a3b8');
		b2ZeroLbl.setAttribute('font-size', '9');
		b2ZeroLbl.textContent = '0%';
		svg.appendChild(b2ZeroLbl);

		const spikeW = Math.max(2.2, Math.min(7.5, (plotW / n) - 0.8));
		let lastOutlierRightPx = -999;
		pts.forEach(function(pt, i) {
			if (pt.code === 'NO_DATA' || Number(pt.samples) === 0) return;
			const loss = Number(pt.loss_pct) || 0;
			const drp = (pt.drops !== undefined) ? (Number(pt.drops) || 0) : (loss > 0 ? 1 : 0);
			if (drp <= 0 && loss <= 0) return;
			let sh;
			if (isAgg) {
				sh = Math.max(3, Math.min(b2H - 2, (loss / maxLossAxis) * (b2H - 2)));
			} else {
				const effLoss = Math.max(loss, drp > 0 ? 15 : 0);
				sh = Math.max(6, Math.min(b2H - 2, (effLoss / maxLossAxis) * (b2H - 2)));
			}
			const sx = Math.min(W - padR - spikeW, Math.max(padL, xFor(i) - spikeW * 0.5));
			const sy = b2Bot - sh;
			const sRect = document.createElementNS(ns, 'rect');
			sRect.setAttribute('x', sx.toFixed(1));
			sRect.setAttribute('y', sy.toFixed(1));
			sRect.setAttribute('width', spikeW.toFixed(1));
			sRect.setAttribute('height', sh.toFixed(1));
			sRect.setAttribute('rx', '1');
			sRect.setAttribute('fill', isAgg ? lossColor(loss) : ((drp >= 2 || loss >= 25) ? '#ef4444' : '#fb7185'));
			sRect.setAttribute('opacity', (isAgg && avgLoss > 0 && loss >= avgLoss * 1.4) ? '1' : '0.88');
			svg.appendChild(sRect);

			if (isAgg && loss > maxLossAxis && sx >= lastOutlierRightPx + 6) {
				const outLbl = document.createElementNS(ns, 'text');
				const ox = Math.min(W - padR - 20, Math.max(padL + 20, sx + spikeW * 0.5));
				outLbl.setAttribute('x', ox.toFixed(1));
				outLbl.setAttribute('y', String(b2Top + 9));
				outLbl.setAttribute('text-anchor', 'middle');
				outLbl.setAttribute('fill', '#fca5a5');
				outLbl.setAttribute('font-size', '8.5');
				outLbl.setAttribute('font-weight', '700');
				outLbl.textContent = '▲' + loss.toFixed(1) + '%';
				svg.appendChild(outLbl);
				lastOutlierRightPx = ox + 22;
			}
		});

		if (isAgg && avgLoss > 0) {
			const yAvg = b2Bot - Math.min(b2H - 2, (avgLoss / maxLossAxis) * (b2H - 2));
			const avgLine = document.createElementNS(ns, 'line');
			avgLine.setAttribute('x1', String(padL));
			avgLine.setAttribute('x2', String(W - padR));
			avgLine.setAttribute('y1', yAvg.toFixed(1));
			avgLine.setAttribute('y2', yAvg.toFixed(1));
			avgLine.setAttribute('stroke', '#fde68a');
			avgLine.setAttribute('stroke-width', '1.2');
			avgLine.setAttribute('stroke-dasharray', '4 3');
			avgLine.setAttribute('opacity', '0.72');
			svg.appendChild(avgLine);

			const avgNote = document.createElementNS(ns, 'text');
			avgNote.setAttribute('x', String(W - padR));
			avgNote.setAttribute('y', String(b2Top - 6));
			avgNote.setAttribute('text-anchor', 'end');
			avgNote.setAttribute('fill', '#cbd5e1');
			avgNote.setAttribute('font-size', '9');
			avgNote.textContent = _t('Média %s% • Pico %s%').replace('%s', avgLoss.toFixed(1)).replace('%s', trueMaxLoss.toFixed(1));
			svg.appendChild(avgNote);
		}

		if (trueMax > maxVal) {
			const clipNote = document.createElementNS(ns, 'text');
			const clipX = (lensLabelLeftX < W - padR && lensLabelLeftX > padL + 135) ? (lensLabelLeftX - 8) : (W - padR);
			clipNote.setAttribute('x', String(Math.round(clipX)));
			clipNote.setAttribute('y', String(padT - 6));
			clipNote.setAttribute('text-anchor', 'end');
			clipNote.setAttribute('fill', '#94a3b8');
			clipNote.setAttribute('font-size', '9');
			clipNote.textContent = _t('Escala P98 (pico máx: %sms)').replace('%s', Math.round(trueMax));
			svg.appendChild(clipNote);
		}

		// 5 evenly spaced X-axis clock ticks
		[0, 0.25, 0.5, 0.75, 1].forEach(function(frac, ti) {
			const idx = Math.min(n - 1, Math.round(frac * (n - 1)));
			if (!pts[idx]) return;
			const tx = document.createElementNS(ns, 'text');
			tx.setAttribute('x', xFor(idx).toFixed(1));
			tx.setAttribute('y', String(H - 8));
			tx.setAttribute('text-anchor', ti === 0 ? 'start' : (ti === 4 ? 'end' : 'middle'));
			tx.setAttribute('fill', '#94a3b8');
			tx.setAttribute('font-size', '10');
			tx.textContent = pts[idx].label || '';
			svg.appendChild(tx);
		});

		// Interactive crosshair overlay + cursor point dots + click-to-zoom into 1s Loupe
		const guide = document.createElementNS(ns, 'line');
		guide.setAttribute('y1', String(padT));
		guide.setAttribute('y2', String(b2Bot));
		guide.setAttribute('stroke', 'rgba(226,232,240,0.55)');
		guide.setAttribute('stroke-width', '1');
		guide.setAttribute('stroke-dasharray', '3 3');
		guide.setAttribute('display', 'none');
		guide.style.display = 'none';
		svg.appendChild(guide);

		const makeDot = function(fill) {
			const c = document.createElementNS(ns, 'circle');
			c.setAttribute('r', '3.4');
			c.setAttribute('fill', fill);
			c.setAttribute('stroke', '#0f172a');
			c.setAttribute('stroke-width', '1.4');
			c.setAttribute('display', 'none');
			c.style.display = 'none';
			svg.appendChild(c);
			return c;
		};
		const dotPrimary = makeDot(mode === 'jitter' ? '#f59e0b' : '#38bdf8');
		const dotIcmp2 = (mode !== 'jitter' && hasIcmp2) ? makeDot('#34d399') : null;
		const dotUdp = (mode !== 'jitter' && hasUdp) ? makeDot('#a855f7') : null;

		const hit = document.createElementNS(ns, 'rect');
		hit.setAttribute('x', String(padL));
		hit.setAttribute('y', String(padT));
		hit.setAttribute('width', String(plotW));
		hit.setAttribute('height', String(b2Bot - padT));
		hit.setAttribute('fill', 'transparent');
		hit.style.cursor = (isAgg && typeof onSelectTs === 'function') ? 'pointer' : 'crosshair';
		const setVis = function(el, show) {
			if (!el) return;
			el.setAttribute('display', show ? 'inline' : 'none');
			el.style.display = show ? '' : 'none';
		};
		const hideHover = function() {
			setVis(guide, false);
			setVis(dotPrimary, false);
			setVis(dotIcmp2, false);
			setVis(dotUdp, false);
		};
		const onMove = function(ev) {
			const rectBox = svg.getBoundingClientRect();
			if (!rectBox || !rectBox.width) return;
			const clientX = (ev.touches && ev.touches[0]) ? ev.touches[0].clientX : ev.clientX;
			const svgX = ((clientX - rectBox.left) / rectBox.width) * W;
			const frac = Math.max(0, Math.min(1, (svgX - padL) / plotW));
			const idx = Math.min(n - 1, Math.round(frac * (n - 1)));
			const pt = pts[idx];
			if (!pt) return;
			const gx = xFor(idx);
			guide.setAttribute('x1', gx.toFixed(1));
			guide.setAttribute('x2', gx.toFixed(1));
			setVis(guide, true);
			const scnt = Number(pt.samples) || 0;
			const isNoData = (pt.code === 'NO_DATA' || scnt === 0);
			if (isNoData) {
				setVis(dotPrimary, false);
				setVis(dotIcmp2, false);
				setVis(dotUdp, false);
			} else {
				const pv = mode === 'jitter' ? (Number(pt.jitter_ms) || 0) : (Number(pt.icmp_ms) || 0);
				if (pv > 0) {
					dotPrimary.setAttribute('cx', gx.toFixed(1));
					dotPrimary.setAttribute('cy', yFor(pv).toFixed(1));
					setVis(dotPrimary, true);
				} else {
					setVis(dotPrimary, false);
				}
				if (dotIcmp2) {
					const i2v = Number(pt.icmp2_ms) || 0;
					if (i2v > 0) {
						dotIcmp2.setAttribute('cx', gx.toFixed(1));
						dotIcmp2.setAttribute('cy', yFor(i2v).toFixed(1));
						setVis(dotIcmp2, true);
					} else {
						setVis(dotIcmp2, false);
					}
				}
				if (dotUdp) {
					const uv = Number(pt.udp_ms) || 0;
					if (uv > 0) {
						dotUdp.setAttribute('cx', gx.toFixed(1));
						dotUdp.setAttribute('cy', yFor(uv).toFixed(1));
						setVis(dotUdp, true);
					} else {
						setVis(dotUdp, false);
					}
				}
			}
			if (inspectEl) {
				if (isNoData) {
					inspectEl.textContent = _t('%s • Sem coleta neste período').replace('%s', pt.label || '—');
				} else {
					const _cTParts = (self._netwatchLastStatus && self._netwatchLastStatus.targets_raw)
						? String(self._netwatchLastStatus.targets_raw).split(';').filter(Boolean).map(function(e) { return (e.split('|')[0] || '').trim(); }).filter(Boolean)
						: [];
					const _cP1 = _cTParts[0] || '1.1.1.1';
					const _cP2 = _cTParts[1] || '8.8.8.8';
					const drp = Number(pt.drops) || 0;
					const loss = Number(pt.loss_pct || 0);
					const i2 = Number(pt.icmp2_ms) > 0 ? (' • ' + _cP2 + ' ' + Number(pt.icmp2_ms).toFixed(1) + 'ms') : '';
					const ud = Number(pt.udp_ms) > 0 ? (' • UDP ' + Number(pt.udp_ms).toFixed(1) + 'ms') : '';
					const availPart = isAgg ? (' • ' + _t('%s% online').replace('%s', Math.max(0, 100 - loss).toFixed(loss > 0 && loss < 1 ? 2 : 1))) : (' • ' + pt.code);
					const drpPart = drp > 0 ? (scnt > 1 ? (' (' + drp + 's/' + scnt + 's)') : (' ' + _t('(%ss perdidos)').replace('%s', drp))) : '';
					inspectEl.textContent = (pt.label || '—') + availPart + ' • ' + _cP1 + ' ' + Number(pt.icmp_ms || 0).toFixed(1) + 'ms' + i2 + ud +
						' • ' + _t('Jitter %sms • Perda %s%').replace('%s', Number(pt.jitter_ms || 0).toFixed(1)).replace('%s', loss.toFixed(1)) + drpPart;
				}
			}
		};
		hit.addEventListener('mousemove', onMove);
		hit.addEventListener('touchstart', onMove, { passive: true });
		hit.addEventListener('mouseleave', hideHover);
		if (isAgg && typeof onSelectTs === 'function' && loupeRng) {
			hit.addEventListener('click', function(ev) {
				const rectBox = svg.getBoundingClientRect();
				if (!rectBox || !rectBox.width) return;
				const svgX = ((ev.clientX - rectBox.left) / rectBox.width) * W;
				const frac = Math.max(0, Math.min(1, (svgX - padL) / plotW));
				onSelectTs(Math.round(loupeRng.dataStartTs + frac * loupeRng.winSpan));
			});
		}
		svg.appendChild(hit);

		return svg;
	},
	_netwatchSyncLiveTimer: function(running) {
		const self = this;
		if (running && !this._netwatchLiveTimer) {
			this._netwatchLiveTimer = window.setInterval(function() {
				if (typeof document !== 'undefined' && document.hidden) return;
				const card = document.getElementById('ex-netwatch-section');
				if (!card || !document.body.contains(card) || !self._netwatchLastStatus || !self._netwatchLastStatus.running) {
					window.clearInterval(self._netwatchLiveTimer);
					self._netwatchLiveTimer = null;
					return;
				}
				const isExpanded = !card.classList.contains('is-collapsed') && !card.classList.contains('ark-v2-panel-hidden');
				if (isExpanded) {
					self.refreshNetwatchSummary(self.currentData, true);
				}
			}, 3000);
		} else if (!running && this._netwatchLiveTimer) {
			window.clearInterval(this._netwatchLiveTimer);
			this._netwatchLiveTimer = null;
		}
	},
	_netwatchRenderDashboardState: function(statusObj, historyObj) {
		const _t = (typeof window !== 'undefined' && typeof window._t === 'function')
			? window._t
			: (typeof globalThis !== 'undefined' && typeof globalThis._t === 'function' ? globalThis._t : function(s) { return s; });
		if (!statusObj) return;
		this._netwatchLastStatus = statusObj;
		if (historyObj) this._netwatchLastHistory = historyObj;
		const hist = historyObj || this._netwatchLastHistory || { points: [], outages: [] };

		const verdict = statusObj.verdict || {};
		const hw = statusObj.hardware || {};
		const summary = statusObj.summary || {};
		const targets = Array.isArray(statusObj.targets) ? statusObj.targets : [];
		const incidents = Array.isArray(statusObj.incidents) ? statusObj.incidents : [];
		const running = !!statusObj.running;
		const completed = !!statusObj.completed;
		const probeMode = statusObj.probe_mode || 'both';
		const totalInc = Number(summary.total_incidents) || 0;
		const vMeta = this._netwatchVerdictMeta(verdict.code || (running ? 'HEALTHY' : 'IDLE'), totalInc, running);

		this._netwatchSyncLiveTimer(running);

		const topPill = document.getElementById('ex-v2-pill-netwatch');
		if (topPill) {
			if (running) {
				if (vMeta.cls === 'danger') {
					topPill.textContent = _t('🔴 Queda ativa');
				} else if (vMeta.cls === 'warn') {
					topPill.textContent = _t('⚠️ Oscilando');
				} else {
					topPill.textContent = totalInc > 0 ? _t('🟢 Estável (%s reg.)').replace('%s', totalInc) : _t('🟢 Online 1s');
				}
			} else if (completed) {
				topPill.textContent = _t('Concluído (%s)').replace('%s', totalInc);
			} else {
				topPill.textContent = totalInc > 0 ? _t('%s reg.').replace('%s', totalInc) : _t('Pronto');
			}
		}

		const cardPill = document.getElementById('ex-netwatch-status-pill');
		if (cardPill) {
			cardPill.className = 'ex-pill ' + (vMeta.cls === 'danger' ? 'offline' : (vMeta.cls === 'ok' ? 'online' : 'standby'));
			cardPill.textContent = completed && !running ? _t('CONCLUÍDO') : vMeta.badge;
		}
		const hwBadge = document.getElementById('ex-netwatch-hw-badge');
		if (hwBadge) {
			const ramKb = Math.round((Number(hw.ram_bytes) || 0) / 1024);
			hwBadge.textContent = _t(hw.label || 'RAM Circular') + (ramKb > 0 ? (' • ' + ramKb + ' KB') : '');
		}

		const banner = document.getElementById('ex-netwatch-verdict-banner');
		if (banner) {
			banner.className = 'ex-netwatch-verdict is-' + vMeta.cls;
			const remStr = (running && Number(statusObj.remaining_sec) > 0) ? (' • ' + _t('Resta %s').replace('%s', this._netwatchFmtSec(statusObj.remaining_sec))) : '';
			const wanTraffic = (verdict.wan_rx_mbps !== undefined) ? (' • WAN: ↓' + Number(verdict.wan_rx_mbps || 0).toFixed(1) + ' / ↑' + Number(verdict.wan_tx_mbps || 0).toFixed(1) + ' Mbps') : '';
			const traceText = (verdict.trace_hint && verdict.code && verdict.code !== 'HEALTHY' && verdict.code !== 'IDLE') ? (' • ' + _t(verdict.trace_hint)) : '';
			banner.replaceChildren(
				E('div', { class: 'ex-netwatch-verdict-main' }, [
					E('span', { class: 'ex-netwatch-verdict-icon' }, [vMeta.icon]),
					E('div', { style: 'min-width:0;' }, [
						E('strong', { style: 'display:block;font-size:13.5px;' }, [verdict.text ? _t(verdict.text) : _t('Aguardando início ou primeira sonda')]),
						E('small', { class: 'ex-muted' }, [
							_t('Amostras: %s • Incidentes: %s • Pior vácuo: %s • Jitter médio: %s ms')
								.replace('%s', summary.total_samples || 0)
								.replace('%s', totalInc)
								.replace('%s', this._netwatchFmtSec(summary.worst_gap_sec || 0))
								.replace('%s', Number(summary.avg_jitter_ms || 0).toFixed(1)) +
							remStr + wanTraffic + traceText
						])
					])
				]),
				E('div', { class: 'ex-netwatch-profiles' }, this._netwatchComputeAppProfiles(targets).map(function(p) {
					return E('span', { class: 'ex-pill ' + p.cls + ' ex-netwatch-profile-pill' }, [p.label + ': ' + p.state]);
				}))
			);
		}

		const toggleBtn = document.getElementById('ex-netwatch-toggle-btn');
		if (toggleBtn) {
			toggleBtn.className = 'btn cbi-button ' + (running ? 'cbi-button-negative' : 'cbi-button-positive');
			toggleBtn.textContent = running ? _t('⏹ Parar Monitoramento') : _t('▶ Iniciar Monitoramento');
		}

		const modeSel = document.getElementById('ex-netwatch-mode-sel');
		const durInput = document.getElementById('ex-netwatch-duration-input');
		const probeModeSel = document.getElementById('ex-netwatch-probemode-sel');
		const wanSel = document.getElementById('ex-netwatch-wan-sel');
		if (modeSel && document.activeElement !== modeSel && statusObj.mode) modeSel.value = statusObj.mode;
		if (durInput && document.activeElement !== durInput && statusObj.duration_value) {
			durInput.value = String(statusObj.duration_value);
			durInput.style.display = (statusObj.mode === 'continuous') ? 'none' : '';
		}
		if (probeModeSel && document.activeElement !== probeModeSel && statusObj.probe_mode) {
			probeModeSel.value = statusObj.probe_mode;
		}
		if (wanSel && document.activeElement !== wanSel && statusObj.wan_iface) {
			const wVal = String(statusObj.wan_iface);
			const opts = wanSel.options || wanSel.children || [];
			let hasOpt = false;
			for (let oi = 0; oi < opts.length; oi++) {
				const ov = opts[oi] && (opts[oi].value !== undefined ? opts[oi].value : (opts[oi].attrs && opts[oi].attrs.value));
				if (ov === wVal) { hasOpt = true; break; }
			}
			if (!hasOpt && typeof wanSel.appendChild === 'function') {
				wanSel.appendChild(E('option', { value: wVal }, [wVal.toUpperCase()]));
			}
			wanSel.value = wVal;
		}

		// Sync chart legend labels with configured targets (NW-11)
		const parsedCfgTargets = this._netwatchParseTargets(statusObj.targets_raw);
		const legP1 = document.getElementById('ex-netwatch-leg-p1');
		const legP2 = document.getElementById('ex-netwatch-leg-p2');
		const legUdp = document.getElementById('ex-netwatch-leg-udp');
		if (legP1) legP1.textContent = '━━ ' + ((parsedCfgTargets[0] && parsedCfgTargets[0].host) || '1.1.1.1') + ' ICMP';
		if (legP2) legP2.textContent = '━━ ' + ((parsedCfgTargets[1] && parsedCfgTargets[1].host) || '8.8.8.8') + ' ICMP';
		if (legUdp) legUdp.textContent = '╌╌ UDP (:' + ((parsedCfgTargets[0] && parsedCfgTargets[0].port) || 53) + ')';

		// Render targets table
		const tbody = document.getElementById('ex-netwatch-targets-tbody');
		if (tbody) {
			if (!targets.length) {
				const parsed = this._netwatchParseTargets(statusObj.targets_raw);
				tbody.replaceChildren.apply(tbody, parsed.map(function(t) {
					return E('tr', { class: 'tr cbi-section-table-row' }, [
						E('td', { class: 'td' }, [E('strong', {}, [t.label]), E('small', { class: 'ex-muted', style: 'display:block;' }, [t.host])]),
						E('td', { class: 'td' }, [E('span', { class: 'ex-pill standby' }, [_t('AGUARDANDO')])]),
						E('td', { class: 'td' }, ['—']),
						E('td', { class: 'td' }, ['—']),
						E('td', { class: 'td' }, ['—']),
						E('td', { class: 'td' }, ['0%']),
						E('td', { class: 'td' }, ['—'])
					]);
				}));
			} else {
				tbody.replaceChildren.apply(tbody, targets.map(function(t) {
					const stCls = t.state === 'online' ? 'online' : (t.state === 'down' ? 'offline' : 'standby');
					const stLbl = t.state === 'online' ? _t('ONLINE') : (t.state === 'down' ? _t('QUEDA') : _t('OSCILANDO'));
					const icmpStr = (t.proto === 'udp') ? 'N/A' : (Number(t.icmp_ms) > 0 ? (Number(t.icmp_ms).toFixed(1) + ' ms (P95 ' + Number(t.p95_ms || 0).toFixed(0) + ')') : _t('FALHA'));
					const udpStr = (t.proto === 'icmp') ? 'N/A' : (Number(t.udp_ms) > 0 ? (Number(t.udp_ms).toFixed(1) + ' ms (:' + t.port + (t.udp_detail && t.udp_detail !== 'OK' ? ' ' + t.udp_detail : '') + ')') : ('TIMEOUT (:' + t.port + ')'));
					const lossStr = 'ICMP ' + Number(t.icmp_loss_pct || 0).toFixed(1) + '%' + (t.proto === 'icmp' ? '' : (' • UDP ' + Number(t.udp_loss_pct || 0).toFixed(1) + '%')) + ((Number(t.recent_samples) >= 10 && (Number(t.icmp_loss_pct) > 0 || Number(t.udp_loss_pct) > 0) && Number(t.recent_loss_pct) === 0) ? ' • 60s: 0%' : '');
					const ttlStr = (Number(t.ttl) > 0 ? ('TTL ' + t.ttl) : '—') + (Number(t.ttl_shifts) > 0 ? (' ' + (Number(t.ttl_shifts) === 1 ? _t('(%s desvio)') : _t('(%s desvios)')).replace('%s', t.ttl_shifts)) : '');
					return E('tr', { class: 'tr cbi-section-table-row' }, [
						E('td', { class: 'td' }, [
							E('strong', {}, [t.label || t.host]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [t.host + (t.is_gateway ? (' • ' + _t('Gateway/ONT')) : '')])
						]),
						E('td', { class: 'td' }, [E('span', { class: 'ex-pill ' + stCls }, [stLbl])]),
						E('td', { class: 'td' }, [icmpStr]),
						E('td', { class: 'td' }, [udpStr]),
						E('td', { class: 'td' }, [Number(t.jitter_ms || 0).toFixed(1) + ' ms']),
						E('td', { class: 'td' }, [lossStr + (Number(t.max_gap_sec) > 0 ? (' • ' + _t('Gap %ss').replace('%s', t.max_gap_sec)) : '')]),
						E('td', { class: 'td' }, [ttlStr])
					]);
				}));
			}
		}

		// Pattern cadence & accurate window stats strip
		const self = this;
		const pts = hist.points || [];
		const isAgg = this._netwatchIsAggregated(pts, hist.slot_sec);
		const dropInfo = this._netwatchAnalyzeDrops(pts, incidents);
		const rawEvents = Array.isArray(hist.events) ? hist.events : [];
		const cadence = this._netwatchAnalyzeCadence(rawEvents, incidents);
		const patBar = document.getElementById('ex-netwatch-pattern-bar');
		if (patBar) {
			const spanLabel = this._netwatchFmtSec(dropInfo.activeSamples || 0);
			const lossPctNum = dropInfo.activeSamples > 0 ? ((dropInfo.totalDrops * 100) / dropInfo.activeSamples) : 0;
			const lossPctWin = lossPctNum.toFixed(2);
			const effMedDt = cadence.medianDt || dropInfo.medianGapSec;
			if (cadence.periodicLockPct >= 60 && cadence.totalIntervals >= 3 && effMedDt > 0) {
				const availPct = Math.max(0, 100 - lossPctNum).toFixed(2);
				patBar.className = 'ex-netwatch-pattern-bar ' + (lossPctNum < 5.0 ? 'has-warn' : 'has-drops');
				const patSpan = E('span', {}, []);
				patSpan.textContent = _t('⏱ PAUSA PERIÓDICA A CADA ~%ss: %s quedas (~%ss cada, %s% no ciclo de %ss) em %s • %s% online • Clique no gráfico para mover a Lupa 1s')
					.replace('%s', effMedDt)
					.replace('%s', cadence.totalEvents)
					.replace('%s', cadence.typicalDurSec || 3)
					.replace('%s', cadence.periodicLockPct)
					.replace('%s', effMedDt)
					.replace('%s', spanLabel)
					.replace('%s', availPct);
				patBar.replaceChildren(patSpan);
				if (this._netwatchZoomCenterTs) {
					patBar.appendChild(E('button', {
						type: 'button',
						class: 'ex-mini-button',
						style: 'padding:2px 8px;min-height:24px;font-size:11px;',
						click: function() {
							self._netwatchZoomCenterTs = 0;
							self._netwatchRenderDashboardState(self._netwatchLastStatus, self._netwatchLastHistory);
						}
					}, [_t('↺ Voltar ao vivo')]));
				}
			} else if (dropInfo.totalDrops > 0) {
				if (isAgg && lossPctNum < 5.0) {
					const availPct = Math.max(0, 100 - lossPctNum).toFixed(2);
					patBar.className = 'ex-netwatch-pattern-bar has-warn';
					patBar.textContent = _t('🟠 %s% online • %ss com perda (%s% de %s monitorados)')
						.replace('%s', availPct)
						.replace('%s', dropInfo.totalDrops)
						.replace('%s', lossPctWin)
						.replace('%s', spanLabel) +
						(effMedDt ? (' • ' + _t('Ritmo médio: ~%ss').replace('%s', effMedDt)) : '') +
						(dropInfo.lastLabel ? (' • ' + _t('Última: %s').replace('%s', dropInfo.lastLabel)) : '');
				} else {
					patBar.className = 'ex-netwatch-pattern-bar has-drops';
					patBar.textContent = _t('🔴 %ss com perda na janela (%s% de %s monitorados)')
						.replace('%s', dropInfo.totalDrops)
						.replace('%s', lossPctWin)
						.replace('%s', spanLabel) +
						(effMedDt ? (' • ' + _t('Ritmo médio entre quedas: ~%ss').replace('%s', effMedDt)) : '') +
						(dropInfo.lastLabel ? (' • ' + _t('Última: %s').replace('%s', dropInfo.lastLabel)) : '');
				}
			} else if (dropInfo.activeSamples > 0) {
				patBar.className = 'ex-netwatch-pattern-bar is-clean';
				patBar.textContent = _t('🟢 Zero perdas em %s monitorados nesta janela (100% entregue)').replace('%s', spanLabel);
			} else {
				patBar.className = 'ex-netwatch-pattern-bar';
				patBar.textContent = _t('⏳ Aguardando amostras em 1s para análise de ritmo e quedas.');
			}
		}

		// Render timeline & latency SVG charts
		const timelineWrap = document.getElementById('ex-netwatch-timeline-wrap');
		const inspectEl = document.getElementById('ex-netwatch-timeline-inspect');
		const chartWrap = document.getElementById('ex-netwatch-chart-wrap');
		const onSelectZoomTs = function(ts) {
			self._netwatchZoomCenterTs = ts;
			self._netwatchRenderDashboardState(self._netwatchLastStatus, self._netwatchLastHistory);
		};
		if (timelineWrap) {
			timelineWrap.replaceChildren(this._netwatchRenderTimelineSvg(pts, inspectEl, hist.slot_sec, hist));
		}
		if (chartWrap) {
			chartWrap.replaceChildren(this._netwatchRenderChartSvg(pts, this._netwatchChartMode || 'latency', probeMode, inspectEl, hist.slot_sec, hist, onSelectZoomTs));
		}

		// Render incidents table
		const incBody = document.getElementById('ex-netwatch-incidents-tbody');
		if (incBody) {
			if (!incidents.length) {
				incBody.replaceChildren(E('tr', { class: 'tr' }, [
					E('td', { class: 'td', colspan: '6', style: 'text-align:center;color:var(--text-muted);padding:14px;' }, [
						_t('Nenhuma interrupção ou perda relevante registrada até o momento.')
					])
				]));
			} else {
				incBody.replaceChildren.apply(incBody, incidents.slice(0, 20).map(L.bind(function(ev) {
					const sevCls = (ev.code === 'ISP_OUTAGE' || ev.code === 'ONT_GATEWAY_DOWN' || ev.code === 'LOCAL_LINK_FLAP' || ev.code === 'PPPOE_SESSION_RESET') ? 'offline' : 'standby';
					return E('tr', { class: 'tr cbi-section-table-row' }, [
						E('td', { class: 'td' }, [
							E('strong', {}, [(ev.start_iso || '—') + ' → ' + (ev.ongoing ? _t('AGORA') : (ev.end_iso || '—'))]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Duração: %s').replace('%s', this._netwatchFmtSec(ev.duration_sec || 0))])
						]),
						E('td', { class: 'td' }, [E('span', { class: 'ex-pill ' + sevCls }, [ev.code || _t('EVENTO')])]),
						E('td', { class: 'td' }, [(ev.affected || '—') + ' (' + (ev.proto || 'ICMP') + ')']),
						E('td', { class: 'td' }, [_t('%s% • Pico %sms / Jit %sms').replace('%s', Number(ev.loss_pct || 0)).replace('%s', Number(ev.peak_ms || 0).toFixed(0)).replace('%s', Number(ev.max_jitter_ms || 0).toFixed(1))]),
						E('td', { class: 'td' }, [ev.wan_mbps || '—']),
						E('td', { class: 'td' }, [
							E('span', {}, [ev.summary ? _t(ev.summary) : '—']),
							ev.trace_hint ? E('small', { class: 'ex-muted', style: 'display:block;' }, [_t(ev.trace_hint)]) : ''
						])
					]);
				}, this)));
			}
		}
	},
	refreshNetwatchSummary: function(data, forceHistory) {
		const self = this;
		const nowMs = Date.now();
		const card = document.getElementById('ex-netwatch-section');
		const isExpanded = card && !card.classList.contains('is-collapsed') && !card.classList.contains('ark-v2-panel-hidden');
		const running = !!(this._netwatchLastStatus && this._netwatchLastStatus.running);
		const minGap = isExpanded ? (running ? 2500 : 3000) : 12000;
		if (!forceHistory && this._netwatchLastFetchTs && (nowMs - this._netwatchLastFetchTs) < minGap) return Promise.resolve();
		if (this._netwatchFetchInFlight) return Promise.resolve();
		this._netwatchFetchInFlight = true;
		this._netwatchLastFetchTs = nowMs;

		const win = this._netwatchWindow || '5m';
		const reqs = [
			safe(fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-status']), {})
		];
		if (isExpanded || forceHistory) {
			reqs.push(safe(fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-history', win]), {}));
		}
		return Promise.all(reqs).then(function(res) {
			let st = null, hist = null;
			try { st = JSON.parse((res[0] && res[0].stdout) || '{}'); } catch(e) {}
			if (res[1]) {
				try { hist = JSON.parse((res[1] && res[1].stdout) || '{}'); } catch(e) {}
			}
			if (st && st.timestamp !== undefined) {
				self._netwatchRenderDashboardState(st, hist);
			}
		}).finally(function() {
			self._netwatchFetchInFlight = false;
		});
	},
	_netwatchToggleMonitoring: function(btn) {
		const self = this;
		const running = !!(this._netwatchLastStatus && this._netwatchLastStatus.running);
		if (btn) btn.disabled = true;
		if (running) {
			return fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-stop']).then(function(r) {
				if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao parar monitoramento'));
				let st = null;
				try { st = JSON.parse(r.stdout || ''); } catch(e) {}
				if (st && typeof st === 'object' && Object.keys(st).length > 0) {
					self._netwatchRenderDashboardState(st, null);
				}
				ui.addNotification(null, E('p', {}, [_t('Monitoramento de estabilidade pausado. Histórico e incidentes preservados.')]), 'info');
			}).catch(function(e) {
				ui.addNotification(null, E('p', {}, [_t('Erro ao parar monitoramento: %s').replace('%s', _t((e && e.message) ? e.message : String(e)))]), 'danger');
			}).finally(function() { if (btn) btn.disabled = false; });
		}
		const modeEl = document.getElementById('ex-netwatch-mode-sel');
		const durEl = document.getElementById('ex-netwatch-duration-input');
		const pModeEl = document.getElementById('ex-netwatch-probemode-sel');
		const wanEl = document.getElementById('ex-netwatch-wan-sel');
		const mode = (modeEl && modeEl.value) || 'continuous';
		const rawDur = (durEl && durEl.value) ? parseInt(durEl.value, 10) : 60;
		let durNum = isNaN(rawDur) ? 60 : rawDur;
		if (mode === 'hours') durNum = Math.min(720, Math.max(1, durNum));
		else if (mode === 'seconds') durNum = Math.min(604800, Math.max(5, durNum));
		else durNum = Math.min(604800, Math.max(1, durNum));
		const dur = String(durNum);
		const wanIf = (wanEl && wanEl.value) || 'auto';
		const pMode = (pModeEl && pModeEl.value) || 'both';
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-start', mode, dur, '1', wanIf, pMode]).then(function(r) {
			if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao iniciar monitoramento'));
			let st = null;
			try { st = JSON.parse(r.stdout || ''); } catch(e) {}
			if (st && typeof st === 'object' && Object.keys(st).length > 0) {
				self._netwatchRenderDashboardState(st, null);
			}
			self.refreshNetwatchSummary(self.currentData, true);
			ui.addNotification(null, E('p', {}, [_t('Monitoramento contínuo 1s iniciado com sucesso!')]), 'info');
		}).catch(function(e) {
			ui.addNotification(null, E('p', {}, [_t('Erro ao iniciar monitoramento: %s').replace('%s', _t((e && e.message) ? e.message : String(e)))]), 'danger');
		}).finally(function() { if (btn) btn.disabled = false; });
	},
	_netwatchProbeOnce: function(btn) {
		const self = this;
		if (btn) { btn.disabled = true; btn.textContent = _t('Sondando…'); }
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-probe-once']).then(function(r) {
			if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha na sonda imediata'));
			let st = null;
			try { st = JSON.parse(r.stdout || ''); } catch(e) {}
			if (st && typeof st === 'object' && Object.keys(st).length > 0) {
				self._netwatchRenderDashboardState(st, null);
			}
			return self.refreshNetwatchSummary(self.currentData, true);
		}).catch(function(e) {
			ui.addNotification(null, E('p', {}, [_t('Falha na sonda imediata: %s').replace('%s', _t((e && e.message) ? e.message : String(e)))]), 'danger');
		}).finally(function() {
			if (btn) { btn.disabled = false; btn.textContent = _t('⚡ Sondar Agora (1x)'); }
		});
	},
	_netwatchCopyIspReport: function() {
		const st = this._netwatchLastStatus || {};
		const sum = st.summary || {};
		const incs = Array.isArray(st.incidents) ? st.incidents : [];
		const lines = [
			_t('=== RELATÓRIO TÉCNICO DE ESTABILIDADE (ARK ROUTER) ==='),
			_t('Data/Hora: %s').replace('%s', new Date().toLocaleString()),
			_t('Cadência: 1s fixo | Amostras coletadas: %s | Incidentes: %s').replace('%s', sum.total_samples || 0).replace('%s', sum.total_incidents || 0),
			_t('Pior período sem resposta: %s | Jitter médio: %s ms').replace('%s', this._netwatchFmtSec(sum.worst_gap_sec || 0)).replace('%s', Number(sum.avg_jitter_ms || 0).toFixed(1)),
			''
		];
		if (!incs.length) {
			lines.push(_t('Nenhuma queda registrada na janela atual.'));
		} else {
			lines.push(_t('--- Ocorrências Registradas ---'));
			incs.slice(0, 20).forEach(function(ev) {
				lines.push('[' + (ev.start_iso || '') + ' -> ' + (ev.end_iso || '') + ' | ' + (ev.duration_sec || 0) + 's] ' +
					(ev.code || '') + ' | ' + _t('Alvos: %s (%s) | Perda: %s%').replace('%s', ev.affected || '').replace('%s', ev.proto || '').replace('%s', ev.loss_pct || 0) + ' | ' + (ev.summary ? _t(ev.summary) : ''));
			});
		}
		const txt = lines.join('\n');
		if (navigator.clipboard && navigator.clipboard.writeText) {
			navigator.clipboard.writeText(txt).then(function() {
				ui.addNotification(null, E('p', {}, [_t('Resumo diagnóstico copiado para enviar ao suporte ou operadora!')]), 'info');
			}, function() {
				ui.addNotification(null, E('p', {}, [_t('Resumo pronto — selecione e copie manualmente no modal expandido.')]), 'warning');
			});
		} else {
			ui.addNotification(null, E('p', {}, [_t('Clipboard indisponível neste navegador; use Exportar Excel (.xlsx).')]), 'warning');
		}
	},
	_netwatchParseCsvLine: function(line) {
		const out = [];
		let cur = '';
		let inQ = false;
		for (let i = 0; i < line.length; i++) {
			const ch = line.charAt(i);
			if (inQ) {
				if (ch === '"') {
					if (i + 1 < line.length && line.charAt(i + 1) === '"') {
						cur += '"';
						i++;
					} else {
						inQ = false;
					}
				} else {
					cur += ch;
				}
			} else if (ch === '"') {
				inQ = true;
			} else if (ch === ',') {
				out.push(cur);
				cur = '';
			} else {
				cur += ch;
			}
		}
		out.push(cur);
		return out;
	},
	_netwatchFmtDateTime: function(epoch, fallbackHms) {
		const ep = Number(epoch);
		if (!Number.isFinite(ep) || ep <= 0) return fallbackHms || '—';
		const d = new Date(ep * 1000);
		if (Number.isNaN(d.getTime())) return fallbackHms || String(epoch);
		const pad = function(n) { return n < 10 ? '0' + n : String(n); };
		return pad(d.getDate()) + '/' + pad(d.getMonth() + 1) + '/' + d.getFullYear() + ' ' +
			pad(d.getHours()) + ':' + pad(d.getMinutes()) + ':' + pad(d.getSeconds());
	},
	_netwatchXmlEsc: function(val) {
		return String(val == null ? '' : val)
			.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, '')
			.replace(/&/g, '&amp;')
			.replace(/</g, '&lt;')
			.replace(/>/g, '&gt;')
			.replace(/"/g, '&quot;')
			.replace(/'/g, '&apos;');
	},
	_netwatchUtf8Bytes: function(str) {
		if (typeof TextEncoder !== 'undefined') return new TextEncoder().encode(str);
		const bytes = [];
		for (let i = 0; i < str.length; i++) {
			let c = str.charCodeAt(i);
			if (c < 0x80) {
				bytes.push(c);
			} else if (c < 0x800) {
				bytes.push(0xC0 | (c >> 6), 0x80 | (c & 0x3F));
			} else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < str.length) {
				const c2 = str.charCodeAt(++i);
				const cp = 0x10000 + (((c & 0x3FF) << 10) | (c2 & 0x3FF));
				bytes.push(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
			} else {
				bytes.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 0x3F), 0x80 | (c & 0x3F));
			}
		}
		return new Uint8Array(bytes);
	},
	_netwatchZipStore: function(entries) {
		const self = this;
		if (!this._netwatchCrcTable) {
			const tbl = new Uint32Array(256);
			for (let n = 0; n < 256; n++) {
				let c = n;
				for (let k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
				tbl[n] = c >>> 0;
			}
			this._netwatchCrcTable = tbl;
		}
		const tbl = this._netwatchCrcTable;
		const crc32 = function(u8) {
			let c = 0xFFFFFFFF;
			for (let i = 0; i < u8.length; i++) c = tbl[(c ^ u8[i]) & 0xFF] ^ (c >>> 8);
			return (c ^ 0xFFFFFFFF) >>> 0;
		};
		const now = new Date();
		const dosTime = ((now.getHours() & 0x1F) << 11) | ((now.getMinutes() & 0x3F) << 5) | ((now.getSeconds() >> 1) & 0x1F);
		const dosDate = (((Math.max(1980, now.getFullYear()) - 1980) & 0x7F) << 9) | (((now.getMonth() + 1) & 0x0F) << 5) | (now.getDate() & 0x1F);

		const recs = [];
		let offset = 0;
		let cdSize = 0;
		for (let i = 0; i < entries.length; i++) {
			const nameU8 = self._netwatchUtf8Bytes(entries[i].name);
			const dataU8 = self._netwatchUtf8Bytes(entries[i].data);
			const crc = crc32(dataU8);
			recs.push({ nameU8: nameU8, dataU8: dataU8, crc: crc, offset: offset });
			offset += 30 + nameU8.length + dataU8.length;
			cdSize += 46 + nameU8.length;
		}
		const out = new Uint8Array(offset + cdSize + 22);
		const dv = new DataView(out.buffer);
		let pos = 0;
		for (let i = 0; i < recs.length; i++) {
			const r = recs[i];
			dv.setUint32(pos, 0x04034B50, true);
			dv.setUint16(pos + 4, 20, true);
			dv.setUint16(pos + 6, 0x0800, true);
			dv.setUint16(pos + 8, 0, true);
			dv.setUint16(pos + 10, dosTime, true);
			dv.setUint16(pos + 12, dosDate, true);
			dv.setUint32(pos + 14, r.crc, true);
			dv.setUint32(pos + 18, r.dataU8.length, true);
			dv.setUint32(pos + 22, r.dataU8.length, true);
			dv.setUint16(pos + 26, r.nameU8.length, true);
			dv.setUint16(pos + 28, 0, true);
			out.set(r.nameU8, pos + 30);
			out.set(r.dataU8, pos + 30 + r.nameU8.length);
			pos += 30 + r.nameU8.length + r.dataU8.length;
		}
		const cdStart = pos;
		for (let i = 0; i < recs.length; i++) {
			const r = recs[i];
			dv.setUint32(pos, 0x02014B50, true);
			dv.setUint16(pos + 4, 20, true);
			dv.setUint16(pos + 6, 20, true);
			dv.setUint16(pos + 8, 0x0800, true);
			dv.setUint16(pos + 10, 0, true);
			dv.setUint16(pos + 12, dosTime, true);
			dv.setUint16(pos + 14, dosDate, true);
			dv.setUint32(pos + 16, r.crc, true);
			dv.setUint32(pos + 20, r.dataU8.length, true);
			dv.setUint32(pos + 24, r.dataU8.length, true);
			dv.setUint16(pos + 28, r.nameU8.length, true);
			dv.setUint16(pos + 30, 0, true);
			dv.setUint16(pos + 32, 0, true);
			dv.setUint16(pos + 34, 0, true);
			dv.setUint16(pos + 36, 0, true);
			dv.setUint32(pos + 38, 0, true);
			dv.setUint32(pos + 42, r.offset, true);
			out.set(r.nameU8, pos + 46);
			pos += 46 + r.nameU8.length;
		}
		dv.setUint32(pos, 0x06054B50, true);
		dv.setUint16(pos + 4, 0, true);
		dv.setUint16(pos + 6, 0, true);
		dv.setUint16(pos + 8, recs.length, true);
		dv.setUint16(pos + 10, recs.length, true);
		dv.setUint32(pos + 12, cdSize, true);
		dv.setUint32(pos + 16, cdStart, true);
		dv.setUint16(pos + 20, 0, true);
		return out;
	},
	_netwatchBuildXlsx: function(csvText, statusObj) {
		const _t = (typeof window !== 'undefined' && typeof window._t === 'function')
			? window._t
			: (typeof globalThis !== 'undefined' && typeof globalThis._t === 'function' ? globalThis._t : function(s) { return s; });
		const self = this;
		const st = statusObj || {};
		const sum = st.summary || {};
		const lines = String(csvText || '').split(/\r?\n/);
		let exportedAt = '';
		let evTotalCount = null;
		let fnTotalCount = null;
		let section = '';
		const evRows = [];
		const fnRows = [];

		for (let i = 0; i < lines.length; i++) {
			const ln = lines[i];
			if (!ln) continue;
			if (ln.charAt(0) === '#') {
				const mExp = ln.match(/Forensic Export \(([^)]+)\)/);
				if (mExp) exportedAt = mExp[1];
				if (ln.indexOf('INCIDENTES DE QUEDA') !== -1) {
					section = 'events';
					const mEv = ln.match(/de\s+(\d+)\)/);
					if (mEv) evTotalCount = Number(mEv[1]);
				} else if (ln.indexOf('SERIE TEMPORAL') !== -1) {
					section = 'fine';
					const mFn = ln.match(/de\s+(\d+)\)/);
					if (mFn) fnTotalCount = Number(mFn[1]);
				}
				continue;
			}
			if (ln.indexOf('inicio_epoch,') === 0 || ln.indexOf('epoch,') === 0) continue;
			const cols = self._netwatchParseCsvLine(ln);
			if (section === 'events' && cols.length >= 6) evRows.push(cols);
			else if (section === 'fine' && cols.length >= 5) fnRows.push(cols);
		}
		if (evTotalCount === null) evTotalCount = evRows.length;
		if (fnTotalCount === null) fnTotalCount = fnRows.length;

		const colRef = function(idx0) {
			let n = idx0 + 1;
			let s = '';
			while (n > 0) {
				const r = (n - 1) % 26;
				s = String.fromCharCode(65 + r) + s;
				n = Math.floor((n - 1) / 26);
			}
			return s;
		};
		const cellStr = function(r, c, val, styleIdx) {
			return '<c r="' + colRef(c) + r + '" t="inlineStr" s="' + styleIdx + '"><is><t xml:space="preserve">' +
				self._netwatchXmlEsc(val) + '</t></is></c>';
		};
		const cellNum = function(r, c, val, styleIdx, fallbackStr) {
			const n = Number(val);
			if (val === '' || val == null || !Number.isFinite(n)) {
				return cellStr(r, c, fallbackStr != null ? fallbackStr : '—', styleIdx);
			}
			return '<c r="' + colRef(c) + r + '" s="' + styleIdx + '"><v>' + n + '</v></c>';
		};
		const codeStyle = function(code) {
			if (code === 'HEALTHY') return 11;
			if (code === 'ISP_OUTAGE' || code === 'ONT_GATEWAY_DOWN' || code === 'LOCAL_LINK_FLAP' || code === 'PPPOE_SESSION_RESET') return 9;
			if (code === 'IDLE' || code === 'NO_DATA') return 20;
			return 10;
		};
		const codeDesc = function(code) {
			const map = {
				ISP_OUTAGE: _t('Queda simultânea de alvos externos (Operadora/ISP)'),
				ONT_GATEWAY_DOWN: _t('Sem resposta do Gateway/ONT local e internet'),
				LOCAL_LINK_FLAP: _t('Oscilação física na porta WAN / cabo'),
				PPPOE_SESSION_RESET: _t('Reinício ou queda de sessão PPPoE'),
				UDP_THROTTLE_CGNAT: _t('Perda ou bloqueio seletivo em UDP (:53 / CGNAT)'),
				LOCAL_BUFFERBLOAT: _t('Latência elevada sob saturação local da WAN'),
				ROUTE_SHIFT: _t('Alteração de salto/TTL durante pico de latência'),
				TARGET_ONLY: _t('Falha isolada em um servidor específico'),
				DEGRADED: _t('Oscilação parcial ou perda moderada de pacotes'),
				HEALTHY: _t('Conexão estável sem perdas'),
				IDLE: _t('Monitor em pausa / aguardando coleta')
			};
			return map[code] || code || _t('Ocorrência registrada');
		};
		const buildSheet = function(opts) {
			const colsXml = opts.widths.map(function(w, idx) {
				return '<col min="' + (idx + 1) + '" max="' + (idx + 1) + '" width="' + w + '" customWidth="1"/>';
			}).join('');
			const paneXml = opts.freezeTop
				? '<sheetViews><sheetView workbookViewId="0"' + (opts.selected ? ' tabSelected="1"' : '') + '><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
				: '<sheetViews><sheetView workbookViewId="0"' + (opts.selected ? ' tabSelected="1"' : '') + '/></sheetViews>';
			const filterXml = opts.autoFilter ? '<autoFilter ref="' + opts.autoFilter + '"/>' : '';
			const mergesXml = opts.merges && opts.merges.length
				? '<mergeCells count="' + opts.merges.length + '">' + opts.merges.map(function(m) { return '<mergeCell ref="' + m + '"/>'; }).join('') + '</mergeCells>'
				: '';
			return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
				'<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
				paneXml +
				'<sheetFormatPr defaultRowHeight="20"/>' +
				'<cols>' + colsXml + '</cols>' +
				'<sheetData>' + opts.rowsXml.join('') + '</sheetData>' +
				filterXml + mergesXml +
				'</worksheet>';
		};

		// --- Sheet 1: Resumo ---
		const causeMap = {};
		for (let i = 0; i < evRows.length; i++) {
			const ev = evRows[i];
			const code = ev[5] || 'UNKNOWN';
			const dur = Number(ev[4]) || 0;
			const loss = Number(ev[8]) || 0;
			if (!causeMap[code]) causeMap[code] = { code: code, count: 0, totalDur: 0, maxDur: 0, lossSum: 0 };
			const cObj = causeMap[code];
			cObj.count++;
			cObj.totalDur += dur;
			if (dur > cObj.maxDur) cObj.maxDur = dur;
			cObj.lossSum += loss;
		}
		const causeList = Object.keys(causeMap).map(function(k) { return causeMap[k]; }).sort(function(a, b) {
			return b.count - a.count || b.totalDur - a.totalDur;
		});

		const targetsLabel = self._netwatchParseTargets(st.targets_raw).map(function(t) {
			return (t.label || t.host) + ' (' + t.host + ')';
		}).join(' • ') || '1.1.1.1 • 8.8.8.8';
		const verdictCode = (st.verdict && st.verdict.code) ? st.verdict.code : (evRows.length ? evRows[evRows.length - 1][5] : 'HEALTHY');
		const sumRows = [];
		sumRows.push('<row r="1" ht="30" customHeight="1">' +
			cellStr(1, 0, _t('ARK Router NetWatch — Relatório Forense de Estabilidade'), 1) +
			cellStr(1, 1, '', 1) + cellStr(1, 2, '', 1) + cellStr(1, 3, '', 1) + cellStr(1, 4, '', 1) + cellStr(1, 5, '', 1) +
			'</row>');
		sumRows.push('<row r="2" ht="20" customHeight="1">' +
			cellStr(2, 0, _t('Exportado em: %s  |  Cadência fixa: 1 segundo').replace('%s', exportedAt || self._netwatchFmtDateTime(Math.floor(Date.now() / 1000))), 19) +
			cellStr(2, 1, '', 19) + cellStr(2, 2, '', 19) + cellStr(2, 3, '', 19) + cellStr(2, 4, '', 19) + cellStr(2, 5, '', 19) +
			'</row>');
		sumRows.push('<row r="3" ht="10" customHeight="1"/>');
		sumRows.push('<row r="4" ht="24" customHeight="1">' +
			cellStr(4, 0, _t('Indicadores da Coleta e Exportação'), 2) +
			cellStr(4, 1, '', 2) + cellStr(4, 2, '', 2) + cellStr(4, 3, '', 2) + cellStr(4, 4, '', 2) + cellStr(4, 5, '', 2) +
			'</row>');
		const kv = [
			[_t('Diagnóstico Atual'), verdictCode, codeStyle(verdictCode), _t('Descrição'), codeDesc(verdictCode), 5],
			[_t('Incidentes Exportados'), evRows.length, 12, _t('Total no Histórico (RAM)'), evTotalCount, 12],
			[_t('Amostras 1s Exportadas'), fnRows.length, 12, _t('Total na Janela (RAM)'), fnTotalCount, 12],
			[_t('Pior Período Sem Resposta'), Number(sum.worst_gap_sec || 0), 13, _t('Jitter Médio Atual'), Number(Number(sum.avg_jitter_ms || 0).toFixed(1)), 15],
			[_t('Alvos Monitorados'), targetsLabel, 5, _t('Observação'), (evRows.length < evTotalCount || fnRows.length < fnTotalCount) ? _t('Recorte mais recente otimizado para entrega rápida via RPC') : _t('Histórico completo incluído nas abas'), 5]
		];
		for (let i = 0; i < kv.length; i++) {
			const rn = 5 + i;
			const item = kv[i];
			const cVal1 = typeof item[1] === 'number' ? cellNum(rn, 1, item[1], item[2]) : cellStr(rn, 1, item[1], item[2]);
			const cVal2 = typeof item[4] === 'number' ? cellNum(rn, 4, item[4], item[5]) : cellStr(rn, 4, item[4], item[5]);
			sumRows.push('<row r="' + rn + '" ht="22" customHeight="1">' +
				cellStr(rn, 0, item[0], 4) + cVal1 +
				cellStr(rn, 2, '', 5) + cellStr(rn, 3, item[3], 4) +
				cVal2 + cellStr(rn, 5, '', 5) +
				'</row>');
		}
		sumRows.push('<row r="10" ht="12" customHeight="1"/>');
		sumRows.push('<row r="11" ht="24" customHeight="1">' +
			cellStr(11, 0, _t('Distribuição de Incidentes Exportados por Causa'), 2) +
			cellStr(11, 1, '', 2) + cellStr(11, 2, '', 2) + cellStr(11, 3, '', 2) + cellStr(11, 4, '', 2) + cellStr(11, 5, '', 2) +
			'</row>');
		sumRows.push('<row r="12" ht="24" customHeight="1">' +
			cellStr(12, 0, _t('Classificação'), 3) +
			cellStr(12, 1, _t('Descrição Técnica'), 3) +
			cellStr(12, 2, _t('Ocorrências'), 3) +
			cellStr(12, 3, _t('Duração Total'), 3) +
			cellStr(12, 4, _t('Pior Queda'), 3) +
			cellStr(12, 5, _t('Perda Média'), 3) +
			'</row>');
		if (!causeList.length) {
			sumRows.push('<row r="13" ht="22" customHeight="1">' +
				cellStr(13, 0, 'HEALTHY', 11) +
				cellStr(13, 1, _t('Nenhuma queda ou oscilação registrada na janela exportada.'), 5) +
				cellNum(13, 2, 0, 12) + cellNum(13, 3, 0, 13) + cellNum(13, 4, 0, 13) + cellNum(13, 5, 0, 17) +
				'</row>');
		} else {
			for (let i = 0; i < causeList.length; i++) {
				const rn = 13 + i;
				const c = causeList[i];
				const z = i % 2 === 1;
				sumRows.push('<row r="' + rn + '" ht="21" customHeight="1">' +
					cellStr(rn, 0, c.code, codeStyle(c.code)) +
					cellStr(rn, 1, codeDesc(c.code), z ? 6 : 5) +
					cellNum(rn, 2, c.count, 12) +
					cellNum(rn, 3, c.totalDur, z ? 14 : 13) +
					cellNum(rn, 4, c.maxDur, z ? 14 : 13) +
					cellNum(rn, 5, Math.round(c.lossSum / c.count), z ? 18 : 17) +
					'</row>');
			}
		}
		const sheet1Xml = buildSheet({
			selected: true,
			freezeTop: false,
			widths: [26, 44, 15, 24, 24, 24],
			merges: ['A1:F1', 'A2:F2', 'A4:F4', 'B5:C5', 'E5:F5', 'B6:C6', 'E6:F6', 'B7:C7', 'E7:F7', 'B8:C8', 'E8:F8', 'B9:C9', 'E9:F9', 'A11:F11'],
			rowsXml: sumRows
		});

		// --- Sheet 2: Incidentes (mais recentes primeiro) ---
		const incHeaders = [_t('Data/Hora Início'), _t('Data/Hora Fim'), _t('Duração'), _t('Classificação'), _t('Alvos Afetados'), _t('Protocolo'), _t('Perda'), _t('Pico'), _t('Jitter'), _t('Tráfego WAN'), _t('Diagnóstico'), _t('Traceroute')];
		const incRowsXml = [
			'<row r="1" ht="26" customHeight="1">' + incHeaders.map(function(h, idx) { return cellStr(1, idx, h, 3); }).join('') + '</row>'
		];
		const evDesc = evRows.slice().reverse();
		for (let i = 0; i < evDesc.length; i++) {
			const rn = 2 + i;
			const ev = evDesc[i];
			const z = i % 2 === 1;
			const ts = z ? 6 : 5;
			const cs = z ? 21 : 20;
			const ws = z ? 8 : 7;
			incRowsXml.push('<row r="' + rn + '" ht="28" customHeight="1">' +
				cellStr(rn, 0, self._netwatchFmtDateTime(ev[0], ev[2]), cs) +
				cellStr(rn, 1, self._netwatchFmtDateTime(ev[1], ev[3]), cs) +
				cellNum(rn, 2, ev[4], z ? 14 : 13) +
				cellStr(rn, 3, ev[5] || '', codeStyle(ev[5])) +
				cellStr(rn, 4, ev[6] || '', ts) +
				cellStr(rn, 5, ev[7] || '', cs) +
				cellNum(rn, 6, ev[8], z ? 18 : 17) +
				cellNum(rn, 7, ev[9], z ? 16 : 15) +
				cellNum(rn, 8, ev[10], z ? 16 : 15) +
				cellStr(rn, 9, ev[11] || '', cs) +
				cellStr(rn, 10, ev[12] || '', ws) +
				cellStr(rn, 11, ev[13] || '', ws) +
				'</row>');
		}
		const sheet2Xml = buildSheet({
			selected: false,
			freezeTop: true,
			widths: [20, 20, 11, 22, 24, 11, 10, 11, 11, 22, 48, 46],
			autoFilter: 'A1:L' + Math.max(1, incRowsXml.length),
			rowsXml: incRowsXml
		});

		// --- Sheet 3: Série Temporal (cronológica, pronta para gráfico) ---
		const xlsxTargets = self._netwatchParseTargets(st.targets_raw);
		const xlsxP1 = (xlsxTargets[0] && xlsxTargets[0].host) || '1.1.1.1';
		const xlsxP2 = (xlsxTargets[1] && xlsxTargets[1].host) || '8.8.8.8';
		const tsHeaders = [_t('Data/Hora'), _t('Estado'), 'Ping ' + xlsxP1, 'Ping ' + xlsxP2, 'Ping UDP', _t('Jitter'), _t('Perda')];
		const tsRowsXml = [
			'<row r="1" ht="26" customHeight="1">' + tsHeaders.map(function(h, idx) { return cellStr(1, idx, h, 3); }).join('') + '</row>'
		];
		for (let i = 0; i < fnRows.length; i++) {
			const rn = 2 + i;
			const fn = fnRows[i];
			const z = i % 2 === 1;
			const msStyle = z ? 16 : 15;
			const pctStyle = z ? 18 : 17;
			const cs = z ? 21 : 20;
			tsRowsXml.push('<row r="' + rn + '">' +
				cellStr(rn, 0, self._netwatchFmtDateTime(fn[0], fn[1]), cs) +
				cellStr(rn, 1, fn[2] || '', codeStyle(fn[2])) +
				cellNum(rn, 2, fn[3], msStyle) +
				cellNum(rn, 3, fn[4], msStyle) +
				cellNum(rn, 4, fn[5], msStyle) +
				cellNum(rn, 5, fn[6], msStyle) +
				cellNum(rn, 6, fn[7], pctStyle) +
				'</row>');
		}
		const sheet3Xml = buildSheet({
			selected: false,
			freezeTop: true,
			widths: [20, 22, 14, 14, 14, 12, 11],
			autoFilter: 'A1:G' + Math.max(1, tsRowsXml.length),
			rowsXml: tsRowsXml
		});

		const contentTypesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
			'<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
			'<Default Extension="xml" ContentType="application/xml"/>' +
			'<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
			'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
			'<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
			'<Override PartName="/xl/worksheets/sheet3.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
			'<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>' +
			'</Types>';

		const rootRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
			'<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>' +
			'</Relationships>';

		const workbookXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
			'<bookViews><workbookView xWindow="0" yWindow="0" windowWidth="24000" windowHeight="14000"/></bookViews>' +
			'<sheets>' +
			'<sheet name="' + self._netwatchXmlEsc(_t('Resumo')) + '" sheetId="1" r:id="rId1"/>' +
			'<sheet name="' + self._netwatchXmlEsc(_t('Incidentes')) + '" sheetId="2" r:id="rId2"/>' +
			'<sheet name="' + self._netwatchXmlEsc(_t('Série Temporal')) + '" sheetId="3" r:id="rId3"/>' +
			'</sheets>' +
			'</workbook>';

		const wbRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
			'<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>' +
			'<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>' +
			'<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet3.xml"/>' +
			'<Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>' +
			'</Relationships>';

		const stylesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
			'<numFmts count="4">' +
			'<numFmt numFmtId="164" formatCode="0.0&quot; ms&quot;"/>' +
			'<numFmt numFmtId="165" formatCode="0&quot;%&quot;"/>' +
			'<numFmt numFmtId="166" formatCode="0&quot; s&quot;"/>' +
			'<numFmt numFmtId="167" formatCode="#,##0"/>' +
			'</numFmts>' +
			'<fonts count="9">' +
			'<font><sz val="10.5"/><color rgb="FF0F172A"/><name val="Calibri"/></font>' +
			'<font><b/><sz val="13"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>' +
			'<font><b/><sz val="10.5"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>' +
			'<font><b/><sz val="11"/><color rgb="FF0F172A"/><name val="Calibri"/></font>' +
			'<font><b/><sz val="10.5"/><color rgb="FF1E293B"/><name val="Calibri"/></font>' +
			'<font><b/><sz val="10"/><color rgb="FF991B1B"/><name val="Calibri"/></font>' +
			'<font><b/><sz val="10"/><color rgb="FF92400E"/><name val="Calibri"/></font>' +
			'<font><b/><sz val="10"/><color rgb="FF166534"/><name val="Calibri"/></font>' +
			'<font><sz val="10"/><color rgb="FF475569"/><name val="Calibri"/></font>' +
			'</fonts>' +
			'<fills count="9">' +
			'<fill><patternFill patternType="none"/></fill>' +
			'<fill><patternFill patternType="gray125"/></fill>' +
			'<fill><patternFill patternType="solid"><fgColor rgb="FF0F172A"/></patternFill></fill>' +
			'<fill><patternFill patternType="solid"><fgColor rgb="FF1E293B"/></patternFill></fill>' +
			'<fill><patternFill patternType="solid"><fgColor rgb="FFF8FAFC"/></patternFill></fill>' +
			'<fill><patternFill patternType="solid"><fgColor rgb="FFFEE2E2"/></patternFill></fill>' +
			'<fill><patternFill patternType="solid"><fgColor rgb="FFFEF3C7"/></patternFill></fill>' +
			'<fill><patternFill patternType="solid"><fgColor rgb="FFDCFCE7"/></patternFill></fill>' +
			'<fill><patternFill patternType="solid"><fgColor rgb="FFE2E8F0"/></patternFill></fill>' +
			'</fills>' +
			'<borders count="2">' +
			'<border><left/><right/><top/><bottom/><diagonal/></border>' +
			'<border>' +
			'<left style="thin"><color rgb="FFCBD5E1"/></left>' +
			'<right style="thin"><color rgb="FFCBD5E1"/></right>' +
			'<top style="thin"><color rgb="FFCBD5E1"/></top>' +
			'<bottom style="thin"><color rgb="FFCBD5E1"/></bottom>' +
			'<diagonal/>' +
			'</border>' +
			'</borders>' +
			'<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>' +
			'<cellXfs count="22">' +
			'<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>' +
			'<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="left" vertical="center" indent="1"/></xf>' +
			'<xf numFmtId="0" fontId="3" fillId="8" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" indent="1"/></xf>' +
			'<xf numFmtId="0" fontId="2" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>' +
			'<xf numFmtId="0" fontId="4" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>' +
			'<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>' +
			'<xf numFmtId="0" fontId="0" fillId="4" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>' +
			'<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="top" wrapText="1"/></xf>' +
			'<xf numFmtId="0" fontId="0" fillId="4" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="top" wrapText="1"/></xf>' +
			'<xf numFmtId="0" fontId="5" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>' +
			'<xf numFmtId="0" fontId="6" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>' +
			'<xf numFmtId="0" fontId="7" fillId="7" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>' +
			'<xf numFmtId="167" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>' +
			'<xf numFmtId="166" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>' +
			'<xf numFmtId="166" fontId="0" fillId="4" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>' +
			'<xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>' +
			'<xf numFmtId="164" fontId="0" fillId="4" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>' +
			'<xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>' +
			'<xf numFmtId="165" fontId="0" fillId="4" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>' +
			'<xf numFmtId="0" fontId="8" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" indent="1"/></xf>' +
			'<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>' +
			'<xf numFmtId="0" fontId="0" fillId="4" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>' +
			'</cellXfs>' +
			'<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>' +
			'<dxfs count="0"/>' +
			'<tableStyles count="0" defaultTableStyle="TableStyleMedium2" defaultPivotStyle="PivotStyleLight16"/>' +
			'</styleSheet>';

		return self._netwatchZipStore([
			{ name: '[Content_Types].xml', data: contentTypesXml },
			{ name: '_rels/.rels', data: rootRelsXml },
			{ name: 'xl/workbook.xml', data: workbookXml },
			{ name: 'xl/_rels/workbook.xml.rels', data: wbRelsXml },
			{ name: 'xl/styles.xml', data: stylesXml },
			{ name: 'xl/worksheets/sheet1.xml', data: sheet1Xml },
			{ name: 'xl/worksheets/sheet2.xml', data: sheet2Xml },
			{ name: 'xl/worksheets/sheet3.xml', data: sheet3Xml }
		]);
	},
	_netwatchExportCsv: function(btn) {
		const _t = (typeof window !== 'undefined' && typeof window._t === 'function')
			? window._t
			: (typeof globalThis !== 'undefined' && typeof globalThis._t === 'function' ? globalThis._t : function(s) { return s; });
		const self = this;
		if (btn) btn.disabled = true;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-export']).then(function(r) {
			if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Sem dados coletados para exportar.'));
			const csv = r.stdout || '';
			if (!csv) throw new Error(_t('Sem dados coletados para exportar.'));
			const urlApi = window.URL || window.webkitURL;
			if (!urlApi || typeof urlApi.createObjectURL !== 'function') {
				throw new Error('URL.createObjectURL unavailable');
			}
			const xlsxBytes = self._netwatchBuildXlsx(csv, self._netwatchLastStatus || {});
			const blob = new Blob([xlsxBytes], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
			const url = urlApi.createObjectURL(blob);
			const now = new Date();
			const pad = function(n) { return n < 10 ? '0' + n : String(n); };
			const stamp = now.getFullYear() + '-' + pad(now.getMonth() + 1) + '-' + pad(now.getDate()) + '_' + pad(now.getHours()) + '-' + pad(now.getMinutes());
			const a = document.createElement('a');
			a.href = url;
			a.download = 'ark-netwatch-relatorio-' + stamp + '.xlsx';
			document.body.appendChild(a);
			a.click();
			document.body.removeChild(a);
			window.setTimeout(function() {
				if (typeof urlApi.revokeObjectURL === 'function') urlApi.revokeObjectURL(url);
			}, 1000);
			ui.addNotification(null, E('p', {}, [_t('Planilha Excel (.xlsx) de quedas e latência baixada com sucesso!')]), 'info');
		}).catch(function(e) {
			ui.addNotification(null, E('p', {}, [_t('Falha ao exportar planilha: %s').replace('%s', _t(e.message || e))]), 'danger');
		}).finally(function() { if (btn) btn.disabled = false; });
	},
	openNetwatchConfigModal: function() {
		const self = this;
		const st = this._netwatchLastStatus || {};
		const targets = this._netwatchParseTargets(st.targets_raw);
		let autoGw = (st.auto_gateway !== false);
		let onDropTr = (st.on_drop_traceroute !== false);
		let storagePolicy = st.storage_policy || 'auto';

		const listWrap = E('div', { style: 'display:grid;gap:8px;margin:10px 0;' }, []);
		const renderRows = function() {
			listWrap.replaceChildren.apply(listWrap, targets.map(function(t, idx) {
				const hostInp = E('input', { class: 'cbi-input-text', value: t.host, placeholder: _t('IP ou domínio (ex: 1.1.1.1)'), style: 'min-height:40px;flex:1.2;min-width:120px;' });
				const lblInp = E('input', { class: 'cbi-input-text', value: t.label, placeholder: _t('Apelido'), style: 'min-height:40px;flex:1;min-width:100px;' });
				const protoSel = E('select', { class: 'cbi-input-select', style: 'min-height:40px;flex:0.9;min-width:110px;' }, [
					E('option', { value: 'both' }, ['ICMP + UDP']),
					E('option', { value: 'icmp' }, [_t('Apenas ICMP')]),
					E('option', { value: 'udp' }, [_t('Apenas UDP')])
				]);
				protoSel.value = t.proto || 'both';
				const portInp = E('input', { class: 'cbi-input-text', type: 'number', min: '1', max: '65535', value: String(t.port || 53), placeholder: _t('Porta UDP'), style: 'min-height:40px;width:82px;' });
				portInp.disabled = (protoSel.value === 'icmp');

				hostInp.addEventListener('input', function() { t.host = hostInp.value.trim(); });
				lblInp.addEventListener('input', function() { t.label = lblInp.value; });
				protoSel.addEventListener('change', function() {
					t.proto = protoSel.value;
					portInp.disabled = (t.proto === 'icmp');
				});
				portInp.addEventListener('input', function() { t.port = parseInt(portInp.value, 10) || 53; });

				const delBtn = E('button', {
					type: 'button',
					class: 'btn cbi-button cbi-button-negative',
					style: 'min-height:40px;padding:0 12px;',
					disabled: targets.length <= 1,
					click: function() {
						if (targets.length <= 1) return;
						targets.splice(idx, 1);
						renderRows();
					}
				}, [_t('Remover')]);

				return E('div', { class: 'ex-netwatch-cfg-row' }, [hostInp, lblInp, protoSel, portInp, delBtn]);
			}));
		};
		renderRows();

		const addBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-action',
			style: 'min-height:40px;',
			click: function() {
				if (targets.length >= 8) {
					ui.addNotification(null, E('p', {}, [_t('Limite máximo de 8 endereços simultâneos para proteger a CPU do roteador.')]), 'warning');
					return;
				}
				targets.push({ host: '', label: '', proto: 'both', port: 53 });
				renderRows();
			}
		}, [_t('+ Adicionar Endereço')]);

		const resetBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral',
			style: 'min-height:40px;',
			click: function() {
				targets.splice(0, targets.length,
					{ host: '1.1.1.1', label: 'Cloudflare', proto: 'both', port: 53 },
					{ host: '8.8.8.8', label: 'Google DNS', proto: 'both', port: 53 }
				);
				renderRows();
			}
		}, [_t('Restaurar Padrão (1.1.1.1 + 8.8.8.8)')]);

		const gwChk = E('input', { type: 'checkbox' });
		gwChk.checked = autoGw;
		gwChk.addEventListener('change', function() { autoGw = gwChk.checked; });

		const trChk = E('input', { type: 'checkbox' });
		trChk.checked = onDropTr;
		trChk.addEventListener('change', function() { onDropTr = trChk.checked; });

		const polSel = E('select', { class: 'cbi-input-select', style: 'min-height:40px;' }, [
			E('option', { value: 'auto' }, [_t('Automático pelo Hardware (RAM/Flash/USB)')]),
			E('option', { value: 'ram' }, [_t('Somente RAM (Zero desgaste na Flash)')]),
			E('option', { value: 'persist' }, [_t('Preferir Persistência Segura (USB/Flash)')])
		]);
		polSel.value = storagePolicy;
		polSel.addEventListener('change', function() { storagePolicy = polSel.value; });

		const saveBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-positive',
			style: 'min-height:40px;padding:0 18px;',
			click: function() {
				const validList = targets.filter(function(t) { return !!String(t.host || '').trim(); });
				if (!validList.length) {
					ui.addNotification(null, E('p', {}, [_t('Informe pelo menos 1 endereço IP ou domínio válido.')]), 'warning');
					return;
				}
				saveBtn.disabled = true;
				saveBtn.textContent = _t('Salvando…');
				const ser = self._netwatchSerializeTargets(validList);
				fs.exec('/usr/sbin/equipe-dashboard-control', [
					'netwatch-config-set',
					'targets=' + ser,
					'auto_gateway=' + (autoGw ? '1' : '0'),
					'on_drop_traceroute=' + (onDropTr ? '1' : '0'),
					'storage_policy=' + storagePolicy
				]).then(function(r) {
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Parâmetros inválidos'));
					let nextSt = {};
					try { nextSt = JSON.parse(r.stdout || '{}'); } catch(e) {}
					self._netwatchRenderDashboardState(nextSt, null);
					ui.hideModal();
					ui.addNotification(null, E('p', {}, [_t('Parâmetros e endereços do monitor salvos com sucesso!')]), 'info');
				}).catch(function(e) {
					ui.addNotification(null, E('p', {}, [_t('Erro ao salvar: %s').replace('%s', _t(e.message || e))]), 'danger');
				}).finally(function() {
					saveBtn.disabled = false;
					saveBtn.textContent = _t('Salvar Configurações');
				});
			}
		}, [_t('Salvar Configurações')]);

		ui.showModal(_t('⚙️ Configurar Endereços & Sondas (1s ICMP / UDP)'), [
			E('p', { class: 'ex-muted', style: 'margin-bottom:8px;' }, [
				_t('Por padrão o monitor testa 1.1.1.1 e 8.8.8.8 simultaneamente a cada 1s. Adicione o IP de um servidor de jogo, VPS ou domínio para saber se a falha foi na sua internet ou apenas no servidor.')
			]),
			listWrap,
			E('div', { style: 'display:flex;gap:8px;flex-wrap:wrap;margin-bottom:14px;' }, [addBtn, resetBtn]),
			E('div', { style: 'display:grid;gap:10px;padding:10px;border-radius:10px;background:rgba(15,23,42,0.35);border:1px solid rgba(148,163,184,0.18);' }, [
				E('div', { style: 'display:flex;align-items:center;justify-content:space-between;gap:12px;' }, [
					E('div', {}, [
						E('strong', {}, [_t('Monitorar Gateway / ONT automaticamente')]),
						E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Ajuda a separar queda do cabo/modem local de falha externa na operadora.')])
					]),
					E('label', { class: 'ex-switch' }, [gwChk, E('span', { class: 'ex-switch-slider' })])
				]),
				E('div', { style: 'display:flex;align-items:center;justify-content:space-between;gap:12px;' }, [
					E('div', {}, [
						E('strong', {}, [_t('Capturar Traceroute automático nas quedas')]),
						E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Registra em qual salto a rota parou durante quedas contínuas (máx. 1x a cada 10 min).')])
					]),
					E('label', { class: 'ex-switch' }, [trChk, E('span', { class: 'ex-switch-slider' })])
				]),
				E('div', { style: 'display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;' }, [
					E('div', {}, [
						E('strong', {}, [_t('Política de Retenção & Logs (Hardware)')]),
						E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Ajusta automaticamente o tamanho do histórico conforme RAM, Flash ou USB.')])
					]),
					polSel
				])
			]),
			E('div', { style: 'display:flex;justify-content:flex-end;gap:10px;margin-top:16px;' }, [
				E('button', { type: 'button', class: 'btn cbi-button cbi-button-neutral', style: 'min-height:40px;', click: function() { ui.hideModal(); } }, [_t('Cancelar')]),
				saveBtn
			])
		]);
	},
	openNetwatchFullModal: function() {
		const st = this._netwatchLastStatus || {};
		const hist = this._netwatchLastHistory || { points: [] };
		const probeMode = st.probe_mode || 'both';
		const inspectEl = E('small', { class: 'ex-muted', style: 'display:block;margin-top:6px;' }, [_t('Passe o mouse ou toque em uma barra para ver o horário exato.')]);
		ui.showModal(_t('📡 Painel Detalhado — Interrupções 1s, Ping ICMP/UDP & Jitter'), [
			E('div', { style: 'display:grid;gap:12px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block;margin-bottom:6px;' }, [_t('Linha do Tempo de Quedas (Precisão 1s)')]),
					this._netwatchRenderTimelineSvg(hist.points || [], inspectEl, hist.slot_sec, hist),
					inspectEl
				]),
				E('div', {}, [
					E('strong', { style: 'display:block;margin-bottom:6px;' }, [_t('Curvas de Latência (1.1.1.1 / 8.8.8.8 / UDP)')]),
					this._netwatchRenderChartSvg(hist.points || [], 'latency', probeMode, inspectEl, hist.slot_sec, hist)
				]),
				E('div', {}, [
					E('strong', { style: 'display:block;margin-bottom:6px;' }, [_t('Curva de Jitter (Estabilidade VoIP/Jogos)')]),
					this._netwatchRenderChartSvg(hist.points || [], 'jitter', probeMode, inspectEl, hist.slot_sec, hist)
				]),
				E('div', { style: 'display:flex;justify-content:flex-end;gap:8px;flex-wrap:wrap;' }, [
					E('button', { type: 'button', class: 'btn cbi-button cbi-button-action', style: 'min-height:40px;', click: L.bind(this._netwatchCopyIspReport, this) }, [_t('📋 Copiar Resumo p/ Operadora')]),
					E('button', { type: 'button', class: 'btn cbi-button cbi-button-neutral', style: 'min-height:40px;', click: function() { ui.hideModal(); } }, [_t('Fechar')])
				])
			])
		]);
		if (!hist.points || !hist.points.length) {
			this.refreshNetwatchSummary(this.currentData, true);
		}
	},
	netwatchCard: function(data) {
		const self = this;
		const eqCfg = (data && data.equipeDashboardConfig && data.equipeDashboardConfig.values && data.equipeDashboardConfig.values.netwatch) || {};
		const initialMode = eqCfg.mode || 'continuous';
		const initialDur = eqCfg.duration_value || '60';
		const initialProbeMode = eqCfg.probe_mode || 'both';
		const initialWan = eqCfg.wan_iface || 'auto';
		const activeWans = getActiveWanList(data);

		const statusPill = E('span', { id: 'ex-netwatch-status-pill', class: 'ex-pill standby' }, [_t('PRONTO')]);
		const hwBadge = E('span', { id: 'ex-netwatch-hw-badge', class: 'ex-netwatch-hw-badge' }, [_t('Auto por Hardware')]);
		const titleActions = E('div', { class: 'ex-card-title-actions' }, [hwBadge, statusPill]);

		const titleEl = E('div', { class: 'ex-card-title' }, [
			E('div', {}, [
				E('span', { class: 'ex-kicker' }, [_t('MONITOR DE QUEDAS 1s, PING ICMP/UDP & JITTER')]),
				E('h3', {}, [_t('📡 Monitor de Estabilidade da Internet & Servidores')])
			]),
			titleActions
		]);

		const modeSel = E('select', { id: 'ex-netwatch-mode-sel', class: 'cbi-input-select', 'aria-label': _t('Modo de duração') }, [
			E('option', { value: 'continuous' }, [_t('Contínuo (24/7)')]),
			E('option', { value: 'seconds' }, [_t('Por Segundos')]),
			E('option', { value: 'hours' }, [_t('Por Horas')])
		]);
		modeSel.value = initialMode;

		const durInput = E('input', {
			id: 'ex-netwatch-duration-input',
			class: 'cbi-input-text',
			type: 'number',
			min: initialMode === 'hours' ? '1' : '5',
			max: initialMode === 'hours' ? '720' : '604800',
			value: String(initialDur),
			'aria-label': _t('Valor da duração'),
			style: (initialMode === 'continuous' ? 'display:none;' : '') + 'width:84px;'
		});

		modeSel.addEventListener('change', function() {
			durInput.style.display = (modeSel.value === 'continuous') ? 'none' : '';
			if (modeSel.value === 'hours') {
				durInput.min = '1';
				durInput.max = '720';
				if (Number(durInput.value) > 720 || Number(durInput.value) < 1) durInput.value = '6';
			} else if (modeSel.value === 'seconds') {
				durInput.min = '5';
				durInput.max = '604800';
				if (Number(durInput.value) < 5) durInput.value = '60';
			}
		});

		const precisionPill = E('span', {
			class: 'ex-netwatch-precision-pill',
			title: _t('Sondas paralelas sincronizadas a cada 1 segundo')
		}, [_t('⏱ Cadência Fixa: 1s')]);

		const probeModeSel = E('select', { id: 'ex-netwatch-probemode-sel', class: 'cbi-input-select', 'aria-label': _t('Tipo de sonda') }, [
			E('option', { value: 'both' }, ['ICMP + UDP (:53)']),
			E('option', { value: 'icmp' }, [_t('Só Ping Simples (ICMP)')])
		]);
		probeModeSel.value = initialProbeMode;
		let currentProbeMode = initialProbeMode;
		probeModeSel.addEventListener('change', function() {
			const val = probeModeSel.value;
			probeModeSel.disabled = true;
			fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-config-set', 'probe_mode=' + val]).then(function(r) {
				if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao alterar modo de sonda'));
				currentProbeMode = val;
				let nextSt = null;
				try { nextSt = JSON.parse(r.stdout || ''); } catch(e) {}
				if (nextSt && typeof nextSt === 'object' && Object.keys(nextSt).length > 0) {
					self._netwatchRenderDashboardState(nextSt, null);
				}
				ui.addNotification(null, E('p', {}, [val === 'icmp' ? _t('Modo alterado para Ping Simples (ICMP 1s).') : _t('Modo alterado para ICMP + UDP simultâneo (1s).')]), 'info');
			}).catch(function(e) {
				probeModeSel.value = currentProbeMode;
				ui.addNotification(null, E('p', {}, [(e && e.message) ? e.message : String(e)]), 'danger');
			}).finally(function() {
				probeModeSel.disabled = false;
			});
		});

		const wanOpts = [E('option', { value: 'auto' }, [_t('WAN Automática')])].concat(activeWans.map(function(w) {
			return E('option', { value: w.iface }, [w.label || w.iface.toUpperCase()]);
		}));
		if (initialWan && initialWan !== 'auto' && !activeWans.some(function(w) { return w.iface === initialWan; })) {
			wanOpts.push(E('option', { value: initialWan }, [initialWan.toUpperCase()]));
		}
		const wanSel = E('select', { id: 'ex-netwatch-wan-sel', class: 'cbi-input-select', 'aria-label': _t('Interface WAN testada') }, wanOpts);
		wanSel.value = initialWan;
		let currentWanIface = initialWan;
		wanSel.addEventListener('change', function() {
			const val = wanSel.value || 'auto';
			wanSel.disabled = true;
			fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-config-set', 'wan_iface=' + val]).then(function(r) {
				if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Parâmetros inválidos'));
				currentWanIface = val;
				let nextSt = null;
				try { nextSt = JSON.parse(r.stdout || ''); } catch(e) {}
				if (nextSt && typeof nextSt === 'object' && Object.keys(nextSt).length > 0) {
					self._netwatchRenderDashboardState(nextSt, null);
				}
			}).catch(function(e) {
				wanSel.value = currentWanIface;
				ui.addNotification(null, E('p', {}, [(e && e.message) ? e.message : String(e)]), 'danger');
			}).finally(function() {
				wanSel.disabled = false;
			});
		});

		const toggleBtn = E('button', {
			id: 'ex-netwatch-toggle-btn',
			type: 'button',
			class: 'btn cbi-button cbi-button-positive',
			click: function() { self._netwatchToggleMonitoring(toggleBtn); }
		}, [_t('▶ Iniciar Monitoramento')]);

		const probeBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-action',
			click: function() { self._netwatchProbeOnce(probeBtn); }
		}, [_t('⚡ Sondar Agora (1x)')]);

		const cfgBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral',
			click: function() { self.openNetwatchConfigModal(); }
		}, [_t('⚙️ Configurar Endereços')]);

		const fullBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral',
			click: function() { self.openNetwatchFullModal(); }
		}, [_t('🔍 Expandir Gráficos')]);

		if (!this._netwatchWindow) this._netwatchWindow = '5m';
		const winSelect = E('select', { class: 'cbi-input-select', 'aria-label': _t('Janela do gráfico') }, [
			E('option', { value: '5m' }, [_t('Últimos 5 min (1s)')]),
			E('option', { value: '15m' }, [_t('Últimos 15 min')]),
			E('option', { value: '1h' }, [_t('Última 1 hora')]),
			E('option', { value: '6h' }, [_t('Últimas 6 horas')]),
			E('option', { value: '24h' }, [_t('Últimas 24 horas')]),
			E('option', { value: '7d' }, [_t('Últimos 7 dias')])
		]);
		winSelect.value = this._netwatchWindow;
		winSelect.addEventListener('change', function() {
			self._netwatchWindow = winSelect.value;
			self._netwatchZoomCenterTs = 0;
			self.refreshNetwatchSummary(self.currentData, true);
		});

		const chartModeBtn = E('button', {
			type: 'button',
			class: 'ex-mini-button',
			click: function() {
				self._netwatchChartMode = (self._netwatchChartMode === 'jitter') ? 'latency' : 'jitter';
				chartModeBtn.textContent = self._netwatchChartMode === 'jitter' ? _t('Ver Latência ICMP/UDP') : _t('Ver Curva de Jitter');
				if (self._netwatchLastStatus) self._netwatchRenderDashboardState(self._netwatchLastStatus, null);
			}
		}, [_t('Ver Curva de Jitter')]);

		const clearBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral',
			click: function() {
				clearBtn.disabled = true;
				return fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-clear']).then(function(r) {
					if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao limpar histórico do monitor'));
					let st = null;
					try { st = JSON.parse(r.stdout || ''); } catch(e) {}
					if (st && typeof st === 'object' && Object.keys(st).length > 0) {
						self._netwatchRenderDashboardState(st, { points: [], outages: [] });
					}
					ui.addNotification(null, E('p', {}, [_t('Histórico e incidentes do monitor limpos com sucesso.')]), 'info');
				}).catch(function(e) {
					ui.addNotification(null, E('p', {}, [(e && e.message) ? e.message : String(e)]), 'danger');
				}).finally(function() { clearBtn.disabled = false; });
			}
		}, [_t('🗑️ Limpar Dados')]);

		const csvBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral',
			click: function() { self._netwatchExportCsv(csvBtn); }
		}, [_t('📥 Exportar Excel (.xlsx)')]);

		const bodyEl = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner ex-netwatch-inner' }, [
				E('div', { id: 'ex-netwatch-verdict-banner', class: 'ex-netwatch-verdict is-idle' }, [
					E('div', { class: 'ex-netwatch-verdict-main' }, [
						E('span', { class: 'ex-netwatch-verdict-icon' }, ['📡']),
						E('div', {}, [
							E('strong', { style: 'display:block;font-size:13.5px;' }, [_t('Monitor pronto para investigar quedas e oscilações')]),
							E('small', { class: 'ex-muted' }, [_t('Padrão: 1.1.1.1 (Cloudflare) + 8.8.8.8 (Google DNS) + Gateway/ONT em cadência fixa de 1s.')])
						])
					])
				]),
				E('div', { class: 'ex-netwatch-controls' }, [
					E('div', { class: 'ex-netwatch-ctrl-group' }, [modeSel, durInput, precisionPill, probeModeSel, wanSel]),
					E('div', { class: 'ex-netwatch-ctrl-actions' }, [toggleBtn, probeBtn, cfgBtn, fullBtn])
				]),
				E('div', { class: 'ark-table-responsive ex-netwatch-table-wrap' }, [
					E('div', { class: 'ark-table-swipe-hint' }, [_t('↔ Deslize a tabela para ver ICMP, UDP, Jitter, Perdas e TTL')]),
					E('table', { class: 'table cbi-section-table ex-netwatch-table' }, [
						E('thead', {}, [
							E('tr', { class: 'tr cbi-section-table-titles' }, [
								E('th', { class: 'th' }, [_t('Alvo')]),
								E('th', { class: 'th' }, [_t('Status')]),
								E('th', { class: 'th' }, [_t('Ping ICMP')]),
								E('th', { class: 'th' }, [_t('Ping UDP')]),
								E('th', { class: 'th' }, [_t('Jitter')]),
								E('th', { class: 'th' }, [_t('Perdas / Vácuo')]),
								E('th', { class: 'th' }, [_t('Rota (TTL)')])
							])
						]),
						E('tbody', { id: 'ex-netwatch-targets-tbody' }, [])
					])
				]),
				E('div', { class: 'ex-netwatch-charts-box' }, [
					E('div', { class: 'ex-netwatch-charts-head' }, [
						E('div', {}, [
							E('strong', {}, [_t('Linha do Tempo de Interrupções & Latência')]),
							E('small', { id: 'ex-netwatch-timeline-inspect', class: 'ex-muted', style: 'display:block;' }, [_t('Verde: estável • Âmbar/Laranja: microquedas • Vermelho (✕): queda severa (passe o mouse para inspecionar)')])
						]),
						E('div', { style: 'display:flex;gap:8px;flex-wrap:wrap;align-items:center;' }, [winSelect, chartModeBtn])
					]),
					E('div', { id: 'ex-netwatch-pattern-bar', class: 'ex-netwatch-pattern-bar' }, [_t('⏳ Aguardando amostras em 1s para análise de ritmo e quedas.')]),
					E('div', { id: 'ex-netwatch-timeline-wrap', class: 'ex-netwatch-timeline-wrap' }, []),
					E('div', { id: 'ex-netwatch-chart-wrap', class: 'ex-netwatch-chart-wrap' }, []),
					E('div', { class: 'ex-netwatch-legend' }, [
						E('span', { id: 'ex-netwatch-leg-p1', style: 'color:#38bdf8;' }, ['━━ 1.1.1.1 ICMP']),
						E('span', { id: 'ex-netwatch-leg-p2', style: 'color:#34d399;' }, ['━━ 8.8.8.8 ICMP']),
						E('span', { id: 'ex-netwatch-leg-udp', style: 'color:#a855f7;' }, ['╌╌ UDP (:53)']),
						E('span', { style: 'color:#f59e0b;' }, [_t('● Ritmo Δt (ciclo)')]),
						E('span', { style: 'color:#fbbf24;' }, [_t('▮ Perdas: Âmbar <3% • Laranja 3–15% • Vermelho ≥15%')])
					])
				]),
				E('div', { class: 'ex-netwatch-incidents-box' }, [
					E('div', { class: 'ex-netwatch-charts-head' }, [
						E('strong', {}, [_t('Registro Forense de Quedas & Oscilações')]),
						E('div', { style: 'display:flex;gap:8px;flex-wrap:wrap;' }, [
							E('button', { type: 'button', class: 'btn cbi-button cbi-button-action', click: function() { self._netwatchCopyIspReport(); } }, [_t('📋 Copiar Resumo p/ Operadora')]),
							csvBtn,
							clearBtn
						])
					]),
					E('div', { class: 'ark-table-responsive' }, [
						E('table', { class: 'table cbi-section-table ex-netwatch-table' }, [
							E('thead', {}, [
								E('tr', { class: 'tr cbi-section-table-titles' }, [
									E('th', { class: 'th' }, [_t('Janela / Duração')]),
									E('th', { class: 'th' }, [_t('Diagnóstico')]),
									E('th', { class: 'th' }, [_t('Alvos / Protocolo')]),
									E('th', { class: 'th' }, [_t('Perda / Latência')]),
									E('th', { class: 'th' }, [_t('Uso WAN')]),
									E('th', { class: 'th' }, [_t('Detalhes & Salto')])
								])
							]),
							E('tbody', { id: 'ex-netwatch-incidents-tbody' }, [])
						])
					])
				])
			])
		]);

		const card = E('section', { id: 'ex-netwatch-section', class: 'ex-card ex-netwatch-card' }, [titleEl, bodyEl]);
		const accordion = setupCardAccordion({
			id: 'netwatch',
			cardEl: card,
			titleEl: titleEl,
			bodyEl: bodyEl,
			isActive: true,
			onToggle: function(expanded) {
				if (expanded) self.refreshNetwatchSummary(self.currentData, true);
			}
		});
		titleActions.appendChild(accordion.expandBtn);
		window.setTimeout(function() {
			self.refreshNetwatchSummary(data, true);
		}, 120);
		return card;
	}
};
