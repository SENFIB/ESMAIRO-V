# یادداشت‌های Defect-fix و Release Candidate بدون امضا

**تاریخ نامزد:** 2026-12-27

**نسخه:** `0.3.0+3`

**commit بسته‌بندی‌شده:** `2b19f8b919c2c4d6653fc6b8d5cca5c59e3f824d`

**CI:** [source verification 52244691061](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244691061) — success

> **Addendum 2026-12-27:** the current branch adds external-dependency OpenVPN process/AIDL adapters and bounded replay/timeout handling. The candidate and artifact table below are historical evidence for the commit named above, not fresh artifacts for the current HEAD. OpenVPN requires a separately installed authorized engine; live Windscribe and device/server connectivity remain `NOT VERIFIED`.

**Release workflow:** [52244693155](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244693155) — success

## وضعیت

این خروجی یک **release candidate مهندسی و بدون امضا** است و production-ready نیست. برچسب‌های این سند فقط `IMPLEMENTED`، `BUILD VERIFIED`، `TEST VERIFIED`، `DEVICE VERIFIED`، `BLOCKED` و `NOT IMPLEMENTED` هستند. هیچ نتیجه‌ای در این نامزد بدون سخت‌افزار فیزیکی `DEVICE VERIFIED` اعلام نمی‌شود.

## اصلاح‌های این نامزد

- `IMPLEMENTED` — startup shell پیش از storage/config initialization نمایش داده می‌شود. settings، profile و routing initialization deadline، پیام فارسی/انگلیسی و diagnostic log بدون exception text یا secret دارند؛ main interface دیگر برای همیشه پشت «در حال آماده‌سازی» منتظر نمی‌ماند.
- `IMPLEMENTED` — Windows secure-storage plugin صریحاً در registrant بسته ثبت شده است. خواندن secret، MethodChannelهای capability/connect/disconnect و کل تلاش اتصال deadline دارند؛ connected event دیررس رد و native cleanup درخواست می‌شود.
- `TEST VERIFIED` — startup smoke marker فقط پس از frame واقعی main interface نوشته می‌شود. Windows Debug، portable Release و executable واقعاً نصب‌شده روی runner با timeout اجرا شدند و marker سالمِ main interface را همراه Shabnam ثبت کردند.
- `IMPLEMENTED` — تمام profileهای جدید بدون نام و duplicateها، زیر mutation lock، کمترین `VPN N` آزاد را می‌گیرند. نام custom و ID پروفایل موجود تغییر نمی‌کند و شمارهٔ حذف‌شده reuse می‌شود.
- `IMPLEMENTED` — VPN Gate برای L2TP/IPsec و SoftEther مقدار username/password=`vpn` و برای L2TP مقدار PSK=`vpn` را در secure storage قرار می‌دهد. OpenVPN فقط در صورت directive مستقل `auth-user-pass` credential دریافت می‌کند. WireGuard/پروتکل نامرتبط مستثنا و transportهای unsupported همچنان fail closed هستند.
- `IMPLEMENTED` — Shabnam Light/Regular/Medium/Bold با مجوز upstream داخل Flutter bundle و regular داخل Android native resources قرار گرفته و theme سراسری فارسی/انگلیسی از آن استفاده می‌کند.
- `TEST VERIFIED` — WiX اکنون wizard قابل‌مشاهدهٔ `WixUI_InstallDir`، Program Files x64 deployment، Start Menu shortcut، per-machine elevation و cleanup پیش از حذف دارد. root cause مکمل installer نیز اصلاح شد: شناسهٔ غیراستاندارد `CommonProgramMenuFolder` به `ProgramMenuFolder` استاندارد و shortcut component/key path به الگوی معتبر WiX تبدیل شد. نصب silent، اجرای installed EXE، marker main interface، shortcut، uninstall و حذف residue روی Windows Server 2022 پاس شد.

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

هش‌های زیر SHA-256 آرشیو ذخیره‌شدهٔ GitHub Actions هستند؛ پس از استخراج، APK/AAB/ZIP/MSI و SBOM را با `SHA256SUMS.txt` داخل همان artifact نیز بررسی کنید.

| artifact | لینک مستقیم | اندازهٔ ذخیره‌شده | SHA-256 آرشیو Actions | وضعیت |
|---|---|---:|---|---|
| Android unsigned APK + AAB | [artifact 18029362201](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244693155/artifacts/18029362201) | 56,910,435 | `9a7e3b40ffab51ba96e485caa0d72beae9a3e0ce3b83d271c137dcf80c4b9a3c` | `BUILD VERIFIED` |
| Windows x64 unsigned ZIP + MSI | [artifact 18028983861](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244693155/artifacts/18028983861) | 22,381,590 | `6f2e300c527add4ed4dae95501895df0671675479ecfa43dce21f305562e9018` | `TEST VERIFIED` |
| CycloneDX SBOM | [artifact 18029511909](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244693155/artifacts/18029511909) | 8,399 | `517622f3074a878465e71260a57588fcf7d5c05ae1fbe7fd317084bca6af5ab0` | `BUILD VERIFIED` |
| Windows MSI validation logs | [artifact 18028912942](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244693155/artifacts/18028912942) | 29,042 | `f1b57b12ef523f4a4bca082911dde208a4a57fc6d727611d38962c256dbcec58` | `TEST VERIFIED` |
| Windows startup/release report | [artifact 18029626695](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244693155/artifacts/18029626695) | 1,777 | `282c81620e8e4f0f10ebf209d412b4dee4a54183937204f0addbd0595f417c8e` | `TEST VERIFIED` |

## محدودیت‌های صریح

- در این نامزد تاریخی، Windows WireGuard، SoftEther و per-application forwarding: `NOT IMPLEMENTED`. OpenVPN در HEAD فعلی فقط از طریق adapterهای external و engine جداگانه قابل استفاده است.
- در این نامزد تاریخی، Android SoftEther، domain routing، platform-IKEv2 policy routes و certificate/KeyChain authentication: `NOT IMPLEMENTED`. OpenVPN external adapter با engine جداگانه و evidence واقعی دستگاه/سرور `NOT VERIFIED` است.
- Windows dynamic domain classification، custom Windows/IKEv2 DNS و DoH/DoT/private-resolver enforcement: `NOT IMPLEMENTED`.
- real endpoint connectivity، public-IP و DNS/leak، crash/reboot/sleep/network-change، MSI upgrade/active-tunnel uninstall، physical Windows/Android matrix، Authenticode و production Android signing: `BLOCKED`.

مرز دقیق evidence در `TEST_REPORT.md`، `PLATFORM_COMPATIBILITY.md`، `SECURITY.md` و `BUILD_AND_RELEASE.md` ثبت می‌شود.
