<p align="center">
  <img src="docs/images/cover.png" width="100%" alt="知息 Clamwatch，Apple Watch 显示压力参考 59 和 HRV 54.2 ms，iPhone 展示睡眠分期与六项评分">
</p>

<p align="center">
  <a href="https://github.com/Easyli1120/Clamwatch/actions/workflows/swift.yml"><img src="https://github.com/Easyli1120/Clamwatch/actions/workflows/swift.yml/badge.svg?branch=main" alt="Swift checks"></a>
  &nbsp; <a href="README.en.md"><strong>English</strong></a>
  &nbsp; · &nbsp; <a href="docs/INSTALL.md">安装到设备</a>
  &nbsp; · &nbsp; <a href="#运行示例">运行示例</a>
  &nbsp; · &nbsp; <a href="docs/ARCHITECTURE.md">架构图</a>
  &nbsp; · &nbsp; <a href="docs/GUIDE.md">计算规则</a>
  &nbsp; · &nbsp; <a href="CHANGELOG.md">更新记录</a>
</p>

# 知息 · Clamwatch

**Clamwatch 是为 Apple Watch 和 iPhone 开发的开源健康应用。** 抬腕看静止心率和平时差多少，回顾昨晚的睡眠，或点一下记 300 mL 水。每个参考值都有计算规则，点开就能查测量时间和判断依据。

当前版本为 **1.5（构建 20）**，使用 SwiftUI、HealthKit、Watch Connectivity 和 WidgetKit。个人基线和睡眠评分都在设备上计算。无需注册，没有广告、订阅或开发者服务器。采用 [MIT 许可证](LICENSE)。

