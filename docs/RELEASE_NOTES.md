# یادداشت‌های Defect-fix و Release Candidate بدون امضا

**تاریخ نامزد:** 2026-12-27

**نسخه:** `0.3.0+3`
**وضعیت فعلی سند:** artifactهای این شاخه پس از تکمیل buildهای CI با لینک و SHA-256 واقعی جایگزین می‌شوند.

## وضعیت

این خروجی یک **release candidate مهندسی و بدون امضا** است و production-ready نیست. برچسب‌های این سند فقط `IMPLEMENTED`، `BUILD VERIFIED`، `TEST VERIFIED`، `DEVICE VERIFIED`، `BLOCKED` و `NOT IMPLEMENTED` هستند. هیچ نتیجه‌ای در این نامزد بدون سخت‌افزار فیزیکی `DEVICE VERIFIED` اعلام نمی‌شود.

## اصلاح‌های این نامزد

- `IMPLEMENTED` — startup shell پیش از storage/config initialization نمایش داده می‌شود. settings، profile و routing initialization deadline، پیام فارسی/انگلیسی و diagnostic log بدون exception text یا secret دارند؛ main interface دیگر برای همیشه پشت «در حال آماده‌سازی» منتظر نمی‌ماند.
- `IMPLEMENTED` — Windows secure-storage plugin صریحاً در registrant بسته ثبت شده است. خواندن secret، MethodChannelهای capability/connect/disconnect و کل تلاش اتصال deadline دارند؛ connected event دیررس رد و native cleanup درخواست می‌شود.
- `IMPLEMENTED` — startup smoke marker فقط پس از frame واقعی main interface نوشته می‌شود. workflow اجرای portable و executable واقعاً نصب‌شده را با timeout کنترل می‌کند و warningهای startup را failure می‌داند.
- `IMPLEMENTED` — تمام profileهای جدید بدون نام و duplicateها، زیر mutation lock، کمترین `VPN N` آزاد را می‌گیرند. نام custom و ID پروفایل موجود تغییر نمی‌کند و شمارهٔ حذف‌شده reuse می‌شود.
- `IMPLEMENTED` — VPN Gate برای L2TP/IPsec و SoftEther مقدار username/password=`vpn` و برای L2TP مقدار PSK=`vpn` را در secure storage قرار می‌دهد. OpenVPN فقط در صورت directive مستقل `auth-user-pass` credential دریافت می‌کند. WireGuard/پروتکل نامرتبط مستثنا و transportهای unsupported همچنان fail closed هستند.
- `IMPLEMENTED` — Shabnam Light/Regular/Medium/Bold با مجوز upstream داخل Flutter bundle و regular داخل Android native resources قرار گرفته و theme سراسری فارسی/انگلیسی از آن استفاده می‌کند.
- `IMPLEMENTED` — WiX اکنون wizard قابل‌مشاهدهٔ `WixUI_InstallDir`، Program Files x64 deployment، Start Menu shortcut، per-machine elevation و cleanup پیش از حذف دارد. workflow نصب silent، اجرای installed EXE، marker main interface، shortcut، uninstall و حذف فایل‌ها را بررسی می‌کند.

## نصب و حذف

### Windows x64

1. ZIP یا MSI تازهٔ همین نسخه را از جدول artifact دریافت و SHA-256 آن را با manifest همان artifact مقایسه کنید.
2. MSI از نوع per-machine/x64 است و elevation لازم دارد. نصب تعاملی wizard مسیر نصب را نشان می‌دهد؛ نصب سازمانی silent با `msiexec /i <msi> /qn /norestart /L*v install.log` ممکن است.
3. برنامه از Start Menu با عنوان **ESMAIRO V** یا از `%ProgramFiles%\ESMAIRO V\esmairo_v.exe` اجرا می‌شود.
4. حذف از Installed Apps یا با `msiexec /x <msi> /qn /norestart /L*v uninstall.log` انجام می‌شود. custom action ابتدا stateهای متعلق به برنامه را cleanup می‌کند.
5. این بسته unsigned است؛ هشدار publisher/SmartScreen قابل انتظار است.

### Android

1. APK تازه unsigned است و فقط برای دستگاه آزمایشی با اجازهٔ unknown sources مناسب است.
2. AAB مستقیماً نصب‌شدنی نیست و ورودی bundle tooling/distribution کنترل‌شده است.
3. Shabnam داخل APK است و وابستگی به فونت نصب‌شدهٔ OS ندارد.
4. signing، permission flow، startup و transport روی دستگاه فیزیکی تا فراهم‌شدن device `BLOCKED` است.

## artifact و checksum تازه

| artifact | لینک مستقیم | SHA-256 | وضعیت |
|---|---|---|---|
| Android unsigned APK + AAB | پس از CI افزوده می‌شود | پس از CI افزوده می‌شود | `BLOCKED` تا پایان pipeline |
| Windows x64 unsigned ZIP + MSI | پس از CI افزوده می‌شود | پس از CI افزوده می‌شود | `BLOCKED` تا پایان pipeline |
| CycloneDX SBOM | پس از CI افزوده می‌شود | پس از CI افزوده می‌شود | `BLOCKED` تا پایان pipeline |
| Windows validation/startup logs | پس از CI افزوده می‌شود | پس از CI افزوده می‌شود | `BLOCKED` تا پایان pipeline |

## محدودیت‌های صریح

- Windows WireGuard، OpenVPN، SoftEther و per-application forwarding: `NOT IMPLEMENTED`.
- Android OpenVPN، SoftEther، domain routing، platform-IKEv2 policy routes و certificate/KeyChain authentication: `NOT IMPLEMENTED`.
- Windows dynamic domain classification، custom Windows/IKEv2 DNS و DoH/DoT/private-resolver enforcement: `NOT IMPLEMENTED`.
- real endpoint connectivity، public-IP و DNS/leak، crash/reboot/sleep/network-change، MSI upgrade/active-tunnel uninstall، physical Windows/Android matrix، Authenticode و production Android signing: `BLOCKED`.

مرز دقیق evidence در `TEST_REPORT.md`، `PLATFORM_COMPATIBILITY.md`، `SECURITY.md` و `BUILD_AND_RELEASE.md` ثبت می‌شود.
