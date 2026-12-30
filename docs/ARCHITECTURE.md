# 知息架构

知息在 iPhone 和 Apple Watch 上分别读取、计算和展示健康数据。两端通过 WatchConnectivity 交换睡眠摘要和饮品记录。表盘组件独立查询手表上的 HealthKit。**排查两端差异时，先确认读取设备、样本时间和数据来源。**

```mermaid
flowchart TB
    PH["iPhone 本机 HealthKit"] -->|心率、HRV、睡眠| P["CalmPhone"]
    WH["手表本机 HealthKit"] -->|心率、HRV、睡眠| W["CalmWatch"]
    WH -->|静止心率、SDNN| G["CalmGlance 表盘"]
    P -->|睡眠摘要| W
    W -.->|请求更新睡眠| P
    P <-->|各自录入的饮品摘要| W
    W -.->|请求刷新时间线| G
    W -->|本地提醒| N["系统通知中心"]
```

实线表示数据流，虚线表示请求。图中只画知息发起的交互。Apple 健康在设备间如何同步由系统管理，知息没有自己的健康数据服务器。

## 从哪里读代码

| 运行目标 | 入口与职责 | 权限边界 |
| --- | --- | --- |
| [CalmPhone](../Phone/CalmPhoneApp.swift) | 冷启动进入压力页。显示趋势、睡眠分期和饮水记录，向手表提供睡眠摘要 | 按功能申请读取心率、SDNN、静息心率和睡眠。睡眠可请求后台交付 |
| [CalmWatch](../App/CalmWatchApp.swift) | 三个主页面共用健康与睡眠状态，负责压力、HRV 和饮水提醒 | 本机申请健康读取及通知权限。心率与 SDNN 可请求后台交付，RMSSD 单独授权 |
| [CalmGlance](../Widget/CalmGlance.swift) | 两个 WidgetKit 时间线提供器，轻点跳回手表应用 | 只查询可读样本，不弹授权框。压力组件只用静止心率，无法核对睡眠和 HRV |

两个应用都只读 HealthKit。记录饮品无需健康权限。授权请求完成只表示流程结束，空结果可能来自无记录或读取受限。日志、通知和表盘的可见范围见[隐私说明](../PRIVACY.md)。

