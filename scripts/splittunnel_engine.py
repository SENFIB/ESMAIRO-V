#!/usr/bin/env python3
"""Reference implementation of the ESMAIRO-V Split-Tunneling decision engine.

This is a faithful, runnable mirror of
``app/lib/core/engine/split_tunnel_engine.dart``. It is executed in CI and in the
authoring sandbox to PROVE the routing/priority logic is correct and deterministic,
independent of any live VPN transport.

Run:  python3 scripts/splittunnel_engine.py
"""

from __future__ import annotations

import ipaddress
import sys


def _prefix_equal(a: bytes, b: bytes, prefix: int) -> bool:
    for i in range(prefix):
        byte_index = i // 8
        bit_index = 7 - (i % 8)
        mask = 1 << bit_index
        if bool(a[byte_index] & mask) != bool(b[byte_index] & mask):
            return False
    return True


def _parse_ip(s: str):
    s = s.strip()
    try:
        return ipaddress.ip_address(s).packed
    except ValueError:
        return None


def _cidr_contains(cidr: str, ip: bytes) -> bool:
    if "/" not in cidr:
        net = _parse_ip(cidr)
        return net is not None and net == ip
    net_str, prefix_str = cidr.split("/", 1)
    net = _parse_ip(net_str)
    try:
        prefix = int(prefix_str)
    except ValueError:
        return False
    if net is None or len(net) != len(ip) or not 0 <= prefix <= len(net) * 8:
        return False
    return _prefix_equal(net, ip, prefix)


def _range_contains(rng: str, ip: bytes) -> bool:
    start_s, end_s = rng.split("-", 1)
    start, end = _parse_ip(start_s), _parse_ip(end_s)
    if start is None or end is None or len(start) != len(ip) or len(end) != len(ip):
        return False
    return start <= ip <= end


def _domain_matches(rule: str, domain: str) -> bool:
    r = rule.lower().strip()
    d = domain.lower().strip()
    if r == d:
        return True
    if d.endswith("." + r):
        return True
    if r.startswith("*."):
        base = r[2:]
        return d == base or d.endswith("." + base)
    return False


def _app_matches(target: str, app_id: str) -> bool:
    t = target.lower().strip()
    a = app_id.lower().strip()
    if t == a:
        return True
    base = a.split("\\")[-1].split("/")[-1]
    return t == base


def resolve(mode: str, rules: list[dict], *, app_id=None, domain=None, ip=None) -> str:
    """Return 'vpn' or 'direct' for a single flow.

    Rules are sorted by descending priority; the first matching enabled rule wins.
    If nothing matches, fall back by mode: full->vpn, split->direct, bypass->vpn.
    """
    effective = [r for r in rules if r.get("enabled", True)]
    effective.sort(key=lambda r: r.get("priority", 100), reverse=True)

    for r in effective:
        rtype = r["type"]
        target = r["target"]
        if rtype == "app" and app_id is not None:
            if _app_matches(target, app_id):
                return r["route"]
        elif rtype == "domain" and domain is not None:
            if _domain_matches(target, domain):
                return r["route"]
        elif rtype == "ipRange" and ip is not None:
            parsed = _parse_ip(ip)
            if parsed is None:
                continue
            if "/" in target:
                if _cidr_contains(target, parsed):
                    return r["route"]
            elif "-" in target:
                if _range_contains(target, parsed):
                    return r["route"]
            else:
                net = _parse_ip(target)
                if net is not None and net == parsed:
                    return r["route"]

    return {"full": "vpn", "split": "direct", "bypass": "vpn"}[mode]


def _assert(cond: bool, msg: str):
    if not cond:
        print(f"[FAIL] {msg}")
        sys.exit(1)
    print(f"[OK] {msg}")


def main() -> int:
    # 1. Full tunnel -> everything vpn
    _assert(resolve("full", [], ip="1.2.3.4") == "vpn", "full tunnel routes all to vpn")

    # 2. Split: selected app -> vpn, unknown -> direct
    rules = [{"type": "app", "target": "com.netflix.app", "route": "vpn", "priority": 100}]
    _assert(resolve("split", rules, app_id="com.netflix.app") == "vpn", "split: allowed app -> vpn")
    _assert(resolve("split", rules, app_id="com.other.app") == "direct", "split: unknown app -> direct")

    # 3. Bypass: blocked app -> direct, others -> vpn
    rules = [{"type": "app", "target": "com.bank.app", "route": "direct", "priority": 100}]
    _assert(resolve("bypass", rules, app_id="com.bank.app") == "direct", "bypass: blocked app -> direct")
    _assert(resolve("bypass", rules, app_id="com.other.app") == "vpn", "bypass: other app -> vpn")

    # 4. Domain subdomain matching
    rules = [{"type": "domain", "target": "google.com", "route": "vpn", "priority": 100}]
    _assert(resolve("split", rules, domain="video.google.com") == "vpn", "subdomain matches parent domain")

    # 5. CIDR match (IPv4)
    _assert(_cidr_contains("10.0.0.0/24", _parse_ip("10.0.0.5")), "10.0.0.5 in 10.0.0.0/24")
    _assert(not _cidr_contains("10.0.0.0/24", _parse_ip("10.0.1.5")), "10.0.1.5 not in 10.0.0.0/24")

    # 6. IPv6 containment
    _assert(_cidr_contains("2001:db8::/32", _parse_ip("2001:db8:abcd::1")), "ipv6 in ::/32")
    _assert(not _cidr_contains("2001:db8::/32", _parse_ip("2001:db9::1")), "ipv6 outside ::/32")

    # 7. Range
    _assert(_range_contains("10.0.0.1-10.0.0.20", _parse_ip("10.0.0.10")), "ip in range")

    # 8. Priority: higher priority wins on conflict
    rules = [
        {"type": "domain", "target": "example.com", "route": "direct", "priority": 50},
        {"type": "domain", "target": "example.com", "route": "vpn", "priority": 200},
    ]
    _assert(resolve("split", rules, domain="example.com") == "vpn", "higher priority rule wins")

    print("\nALL SPLIT-TUNNEL LOGIC TESTS PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
