<div align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="88" height="88" alt="知息的薄荷色波纹图标">
  <h1>知息 · Clamwatch</h1>
  <p><strong>看懂一次心率变化，回顾一晚睡眠，抬腕记下一杯水。</strong></p>
  <p>Apple Watch 与 iPhone 原生应用 · SwiftUI · HealthKit · MIT</p>
  <p><a href="docs/INSTALL.md">安装到自己的设备</a>　·　<a href="docs/COMPARISON.md">与 StressWatch 和 Apple 睡眠评分对比</a>　·　<a href="docs/GUIDE.md">查看计算规则</a>　·　<a href="PRIVACY.md">隐私说明</a></p>
</div>

<p align="center">
  <img src="docs/images/watch-pressure.png" width="27%" alt="最近一条 HRV 记录及独立的压力估计">
  &nbsp;
  <img src="docs/images/watch-water.png" width="27%" alt="今日饮水进度和一键记录 250 毫升水">
  &nbsp;
  <img src="docs/images/watch-sleep.png" width="27%" alt="睡眠评分、实际时长和入睡起床时间">
</p>

知息把手表主界面留给三件事。左右滑动看 **HRV 与压力、今日饮水、睡眠**，点进去再看细节。手机负责展示趋势、分期图和判断依据。无需注册，无内购或订阅，计算在设备上完成。两端截图分别使用独立的模拟数据。

