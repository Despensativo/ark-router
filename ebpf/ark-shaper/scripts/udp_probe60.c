// SPDX-License-Identifier: GPL-2.0-only
/*
 * High-resolution dual-thread CLOCK_MONOTONIC latency probe for ARK Shaper benchmarks:
 *   - Dedicated sender thread paced via clock_nanosleep(TIMER_ABSTIME)
 *   - Dedicated receiver thread blocking directly in recv() (SO_RCVTIMEO = 40 ms)
 *     for microsecond-accurate RTT timestamps with zero cadence coupling.
 *
 * Modes:
 *   1) udp_probe60 server <port>
 *   2) udp_probe60 client <dst_ip> <port> <duration_sec> [dscp]   (60 Hz, 120B UDP)
 *   3) udp_probe60 icmp   <dst_ip> <hz>   <duration_sec>          (raw ICMP Echo)
 */

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <netinet/ip.h>
#include <netinet/ip_icmp.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#define PROBE_MAGIC 0x41524B36U /* "ARK6" */
#define UDP_PAYLOAD_LEN 120
#define MAX_SAMPLES 32768

struct udp_frame {
	uint32_t magic;
	uint32_t seq;
	uint64_t send_ns;
	uint8_t  pad[UDP_PAYLOAD_LEN - 16];
};

struct rx_ctx {
	int fd;
	int is_icmp;
	uint16_t ident;
	volatile int stop;
	uint32_t rcvd;
	uint64_t *rtts;
};

static uint64_t mono_ns(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static void sleep_until_ns(uint64_t target_ns)
{
	struct timespec ts;
	ts.tv_sec = (time_t)(target_ns / 1000000000ULL);
	ts.tv_nsec = (long)(target_ns % 1000000000ULL);
	while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &ts, NULL) == EINTR) {
	}
}

static int cmp_u64(const void *a, const void *b)
{
	uint64_t va = *(const uint64_t *)a;
	uint64_t vb = *(const uint64_t *)b;
	return (va > vb) - (va < vb);
}

static void emit_json_stats(const char *kind, uint32_t sent, uint32_t rcvd, uint64_t *rtts)
{
	if (rcvd == 0) {
		printf("{\"probe\":\"%s\",\"sent\":%u,\"rcvd\":0,\"loss_pct\":100.0,"
		       "\"min_ms\":0.0,\"avg_ms\":0.0,\"p50_ms\":0.0,\"p95_ms\":0.0,"
		       "\"p99_ms\":0.0,\"max_ms\":0.0}\n",
		       kind, sent);
		return;
	}

	qsort(rtts, rcvd, sizeof(uint64_t), cmp_u64);
	double sum_ms = 0.0;
	for (uint32_t i = 0; i < rcvd; i++)
		sum_ms += (double)rtts[i] / 1e6;

	uint32_t idx50 = (uint32_t)((rcvd - 1) * 50ULL / 100ULL);
	uint32_t idx95 = (uint32_t)((rcvd - 1) * 95ULL / 100ULL);
	uint32_t idx99 = (uint32_t)((rcvd - 1) * 99ULL / 100ULL);
	double loss = sent > rcvd ? (100.0 * (double)(sent - rcvd) / (double)sent) : 0.0;

	printf("{\"probe\":\"%s\",\"sent\":%u,\"rcvd\":%u,\"loss_pct\":%.3f,"
	       "\"min_ms\":%.3f,\"avg_ms\":%.3f,\"p50_ms\":%.3f,"
	       "\"p95_ms\":%.3f,\"p99_ms\":%.3f,\"max_ms\":%.3f}\n",
	       kind, sent, rcvd, loss,
	       (double)rtts[0] / 1e6,
	       sum_ms / (double)rcvd,
	       (double)rtts[idx50] / 1e6,
	       (double)rtts[idx95] / 1e6,
	       (double)rtts[idx99] / 1e6,
	       (double)rtts[rcvd - 1] / 1e6);
}

static void *rx_worker(void *arg)
{
	struct rx_ctx *ctx = arg;
	uint8_t rxbuf[2048];

	while (!ctx->stop) {
		ssize_t n = recv(ctx->fd, rxbuf, sizeof(rxbuf), 0);
		if (n < 16)
			continue;
		uint64_t now = mono_ns();

		if (!ctx->is_icmp) {
			struct udp_frame *rx = (struct udp_frame *)rxbuf;
			if (rx->magic == PROBE_MAGIC && ctx->rcvd < MAX_SAMPLES && now >= rx->send_ns)
				ctx->rtts[ctx->rcvd++] = now - rx->send_ns;
		} else if (n >= 40) {
			struct iphdr *iph = (struct iphdr *)rxbuf;
			size_t ihl = (size_t)(iph->ihl & 0x0f) * 4;
			if ((size_t)n < ihl + sizeof(struct icmphdr) + 12)
				continue;
			struct icmphdr *ric = (struct icmphdr *)(rxbuf + ihl);
			if (ric->type == ICMP_ECHOREPLY && ntohs(ric->un.echo.id) == ctx->ident) {
				uint32_t rmagic = 0;
				uint64_t rts = 0;
				memcpy(&rmagic, rxbuf + ihl + sizeof(*ric), 4);
				memcpy(&rts, rxbuf + ihl + sizeof(*ric) + 4, 8);
				if (rmagic == PROBE_MAGIC && ctx->rcvd < MAX_SAMPLES && now >= rts)
					ctx->rtts[ctx->rcvd++] = now - rts;
			}
		}
	}
	return NULL;
}

