import unittest

from scripts.splittunnel_engine import resolve


def rule(target, route='vpn', priority=100, kind='ipRange'):
    return {'type': kind, 'target': target, 'route': route, 'priority': priority}


class RoutingTests(unittest.TestCase):
    def test_invalid_prefixes_do_not_match_or_crash(self):
        for cidr in ('10.0.0.0/-1', '10.0.0.0/33', '::/129', '::/-1'):
            with self.subTest(cidr=cidr):
                ip = '::1' if ':' in cidr else '10.0.0.1'
                self.assertEqual(resolve('split', [rule(cidr)], ip=ip), 'direct')

    def test_mixed_address_families_do_not_match(self):
        self.assertEqual(resolve('split', [rule('10.0.0.1-ffff::1')], ip='10.0.0.2'), 'direct')

    def test_equal_priority_keeps_original_order(self):
        rules = [rule('example.com', 'direct', kind='domain'),
                 rule('example.com', 'vpn', kind='domain')]
        self.assertEqual(resolve('full', rules, domain='example.com'), 'direct')

    def test_ipv4_mapped_ipv6(self):
        self.assertEqual(resolve('split', [rule('::ffff:192.0.2.0/120')], ip='::ffff:192.0.2.1'), 'vpn')


if __name__ == '__main__':
    unittest.main()
