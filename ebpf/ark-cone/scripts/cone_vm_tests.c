// SPDX-License-Identifier: GPL-2.0-only
/*
 * cone_vm_tests.c — 10-Test Real-Packet & Security Suite for ARK Cone v1.0.
 * Invoked per-role across Linux network namespaces by test_ark_cone_vm.sh.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <netinet/ip.h>
#include <netinet/udp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

static int set_recv_timeout(int fd, int ms)
{
	struct timeval tv = { .tv_sec = ms / 1000, .tv_usec = (ms % 1000) * 1000 };
	return setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
}

static uint16_t ip_csum(const void *buf, size_t len)
{
	const uint16_t *p = (const uint16_t *)buf;
	uint32_t sum = 0;
	while (len > 1) {
		sum += *p++;
		len -= 2;
	}
	if (len)
		sum += *(const uint8_t *)p;
	while (sum >> 16)
		sum = (sum & 0xFFFFU) + (sum >> 16);
	return (uint16_t)(~sum);
}

static int bind_udp(const char *ip, uint16_t port)
{
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0)
		return -1;
	int one = 1;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
	struct sockaddr_in sa;
	memset(&sa, 0, sizeof(sa));
	sa.sin_family = AF_INET;
	sa.sin_port = htons(port);
	sa.sin_addr.s_addr = ip ? inet_addr(ip) : htonl(INADDR_ANY);
	if (bind(fd, (struct sockaddr *)&sa, sizeof(sa)) < 0) {
		close(fd);
		return -1;
	}
	return fd;
}

static int send_udp_str(int fd, const char *dst_ip, uint16_t dst_port, const char *msg)
{
	struct sockaddr_in da;
	memset(&da, 0, sizeof(da));
	da.sin_family = AF_INET;
	da.sin_port = htons(dst_port);
	da.sin_addr.s_addr = inet_addr(dst_ip);
	ssize_t n = sendto(fd, msg, strlen(msg), 0, (struct sockaddr *)&da, sizeof(da));
	return n == (ssize_t)strlen(msg) ? 0 : -1;
}

static int recv_udp_str(int fd, char *out, size_t outsz, char *src_ip, uint16_t *src_port, int timeout_ms)
{
	set_recv_timeout(fd, timeout_ms);
	struct sockaddr_in sa;
	socklen_t sl = sizeof(sa);
	ssize_t n = recvfrom(fd, out, outsz - 1, 0, (struct sockaddr *)&sa, &sl);
	if (n <= 0)
		return -1;
	out[n] = '\0';
	if (src_ip)
		inet_ntop(AF_INET, &sa.sin_addr, src_ip, 32);
	if (src_port)
		*src_port = ntohs(sa.sin_port);
	return (int)n;
}

/* Raw IPv4+UDP sender (supports udp_csum=0 and arbitrary spoofed src/dst) */
static int send_raw_udp(const char *src_ip, uint16_t sport,
			const char *dst_ip, uint16_t dport,
			const char *payload, size_t plen, int zero_csum)
{
	int fd = socket(AF_INET, SOCK_RAW, IPPROTO_RAW);
	if (fd < 0)
		return -1;
	int one = 1;
	setsockopt(fd, IPPROTO_IP, IP_HDRINCL, &one, sizeof(one));

	uint8_t pkt[2048];
	memset(pkt, 0, sizeof(pkt));
	struct iphdr *ip = (struct iphdr *)pkt;
	struct udphdr *uh = (struct udphdr *)(pkt + sizeof(*ip));
	uint8_t *data = pkt + sizeof(*ip) + sizeof(*uh);
	if (plen > sizeof(pkt) - sizeof(*ip) - sizeof(*uh)) {
		close(fd);
		return -1;
	}
	memcpy(data, payload, plen);

	ip->version = 4;
	ip->ihl = 5;
	ip->ttl = 64;
	ip->protocol = IPPROTO_UDP;
	ip->id = htons(0x4242);
	ip->tot_len = htons((uint16_t)(sizeof(*ip) + sizeof(*uh) + plen));
	ip->saddr = inet_addr(src_ip);
	ip->daddr = inet_addr(dst_ip);
	ip->check = ip_csum(ip, sizeof(*ip));

	uh->source = htons(sport);
	uh->dest = htons(dport);
	uh->len = htons((uint16_t)(sizeof(*uh) + plen));
	if (zero_csum) {
		uh->check = 0;
	} else {
		/* Compute UDP checksum over pseudo-header */
		uint8_t pbuf[2048];
		uint32_t s = ip->saddr, d = ip->daddr;
		uint8_t zero = 0, proto = IPPROTO_UDP;
		uint16_t ulen = uh->len;
		memcpy(pbuf, &s, 4);
		memcpy(pbuf + 4, &d, 4);
		pbuf[8] = zero;
		pbuf[9] = proto;
		memcpy(pbuf + 10, &ulen, 2);
		memcpy(pbuf + 12, uh, sizeof(*uh) + plen);
		uh->check = ip_csum(pbuf, 12 + sizeof(*uh) + plen);
		if (uh->check == 0)
			uh->check = 0xFFFF;
	}

	struct sockaddr_in da;
	memset(&da, 0, sizeof(da));
	da.sin_family = AF_INET;
	da.sin_addr.s_addr = ip->daddr;
	ssize_t n = sendto(fd, pkt, sizeof(*ip) + sizeof(*uh) + plen, 0,
			   (struct sockaddr *)&da, sizeof(da));
	close(fd);
	return n > 0 ? 0 : -1;
}

