import 'package:cici_english_app/pages/study/word_pronounce_bar.dart';
import 'package:cici_english_app/widgets/favorite_star_button.dart';
import 'package:cici_english_app/widgets/word_tap_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('空薄弱词本只提示并留在学习页', (tester) async {
    await loginAsStudent(tester);
    await expectEmptyWeakBookStaysOnStudy(tester);
  });

  testWidgets('学生登录后学习首页展示真实作业和教材', (tester) async {
    await loginAsStudent(tester);
    expect(find.text('学习'), findsWidgets);
    expect(find.text('对话'), findsWidgets);
    expect(find.text('游戏'), findsWidgets);
    expect(find.text('我的'), findsWidgets);
    expect(find.text('老师作业'), findsOneWidget);
    expect(find.text('课本 / 词库'), findsOneWidget);
    expect(find.text('我的 / 薄弱词'), findsOneWidget);
    await tapVisible(tester, find.text('更多').first);
    await pumpUntil(tester, find.text('搜索词集名称'));
    for (final title in [seedHomeworkTitle, seedHomeworkTitle2]) {
      await tester.enterText(find.byType(TextField).last, title);
      await tester.pump();
      await pumpUntil(tester, find.text(title));
      expect(find.text(title), findsWidgets, reason: '作业列表缺少「$title」');
    }
    await goBack(tester);
    await pumpUntil(tester, find.text('老师作业'));
    visibleSeedHomework();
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
    await pumpUntil(tester, find.text('听示范后跟读'));
    expect(find.text('听示范后跟读'), findsOneWidget);
    await goBack(tester);
    await pumpUntil(tester, find.text('跟读测评'));

    await scrollTo(tester, find.text('解释选择'));
    await tapVisible(tester, find.text('解释选择'));
    await answerOpenReview(tester);
    expect(find.text('解释选择'), findsWidgets);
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
    final title = await openSeedHomeworkHub(tester);
    await expectHomeworkPreview(tester, title);

    for (final mode in ['中文选义', '拼写练习', '听音辨意', '例句填空']) {
      await scrollTo(tester, find.text(mode));
      await tapVisible(tester, find.text(mode));
      await answerOpenReview(tester);
      expect(find.text(mode), findsWidgets);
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
    for (final title in [seedHomeworkTitle, seedHomeworkTitle2]) {
      await tester.enterText(find.byType(TextField), title);
      await tester.pump();
      await pumpUntil(tester, find.text(title));
      expect(find.text(title), findsWidgets, reason: '更多作业缺少「$title」');
    }
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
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
    await tapVisible(tester, find.text('只看卡片'));
    await pumpUntil(tester, find.text('卡片学习'));
    final cardStar = find.byType(FavoriteStarButton).hitTestable();
    expect(cardStar, findsWidgets, reason: '卡片上没有可点的收藏星');
    final favored = tester.widget<FavoriteStarButton>(cardStar.last).word.en;
    final favoredZh = seedZhByEn[favored];
    if (favoredZh == null) {
      fail('卡片词「$favored」不在种子词表');
    }
    final unfavorite = find.byTooltip('取消收藏').hitTestable();
    if (unfavorite.evaluate().isNotEmpty) {
      await tester.tap(unfavorite.last);
      await pumpUntil(tester, find.text('已取消收藏'));
    }
    await tester.tap(find.byTooltip('收藏').hitTestable().last);
    await pumpUntil(tester, find.text('已收藏'));
    expect(find.byTooltip('取消收藏').hitTestable(), findsWidgets);
    await scrollTo(tester, find.text('模糊'));
    await tapVisible(tester, find.text('模糊').hitTestable().last);
    await tester.pump(const Duration(milliseconds: 400));
    await backUntil(tester, find.text('老师作业'));
    await pumpUntil(tester, find.text('课本 / 词库'));

    await scrollTo(tester, find.text('薄弱词本'));
    await tapVisible(tester, find.text('薄弱词本'));
    await pumpUntil(tester, find.text('自动汇总练过但仍薄弱的词'));
    await scrollTo(tester, find.text(favored));
    expect(find.text(favored), findsWidgets, reason: '标成模糊后，薄弱词本没有这个词');
    expect(find.text(favoredZh), findsWidgets);
    expect(find.text('暂无薄弱词'), findsNothing);
    await goBack(tester);
    await pumpUntil(tester, find.text('薄弱词本'));

    await scrollTo(tester, find.text('收藏词本'));
    await tapVisible(tester, find.text('收藏词本'));
    await pumpUntil(tester, find.text('搜索英文 / 中文 / 来源'));
    final favoredLine = find.byWidgetPredicate(
      (widget) => widget is Text && widget.data == favored,
    );
    await tester.enterText(find.byType(TextField).hitTestable().last, favored);
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntilHit(tester, favoredLine);
    expect(
      find.byWidgetPredicate((widget) => widget is Text && widget.data == favoredZh).hitTestable(),
      findsWidgets,
    );
    await tester.tap(find.byTooltip('取消收藏').hitTestable().last);
    await pumpUntil(tester, find.textContaining('还没有收藏'));
    expect(favoredLine.hitTestable(), findsNothing);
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
    final freeTalkOpenerFailure = await waitForChatPageResult(tester);
    expect(find.text('自由对话'), findsWidgets);
    expect(find.text('用英文回复…'), findsOneWidget);
    await sendFreeTalkAndSeeResult(
      tester,
      openerFailure: freeTalkOpenerFailure,
    );
    await goBack(tester);
    await pumpUntil(tester, find.text('自由对话'));

    await tapVisible(tester, find.text('带着词集聊'));
    await pumpUntil(tester, find.text('带着这组词自由聊，对话里会提醒你使用'));
    expect(find.text('选择词集'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, seedHomeworkTitle);
    await tester.pump();
    await tapVisible(tester, find.widgetWithText(ListTile, seedHomeworkTitle));
    await pumpUntilGone(tester, find.text('带着这组词自由聊，对话里会提醒你使用'));
    final wordsOpenerFailure = await waitForChatPageResult(tester);
    expect(find.text('带着词集聊'), findsWidgets);
    expect(find.textContaining(seedHomeworkTitle), findsWidgets);
    expect(find.text(seedHomeworkTitle2), findsNothing);
    await sendFreeTalkAndSeeResult(
      tester,
      sent: 'zebracici-words',
      openerFailure: wordsOpenerFailure,
    );
    await goBack(tester);
    await pumpUntil(tester, find.text('带着词集聊'));

    await tapVisible(tester, find.text('按话题聊'));
    await pumpUntil(tester, find.text('选择话题'));
    expect(find.text('随机话题'), findsOneWidget);
    expect(find.text('兴趣爱好'), findsWidgets);
    await pumpUntil(tester, find.text('业余爱好'));
    await tapVisible(tester, find.text('业余爱好'));
    final topicOpenerFailure = await waitForChatPageResult(tester);
    expect(find.text('业余爱好').hitTestable(), findsWidgets);
    expect(find.text('用英文回复…'), findsOneWidget);
    await sendFreeTalkAndSeeResult(
      tester,
      sent: 'zebracici-topic',
      openerFailure: topicOpenerFailure,
    );
    await goBack(tester);
    await pumpUntil(tester, find.text('选择话题'));
    await goBack(tester);
    await pumpUntil(tester, find.text('按话题聊'));

    await tapVisible(tester, find.text('按场景聊'));
    await pumpUntil(tester, find.text('选择场景'));
    expect(find.text('随机场景'), findsOneWidget);
    await tapVisible(tester, find.text('问路'));
    final sceneOpenerFailure = await expectSceneChatReady(tester);
    await sendFreeTalkAndSeeResult(
      tester,
      sent: 'zebracici-scene',
      openerFailure: sceneOpenerFailure,
    );
    await goBack(tester);
    await pumpUntil(tester, find.text('选择场景'));
    await goBack(tester);
    await pumpUntil(tester, find.text('按场景聊'));

    await scrollTo(tester, find.text('最近练习'));
    await tapVisible(tester, find.text('最近练习'));
    await pumpUntil(tester, find.textContaining('本地最多保留'));
    expect(find.text('最近练习'), findsWidgets);
    await expectRecentPracticeHasSession(tester);
    await dismissModal(tester);
    await pumpUntilGone(tester, find.textContaining('本地最多保留'));
    await pumpUntil(tester, find.text('自由对话'));
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('学生可打开游戏大厅、词集选择和组队房间', (tester) async {
    await loginAsStudent(tester);
    await openTab(tester, '游戏');
    await pumpUntil(tester, find.text('Matchy 对对碰'));
    expect(find.text('星词突击'), findsOneWidget);

    await tapVisible(tester, find.text('Matchy 对对碰'));
    await pumpUntil(tester, find.text('去组队'));
    expect(find.text('词集'), findsWidgets);
    await pickPlayableGameWordSet(tester);
    await waitForEnabledFilledButton(tester, '去组队');
    await tapVisible(tester, find.text('去组队'));
    await pumpUntil(tester, find.text('开始游戏'));
    expect(find.text('邀请同学'), findsWidgets);
    final busyName = '忙线${DateTime.now().millisecondsSinceEpoch % 100000}';
    final busy = await apiCreateStudent(nickname: busyName);
    final busySession = await apiLogin(
      busy['username'] as String,
      password: busy['password'] as String,
    );
    await apiPost(
      '/presence/heartbeat',
      busySession['access_token'] as String,
      {'status': 'studying'},
    );
    await tapVisible(tester, find.text('邀请同学'));
    await pumpUntil(tester, find.text('学习或游戏中的同学暂不可邀请'));
    await tester.enterText(find.byType(TextField).last, busyName);
    await tester.pump();
    await pumpUntil(tester, find.text(busyName));
    expect(find.text('学习中'), findsWidgets);
    tester.testTextInput.hide();
    await tester.pump();
    final busyTile = find.widgetWithText(ListTile, busyName);
    await tester.ensureVisible(busyTile);
    await tester.tap(busyTile);
    await tester.pump();
    await pumpUntil(tester, find.text('对方正在学习中'));
    expect(find.text('对方不在线'), findsNothing);
    expect(find.text('对方正在游戏中'), findsNothing);
    final clearSearch = find.byIcon(Icons.close_rounded).hitTestable();
    if (clearSearch.evaluate().isNotEmpty) {
      await tester.tap(clearSearch.last);
      await tester.pump();
    }
    await dismissModal(tester);
    await pumpUntilGone(tester, find.text('学习或游戏中的同学暂不可邀请'));
    await goBack(tester);
    await pumpUntil(tester, find.text('去组队'));
    await goBack(tester);
    await pumpUntil(tester, find.text('Matchy 对对碰'));

    await tapVisible(tester, find.text('星词突击'));
    await pumpUntil(tester, find.text('去组队'));
    expect(find.text('单词表'), findsWidgets);
    await goBack(tester);
    await pumpUntil(tester, find.text('星词突击'));
  });

  testWidgets('学生我的页菜单都能打开并看到对应内容', (tester) async {
    final student = await apiLogin(studentUser);
    final studentToken = student['access_token'] as String;
    final homeworkRows = (await apiGetJson('/homework', studentToken) as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final homeworkDone = <String, bool>{
      for (final row in homeworkRows)
        (row['title'] as String? ?? ''): row['done'] == true,
    };
    final recordTitle = 'UI记录${DateTime.now().millisecondsSinceEpoch % 100000}';
    const recordResult = '认识 3 / 9';
    await apiPost(
      '/study/events',
      studentToken,
      {
        'title': recordTitle,
        'subtitle': '卡片',
        'result': recordResult,
        'kind': 'learn',
      },
      expectStatus: 201,
    );
    const speakWord = 'aaacici';
    const speakScore = 61;
    await apiPost(
      '/study/speak-scores',
      studentToken,
      {
        'word': speakWord,
        'score': speakScore,
        'pronunciation': 60,
        'fluency': 62,
        'integrity': 63,
        'wrong_count': 1,
      },
      expectStatus: 201,
    );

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
    expect(find.text('取消'), findsNothing);
    await dismissModal(tester);
    await pumpUntilGone(tester, find.text('修改昵称'));
    await tapVisible(tester, find.text('班级'));
    await pumpUntil(tester, find.text('修改班级'));
    expect(find.text('确定'), findsOneWidget);
    expect(find.text('取消'), findsNothing);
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
    for (final title in [seedHomeworkTitle, seedHomeworkTitle2]) {
      await tester.enterText(find.byType(TextField), title);
      await tester.pump();
      await pumpUntil(tester, find.text(title));
      expect(find.text(title), findsWidgets, reason: '我的作业缺少「$title」');
    }
    await tester.enterText(find.byType(TextField), '没有这份作业xyz');
    await tester.pump();
    await pumpUntil(tester, find.text('没有匹配的作业'));
    expect(find.text('没有匹配的作业'), findsOneWidget);
    expect(find.text(seedHomeworkTitle), findsNothing);
    expect(find.text(seedHomeworkTitle2), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tapVisible(tester, find.textContaining('未交'));
    await tester.pump();
    var pendingHomework = 0;
    for (final title in [seedHomeworkTitle, seedHomeworkTitle2]) {
      if (homeworkDone[title] == true) {
        expect(find.text(title), findsNothing, reason: '已交作业仍出现在未交列表');
      } else {
        pendingHomework += 1;
        expect(find.text(title), findsWidgets, reason: '未交列表没有「$title」');
      }
    }
    expect(find.text('撤回交作业'), findsNothing);
    if (pendingHomework == 0) {
      expect(find.text('没有匹配的作业'), findsOneWidget);
    } else {
      expect(find.text('交作业'), findsWidgets);
    }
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
    await pumpUntil(tester, find.text(recordTitle));
    expect(find.text(recordResult), findsWidgets);
    expect(find.text('暂无学习记录'), findsNothing);
    expect(find.text('没有匹配的学习记录'), findsNothing);
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));

    await openMineMenu(tester, '口语评估报告');
    await pumpUntil(tester, find.textContaining('近 7 天共跟读'));
    expect(find.textContaining('还没有跟读记录'), findsNothing);
    await scrollTo(tester, find.text('低分词'));
    expect(find.text(speakWord), findsWidgets);
    expect(find.text('$speakScore'), findsWidgets);
    await goBack(tester);
    await pumpUntil(tester, find.text('去兑换'));

    final feedback = 'UI界面反馈${DateTime.now().millisecondsSinceEpoch % 100000}';
    await openMineMenu(tester, '意见反馈');
    await pumpUntil(tester, find.text('提交反馈'));
    expect(find.text('请输入内容'), findsOneWidget);
    await expectEmptyFeedbackRejected(tester);
    await tester.enterText(find.byType(TextField), feedback);
    await tester.tap(find.text('提交反馈'));
    await pumpUntil(tester, find.text('已提交，谢谢反馈'));
    await expectAdminFeedbackContains(content: feedback, username: studentUser);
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

  testWidgets('学生兑换积分不足、库存不足、下架礼品时看到失败', (tester) async {
    final account = await apiCreateStudent(nickname: '商城失败');
    final username = account['username'] as String;
    final password = account['password'] as String;
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    await apiPost('/admin/points/adjust', adminToken, {
      'username': username,
      'delta': 20,
      'title': 'UI商城失败垫资',
    });
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final poorTitle = 'UI积分不足$stamp';
    final emptyTitle = 'UI库存不足$stamp';
    final offTitle = 'UI已下架$stamp';
    final poor = await apiPost(
      '/admin/mall/gifts',
      adminToken,
      {
        'title': poorTitle,
        'cost': 999,
        'stock': 5,
        'enabled': true,
        'description': '余额不够时不能兑换',
      },
      expectStatus: 201,
    );
    final empty = await apiPost(
      '/admin/mall/gifts',
      adminToken,
      {
        'title': emptyTitle,
        'cost': 1,
        'stock': 0,
        'enabled': true,
        'description': '没有库存时不能兑换',
      },
      expectStatus: 201,
    );
    final off = await apiPost(
      '/admin/mall/gifts',
      adminToken,
      {
        'title': offTitle,
        'cost': 1,
        'stock': 3,
        'enabled': true,
        'description': '下架后不能兑换',
      },
      expectStatus: 201,
    );

    await loginAsStudentAccount(tester, username: username, password: password);
    await openTab(tester, '我的');
    await tester.tap(find.text('去兑换'));
    await pumpUntil(tester, find.text('积分商城'));

    await _openMallGift(tester, poorTitle);
    expect(find.text('余额 20'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '积分不足'), findsOneWidget);
    expect(find.text('确认兑换'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '积分不足'));
    await pumpUntil(tester, _mallFailureToast('积分不足'));
    expect(find.text('确认兑换'), findsNothing);
    await tester.tap(find.byIcon(Icons.close_rounded).hitTestable().last);
    await pumpUntil(tester, find.text('积分商城'));

    await _openMallGift(tester, emptyTitle);
    expect(find.widgetWithText(FilledButton, '立即兑换'), findsOneWidget);
    await tester.tap(find.text('立即兑换'));
    await pumpUntil(tester, find.text('确认兑换'));
    await tester.tap(find.widgetWithText(OutlinedButton, '确认兑换'));
    await pumpUntil(tester, _mallFailureToast('库存不足'));
    expect(find.text('确认兑换'), findsNothing);
    expect(find.text(emptyTitle), findsWidgets);
    await tester.tap(find.byIcon(Icons.close_rounded).hitTestable().last);
    await pumpUntil(tester, find.text('积分商城'));

    await _openMallGift(tester, offTitle);
    await apiPatch('/admin/mall/gifts/${off['id']}', adminToken, {'enabled': false});
    await tester.tap(find.text('立即兑换'));
    await pumpUntil(tester, find.text('确认兑换'));
    await tester.tap(find.widgetWithText(OutlinedButton, '确认兑换'));
    await pumpUntil(tester, _mallFailureToast('商品不存在'));
    expect(find.text('确认兑换'), findsNothing);
    expect(find.text(offTitle), findsWidgets);

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token') ?? '';
    expect(token, isNotEmpty);
    final me = await apiGet('/auth/me', token);
    expect(me['points'], 20);
    final orders = await apiGet('/mall/orders', token);
    final items = (orders['items'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    expect(
      items.any((row) => row['gift_title'] == poorTitle || row['gift_title'] == emptyTitle || row['gift_title'] == offTitle),
      isFalse,
    );
    expect(poor['id'], isNotNull);
    expect(empty['id'], isNotNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('兑换确认后请求返回前按钮不可再点，只生成一单', (tester) async {
    final account = await apiCreateStudent(nickname: '商城防连点');
    final username = account['username'] as String;
    final password = account['password'] as String;
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    await apiPost('/admin/points/adjust', adminToken, {
      'username': username,
      'delta': 20,
      'title': 'UI商城防连点垫资',
    });
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final title = 'UI防连点$stamp';
    await apiPost(
      '/admin/mall/gifts',
      adminToken,
      {
        'title': title,
        'cost': 1,
        'stock': 5,
        'enabled': true,
        'description': '连点只能兑一次',
      },
      expectStatus: 201,
    );

    await loginAsStudentAccount(tester, username: username, password: password);
    await openTab(tester, '我的');
    await tester.tap(find.text('去兑换'));
    await pumpUntil(tester, find.text('积分商城'));
    await _openMallGift(tester, title);

    // 让兑换接口慢 2 秒，复现「请求还没返回」的窗口
    await setApiDelay('/mall/redeem', 2000);
    addTearDown(() => setApiDelay('/mall/redeem', 0));
    await tester.tap(find.text('立即兑换'));
    await pumpUntil(tester, find.text('确认兑换'));
    await tester.tap(find.widgetWithText(OutlinedButton, '确认兑换'));
    // 弹窗关闭动画走完、请求还没返回：按钮应显示进行中且不可点
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final busyButton = find.widgetWithText(FilledButton, '兑换中…');
    expect(busyButton, findsOneWidget);
    expect(tester.widget<FilledButton>(busyButton).onPressed, isNull);
    expect(find.text('立即兑换'), findsNothing);
    // 此时再点：不会再弹确认框，也不会多发一次请求
    await tester.tap(busyButton, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('确认兑换'), findsNothing);

    await pumpUntilGone(tester, find.text('兑换中…'));
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token') ?? '';
    expect(token, isNotEmpty);
    final orders = await apiGet('/mall/orders', token);
    final items = (orders['items'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    expect(items.where((row) => row['gift_title'] == title).length, 1);
    final me = await apiGet('/auth/me', token);
    expect(me['points'], 19);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('学生退出登录回到登录页', (tester) async {
    await loginAsStudent(tester);
    await logoutFromMine(tester);
    expect(find.text('手机号'), findsOneWidget);
  });
}

Finder _mallFailureToast(String message) {
  return find.byWidgetPredicate((widget) {
    if (widget is! Text || widget.data != message) return false;
    final style = widget.style;
    return style?.color == Colors.white && style?.fontSize == 14;
  });
}

Future<void> _openMallGift(WidgetTester tester, String title) async {
  await tester.enterText(find.byType(TextField), title);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  final cardTitle = find.descendant(
    of: find.byType(GridView),
    matching: find.text(title),
  );
  await pumpUntil(tester, cardTitle);
  await tapVisible(tester, cardTitle);
  await pumpUntil(tester, find.text('余额 20'));
}

const seedZhByEn = {
  'music': '音乐',
  'orange': '橙子',
  'run': '跑步',
  'jump': '跳',
  'apple': '苹果',
  'book': '书',
  'cat': '猫',
  'dog': '狗',
  'school': '学校',
  'water': '水',
  'happy': '开心的',
  'friend': '朋友',
};

const seedExampleZhByEn = {
  'music': '我喜欢听音乐。',
  'orange': '你想吃个橙子吗？',
  'run': '他们在公园跑步。',
  'jump': '你能跳得高吗？',
  'apple': '我每天吃一个苹果。',
  'book': '这本书很有趣。',
  'cat': '猫在睡觉。',
  'dog': '我的狗喜欢跑步。',
  'school': '我们八点去学校。',
  'water': '请喝点水。',
  'happy': '她今天看起来很开心。',
  'friend': '他是我最好的朋友。',
};

const homeworkPreviewWords = {
  seedHomeworkTitle: ['music', 'orange', 'run', 'jump', 'apple'],
  seedHomeworkTitle2: ['happy', 'friend', 'cat', 'dog'],
};

Future<void> expectHomeworkPreview(WidgetTester tester, String title) async {
  final words = homeworkPreviewWords[title];
  expect(words, isNotNull, reason: '没有「$title」的预览词表');
  await scrollTo(tester, find.text('内容预览'));
  expect(find.text('内容预览'), findsOneWidget);
  final pending = words!.toSet();
  for (var i = 0; i < 16 && pending.isNotEmpty; i++) {
    pending.removeWhere((en) => hasFinder(find.text(en)));
    if (pending.isEmpty) break;
    await tester.drag(currentScrollable(), const Offset(0, -280));
    await tester.pump();
  }
  expect(pending, isEmpty, reason: '「$title」内容预览未显示 $pending');
  final other = title == seedHomeworkTitle ? 'happy' : 'music';
  expect(find.text(other), findsNothing);
}

String _visibleMappedText(Iterable<String> candidates) {
  for (final text in candidates) {
    if (find.text(text).hitTestable().evaluate().isNotEmpty) return text;
  }
  fail('题目里没有种子词。当前可见文字: ${visibleTexts()}');
}

Future<void> answerOpenReview(WidgetTester tester) async {
  const meaning = '看英文，选正确中文释义';
  const zhToEn = '看中文，选正确英文';
  const spelling = '听提示，拼出英文';
  const listen = '听发音，选出对应释义';
  const example = '根据中文，补全英文空缺';
  await pumpUntilAny(tester, [
    find.text(meaning),
    find.text(zhToEn),
    find.text(spelling),
    find.text(listen),
    find.text(example),
    find.text('暂无可用题目'),
  ]);
  if (find.text('暂无可用题目').hitTestable().evaluate().isNotEmpty) {
    fail('复习模式没有题目。当前可见文字: ${visibleTexts()}');
  }
  final onMeaning = find.text(meaning).hitTestable().evaluate().isNotEmpty;
  final onListen = find.text(listen).hitTestable().evaluate().isNotEmpty;
  final onZhToEn = find.text(zhToEn).hitTestable().evaluate().isNotEmpty;
  final onSpelling = find.text(spelling).hitTestable().evaluate().isNotEmpty;
  if (onMeaning || onListen) {
    final en = tester
        .widget<EntryPronounceControl>(
          find.byType(EntryPronounceControl).hitTestable().last,
        )
        .text;
    final zh = seedZhByEn[en];
    expect(zh, isNotNull, reason: '种子词表没有「$en」的中文');
    await tapVisible(tester, find.widgetWithText(OutlinedButton, zh!));
  } else if (onZhToEn || onSpelling) {
    final zh = _visibleMappedText(seedZhByEn.values);
    final en = seedZhByEn.entries.firstWhere((row) => row.value == zh).key;
    if (onZhToEn) {
      await tapVisible(tester, find.widgetWithText(OutlinedButton, en));
    } else {
      await tester.enterText(find.byType(TextField).hitTestable().last, en);
      await tester.pump();
      await tapVisible(tester, find.text('提交'));
    }
  } else {
    final prompt = _visibleMappedText(seedExampleZhByEn.values);
    final en = seedExampleZhByEn.entries.firstWhere((row) => row.value == prompt).key;
    await tester.enterText(find.byType(TextField).hitTestable().last, en);
    await tester.pump();
    await tapVisible(tester, find.text('提交'));
  }
  await pumpUntil(tester, find.text('答对了'));
  expect(find.text('答对了'), findsOneWidget);
}

List<String> _chatBubbleTexts(WidgetTester tester) {
  return tester
      .widgetList<WordTapText>(find.byType(WordTapText))
      .map((widget) => widget.text.trim())
      .where((text) => text.isNotEmpty)
      .toList();
}

String? _textFromToastWidget(Widget? widget) {
  if (widget == null) return null;
  if (widget is Text) {
    final value = (widget.data ?? widget.textSpan?.toPlainText() ?? '').trim();
    return value.isEmpty ? null : value;
  }
  if (widget is SnackBar) return _textFromToastWidget(widget.content);
  if (widget is Center) return _textFromToastWidget(widget.child);
  if (widget is Material) return _textFromToastWidget(widget.child);
  if (widget is ConstrainedBox) return _textFromToastWidget(widget.child);
  if (widget is DecoratedBox) return _textFromToastWidget(widget.child);
  if (widget is Padding) return _textFromToastWidget(widget.child);
  if (widget is IgnorePointer) return _textFromToastWidget(widget.child);
  if (widget is Positioned) return _textFromToastWidget(widget.child);
  return null;
}

bool _isAppToastText(Text widget) {
  final style = widget.style;
  return widget.textAlign == TextAlign.center &&
      style?.color == Colors.white &&
      style?.fontSize == 14 &&
      style?.fontWeight == FontWeight.w600;
}

String? visibleChatFailureToast() {
  for (final element in find.byType(SnackBar, skipOffstage: false).evaluate()) {
    final widget = element.widget;
    if (widget is! SnackBar) continue;
    final value = _textFromToastWidget(widget);
    if (value != null) return value;
  }
  for (final element in find.byType(Text, skipOffstage: false).evaluate()) {
    final widget = element.widget;
    if (widget is! Text || !_isAppToastText(widget)) continue;
    final value = (widget.data ?? widget.textSpan?.toPlainText() ?? '').trim();
    if (value.isNotEmpty) return value;
  }
  return null;
}

/// 进入对话后立刻盯着当次界面：开场回复，或约 1.8 秒的失败 toast。
/// 不拿事先请求到的欠费原文（含每次不同的 Request id）去对页面。
Future<String?> waitForChatPageResult(WidgetTester tester) async {
  final deadline = DateTime.now().add(const Duration(seconds: 60));
  String? failure;
  var sawSend = false;
  while (DateTime.now().isBefore(deadline)) {
    await pumpCycle(tester);
    if (find.text('发送').evaluate().isNotEmpty) sawSend = true;
    failure ??= visibleChatFailureToast();
    if (sawSend && _chatBubbleTexts(tester).isNotEmpty) return null;
    if (sawSend && failure != null) {
      expect(failure, isNotEmpty);
      expect(find.byType(WordTapText), findsNothing);
      return failure;
    }
  }
  fail('进入对话后没有看到开场回复或失败提示。当前可见文字: ${visibleTexts()}');
}

Future<void> sendFreeTalkAndSeeResult(
  WidgetTester tester, {
  String sent = 'zebracici',
  String? openerFailure,
}) async {
  if (openerFailure != null) {
    expect(openerFailure, isNotEmpty);
    await pumpUntilGone(
      tester,
      find.byType(SnackBar),
      timeout: const Duration(seconds: 4),
    );
  }
  final before = _chatBubbleTexts(tester);
  var failure = await _sendUntilBubble(tester, sent);
  final deadline = DateTime.now().add(const Duration(seconds: 50));
  while (DateTime.now().isBefore(deadline)) {
    await pumpCycle(tester);
    failure ??= visibleChatFailureToast();
    if (failure != null) {
      expect(failure, isNotEmpty);
      final added = _chatBubbleTexts(tester)
          .where((text) => text != sent && !before.contains(text));
      expect(added, isEmpty);
      return;
    }
    final reply = _chatBubbleTexts(tester)
        .where((text) => text != sent && !before.contains(text));
    if (reply.isNotEmpty) return;
  }
  fail('发送「$sent」后没有看到回复或失败提示。当前可见文字: ${visibleTexts()}');
}

Future<String?> _sendUntilBubble(WidgetTester tester, String sent) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  String? failure;
  while (DateTime.now().isBefore(deadline)) {
    failure ??= visibleChatFailureToast();
    if (find.text(sent).evaluate().isNotEmpty) return failure;
    final fields = find.byType(TextField).hitTestable();
    if (fields.evaluate().isNotEmpty) {
      final field = tester.widget<TextField>(fields.last);
      if ((field.controller?.text ?? '') != sent) {
        await tester.enterText(fields.last, sent);
        tester.testTextInput.hide();
        await tester.pump();
      }
    }
    final send = find.widgetWithText(FilledButton, '发送').hitTestable();
    if (send.evaluate().isNotEmpty) {
      await tester.tap(send.last);
      await tester.pump();
    }
    await pumpCycle(tester);
  }
  fail('发送「$sent」后输入没有出现在对话里。当前可见文字: ${visibleTexts()}');
}

Future<String?> expectSceneChatReady(WidgetTester tester) async {
  final failure = await waitForChatPageResult(tester);
  expect(find.text('问路'), findsWidgets);
  expect(find.text('用英文回复…'), findsOneWidget);
  if (failure != null) {
    expect(failure, isNotEmpty);
    expect(find.byType(WordTapText), findsNothing);
    return failure;
  }
  expect(_chatBubbleTexts(tester), isNotEmpty);
  return null;
}

Future<void> expectRecentPracticeHasSession(WidgetTester tester) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (DateTime.now().isBefore(deadline)) {
    await pumpCycle(tester);
    final loading = hasFinder(find.byType(CircularProgressIndicator));
    final empty = hasFinder(find.textContaining('还没有练习记录'));
    if (!loading && empty) {
      fail('发送自由对话后，最近练习仍是空的。当前可见文字: ${visibleTexts()}');
    }
    if (!loading && !empty) {
      expect(find.textContaining('还没有练习记录'), findsNothing);
      expect(
        find.textContaining('zebracici'),
        findsWidgets,
        reason: '最近练习没有刚发送的那句',
      );
      return;
    }
  }
  fail('最近练习没有加载完。当前可见文字: ${visibleTexts()}');
}
