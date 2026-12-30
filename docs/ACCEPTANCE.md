# 七重验证报告

- 验收方式：独立 Agent
- 交付档位：完整
- 变更范围：HEAD `69e5f98` 之上工作区未提交、未发版的改动。app：学习流程、口语跟读与评分、语音报告、口音与示范音、作业与正确率、学生查看老师点评、老师作业与批改、游戏大厅与星词突击、单词数据；server：作业设置与正确率、跟读录音与点评、口语评测与录音质量、学习与口语报告、教材背诵导入、释义修正与音标补全、配置与迁移；admin：作业设置页、路由与布局、导入相关 e2e；以及 `deploy/`、`.github/workflows/ui-e2e.yml`、`REQUIREMENTS.md`、`docs/`。验收范围为 `REQUIREMENTS.md` 与 `docs/DELIVERY_COVERAGE.md` 中未标「不纳入」的行。
- UI 自动化：工具=Flutter `flutter test test/ui` + Playwright `admin/e2e`（均打本地隔离 API） 用户路径=学生、老师、运营三类角色的登录、学习、作业、正确率、跟读、点评、积分商城、对话、游戏、资料设置、后台管理与导入 结果=通过（命令全部跑绿；覆盖缺口见测试缺陷）
- 是否只测了主流程或页面巡检：否

1 静态门禁：通过 — `flutter pub get --enforce-lockfile` 退出码 0；`flutter analyze` 退出码 0，No issues found；admin `npm install --package-lock=false` 退出码 0；`vite build` 退出码 0；`vue-tsc --noEmit` 退出码 0；server `pip check` 退出码 0；`compileall app scripts` 退出码 0。

2 自动化测试：失败 — 命令本身全部跑绿，但覆盖表在范围内的行仍有测试缺陷。
- server `pytest -q`：418 passed，1 skipped（`test_zh_enrich.py`，本地无 ECDICT）。
- app `flutter test test/widget_test.dart test/account_local_state_test.dart test/study_catalog_cache_test.dart test/ui --concurrency=1 --dart-define=API_BASE_URL=http://127.0.0.1:8000`：退出码 0，129 passed。
- app `flutter test test/session_guard_test.dart`：退出码 0，4 passed。
- admin `playwright test`：退出码 0，35 passed。
- 上一份报告点名的 3 条测试缺陷均已不在：`teacher_ui_test.dart` 布置作业用例已先滚动到练习模式；`pages.spec.ts` 协议用例已等待正文加载并核对恢复；`teacher_assign_ui_test.dart` 已有换老师账号和迟到响应两条词集隔离用例。三条本次均通过。
- 抽查：埋 5 个，抓住 5 个。临时 worktree 基于 HEAD，并复制了当前工作区的未提交改动，否则新行为无从抽查；埋之前相关后端用例 289 passed。
  - 跟读过关分写死为默认值：`test_homework_settings.py::test_configured_pass_score_drives_mastery` 等 14 条失败。
  - 选择题重做覆盖首次作答：`test_homework_accuracy.py::test_first_attempt_accuracy_in_list_and_detail` 等 2 条失败。
  - 学生点评去掉本人过滤：`test_student_speak_reviews.py::test_student_sees_only_own_comments` 失败。
  - 服务端忽略过期录音版本：`test_review_recording_version.py::test_stale_version_is_rejected` 失败。
  - App 点评不传录音版本：`review_rerecord_ui_test.dart`「老师点评时学生重录，提交被拦下并换成新录音」失败。
  - 临时 worktree 已删除，主工作区 `git status` 与开始时一致。

3 冒烟：通过 — 隔离 API `/api/v1/health` 200；学生、老师、管理员登录后分别读到教材、作业和账号列表；老师布置作业成功。UI 主干由 `login_ui_test.dart`、`z_closed_loop_ui_test.dart`、`login.spec.ts`、`closed_loop.spec.ts` 执行：登录 → 学习或布置作业 → 交作业、兑换、后台发放 → 退出，全部通过。

