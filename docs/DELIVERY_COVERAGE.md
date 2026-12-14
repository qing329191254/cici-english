# 交付测试覆盖表

对照 [REQUIREMENTS.md](../REQUIREMENTS.md)。先做风险扫描，再填功能行。  
状态只使用：已覆盖 / 未覆盖 / 环境不具备 / 不纳入。

测试一律打本地隔离库，不登录生产学生/老师号（单设备登录会踢会话）。

## 风险扫描

| 风险 | 是否适用 | 原因 | 对应测试 |
|------|----------|------|----------|
| 登录与会话 | 适用 | 学生/老师单设备 JWT；管理员可多端；禁用与改密作废会话 | `server/tests/test_auth.py`、`server/tests/test_delivery_session.py`、App `login_ui_test.dart`、后台 `login.spec.ts` |
| 角色权限 | 适用 | 学生 / 老师 / 运营后台三种角色 | `server/tests/test_delivery_gaps.py`、`test_delivery_session.py`、后台登录越权 |
| 多租户 / 数据隔离 | 适用（按账号隔离，无班级租户） | 学生只能看自己的作业、积分、兑换；老师只管自己发出的作业 | `test_homework.py`、`test_delivery_homework.py`、`test_delivery_mall.py` |
| 数量 / 账务 | 适用 | 积分余额、流水、作业交卷 +5、商城扣分与库存 | `test_points.py`、`test_homework_points.py`、`test_delivery_mall.py` |
| 并发与超卖 | 适用 | 礼品库存、积分余额、交作业只发一次分、唯一手机号 | `server/tests/test_delivery_concurrency.py` |
| 幂等 / 重复提交 | 适用 | 交作业重复提交、兑换库存耗尽、订单重复发放 | `test_homework_points.py`、`test_delivery_mall.py`、`test_delivery_concurrency.py` |
| 支付或外部回调 | 不纳入 | 需求明确不做 App 内支付开通 | — |
| 上传与媒体 | 适用 | 头像、礼品图、作业录音、签名媒体 URL | `server/tests/test_delivery_media.py` |
| 导入导出 | 适用 | 运营后台教材导入；老师词集无文件导入 | `server/tests/test_delivery_import.py`、后台导入闭环 |
| 实时通道与对局 | 适用 | `/ws/games` 房间制 Matchy / 星词突击 | `server/tests/test_delivery_games.py`、App `z_closed_loop_ui_test.dart` |
| 第三方云能力 | 适用 | TTS / 口语评测 / DeepSeek / OSS；未配置须失败关闭 | `test_delivery_gaps.py`、`test_delivery_media.py` |
| 删除与级联 | 适用 | 删作业、删词集、删教材、删用户、撤销导入 | `test_delivery_homework.py`、`test_delivery_import.py`、后台一次性增删 |
| 时间规则 | 适用 | 在线 TTL 60s、导入撤销 30 分钟、App 版本比较、已完成作业 30 天归档 | `test_delivery_session.py`、`test_delivery_import.py`、`test_delivery_admin_ops.py` |
| 限流 | 不纳入 | 需求与实现均未做接口限流 | — |

性能压测、容量规划默认不纳入。

## 功能覆盖

