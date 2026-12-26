<div align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="80" height="80" alt="知息的薄荷色波纹图标">
  <h1>知息 · Clamwatch</h1>
  <p><strong>看懂一次心率变化，回顾一晚睡眠，抬腕记下一杯水。</strong></p>
  <p>Apple Watch &amp; iPhone　·　SwiftUI + HealthKit　·　1.5（构建 17）　·　MIT</p>
  <p><a href="#安装与首次使用">安装到设备</a>　·　<a href="#与其他产品怎么选">产品对比</a>　·　<a href="docs/GUIDE.md">完整算法</a>　·　<a href="#数据与隐私">数据与隐私</a>　·　<a href="#参与开发">参与开发</a></p>
</div>

**知息是一款为 Apple Watch 和 iPhone 开发的开源健康应用。** 它把静止心率与自己过去同一时段的记录比较，把一晚睡眠拆成六项可复算的分数，也让你抬腕点一下就能记水。

你可以只在手表上看结果，也可以在手机上追溯细节。比如，心率升高时为什么仍显示「平稳」？从入睡到醒来有 8 小时，为什么只得 72 分？计算在设备上完成，无需注册，没有广告、内购或订阅。

<p align="center">
  <img src="docs/images/watch-pressure.png" width="28%" alt="手表显示 13:17 的 HRV 为 54.2 ms，下方压力估计为平稳">
  &nbsp;
  <img src="docs/images/watch-water.png" width="28%" alt="手表今日饮水页，轻点一次加 250 毫升水">
  &nbsp;
  <img src="docs/images/watch-sleep.png" width="28%" alt="手表睡眠卡片，得分 92，实际睡眠 7 小时 50 分钟">
</p>

**手表只有三个主页面。** 左右滑动切换，点左上角齿轮调整设置。在设置的「显示」一栏可以更换三页共用的主题，也可以把首页大数字从 HRV 换成安静时心率或静息心率。

