import 'package:cici_english_app/pages/teacher/teacher_homework_page.dart';
import 'package:cici_english_app/services/favorite_words_service.dart';
import 'package:cici_english_app/services/session_guard.dart';
import 'package:cici_english_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// 互不依赖的请求不能排队：拖慢其中一个（或两个同时拖慢），界面仍要在
/// 「单个请求的耗时」内出来，而不是几个请求耗时之和。
void main() {
  ensureUiTestBinding();

  testWidgets('学生登录不等收藏和商城，直接进首页', (tester) async {
    await _slow(['/study/favorites', '/mall/gifts'], 5000);
    await launchLoggedOutApp(tester);
    await agreeAndLogin(tester, username: studentUser, password: demoPassword);
    await pumpUntil(
      tester,
      find.text('学习'),
      timeout: const Duration(seconds: 3),
    );
    expect(find.text('开始学习'), findsNothing);
    await _unslow(['/study/favorites', '/mall/gifts']);
    await _pumpFor(tester, const Duration(seconds: 6));
    expect(FavoriteWordsService.instance.isLoaded, isTrue,
        reason: '收藏应在后台加载完成');
    expect(FavoriteWordsService.instance.loadError, isNull);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('同号退出马上重登，上一次登录的迟到请求不会把人踢下线', (tester) async {
    await _slow(['/study/favorites'], 8000);
    final sw = Stopwatch()..start();
    await loginAsStudent(tester);
    await logoutFromMine(tester);
    await agreeAndLogin(tester, username: studentUser, password: demoPassword);
    expect(sw.elapsed, lessThan(const Duration(milliseconds: 7000)),
        reason: '前置条件：要在第一次登录的收藏请求返回前就重登');
    await _unslow(['/study/favorites']);
    await pumpUntil(tester, find.text('学习'));
    // 第一次登录发出的收藏请求带的是旧 token，回来时已是 401。
    await _pumpFor(tester, const Duration(seconds: 8));
    expect(SessionGuard.kickMessage.value, isNull, reason: '迟到的旧请求把人踢下线了');
    expect(find.text('开始学习'), findsNothing);
    expect(find.text('学习'), findsWidgets);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('换号后上一个号迟到的收藏不会串到新号', (tester) async {
    final word = 'uiparallel${DateTime.now().millisecondsSinceEpoch % 100000}';
    final a = await apiCreateStudent(nickname: '收藏甲');
    final b = await apiCreateStudent(nickname: '收藏乙');
    final aSession = await apiLogin(a['username'] as String);
    await apiPut(
      '/study/favorites',
      aSession['access_token'] as String,
      {
        'en': word,
        'zh': '并行测试词',
        'source_type': 'other',
        'source_title': 'UI并行',
      },
    );

    await _slow(['/study/favorites'], 8000);
    await loginAsStudentAccount(
      tester,
      username: a['username'] as String,
      password: demoPassword,
    );
    await logoutFromMine(tester);
    await _unslow(['/study/favorites']);
    await agreeAndLogin(
      tester,
      username: b['username'] as String,
      password: demoPassword,
    );
    await pumpUntil(tester, find.text('学习'));
    await _pumpFor(tester, const Duration(seconds: 9));
    expect(FavoriteWordsService.instance.isFavorite(word), isFalse,
        reason: '上一个号的收藏写进了新号');
    expect(FavoriteWordsService.instance.totalCount, 0);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('老师作业完整列表不等筛选选项', (tester) async {
    await loginAsTeacher(tester);
    await _slow(['/users/directory'], 5000);
    await tapVisible(tester, find.textContaining(RegExp('查看(全部|更多)进行中')));
    final page = find.byType(TeacherHomeworkListPage);
    await pumpUntil(tester, page);
    await pumpUntilGone(
      tester,
      find.descendant(of: page, matching: find.byType(CircularProgressIndicator)),
      timeout: const Duration(seconds: 3),
    );
    expect(
      find.descendant(of: page, matching: find.textContaining('词 ·')),
      findsWidgets,
    );
    await _unslow(['/users/directory']);
    await _pumpFor(tester, const Duration(seconds: 5));
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('打开积分商城：礼品和待发放数同时拉', (tester) async {
    await loginAsStudent(tester);
    await openTab(tester, '我的');
    await pumpUntil(tester, find.text('去兑换'));
    await _slow(['/mall/gifts', '/mall/orders'], 4000);
    await tester.tap(find.text('去兑换'));
    await pumpUntil(tester, find.text('积分商城'));
    // 串行要 8 秒，并行 4 秒。
    await pumpUntil(
      tester,
      find.text(seedGiftTitle),
      timeout: const Duration(seconds: 6),
    );
    await _unslow(['/mall/gifts', '/mall/orders']);
    await _pumpFor(tester, const Duration(seconds: 4));
    await goBack(tester);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('兑换成功后刷新库存和余额同时进行', (tester) async {
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final student = await apiCreateStudent(nickname: '并行兑换');
    final giftTitle = 'UI并行礼品-${DateTime.now().millisecondsSinceEpoch % 100000}';
    await apiPost(
      '/admin/mall/gifts',
      admin['access_token'] as String,
      {
        'title': giftTitle,
        'cost': 10,
        'stock': 2,
        'enabled': true,
        'description': 'parallel',
      },
      expectStatus: 201,
    );
    await apiPost(
      '/admin/points/adjust',
      admin['access_token'] as String,
      {'user_id': student['id'], 'delta': 10, 'title': 'UI并行兑换垫资'},
    );

    await loginAsStudentAccount(
      tester,
      username: student['username'] as String,
      password: demoPassword,
    );
    await openTab(tester, '我的');
    await pumpUntil(tester, find.text('去兑换'));
    await tester.tap(find.text('去兑换'));
    await pumpUntil(tester, find.text('积分商城'));
    await tester.enterText(find.byType(TextField), giftTitle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    tester.testTextInput.hide();
    await tester.pump();
    final giftCard = find.ancestor(
      of: find.text(giftTitle),
      matching: find.byType(CartoonCard),
    );
    await pumpUntil(tester, giftCard);
    await tester.tap(giftCard.hitTestable().first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntil(tester, find.text('立即兑换'));
    await tester.tap(find.text('立即兑换'));
    await pumpUntil(tester, find.text('确认兑换'));

    await _slow(['/mall/gifts', '/auth/me'], 4000);
    await tester.tap(find.widgetWithText(OutlinedButton, '确认兑换'));
    // 确认后先刷一次礼品（核对是否下架，必须在兑换前）4 秒；兑换后刷库存和余额
    // 并行 4 秒、串行 8 秒。合计并行 8 秒，串行 12 秒。
    await pumpUntil(
      tester,
      find.text('待发放'),
      timeout: const Duration(seconds: 10),
    );
    expect(find.text(giftTitle), findsWidgets);
    await _unslow(['/mall/gifts', '/auth/me']);
    await _pumpFor(tester, const Duration(seconds: 4));
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<void> _slow(List<String> paths, int ms) async {
  for (final p in paths) {
    await setApiDelay(p, ms);
    addTearDown(() => setApiDelay(p, 0));
  }
}

Future<void> _unslow(List<String> paths) async {
  for (final p in paths) {
    await setApiDelay(p, 0);
  }
}

Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  for (var i = 0; i < d.inMilliseconds ~/ 120; i++) {
    await pumpCycle(tester);
  }
}