| 需求条目 | 成功闭环 | 对账侧 | 失败 / 权限 | 适用风险 | 接口 | UI | 状态 |
|----------|----------|--------|-------------|----------|------|----|------|
| 登录 / 退出 / 角色分流 | 学生进学习 Tab，老师进作业 Tab，运营进后台概览 | 刷新后会话仍在；学生/老师再登录踢旧 JWT | 错密、空表单、学生/老师不能进后台、禁用账号 | 登录与会话；角色权限 | `test_auth.py` `test_delivery_session.py` | `login_ui_test.dart` `login.spec.ts` | 已覆盖 |
| 单设备登录 | 新登录后旧 token 调 `/auth/me` 401 | 新 token 仍可用 | 被踢旧会话、禁用后旧 token 失效 | 登录与会话 | `test_auth.py` `test_delivery_session.py` | 本条不做 UI | 已覆盖 |
| 运营添加/禁用/删除账号 | 新账号可登录；禁用后不能登录；删除后读不到 | 后台列表出现该账号 | 重复手机号、学生调管理接口 403 | 角色权限；删除与级联；并发唯一占用 | `test_delivery_gaps.py` `test_delivery_concurrency.py` | `pages.spec.ts` | 已覆盖 |
| 教材词库给学生用 | 学生 `GET /books` 看到种子册与单元词 | 运营导入后学生侧能读到新词；撤销后消失 | 未登录 401；坏文件不写库 | 导入导出；删除与级联 | `test_delivery_gaps.py` `test_delivery_import.py` | App 教材目录；后台导入闭环 | 已覆盖 |
| 老师词集 | 创建词集、写入词条、再读仍在 | 布置作业时可选用该词集 | 学生不能进老师词集；空收件人不能布置 | 角色权限；删除与级联 | `test_delivery_gaps.py` `test_delivery_homework.py` | 老师词集管理 | 已覆盖 |
| 作业布置 / 完成 / 进度 | 老师布置后学生列表出现；交作业后老师完成人数 +1 | 学生再拉列表 `done=true`；老师详情 `completed_count` | 未布置给你 403；学生不能布置；空学生 422 | 角色隔离；幂等 | `test_homework.py` `test_delivery_homework.py` | `z_closed_loop_ui_test.dart` | 已覆盖 |
| 交作业积分 | 首次 +5，流水一条「交作业 · …」 | 学生 `/auth/me` 与流水一致；撤回再交不加第二次 | 并发连交仍只发一次分 | 数量/账务；幂等；并发 | `test_homework_points.py` `test_delivery_concurrency.py` | 学生交作业 UI | 已覆盖 |
| 跟读录音与点评 | 录音进入待点评；老师写评语并发回 | 老师待办减少；学生积分按点评变动 | 未布置不能交录音；其他老师不能点评；OSS 未配置 503 | 上传；角色权限；数量 | `test_delivery_homework.py` `test_delivery_media.py` | `suggested_ui_test.dart` 老师提交点评；真机录音 | 接口与老师点评 UI 已覆盖；真机录音未覆盖 |
| 学习记录 / 收藏 / 口语报告 | 写事件、收藏、低分词后报告能读到 | 刷新列表仍在；取消收藏后消失 | 未登录 401 | 删除与级联 | `test_study.py` `test_delivery_study.py` | 收藏搜索空态；报告空态 | 已覆盖 |
| 老师调分 | 余额与流水同时变化 | 学生再读余额；老师调分记录可见 | 学生不能调分；扣成负数失败 | 数量/账务；角色权限 | `test_points.py` `test_delivery_mall.py` | 老师发积分 UI | 已覆盖 |
| 积分商城兑换与核销 | 兑换成功扣积分、库存 -1、订单待发放；后台标记已发放 | 学生订单状态变已发放；流水「兑换：…」 | 积分不足、库存不足、下架礼品、重复发放 | 数量；并发超卖；幂等 | `test_delivery_gaps.py` `test_delivery_mall.py` `test_delivery_concurrency.py` | 学生兑换 UI；后台发放 | 已覆盖 |
| AI 陪练 / 语音 | 已配置时至少失败关闭或真实上游；未配置 chat/tts 503 | 状态接口 `configured` 与调用结果一致 | 未登录 401 | 第三方云能力 | `test_delivery_gaps.py` | 对话入口；真机麦/喇叭 | 失败关闭已覆盖；真实云成功未覆盖 |
| 在线状态 | 心跳后目录显示 studying/gaming/idle；超时变 offline | 另一账号目录看到同一状态 | 未登录不能拉目录 | 时间规则 | `test_delivery_session.py` | 老师用户筛选 | 已覆盖 |
| Matchy 房间对局 | 建房、邀请、开局、双方完赛、按用时排名 | 同房成员收到同一 `room.result` | 无 token 不能连 WS；非房主不能开局；词不够不能建房；房主离开解散；学习中邀请被拒 | 实时对局 | `test_delivery_games.py` | 学生 Matchy 点卡片最短完赛 | 已覆盖 |
| 星词突击房间对局 | 开局后权威计分 +5/-2、先到先得、倒计时结算 | 同房看到同一分数与排名 | 开局倒计时内射击不计分；被抢走 `taken`；中途离开他人可结算 | 实时对局 | `test_delivery_games.py` | 学生星词突击开局射击正确目标后等到「时间到」 | 已覆盖 |
| 游戏不改账户积分 | 对局结算后 `/auth/me` 积分与流水不变 | 与需求「游戏加分待确认」一致 | — | 数量/账务 | `test_delivery_games.py` | 本条不做 UI | 已覆盖 |
| 意见反馈 | 学生提交后后台列表出现原文 | 后台刷新仍在 | 空内容失败 | 角色权限 | `test_delivery_gaps.py` | App 提交成功；后台列表 | 已覆盖 |
| App 更新配置 | 运营保存版本后 `GET /app/version` 按当前版本返回 none/optional/forced | 后台再读同一配置 | 学生不能改配置；非法 platform 400 | 时间规则 | `test_delivery_admin_ops.py` | 后台更新表单；`suggested_ui_test.dart` 可选/强制弹窗 | 已覆盖 |
| 协议管理 | 运营读取协议正文 | 公开静态页另见官网 | 学生不能改协议 | 角色权限 | `test_delivery_admin_ops.py` | 后台协议页；App 协议页 | 已覆盖 |
| 个人资料 / 改密 / 注销 | 改昵称班级后 `/auth/me` 仍在；改密后旧 token 失效、新密码可登录 | 刷新资料仍是新昵称 | 旧密码错误；管理员不能自删 | 登录与会话 | `test_delivery_session.py` `test_delivery_gaps.py` | `suggested_ui_test.dart` 改昵称与改密重登 | 已覆盖 |
| 系统学习流程 | 进入本轮流程并完成卡片标记 | 学习记录能读到事件 | 空薄弱词本只提示不进空页 | 无 | `test_study.py` `test_delivery_study.py` | `suggested_ui_test.dart` 走完卡片、复习并看到本轮结果 | 已覆盖 |
| 音标与示范音 | 单词卡展示音标并可点示范音 | 配置关闭时 TTS 503 | 未登录不能调 TTS | 第三方云能力 | `test_delivery_gaps.py` `test_delivery_media.py` | `suggested_ui_test.dart` 断言 music 音标并点「英」；真机听音 | 失败关闭与音标入口已覆盖；真机听音未覆盖 |
| 跨书搜词 / 词集上传表格 | 需求写了搜词看多书、老师上传表格 | — | — | 导入导出 | — | — | 未覆盖：当前客户端未见对应入口 |
| 明确不做 | — | — | — | 支付；班级群；聊天；随机匹配；全局排行榜 | — | — | 不纳入 |

