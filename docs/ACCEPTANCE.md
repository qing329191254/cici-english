七重验证报告
- 验收方式：独立 Agent / 新对话
- 交付档位：完整（仓库 AGENTS.md 没有「交付档位」行，按完整档）
- 变更范围：工作区干净，HEAD = origin/master = 6efd4a0（与远端一致，无未提交、无未推送）。本次为项目整体验收，不是增量验收。自上一份验收报告后新增提交涉及 iOS TestFlight 同步、APK 下载页、官网下载页文案、正式图标等。
- UI 自动化：工具=Flutter `flutter test`（本机无模拟器，widget/UI 测试打本地隔离 API `http://127.0.0.1:8000`）与 Playwright（本机 Chrome，后台 `http://127.0.0.1:5174`）。用户路径=登录成败与协议取消；学生作业/教材/学习模式/复习/对话/游戏大厅/我的页/设置/商城兑换成功与三条失败/空薄弱词本/系统学习结果/改密重登/注销；老师作业/布置/详情/点评待办/用户名册/我的/退出；闭环：学生交作业后老师完成人数 +1、兑换后积分减少且订单待发放、老师布置后学生首页可见、老师发分后学生余额流水同步、Matchy 配对完成、星词突击时间到；后台登录越权、账号增删调分重置、教材增删导入、商城上下架兑换发放、协议回读、安卓更新回读、AI/游戏改名、反馈闭环、退出确认。结果=Flutter 全绿；后台 e2e 28 条中 27 通过 1 失败（iOS 更新回读）。
- 是否只测了主流程或页面巡检：否

1 静态门禁：通过 — `app` 下 `flutter pub get` 成功；`flutter analyze` 退出码 0，No issues found。`admin` 下 `npm run build` 退出码 0，✓ built（仅有 chunk 体积提示，非失败）。服务端虚拟环境为 Python 3.11.15，`requirements-dev.txt` 只有 pytest 与 pytest-asyncio，未另造 lint。`website` 只有静态 HTML，无构建脚本，记未覆盖。
2 自动化测试：失败 — `server\.venv\Scripts\python.exe -m pytest -q --tb=line` 退出码 0，93 passed。Flutter：`widget_test.dart + login_ui_test.dart` 11 passed；`student_ui_test.dart` 13 passed；`suggested_ui_test.dart` 11 passed；`z_closed_loop_ui_test.dart` 6 passed；`teacher_ui_test.dart` 6 passed（均退出码 0，本机本次未出现上一份报告点名的清理挂起）。`admin` 下 `npm run test:e2e` 退出码 1，27 passed / 1 failed。失败用例：`pages.spec.ts:552 › 安卓和 iOS 更新保存后重新进入仍是刚提交的内容`，断言 `getByLabel('现在要推的构建号')` 在 iOS 表单中不可见（timeout 15s）。证据：`admin/src/views/AppReleaseView.vue` 的 iOS 分支已无「现在要推的构建号」输入框，构建号改为 App Store Connect 同步的只读展示（见近期 TestFlight 同步提交），测试脚本未跟进产品改动。该用例承担覆盖表「App 更新配置」行的 iOS 后台回读结论，属在范围内行的结果缺失。
3 冒烟：通过 — 本地隔离库上的 UI 自动化走通主干：学生同意协议后进入学习页并看到「老师作业」；错密停在登录页；学生交卷看到「已交作业，+5 积分」，撤回再交不再出现第二次 +5，老师详情看到「已完成」；兑换后订单待发放，再兑看到「库存不足」且订单仍一条；老师布置后学生首页看到该标题；老师发分后学生看到新余额和事由；管理员进入概览，退出确认后回到登录页。冒烟只说明主干没断。
4 真功能对账：通过 — 抽查的交作业积分（+5 与流水「交作业 · …」）、兑换扣积分与库存 -1、老师调分余额与流水同步、后台导入后学生 `/books`、系统学习后的学习记录与 `/study/events`、学生/老师在界面提交的反馈原文，均来自本地隔离 API，非写死数据。需求写明本版不做的跨书搜词、老师在 App 内上传表格、后台配置云密钥，覆盖表标为不纳入。
5 回归：通过 — 本次为项目整体验收，已重跑 server pytest、Flutter UI（widget/login/student/suggested/teacher/z_closed_loop）、后台 e2e。除第 2 层点名的 iOS 更新回读用例外，其余断言无失败。范围覆盖 TestFlight 同步、APK 下载页、官网文案、图标更换可能影响的旧路径。
6 异常与权限：通过 — 界面或接口对上了错密、空表单、学生/老师不能进后台、禁用后 403、改密后旧 token 401、积分不足、库存不足、下架、扣成负数、交作业只发一次分、并发超卖与唯一手机号（`test_delivery_concurrency.py`）。覆盖表要求的空反馈看到「请填写反馈内容」且后台条数不变、空薄弱词本看到「暂无薄弱词」并留在学习页，本次执行通过。学生和老师号只登录本地隔离库，未登录生产。
7 发版后签收：不适用 — 本次未部署、未出安装包。生产仅做健康检查口径未变；未登录生产学生/老师账号。