**构建 SDK 与设备版本分开看。** [Xcode 工程](../CalmWatch.xcodeproj/project.pbxproj)的最低部署版本是 iOS 17、watchOS 10。源码引用了 27 版 SDK 的接口，构建环境见[安装说明](INSTALL.md#准备-xcode)。运行时通过 `#available` 控制新版睡眠授权起点查询和手表 RMSSD 读取。RMSSD 只供查看，综合提醒使用的 HRV 指标是 SDNN。

## 压力从读数到提醒

1. **读本机记录。** [HealthSignalReader](../SharedHealth/HealthSignalReader.swift) 用 `heartRate` 的 `sedentary` 元数据筛出静止心率。每日静息心率 `restingHeartRate` 只供单独查看。两端各自读取实测 SDNN，不通过配对通道交换心率或 HRV。
2. **先显示心率。** [手机压力页](../Phone/HistoryView.swift)并发查询心率、HRV 和补充授权状态。心率先到即可显示，取消标记和 `loadID` 拦截过期结果。[手表健康状态](../Health/WatchHealthStore.swift)独立刷新心率与 HRV，串行处理重叠的心率查询。同日已加载完整历史时，返回前台只替换最近两个自然日的心率记录。若旧历史或授权范围有变，手动「刷新健康记录」可重读整个范围。
3. **分开计算数字与状态。** [PulseEstimate](../Core/PulseEstimate.swift) 按来源和时间去重，丢弃同键冲突值。至少 7 个可比日期才计算参考值，个人中位数对应 50。[LivePressure](../Core/LivePressure.swift) 控制时效。心率满 15 分钟后只能显示「上次参考」，满 2 小时隐藏数值。已知睡眠及醒后保护时段会暂停比较。
4. **发送前重新核对。** [PressureAssessment](../Core/PressureAssessment.swift) 要求三个连续窗口心率偏高、同期同来源 SDNN 一致偏低，且[最近睡眠](../Core/PressureSleep.swift)可比、没有明显偏低。[PressureNotice](../Core/PressureNotice.swift) 要求至少一次测量晚于开启时间，发送时心率距今不足 15 分钟、SDNN 距今不足 20 分钟。按 SDNN 测量时间去重，另检查提醒间隔。显示数字本身不触发通知。[低 HRV 提醒](../Core/LowHRVMonitor.swift)另有独立的连续低值判断和处理进度。

| 触发点 | 代码实际做什么 |
| --- | --- |
| 手表应用在前台，或手机压力页可见 | 进入时读取，随后[每 6 分钟复查](../SharedHealth/PressureUpdates.swift)。HealthKit 变更可提前触发读取。复查不会启动传感器 |
| 系统后台交付 | 手机为睡眠请求 `.immediate`，手表按需为心率、SDNN 请求 `.hourly`。实际交付由系统安排，逾期样本跳过综合提醒 |
| 表盘时间线 | 压力状态在测量满 15 分钟时安排空条目，HRV 在满 6 小时时安排空条目。请求重载时间线不保证立刻刷新 |

## 睡眠如何只保留一晚

两端复用 [SleepHealthReader](../SharedPhoneSleep/SleepHealthReader.swift)，查询今天及此前 23 个本地自然日内可读的记录。**本机选来源和跨设备选摘要分两步进行。**

- [MainSleepSessions](../Core/MainSleepSessions.swift) 按数据来源分组，手动和自动记录分开。按时间边界扫描重叠片段，同一分钟只计一次，按醒来日选择记录。[SleepScore](../Core/SleepScore.swift) 在六项齐全时给出总分。
- [SleepRecordMerge](../Core/SleepRecordMerge.swift) 在手表上按当地日历重新计算醒来日。同日只取一条，跨午夜的两份记录若重叠达到较短时段的 75%，也视作同一晚。优先看主睡眠、完整性、自动记录和分期质量，条件相当时选手表。不会拼接两端分钟数或挑更高的分数。

### 刷新失败时看哪一层

[WatchSleepInbox](../Health/WatchSleepInbox.swift) 分别维护本机和手机的结果。手表进入前台可刷新本机，睡眠详情还会请求手机更新。手动刷新可跳过本机 60 秒复查间隔。本机查询限时 12 秒，手机即时回复限时 10 秒，两条路径独立完成。

| 情况 | 处理方式 |
| --- | --- |
| 手机即时回复与应用上下文先后抵达 | [PhoneSleepSync](../Phone/PhoneSleepSync.swift) 使用同一份 [PhoneSleepSnapshot](../SharedPhoneSleep/PhoneSleepSnapshot.swift)。[SleepSyncState](../Core/SleepSyncState.swift) 只接受更新的 `generatedAt`，直接回复还须匹配当前请求。饮品更新携带的旧睡眠摘要不会结束新请求 |
| 手动刷新遇到可重试的通信错误 | 会话已激活且手机应用已安装时，用 `transferUserInfo` 排队一个 `requestSleep` 请求。手机稍后通过应用上下文提供摘要。提交成功只代表已交给系统 |
| 手机锁定或查询失败 | 保留已有摘要。手机识别到健康数据库锁定后，在收到受保护数据可用通知时重试 |
| 查询成功但结果为空 | 替换该端的旧结果，另一端仍可补全。手机传输每晚统计和来源名称，逐段分期时间线 `stageSpans` 留在读取设备 |

## 饮水如何离线记录与撤销

[JournalStore](../Journal/JournalStore.swift) 只将本机录入写入受文件保护的 JSON。原子写入成功后才更新内存并触发发布。读取失败时阻止覆盖，撤销须匹配本机最新一杯的 UUID。

[DrinkBridge](../Journal/DrinkSnapshot.swift) 双向发布今天和此前 7 个自然日的本机饮品，目标由手表提供。接收方替换对端快照，合并显示时只接受 1–10,000 mL 的对端记录，按 UUID 去重，本机记录优先。对端记录不写回本机日志，也不会再发回原设备。因此撤销只需发布不含该杯的新快照，离线期间两端合计可能不同。

**修改同步协议时保留其他模块的键。** 睡眠和饮品共用两端各自的 `WCSession` 代理。发送前从当前 `applicationContext` 取出字典，只更新 `sleepSnapshot` 或 `zhixi.drinks.v1`。整包替换成单个模块的字典会丢掉另一个模块的最新摘要。

[手表饮水提醒](../Journal/HydrationReminderView.swift) 根据合并后的最新一杯重新排程。默认间隔 120 分钟，窗口为 09:00–19:00，超过截止时间顺延至次日开始，已过期的提醒不补发。手机记录抵达手表后才会影响排程。

## 修改后如何验证

[Swift Package](../Package.swift) 将纯计算和日志存储拆成 `CalmCore` 与 `CalmJournal`。在项目根目录运行 `swift test`，或用 `swift test --filter SleepSyncStateTests` 单独复现消息乱序。

| 变更范围 | 优先阅读的回归测试 |
| --- | --- |
| 参考值与通知 | [显示时效](../Tests/LivePressureTests.swift) · [心率基线](../Tests/PulseEstimateTests.swift) · [综合提醒](../Tests/PressureAssessmentTests.swift) |
| 睡眠与同步 | [本机分段](../Tests/MainSleepSessionsTests.swift) · [跨端择优](../Tests/SleepRecordMergeTests.swift) · [回复乱序](../Tests/SleepSyncStateTests.swift) |
| 饮水与提醒 | [离线合并和写入失败](../Tests/JournalDrinksTests.swift) · [跨日排程](../Tests/HydrationReminderScheduleTests.swift) |

[手表界面测试](../UITests/WatchFlows.swift)覆盖页面、授权入口和交互。真实健康授权、锁屏后恢复、后台交付、断连重连和表盘刷新仍需在配对设备上验证。计算细节见[算法指南](GUIDE.md)，提交前检查见[贡献指南](../CONTRIBUTING.md)。
