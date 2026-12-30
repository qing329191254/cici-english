import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('口语报告切换时间范围失败时提示并保留原来的范围', (tester) async {
    const path = '/study/speech-report';
    const toast = '切换失败，请稍后重试';
    final week = find.widgetWithText(FilterChip, '最近 7 天');
    final month = find.widgetWithText(FilterChip, '最近 30 天');
    final weekSummary = find.textContaining(RegExp('^近 7 天'));

    await loginAsStudent(tester);
    await openMineMenu(tester, '口语评估报告');
    await pumpUntil(tester, weekSummary);
    expect(tester.widget<FilterChip>(week).selected, isTrue);
    expect(find.text(toast), findsNothing);

    addTearDown(() => setApiFailure(path, 0));
    await setApiFailure(path, 500);
    await tapVisible(tester, month);
    await pumpUntil(tester, find.text(toast));

    expect(find.text(toast), findsOneWidget);
    expect(tester.widget<FilterChip>(week).selected, isTrue);
    expect(tester.widget<FilterChip>(month).selected, isFalse);
    expect(tester.widget<FilterChip>(month).onSelected, isNotNull);
    expect(weekSummary, findsWidgets);
    expect(find.textContaining(RegExp('^近 30 天')), findsNothing);

    await setApiFailure(path, 0);
    await pumpUntilGone(tester, find.text(toast));
  });
}
