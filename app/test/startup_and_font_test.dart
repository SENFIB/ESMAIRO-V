import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/app/startup.dart';
import 'package:esmairo_v/app/theme.dart';

void main() {
  test('startup step completes without an issue', () async {
    final issue = await runStartupStep(
      component: 'test-success',
      operation: () async {},
      timeout: const Duration(seconds: 1),
      timeoutMessageFa: 'timeout-fa',
      timeoutMessageEn: 'timeout-en',
      failureMessageFa: 'failure-fa',
      failureMessageEn: 'failure-en',
    );
    expect(issue, isNull);
  });

  test('startup step times out instead of waiting indefinitely', () async {
    final issue = await runStartupStep(
      component: 'test-timeout',
      operation: () => Completer<void>().future,
      timeout: const Duration(milliseconds: 20),
      timeoutMessageFa: 'مهلت پایان یافت',
      timeoutMessageEn: 'Timed out',
      failureMessageFa: 'ناموفق',
      failureMessageEn: 'Failed',
    );
    expect(issue?.component, 'test-timeout');
    expect(issue?.timedOut, isTrue);
    expect(issue?.messageFor('fa'), 'مهلت پایان یافت');
  });

  testWidgets('Shabnam is inherited by Persian and English application text',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppThemes.light(),
      home: const Scaffold(
        body: Column(
          children: [Text('متن فارسی'), Text('English text')],
        ),
      ),
    ));

    for (final value in ['متن فارسی', 'English text']) {
      final context = tester.element(find.text(value));
      expect(DefaultTextStyle.of(context).style.fontFamily, AppThemes.fontFamily);
    }
  });
}
