import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class _Homework {
  _Homework(this.account, this.title, this.id, this.reviewId);

  final Map<String, dynamic> account;
  final String title;
  final int id;
  final int reviewId;

  String get username => account['username'] as String;
  String get password => account['password'] as String;
  String get nickname => account['nickname'] as String;
  String get reviewsPath => '/homework/$id/speak-reviews';
}

Future<_Homework> _create(String prefix) async {
  final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
  final account = await apiCreateStudent(nickname: '$prefix$stamp');
  final admin = await apiLogin('admin', password: 'test-only-pass');
  final teacher = await apiLogin(teacherUser);
  final title = '$prefix-$stamp';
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
          'student_id': account['id'] as int,
          'modes': ['speak'],
        },
      ],
    },
    expectStatus: 201,
  );
  final id = created['id'] as int;
  addTearDown(() => apiDeleteHomework(admin['access_token'] as String, id));
  final student = await apiLogin(
    account['username'] as String,
    password: account['password'] as String,
  );
  final row = await apiUploadSpeak(
    token: student['access_token'] as String,
    homeworkId: id,
    word: 'cat',
    wordZh: '猫',
    aiScore: 76,
  );
  return _Homework(account, title, id, row['id'] as int);
}

Future<void> _openHub(WidgetTester tester, _Homework hw) async {
  await loginAsStudentAccount(
    tester,
    username: hw.username,
    password: hw.password,
  );
  await tapVisible(tester, find.text(hw.title));
  await pumpUntil(tester, find.text('开始作业'));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await pumpCycle(tester);
  }
}

void main() {
  ensureUiTestBinding();

  testWidgets('老师在点评页写评语后，学生在作业页看到老师点评', (tester) async {
    final hw = await _create('UI学生点评');
    const comment = '结尾的 t 要读清楚';

    await _openHub(tester, hw);
    await _settle(tester);
    expect(find.text('老师点评'), findsNothing);

    await loginAsTeacher(tester);
    await openTab(tester, '点评');
    await pumpUntil(tester, find.text('按作业批次点评'));
    if (!hasFinder(find.text(hw.title))) {
      if (hasFinder(find.text('查看更多待办'))) {
        await tapVisible(tester, find.text('查看更多待办'));
      } else if (hasFinder(find.text('查看全部待办'))) {
        await tapVisible(tester, find.text('查看全部待办'));
      }
    }
    await tapVisible(tester, find.text(hw.title));
    await tapVisible(tester, find.text(hw.nickname));
    await tapVisible(tester, find.textContaining('cat · 猫'));
    await pumpUntil(tester, find.text('听录音点评'));
    final field = find.byType(TextField);
    await pumpUntil(tester, field);
    await tester.enterText(field.last, comment);
    await tester.pump();
    await scrollTo(tester, find.text('提交点评'));
    await tapVisible(tester, find.text('提交点评'));
    await pumpUntil(tester, find.textContaining('已提交对 ${hw.nickname} 的点评'));

    await _openHub(tester, hw);
    await pumpUntil(tester, find.text('老师点评'));
    await scrollTo(tester, find.text(comment));
    expect(find.text('cat · 猫'), findsOneWidget);
    expect(find.text('跟读 76 分'), findsOneWidget);
    expect(find.text(comment), findsOneWidget);
  });

  testWidgets('老师点评加载失败时作业页照常可用，重试后显示点评', (tester) async {
    final hw = await _create('UI点评失败');
    final teacher = await apiLogin(teacherUser);
    await apiPost(
      '/teacher/reviews/${hw.reviewId}',
      teacher['access_token'] as String,
      {'comment': '读得很自然', 'points_delta': 0},
    );
    await setApiFailure(hw.reviewsPath, 500);
    addTearDown(() => setApiFailure(hw.reviewsPath, 0));

    await _openHub(tester, hw);
    await pumpUntil(tester, find.text('点评加载失败'));
    expect(find.text('读得很自然'), findsNothing);
    expect(find.text('开始作业'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '交作业'), findsOneWidget);

    await setApiFailure(hw.reviewsPath, 0);
    await tapVisible(tester, find.text('重试'));
    await pumpUntil(tester, find.text('读得很自然'));
    expect(find.text('点评加载失败'), findsNothing);
  });

  testWidgets('老师只点评没写评语时，学生作业页不显示老师点评', (tester) async {
    final hw = await _create('UI空点评');
    final teacher = await apiLogin(teacherUser);
    await apiPost(
      '/teacher/reviews/${hw.reviewId}',
      teacher['access_token'] as String,
      {'comment': '', 'points_delta': 0},
    );
    await _openHub(tester, hw);
    await _settle(tester);
    expect(find.text('老师点评'), findsNothing);
    expect(find.text('内容预览'), findsOneWidget);
  });
}
