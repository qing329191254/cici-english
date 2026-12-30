import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('老师登录后作业页展示种子作业', (tester) async {
    await loginAsTeacher(tester);
    expect(find.text('作业'), findsWidgets);
    expect(find.text('点评'), findsWidgets);
    expect(find.text('用户'), findsWidgets);
    expect(find.text('我的'), findsWidgets);
    expect(find.text('布置'), findsOneWidget);
    expect(find.textContaining('进行中'), findsWidgets);
    expect(find.textContaining('已完成'), findsWidgets);
    expect(find.textContaining('待点评'), findsWidgets);
    await expectTeacherHomeworkTitle(tester, seedHomeworkTitle);
    await expectTeacherHomeworkTitle(tester, seedHomeworkTitle2);

    await tester.tap(find.textContaining('已完成 ').hitTestable().last);
    await pumpUntil(tester, find.text('已完成批次'));
    await tester.tap(find.textContaining('进行中 ').hitTestable().last);
    await pumpUntil(tester, find.text('进行中批次'));
  });

  testWidgets('老师可打开布置作业并选择词集、学生和练习模式', (tester) async {
    await loginAsTeacher(tester);
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, find.text('布置作业'));
    expect(find.text('选择词集'), findsOneWidget);
    expect(find.text('选择学生'), findsOneWidget);
    await pumpUntil(tester, find.text('全选'));
    await pumpUntil(tester, find.text('清空'));
    await pumpUntil(tester, find.text('点此选择词集'));
    // 学生多时「练习模式」在屏幕外，懒加载列表需要先滚过去。
    await scrollTo(tester, find.text('练习模式'));
    expect(find.text('练习模式'), findsOneWidget);
    await scrollTo(tester, find.text('选择词集'));
    await tapVisible(tester, find.text('点此选择词集'));
    await pumpUntil(tester, find.text('搜索书名或单元'));
    await tester.enterText(find.byType(TextField).last, seedTeacherWordSet);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tapVisible(tester, find.widgetWithText(ListTile, seedTeacherWordSet));
    await pumpUntilGone(tester, find.text('发词集即布置作业'));
    expect(find.text('点此选择词集'), findsNothing);
    expect(find.text(seedTeacherWordSet), findsWidgets);
    expect(find.textContaining('我的 ·'), findsOneWidget);
    await pumpUntil(tester, find.textContaining(studentNickname));
    await tapVisible(tester, find.text('全选'));
    await tester.pump(const Duration(milliseconds: 200));
    await tapVisible(tester, find.text('清空'));
    await tester.pump();
    expect(find.text('请至少选择一名学生'), findsOneWidget);
    expect(find.textContaining('已布置'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '请至少选择一名学生'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('请至少选择一名学生'), findsOneWidget);
    expect(find.textContaining('已布置'), findsNothing);
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  });

  testWidgets('老师可打开作业详情和学生进度', (tester) async {
    await loginAsTeacher(tester);
    final title = visibleSeedHomework();
    await tapVisible(tester, find.textContaining('词 ·'));
    await pumpUntil(tester, find.text('学生进度'));
    await pumpUntil(tester, find.text(title));
    expect(find.text(title), findsWidgets);
    expect(find.text('学生进度'), findsWidgets);
    expect(find.text('完成率'), findsWidgets);
    expect(find.text(studentNickname), findsWidgets);
    expect(find.textContaining('已过关'), findsWidgets);
    expect(find.textContaining('全部模式'), findsWidgets);
    await tester.tap(find.byTooltip('删除'));
    await pumpUntil(tester, find.text('删除作业'));
    expect(find.textContaining('删除后不可恢复'), findsOneWidget);
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('删除作业'));
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  });

  testWidgets('老师可打开点评待办和历史', (tester) async {
    final teacher = await apiLogin(teacherUser);
    final student = await apiLogin(studentUser);
    final homeworkId = await findHomeworkId(
      teacher['access_token'] as String,
      seedHomeworkTitle,
    );
    await apiUploadSpeak(
      token: student['access_token'] as String,
      homeworkId: homeworkId,
      word: 'music',
      wordZh: '音乐',
      aiScore: 80,
    );

    await loginAsTeacher(tester);

    await openTab(tester, '点评');
    await pumpUntil(tester, find.text('按作业批次点评'));
    expect(find.textContaining('待办'), findsWidgets);
    expect(find.textContaining('待听录音'), findsWidgets);
    if (!hasFinder(find.text(seedHomeworkTitle))) {
      if (hasFinder(find.text('查看更多待办'))) {
        await tapVisible(tester, find.text('查看更多待办'));
      } else if (hasFinder(find.text('查看全部待办'))) {
        await tapVisible(tester, find.text('查看全部待办'));
      }
    }
    await pumpUntil(tester, find.text(seedHomeworkTitle));
    await tapVisible(tester, find.text(seedHomeworkTitle));
    await pumpUntil(tester, find.text('本批待办'));
    if (!hasFinder(find.text(studentNickname)) &&
        hasFinder(find.text('含进行中的零散录音'))) {
      await tapVisible(tester, find.text('含进行中的零散录音'));
    }
    await pumpUntil(tester, find.text(studentNickname));
    expect(find.text(seedHomeworkTitle), findsWidgets);
    expect(find.text(studentNickname), findsWidgets);
    expect(find.text('本批待办'), findsOneWidget);
    await goBack(tester);
    await pumpUntil(tester, find.text('按作业批次点评'));
    expect(find.textContaining('历史'), findsWidgets, reason: '点评页没有历史入口');
    await tapVisible(tester, find.textContaining('历史').first);
    await pumpUntil(tester, find.text('历史批次'));
    await scrollTo(tester, find.text(seedHomeworkTitle));
    expect(find.text(seedHomeworkTitle), findsWidgets);
    expect(
      hasFinder(find.textContaining('待评')) || hasFinder(find.text('已完成')),
      isTrue,
      reason: '历史批次没有待评或已完成',
    );
    await tapVisible(tester, find.text(seedHomeworkTitle));
    await pumpUntil(tester, find.text(studentNickname));
    await tapVisible(tester, find.text(studentNickname));
    await pumpUntil(tester, find.textContaining('music'));
    await tapVisible(tester, find.textContaining('music'));
    await pumpUntil(tester, find.text('music'));
    expect(find.text('music'), findsWidgets);
    expect(
      hasFinder(find.text('待点评')) || hasFinder(find.text('已点评')),
      isTrue,
    );
    await goBack(tester);
    await goBack(tester);
    await goBack(tester);
    await pumpUntil(tester, find.text('历史批次'));
  });

  testWidgets('老师可打开用户名册并筛选', (tester) async {
    final prefix = '筛选${DateTime.now().millisecondsSinceEpoch % 1000000}';
    final idle = await apiCreateStudent(nickname: '$prefix甲');
    final offline = await apiCreateStudent(nickname: '$prefix乙');
    final idleName = idle['nickname'] as String;
    final offlineName = offline['nickname'] as String;
    final idleLogin = await apiLogin(idle['username'] as String);

    await loginAsTeacher(tester);
    await apiHeartbeatIdle(idleLogin['access_token'] as String);
    await openTab(tester, '用户');
    await searchRoster(tester, studentNickname);
    expect(find.textContaining('全员'), findsWidgets);
    expect(find.text('全部'), findsWidgets);
    expect(find.text('空闲'), findsWidgets);
    expect(find.text('离线'), findsWidgets);
    expect(find.text('全选学生'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '没有这个人xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await pumpUntil(tester, find.text('没有找到同学'));
    expect(find.text(studentNickname), findsNothing);

    await tester.enterText(find.byType(TextField).last, studentNickname);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await pumpUntil(tester, find.text(studentNickname));
    await tester.enterText(find.byType(TextField).last, prefix);
    await pumpUntil(tester, rosterName(idleName));
    await pumpUntil(tester, rosterName(offlineName));
    expect(find.text('共 2 人'), findsOneWidget);
    expect(find.textContaining('空闲 · '), findsOneWidget);
    expect(find.textContaining('离线 · '), findsOneWidget);

    // 顶部统计栏也写着「离线」「空闲」，只点可点击的筛选标签。
    Finder filterChip(String label) => find.descendant(
          of: find.byType(InkWell),
          matching: find.text(label),
        );

    await tapVisible(tester, filterChip('离线'));
    await pumpUntil(tester, find.text('共 1 人'));
    expect(rosterName(offlineName), findsOneWidget);
    expect(rosterName(idleName), findsNothing);
    expect(find.textContaining('离线 · '), findsOneWidget);

    await tapVisible(tester, filterChip('空闲'));
    await pumpUntil(tester, rosterName(idleName));
    expect(find.text('共 1 人'), findsOneWidget);
    expect(rosterName(offlineName), findsNothing);
    expect(find.textContaining('空闲 · '), findsOneWidget);

    await tapVisible(tester, filterChip('全部'));
    await pumpUntil(tester, find.text('共 2 人'));
    expect(rosterName(idleName), findsOneWidget);
    expect(rosterName(offlineName), findsOneWidget);
    await searchRoster(tester, studentNickname);

    await tester.tap(find.byTooltip('新建分组'));
    await pumpUntil(tester, find.text('新建分组'));
    await tester.tap(find.text('取消'));
    await pumpUntilGone(tester, find.text('新建分组'));

    await tapAdjustPointsForStudent(tester, studentNickname);
    await pumpUntil(tester, find.textContaining('发积分'));
    expect(find.text('确认发放'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await pumpUntilGone(tester, find.text('确认发放'));

    await tapVisible(tester, find.text('全选学生'));
    await pumpUntil(tester, find.textContaining('已选'));
    expect(find.text('布置作业'), findsWidgets);
    await tapVisible(tester, find.text('布置作业'));
    await pumpUntil(tester, find.text('布置作业'));
    expect(find.text('选择词集'), findsOneWidget);
    await goBack(tester);
    await pumpUntil(tester, find.text('全选学生'));
    if (hasFinder(find.text('取消选择'))) {
      await tapVisible(tester, find.text('取消选择'));
      await pumpUntilGone(tester, find.text('取消选择'));
    }
  });

  testWidgets('老师我的页菜单都能打开', (tester) async {
    await loginAsTeacher(tester);
    await openTab(tester, '我的');
    await pumpUntil(tester, find.text(teacherNickname));
    expect(find.text('老师'), findsWidgets);

    await openMineMenu(tester, '词集管理');
    await pumpUntil(tester, find.text(seedTeacherWordSet));
    expect(find.text('新建词集'), findsOneWidget);
    await tapVisible(tester, find.text('新建词集'));
    await pumpUntil(tester, find.text('新建词集'));
    expect(find.text('词集名称'), findsOneWidget);
    expect(find.text('确定'), findsOneWidget);
    expect(find.text('取消'), findsNothing);
    await dismissModal(tester);
    await pumpUntilGone(tester, find.text('词集名称'));

    final setName = 'UI词${DateTime.now().millisecondsSinceEpoch % 100000}';
    final renamed = '$setName改';
    await tapVisible(tester, find.text('新建词集'));
    await pumpUntil(tester, find.text('词集名称'));
    await tester.enterText(find.byType(TextField).last, setName);
    await tapVisible(tester, find.widgetWithText(FilledButton, '确定'));
    await pumpUntil(tester, find.text('选择单词'));
    await tester.enterText(find.byType(TextField).last, 'music');
    await tester.pump();
    await pumpUntil(tester, find.text('music'));
    tester.testTextInput.hide();
    await tester.pump();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'music'));
    await tester.pump();
    await pumpUntil(tester, find.text('添加 1 个词'));
    await tapVisible(tester, find.text('添加 1 个词'));
    await pumpUntil(tester, find.text('加词'));
    expect(find.text(setName), findsWidgets);
    expect(find.text('music'), findsWidgets);

    await tapVisible(tester, find.text('加词'));
    await pumpUntil(tester, find.text('选择单词'));
    await tester.enterText(find.byType(TextField).last, 'apple');
    await tester.pump();
    await pumpUntil(tester, find.text('apple'));
    tester.testTextInput.hide();
    await tester.pump();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'apple'));
    await tester.pump();
    await pumpUntil(tester, find.text('添加 1 个词'));
    await tapVisible(tester, find.text('添加 1 个词'));
    // 搜索面板里本来就有 apple，必须先等面板关闭，否则会在列表刷新前就往下断言（CI 上更慢，会偶发）
    await pumpUntilGone(tester, find.text('选择单词'));
    await pumpUntil(tester, find.text('apple'));
    expect(find.text('music'), findsWidgets);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await pumpUntil(tester, find.text('重命名'));
    await tester.tap(find.text('重命名'));
    await pumpUntil(tester, find.text('修改词集名称'));
    await tester.enterText(find.byType(TextField).last, renamed);
    await tapVisible(tester, find.widgetWithText(FilledButton, '确定'));
    await pumpUntilGone(tester, find.text('修改词集名称'));
    expect(find.text(renamed), findsWidgets);
    expect(find.text(setName), findsNothing);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await pumpUntil(tester, find.text('删除词集'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.ancestor(
        of: find.text('删除词集'),
        matching: find.byType(PopupMenuItem<String>),
      ),
    );
    await pumpUntil(tester, find.textContaining('确定删除'));
    await tester.tap(find.widgetWithText(FilledButton, '删除').hitTestable());
    await pumpUntilGone(tester, find.textContaining('确定删除'));
    await pumpUntilGone(tester, find.text(renamed));
    await pumpUntil(tester, find.text('新建词集'));
    expect(find.text(renamed), findsNothing);
    expect(find.text(seedTeacherWordSet), findsWidgets);
    await goBack(tester);
    await pumpUntil(tester, find.text('词集管理'));

    await openMineMenu(tester, '积分记录');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('学生手机号'), findsOneWidget);
    expect(find.text('搜索学生或事由'), findsOneWidget);
    final pointFields = find.byType(TextField);
    await tester.enterText(pointFields.at(0), studentUser);
    await tester.enterText(pointFields.at(1), '-1000000');
    await tester.enterText(pointFields.at(2), 'UI扣到负数');
    await tester.tap(find.widgetWithText(FilledButton, '提交'));
    await pumpUntil(tester, find.text('积分不足'));
    expect(find.text('积分已调整'), findsNothing);
    await tester.enterText(find.byType(TextField).last, '没有这条记录xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntil(tester, find.text('没有匹配的调整记录'));
    expect(find.text('没有匹配的调整记录'), findsOneWidget);
    await goBack(tester);
    await pumpUntil(tester, find.text('词集管理'));

    final feedback = '老师界面反馈${DateTime.now().millisecondsSinceEpoch % 100000}';
    await openMineMenu(tester, '意见反馈');
    await pumpUntil(tester, find.text('提交反馈'));
    await expectEmptyFeedbackRejected(tester);
    await tester.enterText(find.byType(TextField), feedback);
    await tester.tap(find.text('提交反馈'));
    await pumpUntil(tester, find.text('已提交，谢谢反馈'));
    await expectAdminFeedbackContains(content: feedback, username: teacherUser);
    await goBack(tester);
    await pumpUntil(tester, find.text('词集管理'));

    await openMineMenu(tester, '设置');
    expect(find.text('修改密码'), findsOneWidget);
    expect(find.text('游戏声音'), findsNothing);
    expect(find.text('用户协议'), findsOneWidget);
    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text('清理缓存'), findsOneWidget);
    expect(find.text('注销账号'), findsOneWidget);
    await tapVisible(tester, find.text('修改密码'));
    await pumpUntil(tester, find.text('原密码'));
    await tester.tap(find.text('取消'));
    await pumpUntilGone(tester, find.text('原密码'));

    await tapVisible(tester, find.text('用户协议'));
    await expectLegalDocument(tester, '用户协议', legalAgreementSnippet);
    await goBack(tester);
    await pumpUntilHit(tester, find.text('修改密码'));

    await tapVisible(tester, find.text('隐私政策'));
    await expectLegalDocument(tester, '隐私政策', legalPrivacySnippet);
    await goBack(tester);
    await pumpUntilHit(tester, find.text('修改密码'));

    await tapVisible(tester, find.text('清理缓存'));
    await pumpUntil(tester, find.text('确认清理'));
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('确认清理'));
    await tapVisible(tester, find.text('清理缓存'));
    await pumpUntil(tester, find.text('确认清理'));
    await tester.tap(find.widgetWithText(OutlinedButton, '确认清理'));
    await pumpUntil(tester, find.text('缓存与最近练习已清理'));

    await tapVisible(tester, find.text('注销账号'));
    await pumpUntil(tester, find.text('确认注销'));
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('确认注销'));

    await goBack(tester);
    await pumpUntil(tester, find.text('词集管理'));
  });

  testWidgets('老师退出登录回到登录页', (tester) async {
    await loginAsTeacher(tester);
    await logoutFromMine(tester);
    expect(find.text('开始学习'), findsOneWidget);
  });
}

