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