4 真功能对账：失败 — 静态扫描得到 14 条线索（下列前 6 条功能线索和 8 条残留），并对照需求逐项核对功能接线。
- 教材与学习目录：`demo_words.dart`、`demo_word_sets.dart` 只剩旧名，本地词表已清空，数据来自 `/books` 和 `/homework`。后台导入后学生接口读到新词。无害，可改名。
- 游戏目录：`demoGames` 只提供本地封面和配色，列表由服务端返回，失败时清空并报错。无害。
- 游戏离线分支：`BlastGamePage`、`MatchGamePage` 唯一入口固定 `synced: true`，离线分支不可达。无害。
- 首页占位页：`home_shell.dart` 的「即将开放」对学生和老师的全部页签都不可达。无害。
- 口语报告本机兜底：`mine_page.dart` 的 fallback 分支不可达，首次加载失败显示错误和重试。无害。
- 后台 `admin/src/data/seed.ts`：没有任何引用。无害，可删除。
- 作业、正确率、过关分、点评：后台改过关分后学生作业和老师点评按新分数；学生答题后老师看到正确率；老师点评后学生作业页看到评语。均为真实接口对账。
- 跟读评分：隔离环境用替身引擎，鉴权、录音质量和过关判断走真实代码。未配置时 TTS 和口语评测返回 503。
- 背诵版导入：解析结果与原文不一致，见产品缺陷。
- 游戏词集列表：与需求规定的排列不符，见产品缺陷。
- 本地存储：学习进度、错词、最近词集、对话记录、学习目录缓存按账号隔离，有自动化证据。`speak_pass_score` 是全平台共用配置，口音、音效、跳过的更新版本是设备偏好，后台 `localStorage` 只存登录态和教材树展开状态。无害。
- 换账号内存状态：老师作业列表和点评列表的迟到响应会串到下一个老师，见产品缺陷。
- 残留：
  - 演示账号：`SEED_DEMO_ACCOUNTS` 默认 false。按默认配置启动空库，用户数 0、作业数 0。无害。
  - 管理员密码：代码无默认值，未设置时跳过创建。无害。
  - 登录密钥：`cici-api` 服务使用公开或空 `SECRET_KEY` 时拒绝启动，`test_production_secret.py` 通过。无害。
  - 调试开关：`debug` 默认 True，只影响 SQL 回显，生产示例为 `DEBUG=false`。无害，建议默认关闭。
  - 测试接口：`/__ui_test__/*` 只在 `server/scripts/run_ui_test_api.py`；`resetForTest` 标了 `visibleForTesting`。无害。
  - 环境地址：App 默认 `https://cicilongkou.cn`；Vite 代理 `127.0.0.1:8000` 只用于开发；`speech.py`、`oral_eval.py` 的 `127.0.0.1` 是取不到客户端 IP 时的回退值。无害。`config.py` 默认和 `deploy/env.production.example` 的 CORS 仍含 `localhost:5173`、`127.0.0.1:5173`、`120.27.15.145:5173`，建议生产配置去掉。
  - 手工脚本：`server/scripts/seed_speech_report_demo.py`、`_seed_sample_word_set.py`、`verify_speech_report_demo.py`、`_smoke_import_preview.py`、`_verify_books.py`，以及 `deploy/git_pull_deploy.sh`、`_sync_server*.sh`、`_check_hw_modes.py`、`_migrate_apk_local.py` 不在启动或 Deploy ECS 流程中。`deploy/README.md` 第 68 行仍写 `git pull`，与现行 SCP 发布方式不一致。
  - 未完成标记：产品源码中没有 TODO、FIXME、暂未实现、敬请期待。

5 回归：失败 — 全量接口和 UI 回归跑绿；用 HEAD 代码建库后以当前代码启动，迁移补上 `choice_first_correct`、`spell_first_correct`，原有账号保留。但背诵版导入在若干输入上比 HEAD 退化，见产品缺陷。

6 异常与权限：通过 — 错密 401；未登录访问作业设置、导入、过关分、学生点评 401；学生和老师读写作业设置、导入教材 403；老师访问学生点评 403；学生访问老师点评列表 403；非法过关分 422 且配置不变；未过关交作业 400；客户端上报跟读分 400。UI 上看到登录失败、空数据、接口失败、积分不足等结果。个别行缺少的失败界面断言记在测试缺陷。

7 发版后签收：本次不适用 — 本次未部署、未产出安装包。

失败项：
- 第 2 层：覆盖表在范围内的行存在测试缺陷。
- 第 4 层：背诵版导入、游戏词集列表、老师换账号隔离存在产品缺陷。
- 第 5 层：背诵版导入相对 HEAD 退化。

