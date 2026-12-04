// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * ARK Router: tc cls_bpf Inner-PPPoE 5-Tuple Hash Injector
 *
 * Parses Ethernet -> [802.1Q / 802.1ad] -> PPPoE Session (0x8864) ->
 * PPP IPv4 (0x0021) / IPv6 (0x0057) -> L4 TCP/UDP ports, and injects a
 * deterministic inner 5-tuple hash via bpf_set_hash(skb, hash) on physical
 * WAN ingress before pppoe_rcv() + RPS/CAKE distribution.
 *
 * Compile for OpenWrt (clang + llvm):
 *   clang -O2 -target bpf -c pppoe_inner_hash_tc.bpf.c -o pppoe_inner_hash_tc.bpf.o
 * Attach on physical WAN ingress (prior to mirred/RPS):
 *   tc qdisc add dev eth1 clsact 2>/dev/null || true
 *   tc filter replace dev eth1 ingress pref 5 bpf da obj pppoe_inner_hash_tc.bpf.o sec classifier
 */

#include <linux/bpf.h>
#include <linux/if_ether.h>
#include <linux/in.h>
#include <linux/ip.h>
#include <linux/ipv6.h>
#include <linux/pkt_cls.h>
#include <linux/tcp.h>
#include <linux/udp.h>
#include <bpf/bpf_endian.h>
#include <bpf/bpf_helpers.h>

#define ETH_P_PPP_SES_BE	bpf_htons(0x8864)
#define PPP_PROTO_IP_BE		bpf_htons(0x0021)
#define PPP_PROTO_IPV6_BE	bpf_htons(0x0057)

struct vlan_hdr_min {
	__be16 h_vlan_TCI;
	__be16 h_vlan_encapsulated_proto;
};

struct pppoe_ses_hdr_min {
	__u8 ver_type;
	__u8 code;
	__be16 sid;
	__be16 length;
	__be16 ppp_proto;
};

static __always_inline __u32 mix32(__u32 a, __u32 b, __u32 c)
{
	a ^= b;
	a = (a << 13) | (a >> 19);
	a = a * 0x9e3779b1U + c;
	a ^= a >> 16;
	a *= 0x85ebca6bU;
	a ^= a >> 13;
	return a ? a : 1;
}

SEC("classifier")
int ark_pppoe_inner_hash(struct __sk_buff *skb)
{
	void *data = (void *)(long)skb->data;
	void *data_end = (void *)(long)skb->data_end;
	struct ethhdr *eth = data;
	__u32 off = sizeof(*eth);
	__be16 proto;
	__u32 hash = 0;

	if ((void *)(eth + 1) > data_end)
		return TC_ACT_OK;

	proto = eth->h_proto;

	/* Strip up to 2 stacked 802.1Q / 802.1ad VLAN tags */
#pragma unroll
	for (int i = 0; i < 2; i++) {
		if (proto == bpf_htons(ETH_P_8021Q) || proto == bpf_htons(ETH_P_8021AD)) {
			struct vlan_hdr_min *vh = data + off;
			if ((void *)(vh + 1) > data_end)
				return TC_ACT_OK;
			proto = vh->h_vlan_encapsulated_proto;
			off += sizeof(*vh);
		}
	}

	if (proto != ETH_P_PPP_SES_BE)
		return TC_ACT_OK;

	struct pppoe_ses_hdr_min *ph = data + off;
	if ((void *)(ph + 1) > data_end)
		return TC_ACT_OK;
	if (ph->ver_type != 0x11 || ph->code != 0x00)
		return TC_ACT_OK;

	off += sizeof(*ph);

	if (ph->ppp_proto == PPP_PROTO_IP_BE) {
		struct iphdr *iph = data + off;
		__u32 l4_ports = 0;
		__u32 ihl_bytes;

		if ((void *)(iph + 1) > data_end)
			return TC_ACT_OK;
		if (iph->ihl < 5)
			return TC_ACT_OK;

		ihl_bytes = (__u32)iph->ihl * 4;
		if (iph->protocol == IPPROTO_TCP || iph->protocol == IPPROTO_UDP) {
			if ((iph->frag_off & bpf_htons(0x3fff)) == 0 &&
			    data + off + ihl_bytes + 4 <= data_end) {
				__u32 *ports = data + off + ihl_bytes;
				l4_ports = *ports;
			}
		}
		hash = mix32((__u32)iph->saddr ^ (__u32)iph->daddr,
			     l4_ports, (__u32)iph->protocol);
	} else if (ph->ppp_proto == PPP_PROTO_IPV6_BE) {
		struct ipv6hdr *ip6h = data + off;
		__u32 l4_ports = 0;

		if ((void *)(ip6h + 1) > data_end)
			return TC_ACT_OK;

		if (ip6h->nexthdr == IPPROTO_TCP || ip6h->nexthdr == IPPROTO_UDP) {
			if ((void *)(ip6h + 1) + 4 <= data_end) {
				__u32 *ports = (void *)(ip6h + 1);
				l4_ports = *ports;
			}
		}
		hash = mix32(ip6h->saddr.in6_u.u6_addr32[2] ^ ip6h->daddr.in6_u.u6_addr32[2],
			     ip6h->saddr.in6_u.u6_addr32[3] ^ ip6h->daddr.in6_u.u6_addr32[3] ^ l4_ports,
			     (__u32)ip6h->nexthdr);
	} else {
		return TC_ACT_OK;
	}

	bpf_set_hash(skb, hash);
	return TC_ACT_OK;
}

char _license[] SEC("license") = "GPL";
