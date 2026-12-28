# گزارش آزمون Defect-fix — ESMAIRO V 0.3.0+3

**تاریخ:** 2026-12-27

**شاخه:** `arena/c5adfb29-esmairo-v`
**قاعدهٔ evidence:** فقط وضعیت‌های `IMPLEMENTED`، `BUILD VERIFIED`، `TEST VERIFIED`، `DEVICE VERIFIED`، `BLOCKED` و `NOT IMPLEMENTED` استفاده می‌شوند.

## خلاصهٔ defectها و root cause

| موضوع | root cause / یافته | اصلاح | وضعیت |
|---|---|---|---|
| گیرکردن روی «در حال آماده‌سازی» | startup پیشین همهٔ store initها را قبل از اولین `runApp` await می‌کرد؛ timeout/error boundary نداشت. علاوه بر آن Windows generated registrant در checkout secure-storage registration نداشت و مسیر connect شامل secure-storage await و synchronous native RAS path بدون deadline سراسری بود. هر کدام می‌توانست انتظار بدون انتهای قابل‌مشاهده بسازد. | startup shell قبل از init، deadline جداگانه، پیام دو‌زبانه، log امن، registrant درست، secret/channel/controller deadline و late-success cleanup | `IMPLEMENTED`؛ runtime Windows پس از CI تعیین می‌شود |
| MSI ظاهراً بدون اقدام | WiX package فایل‌ها را می‌ساخت اما هیچ `UIRef` نداشت؛ در نتیجه double-click نصب تعاملی wizard قابل‌مشاهده‌ای ارائه نمی‌کرد. workflow نیز فقط وجود cleanup EXE را پس از silent install می‌سنجید و installed application را launch نمی‌کرد. | `WixUI_InstallDir`، extension linker، install-location registry، کنترل EXE/shortcut، launch واقعی installed EXE با marker و uninstall residue checks | `IMPLEMENTED`؛ lifecycle hosted پس از CI تعیین می‌شود |
| naming | مسیر UI نام می‌خواست و allocator عمومی atomic برای profileهای عادی/duplicate وجود نداشت. | lowest-free `VPN N` زیر serialized repository lock، reuse بعد از delete، حفظ custom name و ID | `IMPLEMENTED`؛ test result پس از CI |
| VPN Gate credentials | credential policy در UI flagهای اختیاری داشت و تضمین pipeline repository-to-engine نبود. | policy در repository؛ secure storage و `connectionSecrets`؛ OpenVPN directive detection؛ WireGuard exclusion | `IMPLEMENTED`؛ test result پس از CI |
| فونت | فونت bundled/global نبود و native Android launch UI به فونت OS وابسته بود. | چهار weight Shabnam در Flutter assets، global theme، Android launch/normal theme و package-content check | `IMPLEMENTED`؛ device rendering `BLOCKED` |

## آزمون‌های محلی اجراشده

| فرمان / بررسی | نتیجهٔ واقعی | وضعیت |
|---|---|---|
| `git diff --check` | pass | `TEST VERIFIED` |
| `python3 scripts/verify_repository.py` | تمام contractهای اجباری pass؛ خود script تصریح می‌کند native build/connectivity evidence نیست | `TEST VERIFIED` |
| `python3 scripts/splittunnel_engine.py` | تمام host logic testها pass | `TEST VERIFIED` |
| parse XML برای `Product.wxs` و Android `styles.xml` | pass | `TEST VERIFIED` |
| parse YAML برای CI/release/pubspec در venv موقت PyYAML | pass | `TEST VERIFIED` |
| Flutter analyze/test/build محلی | Flutter SDK bootstrap به علت مسدودبودن `storage.googleapis.com` نتوانست Dart SDK را دریافت کند | `BLOCKED` محلی؛ CI لازم است |

## ماتریس CI موردنیاز و evidence

| آزمون | محل تعریف | acceptance | وضعیت فعلی |
|---|---|---|---|
| Flutter analyze + unit/widget tests | `.github/workflows/ci.yml` | بدون analyzer/test failure؛ شامل startup deadline، Shabnam inheritance، naming و VPN Gate credential pipeline | پس از run تازه تعیین می‌شود |
| Windows Debug + CTest | CI Windows | compile، plugin registration، native tests و startup marker واقعی با Shabnam | پس از run تازه تعیین می‌شود |
| Windows Release portable | release workflow | build، CTest، cleanup probe، first main-interface frame بدون startup warning، FontManifest | پس از run تازه تعیین می‌شود |
| MSI lifecycle | release workflow | WiX validation، install exit 0، EXE/cleanup/shortcut، launch installed EXE، marker healthy، uninstall exit 0 و بدون residue | پس از run تازه تعیین می‌شود |
| Android Debug + JVM tests | CI Android | APK build، چهار فایل Shabnam داخل APK، Gradle policy tests | پس از run تازه تعیین می‌شود |
| Android Release APK/AAB | release workflow | هر دو build و چهار weight Shabnam داخل APK | پس از run تازه تعیین می‌شود |
| Android install/startup/font | device/emulator | نصب، first frame، text rendering فارسی/انگلیسی و uninstall | `BLOCKED`؛ device در این محیط موجود نیست |
| endpoint/connectivity/public IP/DNS/leak | دستگاه و endpoint کنترل‌شده | شواهد شبکهٔ واقعی | `BLOCKED`؛ جعل نشده است |

## آزمون‌های naming افزوده‌شده

- creation هم‌زمان سه profile عادی بدون نام و تخصیص یکتای `VPN 1..3`؛
- حذف `VPN 2` و reuse دقیق `VPN 2` بدون rename کردن `VPN 3`؛
- init مجدد repository و persistence ID/name؛
- duplicate از custom profile با ID تازه و کمترین نام آزاد؛
- repository instanceهای موازی با lock ذخیره‌شده؛
- رد duplicate name case-insensitive؛
- rollback هنگام persistence failure.

نتیجهٔ اجرای Flutter این موارد پس از CI تازه ثبت می‌شود؛ وجود test source به‌تنهایی `TEST VERIFIED` اعلام نشده است.

## VPN Gate behavior آزموده‌شونده

- L2TP/IPsec: username=`vpn` در metadata قابل‌ارسال و password/PSK=`vpn` در secure storage؛ `connectionSecrets` دقیقاً password و preSharedKey را تحویل می‌دهد.
- SoftEther: username/password=`vpn` ذخیره می‌شود، اما transport همچنان `NOT IMPLEMENTED` و capability preflight باید fail closed باشد.
- OpenVPN: فقط config دارای directive مستقل `auth-user-pass` username/password=`vpn` می‌گیرد؛ config certificate-only credential ندارد. transport OpenVPN همچنان `NOT IMPLEMENTED` است.
- WireGuard و protocolهای نامرتبط: هیچ VPN Gate credential پیش‌فرض دریافت نمی‌کنند.

## محدودیت‌های باقی‌مانده

- physical Windows 10/11 و Android device matrix، signing، MSI upgrade/rollback/active-tunnel removal و network-dependent probes: `BLOCKED`.
- Windows WireGuard/OpenVPN/SoftEther/per-app forwarding و Android OpenVPN/SoftEther/domain routing: `NOT IMPLEMENTED`.
- synchronous `RasDial` اکنون با Dart/native watchdog مهار می‌شود، اما cancellation واقعی خود call و trace روی endpoint واقعی هنوز `BLOCKED` است؛ هیچ ادعای connectivity از compile یا marker استنتاج نمی‌شود.