static void set_rcv_timeout_ms(int fd, int ms)
{
	struct timeval tv = {
		.tv_sec = ms / 1000,
		.tv_usec = (ms % 1000) * 1000,
	};
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
}

static int run_udp_server(int port)
{
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) {
		perror("socket");
		return 1;
	}
	int one = 1;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

	struct sockaddr_in addr = {
		.sin_family = AF_INET,
		.sin_port = htons((uint16_t)port),
		.sin_addr.s_addr = htonl(INADDR_ANY),
	};
	if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
		perror("bind");
		return 1;
	}

	uint8_t buf[2048];
	for (;;) {
		struct sockaddr_in peer;
		socklen_t plen = sizeof(peer);
		ssize_t n = recvfrom(fd, buf, sizeof(buf), 0, (struct sockaddr *)&peer, &plen);
		if (n > 0)
			sendto(fd, buf, (size_t)n, 0, (struct sockaddr *)&peer, plen);
	}
}

static int run_udp_client(const char *ip, int port, int duration_sec, int dscp)
{
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) {
		perror("socket");
		return 1;
	}
	if (dscp > 0) {
		int tos = (dscp & 0x3f) << 2;
		setsockopt(fd, IPPROTO_IP, IP_TOS, &tos, sizeof(tos));
	}
	set_rcv_timeout_ms(fd, 40);

	struct sockaddr_in dst = {
		.sin_family = AF_INET,
		.sin_port = htons((uint16_t)port),
	};
	if (inet_pton(AF_INET, ip, &dst.sin_addr) != 1) {
		fprintf(stderr, "invalid IPv4 address: %s\n", ip);
		return 1;
	}
	if (connect(fd, (struct sockaddr *)&dst, sizeof(dst)) < 0) {
		perror("connect");
		return 1;
	}

	uint32_t total = (uint32_t)(duration_sec * 60);
	if (total > MAX_SAMPLES)
		total = MAX_SAMPLES;
	const uint64_t period_ns = 16666667ULL; /* 60 Hz */

	uint64_t *rtts = calloc(MAX_SAMPLES, sizeof(uint64_t));
	if (!rtts)
		return 1;

	struct rx_ctx ctx = { .fd = fd, .is_icmp = 0, .rtts = rtts };
	pthread_t th;
	if (pthread_create(&th, NULL, rx_worker, &ctx) != 0)
		return 1;

	uint32_t sent = 0;
	uint64_t next_tx = mono_ns();
	struct udp_frame tx = { .magic = PROBE_MAGIC };

	for (uint32_t seq = 0; seq < total; seq++) {
		sleep_until_ns(next_tx);
		tx.seq = seq;
		tx.send_ns = mono_ns();
		if (send(fd, &tx, sizeof(tx), 0) == sizeof(tx))
			sent++;
		next_tx += period_ns;
	}

	sleep_until_ns(mono_ns() + 200000000ULL);
	ctx.stop = 1;
	pthread_join(th, NULL);

	emit_json_stats("udp_60hz", sent, ctx.rcvd, rtts);
	free(rtts);
	close(fd);
	return 0;
}

static uint16_t icmp_cksum(const void *data, size_t len)
{
	const uint16_t *w = data;
	uint32_t sum = 0;
	while (len > 1) {
		sum += *w++;
		len -= 2;
	}
	if (len == 1)
		sum += *(const uint8_t *)w;
	sum = (sum >> 16) + (sum & 0xffffU);
	sum += (sum >> 16);
	return (uint16_t)(~sum);
}

