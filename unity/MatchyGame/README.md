# Matchy（对对碰）— Unity 小游戏

主 App 仍是 Flutter；**只有游戏**用 Unity 做。  
本工程实现 Matchy 玩法：全部明牌、中英配对消除、BGM/音效、选中框换皮。

## 你需要先安装

本机当前 **还没有 Unity**。请先安装：

1. [Unity Hub](https://unity.com/download)（也可用 `winget install Unity.UnityHub`）
2. 在 Hub 里安装 **Unity 6** 或 **2022 LTS**（勾选 Android Build Support）
3. Hub → Open → 选择本目录：`D:\demo\cici-english\unity\MatchyGame`

首次打开会导入 Package，等编译完成。

## 怎么运行

1. 打开任意空 Scene（或新建）
2. 直接点 **Play**  
   - 已有 `MatchyBootstrap`，进 Play 会自动创建游戏
3. 把 `Assets/Resources/UI` 里的卡面/边框 Sprite 拖到 `MatchyGameController` 的皮肤字段（可选）  
   - 不拖也能跑（程序色块底）
4. Audio 可从 `Assets/Resources/Audio` 拖到 Controller / Audio 组件

## 和 Flutter 对接（下一步）

推荐流程：

1. Unity 里 `File → Build Settings → Android` 导出 **Android Library / Export Project**
2. Flutter 侧用 `flutter_unity_widget` 或独立 Activity 打开 Unity
3. Flutter `games_page` 点 Matchy 时跳进 Unity；返回时 `finish()` 回到 Flutter

当前 Flutter 已加启动入口占位：若本机还没打出 Unity APK/库，会提示先完成 Unity 构建。

## 换好看皮肤

不必再手搓 CSS：

1. Unity Asset Store / itch.io 搜 `GUI card frame` / `casual UI pack`
2. 导入后把 9-slice 边框赋给 `frameSprites` / `selectedSprite` / `cardBgSprite`
3. 选中框用金色或完全不同色系，避免和未选中撞色

## 目录

```
Assets/Scripts/Matchy/   玩法脚本
Assets/Resources/UI/     卡牌贴图（从 Flutter 拷过来的初版）
Assets/Resources/Audio/  音效 BGM
```
