import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Finder _byName(String name) =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == name);

Finder _metric(Finder scope, String widget, String label) => find.descendant(
  of: scope,
  matching: find.ancestor(of: find.text(label), matching: _byName(widget)),
);

void main() {
  ensureUiTestBinding();

  testWidgets('学生答题后，老师在作业列表、详情和学生进度里看到首次作答正确率', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI正确率$stamp');
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final teacher = await apiLogin(teacherUser);
    final title = 'UI正确率-$stamp';
    const words = {'cat': '猫', 'dog': '狗', 'bird': '鸟', 'fish': '鱼'};
    final created = await apiPost(
      '/teacher/homework',
      teacher['access_token'] as String,
      {
        'title': title,
        'words': [
          for (final e in words.entries) {'en': e.key, 'zh': e.value},
        ],
        'recipients': [
          {
            'student_id': account['id'] as int,
            'modes': ['meaningChoice'],
          },
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    addTearDown(
      () => apiDeleteHomework(admin['access_token'] as String, hwId),
    );

    Finder listAccuracy(String value) => find.descendant(
      of: _metric(
        find.ancestor(of: find.text(title), matching: _byName('_HomeworkBatchCard')),
        '_MiniMetric',
        '正确率',
      ),
      matching: find.text(value),
    );
    Finder detailAccuracy(String value) => find.descendant(
      of: find.ancestor(of: find.text('正确率'), matching: _byName('_DetailStat')),
      matching: find.text(value),
    );

    await loginAsTeacher(tester);
    await pumpUntil(tester, listAccuracy('—'));
    await openTeacherHomeworkByTitle(tester, title);
    await pumpUntil(tester, find.text('学生进度'));
    final unanswered = find.text('已过关 0/4 · 正确率 —');
    await pumpUntil(tester, unanswered);
    await scrollTo(tester, unanswered);
    expect(unanswered, findsOneWidget);

    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await tapVisible(tester, find.text(title));
    await tapVisible(tester, find.text('开始作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));

    final wrongEn = await currentChoiceWord(tester, words);
    final wrongZh = words.entries.firstWhere((e) => e.key != wrongEn).value;
    await answerChoice(tester, wrongZh);
    await pumpUntil(tester, find.text('正确答案：$wrongEn · ${words[wrongEn]}'));
    await tapNextQuestion(tester);
    for (var i = 0; i < words.length; i++) {
      final en = await currentChoiceWord(tester, words);
      await answerChoice(tester, words[en]!);
      await pumpUntil(tester, find.text('答对了'));
      await tapNextQuestion(tester);
    }
    await pumpUntil(tester, find.text('本轮学习完成'));

    await loginAsTeacher(tester);
    await pumpUntil(tester, listAccuracy('75%'));
    await openTeacherHomeworkByTitle(tester, title);
    await pumpUntil(tester, find.text('学生进度'));
    await pumpUntil(tester, detailAccuracy('75%'));
    final student = find.text('已过关 4/4 · 正确率 75%');
    await scrollTo(tester, student);
    expect(student, findsOneWidget);
  });

  testWidgets('只剩一个未过关词时重新进入作业，选择题仍有 4 个选项', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI选项$stamp');
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final teacher = await apiLogin(teacherUser);
    final teacherToken = teacher['access_token'] as String;
    final title = 'UI选项-$stamp';
    const words = {'cat': '猫', 'dog': '狗', 'bird': '鸟', 'fish': '鱼'};
    final created = await apiPost(
      '/teacher/homework',
      teacherToken,
      {
        'title': title,
        'words': [
          for (final e in words.entries) {'en': e.key, 'zh': e.value},
        ],
        'recipients': [
          {
            'student_id': account['id'] as int,
            'modes': ['meaningChoice'],
          },
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    addTearDown(
      () => apiDeleteHomework(admin['access_token'] as String, hwId),
    );

    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await tapVisible(tester, find.text(title));
    await tapVisible(tester, find.text('开始作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));

    for (var i = 0; i < words.length - 1; i++) {
      final en = await currentChoiceWord(tester, words);
      await answerChoice(tester, words[en]!);
      await pumpUntil(tester, find.text('答对了'));
      await tapNextQuestion(tester);
    }
    final remaining = await currentChoiceWord(tester, words);

    var mastered = 0;
    for (var i = 0; i < 40 && mastered != 3; i++) {
      final detail = await apiGet('/teacher/homework/$hwId', teacherToken);
      final row = (detail['recipients'] as List<dynamic>).single
          as Map<String, dynamic>;
      mastered = row['mastered_count'] as int;
      if (mastered != 3) await pumpCycle(tester);
    }
    expect(mastered, 3);

    await goBack(tester);
    await pumpUntil(tester, find.text('已掌握 3/4，过关后才能交作业'));
    await tapVisible(tester, find.text('开始作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));

    expect(await currentChoiceWord(tester, words), remaining);
    expect(find.text('解释选择 1/1'), findsOneWidget);
    for (final zh in words.values) {
      expect(
        find.widgetWithText(OutlinedButton, zh),
        findsOneWidget,
        reason: '缺少选项「$zh」',
      );
    }

    await answerChoice(tester, words[remaining]!);
    await pumpUntil(tester, find.text('答对了'));
    await tapNextQuestion(tester);
    await pumpUntil(tester, find.text('本轮学习完成'));
  });

  testWidgets('未作答的学生按各自开放的模式决定是否显示正确率', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final teacher = await apiLogin(teacherUser);
    final title = 'UI正确率空态-$stamp';

    // (模式, 学生进度行应显示的文字)
    const cases = <(List<String>, String)>[
      (['meaningChoice'], '已过关 0/1 · 正确率 —'),
      (['zhToEn'], '已过关 0/1 · 正确率 —'),
      (['listenMeaning'], '已过关 0/1 · 正确率 —'),
      (['spelling'], '已过关 0/1 · 正确率 —'),
      (['exampleSpelling'], '已过关 0/1 · 正确率 —'),
      (['cards', 'speak', 'spelling'], '已过关 0/1 · 正确率 —'),
      (['cards'], '已过关 1/1'),
      (['speak'], '已过关 0/1'),
      (['cards', 'speak'], '已过关 0/1'),
      (['meaningChoice'], '已过关 0/1 · 正确率 0%'),
    ];
    final accounts = <Map<String, dynamic>>[];
    final names = <String>[];
    for (var i = 0; i < cases.length; i++) {
      final name = 'UI空态$i-$stamp';
      names.add(name);
      accounts.add(await apiCreateStudent(nickname: name));
    }

    final created = await apiPost(
      '/teacher/homework',
      teacher['access_token'] as String,
      {
        'title': title,
        'words': [
          {'en': 'cat', 'zh': '猫', 'example_en': 'I have a cat.'},
        ],
        'recipients': [
          for (var i = 0; i < cases.length; i++)
            {'student_id': accounts[i]['id'] as int, 'modes': cases[i].$1},
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    addTearDown(
      () => apiDeleteHomework(admin['access_token'] as String, hwId),
    );

    Future<void> report(int i, String kind, bool? correct) async {
      final student = await apiLogin(
        accounts[i]['username'] as String,
        password: accounts[i]['password'] as String,
      );
      await apiPost('/homework/$hwId/word-progress', student['access_token'] as String, {
        'word': 'cat',
        'kind': kind,
        'correct': correct,
      });
    }

    // 只练过卡片不算作答；只开认读的学生做完后也不显示正确率；全错显示 0%。
    await report(5, 'cards', null);
    await report(6, 'cards', null);
    await report(9, 'meaningChoice', false);

    await loginAsTeacher(tester);
    await openTeacherHomeworkByTitle(tester, title);
    await pumpUntil(tester, find.text('学生进度'));
    await pumpUntil(tester, _byName('_StudentProgressCard'));
    for (var i = 0; i < cases.length; i++) {
      final name = find.text(names[i]);
      await scrollTo(tester, name);
      final card = find.ancestor(of: name, matching: _byName('_StudentProgressCard'));
      expect(
        find.descendant(of: card, matching: find.text(cases[i].$2)),
        findsOneWidget,
        reason: '${cases[i].$1} 应显示 ${cases[i].$2}',
      );
    }
  });
}