int main(int argc, char **argv)
{
	if (argc < 2) {
		fprintf(stderr, "usage: cone_vm_tests <cmd> ...\n");
		return 2;
	}
	const char *cmd = argv[1];

	/* echo_once <bind_ip> <bind_port> <timeout_ms> [reply_tag] */
	if (strcmp(cmd, "echo_once") == 0 && argc >= 5) {
		int fd = bind_udp(argv[2], (uint16_t)atoi(argv[3]));
		if (fd < 0) { perror("bind"); return 2; }
		char buf[2048], sip[32];
		uint16_t sp = 0;
		int n = recv_udp_str(fd, buf, sizeof(buf), sip, &sp, atoi(argv[4]));
		if (n < 0) { close(fd); return 3; }
		printf("RX from=%s:%u len=%d data=%.32s\n", sip, sp, n, buf);
		fflush(stdout);
		char rep[128];
		snprintf(rep, sizeof(rep), "%s:%s:%u", argc >= 6 ? argv[5] : "OBS", sip, sp);
		send_udp_str(fd, sip, sp, rep);
		close(fd);
		return 0;
	}

	/* send_wait <src_ip> <sport> <dst_ip> <dport> <msg> <timeout_ms> */
	if (strcmp(cmd, "send_wait") == 0 && argc >= 8) {
		int fd = bind_udp(argv[2], (uint16_t)atoi(argv[3]));
		if (fd < 0) { perror("bind"); return 2; }
		if (send_udp_str(fd, argv[4], (uint16_t)atoi(argv[5]), argv[6]) < 0) {
			perror("sendto"); close(fd); return 2;
		}
		char buf[2048], sip[32];
		uint16_t sp = 0;
		int n = recv_udp_str(fd, buf, sizeof(buf), sip, &sp, atoi(argv[7]));
		close(fd);
		if (n < 0) return 3;
		printf("REPLY from=%s:%u len=%d data=%.64s\n", sip, sp, n, buf);
		return 0;
	}

	/* send_big <src_ip> <sport> <dst_ip> <dport> <size> <timeout_ms> */
	if (strcmp(cmd, "send_big") == 0 && argc >= 8) {
		int fd = bind_udp(argv[2], (uint16_t)atoi(argv[3]));
		if (fd < 0) { perror("bind"); return 2; }
		int sz = atoi(argv[6]);
		if (sz < 16 || sz > 2000) sz = 1900;
		char *msg = calloc(1, (size_t)sz);
		memset(msg, 'A', (size_t)sz - 1);
		struct sockaddr_in da;
		memset(&da, 0, sizeof(da));
		da.sin_family = AF_INET;
		da.sin_port = htons((uint16_t)atoi(argv[5]));
		da.sin_addr.s_addr = inet_addr(argv[4]);
		ssize_t s = sendto(fd, msg, (size_t)sz, 0, (struct sockaddr *)&da, sizeof(da));
		free(msg);
		if (s != sz) { perror("sendto big"); close(fd); return 2; }
		char buf[2048], sip[32];
		uint16_t sp = 0;
		int n = recv_udp_str(fd, buf, sizeof(buf), sip, &sp, atoi(argv[7]));
		close(fd);
		if (n < 0) return 3;
		printf("BIG_REPLY from=%s:%u data=%s\n", sip, sp, buf);
		return 0;
	}

	/* raw_udp <src_ip> <sport> <dst_ip> <dport> <msg> <zero_csum> */
	if (strcmp(cmd, "raw_udp") == 0 && argc >= 8) {
		int rc = send_raw_udp(argv[2], (uint16_t)atoi(argv[3]),
				      argv[4], (uint16_t)atoi(argv[5]),
				      argv[6], strlen(argv[6]), atoi(argv[7]));
		return rc == 0 ? 0 : 2;
	}

	/* recv_only <bind_ip> <bind_port> <timeout_ms> */
	if (strcmp(cmd, "recv_only") == 0 && argc >= 5) {
		int fd = bind_udp(argv[2], (uint16_t)atoi(argv[3]));
		if (fd < 0) { perror("bind"); return 2; }
		char buf[2048], sip[32];
		uint16_t sp = 0;
		int n = recv_udp_str(fd, buf, sizeof(buf), sip, &sp, atoi(argv[4]));
		close(fd);
		if (n < 0) return 3;
		printf("RECV from=%s:%u len=%d data=%.32s\n", sip, sp, n, buf);
		return 0;
	}

	/* sweep <src_ip> <dst_ip> <start_port> <count> */
	if (strcmp(cmd, "sweep") == 0 && argc >= 6) {
		int fd = bind_udp(argv[2], 45555);
		if (fd < 0) { perror("bind"); return 2; }
		uint16_t start = (uint16_t)atoi(argv[4]);
		int count = atoi(argv[5]);
		for (int i = 0; i < count; i++) {
			send_udp_str(fd, argv[3], (uint16_t)(start + i), "SCAN");
			usleep(5000);
		}
		close(fd);
		return 0;
	}

	fprintf(stderr, "unknown cmd: %s\n", cmd);
	return 2;
}
