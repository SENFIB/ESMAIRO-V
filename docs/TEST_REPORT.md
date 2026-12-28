# گزارش آزمون Defect-fix — ESMAIRO V 0.3.0+3

**تاریخ:** 2026-12-27

**شاخه:** `arena/c5adfb29-esmairo-v`
**قاعدهٔ evidence:** فقط وضعیت‌های `IMPLEMENTED`، `BUILD VERIFIED`، `TEST VERIFIED`، `DEVICE VERIFIED`، `BLOCKED` و `NOT IMPLEMENTED` استفاده می‌شوند.

## خلاصهٔ defectها و root cause

| موضوع | root cause / یافته | اصلاح | وضعیت |
|---|---|---|---|
| گیرکردن روی «در حال آماده‌سازی» | startup پیشین همهٔ store initها را قبل از اولین `runApp` await می‌کرد و timeout/error boundary نداشت. Windows generated registrant در checkout secure-storage registration نداشت. پس از startup نیز secure-storage read و native RAS operation می‌توانستند بدون deadline سراسری، status را در حالت busy نگه دارند. | startup shell قبل از init، deadline جداگانه، پیام دو‌زبانه، log امن، registrant درست، secret/channel/controller deadline و late-success cleanup | `TEST VERIFIED` روی Windows Debug و portable/installed Release clean-host؛ stored-state/device matrix `BLOCKED` |
| MSI ظاهراً بدون اقدام | بسته هیچ `UIRef` نداشت، بنابراین double-click wizard قابل‌مشاهده‌ای ارائه نمی‌کرد. شناسهٔ `CommonProgramMenuFolder` نیز Windows Installer directory استاندارد نبود و shortcut را در Start Menu واقعی قرار نمی‌داد. workflow قبلی فقط cleanup EXE را می‌سنجید و app نصب‌شده را launch نمی‌کرد. | `WixUI_InstallDir`، `ProgramMenuFolder` استاندارد، component key path معتبر، install registry، کنترل EXE/shortcut، launch installed EXE با marker و uninstall residue checks | `TEST VERIFIED` روی Windows Server 2022 hosted runner |
| naming | مسیر UI نام می‌خواست و allocator عمومی atomic برای profileهای عادی/duplicate وجود نداشت. | lowest-free `VPN N` زیر serialized repository/file lock، reuse بعد از delete، حفظ custom name و ID | `TEST VERIFIED` در Flutter tests |
| VPN Gate credentials | credential policy در UI flagهای اختیاری داشت و تضمین pipeline repository-to-engine نبود. | policy در repository؛ secure storage و `connectionSecrets`؛ OpenVPN directive detection؛ WireGuard exclusion | `TEST VERIFIED` در repository/pipeline tests؛ transport واقعی endpoint-dependent `BLOCKED` |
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

## ماتریس CI و evidence

source run تاریخی موفق: [52244691061](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244691061)

release run تاریخی موفق: [52244693155](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244693155)

**Addendum 2026-12-27:** [source run 52261918784](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52261918784) و [unsigned release run 52262716100](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52262716100) برای commit `e61c4bd4cc7453e02bfb806806ee4dddee6a3489` موفق‌اند. ID و SHA-256 آرشیو artifacts تازه در `RELEASE_NOTES.md` ثبت شده‌اند. این نتایج build/host/package evidence هستند و connectivity واقعی دستگاه/سرور را `DEVICE VERIFIED` نمی‌کنند.

| آزمون | acceptance و نتیجهٔ واقعی | وضعیت |
|---|---|---|
| Flutter analyze + unit/widget tests | analyze و همهٔ tests پاس؛ شامل startup deadline، Shabnam inheritance، naming و VPN Gate credential pipeline | `TEST VERIFIED` |
| Windows Debug + CTest | compile، secure-storage plugin registration، همهٔ native tests و startup marker واقعی main interface با Shabnam پاس | `TEST VERIFIED` |
| Windows Release portable | Release build، CTest، cleanup probe، first main-interface frame بدون startup warning و FontManifest پاس | `TEST VERIFIED` |
| MSI lifecycle | WiX compile/ICE validation، install exit 0، EXE/cleanup/shortcut، launch installed EXE، marker سالم، uninstall exit 0 و حذف residue پاس | `TEST VERIFIED` |
| Android Debug + JVM tests | APK Debug ساخته شد، چهار فایل Shabnam داخل APK تأیید شد و JVM policy tests پاس شد | `BUILD VERIFIED` و host tests `TEST VERIFIED` |
| OpenVPN lifecycle JVM tests | duplicate-connect rejection، ownership فقط پس از accepted `startVPN`، baseline/UUID replay و re-registration در `OpenVpnAttemptPolicyTest` و `OpenVpnStatusTrackerTest` پوشش داده شد؛ run `52261918784` پاس شد | host policy `TEST VERIFIED`؛ device behavior `BLOCKED` |
| Android Release APK/AAB | analyze/tests release، APK و AAB build و چهار weight Shabnam داخل APK پاس | `BUILD VERIFIED` |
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

تمام موارد بالا در Flutter testهای source run و release run پاس شدند: `TEST VERIFIED`.

## VPN Gate behavior (`TEST VERIFIED` در pipeline repository-to-engine)

- L2TP/IPsec: username=`vpn` در metadata قابل‌ارسال و password/PSK=`vpn` در secure storage؛ `connectionSecrets` دقیقاً password و preSharedKey را تحویل می‌دهد.
- SoftEther: username/password=`vpn` ذخیره می‌شود، اما transport همچنان `NOT IMPLEMENTED` و capability preflight باید fail closed باشد.
- OpenVPN: فقط config دارای directive مستقل `auth-user-pass` username/password=`vpn` می‌گیرد؛ config certificate-only credential ندارد. adapterهای external Windows/Android وجود دارند، اما اتصال واقعی engine/server همچنان `NOT VERIFIED` است.
- WireGuard و protocolهای نامرتبط: هیچ VPN Gate credential پیش‌فرض دریافت نمی‌کنند.

## محدودیت‌های باقی‌مانده

- physical Windows 10/11 و Android device matrix، signing، MSI upgrade/rollback/active-tunnel removal و network-dependent probes: `BLOCKED`.
- Windows WireGuard/SoftEther/per-app forwarding و Android SoftEther/domain routing: `NOT IMPLEMENTED`. OpenVPN external adapters: `IMPLEMENTED`/`BUILD VERIFIED` در source/release runهای نامبرده برای `e61c4bd`؛ engine، authentication، traffic و device recovery: `NOT VERIFIED`.
- synchronous `RasDial` اکنون با Dart/native watchdog مهار می‌شود، اما cancellation واقعی خود call و trace روی endpoint واقعی هنوز `BLOCKED` است؛ هیچ ادعای connectivity از compile یا marker استنتاج نمی‌شود.
