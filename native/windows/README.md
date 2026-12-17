# Windows VPN status

**No Windows VPN engine is integrated or operational.** The code in this directory
is an obsolete, unsafe prototype and is not included in the CI-built Windows
runner. It has not been built or tested. Do not use it to establish a VPN.

In particular, the Wintun function signatures and packet pump are incomplete and
the WFP code must not be treated as a kill switch. The Java L2TP/IPsec protocol
core under `native/l2tp` can be compiled and unit-tested on Windows, but it does
not implement the required Wintun adapter, protected upstream routing, DNS/IPv6
handling, process lifecycle, or cleanup. The application cannot connect on Windows.
Real-device, real-server, reconnect and leak tests are required before release.
