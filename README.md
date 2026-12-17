# ESMAIRO-V

ESMAIRO-V is an **unfinished VPN client prototype**, not a usable VPN product.

> **Security warning:** No WireGuard, OpenVPN, IKEv2 or Windows VPN transport is
> integrated. The application cannot establish a secure VPN connection. Split
> tunneling, the kill switch and DNS leak protection are **not enforced**. Do not
> rely on this application for privacy, security or production use.

Connection attempts through the app and Android channel are deliberately rejected
until a working transport is implemented. The interface and configuration models
are prototypes; choosing a protocol in the profile editor does not implement it.
The code in `native/windows` is experimental reference code, not a verified backend.

## Project layout

- `app/lib`: Flutter UI, models, storage, and a standalone routing decision engine.
- `app/android`: Android platform integration (connection disabled).
- `app/windows` and `native/windows`: incomplete Windows runner and native prototype.
- `scripts/splittunnel_engine.py`: Python reference for routing decisions; it does not
  test the Dart implementation or enforce system traffic routing.
- `tests`: Python regression tests.

## Validation

```sh
python3 scripts/splittunnel_engine.py
python3 -m unittest discover -s tests -v
cd app
flutter pub get
flutter analyze
flutter test
```

Flutter and platform SDKs are needed for the latter commands. Platform project
scaffolding is incomplete (including the Windows top-level CMake project and Android
Gradle wrapper), so successful APK or Windows builds cannot be assumed. See
[TEST_REPORT.md](TEST_REPORT.md) for what was actually executed and remaining work.

MIT licensed; see [LICENSE](LICENSE).

## VPN Gate directory and prototype builds

The VPN Gate page reads the public OpenVPN CSV over HTTPS and displays server
metadata. It does not establish a VPN, guarantee server availability, or imply
that a server supports L2TP/IPsec, WireGuard or V2Ray. Public volunteer servers
may log traffic. VPN Gate's common username/password are `vpn`/`vpn`; the L2TP
pre-shared key is `vpn`. These credentials are not WireGuard or V2Ray settings.
Do not paste private keys into public profiles or export files.

The GitHub Actions workflow attempts to run tests and build **debug prototypes**.
It regenerates incomplete platform scaffolding in the CI workspace; its Windows
runner does not contain the experimental native code. Artifacts, when produced,
are not functional VPN clients and are not production releases.