产品缺陷：
- 背诵版导入把小节标题并进释义。需求要求跳过标题和表头。`cat n. 猫` 下一行是「单词」「词汇」「短语」「句型」「语法」「句子」「词组」「单词表」「词汇表」「拓展词汇」等时，结果为 `猫短语` 这类拼接，文件末尾同样如此；带音标的词条也会发生。表格后接「短语」再接 `look at` / `看` 时，`look at` 被配成「短语」。HEAD 均能跳过。已通过 `/admin/books/import/commit` 实际导入复现，学生 `/books` 读到 `cat=猫短语`。
- 背诵版导入中文在前时，单字释义导致错位。`中文` / `英文` / `猫` / `cat` / `狗` / `dog` / `苹果` / `apple` 解析为 `cat=狗`、`dog=苹果`；`吃` / `eat` / `喝` / `drink` / `跑` / `run` 解析为 `eat=喝`、`drink=跑`。原因是 `recite_import.py` 第 425 行直接跳过单个汉字的行。HEAD 对齐正确。
- 背诵版导入词性列识别不全，把词性当成英文。表格词性列为 `N.`、`Adj.`、`V.`、`int.`、`det.`、`modal`、`[C]`、`excl.` 时，英文变成词性标记，原单词丢失；HEAD 保留原单词。`cat` 下一行 `N. 猫` 导入为 `N.=猫`。行内 `apple N. 苹果`、`apple n: 苹果`、`take care of v 照顾` 把词性留在英文里，HEAD 会去掉。
- 背诵版导入同一行多条拆分不完整。需求写明有词性时拆开。`go vi. 去 eat vt. 吃`、`in prep. 在……里 on prep. 在……上`、`I pron. 我 you pron. 你`、`China n. 中国 Japan n. 日本` 仍合成一条；`go v. 去 eat v. 吃` 只剩 `eat=吃`，`go` 丢失。
- 背诵版导入在英文单独成行时，换行释义被配给下一个词。`apple` / `n. 苹果` / `苹果树` / `banana` / `n. 香蕉` 解析为 `apple=苹果`、`banana=苹果树`。
- 背诵版导入遗留的错位和截断（HEAD 同样存在）：`Listen.` / `听。` 变成 `Liste`，`Again.` 变成 `Agai`；`art` / `艺术` / `cat` / `猫` 变成 `cat=艺术`，表格里的 `art` 同样错位；`TV` / `abbr. 电视`、`clothes` / `pl. 衣服` 把 `abbr.`、`pl.` 当英文；`cat` / `/kæt/ n. 猫` 整条丢失。
- 老师换账号后看到上一个老师的作业。`TeacherHomeworkService.loadFromApi` 和 `TeacherReviewService.refresh` 没有校验响应是否属于当前账号。实测老师 2001 的作业和点评请求在途时退出并登录新老师，迟到响应返回后，新老师作业页显示 2001 的作业，点评缓存也是 2001 的记录。点评页首次打开会重新拉取，若点评页已打开则同样会显示旧数据。
- 游戏开局词集列表不符合需求。需求要求按「待完成作业 → 课本/词库单元 → 最近玩过 → 练习兜底」排列。实测 Matchy 选词集只有「老师作业」和「课本」两类，没有「最近玩过」和「练习兜底」；`game_lobby_page.dart` 取全部作业，已交作业也排在最前。

测试缺陷：
- 重复提交缺少连点用例。只有商城兑换在请求返回前再次触发。以下写入口只点了一次，或只验证了服务端幂等：
  - 学生作业页「交作业」「撤回交作业」；「我的作业」里的「交作业」「撤回交作业」（`mine_page.dart` 的 `_markComplete`、`_markUncomplete` 请求进行中没有禁用或进行中提示）。
  - 老师「布置作业」提交、作业详情「确认放行」跟读、点评详情「提交点评」（现有用例是别人先点评后再提交）。
  - 老师用户页「确认发放」积分、「积分记录」页「提交」调分。
  - 老师新建词集、新建分组。
  - 学生和老师「提交反馈」。
  - 后台添加用户、调整积分、新增礼品、标记已发放、教材确认导入、新建教材/单元/词条、AI 对话新增分类/话题/场景。
