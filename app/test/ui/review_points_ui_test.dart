import 'package:cici_english_app/config/api_config.dart';
import 'package:cici_english_app/pages/teacher/review_detail_page.dart';
import 'package:cici_english_app/services/teacher_review_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('点评扣分超过学生积分时提示积分不足，录音仍待点评且积分不变', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI扣分$stamp');
    addTearDown(() async {
      final again = await apiLogin('admin', password: 'test-only-pass');
      await http.delete(
        ApiConfig.uri('/admin/users/${account['id']}'),
        headers: {'Authorization': 'Bearer ${again['access_token']}'},
      );
    });
    final nickname = account['nickname'] as String;
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    final teacher = await apiLogin(teacherUser);
    final title = 'UI扣分-$stamp';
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
            'student_id': account['id'],
            'modes': ['speak'],
          },
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    addTearDown(() => apiDeleteHomework(adminToken, hwId));

    final student = await apiLogin(account['username'] as String);
    final studentToken = student['access_token'] as String;
    final row = await apiUploadSpeak(
      token: studentToken,
      homeworkId: hwId,
      word: 'cat',
      wordZh: '猫',
      aiScore: 80,
    );
    final reviewId = row['id'] as int;
    final reviewPath = '/teacher/reviews/$reviewId';
    Future<int> points() async =>
        (await apiGet('/auth/me', studentToken))['points'] as int;

    final initial = await points();
    if (initial != 2) {
      await apiPost('/admin/points/adjust', adminToken, {
        'user_id': account['id'],
        'delta': 2 - initial,
        'title': 'UI扣分垫资',
      });
    }
    expect(await points(), 2);

    await loginAsTeacher(tester);
    await openTab(tester, '点评');
    await pumpUntil(tester, find.text('按作业批次点评'));
    if (!hasFinder(find.text(title))) {
      await tapVisible(tester, find.textContaining(RegExp('查看(更多|全部)待办')));
    }
    await tapVisible(tester, find.text(title));
    await tapVisible(tester, find.text(nickname));
    await tapVisible(tester, find.textContaining('cat · 猫'));
    await pumpUntil(tester, find.text('听录音点评'));
    await tester.enterText(find.byType(TextField).last, '再练一遍');
    await tester.pump();

    await tapVisible(tester, find.text('不加分'));
    final minus = find.descendant(
      of: find.byType(TeacherReviewDetailPage),
      matching: find.byIcon(Icons.remove_rounded),
    );
    for (var i = 0; i < 3; i++) {
      await tapVisible(tester, minus);
    }
    expect(find.text('-3'), findsOneWidget);

    await tapVisible(tester, find.text('提交点评'));
    await pumpUntil(tester, find.text('学生积分不足，无法扣减'));
    expect(find.text('提交失败，请重试'), findsNothing);
    expect(find.text('听录音点评'), findsOneWidget);
    expect(find.text('提交点评'), findsOneWidget);
    expect(TeacherReviewService.instance.byId('$reviewId')!.isPending, isTrue);
    final review = await apiGet(reviewPath, adminToken);
    expect(review['status'], 'pending');
    expect(review['comment'] ?? '', '');
    expect(await points(), 2);

    await pumpUntilGone(tester, find.text('学生积分不足，无法扣减'));
    await setApiFailure(reviewPath, 500);
    addTearDown(() => setApiFailure(reviewPath, 0));
    await tapVisible(tester, find.text('提交点评'));
    await pumpUntil(tester, find.text('提交失败，请重试'));
    expect(find.text('学生积分不足，无法扣减'), findsNothing);
    await setApiFailure(reviewPath, 0);
    expect((await apiGet(reviewPath, adminToken))['status'], 'pending');
    expect(await points(), 2);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
