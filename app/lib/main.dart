import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/app.dart';
import 'package:esmairo_v/app/startup.dart';
import 'package:esmairo_v/app/theme.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';

void main(List<String> arguments) {
  runZonedGuarded(
    () async {
      // Binding creation and runApp must happen in the same zone. Splitting
      // them causes Flutter's zone-mismatch assertion and can make plugin
      // initialization behave inconsistently in release builds.
      WidgetsFlutterBinding.ensureInitialized();
      await StartupDiagnostics.reset();
      FlutterError.onError = (details) {
        StartupDiagnostics.record(
          'flutter',
          'uncaught-error',
          detail: details.exception.runtimeType.toString(),
        );
        FlutterError.presentError(details);
      };
      runApp(StartupHost(arguments: arguments));
    },
    (error, stackTrace) {
      StartupDiagnostics.record(
        'dart-zone',
        'uncaught-error',
        detail: error.runtimeType.toString(),
      );
    },
  );
}

class StartupHost extends StatefulWidget {
  final List<String> arguments;

  const StartupHost({super.key, this.arguments = const []});

  @override
  State<StartupHost> createState() => _StartupHostState();
}

class _StartupHostState extends State<StartupHost> {
  static const _settingsTimeout = Duration(seconds: 8);
  static const _profilesTimeout = Duration(seconds: 12);
  static const _routingTimeout = Duration(seconds: 8);

  SettingsStore? _settings;
  ProfileRepository? _profiles;
  SplitTunnelStore? _split;
  NativeVpnBridge? _bridge;
  ConnectionController? _connection;
  final List<StartupIssue> _issues = [];
  String _stageFa = 'در حال بارگذاری تنظیمات…';
  String _stageEn = 'Loading settings…';
  bool _ready = false;

  String? get _smokeMarker {
    const prefix = '--startup-smoke-marker=';
    for (final argument in widget.arguments) {
      if (argument.startsWith(prefix)) return argument.substring(prefix.length);
    }
    return null;
  }

  bool get _smokeExit => widget.arguments.contains('--startup-smoke-exit');

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    final settingsCandidate = SettingsStore();
    final settingsIssue = await runStartupStep(
      component: 'settings-store',
      operation: settingsCandidate.init,
      timeout: _settingsTimeout,
      timeoutMessageFa:
          'بارگذاری تنظیمات بیش از حد طول کشید؛ برنامه با تنظیمات امن پیش‌فرض باز شد.',
      timeoutMessageEn:
          'Settings loading timed out; the app opened with safe defaults.',
      failureMessageFa:
          'تنظیمات ذخیره‌شده خوانده نشد؛ برنامه با تنظیمات امن پیش‌فرض باز شد.',
      failureMessageEn:
          'Saved settings could not be read; the app opened with safe defaults.',
    );
    _settings = settingsIssue == null ? settingsCandidate : SettingsStore();
    if (settingsIssue != null) _issues.add(settingsIssue);

    if (mounted) {
      setState(() {
        _stageFa = 'در حال بارگذاری پروفایل‌ها…';
        _stageEn = 'Loading profiles…';
      });
    }
    final profileCandidate = ProfileRepository();
    final profileIssue = await runStartupStep(
      component: 'profile-store',
      operation: profileCandidate.init,
      timeout: _profilesTimeout,
      timeoutMessageFa:
          'بارگذاری پروفایل‌ها متوقف شد؛ رابط برنامه با فهرست موقت خالی باز شد. جزئیات در گزارش آغاز برنامه ثبت شده است.',
      timeoutMessageEn:
          'Profile loading timed out; the interface opened with a temporary empty list. Details are in the startup log.',
      failureMessageFa:
          'پروفایل‌های ذخیره‌شده خوانده نشدند؛ رابط برنامه با فهرست موقت خالی باز شد. جزئیات در گزارش آغاز برنامه ثبت شده است.',
      failureMessageEn:
          'Saved profiles could not be read; the interface opened with a temporary empty list. Details are in the startup log.',
    );
    _profiles = profileIssue == null ? profileCandidate : ProfileRepository();
    if (profileIssue != null) _issues.add(profileIssue);

    if (mounted) {
      setState(() {
        _stageFa = 'در حال بارگذاری قواعد مسیریابی…';
        _stageEn = 'Loading routing rules…';
      });
    }
    final splitCandidate = SplitTunnelStore();
    final splitIssue = await runStartupStep(
      component: 'routing-store',
      operation: splitCandidate.init,
      timeout: _routingTimeout,
      timeoutMessageFa:
          'بارگذاری قواعد مسیریابی بیش از حد طول کشید؛ قواعد پیش‌فرض استفاده می‌شوند.',
      timeoutMessageEn:
          'Routing-rule loading timed out; default rules are being used.',
      failureMessageFa:
          'قواعد مسیریابی ذخیره‌شده خوانده نشدند؛ قواعد پیش‌فرض استفاده می‌شوند.',
      failureMessageEn:
          'Saved routing rules could not be read; default rules are being used.',
    );
    _split = splitIssue == null ? splitCandidate : SplitTunnelStore();
    if (splitIssue != null) _issues.add(splitIssue);

    _bridge = NativeVpnBridge();
    _connection = ConnectionController(
      bridge: _bridge!,
      profiles: _profiles!,
      split: _split!,
      settings: _settings!,
    );
    StartupDiagnostics.record(
      'startup',
      _issues.isEmpty ? 'ready' : 'ready-with-warnings',
    );
    if (!mounted) return;
    setState(() => _ready = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_afterMainInterfaceFrame());
    });
  }

  Future<void> _afterMainInterfaceFrame() async {
    StartupDiagnostics.record('main-interface', 'first-frame-rendered');
    final marker = _smokeMarker;
    if (marker != null && marker.isNotEmpty) {
      try {
        final file = File(marker);
        await file.parent.create(recursive: true);
        await file.writeAsString(
          jsonEncode({
            'status': 'rendered',
            'healthy': _issues.isEmpty,
            'mainInterfaceRendered': true,
            'fontFamily': AppThemes.fontFamily,
            'startupIssues': _issues.map((issue) => issue.component).toList(),
            'diagnosticLog': StartupDiagnostics.path,
          }),
          flush: true,
        );
      } catch (error) {
        StartupDiagnostics.record(
          'startup-smoke-marker',
          'failed',
          detail: error.runtimeType.toString(),
        );
        if (_smokeExit) exit(3);
      }
    }

    if (_smokeExit) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      // The marker carries the startup health result. Always leave cleanly so
      // the workflow can report component names instead of only an exit code.
      exit(0);
    }

    final profile = _profiles!.defaultProfile;
    if (_settings!.network.autoConnectOnLaunch && profile != null) {
      unawaited(_connection!.connect(profile));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return MaterialApp(
        title: 'ESMAIRO V',
        debugShowCheckedModeBanner: false,
        theme: AppThemes.light(),
        darkTheme: AppThemes.dark(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 20),
                      Text(
                        _stageFa,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: AppThemes.fontFamily,
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _stageEn,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: AppThemes.fontFamily,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _settings!),
        ChangeNotifierProvider.value(value: _profiles!),
        ChangeNotifierProvider.value(value: _split!),
        Provider.value(value: _bridge!),
        ChangeNotifierProvider.value(value: _connection!),
      ],
      child: EsmairoVApp(
        startupIssues: List.unmodifiable(_issues),
        startupDiagnosticPath: StartupDiagnostics.path,
      ),
    );
  }
}