> **当前提供源码安装。** 需要 Mac、Xcode 和自己的 Apple 账户才能装到真机。仓库没有可直接点开安装的通用签名包。只想先看看界面，可以[在模拟器中加载示例数据](docs/INSTALL.md#用模拟器体验)。

## 工作时心率上去了，要提醒我吗？

假设你平时下午坐着办公时心率约为每分钟 66 次，今天开会时一度升到 89 次。知息可以先显示「心率上浮」。这一次变化本身不会触发「压力偏高提醒」。

1. **看读数的时间。** 首页大数字默认显示 Apple 健康中最近一条可读的 HRV（SDNN），单位为毫秒。也可以在设置里改为心率。下方压力状态可以随新心率变化。点开压力状态，可以看到这次使用的心率测量时间。
2. **和自己的同时段比较。** 只取苹果标为静止的心率。过去 30 天内，至少要有 7 天相近时段的记录。历史足够时，周末与非周末分开比较。
3. **提醒需要更多证据。** 开启综合提醒后，需连续三个 6 分钟时段的静止心率中位数和最新一次静止心率都明显偏高、同期同来源 HRV 一致偏低，并且有足够睡眠记录可比较、睡眠评分没有明显下降。只有单次尖峰或资料不全时，跳过综合提醒。另有独立的「低 HRV 提醒」。

在手表应用前台或 iPhone 压力页，知息每 **6 分钟**复查已有数据。它不会启动传感器，也不会从心率推算一个 HRV 数值。后台通知和表盘刷新由系统调度，可能延迟或漏报。[更新与提醒规则](docs/GUIDE.md#压力估计怎样更新) · [提醒条件测试](Tests/PressureAssessmentTests.swift)

## 为什么选知息

| 你关心的事 | 知息的做法 | 选择时还要看什么 |
| --- | --- | --- |
| 压力提示能不能解释 | 展示个人常见范围、差值、参考天数和提醒条件。源码与测试可逐项核对，也能自行修改 | StressWatch 提供百分比、习惯管理和更多报告，适合希望直接从商店安装、使用完整服务的人。[官方算法说明](https://docs.ideation.love/stresswatch/zh_cn/principle/hrv-and-realtimestress.html) · [国区商店](https://apps.apple.com/cn/app/id6444737095) |
| 睡了八小时，为什么分数不高 | 分开看睡眠时段、长中断、连续性、实睡率、REM 和深睡占比。六项等权，缺项时不凑总分 | Apple 的睡眠评分把 30 分留给就寝规律。关心长期作息时，保留这个视角很有价值。[Apple 评分说明](https://support.apple.com/zh-cn/108906) |
| 记录喝水会不会打断工作 | 一点记 250 mL 水，6 秒内可撤销。其他饮品另选种类和容量。默认从上次记录起 2 小时提醒一次，限 09:00–19:00，超时顺延 | 记录保存在知息，未写入 Apple 健康。手机记录传到手表后才会影响手表提醒 |
| 想知道数据到哪里去了 | 无开发者服务器、广告 SDK 或第三方统计。配对设备间同步睡眠摘要和近期饮品等数据 | 本地日志不提供云端账户恢复。分享截图或打开通知预览可能暴露读数。[数据流与删除说明](PRIVACY.md) |

[阅读完整对比与 72 分睡眠算例 →](docs/COMPARISON.md)

<p align="center">
  <img src="docs/images/phone-sleep.png" width="30%" alt="手机睡眠页，展示六项评分与睡眠分期">
  &nbsp;
  <img src="docs/images/phone-pressure.png" width="30%" alt="手机压力页，展示心率差值、睡眠与同期 HRV">
  &nbsp;
  <img src="docs/images/phone-water.png" width="30%" alt="手机饮水记录，展示一周趋势与饮品记录">
</p>

## 从源码安装

工程最低部署目标为 **iOS 17 和 watchOS 10**。构建需要包含 iOS 27 和 watchOS 27 SDK 的 Xcode。本仓库以 Xcode 27.3 验证。部分指标要求更高的系统版本。

```sh
git clone https://github.com/Easyli1120/Clamwatch.git
cd Clamwatch
cp -n Config/Local.xcconfig.example Config/Local.xcconfig
open CalmWatch.xcodeproj
```

1. 在 Xcode 登录自己的 Apple 账户。在 `Config/Local.xcconfig` 填入团队 ID 和唯一的应用标识。手表和表盘组件标识由工程自动派生。使用模拟器可跳过这个配置。
2. 将已配对的 iPhone 和 Apple Watch 连接到 Xcode，按系统提示开启开发者模式。先选 **CalmPhone** 和自己的 iPhone，按 **⌘R**。
3. 在 iPhone 的 Watch 应用中安装「知息」。若未出现，回到 Xcode 选择 **CalmWatch** 和配对手表，按 **⌘R**。
4. 在手机的「睡眠」页授权并同步，在手表上按需允许心率和 HRV 读取。要收通知，再在手表设置里打开相应提醒。

免费 Personal Team 的开发描述文件有效期为 7 天，是否能为各目标签出所需能力以 Xcode 为准。更新时保留原来的团队和标识，避免先卸载导致日志丢失。[Apple 账户限制](https://developer.apple.com/help/account/basics/about-your-developer-account) · [完整安装、续签与排错指南](docs/INSTALL.md)

## 能力边界

- 压力状态描述生理变化，不能用来诊断心理压力。知息不读取近期活动和体能训练，运动后已经坐下时仍可能误判。没有提醒也不能推断没有压力。
- 睡眠评分使用 HealthKit 记录和知息自己的换算规则。腕上分期存在误差，评分没有经过临床验证。没有头对头研究证明知息比 StressWatch 或 Apple 更准确。
- 表盘的压力估计只依据静止心率，应用内才会结合睡眠与同期 HRV。详细规则见[使用与计算说明](docs/GUIDE.md)。

## 参与开发

在 Mac 的项目根目录运行 `swift test`，即可验证核心算法、睡眠聚合、饮水日志和提醒排程，无需真机签名。应用和表盘组件用 Xcode 构建。

[贡献指南](CONTRIBUTING.md) · [睡眠计分](Core/SleepScore.swift) · [综合判断](Core/PressureAssessment.swift) · [饮水排程](Core/HydrationReminderSchedule.swift) · [MIT 许可证](LICENSE)

知息是独立项目，与 Apple、StressWatch、Polar 无隶属或合作关系。文中产品名称仅用于说明兼容性、参考来源和功能差异。