## 补测提示

写完并跑通后填写。必须补未清空前，不能报本 skill 完成。

| 类别 | 项目里的具体缺口 | 不补会漏什么 | 建议做法 | 用户决定 |
|------|------------------|--------------|----------|----------|
| 必须补 | 无。本轮已修并发超卖/超兑/重复发分/重复手机号、学习中邀请、导入撤销时区比较，并收紧目录、兑换失败文案、Matchy 点卡、星词突击射击、收藏空搜等断言。本地重跑：pytest 77 通过，Flutter UI 41 通过，后台 e2e 27 通过。独立七层验收尚未重跑，不能据此报可通过。 |  |  | 本轮已修并本地重跑 |
| 建议补 | 系统学习从卡片标记走到复习题并看到本轮结果 | 只会进卡片，复习分流和结算坏了 UI 仍可能绿 | App UI 走完一轮系统学习 | 已补 |
| 建议补 | 老师听录音、写评语并发回，学生侧看到点评 | 点评接口绿但 App 发回失败时老师端发现不了 | 隔离库造一条待点评后走老师 UI；OSS 未配则标环境不具备 | 已补。学生端无点评正文页，用积分和流水对账 |
| 建议补 | App 可选/强制更新弹窗按版本配置出现 | 后台能保存，学生端可能不弹或误强制 | 隔离 API 改版本配置后启动 App 看弹窗按钮 | 已补 |
| 建议补 | 设置里改密成功后旧会话失效、新密码能登录 | 接口已测，App 表单提交失败会漏 | 用一次性学生号走设置改密再登录 | 已补 |
| 建议补 | 房间里房主踢人后对方离开、名单更新 | 接口已测踢人，房间页按钮可能没接上 | 两学生 UI 或继续只保留接口 | 已补。房主走 App UI，被邀请方走本地 WS |
| 建议补 | 老师新建分组保存成功并出现在名册 | 现在只测打开/取消新建分组 | 老师 UI 建一次性分组后删除 | 已补 |
| 建议补 | 学生改昵称后「我的」页显示新名字 | 接口已测资料回写，页面可能不刷新 | 一次性学生号改昵称 | 已补 |
| 建议补 | 卡片学习页断言种子词音标，并点示范音按钮 | 音标字段或发音入口丢了，学习页仍能打开 | UI 断言 `displayIpa` 文本；TTS 未配置时期望失败提示 | 已补 |
| 可不补 | 支付、限流、班级群、聊天、随机匹配、排行榜、游戏加分待确认、真机手感/弱网/安装 | 需求不做或只影响观感，已列入真机清单 | 不纳入自动化通过结论 | 不纳入 |
| 可不补 | 跨书搜词、老师词集上传表格、后台云密钥配置页 | 当前仓库未见对应入口或页面 | 功能落地后再补 | 不纳入 |

## 真机 / 人工

- [ ] Android / iOS 安装或打开到登录页
- [ ] 学生完成一次卡片学习，学习记录有新增
- [ ] 跟读：麦克风权限、示范音、口语打分、录音回放
- [ ] AI 陪练：ASR + 播报在真机可听可说
- [ ] Matchy / 星词突击：点击跟手、横竖屏、爆炸/反弹观感
- [ ] 弱网或断网时交作业、兑换、进房有失败提示，不把失败当成功
- [ ] 可选更新与强制更新安装路径
- [ ] 头像 / 礼品图在 OSS 可用时能显示
- [ ] 应用内更新包升级（发版时）

没有对应设备时以上标未签收，不能用无头测试代替真机结论。