Future<void> expectTeacherHomeworkTitle(WidgetTester tester, String title) async {
  final tile = find.text(title);
  if (tile.evaluate().isNotEmpty) {
    await scrollTo(tester, tile);
    expect(tile, findsWidgets);
    return;
  }
  final openAll = find.textContaining('查看');
  expect(openAll, findsWidgets, reason: '作业页没有「$title」，也没有完整列表入口');
  await scrollTo(tester, openAll.first);
  await tapVisible(tester, openAll.first);
  await pumpUntil(tester, find.text('搜索作业标题'));
  await tester.enterText(find.byType(TextField).last, title);
  await tester.pump();
  await pumpUntil(tester, find.text(title));
  expect(find.text(title), findsWidgets);
  await goBack(tester);
  await pumpUntil(tester, find.text('布置'));
}

Future<int> findHomeworkId(String token, String title) async {
  final query = Uri.encodeQueryComponent(title);
  for (final status in ['active', 'done']) {
    final listed = await apiGetJson(
      '/teacher/homework?status=$status&q=$query',
      token,
    ) as Map<String, dynamic>;
    final items = (listed['items'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    for (final row in items) {
      if (row['title'] == title) return (row['id'] as num).toInt();
    }
  }
  fail('隔离库没有作业「$title」');
}
