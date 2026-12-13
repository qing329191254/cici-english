import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('学生登录后学习首页展示真实作业和教材', (tester) async {
    await loginAsStudent(tester);
    expect(find.text('学习'), findsWidgets);
    expect(find.text('对话'), findsWidgets);
    expect(find.text('游戏'), findsWidgets);
    expect(find.text('我的'), findsWidgets);
    expect(find.text('老师作业'), findsOneWidget);
    expect(find.text('课本 / 词库'), findsOneWidget);
    expect(find.text('我的 / 薄弱词'), findsOneWidget);
    expect(
      hasFinder(find.text(seedHomeworkTitle)) ||
          hasFinder(find.text(seedHomeworkTitle2)),
      isTrue,
    );
    expect(find.textContaining(seedBookTitle), findsWidgets);
    expect(find.text('薄弱词本'), findsOneWidget);
    expect(find.text('收藏词本'), findsOneWidget);
    expect(find.text('更多'), findsWidgets);
  });

  testWidgets('学生可打开作业词集并走完学习模式', (tester) async {
    await loginAsStudent(tester);
    await openSeedHomeworkHub(tester);
    expect(find.text('开始学习'), findsWidgets);
    expect(find.text('只看卡片'), findsOneWidget);
    expect(find.text('跟读测评'), findsOneWidget);

    await scrollTo(tester, find.text('复习模式'));
    expect(find.text('复习模式'), findsOneWidget);
    expect(find.text('解释选择'), findsOneWidget);
    expect(find.text('中文选义'), findsOneWidget);
    expect(find.text('拼写练习'), findsOneWidget);
    expect(find.text('听音辨意'), findsOneWidget);
    expect(find.text('例句填空'), findsOneWidget);

    await scrollTo(tester, find.text('交作业'));
    expect(find.text('交作业'), findsOneWidget);
    await tapVisible(tester, find.text('交作业'));
    await pumpUntil(tester, find.text('确认交作业'));
    expect(find.textContaining('交了仍可继续练习'), findsOneWidget);
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('确认交作业'));

    await scrollTo(tester, find.text('跟读测评'));
    await tapVisible(tester, find.text('跟读测评'));
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '跟读测评');
    expect(
      hasFinder(find.text('听示范后跟读')) || hasFinder(find.textContaining('/')),
      isTrue,
    );
    await goBack(tester);
    await pumpUntil(tester, find.text('跟读测评'));

    await scrollTo(tester, find.text('解释选择'));
    await tapVisible(tester, find.text('解释选择'));
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '解释选择');
    await goBack(tester);
    await pumpUntil(tester, find.text('解释选择'));

    await scrollTo(tester, find.text('只看卡片'));
    await tapVisible(tester, find.text('只看卡片'));
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '卡片学习');
    expect(find.text('不认识'), findsWidgets);
    expect(find.text('模糊'), findsWidgets);
    expect(find.text('认识'), findsWidgets);
    expect(find.text('标已掌握'), findsOneWidget);
    await tester.tap(find.text('认识').hitTestable().last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    if (hasFinder(find.text('返回词集'))) {
      await tester.tap(find.text('返回词集'));
    } else {
      await goBack(tester);
    }
    await pumpUntil(tester, find.text('只看卡片'));
    await goBack(tester);
    await pumpUntil(tester, find.text('老师作业'));
  });

  testWidgets('学生可打开全部复习模式并看到内容预览', (tester) async {
    await loginAsStudent(tester);
    await openSeedHomeworkHub(tester);
    await scrollTo(tester, find.text('内容预览'));
    expect(find.text('内容预览'), findsOneWidget);
    await tester.drag(currentScrollable(), const Offset(0, -240));
    await tester.pump();
    await pumpUntilAny(tester, [
      find.textContaining('music'),
      find.textContaining('orange'),
      find.textContaining('apple'),
      find.textContaining('happy'),
      find.textContaining('friend'),
    ]);

    for (final mode in ['中文选义', '拼写练习', '听音辨意', '例句填空']) {
      await scrollTo(tester, find.text(mode));
      await tapVisible(tester, find.text(mode));
      await tester.pump(const Duration(milliseconds: 500));
      expectPluginSafePage(tester, mode);
      await goBack(tester);
      await pumpUntil(tester, find.text(mode));
    }
    await goBack(tester);
    await pumpUntil(tester, find.text('老师作业'));
  });

  testWidgets('学生可打开更多作业、教材目录、单元学习和收藏词本', (tester) async {
    await loginAsStudent(tester);

    final more = find.text('更多');
    expect(more, findsWidgets);
    await tapVisible(tester, more.first);
    await pumpUntil(tester, find.text('搜索词集名称'));
    expect(find.text('全部'), findsWidgets);
    expect(find.text('学习中'), findsWidgets);
    expect(find.text('已完成'), findsWidgets);
    expect(
      hasFinder(find.text(seedHomeworkTitle)) ||
          hasFinder(find.text(seedHomeworkTitle2)),
      isTrue,
    );
    await tester.enterText(find.byType(TextField), '没有这份作业xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('没有符合条件的词集'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await goBack(tester);
    await pumpUntil(tester, find.text('老师作业'));

    if (find.text('更多').evaluate().length > 1) {
      await tapVisible(tester, find.text('更多').last);
      await pumpUntil(tester, find.text('搜索教材名称'));
      expect(find.text(seedBookTitle), findsWidgets);
      expect(find.text(seedNceTitle), findsOneWidget);
      await tester.enterText(find.byType(TextField), '新概念');
      await tester.pump();
      expect(find.text(seedNceTitle), findsWidgets);
      expect(find.text(seedBookTitle), findsNothing);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tapVisible(tester, find.text(seedBookTitle));
    } else {
      await tapVisible(tester, find.textContaining(seedBookTitle));
    }

    await tester.pump(const Duration(milliseconds: 400));
    if (hasFinder(find.text('搜索单元名称'))) {
      expect(find.text('Unit 2'), findsWidgets);
      await tapVisible(tester, find.textContaining('Unit 2'));
    }

    await pumpUntilAny(tester, [
      find.text('系统学习'),
      find.text('只看卡片'),
    ]);
    expect(find.text('只看卡片'), findsOneWidget);
    expect(find.text('跟读测评'), findsOneWidget);
    await scrollTo(tester, find.text('系统学习'));
    await tapVisible(tester, find.text('系统学习'));
    await pumpUntil(tester, find.text('本轮流程'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
    await pumpUntil(tester, find.text('不认识'));
    expect(find.text('模糊'), findsWidgets);
    expect(find.text('认识'), findsWidgets);
    await goBack(tester);
    await pumpUntil(tester, find.text('系统学习'));
    await backUntil(tester, find.text('薄弱词本'));
    await pumpUntil(tester, find.text('课本 / 词库'));

    await scrollTo(tester, find.text('薄弱词本'));
    await tapVisible(tester, find.text('薄弱词本'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('暂无薄弱词'), findsOneWidget);
    drainPluginExceptions(tester);
    await pumpUntilGone(tester, find.text('暂无薄弱词'));
    expect(find.text('薄弱词本'), findsWidgets);

    await scrollTo(tester, find.text('收藏词本'));
    await tapVisible(tester, find.text('收藏词本'));
    await pumpUntil(tester, find.text('搜索英文 / 中文 / 来源'));
    await tester.enterText(find.byType(TextField).last, 'xyz-not-exist');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await goBack(tester);
    await pumpUntil(tester, find.text('收藏词本'));
  });

  testWidgets('学生可打开对话入口、话题、场景和最近练习', (tester) async {
    await loginAsStudent(tester);
    await openTab(tester, '对话');
    await pumpUntil(tester, find.text('自由对话'));
    expect(find.text('带着词集聊'), findsOneWidget);
    expect(find.text('按话题聊'), findsOneWidget);
    expect(find.text('按场景聊'), findsOneWidget);
    await scrollTo(tester, find.text('最近练习'));
    expect(find.text('最近练习'), findsOneWidget);

    await tapVisible(tester, find.text('自由对话'));
    await tester.pump(const Duration(milliseconds: 600));
    expectPluginSafePage(tester, '自由对话');
    expect(
      hasFinder(find.text('发送')) || hasFinder(find.text('用英文回复…')),
      isTrue,
    );
    await goBack(tester);
    await pumpUntil(tester, find.text('自由对话'));

    await tapVisible(tester, find.text('带着词集聊'));
    await pumpUntil(tester, find.text('带着这组词自由聊，对话里会提醒你使用'));
    expect(find.text('选择词集'), findsOneWidget);
    expect(
      hasFinder(find.text(seedHomeworkTitle)) ||
          hasFinder(find.text(seedHomeworkTitle2)) ||
          hasFinder(find.text(seedBookTitle)) ||
          hasFinder(find.text(seedTeacherWordSet)),
      isTrue,
    );
    await dismissModal(tester);
    await pumpUntilGone(tester, find.text('带着这组词自由聊，对话里会提醒你使用'));
    await pumpUntil(tester, find.text('带着词集聊'));

    await tapVisible(tester, find.text('按话题聊'));
    await pumpUntil(tester, find.text('选择话题'));
    expect(find.text('随机话题'), findsOneWidget);
    if (hasFinder(find.text('兴趣爱好')) ||
        find.byType(ListTile).evaluate().isNotEmpty) {
      final topic = find.byType(ListTile);
      if (topic.evaluate().isNotEmpty) {
        await tester.tap(topic.first);
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          hasFinder(find.text('发送')) || hasFinder(find.text('用英文回复…')),
          isTrue,
        );
        await goBack(tester);
        await pumpUntil(tester, find.text('选择话题'));
      }
    }
    await goBack(tester);
    await pumpUntil(tester, find.text('按话题聊'));

    await tapVisible(tester, find.text('按场景聊'));
    await pumpUntil(tester, find.text('选择场景'));
    expect(find.text('随机场景'), findsOneWidget);
    await goBack(tester);
    await pumpUntil(tester, find.text('按场景聊'));

    await scrollTo(tester, find.text('最近练习'));
    await tapVisible(tester, find.text('最近练习'));
    await pumpUntil(tester, find.textContaining('本地最多保留'));
    expect(find.text('最近练习'), findsWidgets);
    expect(find.textContaining('还没有练习记录'), findsOneWidget);
    await dismissModal(tester);
    await pumpUntilGone(tester, find.textContaining('本地最多保留'));
    await pumpUntil(tester, find.text('自由对话'));
  });

  testWidgets('学生可打开游戏大厅、词集选择和组队房间', (tester) async {
    await loginAsStudent(tester);
    await openTab(tester, '游戏');
    await pumpUntil(tester, find.text('Matchy 对对碰'));
    expect(find.text('星词突击'), findsOneWidget);

    await tapVisible(tester, find.text('Matchy 对对碰'));
    await pumpUntil(tester, find.text('去组队'));
    expect(find.text('词集'), findsWidgets);
    final startMatch = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '去组队'),
    );
    if (startMatch.onPressed != null) {
      await tapVisible(tester, find.text('去组队'));
      await pumpUntilAny(tester, [
        find.text('邀请同学'),
        find.text('开始游戏'),
        find.text('等待房主开始'),
      ]);
      await goBack(tester);
      await pumpUntil(tester, find.text('去组队'));
    }
    await goBack(tester);
    await pumpUntil(tester, find.text('Matchy 对对碰'));

    await tapVisible(tester, find.text('星词突击'));
    await pumpUntil(tester, find.text('去组队'));
    expect(find.text('单词表'), findsWidgets);
    await goBack(tester);
    await pumpUntil(tester, find.text('星词突击'));
  });

  testWidgets('学生我的页菜单都能打开并看到对应内容', (tester) async {
    await loginAsStudent(tester);
    await openTab(tester, '我的');
    await pumpUntil(tester, find.text(studentNickname));
    expect(find.text('学生'), findsWidgets);
    expect(find.text('去兑换'), findsOneWidget);
    expect(find.text('$seedDemoPoints 积分'), findsOneWidget);
    expect(find.text('我的积分'), findsOneWidget);
    expect(find.text('$seedDemoPoints'), findsWidgets);
    await tapVisible(tester, find.text(studentNickname));
    await pumpUntil(tester, find.text('个人资料'));
    expect(find.text('更换头像'), findsOneWidget);
    expect(find.text('昵称'), findsOneWidget);
    expect(find.text('用户ID'), findsOneWidget);
    expect(find.text('手机号'), findsOneWidget);
    expect(find.text('班级'), findsOneWidget);
    await tapVisible(tester, find.text('昵称'));
    await pumpUntil(tester, find.text('修改昵称'));
    expect(find.text('确定'), findsOneWidget);
    await dismissModal(tester);
    await pumpUntilGone(tester, find.text('修改昵称'));
    await tapVisible(tester, find.text('班级'));
    await pumpUntil(tester, find.text('修改班级'));
    expect(find.text('确定'), findsOneWidget);
    await dismissModal(tester);
    await pumpUntilGone(tester, find.text('修改班级'));
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));

    expect(find.text('我的作业'), findsOneWidget);
    expect(find.text('积分明细'), findsOneWidget);
    expect(find.text('学习记录'), findsOneWidget);
    expect(find.text('口语评估报告'), findsOneWidget);
    expect(find.text('意见反馈'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);

    await openMineMenu(tester, '我的作业');
    await pumpUntil(tester, find.text('搜索作业标题'));
    expect(find.textContaining('全部'), findsWidgets);
    expect(find.textContaining('未交'), findsWidgets);
    expect(find.textContaining('已交'), findsWidgets);
    expect(
      hasFinder(find.text(seedHomeworkTitle)) ||
          hasFinder(find.text(seedHomeworkTitle2)),
      isTrue,
    );
    await tester.enterText(find.byType(TextField), '没有这份作业xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tapVisible(tester, find.textContaining('未交'));
    await tester.pump(const Duration(milliseconds: 200));
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));

    await openMineMenu(tester, '积分明细');
    await pumpUntil(tester, find.text(seedLedgerReward));
    expect(find.text(seedLedgerPractice), findsOneWidget);
    expect(find.text(seedLedgerRedeem), findsOneWidget);
    expect(find.text('+500'), findsOneWidget);
    expect(find.text('+80'), findsOneWidget);
    expect(find.text('-50'), findsOneWidget);
    expect(find.text('暂无积分明细'), findsNothing);
    await tester.enterText(find.byType(TextField), '没有这条明细xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntil(tester, find.text('没有匹配的积分明细'));
    expect(find.text(seedLedgerReward), findsNothing);
    await tester.enterText(find.byType(TextField), '新用户');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntil(tester, find.text(seedLedgerReward));
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));

    await openMineMenu(tester, '学习记录');
    await pumpUntil(tester, find.text('搜索学习记录'));
    await tester.enterText(find.byType(TextField), '没有这条记录xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await pumpUntil(tester, find.text('没有匹配的学习记录'));
    expect(find.text('暂无学习记录'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));

    await openMineMenu(tester, '口语评估报告');
    await pumpUntil(tester, find.textContaining('还没有跟读记录'));
    expect(find.textContaining('近 7 天还没有评分'), findsWidgets);
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));

    await openMineMenu(tester, '意见反馈');
    await pumpUntil(tester, find.text('提交反馈'));
    expect(find.text('请输入内容'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'UI自动化反馈请忽略');
    await tester.tap(find.text('提交反馈'));
    await pumpUntil(tester, find.text('已提交，谢谢反馈'));
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));
  });

  testWidgets('学生设置页可打开改密、协议、清缓存、注销确认并取消', (tester) async {
    await loginAsStudent(tester);
    await openMineMenu(tester, '设置');
    await scrollTo(tester, find.text('游戏声音'));
    expect(find.text('游戏声音'), findsOneWidget);
    expect(find.text('修改密码'), findsOneWidget);
    expect(find.text('清理缓存'), findsOneWidget);
    expect(find.text('注销账号'), findsOneWidget);
    expect(find.text('用户协议'), findsOneWidget);
    expect(find.text('隐私政策'), findsOneWidget);

    await tapVisible(tester, find.text('修改密码'));
    await pumpUntil(tester, find.text('原密码'));
    expect(find.text('新密码'), findsOneWidget);
    expect(find.text('确认新密码'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await pumpUntilGone(tester, find.text('原密码'));

    await tapVisible(tester, find.text('用户协议'));
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '用户协议');
    await goBack(tester);
    await pumpUntilHit(tester, find.text('修改密码'));

    await tapVisible(tester, find.text('隐私政策'));
    await tester.pump(const Duration(milliseconds: 400));
    expectPluginSafePage(tester, '隐私政策');
    await goBack(tester);
    await pumpUntilHit(tester, find.text('修改密码'));

    await tapVisible(tester, find.text('清理缓存'));
    await pumpUntil(tester, find.text('确认清理'));
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('确认清理'));

    await tapVisible(tester, find.text('注销账号'));
    await pumpUntil(tester, find.text('确认注销'));
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('确认注销'));

    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));
  });

  testWidgets('学生可进入积分商城、搜索礼品并打开兑换确认', (tester) async {
    await loginAsStudent(tester);
    await openTab(tester, '我的');
    await tester.tap(find.text('去兑换'));
    await pumpUntil(tester, find.text('积分商城'));
    await pumpUntil(tester, find.text('搜索礼品'));
    await scrollTo(tester, find.text(seedGiftTitle));
    await pumpUntil(tester, find.text(seedGiftTitle));
    expect(find.text('搜索礼品'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '没有这个礼品xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await pumpUntil(tester, find.text('没有匹配的礼品'));

    await tester.enterText(find.byType(TextField), '文具');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(seedGiftTitle), findsWidgets);

    await tapVisible(tester, find.text(seedGiftTitle));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('立即兑换'), findsOneWidget);
    expect(find.text('积分不足'), findsNothing);
    await tester.tap(find.text('立即兑换'));
    await pumpUntil(tester, find.text('确认兑换'));
    await tester.tap(find.text('再想想'));
    await pumpUntilGone(tester, find.text('确认兑换'));
    final closeGift = find.byIcon(Icons.close_rounded).hitTestable();
    if (closeGift.evaluate().isNotEmpty) {
      await tester.tap(closeGift.last);
      await tester.pump();
    }
    await pumpUntil(tester, find.text('积分商城'));

    await tester.tap(find.textContaining('我的兑换'));
    await pumpUntil(tester, find.text('我的兑换'));
    expect(find.text('暂无兑换记录'), findsOneWidget);
    await goBack(tester);
    await pumpUntil(tester, find.text('积分商城'));
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));
  });

  testWidgets('学生退出登录回到登录页', (tester) async {
    await loginAsStudent(tester);
    await logoutFromMine(tester);
    expect(find.text('手机号'), findsOneWidget);
  });
}
