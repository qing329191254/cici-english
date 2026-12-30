import 'dart:async';

import 'package:cici_english_app/config/api_config.dart';
import 'package:cici_english_app/services/account_scope.dart';
import 'package:cici_english_app/services/points_mall_service.dart';
import 'package:cici_english_app/services/teacher_homework_service.dart';
import 'package:cici_english_app/services/teacher_review_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support.dart';

const _slowMs = 8000;

void main() {
  ensureUiTestBinding();

  testWidgets('上一个老师的作业和点评在退出后才返回，新老师看不到', (tester) async {
    final stamp = DateTime.now().microsecondsSinceEpoch % 10000000;
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    final student = await apiCreateStudent(nickname: 'UI迟到$stamp');
    final other = '1996${stamp.toString().padLeft(7, '0')}';
    final otherRow = await apiPost(
      '/admin/users',
      adminToken,
      {
        'username': other,
        'password': demoPassword,
        'role': 'teacher',
        'nickname': 'UI新老师$stamp',
      },
      expectStatus: 201,
    );
    addTearDown(() async {
      for (final id in [student['id'], otherRow['id']]) {
        await http.delete(
          ApiConfig.uri('/admin/users/$id'),
          headers: {'Authorization': 'Bearer $adminToken'},
        );
      }
    });

    final teacher = await apiLogin(teacherUser);
    final title = 'UI迟到作业-$stamp';
    final created = await apiPost(
      '/teacher/homework',
      teacher['access_token'] as String,
      {
        'title': title,
        'words': [
          {'en': 'cat', 'zh': '猫'},
        ],
        'recipients': [
          {
            'student_id': student['id'],
            'modes': ['speak'],
          },
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    addTearDown(() => apiDeleteHomework(adminToken, hwId));
    final studentSession = await apiLogin(student['username'] as String);
    await apiUploadSpeak(
      token: studentSession['access_token'] as String,
      homeworkId: hwId,
      word: 'cat',
      wordZh: '猫',
      aiScore: 80,
    );

    await loginAsTeacher(tester);
    final homework = TeacherHomeworkService.instance;
    final reviews = TeacherReviewService.instance;
    await _settle(tester, reviews.refresh());
    expect(homework.activeBatches.any((b) => b.title == title), isTrue);
    expect(reviews.items.any((r) => r.batchTitle == title), isTrue);

    const paths = ['/teacher/homework', '/teacher/reviews'];
    await _delay(paths, _slowMs);
    var homeworkDone = false;
    var reviewsDone = false;
    unawaited(homework.loadFromApi().then((_) => homeworkDone = true));
    unawaited(reviews.refresh().then((_) => reviewsDone = true));
    for (var i = 0; i < 5; i++) {
      await pumpCycle(tester);
    }
    await _delay(paths, 0);

    await logoutFromMine(tester);
    expect(AccountScope.owner, isNull);
    expect(homeworkDone || reviewsDone, isFalse, reason: '前置条件：退出时请求还没返回');

    await agreeAndLogin(tester, username: other, password: demoPassword);
    await pumpUntil(tester, find.text('布置'));
    await _waitFor(tester, () => homeworkDone && reviewsDone);
    await pumpCycle(tester);

    expect(homework.activeBatches, isEmpty);
    expect(homework.counts.active, 0);
    expect(homework.isLoading, isFalse);
    expect(reviews.items, isEmpty);
    expect(reviews.isLoading, isFalse);
    expect(find.text(title), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('上一个学生的商城数据在退出后才返回，新学生看不到', (tester) async {
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    final first = await apiCreateStudent();
    final second = await apiCreateStudent();
    addTearDown(() async {
      for (final id in [first['id'], second['id']]) {
        await http.delete(
          ApiConfig.uri('/admin/users/$id'),
          headers: {'Authorization': 'Bearer $adminToken'},
        );
      }
    });
    await apiPost('/admin/points/adjust', adminToken, {
      'user_id': first['id'],
      'delta': 100000,
      'title': 'UI迟到垫资',
    });
    final session = await apiLogin(first['username'] as String);
    final token = session['access_token'] as String;
    final gifts = (await apiGetJson('/mall/gifts', token) as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final gift = gifts.firstWhere((g) => g['kind'] != 'virtual');
    await apiPost('/mall/redeem', token, {'gift_id': gift['id']}, expectStatus: 201);

    await loginAsStudentAccount(
      tester,
      username: first['username'] as String,
      password: demoPassword,
    );
    final mall = PointsMallService.instance;
    await _settle(tester, mall.refreshFromServer(force: true));
    expect(mall.pendingCount(), 1);

    const paths = ['/mall/orders'];
    await _delay(paths, _slowMs);
    var done = false;
    unawaited(mall.refreshFromServer(force: true).then((_) => done = true));
    for (var i = 0; i < 5; i++) {
      await pumpCycle(tester);
    }
    await _delay(paths, 0);

    await logoutFromMine(tester);
    expect(done, isFalse, reason: '前置条件：退出时请求还没返回');
    await agreeAndLogin(
      tester,
      username: second['username'] as String,
      password: demoPassword,
    );
    await pumpUntil(tester, find.text('学习'));
    await _waitFor(tester, () => done);
    expect(mall.pendingCount(), 0);
    expect(mall.mallLoading, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<void> _delay(List<String> paths, int ms) async {
  for (final path in paths) {
    if (ms > 0) addTearDown(() => setApiDelay(path, 0));
    await setApiDelay(path, ms);
  }
}

Future<void> _settle(WidgetTester tester, Future<Object?> future) async {
  var done = false;
  unawaited(future.whenComplete(() => done = true));
  await _waitFor(tester, () => done);
}

Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < (_slowMs + 6000) ~/ 120 && !done(); i++) {
    await pumpCycle(tester);
  }
  expect(done(), isTrue, reason: '请求没有按时返回');
}
