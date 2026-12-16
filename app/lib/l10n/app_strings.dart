import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Small, dependency-free localization layer for the product's visible UI.
/// Flutter's global delegates provide locale-aware directionality and widgets.
class AppStrings {
  const AppStrings(this.locale);

  final Locale locale;

  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings)!;

  String get code => locale.languageCode;
  bool get isRtl => code == 'fa' || code == 'ar';

  static const supportedLocales = <Locale>[
    Locale('fa'),
    Locale('en'),
    Locale('ar'),
  ];

  static const _translations = <String, Map<String, String>>{
    'en': {
      'dashboard': 'Dashboard', 'connectionOverview': 'Connection overview', 'connections': 'Connections', 'split': 'Split Tunnel',
      'rules': 'Rules', 'network': 'Network', 'logs': 'Logs', 'about': 'About',
      'connected': 'Connected', 'connecting': 'Connecting', 'disconnected': 'Disconnected',
      'reconnecting': 'Reconnecting', 'error': 'Error', 'connect': 'Connect',
      'disconnect': 'Disconnect', 'noActive': 'No active connection',
      'publicIp': 'Public IP', 'server': 'Server', 'protocol': 'Protocol',
      'uptime': 'Uptime', 'download': 'Download', 'upload': 'Upload',
      'dataUsed': 'Data used', 'tunnelMode': 'Tunnel mode', 'profiles': 'Profiles',
      'noProfiles': 'No VPN profiles yet. Add one from Connections.',
      'backendUnavailable': 'Use OpenVPN on Android, or Windows built-in VPN (Automatic, PPTP, L2TP/IPsec, SSTP, IKEv2) on Windows. Split rules are not applied by the built-in Windows tunnel.',
      'language': 'Language', 'preferences': 'Preferences', 'appearance': 'Appearance', 'light': 'Light', 'dark': 'Dark',
      'appName': 'ESMAIRO-V', 'productSubtitle': 'Private network, clearly in control',
      'vpnConnections': 'VPN Connections', 'newConnection': 'New connection',
      'noConnections': 'No connections yet. Add a profile to get started.',
      'protocolsTitle': 'VPN engines', 'engineAvailable': 'Available on this platform', 'notImplemented': 'Not available in this build',
      'safeBuildNote': 'Android uses OpenVPN profiles. Windows supports its built-in Automatic, PPTP, L2TP/IPsec, SSTP and IKEv2 tunnel types. Windows built-in connections currently use full-tunnel routing; split rules, custom DNS and kill-switch settings are not enforced.',
      'import': 'Import', 'export': 'Export', 'default': 'DEFAULT', 'editConnection': 'Edit connection', 'noBackend': 'No VPN transport available', 'engineNeeded': 'Native packet engine is not included in this build.', 'builtInDescription': 'Uses the operating system VPN service.', 'deleteConnection': 'Delete connection?',
      'removeConfirm': 'Remove this connection permanently?', 'cancel': 'Cancel', 'delete': 'Delete',
      'imported': 'Imported.', 'importFailed': 'Import failed', 'importProfiles': 'Import profiles (JSON)',
      'pasteJson': 'Paste exported JSON here…', 'profileName': 'Connection name', 'provider': 'VPN Provider',
      'serverAddress': 'Server name or address', 'vpnType': 'VPN Type', 'username': 'Username', 'password': 'Password',
      'protocolSettings': 'Protocol-specific settings', 'privateKey': 'Private Key', 'publicKey': 'Public Key',
      'endpoint': 'Endpoint (host:port)', 'allowedIPs': 'Allowed IPs', 'dns': 'DNS', 'keepalive': 'Persistent Keepalive (s)',
      'configOvpn': 'Config (.ovpn)', 'caCertificate': 'CA Certificate', 'clientCertificate': 'Client Certificate',
      'tlsKey': 'TLS Key', 'authType': 'Auth Type (certificate|eap-mschapv2|psk)', 'eapIdentity': 'EAP Identity',
      'psk': 'Pre-shared Key', 'save': 'Save', 'fullTunnel': 'Full Tunnel', 'splitMode': 'Split', 'bypass': 'Bypass',
      'apps': 'Apps', 'domains': 'Domains', 'ipCidr': 'IP / CIDR', 'security': 'Security',
      'killSwitch': 'Kill Switch', 'dnsLeak': 'DNS Leak Protection', 'autoReconnect': 'Automatic Reconnect',
      'connectOnLaunch': 'Connect on launch', 'blockOnNetworkChange': 'Block on network change',
      'protocolAddressing': 'Protocol & addressing', 'ipv4': 'IPv4', 'ipv6': 'IPv6', 'customDns': 'Custom DNS',
      'liveStatus': 'Live status', 'routeTable': 'Route table', 'simulateNetworkChange': 'Simulate network change',
      'activeTunnelMode': 'Active tunnel mode', 'rulePriorityHint': 'Rules are evaluated highest-priority first; the first match wins.',
      'resolverTest': 'Rule resolver (live test)', 'resolveRoute': 'Resolve route', 'noLogs': 'No logs yet. Connection events will appear here.',
      'clear': 'Clear', 'pasteDomains': 'Add a domain (subdomains match automatically).',
      'noRules': 'No rules yet. Add them from the Split Tunneling tab.', 'noAppList': 'App list requires the native VPN backend.',
      'loadApps': 'Load installed apps', 'loading': 'Loading…', 'addSelectedApps': 'Add selected to VPN',
      'addAppManually': 'Manually add an app', 'add': 'Add', 'lowerPriority': 'Lower priority',
      'higherPriority': 'Higher priority', 'toggleRoute': 'Toggle VPN/Direct', 'route': 'Route',
      'addIpHint': 'Add IPv4 / IPv6 / CIDR / range (e.g. 10.0.0.0/24).', 'testFlowHint': 'Enter a flow context and see the rule decision.'
    },
    'fa': {
      'dashboard': 'داشبورد', 'connectionOverview': 'نمای کلی اتصال', 'connections': 'اتصال‌ها', 'split': 'تونل گزینشی',
      'rules': 'قوانین', 'network': 'شبکه', 'logs': 'گزارش‌ها', 'about': 'درباره',
      'connected': 'متصل', 'connecting': 'در حال اتصال', 'disconnected': 'قطع‌شده',
      'reconnecting': 'اتصال مجدد', 'error': 'خطا', 'connect': 'اتصال',
      'disconnect': 'قطع اتصال', 'noActive': 'اتصال فعالی وجود ندارد',
      'publicIp': 'آی‌پی عمومی', 'server': 'سرور', 'protocol': 'پروتکل',
      'uptime': 'مدت اتصال', 'download': 'دریافت', 'upload': 'ارسال',
      'dataUsed': 'حجم مصرفی', 'tunnelMode': 'حالت تونل', 'profiles': 'پروفایل‌ها',
      'noProfiles': 'هنوز پروفایل VPN ندارید. از بخش اتصال‌ها یکی اضافه کنید.',
      'backendUnavailable': 'در Android از OpenVPN و در Windows از VPN داخلی ویندوز (Automatic، PPTP، L2TP/IPsec، SSTP و IKEv2) استفاده کنید. قوانین گزینشی در تونل داخلی ویندوز اعمال نمی‌شوند.',
      'language': 'زبان', 'preferences': 'ترجیحات', 'appearance': 'پوستهٔ برنامه', 'light': 'روشن', 'dark': 'تیره',
      'appName': 'ESMAIRO-V', 'productSubtitle': 'شبکهٔ خصوصی، با کنترل شفاف',
      'vpnConnections': 'اتصال‌های VPN', 'newConnection': 'اتصال جدید',
      'noConnections': 'هنوز اتصالی ندارید. برای شروع یک پروفایل اضافه کنید.',
      'protocolsTitle': 'موتورهای VPN', 'engineAvailable': 'در این سیستم‌عامل در دسترس است', 'notImplemented': 'در این نسخه در دسترس نیست',
      'safeBuildNote': 'Android از OpenVPN استفاده می‌کند. Windows از Automatic، PPTP، L2TP/IPsec، SSTP و IKEv2 داخلی پشتیبانی می‌کند. اتصال‌های داخلی ویندوز فعلاً تمام‌تونل هستند؛ قوانین گزینشی، DNS سفارشی و کلید قطع اضطراری اعمال نمی‌شوند.',
      'import': 'درون‌ریزی', 'export': 'برون‌بری', 'default': 'پیش‌فرض', 'editConnection': 'ویرایش اتصال', 'noBackend': 'موتور VPN در دسترس نیست', 'engineNeeded': 'موتور بومی انتقال بسته در این نسخه وجود ندارد.', 'builtInDescription': 'از سرویس VPN سیستم‌عامل استفاده می‌کند.', 'deleteConnection': 'اتصال حذف شود؟',
      'removeConfirm': 'این اتصال برای همیشه حذف شود؟', 'cancel': 'لغو', 'delete': 'حذف',
      'imported': 'درون‌ریزی شد.', 'importFailed': 'درون‌ریزی ناموفق بود', 'importProfiles': 'درون‌ریزی پروفایل‌ها (JSON)',
      'pasteJson': 'JSON خروجی را اینجا وارد کنید…', 'profileName': 'نام اتصال', 'provider': 'ارائه‌دهنده VPN',
      'serverAddress': 'نام یا نشانی سرور', 'vpnType': 'نوع VPN', 'username': 'نام کاربری', 'password': 'گذرواژه',
      'protocolSettings': 'تنظیمات اختصاصی پروتکل', 'privateKey': 'کلید خصوصی', 'publicKey': 'کلید عمومی',
      'endpoint': 'نشانی (میزبان:درگاه)', 'allowedIPs': 'IPهای مجاز', 'dns': 'DNS', 'keepalive': 'Keepalive پایدار (ثانیه)',
      'configOvpn': 'پیکربندی (.ovpn)', 'caCertificate': 'گواهی CA', 'clientCertificate': 'گواهی کاربر',
      'tlsKey': 'کلید TLS', 'authType': 'نوع احراز هویت', 'eapIdentity': 'شناسه EAP', 'psk': 'کلید ازپیش‌مشترک',
      'save': 'ذخیره', 'fullTunnel': 'تونل کامل', 'splitMode': 'گزینشی', 'bypass': 'مستثناکردن',
      'apps': 'برنامه‌ها', 'domains': 'دامنه‌ها', 'ipCidr': 'IP / CIDR', 'security': 'امنیت',
      'killSwitch': 'کلید قطع اضطراری', 'dnsLeak': 'جلوگیری از نشت DNS', 'autoReconnect': 'اتصال مجدد خودکار',
      'connectOnLaunch': 'اتصال هنگام اجرا', 'blockOnNetworkChange': 'مسدودسازی هنگام تغییر شبکه',
      'protocolAddressing': 'پروتکل و آدرس‌دهی', 'ipv4': 'IPv4', 'ipv6': 'IPv6', 'customDns': 'DNS سفارشی',
      'liveStatus': 'وضعیت زنده', 'routeTable': 'جدول مسیرها', 'simulateNetworkChange': 'شبیه‌سازی تغییر شبکه',
      'activeTunnelMode': 'حالت فعال تونل', 'rulePriorityHint': 'قوانین از اولویت بالاتر بررسی می‌شوند؛ اولین تطبیق اجرا می‌شود.',
      'resolverTest': 'آزمایش زندهٔ مسیریابی قانون', 'resolveRoute': 'بررسی مسیر', 'noLogs': 'هنوز گزارشی نیست؛ رویدادهای اتصال اینجا نمایش داده می‌شوند.',
      'clear': 'پاک‌کردن', 'pasteDomains': 'دامنه را اضافه کنید (زیردامنه‌ها هم تطبیق داده می‌شوند).',
      'noRules': 'قانونی نیست. از بخش تونل گزینشی قانون اضافه کنید.', 'noAppList': 'فهرست برنامه‌ها به موتور بومی VPN نیاز دارد.',
      'loadApps': 'بارگذاری برنامه‌های نصب‌شده', 'loading': 'در حال بارگذاری…', 'addSelectedApps': 'افزودن موارد انتخابی به VPN',
      'addAppManually': 'افزودن دستی برنامه', 'add': 'افزودن', 'lowerPriority': 'کاهش اولویت',
      'higherPriority': 'افزایش اولویت', 'toggleRoute': 'تغییر مسیر VPN/مستقیم', 'route': 'مسیر',
      'addIpHint': 'IPv4 / IPv6 / CIDR / بازه اضافه کنید (مثلاً 10.0.0.0/24).', 'testFlowHint': 'زمینهٔ جریان را وارد کنید تا تصمیم قانون نمایش داده شود.'
    },
    'ar': {
      'dashboard': 'لوحة التحكم', 'connectionOverview': 'نظرة عامة على الاتصال', 'connections': 'الاتصالات', 'split': 'النفق المنقسم',
      'rules': 'القواعد', 'network': 'الشبكة', 'logs': 'السجلات', 'about': 'حول التطبيق',
      'connected': 'متصل', 'connecting': 'جارٍ الاتصال', 'disconnected': 'غير متصل',
      'reconnecting': 'إعادة الاتصال', 'error': 'خطأ', 'connect': 'اتصال',
      'disconnect': 'قطع الاتصال', 'noActive': 'لا يوجد اتصال نشط',
      'publicIp': 'عنوان IP العام', 'server': 'الخادم', 'protocol': 'البروتوكول',
      'uptime': 'مدة الاتصال', 'download': 'التنزيل', 'upload': 'الرفع',
      'dataUsed': 'البيانات المستخدمة', 'tunnelMode': 'وضع النفق', 'profiles': 'الملفات الشخصية',
      'noProfiles': 'لا توجد ملفات VPN بعد. أضف ملفاً من قسم الاتصالات.',
      'backendUnavailable': 'استخدم OpenVPN على Android أو VPN المدمج في Windows (Automatic وPPTP وL2TP/IPsec وSSTP وIKEv2). لا تُطبّق قواعد النفق المنقسم على نفق Windows المدمج.',
      'language': 'اللغة', 'preferences': 'التفضيلات', 'appearance': 'المظهر', 'light': 'فاتح', 'dark': 'داكن',
      'appName': 'ESMAIRO-V', 'productSubtitle': 'شبكة خاصة وتحكم واضح',
      'vpnConnections': 'اتصالات VPN', 'newConnection': 'اتصال جديد',
      'noConnections': 'لا توجد اتصالات بعد. أضف ملفاً للبدء.',
      'protocolsTitle': 'محركات VPN', 'engineAvailable': 'متاح على هذا النظام الأساسي', 'notImplemented': 'غير متوفر في هذا الإصدار',
      'safeBuildNote': 'يستخدم Android ملفات OpenVPN. يدعم Windows أنواع Automatic وPPTP وL2TP/IPsec وSSTP وIKEv2 المدمجة. اتصالات Windows المدمجة تستخدم النفق الكامل حالياً؛ لا تُطبّق قواعد تقسيم النفق أو DNS المخصص أو مفتاح الإيقاف.',
      'import': 'استيراد', 'export': 'تصدير', 'default': 'افتراضي', 'editConnection': 'تعديل الاتصال', 'noBackend': 'محرك VPN غير متوفر', 'engineNeeded': 'محرك نقل الحزم الأصلي غير مضمّن في هذا الإصدار.', 'builtInDescription': 'يستخدم خدمة VPN الخاصة بنظام التشغيل.', 'deleteConnection': 'حذف الاتصال؟',
      'removeConfirm': 'هل تريد حذف هذا الاتصال نهائياً؟', 'cancel': 'إلغاء', 'delete': 'حذف',
      'imported': 'تم الاستيراد.', 'importFailed': 'فشل الاستيراد', 'importProfiles': 'استيراد الملفات (JSON)',
      'pasteJson': 'الصق JSON المُصدّر هنا…', 'profileName': 'اسم الاتصال', 'provider': 'مزود VPN',
      'serverAddress': 'اسم الخادم أو عنوانه', 'vpnType': 'نوع VPN', 'username': 'اسم المستخدم', 'password': 'كلمة المرور',
      'protocolSettings': 'إعدادات البروتوكول', 'privateKey': 'المفتاح الخاص', 'publicKey': 'المفتاح العام',
      'endpoint': 'نقطة النهاية (المضيف:المنفذ)', 'allowedIPs': 'عناوين IP المسموح بها', 'dns': 'DNS', 'keepalive': 'Keepalive دائم (ثانية)',
      'configOvpn': 'ملف الإعداد (.ovpn)', 'caCertificate': 'شهادة CA', 'clientCertificate': 'شهادة العميل',
      'tlsKey': 'مفتاح TLS', 'authType': 'نوع المصادقة', 'eapIdentity': 'هوية EAP', 'psk': 'المفتاح المشترك مسبقاً',
      'save': 'حفظ', 'fullTunnel': 'نفق كامل', 'splitMode': 'منقسم', 'bypass': 'تجاوز',
      'apps': 'التطبيقات', 'domains': 'النطاقات', 'ipCidr': 'IP / CIDR', 'security': 'الأمان',
      'killSwitch': 'مفتاح الإيقاف', 'dnsLeak': 'منع تسرب DNS', 'autoReconnect': 'إعادة الاتصال تلقائياً',
      'connectOnLaunch': 'الاتصال عند التشغيل', 'blockOnNetworkChange': 'الحظر عند تغيير الشبكة',
      'protocolAddressing': 'البروتوكول والعناونة', 'ipv4': 'IPv4', 'ipv6': 'IPv6', 'customDns': 'DNS مخصص',
      'liveStatus': 'الحالة المباشرة', 'routeTable': 'جدول المسارات', 'simulateNetworkChange': 'محاكاة تغيير الشبكة',
      'activeTunnelMode': 'وضع النفق النشط', 'rulePriorityHint': 'تُفحص القواعد من الأعلى أولوية؛ أول تطابق هو المعتمد.',
      'resolverTest': 'اختبار مباشر لتحديد المسار', 'resolveRoute': 'تحديد المسار', 'noLogs': 'لا توجد سجلات بعد. ستظهر أحداث الاتصال هنا.',
      'clear': 'مسح', 'pasteDomains': 'أضف نطاقاً (تُطابق النطاقات الفرعية تلقائياً).',
      'noRules': 'لا توجد قواعد بعد. أضفها من قسم النفق المنقسم.', 'noAppList': 'قائمة التطبيقات تتطلب محرك VPN أصلياً.',
      'loadApps': 'تحميل التطبيقات المثبتة', 'loading': 'جارٍ التحميل…', 'addSelectedApps': 'إضافة المحدد إلى VPN',
      'addAppManually': 'إضافة تطبيق يدوياً', 'add': 'إضافة', 'lowerPriority': 'خفض الأولوية',
      'higherPriority': 'رفع الأولوية', 'toggleRoute': 'تبديل مسار VPN/مباشر', 'route': 'المسار',
      'addIpHint': 'أضف IPv4 / IPv6 / CIDR / نطاقاً (مثال 10.0.0.0/24).', 'testFlowHint': 'أدخل بيانات التدفق لعرض قرار القاعدة.'
    },
  };

  String text(String key) => _translations[code]?[key] ?? _translations['en']![key] ?? key;

  String get statusConnected => text('connected');
  String status(String statusName) => text(statusName);
}

class AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const AppStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppStrings.supportedLocales.any((supported) => supported.languageCode == locale.languageCode);

  @override
  Future<AppStrings> load(Locale locale) => SynchronousFuture(
        AppStrings(Locale(locale.languageCode)),
      );

  @override
  bool shouldReload(AppStringsDelegate old) => false;
}