失败项：
- `admin/e2e/pages.spec.ts:552 › 安卓和 iOS 更新保存后重新进入仍是刚提交的内容`（iOS 分支）：`getByLabel('现在要推的构建号')` 不可见，timeout 15s。Android 分支在该用例内通过。

产品缺陷：
- 无。iOS 更新表单移除「现在要推的构建号」输入框、改为 TestFlight 同步只读展示，是近期提交里有意的产物改动，符合需求方向，不记产品缺陷。

测试缺陷：
- `admin/e2e/pages.spec.ts` 的 `saveReleaseAndReread` 对 iOS 分支仍断言 `getByLabel('现在要推的构建号')` 可见且可编辑，但产品已将该字段改为 App Store Connect 同步的只读构建号展示（`AppReleaseView.vue` iOS 分支）。脚本未跟进产品改动，导致覆盖表「App 更新配置」行的 iOS 后台回读 UI 结论缺失（android 回读仍由该用例覆盖；接口侧 `test_delivery_admin_ops.py` 覆盖 android/iOS 的 `/app/version` 返回）。该用例使 `npm run test:e2e` 退出码非 0，承担第 2 层关键结论，未修复前本层不得标通过。修复方向：按当前 iOS 表单实际可编辑字段（强制更新开关、弹窗标题/说明、ASC 未配置时的备用下载链接）改写回读断言，不要改产品。交回 `delivery-tests` 补齐。

未覆盖 / 残余风险：
- 本机没有模拟器或真机，未跑设备上的 integration_test。跟读录音、麦克风权限、示范音是否听得见、口语打分和回放，不能用当前无头用例代替。
- 真机安装、横竖屏、游戏手感、弱网或断网、OSS 头像和礼品图、应用内更新包安装，未签收。
- 云端 TTS、语音识别、大模型在已配置时的成功结果未覆盖。未配置时的失败关闭有接口断言，对话页会看到失败文案。
- `website` 只有静态 HTML，无构建/测试脚本，记未覆盖。
- 本版不做或不纳入：App 内支付、班级群、聊天、随机匹配、全局排行榜、跨书搜词、老师在 App 内上传词表、运营后台配置 TTS / 口语评测 / 大模型密钥、接口限流。游戏是否给账户加分仍待确认；对局后积分不变有接口断言。
- 生产学生/老师账号按仓库红线未登录。
- Flutter UI 测试共享本地隔离库且无每用例重置，依赖文档化命令的目录顺序运行（login → student → suggested → teacher → z_closed_loop）；打乱顺序会在「我的页 530 积分」「商城暂无兑换记录」等用例上产生假失败。本次按文档顺序单文件运行均绿。建议补测时加每用例数据隔离。

结论：不可交付

理由：第 2 层 `admin` e2e 有一条在范围内行（「App 更新配置」iOS 后台回读）的用例失败且属未修复测试缺陷，承担该层关键结论；按完整档「承担第 2 层关键结论的测试没有未修复的测试缺陷」「命令通过」未满足。其余六层通过。修复点单一且明确：把 `admin/e2e/pages.spec.ts` 的 iOS 更新回读断言对齐当前 TestFlight 同步表单，交回 `delivery-tests` 补齐后重跑 `npm run test:e2e` 至退出码 0 即可重判。