- 老师词集（`teacher_ui_test.dart`「老师我的页菜单都能打开」）：没有失败结果，例如不选词时的「请至少选择 1 个词」或加载失败后的重试；删除词集确认框没有取消后词集仍在的断言。
- App 更新配置（`pages.spec.ts`「安卓和 iOS 更新保存后重新进入仍是刚提交的内容」）：后台只有成功保存，没有「请填写版本号」或「开启前请填写 APK 下载链接」等失败结果。
- 协议管理（`pages.spec.ts` 协议用例）：没有清空后保存看到「请填写标题、日期和正文」且原内容不变的失败结果。
- AI 陪练（`student_ui_test.dart` 的 `waitForChatPageResult`、`sendFreeTalkAndSeeResult`）：回复和任意轻提示二选一即通过，失败分支不核对失败文案。应固定一种环境，分别断言回复内容或具体失败文案。
- 测试环境未隔离第三方：`server/tests/conftest.py` 和 `server/scripts/run_ui_test_api.py` 仍读取本机 `server/.env`。本机配置了生产 OSS bucket `cici-english-media` 和 `cici/` 前缀，两次启动都把默认游戏封面写到了 `cici/games/covers/match_default.jpg` 和 `blast_default.jpg`；对话、TTS 和未替换的口语评测也会调用真实云服务。
- 背诵版导入用例（`test_recite_import.py`）没有覆盖上面产品缺陷中的输入，这些退化在全绿时漏过。
- 老师换账号隔离用例只覆盖布置页词集和名册，没有覆盖作业列表和点评列表的迟到响应。
- `app/test/session_guard_test.dart` 不在 `docs/UI_E2E.md` 和 `.github/workflows/ui-e2e.yml` 的执行命令里。
- `docs/DELIVERY_COVERAGE.md` 补测提示仍写「学生端无点评正文页」，与现有「学生查看老师点评」不一致。

需求待确认：
- 协议发布后的持久性：现在后台「保存并发布」写入 `website/legal`，`deploy/apply_release_tarball.sh` 每次后端发布都用仓库内容覆盖 `website/`。可能的问题是运营改过的协议在下次发版后被还原。建议明确协议以仓库为准还是以后台发布为准，后者需在发布时保留该目录。
- 旧版 App 点评：`recording_version` 可选，不传时不校验录音是否已被重录。可能的问题是旧版老师端仍会把评语和积分记到新录音上。建议明确兼容期限，或到期后强制校验。
- 旧口音设置：旧版保存的 `general` 以前迁成全球，现在落到默认英式。可能的问题是老用户的口音选择被改变。建议明确旧值的迁移规则。
- 跟读分取值：作业过关保留历次最高分，老师点评和学生点评显示最近一次录音的分数。可能的问题是同一词过关状态和点评分数看起来矛盾。建议明确两处是否需要统一口径。
- 首次作答上报失败：首次答错的上报失败后只提示「练习结果未同步」，之后重做答对会被记成首次作答。可能的问题是正确率偏高。建议明确上报失败时是否重试或暂存。
- 释义修正删除项：`gloss_fix_data.json` 删除了 `cut.into pieces / 将……切成碎片`，同单元没有对应的替换词条。可能的问题是删掉一个有效短语。建议确认该单元是否已有 `cut into pieces`。
- 点评重录后刷新失败：服务端返回「学生已重新录音」后，若重新拉取失败，页面仍提示「已换成新录音」并显示旧录音。建议明确此时提示刷新失败。

未覆盖 / 残余风险：
- 真机 / 人工清单全部未签收：安装、麦克风权限、示范音、真实口语打分、录音回放、AI 陪练语音、游戏手感、弱网、更新安装、头像和礼品图显示。
- 真实第三方云服务的成功路径未覆盖；口语评测和录音存储在自动化中使用替身。
- 本地无 ECDICT，音标和释义的词典补全用替身验证。
- 旧版 App 仍按 80 分判断跟读过关，需要更新 App。
- `PointsMallService` 的待发放数刷新同样没有账号校验，未做运行复现。
- 游戏词集列表的排列和默认选中上次玩过的词集没有 UI 用例。
- 发版闸门：Deploy ECS 在后端变更时先跑 pytest，失败不部署；只改 admin 时只做构建，不跑测试；App 和后台 UI 自动化只手动触发，不作为发版闸门。发布包会带上 CI 中 pytest 生成的 `server/tests/.tmp` 测试库。
- 缺交付级测试的部分应交回 delivery-tests 补齐。

结论：不可交付