| 想了解什么 | 从这里开始 |
| --- | --- |
| 第一次使用 | [在模拟器体验](docs/INSTALL.md#用模拟器体验) · [安装到 iPhone 和 Apple Watch](#安装与首次使用) · [权限与隐私](PRIVACY.md) |
| 核对计算方法 | [办公时如何判断](#为什么开会时心率升高手表没有立刻提醒) · [睡眠评分怎么算](#睡眠评分) · [与 StressWatch 和 Apple 健康对比](#与其他产品怎么选) |
| 想读源码或二次开发 | [双端数据流](docs/ARCHITECTURE.md) · [可运行的 Swift 示例](Examples/Walkthrough.swift) · [测试入口](#参与开发) · [贡献指南](CONTRIBUTING.md) |

## 手表上只有三页

<p align="center">
  <img src="docs/images/watch-pressure.png" width="28%" alt="手表首页，压力参考为 59，状态为平稳，HRV 为 54.2 ms">
  &nbsp;
  <img src="docs/images/watch-water.png" width="28%" alt="手表今日饮水页，轻点一次加 300 毫升水">
  &nbsp;
  <img src="docs/images/watch-sleep.png" width="28%" alt="手表睡眠卡片，得分 92，实际睡眠 7 小时 50 分钟">
</p>

首页先显示「压力参考」，下方默认显示 HRV。左右滑动切换页面，点左上角齿轮调整设置。在「显示」一栏可以更换三页共用的主题，也可以把下方的 HRV 换成安静时心率或静息心率。

| 在手表上 | 在 iPhone 上 |
| --- | --- |
| [压力与 HRV](#心率与压力)　点「压力参考」看静止心率、测量时间和判断依据，点下方 HRV 看最近 5 条记录 | 进入「压力」页先看心率估计，再核对同期 HRV 和最近睡眠。在 7 天或 30 天趋势图上选日期，再点「查看当天 … 条读数」 |
| [今日饮水](#饮水记录与提醒)　点一次记 300 mL 水，其他饮品用数码表冠选择 | 点近 7 天的柱形图，查当天喝了几杯、分别喝了什么、何时记录 |
| [睡眠](#睡眠评分)　点睡眠卡片，左右滑动回看不同日期，点「六项评分」看分项 | 沿着睡眠分期图轻点或拖动，查看每段睡眠的起止时间，再对照分数 |

> 所有截图都使用模拟数据。手机冷启动默认进入「压力」，从后台回来会保留当前页。

## 从读数到明细

<table>
  <tr>
    <th width="34%">睡眠分期</th>
    <th width="34%">个人基线</th>
    <th width="32%">腕上记饮品</th>
  </tr>
  <tr>
    <td valign="top" align="center"><img width="100%" src="docs/images/phone-sleep.png" alt="iPhone 睡眠页，90 分，清醒 10 分钟"></td>
    <td valign="top" align="center"><img width="100%" src="docs/images/phone-pressure.png" alt="iPhone 压力页，静止心率 72 次每分，个人参考为 66，压力参考为 59"></td>
    <td valign="middle" align="center"><img width="94%" src="docs/images/watch-choose-drink.png" alt="用数码表冠选择茶，初始容量 300 mL"><br><br><img width="94%" src="docs/images/watch-undo.png" alt="记水后累计 650 mL，可在原位置撤销"></td>
  </tr>
</table>

- **左图的 8 小时去了哪里？** 从 23:30 到 07:30 共 8 小时，中途清醒 10 分钟，实际睡了 7 小时 50 分钟。分期图中的空白代表缺少明确记录。
- **中图的心率高了 6 次，为什么仍是「平稳」？** 同时段的个人中位数为每分钟 66 次。这次为 72 次，高约 9.1%，压力参考为 **59**，还没超过「心率上浮」所需的 10% 门槛。
- **右图的茶也算进总量吗？** 茶和水都按实际容量记录。先把茶从默认的 300 mL 改为 350 mL，再一键记 300 mL 水，共 650 mL。6 秒内撤销这杯水，总量就回到 350 mL。

## 运行示例

在装有 Swift 工具链的 Mac 上，三行命令就能跑通三组模拟数据，无需连接设备、授权健康数据或设置签名。

```sh
git clone https://github.com/Easyli1120/Clamwatch.git
cd Clamwatch
./Scripts/demo.sh
```

```text
知息 · 模拟数据
静止心率  平时 66，现在 72 次/分 → 压力参考 59 · 平稳
睡眠评分  72 分（时长 100，长中断 20，连续性 71，实际睡眠占比 90，REM 占比 100，深睡占比 53）
饮水提醒  17:01 记录 → 次日 09:00 提醒
```

[示例程序](Examples/Walkthrough.swift)直接编译应用使用的 [Core](Core) 源码。试着改一条记录再运行，结果偏离预期时脚本会指出受影响的算例。需要结构化输出时运行 `./Scripts/demo.sh --json`。

| 输入 | 结果怎样产生 | 对照测试 |
| --- | --- | --- |
| 8 个可比日期，加 1 次静止心率 | [个人基线](Core/PulseEstimate.swift) → [参考值与过期处理](Core/LivePressure.swift) | [HRV 缺失时仍可显示](Tests/LivePressureTests.swift) |
| 4 段跨午夜的睡眠与清醒记录 | [主睡眠聚合](Core/MainSleepSessions.swift) → [分项和总分](Core/SleepScore.swift) | [睡得同样久，连续性不同](Tests/SleepScoreTests.swift) |
| 17:01 刚喝完水，提醒窗口在 19:00 结束 | [计算两小时后是否仍在窗口内](Core/HydrationReminderSchedule.swift) | [截止时间与跨日](Tests/HydrationReminderScheduleTests.swift) |

> 构建 20 的 Swift Package 包含 **123 项测试**。它们检验计算规则、缺失数据、去重、排程和日志读写。医疗有效性、传感器精度和后台实际送达时间不在这些测试的验证范围内。

## 心率与压力

### 压力参考 59 和 HRV 54.2 ms 分别表示什么

**压力参考**用 0–100 表示静止心率相对自己平时的变化。同时段的个人中位数对应 50，心率每高 1% 加 1，每低 1% 减 1。结果四舍五入，最低 0，最高 100。上例中，50 加上 9.1，取整得到 59。

这是知息自定义的显示刻度，不能当作心理压力百分比或医学量表。心率在个人历史中的百分位单独显示。HRV 和睡眠用于解释变化和判断是否提醒，不直接给这个数值加减分。

**心率**告诉你一分钟跳多少次。**心率变异性（HRV）**描述相邻心跳的间隔有多大变化。假设一组心跳间隔为 1 秒、1 秒，另一组为 0.9 秒、1.1 秒。两组的平均间隔都是 1 秒，后一组的波动更大。手表首页下方的 HRV 默认显示 Apple 健康记录的 SDNN，即一段记录里正常心跳间隔的标准差，单位为毫秒。[Apple 对 SDNN 的定义](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilitysdnn)

手表上的 **54.2 ms** 来自一次 HRV 测量，时间可能与静止心率不同。知息不会用心率推算 HRV，也无需等到新的 HRV 才更新压力参考。点下方 HRV 可查看近 7 天的典型采样间隔，至少需 4 条同来源的有效自动记录。

**看数值时先看测量时间。** 手表首页显示心率距今多久，点进详情可见具体时刻。 最新静止心率距今不足 15 分钟时可显示当前参考。可比历史不足 7 天时先显示静止心率和积累进度。满 15 分钟但未满 2 小时的数值标为「上次参考」，附测量时间，只供回看，不触发压力提醒。满 2 小时后不再显示该数值。已读取的睡眠及醒后保护时段与观察窗口重叠时暂停比较。

| 你所在的位置 | 更新方式 |
| --- | --- |
| 手表应用在前台，或手机正在显示压力页 | 每次进入或返回前台立即读取已有记录，之后每 **6 分钟**复查。系统送来新记录时可以提前更新。手动刷新同样只读已有样本 |
| 应用在后台 | 开启提醒后，手表收到系统交付的变化再核对条件。交付可能延后。若核对时静止心率已满 15 分钟或同期 HRV 已满 20 分钟，就跳过综合提醒 |
| 表盘的「压力估计」 | 只用静止心率，点开才看应用里的综合判断。两者依据不同，状态可能不同 |
| 表盘的「最近 HRV」 | 显示近 6 小时内的读数，矩形样式还显示时间。超过时限后表盘可能为空，应用里仍可回看 |

**6 分钟是复查间隔。** 知息不启动传感器，也无法指定 Apple Watch 的测量时刻。后台和表盘均由系统调度，无法保证每 6 分钟产生一次读数或通知。[HealthKit 后台交付](https://developer.apple.com/documentation/healthkit/hkhealthstore/enablebackgrounddelivery%28for%3Afrequency%3Awithcompletion%3A%29) · [WidgetKit 刷新规则](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)

### 为什么开会时心率升高，手表没有立刻提醒

知息先回答「这次和平时有什么差别」，再判断「现在要不要提醒」。如果只想收到综合提醒，在手表 **设置** 中打开「压力偏高提醒」，关闭「低 HRV 提醒」与「读数偏离提醒」。

1. **找可比的历史。** 只用 Apple 健康标为静止的心率。回看此前 30 天、相同时刻前后 2 小时的同来源记录，至少要有 7 个可比日期。每个日期权重相同，避免某天采样次数特别多就左右结果。数据足够时，周末和非周末分开比较。
2. **看升高是否持续。** 从最新心率向前看 18 分钟，分为三个 6 分钟时段。每段都要有记录，三段的中位数和最新一次心率都要超过个人界限。只有一次尖峰时，不发综合提醒。
3. **核对同期 HRV。** 只用同来源、时长可比的自动 SDNN 记录。读数要一致偏低。没有同期记录、来源不符，或同时出现相互矛盾的读数，都不发综合提醒。
4. **回看最近的睡眠。** 观察时段只要碰到已记录的睡眠或醒后 30 分钟，就暂停判断。最近主睡眠要有足够历史可供比较。若睡眠评分明显偏低，手表首页会显示「留意睡眠」，详情页解释为「可能受睡眠影响」。其他条件都符合时才显示「负荷偏高」。

<details>
<summary><strong>展开复算一次 15:00 的办公场景</strong>　为什么 35 ms 可以触发判断，40 ms 却不行？</summary>

这是[自动化测试](Tests/PressureAssessmentTests.swift)中的一组模拟记录。数值仅用于展示算法，每个人的界限都会随历史记录变化。

| 检查项 | 过去 7 天的参考 | 今天的记录 |
| --- | --- | --- |
| 静止心率 | 同时段为 58、60、62、64、66、68、70 次/分，中间一半落在 60–68 | 14:48、14:54、15:00 分别为 88、87、86 次/分 |
| HRV | 同来源、每次 60 秒，分别为 44、46、48、50、52、54、56 ms | 14:59 结束的样本为 35 ms |
| 睡眠 | 此前 7 晚都有完整分期，各得 100 分 | 今晨 07:00 醒，得 100 分，未明显低于平时 |

**先算心率界限。** 用中间一半的宽度衡量平时波动有多大。这里宽度为 68 − 60 = 8。按箱线图方法，上界为 68 + 1.5 × 8 = 80。再算个人中位数的 110%，得到 64 × 1.1 = 70.4。取较高的 **80 次/分**。三段都超过了它。[NIST 箱线图说明](https://www.itl.nist.gov/div898/handbook/eda/section3/boxplot.htm) · [心率计算源码](Core/PulseEstimate.swift)

**再算 HRV 界限。** 历史下四分位数是 47 ms，中位数的 80% 是 50 × 0.8 = 40 ms。要求同时低于这两个数。35 ms 通过，恰好 40 ms 就不通过。若这期间还有一条可比的 52 ms，知息也不会只挑较低的一条发提醒。

**最后检查睡眠。** 取心率测量前 20 小时内醒来的最近主睡眠，和此前 21 天中至少 7 晚的有效评分对照。若分数同时低于下四分位数、比中位数低至少 5 分，则先考虑睡眠影响。本例具备综合提醒条件。若去掉 14:54 那条心率，中间一段会缺数据，知息会跳过这条提醒。

提醒开启后有新样本，且通知权限和间隔都符合要求时，示例通知会写明「压力可能偏高」和「14:59 实测 HRV 35 ms」。同一条 HRV 只用于一次压力提醒，默认最短间隔为 120 分钟。点击通知会打开**当前**判断，读数更新后可能与收到通知时不同。

[完整判断顺序](Core/PressureAssessment.swift) · [睡眠对照](Core/PressureSleep.swift) · [通知去重](Core/PressureNotice.swift) · [有效期和边界测试](Tests/PressureAssessmentTests.swift)

</details>

<details>
<summary><strong>低 HRV 提醒与压力偏高提醒有什么区别？</strong></summary>

「低 HRV 提醒」单独看 SDNN。它先求前 30 天中每个有记录日期的中位数，再取这些日中位数的中位数，至少需要 7 天。若基线为 50 ms，新读数低于 40 ms 就可能提醒。连续偏低只提醒一次，恢复后再次下降才重新判断。

「压力偏高提醒」还要满足上面的心率和睡眠条件。这里的 HRV 参考按测量时段、来源和时长筛选，可能跟全天基线不同。两项开关独立，同次核对若已为该条 HRV 发出压力提醒，会跳过重复的低 HRV 通知。

[低 HRV 规则](docs/GUIDE.md#读懂一次偏离) · [相关测试](Tests/LowHRVMonitorTests.swift)

</details>

**这些条件会漏掉一些变化。** 手表没有及时记录 HRV 时，即使你感到紧张也可能收不到提醒。知息不读取近期活动和体能训练，刚爬完楼坐下时也可能误判。一项针对信息工作者的研究发现，HRV 特征对自评压力的解释能力有限。知息的阈值是可检查的产品规则，未经临床验证，无法诊断心理压力。[研究原文](https://humanfactors.jmir.org/2022/3/e33754/)

## 睡眠评分

**同样睡了 8 小时、醒了 184 秒，为什么一晚睡得更碎？** 假设第一晚中途醒一次，前后各睡 4 小时。第二晚依次醒了 61、61、62 秒，把睡眠分成四段，每段 2 小时。两晚实际睡眠一样长，长中断总时长也相同，但第一晚的连续性得 **71 分**，第二晚只得 **50 分**。这只是六项中的一项。[查看两晚对照测试](Tests/SleepScoreTests.swift)

在手机「睡眠」页点日期或左右箭头切换夜晚，日期按**醒来那天**归档。点「六项评分」查看每一项的原始值和得分。手表点睡眠卡片进入详情，有多晚记录时左滑看前一晚，右滑返回，也可点日期跳转。

**手表离线也能看睡眠。** 授权后，手表直接读取本机的睡眠记录。iPhone 可补上手表缺少的夜晚，或提供同一晚明显更完整的摘要。手表优先采用记录完整、可以评分的主睡眠，质量相当时用手表本地记录。每晚只选一个来源，不拼接两端的分期。

### 一晚 72 分是怎么算出来的

另取一个[测试样例](Tests/SleepScoreTests.swift)。从入睡到最后醒来刚好 8 小时。前 192 分钟是核心睡眠，接着清醒 48 分钟，随后快速眼动和深睡各 120 分钟。真正睡着的时间合计 **432 分钟，也就是 7 小时 12 分钟**。

| 分项 | 它回答的问题 | 这晚的记录 | 得分 |
| --- | --- | --- | ---: |
| 入睡至醒来 | 整个睡眠时段有多长 | 480 分钟，达到 8 小时参考值 | 100 |
| 长中断 | 单次超过 60 秒的清醒，共持续多久 | 一次 48 分钟 | 20 |
| 连续性 | 睡眠被分成了多少段，各有多长 | 192 和 240 分钟两段 | 71 |
| 实际睡眠占比 | 这段时间有多少真的睡着了 | 432 ÷ 480 = 90% | 90 |
| 快速眼动占比 | REM 占整个时段多少 | 120 ÷ 480 = 25% | 100 |
| 深度睡眠占比 | 深睡占整个时段多少 | 120 ÷ 480 = 25% | 53 |

六项等权。各项先四舍五入到 1–100 分，再求平均。**(100 + 20 + 71 + 90 + 100 + 53) ÷ 6 ≈ 72 分。**

<details>
<summary><strong>深睡更多，为什么分数反而低？哪些记录会缺分？</strong></summary>

知息参考 Polar 公开的六项结构，自行实现换算公式。REM 的固定参考比例为 25%，深睡为 17%。两者都按距离参考值的远近给分。本例深睡占 25%，偏离 8 个百分点，得到约 100 × (1 − 8 ÷ 17) = 53 分。这个数字仅反映与固定参考比例的距离，不能据此判断深睡较多对你有害。[Polar 分项说明](https://support.polar.com/en/sleep-plus-stages-sleep-tracking) · [全部公式](docs/GUIDE.md#总分如何计算)

单次清醒恰好 60 秒不计入长中断，达到 61 秒就计入完整的 61 秒。连续性单独计算，本例为 100 × √[(192 ÷ 432)² + (240 ÷ 432)²] ≈ 71。一段长夜醒可能同时影响长中断、连续性和实际睡眠占比。

第一晚记录完整就可以得到总分。只有手工填写的睡眠时长、分期覆盖不足或记录冲突时，可能只能算出部分分项。比如手工补录 6 小时，时长项可得 75 分。其余缺项不会按零分计算，界面保留已有信息并显示「暂无总分」。

[记录完整性与来源选择](docs/GUIDE.md#记录不足时怎么看) · [睡眠聚合](Core/MainSleepSessions.swift) · [六项计分](Core/SleepScore.swift)

</details>

## 饮水记录与提醒

**一杯常喝的水只点一次。** 在手机或手表点「＋ 300 mL 水」。误触后有 6 秒可以在原设备撤销。点「其他饮品」可选茶、咖啡、牛奶、水或其他饮品，容量默认 300 mL，按需调整后点「记录」。手表可转动数码表冠选择，点容量还能自定义毫升数。

饮水提醒由手表安排。默认使用「喝完再计时」，每天 **09:00–19:00** 提醒。每一杯都会重新计时，只安排下一次提醒。

| 记录动作 | 下次计划提醒 |
| --- | --- |
| 14:10 记一杯水 | 16:10 |
| 15:00 又记一杯茶 | 改成 17:00，16:10 不再提醒 |
| 紧接着撤销这杯茶 | 回到 16:10 |
| 16:59 记一杯水 | 18:59，仍在提醒时段内 |
| 如果这一杯改在 17:01 记录 | 19:01 已过截止时间，顺延到次日 09:00 |

没有新记录就不会每隔两小时反复催促。手表 **设置 → 喝水提醒** 可查看下一次提醒，更改间隔和时段，或切换到「每天定时」。在 **设置 → 每日喝水目标** 设置目标后，手机也会显示。手机记下的一杯要等同步到手表后，才会影响手表上的提醒。

[排程源码](Core/HydrationReminderSchedule.swift) · [撤销与跨日测试](Tests/HydrationReminderScheduleTests.swift) · [饮品记录测试](Tests/JournalDrinksTests.swift)

## 与其他产品怎么选

### 和 StressWatch 比

StressWatch 的 Pro 实时压力模式主要依靠心率，结合历史心率和 HRV 分布，提供 1%–100% 的参考值，通常每 6 分钟更新。其官方说明中 HRV 采用 RMSSD。应用也提供正念、感受记录和其他习惯管理功能，可从 App Store 下载，提供应用内购买。[刷新模式](https://docs.ideation.love/stresswatch/zh_cn/guide/update-mode.html) · [指标说明](https://docs.ideation.love/stresswatch/zh_cn/principle/hrv-and-realtimestress.html) · [国区商店](https://apps.apple.com/cn/app/id6444737095)

知息适合想追问**「这次到底是什么变了」**的人。手表保留测量时间，手机可以逐日查原始读数。综合提醒的阈值、何时跳过、为什么不重复提醒，都能从源码和测试里核对。全部功能随源码开放，代价是要自己编译和维护签名。

**两款应用的 HRV 数字不能直接对比。** 知息默认读取 SDNN。watchOS 27 及以上还可以在 HRV 详情单独授权查看 RMSSD。即使单位同为毫秒，也要先确认指标、测量时间和记录时长是否一致。

### 和 Apple 健康的睡眠评分比

Apple 的评分将 50 分分给睡眠时长，30 分分给就寝规律，20 分分给睡眠中断。规律性参考过去 13 晚的入睡时间。Apple 健康也会展示睡眠阶段。[Apple 睡眠评分说明](https://support.apple.com/zh-cn/108906)

| 你想知道什么 | 可以先看哪里 |
| --- | --- |
| 这周经常比平时晚睡两小时，作息变化有多大 | 看 Apple 的就寝规律。若分期和时长完全相同，单纯把整晚向后平移两小时，知息的六项分数不会因此改变 |
| 昨晚总时长差不多，怎么感觉睡得很碎 | 看知息的长中断、连续性和实际睡眠占比，区分醒了多久与被打断几次 |
| REM 和深睡分别影响了多少分 | 看知息的两个独立分项，各占总分六分之一。Apple 公布的三项权重中没有为这两项单列分数 |

两套评分可以一起看。它们的权重不同，不适合把总分直接相减。腕上分期存在误差，目前没有直接对照研究证明知息比 Apple 或 StressWatch 更准确。[完整产品对比与参考资料](docs/COMPARISON.md)

## 安装与首次使用

目前需要从源码构建。仓库不提供通用签名的 IPA。**只有 iPhone 也能记饮品、查看手机上可读取的健康记录。** 使用手表应用、表盘组件和腕上提醒，需先把 Apple Watch 与 iPhone 配对。

| 准备项 | 要求 |
| --- | --- |
| Mac 上的 Xcode | 包含 iOS 27 和 watchOS 27 SDK，项目使用 Xcode 27.3 验证。即使只运行手机端也要安装 watchOS 编译支持 |
| 真机系统 | 工程最低目标为 iOS 17、watchOS 10。部分新指标需更高版本。两台设备还须支持相互配对 |
| 签名 | 模拟器使用工程示例配置。真机使用自己的 Apple 账户和能签出所需 HealthKit 权限的团队 |

### 获取项目

在终端执行下面的命令，或[直接下载源码 ZIP](https://github.com/Easyli1120/Clamwatch/archive/refs/heads/main.zip) 后完整解压，双击 `CalmWatch.xcodeproj`。

```sh
git clone https://github.com/Easyli1120/Clamwatch.git
cd Clamwatch
open CalmWatch.xcodeproj
```

仓库名是 **Clamwatch**，Xcode 工程名沿用 **CalmWatch**。打开工程后能选到 `CalmPhone` 和 `CalmWatch` 两个方案。只打开 `Package.swift` 时可以跑算法测试，看不到应用方案。

<details>
<summary><strong>只想先试界面</strong>　用项目自带的模拟数据运行</summary>

在 Xcode 选择对应方案和具体模拟器。打开 **Product → Scheme → Edit Scheme… → Run → Arguments**，在 **Environment Variables** 里添加并勾选对应变量。每个变量的名称和值分栏填写，用 Debug 配置按 **⌘R**。

| 方案 | 变量 | 值 |
| --- | --- | --- |
| CalmPhone | `ZHIXI_PREVIEW` | `1` |
| CalmPhone | `ZHIXI_PREVIEW_TAB` | `0` 睡眠，`1` 压力，`2` 饮水 |
| CalmWatch | `ZHIXI_TEST_HRV` | `week` |
| CalmWatch | `ZHIXI_TEST_SLEEP` | `history` |

想在手表模拟器看完整的压力详情，按[压力演示步骤](docs/INSTALL.md#用模拟器体验)再配置心率样本和启动参数。体验结束后取消勾选这些变量和参数。模拟数据不能验证真实的健康授权、设备同步和后台通知。

</details>

### 安装到自己的 iPhone 和 Apple Watch

1. **配置个人签名。** 在 Xcode 的 **Settings → Apple Accounts** 登录。在项目根目录运行下面两行，编辑打开的本地副本。

   ```sh
   cp -n Config/Local.xcconfig.example Config/Local.xcconfig
   open -e Config/Local.xcconfig
   ```

   把 `DEVELOPMENT_TEAM` 改为团队 ID，把 `ZHIXI_APP_ID` 改为自己唯一的手机 Bundle ID。手表和表盘组件的标识会自动派生。这个文件已被 Git 忽略，不要填入密码、证书或验证码。[找不到团队 ID 时看这里](docs/INSTALL.md#创建只属于这台-mac-的配置)

2. **连接设备。** 用数据线连接 iPhone 与 Mac，保持手机和配对手表解锁，按提示信任 Mac 并在两端启用开发者模式。等 Xcode 能选择对应设备。[设备连接与配对](docs/INSTALL.md#连接与开发者模式)
3. **先装手机。** 选 `CalmPhone` 和自己的 iPhone，按 **⌘R**。确认「知息」可打开。
4. **再装手表。** 在 iPhone 的 **Watch → 我的手表 → 可用 App** 找到「知息」并安装。若已自动安装，直接打开即可。如果没有出现，回到 Xcode，选 `CalmWatch` 和配对手表，按 **⌘R**。表盘组件 `CalmGlance` 随手表应用一起安装。
5. **按需授权。** 在手表睡眠详情点「允许读取睡眠」。如需手机补充历史记录，在 iPhone 的「睡眠」页也点「允许读取睡眠」。在手表点「压力参考」，按提示允许读取心率和 HRV。需要提醒时再允许通知。只记饮品可以跳过健康读取。

**续签时保留原来的团队和应用标识。** 免费 Personal Team 的开发描述文件有效期为 7 天，能否为三个目标签出所需能力以 Xcode 为准。更新时用原配置重新构建覆盖安装，先删除应用可能丢失日志。[Apple 账户限制](https://developer.apple.com/help/account/basics/about-your-developer-account) · [完整安装与续签指南](docs/INSTALL.md#更新与续签)

## 数据与隐私

知息只申请读取健康数据，不修改或删除 Apple 健康中的记录。应用没有开发者服务器、广告 SDK 或第三方统计。两台设备通过 Watch Connectivity 同步部分内容。

| 内容 | 数据从哪里来 | 手机和手表如何配合 |
| --- | --- | --- |
| 心率和 HRV | 各自的 HealthKit 数据库 | 知息不在两端之间转发原始心率和 HRV。两边可读时间范围、权限和同步进度可能不同 |
| 睡眠 | 两端各自读取本机最近 24 个本地自然日内获准访问的睡眠记录 | iPhone 按醒来日向手表发送睡眠摘要。手表可请求更新，不向手机发送原始睡眠记录或分期 |
| 饮水 | 哪台设备记录，就保存在哪台设备 | 双向交换今天和此前 7 个自然日的饮品，按记录编号合并。手机图表展示含今天的近 7 天。饮水不会写入 Apple 健康 |

**配对同步不提供完整备份。** 原始饮品日志不会因图表只显示 7 天就自动清除。删除应用或换机时，旧记录可能无法恢复。通知和表盘也可能显示读数，在意旁人看到时请调整通知预览和表盘设置。[权限、保存位置与删除说明](PRIVACY.md)

## 常见问题

<details>
<summary><strong>表盘没有 HRV，应用里却有数字，应该看哪里？</strong></summary>

点手表首页下方的 HRV，查看测量时间。表盘只展示最近 6 小时的记录，应用里还能看到 6 小时以前的最后一次记录。若 Apple 健康也没有更新，连续点「刷新读数」无法让手表多测一次。若健康已有新记录，检查手表端知息的 HRV 读取权限。

</details>

<details>
<summary><strong>为什么有了第一晚睡眠评分，手表还在积累心率记录？</strong></summary>

单晚分数只需要那晚的记录完整。压力估计还要有足够多可比日期的静止心率，综合提醒另需同期 HRV 和个人睡眠对照。刚安装时就可以利用已有的健康记录。静止心率指系统标为静止时测得的样本，趋势页里的「静息心率」则是日指标，两者不能互相补齐。

</details>

<details>
<summary><strong>iPhone 已有昨晚的分数，手表显示的还是昨天，怎么办？</strong></summary>

首次使用先在手表睡眠详情点「允许读取睡眠」。之后点「刷新睡眠」，手表会重读本地记录，同时向手机请求更新。若仍缺少昨晚的数据，在 iPhone 打开知息 **睡眠 → 同步 → 立即同步**，查看「最近读取」和「可读睡眠日」。请求未能即时送达时可排队等待系统交付。手机发来的空摘要只会清除手机提供的记录，手表本地可读的睡眠仍能显示。

</details>

<details>
<summary><strong>手机记了水，为什么手表的提醒时间没有变？</strong></summary>

两端至少各打开一次。先在手表确认刚才那杯已计入累计，再看 **设置 → 喝水提醒**。确认选择「喝完再计时」，核对提醒时段和通知权限。同步延迟时，手表只能按已收到的记录安排下一次提醒。错过的提醒不会补发。

</details>

遇到签名、配对或安装错误，可按提示查[安装排错表](docs/INSTALL.md#常见问题)。仍能复现时，欢迎[提交 Issue](https://github.com/Easyli1120/Clamwatch/issues)。请用虚构时间和读数描述问题，避免附上真实健康记录、设备标识或签名文件。

## 参与开发

[架构图与调试路径](docs/ARCHITECTURE.md) · [版本变化](CHANGELOG.md) · [源码与文档索引](llms.txt) · [GitHub Actions](https://github.com/Easyli1120/Clamwatch/actions/workflows/swift.yml)

核心计算通过 Swift Package 单独组织。想核对一条判断，在 Mac 的项目根目录运行 `swift test`，无需连接手表或配置个人签名。

| 想改什么 | 从这里读代码 | 用什么验证 |
| --- | --- | --- |
| 静止心率、HRV 和压力提醒 | [心率比较](Core/PulseEstimate.swift) → [综合判断](Core/PressureAssessment.swift) → [通知](Core/PressureNotice.swift) | [压力场景](Tests/PressureAssessmentTests.swift)、[前台复查](Tests/PressureCadenceTests.swift) |
| 睡眠与六项分数 | [选择主睡眠](Core/MainSleepSessions.swift) → [计分](Core/SleepScore.swift) → [配对同步](Phone/PhoneSleepSync.swift) → [手表选取记录](Core/SleepRecordMerge.swift) | [睡眠聚合](Tests/MainSleepSessionsTests.swift)、[分项计分](Tests/SleepScoreTests.swift)、[双端记录选择](Tests/SleepRecordMergeTests.swift) |
| 饮水与提醒 | [本机日志](Journal/JournalStore.swift) → [跨端合并](Journal/DrinkSnapshot.swift) → [提醒时间](Core/HydrationReminderSchedule.swift) | [饮品与容量](Tests/JournalDrinksTests.swift)、[跨日排程](Tests/HydrationReminderScheduleTests.swift) |
| 界面和表盘 | [手表](App/CalmWatchApp.swift) · [手机](Phone/CalmPhoneApp.swift) · [表盘](Widget/CalmGlance.swift) | 在 Xcode 选择专用手表模拟器，运行 [WatchFlows](UITests/WatchFlows.swift) |

下面三条命令分别复现本文的办公、睡眠和记水示例。

```sh
swift test --filter testOfficeJointChangeRequiresMatchingSignalsAndComparableSleep
swift test --filter testMeanIsEquallyWeightedAndAllPercentagesUseTheWholeWindow
swift test --filter testLatestDrinkMovesReminderAndUndoRestoresIt
```

欢迎改进无障碍体验、补充边界测试，或带着能复现的样例讨论计算规则。提交前请看[贡献指南](CONTRIBUTING.md)。

## 许可证

知息采用 [MIT 许可证](LICENSE)。允许使用、修改、再分发和商用，请在副本或实质性部分中保留原版权声明和许可文本。

知息是独立开源项目，与 Apple、StressWatch、Polar 无隶属或合作关系。应用仅供个人日常观察，不提供医疗诊断。