| 在手表上 | 在 iPhone 上 |
| --- | --- |
| [HRV 与压力](#心率与压力)　点 HRV 看最近 5 条记录，点「压力估计」看最近 6 分钟的静止心率中位数和测量时间 | 看个人常见范围、同期 HRV 和最近睡眠。在 7 天或 30 天趋势图上选日期，再点「查看当天 … 条读数」 |
| [今日饮水](#饮水记录与提醒)　点一次记 250 mL 水，其他饮品用数码表冠选择 | 点近 7 天的柱形图，查当天喝了几杯、分别喝了什么、何时记录 |
| [睡眠](#睡眠评分)　点睡眠卡片，左右滑动回看不同日期，点「六项评分」看分项 | 沿着睡眠分期图轻点或拖动，查看每段睡眠的起止时间，再对照分数 |

> **第一次来？** 目前提供源码安装，需要 Mac 和 Xcode。可以[用模拟数据先体验](docs/INSTALL.md#用模拟器体验)，也可以[直接安装到自己的手机和手表](#安装与首次使用)。手机和手表截图分别使用独立的模拟数据。

## 在手机上看懂手表的数字

<p align="center">
  <img src="docs/images/phone-sleep.png" width="30%" alt="iPhone 睡眠页，90 分，睡眠分期图显示夜间清醒 10 分钟">
  &nbsp;
  <img src="docs/images/phone-pressure.png" width="30%" alt="iPhone 压力页，静止心率 72 次每分，比个人参考高 6 次，状态为平稳">
  &nbsp;
  <img src="docs/images/phone-water.png" width="30%" alt="iPhone 饮水记录页，今天已记录 4 杯共 1100 毫升，下方是近七天趋势">
</p>

- **左图的 8 小时去了哪里？** 从 23:30 到 07:30 共 8 小时。中间有 10 分钟明确清醒，所以实际睡了 7 小时 50 分钟。分期图中的空白代表缺少明确记录，不会自动算成清醒。
- **中图的心率高了 6 次，为什么仍是「平稳」？** 过去 8 个可比日期的个人参考是每分钟 66 次。这次为 72 次，高约 9.1%，还没超过「心率上浮」所需的 10% 门槛。点「为什么这样判断？」还可以核对这次心率是否超出个人常见范围。
- **右图的 1,100 mL 包括茶吗？** 包括。4 杯合计记录了 1,100 mL，茶和水都按实际容量计入。图中的 2,000 mL 是示例用户设置的目标，首次安装时目标留空。

## 心率与压力

### 54.2 ms 和「平稳」分别表示什么

**心率**告诉你一分钟跳多少次。**心率变异性（HRV）**描述相邻心跳的间隔有多大变化。假设一组心跳间隔为 1 秒、1 秒，另一组为 0.9 秒、1.1 秒。两组的平均间隔都是 1 秒，后一组的波动更大。知息首页默认显示 Apple 健康中的 SDNN，即一段记录里正常心跳间隔的标准差，单位为毫秒。[Apple 对 SDNN 的定义](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilitysdnn)

手表截图里的 **54.2 ms** 是 13:17 的记录。**「平稳」**描述最近的静止心率与个人平时水平的关系。两者可以来自不同时间。即使 HRV 数字暂时没变，新的心率记录也可能让压力状态发生变化。知息不会把每分钟心跳次数换算成一个 HRV 值。

| 你所在的位置 | 更新方式 |
| --- | --- |
| 手表应用在前台，或手机正在显示压力页 | 打开、返回前台时读取健康记录，之后每 **6 分钟**复查。系统送来新记录时可以提前更新。手动刷新同样只读已有样本 |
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

**一杯常喝的水只点一次。** 在手机或手表点「＋ 250 mL 水」。误触后有 6 秒可以在原设备撤销。点「其他饮品」可选茶、咖啡、牛奶、水或其他饮品，调整容量后点「记录」。手表可转动数码表冠选择，点容量还能自定义毫升数。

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
5. **按需授权。** 手机端打开「睡眠 → 允许读取睡眠」，再点「同步 → 立即同步」。手表端打开压力估计，按提示允许读取心率和 HRV。需要提醒时再允许通知。只记饮品可以跳过健康读取。

**续签时保留原来的团队和应用标识。** 免费 Personal Team 的开发描述文件有效期为 7 天，能否为三个目标签出所需能力以 Xcode 为准。更新时用原配置重新构建覆盖安装，先删除应用可能丢失日志。[Apple 账户限制](https://developer.apple.com/help/account/basics/about-your-developer-account) · [完整安装与续签指南](docs/INSTALL.md#更新与续签)

## 数据与隐私

知息只申请读取健康数据，不修改或删除 Apple 健康中的记录。应用没有开发者服务器、广告 SDK 或第三方统计。两台设备通过 Watch Connectivity 同步部分内容。

| 内容 | 数据从哪里来 | 手机和手表如何配合 |
| --- | --- | --- |
| 心率和 HRV | 各自的 HealthKit 数据库 | 知息不在两端之间转发原始心率和 HRV。两边可读时间范围、权限和同步进度可能不同 |
| 睡眠 | iPhone 读取最近 24 个本地自然日的睡眠记录 | 手机按醒来日期生成摘要发给手表。逐段分期时间线留在手机上，手表可以回看已收到的摘要 |
| 饮水 | 哪台设备记录，就保存在哪台设备 | 双向交换今天和此前 7 个自然日的饮品，按记录编号合并。手机图表展示含今天的近 7 天。饮水不会写入 Apple 健康 |

**配对同步不提供完整备份。** 原始饮品日志不会因图表只显示 7 天就自动清除。删除应用或换机时，旧记录可能无法恢复。通知和表盘也可能显示读数，在意旁人看到时请调整通知预览和表盘设置。[权限、保存位置与删除说明](PRIVACY.md)

## 常见问题

<details>
<summary><strong>表盘没有 HRV，应用里却有数字，应该看哪里？</strong></summary>

先看应用里数字下方的测量时间。表盘只展示最近 6 小时的记录，应用里还能看到 6 小时以前的最后一次记录。若 Apple 健康也没有更新，连续点「刷新读数」无法让手表多测一次。若健康已有新记录，检查手表端知息的 HRV 读取权限。

</details>

<details>
<summary><strong>为什么有了第一晚睡眠评分，手表首页仍显示「积累中」？</strong></summary>

单晚分数只需要那晚的记录完整。压力估计还要有足够多可比日期的静止心率，综合提醒另需同期 HRV 和个人睡眠对照。刚安装时就可以利用已有的健康记录。静止心率指系统标为静止时测得的样本，趋势页里的「静息心率」则是日指标，两者不能互相补齐。

</details>

<details>
<summary><strong>iPhone 已有昨晚的分数，手表显示的还是昨天，怎么办？</strong></summary>

先确认手机「健康」里对应醒来日有数据，再打开知息 **睡眠 → 同步 → 立即同步**，查看「最近读取」和「可读睡眠日」。然后在手表睡眠详情点「从 iPhone 同步」。离线时手表可能保留上一次的结果。若手机成功查询到零条并把空摘要送达手表，手表上的旧摘要会清空。

</details>

<details>
<summary><strong>手机记了水，为什么手表的提醒时间没有变？</strong></summary>

两端至少各打开一次。先在手表确认刚才那杯已计入累计，再看 **设置 → 喝水提醒**。确认选择「喝完再计时」，核对提醒时段和通知权限。同步延迟时，手表只能按已收到的记录安排下一次提醒。错过的提醒不会补发。

</details>

遇到签名、配对或安装错误，可按提示查[安装排错表](docs/INSTALL.md#常见问题)。仍能复现时，欢迎[提交 Issue](https://github.com/Easyli1120/Clamwatch/issues)。请用虚构时间和读数描述问题，避免附上真实健康记录、设备标识或签名文件。

## 参与开发

核心计算通过 Swift Package 单独组织。想核对一条判断，在 Mac 的项目根目录运行 `swift test`，无需连接手表或配置个人签名。

| 想改什么 | 从这里读代码 | 用什么验证 |
| --- | --- | --- |
| 静止心率、HRV 和压力提醒 | [心率比较](Core/PulseEstimate.swift) → [综合判断](Core/PressureAssessment.swift) → [通知](Core/PressureNotice.swift) | [压力场景](Tests/PressureAssessmentTests.swift)、[前台复查](Tests/PressureCadenceTests.swift) |
| 睡眠与六项分数 | [选择主睡眠](Core/MainSleepSessions.swift) → [计分](Core/SleepScore.swift) → [配对同步](Phone/PhoneSleepSync.swift) | [睡眠聚合](Tests/MainSleepSessionsTests.swift)、[分项计分](Tests/SleepScoreTests.swift) |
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
