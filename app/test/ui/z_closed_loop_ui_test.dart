import 'package:cici_english_app/pages/study/speak_score_panel.dart';
import 'package:cici_english_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('学生交作业后老师侧完成人数增加', (tester) async {
    final teacher = await apiLogin(teacherUser);
    final student = await apiLogin(studentUser);
    final title = 'UI闭环作业-${DateTime.now().millisecondsSinceEpoch % 100000}';
    final created = await apiPost(
      '/teacher/homework',
      teacher['access_token'] as String,
      {
        'title': title,
        'subtitle': 'closed-loop',
        'words': [
          {'en': 'cat', 'zh': '猫'},
          {'en': 'dog', 'zh': '狗'},
        ],
        'recipients': [
          {'student_id': student['user_id'], 'modes': ['cards']},
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    final beforeMe = await apiGet('/auth/me', student['access_token'] as String);
    final pointsBefore = beforeMe['points'] as int;

    await loginAsStudent(tester);
    await pumpUntil(tester, find.text(title));
    await tapVisible(tester, find.text(title));
    await pumpUntil(tester, find.text('开始作业'));
    await finishCardsOnlyHomeworkFlow(tester);
    await pumpUntil(tester, find.text('全部单词已过关，可以交作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '交作业'));
    await pumpUntil(tester, find.text('确认交作业'));
    await tester.tap(find.widgetWithText(FilledButton, '再想想'));
    await pumpUntilGone(tester, find.text('确认交作业'));
    expect(find.widgetWithText(FilledButton, '交作业'), findsOneWidget);
    expect(find.text('撤回交作业'), findsNothing);
    expect(find.textContaining('已交作业'), findsNothing);
    expect(
      await recipientDone(teacher['access_token'] as String, hwId, student['user_id'] as int),
      isFalse,
    );
    await tapVisible(tester, find.widgetWithText(FilledButton, '交作业'));
    await pumpUntil(tester, find.text('确认交作业'));
    await tester.tap(find.text('确认交作业'));
    await pumpUntil(tester, find.text('已交作业，+5 积分'));
    expect(find.text('撤回交作业'), findsWidgets);
    await expectHomeworkAward(tester, title, pointsBefore);

    await openTab(tester, '学习');
    await pumpUntil(tester, find.text(title));
    await tapVisible(tester, find.text(title));
    await pumpUntil(tester, find.text('撤回交作业'));
    await tapVisible(tester, find.text('撤回交作业'));
    await pumpUntil(tester, find.text('确认撤回'));
    await tester.tap(find.text('确认撤回'));
    await pumpUntil(tester, find.text('已撤回交作业'));
    await pumpUntil(tester, find.widgetWithText(FilledButton, '交作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '交作业'));
    await pumpUntil(tester, find.text('确认交作业'));
    await tester.tap(find.text('确认交作业'));
    await pumpUntil(tester, find.text('已交作业'));
    expect(find.text('已交作业，+5 积分'), findsNothing);
    await expectHomeworkAward(tester, title, pointsBefore);

    await logoutFromMine(tester);
    final studentAfter = await apiLogin(studentUser);
    final listed = await apiGetJson('/homework', studentAfter['access_token'] as String) as List<dynamic>;
    final mine = listed.cast<Map<String, dynamic>>().firstWhere((row) => row['id'] == hwId);
    expect(mine['done'], isTrue);
    final me = await apiGet('/auth/me', studentAfter['access_token'] as String);
    expect(me['points'], pointsBefore + 5);
    final ledger = await apiGetJson(
      '/points/ledger',
      studentAfter['access_token'] as String,
    );
    final ledgerRows = ledger is Map<String, dynamic>
        ? (ledger['items'] as List<dynamic>? ?? [])
        : ledger as List<dynamic>;
    expect(
      ledgerRows.cast<Map<String, dynamic>>().where(
            (row) => row['title'] == '交作业 · $title' && row['delta'] == 5,
          ).length,
      1,
    );

    await loginAsTeacher(tester);
    await openTeacherHomeworkByTitle(tester, title);
    await pumpUntil(tester, find.text('学生进度'));
    expect(find.text(studentNickname), findsWidgets);
    expect(find.text('已完成'), findsWidgets);
    expect(find.text('未完成'), findsNothing);

    final teacherAfter = await apiLogin(teacherUser);
    final detail = await apiGet(
      '/teacher/homework/$hwId',
      teacherAfter['access_token'] as String,
    );
    final recipients = detail['recipients'] as List<dynamic>;
    expect(
      recipients.cast<Map<String, dynamic>>().any(
        (row) => row['student_id'] == student['user_id'] && row['done'] == true,
      ),
      isTrue,
    );
  });

  testWidgets('选择题作业答错的词再次出现，未全对不能交，全对后能交', (tester) async {
    final account = await apiCreateStudent(nickname: 'UI选择题作业');
    final studentId = account['id'] as int;
    final teacher = await apiLogin(teacherUser);
    final teacherToken = teacher['access_token'] as String;
    final title = 'UI选择题作业-${DateTime.now().millisecondsSinceEpoch % 100000}';
    const words = {'cat': '猫', 'dog': '狗', 'bird': '鸟'};
    final created = await apiPost(
      '/teacher/homework',
      teacherToken,
      {
        'title': title,
        'subtitle': 'choice-only',
        'words': [
          for (final entry in words.entries) {'en': entry.key, 'zh': entry.value},
        ],
        'recipients': [
          {'student_id': studentId, 'modes': ['meaningChoice']},
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;

    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await pumpUntil(tester, find.text(title));
    await tapVisible(tester, find.text(title));
    await pumpUntil(tester, find.text('已掌握 0/3，过关后才能交作业'));

    await tapVisible(tester, find.text('开始作业'));
    await pumpUntil(tester, find.text('过关项目'));
    await pumpUntil(tester, find.widgetWithText(FilledButton, '开始学习'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));

    final wrongEn = await currentChoiceWord(tester, words);
    final wrongZh = words.entries.firstWhere((e) => e.key != wrongEn).value;
    await answerChoice(tester, wrongZh);
    await pumpUntil(tester, find.text('正确答案：$wrongEn · ${words[wrongEn]}'));
    expect(find.text('答对了'), findsNothing);
    await tapNextQuestion(tester);

    final answered = <String>{wrongEn};
    for (var i = 0; i < 2; i++) {
      final en = await currentChoiceWord(tester, words);
      expect(answered.contains(en), isFalse, reason: '第一轮同一个词出了两次：$en');
      answered.add(en);
      await answerChoice(tester, words[en]!);
      await pumpUntil(tester, find.text('答对了'));
      await tapNextQuestion(tester);
    }

    expect(await currentChoiceWord(tester, words), wrongEn);
    expect(find.text('本轮学习完成'), findsNothing);
    await waitTeacherSeesMastered(tester, teacherToken, hwId, studentId, 2);

    await goBack(tester);
    await pumpUntil(tester, find.text('已掌握 2/3，过关后才能交作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '交作业'));
    await pumpUntil(tester, find.text('还有单词未过关（2/3），请先完成作业练习'));
    expect(find.text('确认交作业'), findsNothing);
    expect(await recipientDone(teacherToken, hwId, studentId), isFalse);

    await tapVisible(tester, find.text('开始作业'));
    await pumpUntil(tester, find.widgetWithText(FilledButton, '开始学习'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
    expect(await currentChoiceWord(tester, words), wrongEn);
    await answerChoice(tester, words[wrongEn]!);
    await pumpUntil(tester, find.text('答对了'));
    await tapNextQuestion(tester);
    await pumpUntil(tester, find.text('本轮学习完成'));
    expect(find.text('本轮单词已过关，可以返回交作业'), findsOneWidget);
    await tapVisible(tester, find.text('返回词集'));

    await pumpUntil(tester, find.text('全部单词已过关，可以交作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '交作业'));
    await pumpUntil(tester, find.text('确认交作业'));
    await tester.tap(find.widgetWithText(OutlinedButton, '确认交作业'));
    await pumpUntil(tester, find.text('已交作业，+5 积分'));
    expect(find.text('撤回交作业'), findsWidgets);

    final recipient = await homeworkRecipient(teacherToken, hwId, studentId);
    expect(recipient['done'], isTrue);
    expect(recipient['mastered_count'], 3);
    expect(recipient['mastery_word_count'], 3);
  });

  testWidgets('老师放行跟读：取消后不变，确认后过关 2/2 且学生能交作业', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI放行$stamp');
    final studentId = account['id'] as int;
    final nickname = account['nickname'] as String;
    final teacher = await apiLogin(teacherUser);
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    final title = 'UI放行跟读-$stamp';
    final created = await apiPost(
      '/teacher/homework',
      teacher['access_token'] as String,
      {
        'title': title,
        'subtitle': 'speak-waive',
        'words': [
          {'en': 'cat', 'zh': '猫'},
          {'en': 'dog', 'zh': '狗'},
        ],
        'recipients': [
          {'student_id': studentId, 'modes': ['speak']},
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;

    await loginAsTeacher(tester);
    await openTeacherHomeworkByTitle(tester, title);
    await pumpUntil(tester, find.text('学生进度'));
    final name = find.byWidgetPredicate((w) => w is Text && w.data == nickname);
    await scrollTo(tester, name);
    final card = find.ancestor(of: name, matching: find.byType(CartoonCard)).first;
    Finder inCard(Finder finder) => find.descendant(of: card, matching: finder);
    expect(inCard(find.textContaining('已过关 0/2')), findsOneWidget);
    final waive = inCard(find.text('放行跟读（还剩 2 词）'));
    expect(waive, findsOneWidget);

    await tapVisible(tester, waive);
    await pumpUntil(tester, find.text('确认放行'));
    expect(find.text('放行跟读'), findsOneWidget);
    expect(find.textContaining('确认放行「$nickname」'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '再想想'));
    await pumpUntilGone(tester, find.text('确认放行'));
    expect(find.text('已放行该生未过关的跟读'), findsNothing);
    expect(inCard(find.textContaining('已过关 0/2')), findsOneWidget);
    expect(waive, findsOneWidget);
    final kept = await homeworkRecipient(adminToken, hwId, studentId);
    expect(kept['mastered_count'], 0);
    expect(kept['speak_unpassed_count'], 2);

    await tapVisible(tester, waive);
    await pumpUntil(tester, find.text('确认放行'));
    await tester.tap(find.widgetWithText(OutlinedButton, '确认放行'));
    await pumpUntil(tester, find.text('已放行该生未过关的跟读'));
    await pumpUntil(tester, inCard(find.textContaining('已过关 2/2')));
    expect(inCard(find.textContaining('放行跟读（')), findsNothing);
    final waived = await homeworkRecipient(adminToken, hwId, studentId);
    expect(waived['mastered_count'], 2);
    expect(waived['speak_unpassed_count'], 0);
    expect(waived['done'], isFalse);

    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await pumpUntil(tester, find.text(title));
    await tapVisible(tester, find.text(title));
    await pumpUntil(tester, find.text('全部单词已过关，可以交作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '交作业'));
    await pumpUntil(tester, find.text('确认交作业'));
    await tester.tap(find.widgetWithText(OutlinedButton, '确认交作业'));
    await pumpUntil(tester, find.textContaining('已交作业'));
    expect((await homeworkRecipient(adminToken, hwId, studentId))['done'], isTrue);
  });

  testWidgets('作业跟读连续两次失败后可先练下一个，该词仍未过关、交作业被拦', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI跟读跳过$stamp');
    final studentId = account['id'] as int;
    final teacher = await apiLogin(teacherUser);
    final teacherToken = teacher['access_token'] as String;
    final title = 'UI跟读跳过-$stamp';
    final created = await apiPost(
      '/teacher/homework',
      teacherToken,
      {
        'title': title,
        'subtitle': 'speak-skip',
        'words': [
          {'en': 'cat', 'zh': '猫'},
          {'en': 'dog', 'zh': '狗'},
        ],
        'recipients': [
          {'student_id': studentId, 'modes': ['speak']},
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;

    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await pumpUntil(tester, find.text(title));
    await tapVisible(tester, find.text(title));
    await pumpUntil(tester, find.text('已掌握 0/2，过关后才能交作业'));
    await tapVisible(tester, find.text('开始作业'));
    await pumpUntil(tester, find.widgetWithText(FilledButton, '开始学习'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
    await pumpUntil(tester, find.text('跟读 1/2'));
    expect(find.text('cat'), findsWidgets);

    await failHomeworkSpeakAttempt(tester);
    expect(find.text('跟读 1/2'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '先练下一个'), findsNothing);
    expect(find.widgetWithText(FilledButton, '下一个'), findsNothing);

    await failHomeworkSpeakAttempt(tester);
    final skip = find.widgetWithText(FilledButton, '先练下一个');
    await pumpUntil(tester, skip);
    await tester.tap(skip);
    await tester.pump();
    await pumpUntil(tester, find.text('这个词还没过关，可以稍后再练'));
    await pumpUntil(tester, find.text('跟读 2/2'));
    expect(find.text('dog'), findsWidgets);
    expect(skip, findsNothing);

    await goBack(tester);
    await pumpUntil(tester, find.text('已掌握 0/2，过关后才能交作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '交作业'));
    await pumpUntil(tester, find.text('还有单词未过关（0/2），请先完成作业练习'));
    expect(find.text('确认交作业'), findsNothing);
    final recipient = await homeworkRecipient(teacherToken, hwId, studentId);
    expect(recipient['done'], isFalse);
    expect(recipient['mastered_count'], 0);
    expect(recipient['speak_unpassed_count'], 2);
  });

  testWidgets('学生兑换礼品后积分减少且我的兑换可见', (tester) async {
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final student = await apiLogin(studentUser);
    final giftTitle = 'UI闭环礼品-${DateTime.now().millisecondsSinceEpoch % 100000}';
    final gift = await apiPost(
      '/admin/mall/gifts',
      admin['access_token'] as String,
      {
        'title': giftTitle,
        'cost': 10,
        'stock': 1,
        'enabled': true,
        'description': 'closed-loop',
      },
      expectStatus: 201,
    );
    await apiPost(
      '/admin/points/adjust',
      admin['access_token'] as String,
      {
        'user_id': student['user_id'],
        'delta': 10,
        'title': 'UI闭环兑换垫资',
      },
    );
    final before = await apiGet('/auth/me', student['access_token'] as String);
    final pointsBefore = before['points'] as int;

    await loginAsStudent(tester);
    await openTab(tester, '我的');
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
    await tester.tap(find.widgetWithText(OutlinedButton, '确认兑换'));
    await pumpUntil(tester, find.text('待发放'));
    expect(find.text(giftTitle), findsWidgets);
    expect(find.text('我的兑换'), findsWidgets);

    await goBack(tester);
    await pumpUntil(tester, find.text('积分商城'));
    await tester.enterText(find.byType(TextField), giftTitle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    tester.testTextInput.hide();
    await tester.pump();
    final againCard = find.ancestor(
      of: find.text(giftTitle),
      matching: find.byType(CartoonCard),
    );
    await pumpUntil(tester, againCard);
    await tester.tap(againCard.hitTestable().first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntil(tester, find.text('立即兑换'));
    await tester.tap(find.text('立即兑换'));
    await pumpUntil(tester, find.text('确认兑换'));
    await tester.tap(find.widgetWithText(OutlinedButton, '确认兑换'));
    await pumpUntil(tester, find.text('库存不足'));
    expect(find.text('库存不足'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded).hitTestable().last);
    await tester.pump();
    await tapVisible(tester, find.textContaining('我的兑换'));
    await pumpUntil(tester, find.text('待发放'));
    final pendingCard = find.ancestor(
      of: find.text(giftTitle),
      matching: find.byType(CartoonCard),
    );
    expect(
      find.descendant(of: pendingCard, matching: find.text('待发放')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: pendingCard, matching: find.text('已发放')),
      findsNothing,
    );

    await logoutFromMine(tester);
    final studentAfter = await apiLogin(studentUser);
    final after = await apiGet('/auth/me', studentAfter['access_token'] as String);
    expect(after['points'], pointsBefore - 10);
    final orders = await apiGet('/mall/orders', studentAfter['access_token'] as String);
    final items = orders['items'] as List<dynamic>;
    final matched = items
        .cast<Map<String, dynamic>>()
        .where((row) => row['gift_title'] == giftTitle)
        .toList();
    expect(matched, hasLength(1));
    expect(matched.single['status'], 'pending');
    await apiPost(
      '/admin/mall/orders/${matched.single['id']}/verify',
      admin['access_token'] as String,
      {},
    );

    await loginAsStudent(tester);
    await openTab(tester, '我的');
    await tester.tap(find.text('去兑换'));
    await pumpUntil(tester, find.text('积分商城'));
    await tapVisible(tester, find.textContaining('我的兑换'));
    await pumpUntil(tester, find.text('已发放'));
    final issuedCard = find.ancestor(
      of: find.text(giftTitle),
      matching: find.byType(CartoonCard),
    );
    expect(
      find.descendant(of: issuedCard, matching: find.text('已发放')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: issuedCard, matching: find.text('待发放')),
      findsNothing,
    );
    expect(gift['id'], isNotNull);
  });

  testWidgets('老师布置作业后学生首页能看到', (tester) async {
    final title = 'UI老师布置-${DateTime.now().millisecondsSinceEpoch % 100000}';
    await loginAsTeacher(tester);
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, find.text('布置作业'));
    await pumpUntil(tester, find.text('点此选择词集'));
    await tapVisible(tester, find.text('点此选择词集'));
    await pumpUntil(tester, find.text('搜索书名或单元'));
    await tester.enterText(find.byType(TextField).last, seedTeacherWordSet);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tapVisible(tester, find.widgetWithText(ListTile, seedTeacherWordSet));
    await pumpUntil(tester, find.text('作业标题（可选）'));
    await tester.enterText(find.byType(TextField).first, title);
    await tester.pump();
    await pumpUntil(tester, find.textContaining(studentNickname));
    await tapVisible(tester, find.textContaining(studentNickname));
    await tester.pump(const Duration(milliseconds: 200));
    await tapVisible(tester, find.widgetWithText(FilledButton, '布置作业'));
    await pumpUntil(tester, find.textContaining('已布置'));
    expect(find.textContaining(title), findsWidgets);

    await logoutFromMine(tester);
    await loginAsStudent(tester);
    await pumpUntil(tester, find.text(title));
    await logoutFromMine(tester);

    final student = await apiLogin(studentUser);
    final listed = await apiGetJson('/homework', student['access_token'] as String) as List<dynamic>;
    expect(
      listed.cast<Map<String, dynamic>>().any((row) => row['title'] == title && row['done'] == false),
      isTrue,
    );
  });

  testWidgets('老师发放积分后学生余额和流水同步', (tester) async {
    final student = await apiLogin(studentUser);
    final before = await apiGet('/auth/me', student['access_token'] as String);
    final pointsBefore = before['points'] as int;
    final reason = 'UI闭环调分-${DateTime.now().millisecondsSinceEpoch % 100000}';

    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await searchRoster(tester, studentNickname);
    await tapAdjustPointsForStudent(tester, studentNickname);
    await pumpUntil(tester, find.textContaining('发积分'));
    final dialogFields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogFields.at(0), '3');
    await tester.enterText(dialogFields.at(1), reason);
    await tapVisible(tester, find.widgetWithText(OutlinedButton, '确认发放'));
    await pumpUntil(tester, find.text('积分已调整'));

    await logoutFromMine(tester);
    final studentAfter = await apiLogin(studentUser);
    final afterTeacher = await apiGet('/auth/me', studentAfter['access_token'] as String);
    expect(afterTeacher['points'], pointsBefore + 3);

    await loginAsStudent(tester);
    await openTab(tester, '我的');
    await pumpUntil(tester, find.text('${pointsBefore + 3} 积分'));
    await openMineMenu(tester, '积分明细');
    await pumpUntil(tester, find.text(reason));
    expect(find.text('+3'), findsWidgets);
  });

  testWidgets('学生 Matchy 开局完成配对并看到结算', (tester) async {
    final lexicon = await apiWordLexicon();
    await loginAsStudent(tester);
    await openTab(tester, '游戏');
    await pumpUntil(tester, find.text('Matchy 对对碰'));
    await tapVisible(tester, find.text('Matchy 对对碰'));
    await pumpUntil(tester, find.text('去组队'));
    await pickPlayableGameWordSet(tester);
    await tapVisible(tester, find.text('去组队'));
    await pumpUntil(tester, find.text('开始游戏'));
    await tapVisible(tester, find.text('开始游戏'));
    await pumpUntil(tester, find.text('Matchy'));
    expect(find.textContaining('鲁科版七上'), findsWidgets);
    // 开局后 room.start 可能按服务端 seed 重洗牌，等牌面稳定再配对。
    await tester.pump(const Duration(seconds: 3));
    tester.takeException();
    await pumpUntilHit(tester, find.byType(GestureDetector));

    Finder cardText(String text) => find.descendant(
          of: find.byType(AnimatedScale),
          matching: find.text(text),
        );

    final used = <String>{};
    for (var i = 0; i < 6; i++) {
      String? en;
      String? zh;
      for (final entry in lexicon.entries) {
        if (used.contains(entry.key)) continue;
        if (hasFinder(cardText(entry.key).hitTestable()) &&
            hasFinder(cardText(entry.value).hitTestable())) {
          en = entry.key;
          zh = entry.value;
          break;
        }
      }
      if (en == null || zh == null) {
        fail('Matchy 找不到可配对卡片。当前可见文字: ${visibleTexts()}');
      }
      used.add(en);
      await pumpUntilHit(tester, cardText(en));
      await tester.tap(cardText(en).hitTestable().first);
      var selected = false;
      for (var wait = 0; wait < 10; wait++) {
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();
        selected = tester
            .widgetList<AnimatedScale>(find.byType(AnimatedScale))
            .any((w) => w.scale > 1.01);
        if (selected) break;
      }
      if (!selected) {
        fail('Matchy 点「$en」后卡片未选中。当前可见文字: ${visibleTexts()}');
      }
      await pumpUntilHit(tester, cardText(zh));
      await tester.tap(cardText(zh).hitTestable().first);
      await tester.pump();
      tester.takeException();
      var matched = false;
      for (var wait = 0; wait < 12; wait++) {
        await tester.pump(const Duration(milliseconds: 120));
        tester.takeException();
        if (!hasFinder(cardText(en).hitTestable()) &&
            !hasFinder(cardText(zh).hitTestable())) {
          matched = true;
          break;
        }
      }
      if (!matched) {
        fail('Matchy 配对「$en / $zh」后卡片仍可点。当前可见文字: ${visibleTexts()}');
      }
    }

    await pumpUntil(tester, find.text('配对完成'));
    expect(find.textContaining('用时'), findsWidgets);
    await tester.tap(find.text('返回'));
    await pumpUntilAny(tester, [
      find.text('开始游戏'),
      find.text('Matchy 对对碰'),
    ]);
  });

  testWidgets(
    '学生星词突击开局后等到时间到并看到分数',
    (tester) async {
      final blastBook = await ensureBlastWordListBook();
      await loginAsStudent(tester);
      await openTab(tester, '游戏');
      await pumpUntil(tester, find.text('星词突击'));
      await tapVisible(tester, find.text('星词突击'));
      await pumpUntil(tester, find.text('去组队'));
      await pickPlayableGameWordSet(
        tester,
        search: blastBook,
        tileTitle: '基础词汇',
      );
      await tapVisible(tester, find.text('去组队'));
      await pumpUntil(tester, find.text('开始游戏'));
      await tapVisible(tester, find.text('开始游戏'));
      await pumpUntil(tester, find.text('开始'));
      await pumpUntilGone(
        tester,
        find.text('准备…'),
        timeout: const Duration(seconds: 8),
      );
      expect(find.text('准备…'), findsNothing);
      final lexicon = await apiWordLexicon();
      String? correctEn;
      for (var wait = 0; wait < 40 && correctEn == null; wait++) {
        await pumpCycle(tester);
        String? promptZh;
        for (final zh in lexicon.values.toSet()) {
          if (hasFinder(find.text(zh))) {
            promptZh = zh;
            break;
          }
        }
        if (promptZh == null) continue;
        for (final entry in lexicon.entries) {
          if (entry.value == promptZh &&
              hasFinder(find.text(entry.key).hitTestable())) {
            correctEn = entry.key;
            break;
          }
        }
      }
      if (correctEn == null) {
        fail('星词突击开局后找不到可射击的正确英文。当前可见文字: ${visibleTexts()}');
      }
      await tester.tap(find.text(correctEn).hitTestable().first);
      await pumpUntil(
        tester,
        find.textContaining('积分 5'),
        timeout: const Duration(seconds: 8),
      );
      expect(find.textContaining('积分 5'), findsWidgets);
      await pumpUntil(
        tester,
        find.text('时间到'),
        timeout: const Duration(seconds: 80),
      );
      expect(find.textContaining('分 · 打对'), findsOneWidget);
      expect(find.textContaining('打对 1'), findsWidgets);
      expect(find.textContaining('打错'), findsWidgets);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

Future<Map<String, dynamic>> homeworkRecipient(
  String teacherToken,
  int hwId,
  int studentId,
) async {
  final detail = await apiGet('/teacher/homework/$hwId', teacherToken);
  return (detail['recipients'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((row) => row['student_id'] == studentId);
}

const _speakFailureToasts = [
  '无法开始录音',
  '请先允许麦克风权限',
  '录音失败，请重试',
  '录音文件不存在',
  '录音太短，请再说一次',
  '评测失败，请重试',
];

/// 测试里没有麦克风，录音或评测必然失败；有的环境在开始时失败，有的在结束录音后失败。
Future<void> failHomeworkSpeakAttempt(WidgetTester tester) async {
  final failure = [for (final text in _speakFailureToasts) find.text(text)];
  for (final finder in failure) {
    await pumpUntilGone(tester, finder, timeout: const Duration(seconds: 5));
  }
  final start = find.widgetWithText(FilledButton, '开始跟读');
  await pumpUntilHit(tester, start);
  await tester.tap(start.hitTestable().first);
  await tester.pump();
  final stop = find.widgetWithText(FilledButton, '结束录音');
  await pumpUntilAny(tester, [stop, ...failure]);
  if (hasFinder(stop)) {
    await tester.tap(stop.hitTestable().first);
    await tester.pump();
    await pumpUntilAny(tester, failure);
  }
  await pumpUntilGone(tester, find.text('正在评分…'));
  expect(find.byType(SpeakScorePanel), findsNothing);
}

Future<bool> recipientDone(String teacherToken, int hwId, int studentId) async {
  final row = await homeworkRecipient(teacherToken, hwId, studentId);
  return row['done'] == true;
}

Future<void> waitTeacherSeesMastered(
  WidgetTester tester,
  String teacherToken,
  int hwId,
  int studentId,
  int expected,
) async {
  var seen = -1;
  for (var i = 0; i < 40; i++) {
    final row = await homeworkRecipient(teacherToken, hwId, studentId);
    seen = row['mastered_count'] as int;
    if (seen == expected) return;
    await pumpCycle(tester);
  }
  fail('老师侧过关数应为 $expected，实际 $seen');
}

Future<String> currentChoiceWord(
  WidgetTester tester,
  Map<String, String> words,
) async {
  for (var i = 0; i < 80; i++) {
    for (final en in words.keys) {
      if (hasFinder(find.text(en).hitTestable())) return en;
    }
    await pumpCycle(tester);
  }
  fail('作业选择题没有出现词表里的单词。当前可见文字: ${visibleTexts()}');
}

Future<void> answerChoice(WidgetTester tester, String zh) async {
  final option = find.widgetWithText(OutlinedButton, zh).hitTestable();
  await pumpUntil(tester, option);
  await tester.tap(option.first);
  await tester.pump();
}

Future<void> tapNextQuestion(WidgetTester tester) async {
  final next = find.widgetWithText(FilledButton, '下一题').hitTestable();
  final finish = find.widgetWithText(FilledButton, '完成本轮').hitTestable();
  await pumpUntilAny(tester, [next, finish]);
  await tester.tap(hasFinder(next) ? next.first : finish.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> expectHomeworkAward(
  WidgetTester tester,
  String title,
  int pointsBefore,
) async {
  await backUntil(tester, find.text('我的'));
  await openTab(tester, '我的');
  await pumpUntil(tester, find.text('${pointsBefore + 5} 积分'));
  await openMineMenu(tester, '积分明细');
  final ledgerTitle = '交作业 · $title';
  final ledgerLine = find.byWidgetPredicate(
    (widget) => widget is Text && widget.data == ledgerTitle,
  );
  await tester.enterText(find.byType(TextField).last, ledgerTitle);
  await tester.pump();
  await pumpUntil(tester, ledgerLine);
  await pumpUntilGone(tester, find.text(seedLedgerReward));
  expect(ledgerLine, findsOneWidget);
  expect(find.text('+5'), findsOneWidget);
  await goBack(tester);
  await pumpUntil(tester, find.text('${pointsBefore + 5} 积分'));
}
