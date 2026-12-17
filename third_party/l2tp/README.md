# L2TP/IPsec protocol core

The Java protocol core and the known-answer test were copied from
https://github.com/danlehmann/android-l2tp-client at commit
`82dcfb4ea7d0ee776001c62cdb6a7618ff4f4842` under the Apache License 2.0.
The Android host adapter in this project is adapted from its L2tpVpnService.
The upstream code has not been independently security audited by this project;
it has not been validated against VPN Gate servers or a physical device here.
Do not assume the upstream's test claims apply to this integration.

Local change: `Engine` closes its first UDP socket if opening the probe socket
fails. The core now lives under `native/l2tp/core` and is compiled by the
Android build and by portable CI tests. The Windows TUN/route adapter and a
Windows VPN application integration have not been implemented.