static int run_icmp_probe(const char *ip, int hz, int duration_sec, int icmp_bytes)
{
	int fd = socket(AF_INET, SOCK_RAW, IPPROTO_ICMP);
	if (fd < 0) {
		perror("icmp raw socket");
		return 1;
	}
	set_rcv_timeout_ms(fd, 40);

	struct sockaddr_in dst = { .sin_family = AF_INET };
	if (inet_pton(AF_INET, ip, &dst.sin_addr) != 1) {
		fprintf(stderr, "invalid IPv4: %s\n", ip);
		return 1;
	}

	if (hz < 1)
		hz = 25;
	if (icmp_bytes < 32)
		icmp_bytes = 32;
	if (icmp_bytes > 1460)
		icmp_bytes = 1460;

	uint32_t total = (uint32_t)(duration_sec * hz);
	if (total > MAX_SAMPLES)
		total = MAX_SAMPLES;
	uint64_t period_ns = 1000000000ULL / (uint64_t)hz;

	uint64_t *rtts = calloc(MAX_SAMPLES, sizeof(uint64_t));
	if (!rtts)
		return 1;

	uint16_t ident = (uint16_t)(getpid() & 0xffff);
	struct rx_ctx ctx = { .fd = fd, .is_icmp = 1, .ident = ident, .rtts = rtts };
	pthread_t th;
	if (pthread_create(&th, NULL, rx_worker, &ctx) != 0)
		return 1;

	uint32_t sent = 0;
	uint64_t next_tx = mono_ns();
	uint8_t pkt[1500];

	for (uint32_t seq = 0; seq < total; seq++) {
		sleep_until_ns(next_tx);
		memset(pkt, 0x42, (size_t)icmp_bytes);
		struct icmphdr *ic = (struct icmphdr *)pkt;
		ic->type = ICMP_ECHO;
		ic->code = 0;
		ic->checksum = 0;
		ic->un.echo.id = htons(ident);
		ic->un.echo.sequence = htons((uint16_t)seq);
		uint64_t t_send = mono_ns();
		uint32_t magic = PROBE_MAGIC;
		memcpy(pkt + sizeof(*ic), &magic, 4);
		memcpy(pkt + sizeof(*ic) + 4, &t_send, 8);
		ic->checksum = icmp_cksum(pkt, (size_t)icmp_bytes);

		if (sendto(fd, pkt, (size_t)icmp_bytes, 0,
			   (struct sockaddr *)&dst, sizeof(dst)) == (ssize_t)icmp_bytes)
			sent++;
		next_tx += period_ns;
	}

	sleep_until_ns(mono_ns() + 200000000ULL);
	ctx.stop = 1;
	pthread_join(th, NULL);

	emit_json_stats("icmp", sent, ctx.rcvd, rtts);
	free(rtts);
	close(fd);
	return 0;
}

static int run_udp_swarm_burst(const char *ip, int base_port, int fanout, int src_port, int total_pkts)
{
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) {
		perror("socket");
		return 1;
	}
	int one = 1;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
	struct sockaddr_in local = {
		.sin_family = AF_INET,
		.sin_port = htons((uint16_t)src_port),
		.sin_addr.s_addr = htonl(INADDR_ANY),
	};
	if (bind(fd, (struct sockaddr *)&local, sizeof(local)) < 0) {
		perror("bind swarm");
		return 1;
	}

	struct sockaddr_in dst = { .sin_family = AF_INET };
	if (inet_pton(AF_INET, ip, &dst.sin_addr) != 1)
		return 1;

	if (fanout < 2)
		fanout = 16;
	uint8_t payload[512];
	memset(payload, 0x5a, sizeof(payload));
	int sent = 0;
	for (int i = 0; i < total_pkts; i++) {
		dst.sin_port = htons((uint16_t)(base_port + (i % fanout)));
		if (sendto(fd, payload, sizeof(payload), 0,
			   (struct sockaddr *)&dst, sizeof(dst)) == sizeof(payload))
			sent++;
	}
	printf("{\"swarm_sent\":%d,\"fanout\":%d,\"src_port\":%d}\n", sent, fanout, src_port);
	close(fd);
	return 0;
}

int main(int argc, char **argv)
{
	if (argc >= 3 && strcmp(argv[1], "server") == 0)
		return run_udp_server(atoi(argv[2]));
	if (argc >= 5 && strcmp(argv[1], "client") == 0) {
		int dscp = argc >= 6 ? atoi(argv[5]) : 0;
		return run_udp_client(argv[2], atoi(argv[3]), atoi(argv[4]), dscp);
	}
	if (argc >= 5 && strcmp(argv[1], "icmp") == 0) {
		int bytes = argc >= 6 ? atoi(argv[5]) : 64;
		return run_icmp_probe(argv[2], atoi(argv[3]), atoi(argv[4]), bytes);
	}
	if (argc >= 7 && strcmp(argv[1], "swarm") == 0) {
		return run_udp_swarm_burst(argv[2], atoi(argv[3]), atoi(argv[4]),
					   atoi(argv[5]), atoi(argv[6]));
	}

	fprintf(stderr,
		"Usage:\n"
		"  %s server <port>\n"
		"  %s client <ip> <port> <duration_sec> [dscp]\n"
		"  %s icmp   <ip> <hz> <duration_sec> [icmp_bytes]\n"
		"  %s swarm  <ip> <base_port> <fanout> <src_port> <total_pkts>\n",
		argv[0], argv[0], argv[0], argv[0]);
	return 1;
}
