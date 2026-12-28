/// Stable native/shared error codes. User-facing localization is performed in
/// the presentation layer; logs retain this code and the failing component.
enum VpnErrorCode {
  engineNotAvailable('ENGINE_NOT_AVAILABLE'),
  nativeBuildFailed('NATIVE_BUILD_FAILED'),
  dependencyMissing('DEPENDENCY_MISSING'),
  invalidProfile('INVALID_PROFILE'),
  authenticationFailed('AUTHENTICATION_FAILED'),
  serverUnavailable('SERVER_UNAVAILABLE'),
  permissionDenied('PERMISSION_DENIED'),
  tunnelInitializationFailed('TUNNEL_INITIALIZATION_FAILED'),
  dnsFailure('DNS_FAILURE'),
  routeConfigurationFailed('ROUTE_CONFIGURATION_FAILED'),
  driverUnavailable('DRIVER_UNAVAILABLE'),
  connectionTimeout('CONNECTION_TIMEOUT'),
  unsupportedRoutingMode('UNSUPPORTED_ROUTING_MODE'),
  capabilityUnavailable('CAPABILITY_UNAVAILABLE'),
  interfaceVersionMismatch('INTERFACE_VERSION_MISMATCH'),
  invalidStateTransition('INVALID_STATE_TRANSITION'),
  unknown('UNKNOWN');

  const VpnErrorCode(this.wireValue);
  final String wireValue;

  static VpnErrorCode parse(String? value) => values.firstWhere(
        (candidate) => candidate.wireValue == value,
        orElse: () => VpnErrorCode.unknown,
      );
}

/// Presents a native failure without exposing raw engine text as the primary
/// Persian UI message. Native details remain available in diagnostics/logs.
String localizedVpnErrorMessage(
  VpnErrorCode? code,
  String? nativeMessage, {
  required bool persian,
}) {
  if (!persian) return nativeMessage ?? 'Unknown VPN error.';
  if (code == null) return nativeMessage ?? 'اتصال ناموفق بود.';
  switch (code) {
    case VpnErrorCode.engineNotAvailable:
    case VpnErrorCode.nativeBuildFailed:
    case VpnErrorCode.driverUnavailable:
      return 'موتور اتصال اجرا نشد یا در دسترس نیست.';
    case VpnErrorCode.dependencyMissing:
      return 'موتور اتصال اجرا نشد؛ وابستگی موردنیاز نصب یا در دسترس نیست.';
    case VpnErrorCode.authenticationFailed:
      return 'احراز هویت ناموفق بود. نام کاربری، گذرواژه، گواهی یا کلید را بررسی کنید.';
    case VpnErrorCode.serverUnavailable:
      return 'ارتباط با سرور برقرار نشد یا تونل متوقف شد.';
    case VpnErrorCode.permissionDenied:
      return 'مجوز اتصال VPN داده نشد.';
    case VpnErrorCode.tunnelInitializationFailed:
      return 'تونل VPN برقرار نشد یا traffic از مسیر تونل تأیید نشد.';
    case VpnErrorCode.dnsFailure:
      return 'بررسی DNS از مسیر تونل ناموفق بود.';
    case VpnErrorCode.routeConfigurationFailed:
      return 'تنظیم مسیرهای تونل ناموفق بود.';
    case VpnErrorCode.connectionTimeout:
      return 'زمان انتظار برای برقراری اتصال به پایان رسید.';
    case VpnErrorCode.unsupportedRoutingMode:
    case VpnErrorCode.capabilityUnavailable:
      return 'تنظیمات این پروفایل توسط موتور انتخاب‌شده پشتیبانی نمی‌شود.';
    case VpnErrorCode.invalidProfile:
      return 'پروفایل یا اطلاعات احراز هویت معتبر نیست.';
    case VpnErrorCode.interfaceVersionMismatch:
      return 'نسخهٔ رابط native با برنامه سازگار نیست.';
    case VpnErrorCode.invalidStateTransition:
      return 'وضعیت اتصال ناسازگار بود و درخواست معتبر نبود.';
    case VpnErrorCode.unknown:
      return nativeMessage == null || nativeMessage.isEmpty
          ? 'اتصال به دلیل خطای نامشخص موتور بومی ناموفق بود.'
          : 'خطای موتور اتصال: $nativeMessage';
  }
}

class VpnFailure implements Exception {
  final VpnErrorCode code;
  final String component;
  final String message;
  final bool retryable;
  final Object? details;

  const VpnFailure({
    required this.code,
    required this.component,
    required this.message,
    this.retryable = false,
    this.details,
  });

  factory VpnFailure.fromPlatform({
    required String code,
    required String? message,
    Object? details,
  }) {
    final map = details is Map ? Map<dynamic, dynamic>.from(details) : const {};
    return VpnFailure(
      code: VpnErrorCode.parse(code),
      component: map['component'] as String? ?? 'native',
      message: message ?? code,
      retryable: map['retryable'] as bool? ?? false,
      details: details,
    );
  }

  @override
  String toString() => '${code.wireValue} [$component]: $message';
}
