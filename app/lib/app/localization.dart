import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:esmairo_v/core/models/log_entry.dart';

/// Application strings for English, Persian and Arabic.
///
/// The English value is the source text. Keys are normalized case-insensitively
/// so the existing labels can be migrated without changing their stored data.
/// A value with ``{placeholders}`` is a template; dynamic profile names, IPs,
/// package names and other user data are inserted only after translation.
class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static const supportedLanguageCodes = <String>{'en', 'fa', 'ar'};

  /// Read-only catalog access for completeness tests and tooling.
  static Map<String, List<String>> get catalog => _translations;

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      const AppLocalizations(Locale('en'));

  int get _languageIndex => switch (locale.languageCode) {
        'fa' => 1,
        'ar' => 2,
        _ => 0,
      };

  TextDirection get textDirection => locale.languageCode == 'en'
      ? TextDirection.ltr
      : supportedLanguageCodes.contains(locale.languageCode)
          ? TextDirection.rtl
          : TextDirection.ltr;

  /// Returns the translated string and fills any ``{name}`` placeholders.
  /// Unknown technical values are deliberately returned unchanged.
  String translate(String value, [Map<String, String> args = const {}]) =>
      _translate(value, args, false);

  /// Translates an error at the presentation boundary. Known native messages
  /// retain their dynamic details. An unrecognized native diagnostic is wrapped
  /// in a localized heading instead of being discarded: the original detail is
  /// still needed to diagnose strongSwan, RAS, and platform SDK failures.
  String translateError(String value, [Map<String, String> args = const {}]) =>
      _translate(value, args, true);

  String _translate(String value, Map<String, String> args, bool errorContext) {
    if (value.isEmpty) return value;
    final index = _languageIndex;
    // Exception wrappers are transport details, not part of the localized
    // message. Keep the canonical value intact, but let known native
    // diagnostics match their catalog entries when presented as an error.
    final source = errorContext ? _withoutExceptionPrefix(value) : value;
    final key = _normalize(source);
    final exact = _normalizedTranslations[key];
    var matched = exact != null;
    var result = exact != null ? exact[index] : source;
    var values = Map<String, String>.of(args);

    // Native diagnostics and older saved logs are often complete sentences,
    // rather than a key. Match the same templates used by the UI so those
    // messages are localized too, while retaining their dynamic details.
    if (exact == null) {
      final templates = _translations.entries
          .where((entry) => entry.key.contains('{'))
          .toList()
        ..sort((a, b) => b.key.length.compareTo(a.key.length));
      for (final entry in templates) {
        final names = _placeholderNames(entry.key);
        if (names.isEmpty) continue;
        final pattern = StringBuffer('^');
        var previous = 0;
        for (final match in _placeholderPattern.allMatches(entry.key)) {
          pattern
            ..write(RegExp.escape(entry.key.substring(previous, match.start)))
            ..write('(.+?)');
          previous = match.end;
        }
        pattern.write(RegExp.escape(entry.key.substring(previous)));
        pattern.write(r'$');
        final match = RegExp(
          pattern.toString(),
          caseSensitive: false,
          dotAll: true,
        ).firstMatch(source.trim());
        if (match == null) continue;
        for (var i = 0; i < names.length; i++) {
          values.putIfAbsent(names[i], () => match.group(i + 1) ?? '');
        }
        result = entry.value[index];
        matched = true;
        break;
      }
    }

    for (final name in _translatableTemplateArguments) {
      final argument = values[name];
      if (argument != null) {
        final translated = _normalizedTranslations[_normalize(argument)];
        values[name] = translated == null ? argument : translated[index];
      }
    }
    if (!matched && errorContext) {
      // Never replace an unrecognized native diagnostic with "Unknown error".
      // The detail may contain the only actionable strongSwan/RAS error code or
      // JNI message. Keep it intact and localize only the surrounding heading.
      final diagnostic = _translations['native vpn diagnostic: {detail}']![index];
      return _fill(diagnostic, <String, String>{'detail': sanitizeLogMessage(source)});
    }
    if (errorContext) values = _sanitizeErrorArgs(values);
    final filled = _fill(result, values);
    return errorContext ? sanitizeLogMessage(filled) : filled;
  }

  static const _diagnosticArgumentNames = <String>{
    'error',
    'detail',
    'reason',
    'message',
    'cause',
  };

  // These placeholders represent enum-like UI values in native messages. Do
  // not translate free-form values such as server, endpoint, name or error.
  static const _translatableTemplateArguments = <String>{
    'protocol',
    'type',
    'route',
    'mode',
    'status',
    'operation',
    'enabled',
  };

  Map<String, String> _sanitizeErrorArgs(Map<String, String> args) {
    final result = Map<String, String>.of(args);
    for (final name in _diagnosticArgumentNames) {
      final value = result[name];
      if (value != null && value.isNotEmpty) {
        result[name] = _translate(value, const {}, true);
      }
    }
    return result;
  }

  String tr(String key, [Map<String, String> args = const {}]) =>
      translate(key, args);

  static String _normalize(String value) => value
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .toLowerCase();

  static String _withoutExceptionPrefix(String value) {
    const prefixes = <String>[
      'VpnEngineException: ',
      'VpnProcessException: ',
      'Exception: ',
    ];
    final trimmed = value.trim();
    for (final prefix in prefixes) {
      if (trimmed.startsWith(prefix)) {
        return trimmed.substring(prefix.length);
      }
    }
    return value;
  }

  static final RegExp _placeholderPattern = RegExp(r'\{([A-Za-z][A-Za-z0-9_]*)\}');

  static List<String> _placeholderNames(String value) =>
      _placeholderPattern.allMatches(value).map((m) => m.group(1)!).toList();

  static String _fill(String template, Map<String, String> args) {
    var result = template;
    for (final entry in args.entries) {
      result = result.replaceAll('{' + entry.key + '}', entry.value);
    }
    return result;
  }

  // Each row is [English, Persian, Arabic]. Keep technical protocol names and
  // JSON/IP identifiers unchanged; they are not prose and must not be translated.
  static const _translations = <String, List<String>>{
    // Navigation and shared actions.
    'dashboard': ['Dashboard', 'داشبورد', 'لوحة التحكم'],
    'connections': ['Connections', 'اتصالات', 'الاتصالات'],
    'vpn connections': ['VPN Connections', 'اتصالات VPN', 'اتصالات VPN'],
    'split tunnel': ['Split Tunnel', 'تونل تقسیم‌شده', 'النفق المجزأ'],
    'split tunneling': ['Split Tunneling', 'تونل تقسیم‌شده', 'النفق المجزأ'],
    'rules': ['Rules', 'قوانین', 'القواعد'],
    'application / domain / ip rules': [
      'Application / Domain / IP Rules',
      'قوانین برنامه، دامنه و IP',
      'قواعد التطبيق والنطاق وعنوان IP',
    ],
    'network': ['Network', 'شبکه', 'الشبكة'],
    'network & security': ['Network & Security', 'شبکه و امنیت', 'الشبكة والأمان'],
    'logs': ['Logs', 'لاگ‌ها', 'السجلات'],
    'about': ['About', 'درباره', 'حول'],
    'more': ['More', 'بیشتر', 'المزيد'],
    'connect': ['Connect', 'اتصال', 'اتصال'],
    'disconnect': ['Disconnect', 'قطع اتصال', 'فصل الاتصال'],
    'edit': ['Edit', 'ویرایش', 'تعديل'],
    'delete': ['Delete', 'حذف', 'حذف'],
    'cancel': ['Cancel', 'انصراف', 'إلغاء'],
    'close': ['Close', 'بستن', 'إغلاق'],
    'save': ['Save', 'ذخیره', 'حفظ'],
    'add': ['Add', 'افزودن', 'إضافة'],
    'import': ['Import', 'وارد کردن', 'استيراد'],
    'export': ['Export', 'صادر کردن', 'تصدير'],
    'clear': ['Clear', 'پاک کردن', 'مسح'],
    'refresh': ['Refresh', 'بارگذاری مجدد', 'تحديث'],
    'remove dns': ['Remove DNS', 'حذف DNS', 'إزالة DNS'],
    'default': ['Default', 'پیش‌فرض', 'افتراضي'],
    'set as default': ['Set as default', 'به‌عنوان پیش‌فرض', 'تعيين كافتراضي'],
    'connection actions': ['Connection actions', 'اقدامات اتصال', 'إجراءات الاتصال'],
    'new connection': ['New connection', 'اتصال جدید', 'اتصال جديد'],
    'edit connection': ['Edit connection', 'ویرایش اتصال', 'تعديل الاتصال'],
    'delete connection?': ['Delete connection?', 'اتصال حذف شود؟', 'حذف الاتصال؟'],
    'language': ['Language', 'زبان', 'اللغة'],
    'english': ['English', 'انگلیسی', 'الإنجليزية'],
    'persian': ['Persian', 'فارسی', 'الفارسية'],
    'arabic': ['Arabic', 'عربی', 'العربية'],
    'appearance': ['Appearance', 'ظاهر', 'المظهر'],
    'system': ['System', 'سیستم', 'النظام'],
    'light': ['Light', 'روشن', 'فاتح'],
    'dark': ['Dark', 'تیره', 'داكن'],

    // Connection states and dashboard.
    'disconnected': ['Disconnected', 'قطع', 'غير متصل'],
    'connecting': ['Connecting', 'در حال اتصال', 'جارٍ الاتصال'],
    'connected': ['Connected', 'متصل', 'متصل'],
    'reconnecting': ['Reconnecting', 'در حال اتصال مجدد', 'إعادة الاتصال'],
    'error': ['Error', 'خطا', 'خطأ'],
    'no active connection': ['No active connection', 'اتصالی فعال نیست', 'لا يوجد اتصال نشط'],
    'public ip': ['Public IP', 'آی‌پی عمومی', 'عنوان IP العام'],
    'not measured': ['Not measured', 'اندازه‌گیری نشده', 'غير مقاس'],
    'server': ['Server', 'سرور', 'الخادم'],
    'protocol': ['Protocol', 'پروتکل', 'البروتوكول'],
    'uptime': ['Uptime', 'مدت اتصال', 'مدة الاتصال'],
    '↓ download': ['↓ Download', '↓ دریافت', '↓ تنزيل'],
    '↑ upload': ['↑ Upload', '↑ إرسال', '↑ رفع'],
    'data used': ['Data used', 'حجم مصرفی', 'البيانات المستعملة'],
    'tunnel mode': ['Tunnel mode', 'حالت تونل', 'وضع النفق'],
    'profiles': ['Profiles', 'پروفایل‌ها', 'الملفات'],
    'no vpn profiles yet. add one from the connections tab.': [
      'No VPN profiles yet. Add one from the Connections tab.',
      'هنوز پروفایل VPN وجود ندارد. از بخش اتصالات یکی بسازید.',
      'لا توجد ملفات VPN بعد. أضف واحداً من تبويب الاتصالات.',
    ],
    'no connections. tap + to create one.': [
      'No connections. Tap + to create one.',
      'اتصالی وجود ندارد. برای ساخت روی + بزنید.',
      'لا توجد اتصالات. اضغط + لإنشاء واحدة.',
    ],
    '{h}h {m}m': ['{h}h {m}m', '{h} ساعت {m} دقیقه', '{h} ساعة {m} دقيقة'],
    '{m}m {s}s': ['{m}m {s}s', '{m} دقیقه {s} ثانیه', '{m} دقيقة {s} ثانية'],
    '{s}s': ['{s}s', '{s} ثانیه', '{s} ثانية'],

    // Profiles, dialogs and validation.
    'connection name': ['Connection name', 'نام اتصال', 'اسم الاتصال'],
    'server name or address': ['Server name or address', 'نام یا آدرس سرور', 'اسم أو عنوان الخادم'],
    'vpn provider': ['VPN Provider', 'ارائه‌دهنده VPN', 'مزوّد VPN'],
    'vpn type': ['VPN Type', 'نوع VPN', 'نوع VPN'],
    'username': ['Username', 'نام کاربری', 'اسم المستخدم'],
    'password': ['Password', 'رمز عبور', 'كلمة المرور'],
    'protocol-specific settings': [
      'Protocol-specific settings',
      'تنظیمات مخصوص پروتکل',
      'إعدادات البروتوكول',
    ],
    'configuration can be saved; connection is blocked because this engine is not implemented.': [
      'Configuration can be saved; connection is blocked because this engine is not implemented.',
      'پیکربندی قابل ذخیره است؛ اتصال به دلیل پیاده‌سازی نشدن این موتور مسدود است.',
      'يمكن حفظ الإعدادات؛ الاتصال محظور لأن هذا المحرك غير مُنفَّذ.',
    ],
    'configuration saved — connection is blocked': [
      'Configuration saved — connection is blocked',
      'پیکربندی ذخیره شد — اتصال مسدود است',
      'تم حفظ الإعدادات — الاتصال محظور',
    ],
    'config (.ovpn)': ['Config (.ovpn)', 'پیکربندی (.ovpn)', 'الإعدادات (.ovpn)'],
    'ca certificate': ['CA Certificate', 'گواهی CA', 'شهادة CA'],
    'client certificate': ['Client Certificate', 'گواهی کلاینت', 'شهادة العميل'],
    'tls key': ['TLS Key', 'کلید TLS', 'مفتاح TLS'],
    'auth type (certificate|eap-mschapv2|psk)': [
      'Auth Type (certificate|eap-mschapv2|psk)',
      'نوع احراز هویت (certificate|eap-mschapv2|psk)',
      'نوع المصادقة (certificate|eap-mschapv2|psk)',
    ],
    'eap identity': ['EAP Identity', 'هویت EAP', 'هوية EAP'],
    'pre-shared key': ['Pre-shared Key', 'کلید ازپیش‌اشتراکی', 'المفتاح المشترك مسبقاً'],
    'ipsec gateway (optional)': [
      'IPsec Gateway (optional)',
      'دروازه IPsec (اختیاری)',
      'بوابة IPsec (اختياري)',
    ],
    'certificate thumbprint (optional)': [
      'Certificate Thumbprint (optional)',
      'اثر انگشت گواهی (اختیاری)',
      'بصمة الشهادة (اختياري)',
    ],
    'hub name': ['Hub Name', 'نام هاب', 'اسم المركز'],
    'port': ['Port', 'پورت', 'المنفذ'],
    'user id / uuid': ['User ID / UUID', 'شناسه کاربر / UUID', 'معرّف المستخدم / UUID'],
    'transport': ['Transport', 'انتقال', 'النقل'],
    'tunnel type': ['Tunnel Type', 'نوع تونل', 'نوع النفق'],
    'protocol & addressing': [
      'Protocol & addressing',
      'پروتکل و آدرس‌دهی',
      'البروتوكول والعناوين',
    ],
    'remove "{name}" permanently?': [
      'Remove "{name}" permanently?',
      '«{name}» برای همیشه حذف شود؟',
      'حذف «{name}» نهائياً؟',
    ],
    'exported profiles (json)': [
      'Exported profiles (JSON)',
      'پروفایل‌های صادرشده (JSON)',
      'الملفات المصدّرة (JSON)',
    ],
    'import profiles (json)': [
      'Import profiles (JSON)',
      'وارد کردن پروفایل‌ها (JSON)',
      'استيراد الملفات (JSON)',
    ],
    'paste exported json here…': [
      'Paste exported JSON here…',
      'JSON صادرشده را اینجا بچسبانید…',
      'الصق JSON المصدّر هنا…',
    ],
    'imported.': ['Imported.', 'وارد شد.', 'تم الاستيراد.'],
    'import failed: {error}': [
      'Import failed: {error}',
      'خطای واردات: {error}',
      'فشل الاستيراد: {error}',
    ],
    'could not save the profile: {error}': [
      'Could not save the profile: {error}',
      'ذخیره پروفایل ممکن نشد: {error}',
      'تعذر حفظ الملف: {error}',
    ],
    'this engine is not implemented. it cannot be saved as an active connection or reported as connected.': [
      'This engine is not implemented. It cannot be saved as an active connection or reported as connected.',
      'این موتور پیاده‌سازی نشده است. نمی‌توان آن را به‌عنوان اتصال فعال ذخیره یا متصل گزارش کرد.',
      'هذا المحرك غير مُنفَّذ. لا يمكن حفظه كاتصال نشط أو الإبلاغ عنه كمتصل.',
    ],
    'this engine is not implemented and cannot be connected.': [
      'This engine is not implemented and cannot be connected.',
      'این موتور پیاده‌سازی نشده و قابل اتصال نیست.',
      'هذا المحرك غير مُنفَّذ ولا يمكن الاتصال به.',
    ],
    'the {protocol} engine is not implemented on this platform.': [
      'The {protocol} engine is not implemented on this platform.',
      'موتور {protocol} در این پلتفرم پیاده‌سازی نشده است.',
      'محرك {protocol} غير مُنفَّذ على هذه المنصة.',
    ],
    'connection name and server are required.': [
      'Connection name and server are required.',
      'نام اتصال و سرور الزامی است.',
      'اسم الاتصال والخادم مطلوبان.',
    ],
    'listen port, mtu and keepalive contain invalid values.': [
      'Listen port, MTU and keepalive contain invalid values.',
      'پورت گوش‌دهنده، MTU و keepalive مقادیر نامعتبر دارند.',
      'منفذ الاستماع و MTU و keepalive تحتوي على قيم غير صالحة.',
    ],
    'wireguard keys, endpoint, allowed ips and tunnel address are required.': [
      'WireGuard keys, endpoint, Allowed IPs and tunnel address are required.',
      'کلیدهای WireGuard، نقطه پایانی، IPهای مجاز و آدرس تونل الزامی هستند.',
      'مفاتيح WireGuard ونقطة النهاية وعناوين IP المسموحة وعنوان النفق مطلوبة.',
    ],
    'private key': ['Private Key', 'کلید خصوصی', 'المفتاح الخاص'],
    'peer public key': ['Peer Public Key', 'کلید عمومی همتا', 'المفتاح العام للند'],
    'tunnel address (ip/prefix)': [
      'Tunnel Address (IP/prefix)',
      'آدرس تونل (IP/پیشوند)',
      'عنوان النفق (IP/البادئة)',
    ],
    'endpoint (host:port)': [
      'Endpoint (host:port)',
      'نقطه پایانی (host:port)',
      'نقطة النهاية (host:port)',
    ],
    'allowed ips': ['Allowed IPs', 'IPهای مجاز', 'عناوين IP المسموحة'],
    'dns': ['DNS', 'DNS', 'DNS'],
    'pre-shared key (optional)': [
      'Pre-shared Key (optional)',
      'کلید ازپیش‌اشتراکی (اختیاری)',
      'المفتاح المشترك مسبقاً (اختياري)',
    ],
    'listen port (0 = automatic)': [
      'Listen Port (0 = automatic)',
      'پورت گوش‌دهنده (۰ = خودکار)',
      'منفذ الاستماع (0 = تلقائي)',
    ],
    'mtu': ['MTU', 'MTU', 'MTU'],
    'persistent keepalive (s)': [
      'Persistent Keepalive (s)',
      'Keepalive مداوم (ثانیه)',
      'keepalive المستمر (ثانية)',
    ],
    'unsupported': ['Unsupported', 'پشتیبانی نمی‌شود', 'غير مدعوم'],
    'protocol option': ['{protocol} (unsupported)', '{protocol} (پشتیبانی نمی‌شود)', '{protocol} (غير مدعوم)'],
    'builtin': ['Built-in', 'پیش‌فرض', 'مدمج'],
    'iprange': ['IP / CIDR', 'IP / CIDR', 'IP / CIDR'],
    'not implemented — connection is blocked': [
      'Not implemented — connection is blocked',
      'پیاده‌سازی نشده — اتصال مسدود است',
      'غير مُنفَّذ — الاتصال محظور',
    ],
    'available on android and windows (native engine)': [
      'Available on Android and Windows (native engine)',
      'در Android و Windows در دسترس است (موتور بومی)',
      'متاح على Android و Windows (محرك أصلي)',
    ],

    // Protocol, provider and rule labels. Stable enum names remain in JSON.
    'wireguard': ['WireGuard', 'WireGuard', 'WireGuard'],
    'openvpn': ['OpenVPN', 'OpenVPN', 'OpenVPN'],
    'ikev2': ['IKEv2', 'IKEv2', 'IKEv2'],
    'built-in': ['Built-in', 'پیش‌فرض', 'مدمج'],
    'builtIn': ['Built-in', 'پیش‌فرض', 'مدمج'],
    'windows (built-in)': ['Windows (built-in)', 'Windows پیش‌فرض', 'الويندوز المدمج'],
    'l2tp/ipsec': ['L2TP/IPsec', 'L2TP/IPsec', 'L2TP/IPsec'],
    'vpn': ['VPN', 'VPN', 'VPN'],
    'direct': ['Direct', 'مستقیم', 'مباشر'],
    'application': ['Application', 'برنامه', 'التطبيق'],
    'domain': ['Domain', 'دامنه', 'النطاق'],
    'ip / cidr': ['IP / CIDR', 'IP / CIDR', 'IP / CIDR'],
    'full': ['Full', 'کامل', 'كامل'],
    'full tunnel': ['Full Tunnel', 'تونل کامل', 'النفق الكامل'],
    'split': ['Split', 'تقسیم‌شده', 'مجزأ'],
    'bypass': ['Bypass', 'بای‌پس', 'تجاوز'],
    'bypass (vpn except selected)': [
      'Bypass (VPN except selected)',
      'بای‌پس (VPN به‌جز موارد انتخاب‌شده)',
      'تجاوز (VPN باستثناء المحدد)',
    ],
    'enabled': ['Enabled', 'فعال', 'مفعّل'],
    'disabled': ['Disabled', 'غیرفعال', 'معطّل'],
    'priority': ['Priority', 'اولویت', 'الأولوية'],
    'apps': ['Apps', 'برنامه‌ها', 'التطبيقات'],
    'domains': ['Domains', 'دامنه‌ها', 'النطاقات'],
    'all traffic goes through the vpn tunnel.': [
      'All traffic goes through the VPN tunnel.',
      'تمام ترافیک از تونل VPN عبور می‌کند.',
      'يتم توجيه كل حركة المرور عبر نفق VPN.',
    ],
    'only selected apps/domains/ips use the vpn; everything else goes direct.': [
      'Only selected apps/domains/IPs use the VPN; everything else goes direct.',
      'فقط برنامه‌ها، دامنه‌ها و IPهای انتخاب‌شده از VPN استفاده می‌کنند؛ بقیه مستقیم است.',
      'تستخدم التطبيقات والنطاقات وعناوين IP المحددة فقط VPN؛ الباقي مباشر.',
    ],
    'all traffic uses the vpn except the selected apps/domains/ips (direct).': [
      'All traffic uses the VPN except the selected apps/domains/IPs (direct).',
      'تمام ترافیک از VPN استفاده می‌کند به‌جز برنامه‌ها، دامنه‌ها و IPهای انتخاب‌شده (مستقیم).',
      'يتم توجيه كل حركة المرور عبر VPN باستثناء التطبيقات والنطاقات وعناوين IP المحددة (مباشرة).',
    ],
    'load installed apps': ['Load installed apps', 'بارگذاری برنامه‌های نصب‌شده', 'تحميل التطبيقات المثبتة'],
    'loading…': ['Loading…', 'در حال بارگذاری…', 'جارٍ التحميل…'],
    'add selected to vpn': ['Add selected to VPN', 'افزودن انتخاب‌شده‌ها به VPN', 'إضافة المحدد إلى VPN'],
    'manually add an app': ['Manually add an app', 'افزودن دستی برنامه', 'إضافة تطبيق يدوياً'],
    'package name (com.x)': ['Package name (com.x)', 'نام بسته (com.x)', 'اسم الحزمة (com.x)'],
    'could not load installed apps: {error}': [
      'Could not load installed apps: {error}',
      'بارگیری برنامه‌های نصب‌شده ممکن نشد: {error}',
      'تعذر تحميل التطبيقات المثبتة: {error}',
    ],
    'per-application routing is not implemented by the windows native backend. saved app rules will be rejected; remove them before connecting.': [
      'Per-application routing is not implemented by the Windows native backend. Saved app rules will be rejected; remove them before connecting.',
      'مسیر‌یابی برنامه‌ای توسط موتور بومی ویندوز پیاده‌سازی نشده است. قوانین برنامه ذخیره‌شده رد می‌شوند؛ قبل از اتصال آن‌ها را حذف کنید.',
      'توجيه التطبيقات غير مُنفَّذ في المحرك الأصلي لنظام Windows. ستُرفض قواعد التطبيقات المحفوظة؛ احذفها قبل الاتصال.',
    ],
    'app list requires the native engine (android vpnservice). you can still add apps manually by package name.': [
      'App list requires the native engine (Android VpnService). You can still add apps manually by package name.',
      'فهرست برنامه به موتور بومی (Android VpnService) نیاز دارد. همچنان می‌توانید برنامه‌ها را دستی با نام بسته اضافه کنید.',
      'تتطلب قائمة التطبيقات المحرك الأصلي (Android VpnService). يمكنك أيضاً إضافة التطبيقات يدوياً باسم الحزمة.',
    ],
    'domain rules are rejected by the current native planners because they do not provide dns-aware forwarding. saved domain rules will be rejected; remove them before connecting.': [
      'Domain rules are rejected by the current native planners because they do not provide DNS-aware forwarding. Saved domain rules will be rejected; remove them before connecting.',
      'قوانین دامنه توسط موتورهای بومی فعلی رد می‌شوند زیرا مسیریابی آگاه از DNS ارائه نمی‌دهند. قوانین دامنه ذخیره‌شده رد می‌شوند؛ قبل از اتصال آن‌ها را حذف کنید.',
      'تُرفض قواعد النطاق من المحركات الأصلية الحالية لأنها لا توفر توجيهًا واعياً بـ DNS. ستُرفض قواعد النطاق المحفوظة؛ احذفها قبل الاتصال.',
    ],
    'add a domain (subdomains are matched automatically).': [
      'Add a domain (subdomains are matched automatically).',
      'یک دامنه اضافه کنید (زیر دامنه‌ها خودکار مطابقت داده می‌شوند).',
      'أضف نطاقاً (تتم مطابقة النطاقات الفرعية تلقائياً).',
    ],
    'import domain list (one per line)': [
      'Import domain list (one per line)',
      'وارد کردن فهرست دامنه (هر خط یک دامنه)',
      'استيراد قائمة النطاقات (نطاق في كل سطر)',
    ],
    'exported rules (json)': ['Exported rules (JSON)', 'قوانین صادرشده (JSON)', 'القواعد المصدّرة (JSON)'],
    'ip/cidr rules require the android or windows native planner. saved network rules will be rejected; remove them before connecting.': [
      'IP/CIDR rules require the Android or Windows native planner. Saved network rules will be rejected; remove them before connecting.',
      'قوانین IP/CIDR به موتور بومی Android یا Windows نیاز دارند. قوانین شبکه ذخیره‌شده رد می‌شوند؛ قبل از اتصال آن‌ها را حذف کنید.',
      'تتطلب قواعد IP/CIDR محركاً أصلياً من Android أو Windows. ستُرفض قواعد الشبكة المحفوظة؛ احذفها قبل الاتصال.',
    ],
    'add ipv4 / ipv6 / cidr / range rules. vpn and direct exceptions are compiled with priority; domain rules and mixed app/network rules remain unsupported.': [
      'Add IPv4 / IPv6 / CIDR / range rules. VPN and direct exceptions are compiled with priority; domain rules and mixed app/network rules remain unsupported.',
      'قوانین IPv4 / IPv6 / CIDR / بازه اضافه کنید. استثنا‌های VPN و مستقیم با اولویت کامپایل می‌شوند؛ قوانین دامنه و برنامه/شبکه ترکیبی همچنان پشتیبانی نمی‌شوند.',
      'أضف قواعد IPv4 / IPv6 / CIDR / النطاق. تُجمع استثناءات VPN والمباشرة حسب الأولوية؛ قواعد النطاق والتطبيقات/الشبكة المختلطة ما زالت غير مدعومة.',
    ],
    'add ipv4 / ipv6 / cidr / range vpn routes (for example 10.0.0.0/24). this windows planner rejects direct network exceptions.': [
      'Add IPv4 / IPv6 / CIDR / range VPN routes (for example 10.0.0.0/24). This Windows planner rejects direct network exceptions.',
      'مسیرهای VPN برای IPv4 / IPv6 / CIDR / بازه اضافه کنید (مثلاً 10.0.0.0/24). این موتور ویندوز استثنا‌های شبکه مستقیم را رد می‌کند.',
      'أضف مسارات VPN لـ IPv4 / IPv6 / CIDR / النطاق (مثال 10.0.0.0/24). يرفض محرك ويندوز استثناءات الشبكة المباشرة.',
    ],
    'active tunnel mode': ['Active tunnel mode', 'حالت تونل فعال', 'وضع النفق النشط'],
    'rules are evaluated highest-priority first; the first match wins. unmatched flows fall back to the mode default.': [
      'Rules are evaluated highest-priority first; the first match wins. Unmatched flows fall back to the mode default.',
      'قوانین با اولویت بالاتر اول ارزیابی می‌شوند و اولین تطابق برنده است. جریان‌های بدون تطابق به مقدار پیش‌فرض حالت برمی‌گردند.',
      'تُقيّم القواعد ذات الأولوية الأعلى أولاً والفوز بأول تطابق. تعود التدفقات غير المطابقة إلى الافتراضي للوضع.',
    ],
    'no rules yet. add them from the split tunneling tab.': [
      'No rules yet. Add them from the Split Tunneling tab.',
      'هنوز قاعده‌ای وجود ندارد. از تب تونل تقسیم‌شده آن‌ها را اضافه کنید.',
      'لا توجد قواعد بعد. أضفها من تبويب النفق المجزأ.',
    ],
    'rule resolver (live test)': ['Rule resolver (live test)', 'ارزیاب قوانین (آزمون زنده)', 'محلّل القواعد (اختبار مباشر)'],
    'enter a flow context and see the real engine decision.': [
      'Enter a flow context and see the real engine decision.',
      'یک زمینه جریان وارد کنید تا تصمیم واقعی موتور را ببینید.',
      'أدخل سياق تدفق لترى قرار المحرك الفعلي.',
    ],
    'app (package / exe)': ['App (package / exe)', 'برنامه (package / exe)', 'التطبيق (الحزمة / exe)'],
    'resolve route': ['Resolve route', 'تعیین مسیر', 'تحديد المسار'],
    '→ {route}  (mode: {mode}, rules evaluated: {count})': [
      '→ {route}  (mode: {mode}, rules evaluated: {count})',
      '→ {route}  (حالت: {mode}، قوانین ارزیابی‌شده: {count})',
      '→ {route}  (الوضع: {mode}، القواعد المقیّمة: {count})',
    ],
    '{type} · {route} · priority {priority}': [
      '{type} · {route} · priority {priority}',
      '{type} · {route} · اولویت {priority}',
      '{type} · {route} · الأولوية {priority}',
    ],
    '{type} · {route} · priority {priority} · {enabled}': [
      '{type} · {route} · priority {priority} · {enabled}',
      '{type} · {route} · اولویت {priority} · {enabled}',
      '{type} · {route} · الأولوية {priority} · {enabled}',
    ],
    'enable rule': ['Enable rule', 'فعال‌سازی قاعده', 'تفعيل القاعدة'],
    'disable rule': ['Disable rule', 'غیرفعال‌سازی قاعده', 'تعطيل القاعدة'],
    'delete rule': ['Delete rule', 'حذف قاعده', 'حذف القاعدة'],
    'lower priority': ['Lower priority', 'اولویت پایین‌تر', 'أولوية أقل'],
    'higher priority': ['Higher priority', 'اولویت بالاتر', 'أولوية أعلى'],
    'toggle vpn/direct': ['Toggle VPN/Direct', 'تغییر VPN/مستقیم', 'تبديل VPN/مباشر'],
    'profile subtitle': [
      '{provider} · {type} · {server}',
      '{provider} · {type} · {server}',
      '{provider} · {type} · {server}',
    ],
    'vpn provider value': ['VPN Provider: {provider}', 'ارائه‌دهنده VPN: {provider}', 'مزوّد VPN: {provider}'],

    // Network and security settings.
    'security': ['Security', 'امنیت', 'الأمان'],
    'kill switch': ['Kill Switch', 'کلید قطع اضطراری', 'مفتاح القطع الطوارئ'],
    'block all traffic if the tunnel drops (os-level).': [
      'Block all traffic if the tunnel drops (OS-level).',
      'اگر تونل قطع شود، تمام ترافیک در سطح سیستم‌عامل مسدود می‌شود.',
      'إذا انقطع النفق، يُحظر كل حركة المرور على مستوى النظام.',
    ],
    'dns leak protection': ['DNS Leak Protection', 'حفاظت در برابر نشت DNS', 'الحماية من تسرب DNS'],
    'force all dns through the tunnel dns.': [
      'Force all DNS through the tunnel DNS.',
      'تمام DNS از طریق DNS تونل اجبار می‌شود.',
      'يُجبر كل DNS عبر DNS النفق.',
    ],
    'automatic reconnect': ['Automatic Reconnect', 'اتصال مجدد خودکار', 'إعادة الاتصال التلقائية'],
    'connect on launch': ['Connect on launch', 'اتصال هنگام راه‌اندازی', 'الاتصال عند التشغيل'],
    'block on network change': ['Block on network change', 'اقدام هنگام تغییر شبکه', 'الإجراء عند تغيير الشبكة'],
    're-evaluate kill switch when the network changes.': [
      'Re-evaluate kill switch when the network changes.',
      'هنگام تغییر شبکه، کلید قطع اضطراری دوباره ارزیابی می‌شود.',
      'يُعاد تقييم مفتاح القطع الطوارئ عند تغيير الشبكة.',
    ],
    'custom dns': ['Custom DNS', 'DNS سفارشی', 'DNS مخصص'],
    'live status': ['Live status', 'وضعیت زنده', 'الحالة المباشرة'],
    'route table': ['Route table', 'جدول مسیریابی', 'جدول التوجيه'],
    'simulate network change': ['Simulate network change', 'شبیه‌سازی تغییر شبکه', 'محاكاة تغيير الشبكة'],
    'route inspection failed: {error}': [
      'Route inspection failed: {error}',
      'بررسی مسیر ممکن نشد: {error}',
      'فشل فحص التوجيه: {error}',
    ],
    'network-change request failed: {error}': [
      'Network-change request failed: {error}',
      'درخواست تغییر شبکه ممکن نشد: {error}',
      'فشل طلب تغيير الشبكة: {error}',
    ],
    'dns status: {status}': ['DNS status: {status}', 'وضعیت DNS: {status}', 'حالة DNS: {status}'],
    'dns status: {status} ({servers})': [
      'DNS status: {status} ({servers})',
      'وضعیت DNS: {status} ({servers})',
      'حالة DNS: {status} ({servers})',
    ],
    'unknown': ['Unknown', 'ناشناخته', 'غير معروف'],
    'idle': ['Idle', 'آماده', 'في الوضع الطبيعي'],
    'active': ['Active', 'فعال', 'نشط'],
    'unavailable': ['Unavailable', 'در دسترس نیست', 'غير متاح'],
    '(loading…)': ['(Loading…)', '(در حال بارگذاری…)', '(جارٍ التحميل…)'],
    '(empty)': ['(Empty)', '(خالی)', '(فارغ)'],
    '(unavailable)': ['(Unavailable)', '(در دسترس نیست)', '(غير متاح)'],
    '(route table requires the native engine on android / windows)': [
      '(Route table requires the native engine on Android / Windows)',
      '(جدول مسیریابی به موتور بومی Android یا Windows نیاز دارد)',
      '(يتطلب جدول التوجيه محركاً أصلياً من Android أو Windows)',
    ],

    // About and protocol honesty.
    'professional vpn client · v0.1.0': [
      'Professional VPN Client · v0.1.0',
      'کلاینت حرفه‌ای VPN · نسخه ۰.۱.۰',
      'تطبيق VPN احترافي · الإصدار 0.1.0',
    ],
    'implemented protocols (native engines)': [
      'Implemented protocols (native engines)',
      'پروتکل‌های پیاده‌سازی‌شده (موتور بومی)',
      'البروتوكولات المنفذة (المحركات الأصلية)',
    ],
    'note: native vpn transport (wireguard / openvpn / ikev2 packet path) requires the platform sdk, administrator/root privileges, a vpn server and a real device. the split-tunneling decision engine is pure dart and fully unit-tested. see test_report.md for the honest validation matrix.': [
      'Note: Native VPN transport (WireGuard / OpenVPN / IKEv2 packet path) requires the platform SDK, administrator/root privileges, a VPN server and a real device. The split-tunneling decision engine is pure Dart and fully unit-tested. See TEST_REPORT.md for the honest validation matrix.',
      'توجه: انتقال بومی VPN (مسیر بسته WireGuard / OpenVPN / IKEv2) به SDK پلتفرم، دسترسی مدیر سیستم/ریشه، سرور VPN و دستگاه واقعی نیاز دارد. تصمیم‌گیر تونل تقسیم‌شده به‌صورت Dart خالص و کاملاً آزمون واحد شده است. برای ماتریس صادق اعتبارسنجی، TEST_REPORT.md را ببینید.',
      'ملاحظة: يتطلب نقل VPN الأصلي (مسار حزم WireGuard / OpenVPN / IKEv2) حزمة SDK للمنصة وصلاحيات المدير/الجذر وخادماً VPN وجهازاً فعلياً. محرك قرار النفق المجزأ بـ Dart النقي ومختبر بالكامل. راجع TEST_REPORT.md لمصفوفة التحقق الصادقة.',
    ],

    // Logs and connection events.
    'info': ['INFO', 'اطلاعات', 'معلومات'],
    'ok': ['OK', 'موفق', 'نجاح'],
    'warn': ['WARN', 'هشدار', 'تحذير'],
    'success': ['OK', 'موفق', 'نجاح'],
    'warning': ['WARN', 'هشدار', 'تحذير'],
    'connection': ['CONNECTION', 'اتصال', 'الاتصال'],
    'tunnel': ['TUNNEL', 'تونل', 'النفق'],
    'rule': ['RULE', 'قاعده', 'القاعدة'],
    'route': ['ROUTE', 'مسیر', 'التوجيه'],
    'unknown error': ['Unknown error', 'خطای ناشناخته', 'خطأ غير معروف'],
    'MissingPluginException': [
      'Native VPN engine is unavailable',
      'موتور بومی VPN در دسترس نیست',
      'محرك VPN الأصلي غير متاح',
    ],
    'native vpn diagnostic: {detail}': [
      'Native VPN diagnostic: {detail}',
      'جزئیات خطای بومی VPN: {detail}',
      'تفاصيل خطأ VPN الأصلي: {detail}',
    ],
    'native vpn engine returned no error details': [
      'Native VPN engine returned no error details',
      'موتور بومی VPN هیچ جزئیات خطایی برنگرداند',
      'لم يُرجع محرك VPN الأصلي أي تفاصيل للخطأ',
    ],
    'connected to {server} ({protocol})': [
      'Connected to {server} ({protocol})',
      'اتصال به {server} ({protocol})',
      'الاتصال بـ {server} ({protocol})',
    ],
    'connected to {server}': [
      'Connected to {server}',
      'اتصال به {server}',
      'الاتصال بـ {server}',
    ],
    'connecting to "{server}"…': [
      'Connecting to "{server}"…',
      'اتصال به «{server}»…',
      'جارٍ الاتصال بـ «{server}»…',
    ],
    'disconnecting…': ['Disconnecting…', 'در حال قطع اتصال…', 'جارٍ فصل الاتصال…'],
    'a connection attempt is already in progress.': [
      'A connection attempt is already in progress.',
      'یک تلاش اتصال در جریان است.',
      'محاولة اتصال جارية بالفعل.',
    ],
    'no previous connection to reconnect.': [
      'No previous connection to reconnect.',
      'اتصال قبلی برای اتصال مجدد وجود ندارد.',
      'لا يوجد اتصال سابق لإعادة الاتصال به.',
    ],
    'could not start the native vpn engine: {error}': [
      'Could not start the native VPN engine: {error}',
      'راه‌اندازی موتور بومی VPN ممکن نشد: {error}',
      'تعذر بدء محرك VPN الأصلي: {error}',
    ],
    'could not disconnect the native vpn engine: {error}': [
      'Could not disconnect the native VPN engine: {error}',
      'قطع موتور بومی VPN ممکن نشد: {error}',
      'تعذر فصل محرك VPN الأصلي: {error}',
    ],
    'native vpn engine error: {error}. build the android or windows target with the native engine to connect.': [
      'Native VPN engine error: {error}. Build the Android or Windows target with the native engine to connect.',
      'خطای موتور بومی VPN: {error}. برای اتصال، هدف Android یا Windows را با موتور بومی کامپایل کنید.',
      'خطأ محرك VPN الأصلي: {error}. للاتصال، ابنِ هدف Android أو Windows مع المحرك الأصلي.',
    ],
    'native vpn engine is not available on this platform. run on android or windows with the native backend compiled in.': [
      'Native VPN engine is not available on this platform. Run on Android or Windows with the native backend compiled in.',
      'موتور بومی VPN در این پلتفرم در دسترس نیست. روی Android یا Windows با موتور بومی کامپایل‌شده اجرا کنید.',
      'محرك VPN الأصلي غير متاح على هذه المنصة. شغّل على Android أو Windows مع محرك أصلي مُجمّع.',
    ],
    'could not enumerate installed applications: {error}': [
      'Could not enumerate installed applications: {error}',
      'فهرست‌برداری برنامه‌های نصب‌شده ممکن نشد: {error}',
      'تعذر تعداد التطبيقات المثبتة: {error}',
    ],
    'no logs yet. connection events will appear here.': [
      'No logs yet. Connection events will appear here.',
      'لاگی وجود ندارد. رویدادهای اتصال اینجا نمایش داده می‌شوند.',
      'لا توجد سجلات بعد. ستظهر أحداث الاتصال هنا.',
    ],
    'exported logs (json)': ['Exported logs (JSON)', 'لاگ‌های صادرشده (JSON)', 'السجلات المصدّرة (JSON)'],

    // Native bridge and Windows helper diagnostics.
    'windows native enforcement supports ip/cidr vpn routes in split mode. app rules, domain rules, and direct network exceptions are rejected.': [
      'Windows native enforcement supports IP/CIDR VPN routes in split mode. App rules, domain rules, and direct network exceptions are rejected.',
      'اعمال بومی ویندوز از مسیرهای VPN برای IP/CIDR در حالت تقسیم‌شده پشتیبانی می‌کند. قوانین برنامه، دامنه و استثنا‌های شبکه مستقیم رد می‌شوند.',
      'يدعم المحرك الأصلي لنظام Windows مسارات VPN لـ IP/CIDR في الوضع المجزأ. تُرفض قواعد التطبيقات والنطاق واستثناءات الشبكة المباشرة.',
    ],
    'android supports app rules and prioritized ip/cidr/range vpn or direct routes. domain rules and mixed app/network rules require a forwarding engine and are rejected. kill switch and dns leak protection require an unbroken full tunnel.': [
      'Android supports app rules and prioritized IP/CIDR/range VPN or direct routes. Domain rules and mixed app/network rules require a forwarding engine and are rejected. Kill Switch and DNS leak protection require an unbroken full tunnel.',
      'Android از قوانین برنامه و مسیرهای اولویت‌دار IP/CIDR/بازه برای VPN یا مستقیم پشتیبانی می‌کند. قوانین دامنه و برنامه/شبکه ترکیبی به موتور مسیریابی نیاز دارند و رد می‌شوند. کلید قطع و حفاظت نشت DNS به تونل کامل بدون وقفه نیاز دارند.',
      'يدعم Android قواعد التطبيقات ومسارات IP/CIDR/النطاق ذات الأولوية عبر VPN أو مباشرة. تتطلب قواعد النطاق والتطبيقات/الشبكة المختلطة محرك التوجيه وتُرفض. يتطلب مفتاح القطع والحماية من تسرب DNS نفقاً كاملاً بلا انقطاع.',
    ],
    'native routing is available only on android and windows.': [
      'Native routing is available only on Android and Windows.',
      'مسیریابی بومی فقط در Android و Windows در دسترس است.',
      'التوجيه الأصلي متاح فقط على Android و Windows.',
    ],
    'windows vpn helper': ['Windows VPN helper', 'دستیار VPN ویندوز', 'مساعد VPN لنظام Windows'],
    'invalid response from windows vpn helper': [
      'Invalid response from Windows VPN helper',
      'پاسخ نامعتبر از دستیار VPN ویندوز',
      'استجابة غير صالحة من مساعد VPN لنظام Windows',
    ],
    'windows vpn helper output stream failed: {error}': [
      'Windows VPN helper output stream failed: {error}',
      'جریان خروجی دستیار VPN ویندوز شکست خورد: {error}',
      'فشل تدفق الإخراج لمساعد VPN لنظام Windows: {error}',
    ],
    'windows vpn helper exited with code {code}': [
      'Windows VPN helper exited with code {code}',
      'دستیار VPN ویندوز با کد {code} خارج شد',
      'غادر مساعد VPN لنظام Windows بالرمز {code}',
    ],
    'windows vpn helper timed out during {operation}': [
      'Windows VPN helper timed out during {operation}',
      'دستیار VPN ویندوز در حین {operation} زمان‌سنجی شد',
      'انتهى وقت مساعد VPN لنظام Windows أثناء {operation}',
    ],
    'windows vpn helper communication failed: {error}': [
      'Windows VPN helper communication failed: {error}',
      'ارتباط با دستیار VPN ویندوز ممکن نشد: {error}',
      'فشل الاتصال بمساعد VPN لنظام Windows: {error}',
    ],
    'windows vpn helper returned an unknown error': [
      'Windows VPN helper returned an unknown error',
      'دستیار VPN ویندوز خطای ناشناخته برگرداند',
      'أرجع مساعد VPN لنظام Windows خطأ غير معروف',
    ],
    'windows vpn transport is disposed': [
      'Windows VPN transport is disposed',
      'انتقال VPN ویندوز بسته شد',
      'تم التخلص من نقل VPN لنظام Windows',
    ],
    'windows vpn transport disposed': [
      'Windows VPN transport disposed',
      'انتقال VPN ویندوز بسته شد',
      'تم التخلص من نقل VPN لنظام Windows',
    ],
    'no in-memory windows connection request is available': [
      'No in-memory Windows connection request is available',
      'درخواست اتصال ویندوز در حافظه موجود نیست',
      'لا يوجد طلب اتصال Windows في الذاكرة',
    ],
    'windows native process transport is unavailable': [
      'Windows native process transport is unavailable',
      'انتقال فرآیند بومی ویندوز در دسترس نیست',
      'نقل عملية نظام Windows الأصلي غير متاح',
    ],
    'no windows native connection is available': [
      'No Windows native connection is available',
      'اتصال بومی ویندوز در دسترس نیست',
      'لا يوجد اتصال Windows الأصلي متاح',
    ],
    'installed-application listing requires windows': [
      'Installed-application listing requires Windows',
      'فهرست برنامه‌ها به ویندوز نیاز دارد',
      'تتطلب قائمة التطبيقات نظام Windows',
    ],
    'route inspection requires windows': [
      'Route inspection requires Windows',
      'بررسی مسیر به ویندوز نیاز دارد',
      'فحص التوجيه يتطلب نظام Windows',
    ],
    'dns inspection requires windows': [
      'DNS inspection requires Windows',
      'بررسی DNS به ویندوز نیاز دارد',
      'فحص DNS يتطلب نظام Windows',
    ],
    'network-change handling requires windows': [
      'Network-change handling requires Windows',
      'مدیریت تغییر شبکه به ویندوز نیاز دارد',
      'معالجة تغيير الشبكة تتطلب نظام Windows',
    ],
    'esmairo-vpn-helper.exe was not found beside the application. install the windows package or set esmairo_wg_helper.': [
      'esmairo-vpn-helper.exe was not found beside the application. Install the Windows package or set ESMAIRO_WG_HELPER.',
      'esmairo-vpn-helper.exe کنار برنامه یافت نشد. پکیج ویندوز را نصب کنید یا ESMAIRO_WG_HELPER را تنظیم کنید.',
      'لم يتم العثور على esmairo-vpn-helper.exe بجانب التطبيق. ثبّت حزمة Windows أو اضبط ESMAIRO_WG_HELPER.',
    ],
    'windows vpn helper is not running': [
      'Windows VPN helper is not running',
      'دستیار VPN ویندوز در حال اجرا نیست',
      'مساعد VPN لنظام Windows غير يعمل',
    ],
    'windows vpn helper exited with code {code} ({detail})': [
      'Windows VPN helper exited with code {code} ({detail})',
      'دستیار VPN ویندوز با کد {code} خارج شد ({detail})',
      'غادر مساعد VPN لنظام Windows بالرمز {code} ({detail})',
    ],

    // Common native Android/Windows failure phrases. Dynamic details stay in
    // placeholders so addresses and error codes are never rewritten.
    'vpn service restarted without a connection request': [
      'VPN service restarted without a connection request',
      'سرویس VPN بدون درخواست اتصال راه‌اندازی مجدد شد',
      'أعيد تشغيل خدمة VPN دون طلب اتصال',
    ],
    'invalid connection request': ['Invalid connection request', 'درخواست اتصال نامعتبر', 'طلب اتصال غير صالح'],
    'missing native connection request': [
      'Missing native connection request',
      'درخواست اتصال بومی وجود ندارد',
      'طلب الاتصال الأصلي مفقود',
    ],
    'disconnect the active tunnel or its kill switch before reconnecting': [
      'Disconnect the active tunnel or its Kill Switch before reconnecting',
      'قبل از اتصال مجدد، تونل فعال یا کلید قطع آن را قطع کنید',
      'افصل النفق النشط أو مفتاح القطع قبل إعادة الاتصال',
    ],
    'vpn service.establish() returned null; vpn permission is required': [
      'VpnService.establish() returned null; VPN permission is required',
      'VpnService.establish() مقدار null برگرداند؛ مجوز VPN لازم است',
      'أرجعت VpnService.establish() قيمة null؛ إذن VPN مطلوب',
    ],
    'could not duplicate the vpn descriptor': [
      'Could not duplicate the VPN descriptor',
      'تکثیر توصیفگر VPN ممکن نشد',
      'تعذر نسخ توصيف VPN',
    ],
    'official wireguard engine failed to start (code {code})': [
      'Official WireGuard engine failed to start (code {code})',
      'راه‌اندازی موتور رسمی WireGuard شکست خورد (کد {code})',
      'فشل بدء محرك WireGuard الرسمي (الرمز {code})',
    ],
    'kill switch remains active': ['Kill Switch remains active', 'کلید قطع همچنان فعال است', 'مفتاح القطع لا يزال نشطاً'],
    'network changed; kill switch remains active': [
      'Network changed; Kill Switch remains active',
      'شبکه تغییر کرد؛ کلید قطع همچنان فعال است',
      'تغيّرت الشبكة؛ مفتاح القطع لا يزال نشطاً',
    ],
    'network changed; kill switch remains active; reconnect manually': [
      'Network changed; Kill Switch remains active; reconnect manually',
      'شبکه تغییر کرد؛ کلید قطع فعال است؛ دستی اتصال مجدد کنید',
      'تغيّرت الشبكة؛ مفتاح القطع نشط؛ أعد الاتصال يدوياً',
    ],
    'vpn service stopped; kill switch blackhole remains active': [
      'VPN service stopped; Kill Switch blackhole remains active',
      'سرویس VPN متوقف شد؛ مسدودسازی کلید قطع همچنان فعال است',
      'توقفت خدمة VPN؛ يظل مفتاح القطع نشطاً',
    ],
    'network change reconnect failed: {error}': [
      'Network change reconnect failed: {error}',
      'اتصال مجدد پس از تغییر شبکه شکست خورد: {error}',
      'فشل إعادة الاتصال بعد تغيير الشبكة: {error}',
    ],
    'administrator privileges are required for wintun and wfp; restart esmairo-v as administrator': [
      'Administrator privileges are required for Wintun and WFP; restart ESMAIRO-V as Administrator',
      'برای Wintun و WFP به دسترسی Administrator نیاز است؛ ESMAIRO-V را به‌عنوان Administrator راه‌اندازی کنید',
      'تتطلب صلاحيات Administrator لـ Wintun و WFP؛ أعد تشغيل ESMAIRO-V كمدير',
    ],
    'no pre-tunnel route to wireguard endpoint {endpoint}; refusing to connect': [
      'No pre-tunnel route to WireGuard endpoint {endpoint}; refusing to connect',
      'مسیر پیش از تونل به نقطه پایانی WireGuard ({endpoint}) وجود ندارد؛ اتصال لغو شد',
      'لا يوجد مسار قبل النفق إلى {endpoint}؛ يرفض الاتصال',
    ],
    'cannot inspect the pre-tunnel route table: {error}': [
      'Cannot inspect the pre-tunnel route table: {error}',
      'بررسی جدول مسیریابی پیش از تونل ممکن نیست: {error}',
      'تعذر فحص جدول التوجيه قبل النفق: {error}',
    ],
    'windows udp bind does not support interface pinning; refusing to connect': [
      'Windows UDP bind does not support interface pinning; refusing to connect',
      'Windows UDP bind از ثابت‌سازی رابط پشتیبانی نمی‌کند؛ اتصال لغو شد',
      'لا يدعم ربط UDP في Windows تثبيت الواجهة؛ يرفض الاتصال',
    ],
    'socket is unavailable: {error}': [
      'Socket is unavailable: {error}',
      'سوکت در دسترس نیست: {error}',
      'المقبس غير متاح: {error}',
    ],
    'cleanup failed: {error}': [
      'Cleanup failed: {error}',
      'پاک‌سازی شکست خورد: {error}',
      'فشل التنظيف: {error}',
    ],
    'disabling wfp kill switch: {error}': [
      'Disabling WFP Kill Switch: {error}',
      'غیرفعال کردن کلید قطع WFP شکست خورد: {error}',
      'فشل تعطيل مفتاح القطع WFP: {error}',
    ],
    'flushing interface {interface}: {error}': [
      'Flushing interface {interface}: {error}',
      'پاک کردن رابط {interface} شکست خورد: {error}',
      'فشل تفريغ الواجهة {interface}: {error}',
    ],

    // Persistent History and protocol capability audit.
    'history': ['History', 'تاریخچه', 'السجل'],
    'clear history': ['Clear history', 'پاک کردن تاریخچه', 'مسح السجل'],
    'search history': ['Search history', 'جست‌وجوی تاریخچه', 'البحث في السجل'],
    'search history hint': [
      'Search profile, protocol, result or reason',
      'جست‌وجوی پروفایل، پروتکل، نتیجه یا دلیل',
      'ابحث عن الملف أو البروتوكول أو النتيجة أو السبب',
    ],
    'result': ['Result', 'نتیجه', 'النتيجة'],
    'all results': ['All results', 'همه نتایج', 'كل النتائج'],
    'all protocols': ['All protocols', 'همه پروتکل‌ها', 'كل البروتوكولات'],
    'all platforms': ['All platforms', 'همه پلتفرم‌ها', 'كل المنصات'],
    'platform': ['Platform', 'پلتفرم', 'المنصة'],
    'no history yet. real connection events will appear here.': [
      'No history yet. Real connection events will appear here.',
      'هنوز تاریخچه‌ای وجود ندارد. رویدادهای واقعی اتصال اینجا نمایش داده می‌شوند.',
      'لا يوجد سجل بعد. ستظهر أحداث الاتصال الحقيقية هنا.',
    ],
    'clear history?': ['Clear history?', 'تاریخچه پاک شود؟', 'مسح السجل؟'],
    'this permanently removes {count} history entries.': [
      'This permanently removes {count} history entries.',
      'این کار {count} ورودی تاریخچه را برای همیشه حذف می‌کند.',
      'سيؤدي هذا إلى حذف {count} عنصراً من السجل نهائياً.',
    ],
    'history cleared': ['History cleared', 'تاریخچه پاک شد', 'تم مسح السجل'],
    'history protocol: {protocol}': [
      'Protocol: {protocol}',
      'پروتکل: {protocol}',
      'البروتوكول: {protocol}',
    ],
    'history platform: {platform}': [
      'Platform: {platform}',
      'پلتفرم: {platform}',
      'المنصة: {platform}',
    ],
    'history start: {start}': [
      'Start: {start}',
      'شروع: {start}',
      'البداية: {start}',
    ],
    'history end: {end}': [
      'End: {end}',
      'پایان: {end}',
      'النهاية: {end}',
    ],
    'history duration: {duration}': [
      'Duration: {duration}',
      'مدت: {duration}',
      'المدة: {duration}',
    ],
    'history failure: {reason}': [
      'Failure reason: {reason}',
      'دلیل خطا: {reason}',
      'سبب الفشل: {reason}',
    ],
    'not ended': ['Not ended', 'پایان نیافته', 'لم ينته'],
    'session still active': [
      'Session still active',
      'نشست همچنان فعال است',
      'الجلسة لا تزال نشطة',
    ],
    'failed': ['Failed', 'ناموفق', 'فشل'],
    'cancelled': ['Cancelled', 'لغو شد', 'أُلغي'],
    'interrupted': ['Interrupted', 'قطع شد', 'انقطع'],
    'android': ['Android', 'اندروید', 'أندرويد'],
    'windows': ['Windows', 'ویندوز', 'ويندوز'],
    'l2tp-ipsec': ['L2TP/IPsec', 'L2TP/IPsec', 'L2TP/IPsec'],
    'l2tpipsec': ['L2TP/IPsec', 'L2TP/IPsec', 'L2TP/IPsec'],
    'sstp': ['SSTP', 'SSTP', 'SSTP'],
    'softether': ['SoftEther', 'SoftEther', 'SoftEther'],
    'v2ray': ['V2Ray', 'V2Ray', 'V2Ray'],
    'operational': ['Operational', 'عملیاتی', 'تشغيل فعلي'],
    'implemented — verification pending': [
      'Implemented — verification pending',
      'پیاده‌سازی شده — انتظار برای تأیید',
      'مُنفَّذ — بانتظار التحقق',
    ],
    'native engine audit': ['Native engine audit', 'بازبینی موتور بومی', 'تدقيق المحرك الأصلي'],
    'protocol capability audit': [
      'Protocol capability audit',
      'بازبینی قابلیت پروتکل‌ها',
      'تدقيق قدرات البروتوكولات',
    ],
    'unsupported profile — connection is blocked': [
      'Unsupported profile — connection is blocked',
      'پروفایل پشتیبانی‌نشده — اتصال مسدود است',
      'ملف غير مدعوم — الاتصال محظور',
    ],
    'Disconnect the active tunnel before starting another connection.': [
      'Disconnect the active tunnel before starting another connection.',
      'قبل از شروع اتصال دیگر، تونل فعال را قطع کنید.',
      'افصل النفق النشط قبل بدء اتصال آخر.',
    ],
    'Native VPN state stream failed: {error}': [
      'Native VPN state stream failed: {error}',
      'جریان وضعیت بومی VPN شکست خورد: {error}',
      'فشل تدفق حالة VPN الأصلي: {error}',
    ],
    'Invalid or missing native VPN state': [
      'Invalid or missing native VPN state',
      'وضعیت بومی VPN نامعتبر یا مفقود است',
      'حالة VPN الأصلي غير صالحة أو مفقودة',
    ],
    'Empty native VPN state event': [
      'Empty native VPN state event',
      'رویداد وضعیت بومی VPN خالی است',
      'حدث حالة VPN الأصلي فارغ',
    ],
    'Invalid native VPN state event': [
      'Invalid native VPN state event',
      'رویداد وضعیت بومی VPN نامعتبر است',
      'حدث حالة VPN الأصلي غير صالح',
    ],
    'Invalid state payload from Windows VPN helper': [
      'Invalid state payload from Windows VPN helper',
      'بار وضعیت نامعتبر از دستیار VPN ویندوز',
      'حمولة حالة غير صالحة من مساعد VPN لنظام Windows',
    ],
    'Application restarted before the session ended.': [
      'Application restarted before the session ended.',
      'برنامه قبل از پایان نشست راه‌اندازی مجدد شد.',
      'أعيد تشغيل التطبيق قبل انتهاء الجلسة.',
    ],
    'Application restarted during a connection attempt.': [
      'Application restarted during a connection attempt.',
      'برنامه در حین تلاش اتصال راه‌اندازی مجدد شد.',
      'أعيد تشغيل التطبيق أثناء محاولة الاتصال.',
    ],
    'native transport status note': [
      'Only WireGuard has an integrated native packet path in this build. It remains attemptable, but real endpoint traffic has not been verified on a physical device. Other protocols are shown with their actual platform blockers; no simulated connection is created.',
      'تنها WireGuard مسیر بسته بومی یکپارچه در این نسخه دارد. امکان تلاش وجود دارد اما ترافیک واقعی نقطه پایان روی دستگاه فیزیکی تأیید نشده است. سایر پروتکل‌ها با مانع واقعی پلتفرم نمایش داده می‌شوند و اتصال شبیه‌سازی‌شده ساخته نمی‌شود.',
      'يحتوي هذا الإصدار على مسار حزم أصلي مدمج لـ WireGuard فقط. يمكن محاولة الاتصال لكن حركة مرور نقطة النهاية الحقيقية لم تتحقق على جهاز فعلي. تُعرض البروتوكولات الأخرى مع عوائق المنصة الفعلية ولا يُنشأ اتصال محاكي.',
    ],

    // Exact technical blockers shown by the per-platform capability matrix.
    'Real endpoint traffic has not been verified on a physical device.': [
      'Real endpoint traffic has not been verified on a physical device.',
      'ترافیک واقعی نقطه پایان روی دستگاه فیزیکی تأیید نشده است.',
      'لم يتم التحقق من حركة مرور نقطة النهاية الحقيقية على جهاز فعلي.',
    ],
    'OpenVPN is not integrated: ESMAIRO-V does not bundle OpenVPN 3 Core or a native Android tunnel adapter.': [
      'OpenVPN is not integrated: ESMAIRO-V does not bundle OpenVPN 3 Core or a native Android tunnel adapter.',
      'OpenVPN یکپارچه نشده است: ESMAIRO-V هسته OpenVPN 3 Core یا آداپتور تونل بومی Android را همراه ندارد.',
      'OpenVPN غير مدمج: لا يضم ESMAIRO-V نواة OpenVPN 3 Core أو محول نفق أصلي لنظام Android.',
    ],
    'OpenVPN is not integrated: ESMAIRO-V does not bundle OpenVPN 3 Core or a native Windows tunnel adapter.': [
      'OpenVPN is not integrated: ESMAIRO-V does not bundle OpenVPN 3 Core or a native Windows tunnel adapter.',
      'OpenVPN یکپارچه نشده است: ESMAIRO-V هسته OpenVPN 3 Core یا آداپتور تونل بومی Windows را همراه ندارد.',
      'OpenVPN غير مدمج: لا يضم ESMAIRO-V نواة OpenVPN 3 Core أو محول نفق أصلي لنظام Windows.',
    ],
    'IKEv2/IPsec uses the integrated strongSwan Android backend; real endpoint verification is still pending.': [
      'IKEv2/IPsec uses the integrated strongSwan Android backend; real endpoint verification is still pending.',
      'IKEv2/IPsec از پشتیبان بومی strongSwan در ESMAIRO-V استفاده می‌کند؛ تأیید ترافیک واقعی نقطه پایان هنوز انجام نشده است.',
      'يستخدم IKEv2/IPsec مزود strongSwan الأصلي المدمج؛ لم يتم بعد التحقق من حركة مرور نقطة النهاية الحقيقية.',
    ],
    'IKEv2/IPsec uses the integrated Windows RAS backend; real endpoint verification is still pending.': [
      'IKEv2/IPsec uses the integrated Windows RAS backend; real endpoint verification is still pending.',
      'IKEv2/IPsec از پشتیبان بومی Windows RAS در ESMAIRO-V استفاده می‌کند؛ تأیید ترافیک واقعی نقطه پایان هنوز انجام نشده است.',
      'يستخدم IKEv2/IPsec مزود Windows RAS المدمج؛ لم يتم بعد التحقق من حركة مرور نقطة النهاية الحقيقية.',
    ],
    'L2TP/IPsec is not interchangeable with IKEv2; Android has no official strongSwan L2TP client and no adapter is registered.': [
      'L2TP/IPsec is not interchangeable with IKEv2; Android has no official strongSwan L2TP client and no adapter is registered.',
      'L2TP/IPsec با IKEv2 یکسان نیست؛ Android مشتری رسمی strongSwan برای L2TP ندارد و آداپتری ثبت نشده است.',
      'L2TP/IPsec ليس بديل IKEv2؛ لا يتوفر لـ Android عميل strongSwan رسمي لـ L2TP ولا يوجد محول مسجل.',
    ],
    'Windows offers L2TP/IPsec, but no ESMAIRO-V VPNv2 adapter is registered.': [
      'Windows offers L2TP/IPsec, but no ESMAIRO-V VPNv2 adapter is registered.',
      'Windows از L2TP/IPsec پشتیبانی می‌کند اما آداپتور VPNv2 برای ESMAIRO-V ثبت نشده است.',
      'يوفر Windows بروتوكول L2TP/IPsec لكن لا يوجد محول ESMAIRO-V VPNv2 مسجل.',
    ],
    'SSTP requires a maintained SSTP client; Android has no official maintained client and no adapter is registered.': [
      'SSTP requires a maintained SSTP client; Android has no official maintained client and no adapter is registered.',
      'SSTP به مشتری SSTP نگهداری‌شده نیاز دارد؛ Android مشتری رسمی نگهداری‌شده ندارد و آداپتری ثبت نشده است.',
      'يتطلب SSTP عميل SSTP صيانة مستمرة؛ لا يتوفر لـ Android عميل رسمي صيانة ولا يوجد محول مسجل.',
    ],
    'Windows offers SSTP, but no ESMAIRO-V VPNv2 adapter is registered.': [
      'Windows offers SSTP, but no ESMAIRO-V VPNv2 adapter is registered.',
      'Windows از SSTP پشتیبانی می‌کند اما آداپتور VPNv2 برای ESMAIRO-V ثبت نشده است.',
      'يوفر Windows بروتوكول SSTP لكن لا يوجد محول ESMAIRO-V VPNv2 مسجل.',
    ],
    'SoftEther requires a stable official native client; Android has no integrated SoftEther adapter.': [
      'SoftEther requires a stable official native client; Android has no integrated SoftEther adapter.',
      'SoftEther به مشتری بومی رسمی پایدار نیاز دارد؛ Android آداپتور یکپارچه SoftEther ندارد.',
      'يتطلب SoftEther عميل أصلياً رسمياً مستقراً؛ لا يوجد محول SoftEther مدمج لنظام Android.',
    ],
    'SoftEther requires the official SoftEther VPN Client or a stable native adapter; none is integrated.': [
      'SoftEther requires the official SoftEther VPN Client or a stable native adapter; none is integrated.',
      'SoftEther به SoftEther VPN Client رسمی یا آداپتور بومی پایدار نیاز دارد؛ هیچ‌کدام یکپارچه نشده‌اند.',
      'يتطلب SoftEther برنامج SoftEther VPN Client الرسمي أو محولاً أصلياً مستقراً؛ كلاهما غير مدمج.',
    ],
    'V2Ray-compatible protocols require Xray-core with TUN and a real endpoint test; no adapter is registered.': [
      'V2Ray-compatible protocols require Xray-core with TUN and a real endpoint test; no adapter is registered.',
      'پروتکل‌های سازگار با V2Ray به Xray-core با TUN و آزمون واقعی نقطه پایان نیاز دارند؛ آداپتری ثبت نشده است.',
      'تتطلب البروتوكولات المتوافقة مع V2Ray برنامج Xray-core مع TUN واختباراً حقيقياً لنقطة النهاية؛ لا يوجد محول مسجل.',
    ],
    'Windows built-in VPN is only applicable to Windows.': [
      'Windows built-in VPN is only applicable to Windows.',
      'VPN پیش‌فرض Windows فقط برای Windows کاربردی است.',
      'VPN المدمج في Windows مخصص لنظام Windows فقط.',
    ],
    'Windows built-in VPN requires a VPNv2 adapter; no built-in backend is registered.': [
      'Windows built-in VPN requires a VPNv2 adapter; no built-in backend is registered.',
      'VPN پیش‌فرض Windows به آداپتور VPNv2 نیاز دارد؛ هیچ پشتیبان پیش‌فرضی ثبت نشده است.',
      'يتطلب VPN المدمج في Windows محول VPNv2؛ لا يوجد مزود مدمج مسجل.',
    ],
  };

  static final Map<String, List<String>> _normalizedTranslations =
      <String, List<String>>{
    for (final entry in _translations.entries) _normalize(entry.key): entry.value,
  };
}

class AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLocalizations.supportedLanguageCodes.contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture<AppLocalizations>(AppLocalizations(locale));

  @override
  bool shouldReload(covariant AppLocalizationsDelegate old) => true;
}

/// A translating Text widget. Set [translateText] to false for profile names,
/// JSON, IP addresses and other values that must remain byte-for-byte intact.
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
    this.args = const {},
    this.translateText = true,
    this.isError = false,
  });

  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;
  final bool? softWrap;
  final TextDirection? textDirection;
  final Map<String, String> args;
  final bool translateText;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context);
    final text = !translateText
        ? data
        : isError
            ? localizations.translateError(data, args)
            : localizations.translate(data, args);
    return Text(
      text,
      style: style,
      textAlign: textAlign,
      overflow: overflow,
      maxLines: maxLines,
      softWrap: softWrap,
      textDirection: textDirection,
    );
  }
}
