import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Small, dependency-free localization layer. Technical values, user profile
/// names and native diagnostics pass through unchanged; application labels are
/// translated when Persian is selected.
class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      const AppLocalizations(Locale('en'));

  String translate(String value) {
    if (locale.languageCode != 'fa') return value;
    return _persian[value] ?? _persian[value.toLowerCase()] ?? value;
  }

  static const Map<String, String> _persian = {
    'dashboard': 'داشبورد',
    'vpn connections': 'اتصالات VPN',
    'split tunneling': 'تونل تقسیم‌شده',
    'split tunnel': 'تونل تقسیم‌شده',
    'rules': 'قوانین',
    'application / domain / ip rules': 'قوانین برنامه، دامنه و IP',
    'network': 'شبکه',
    'network & security': 'شبکه و امنیت',
    'logs': 'لاگ‌ها',
    'about': 'درباره',
    'more': 'بیشتر',
    'full tunnel': 'تونل کامل',
    'split': 'تقسیم‌شده',
    'bypass (vpn except selected)': 'بای‌پس (VPN به‌جز موارد انتخاب‌شده)',
    'bypass': 'بای‌پس',
    'disconnected': 'قطع',
    'connecting': 'در حال اتصال',
    'connected': 'متصل',
    'reconnecting': 'در حال اتصال مجدد',
    'error': 'خطا',
    'connect': 'اتصال',
    'disconnect': 'قطع اتصال',
    'no active connection': 'اتصالی فعال نیست',
    'public ip': 'آی‌پی عمومی',
    'not measured': 'اندازه‌گیری نشده',
    'connections': 'اتصالات',
    'server': 'سرور',
    'protocol': 'پروتکل',
    'uptime': 'مدت اتصال',
    'download': 'دریافت',
    'upload': 'ارسال',
    'data used': 'حجم مصرفی',
    'tunnel mode': 'حالت تونل',
    'profiles': 'پروفایل‌ها',
    'no vpn profiles yet. add one from the connections tab.':
        'هنوز پروفایل VPN وجود ندارد. از بخش اتصالات یکی بسازید.',
    'no connections. tap + to create one.':
        'اتصالی وجود ندارد. برای ساخت روی + بزنید.',
    'new connection': 'اتصال جدید',
    'edit connection': 'ویرایش اتصال',
    'delete connection?': 'اتصال حذف شود؟',
    'cancel': 'انصراف',
    'delete': 'حذف',
    'close': 'بستن',
    'import': 'وارد کردن',
    'export': 'صادر کردن',
    'save': 'ذخیره',
    'add': 'افزودن',
    'imported.': 'وارد شد.',
    'exported profiles (json)': 'پروفایل‌های صادرشده (JSON)',
    'import profiles (json)': 'وارد کردن پروفایل‌ها (JSON)',
    'connection name': 'نام اتصال',
    'vpn provider': 'ارائه‌دهنده VPN',
    'server name or address': 'نام یا آدرس سرور',
    'vpn type': 'نوع VPN',
    'username': 'نام کاربری',
    'password': 'رمز عبور',
    'protocol-specific settings': 'تنظیمات مخصوص پروتکل',
    'private key': 'کلید خصوصی',
    'peer public key': 'کلید عمومی همتا',
    'tunnel address (ip/prefix)': 'آدرس تونل (IP/پیشوند)',
    'endpoint (host:port)': 'نقطه پایانی (host:port)',
    'allowed ips': 'IPهای مجاز',
    'dns': 'DNS',
    'pre-shared key (optional)': 'کلید ازپیش‌اشتراکی (اختیاری)',
    'listen port (0 = automatic)': 'پورت گوش‌دهنده (۰ = خودکار)',
    'mtu': 'MTU',
    'persistent keepalive (s)': 'Keepalive مداوم (ثانیه)',
    'uses the os built-in vpn. no extra config required.':
        'از VPN پیش‌فرض سیستم استفاده می‌کند؛ تنظیم اضافه لازم نیست.',
    'apps': 'برنامه‌ها',
    'domains': 'دامنه‌ها',
    'ip / cidr': 'IP / CIDR',
    'load installed apps': 'بارگذاری برنامه‌های نصب‌شده',
    'loading…': 'در حال بارگذاری…',
    'add selected to vpn': 'افزودن انتخاب‌شده‌ها به VPN',
    'manually add an app': 'افزودن دستی برنامه',
    'add a domain (subdomains are matched automatically).':
        'یک دامنه اضافه کنید (زیر دامنه‌ها خودکار مطابقت داده می‌شوند).',
    'import domain list (one per line)': 'وارد کردن فهرست دامنه (هر خط یک دامنه)',
    'exported rules (json)': 'قوانین صادرشده (JSON)',
    'active tunnel mode': 'حالت تونل فعال',
    'rule resolver (live test)': 'ارزیاب قوانین (آزمون زنده)',
    'resolve route': 'تعیین مسیر',
    'kill switch': 'کلید قطع اضطراری',
    'dns leak protection': 'حفاظت در برابر نشت DNS',
    'automatic reconnect': 'اتصال مجدد خودکار',
    'connect on launch': 'اتصال هنگام راه‌اندازی',
    'block on network change': 'اقدام هنگام تغییر شبکه',
    'protocol & addressing': 'پروتکل و آدرس‌دهی',
    'custom dns': 'DNS سفارشی',
    'live status': 'وضعیت زنده',
    'route table': 'جدول مسیریابی',
    'simulate network change': 'شبیه‌سازی تغییر شبکه',
    'appearance': 'ظاهر',
    'system': 'سیستم',
    'light': 'روشن',
    'dark': 'تیره',
    'language': 'زبان',
    'persian': 'فارسی',
    'english': 'انگلیسی',
    'implemented protocols (native engines)': 'پروتکل‌های پیاده‌سازی‌شده (موتور بومی)',
    'professional vpn client · v0.1.0': 'کلاینت حرفه‌ای VPN · نسخه ۰.۱.۰',
    'vpn': 'VPN',
    'direct': 'مستقیم',
    'application': 'برنامه',
    'domain': 'دامنه',
    'enabled': 'فعال',
    'disabled': 'غیرفعال',
    'priority': 'اولویت',
    'no logs yet. connection events will appear here.':
        'لاگی وجود ندارد. رویدادهای اتصال اینجا نمایش داده می‌شوند.',
    'exported logs (json)': 'لاگ‌های صادرشده (JSON)',
  };
}

class AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en' || locale.languageCode == 'fa';

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture<AppLocalizations>(AppLocalizations(locale));

  @override
  bool shouldReload(covariant AppLocalizationsDelegate old) => false;
}

/// Text with the same commonly used API as Flutter's Text, but translates
/// application labels through [AppLocalizations].
class AppText extends StatelessWidget {
  const AppText(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
    this.softWrap,
    this.textDirection,
  });

  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;
  final bool? softWrap;
  final TextDirection? textDirection;

  @override
  Widget build(BuildContext context) => Text(
        AppLocalizations.of(context).translate(data),
        style: style,
        textAlign: textAlign,
        overflow: overflow,
        maxLines: maxLines,
        softWrap: softWrap,
        textDirection: textDirection,
      );
}
