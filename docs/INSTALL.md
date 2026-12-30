# 安装与首次使用知息

知息由 iPhone 应用、Apple Watch 应用和表盘组件组成。以下步骤从源码在自己的 Mac 上运行。知息无需注册，真机签名用的 Apple 账户只在 Xcode 中登录。

| 你的目标 | 从哪里开始 |
| --- | --- |
| 先看看界面，没有 Apple Watch 也可以 | [准备 Xcode](#准备-xcode) → [用模拟器体验](#用模拟器体验) |
| 第一次装到自己的手机和手表 | [准备 Xcode](#准备-xcode) → [配置真机签名](#配置真机签名) → [安装到两台设备](#安装到两台设备) |
| 安装成功，想看自己的健康记录 | [第一次打开知息](#第一次打开知息) |
| 之前装过，想更新或到期后重新使用 | [更新与续签](#更新与续签) |
| 编译、安装或同步遇到问题 | [常见问题](#常见问题) |

## 准备 Xcode

1. 在 Mac 上安装完整版 [Xcode](https://developer.apple.com/xcode/)，打开一次，按提示完成初始设置。选用包含 **iOS 27 和 watchOS 27 SDK** 的版本，本项目已用 Xcode 27.3 验证。先对照 [Apple 的 Xcode 系统要求表](https://developer.apple.com/xcode/system-requirements)确认自己的 macOS 和设备系统受支持。
2. 在 **Xcode → Settings → Components** 检查 iOS 和 watchOS 平台支持。要在模拟器中体验哪一端，就下载对应的 Simulator Runtime。即使只运行手机应用，也需安装 watchOS 编译支持，因为手机包中包含手表应用。[Apple 的组件安装说明](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)
3. 从[项目首页](https://github.com/Easyli1120/Clamwatch)选择 **Code → Download ZIP**，完整解压到可写目录。也可直接使用 Git 克隆仓库。以下把同时含有 `CalmWatch.xcodeproj`、`Config` 和 `Phone` 的目录称为项目根目录。双击 **`CalmWatch.xcodeproj`**，确认工具栏的方案菜单能选到 `CalmPhone` 和 `CalmWatch`。只打开 `Package.swift` 时看不到这两个应用方案。

**设备最低版本为 iOS 17 和 watchOS 10。** 编译器需要认识代码中的新版接口，所以构建时需要上面的新版 SDK。设备可以运行较早版本，部分功能有单独的系统要求，例如 watchOS 27 起可在 HRV 详情中读取 RMSSD。手机和手表还必须是 Apple 支持的配对组合，具体取决于硬件及系统版本。[Apple Watch 与 iPhone 兼容性表](https://support.apple.com/zh-cn/118490)

## 用模拟器体验

模拟器可使用项目自带的示例标识，无需配置签名团队、连接真机或启用开发者模式。两端可以分别演示。

1. 在 Xcode 顶部选方案和运行目标。看手机选 **CalmPhone + iPhone 模拟器**，看手表选 **CalmWatch + Apple Watch 模拟器**。选择具体机型，避开 `Any … Device` 这类仅用于构建的目标。
2. 打开 **Product → Scheme → Edit Scheme… → Run**。在 **Info** 确认 Build Configuration 为 `Debug`，在 **Arguments → Environment Variables** 用加号按下表添加并勾选对应的行。名称和值分两栏填写。[Apple 的方案设置说明](https://developer.apple.com/documentation/xcode/customizing-the-build-schemes-for-a-project)
3. 关闭方案设置，按 **⌘R**。切换到另一方案时，重新配置该方案的参数。

| 方案 | 变量名 | 值 | 效果 |
| --- | --- | --- | --- |
| CalmPhone | `ZHIXI_PREVIEW` | `1` | 使用模拟数据 |
| CalmPhone | `ZHIXI_PREVIEW_TAB` | `1` | 演示模式打开压力页。`0` 为睡眠，`2` 为饮水记录 |
| CalmWatch | `ZHIXI_TEST_HRV` | `week` | 显示 HRV 样本和历史 |
| CalmWatch | `ZHIXI_TEST_SLEEP` | `history` | 显示多晚睡眠，可切换日期。改为 `complete` 可看单晚 |
| CalmWatch | `ZHIXI_TEST_PULSE` | `available` | 提供静止心率样本，还需下面的启动参数 |

**手表压力演示**还要在同页 **Arguments Passed On Launch** 添加一行 `-pulseAccessRequested YES`，模拟已经走过授权流程的界面状态。这行参数仅供专用模拟器使用，无法授予系统健康权限。演示成功后，手表首页显示压力参考值，下方是 HRV 读数。点「压力参考」可查看心率对照。

体验结束后，在两套方案里取消勾选自己加的启动参数和环境变量，停止并重新运行。示例数据只在 Debug 模拟器中启用。请用真机验证健康授权、跨设备同步和后台通知。不要把临时演示参数提交到共享方案。

## 配置真机签名

### 先确认账户能做什么

在 **Xcode → Settings → Apple Accounts** 添加自己的 Apple 账户。只在 Apple 的登录界面完成双重认证。请勿把密码、验证码、设备密码、恢复密钥、证书私钥交给项目维护者或写进仓库。知息本身不会索要这些信息。[Apple 账户安全说明](https://support.apple.com/zh-cn/102614)

- **Personal Team** 可用于个人设备开发测试。Apple 列出的免费限制包括最多注册 10 个 App ID、3 台设备、每台设备最多安装 3 个此类应用。App ID 和设备注册 7 天后过期，开发描述文件自签发起有效 7 天。到期需重新构建安装。手机、手表和组件涉及多个标识，请以 Xcode 对每个目标的提示为准。[Apple 开发者账户说明](https://developer.apple.com/help/account/basics/about-your-developer-account)
- **真机签名还要看具体能力。** 知息的两个应用都要求 HealthKit 和后台交付，表盘组件也要求 HealthKit。能登录 Xcode 不代表当前团队能为全部目标签出这些权限。先检查下表三个目标的签名结果。如果 Xcode 明确提示团队不支持某项能力，可先用模拟器，或改用有相应资格且你获准使用的开发团队。不要删掉权限来掩盖签名错误。[iOS 能力表](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) · [watchOS 能力表](https://developer.apple.com/help/account/reference/supported-capabilities-watchos/) · [HealthKit 配置](https://developer.apple.com/documentation/xcode/configuring-healthkit-access)

### 创建只属于这台 Mac 的配置

如果已经安装过自己的版本，先看[更新与续签](#更新与续签)。保留原有 `Config/Local.xcconfig`。

1. 在 Finder 的 `Config` 目录里复制 [Local.xcconfig.example](../Config/Local.xcconfig.example)，把副本改名为 `Local.xcconfig`。确认末尾没有 `.example` 或 `.txt`。也可在项目根目录打开终端执行以下两行。`cp -n` 会保留已有的本地文件。

   ```sh
   cp -n Config/Local.xcconfig.example Config/Local.xcconfig
   open -e Config/Local.xcconfig
   ```

2. 用纯文本编辑副本，替换这两个示例值。配置中不需要引号。

   ```xcconfig
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   ZHIXI_APP_ID = org.example.myzhixi
   ```

   - `DEVELOPMENT_TEAM` 是团队 ID。开发者计划成员可在 [Apple 开发者账户](https://developer.apple.com/account/) 的 **Membership details** 找到 10 位 Team ID。请勿填写邮箱、姓名或证书名称。[Apple 的 Team ID 说明](https://developer.apple.com/help/glossary/team-id/)
   - 如果 Personal Team 没有显示 ID，可在 Xcode 新建一个临时 iOS App 工程，在 **Signing & Capabilities → Team** 选择自己的团队。用 Finder 右键点临时工程的 `.xcodeproj`，选择「显示包内容」。用纯文本编辑器打开 `project.pbxproj`，查找 `DEVELOPMENT_TEAM = …;`，只复制等号后、分号前的团队 ID。无需运行临时应用。
   - `ZHIXI_APP_ID` 填全局唯一的手机 Bundle ID。按反向域名格式自定义，例如把 `org.example.myzhixi` 换成自己控制的域名前缀和应用名。只使用字母、数字、连字符和分隔用的点。不要带通配符、团队 ID 或手表后缀。

3. 保存。工程的 Debug 和 Release 都引用 [Signing.xcconfig](../Config/Signing.xcconfig)，它会自动加载同目录的本地配置。无需把副本拖入应用资源。`Local.xcconfig` 已由项目的 `.gitignore` 忽略，请勿提交或随源码打包。[Apple 构建配置文件说明](https://developer.apple.com/documentation/xcode/adding-a-build-configuration-file-to-your-project)

### 核对三个目标

在 Xcode 左侧点蓝色工程图标，依次选择 **TARGETS → 对应目标 → Signing & Capabilities**。确认 **Automatically manage signing** 已勾选，Team 相同，且 Bundle Identifier 符合下表。`基础 ID` 表示你填写的 `ZHIXI_APP_ID`，后缀由工程自动拼接。

| 目标 | Bundle Identifier | 能力 |
| --- | --- | --- |
| `CalmPhone` 手机应用 | `基础 ID` | HealthKit、Background Delivery |
| `CalmWatch` 手表应用 | `基础 ID.watchkitapp` | HealthKit、Background Delivery |
| `CalmGlance` 表盘组件 | `基础 ID.watchkitapp.glance` | HealthKit |

[手表配置](../Config/App.plist)的 `WKCompanionAppBundleIdentifier` 指向同一基础 ID。只在本地配置中改基础值，避免分别改三个目标造成配对错误。`CalmWatchUITests` 供界面测试使用，日常安装无需运行。真机连接后由 Xcode 办理开发证书、设备注册和描述文件，若组织团队限制自动签名，请联系该团队管理员。[Apple 真机签名和运行说明](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)

## 安装到两台设备

### 连接与开发者模式

1. 确认 Apple Watch 已和**要安装知息的那台 iPhone** 配对。若已配对，无需解除或抹掉手表。首次设置请按 [Apple 配对指南](https://support.apple.com/zh-cn/109015) 操作。
2. 用支持数据传输的线连接 iPhone 和 Mac，保持手机与手表解锁。两端按提示信任自己的 Mac。在 Xcode 运行目标菜单点 **Manage Devices…**，或用 **Xcode → Open Developer Tool → Device Hub**。等系统完成设备准备。部分旧版界面使用 **Window → Devices and Simulators**。
3. 如果系统提示开启开发者模式，在 iPhone 和 Apple Watch 各自的 **设置 → 隐私与安全性 → 开发者模式** 中打开，按提示重启，再解锁并确认。选项通常在开始与 Xcode 配对后才出现。开发者模式会降低部分安全保护，只为自己信任的源码开启。[Apple 开发者模式说明](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
4. 在 Device Hub 确认设备可用。如手表还没出现，保持 iPhone 接线，让 Mac 和手表接入同一可互访的 Wi-Fi，按界面提示完成配对。有些系统版本需要在 Mac 上点 **+ → Pair Nearby Device…**。仅连上同一网络不会自动完成配对。[Apple 设备管理与连接说明](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)

### 先手机，再手表

1. 方案选 **CalmPhone**，目标选自己的 **iPhone**，按 **⌘R**。首次签名时保持 Mac 联网。若系统请求使用钥匙串中的开发证书，核对请求来自本次 Xcode 构建。等手机出现「知息」并能打开，再按 **⌘.** 停止调试。停止调试会结束本次运行，应用仍保留在设备上。
2. 手机上打开 **Watch → 我的手表**，在「App」或「可用 App」中找到「知息」。如果已经自动安装，直接在手表打开。若旁边有「安装」，点它并等进度结束。[Apple 的手表应用安装说明](https://support.apple.com/zh-cn/109023)
3. **要确认手表也运行本次新版本**，或 Watch 列表中没有出现知息，可回到 Xcode 选 **CalmWatch**，目标选与刚才 iPhone 配对的 **Apple Watch**，保持两端解锁后按 **⌘R**。`CalmGlance` 嵌在手表应用里，无需单独安装。
4. 完成后停止调试，分别从两台设备的应用列表点开「知息」。手机应有「睡眠」「压力」「饮水记录」三个标签，手表应有可左右滑动的三个主页。看到授权提示或暂无数据也说明安装和启动已经成功。

## 第一次打开知息

**需要配对同步时，手机和手表各打开一次。** 手表可单独读取本机睡眠。健康数据按功能申请读取权限，通知权限另行申请，知息不向「健康」写入饮水、睡眠或心率记录。

### 在手表上查看睡眠

1. 从手表首页向左滑两次，点睡眠卡片，在详情点 **允许读取睡眠**。授权后可离线查看手表本地记录。还没有记录时，可按 [Apple 睡眠跟踪指南](https://support.apple.com/zh-cn/108906) 设置「通过 Apple Watch 跟踪睡眠」，佩戴入睡后再查看。
2. 如需补充历史，打开 **iPhone 知息 → 睡眠 → 允许读取睡眠**。手机会根据最近 24 个本地自然日的可读记录向手表发送摘要。若已申请过，点右上角同步按钮，选择「检查睡眠读取权限」或「立即同步」，查看「最近读取」和「可读睡眠日」。
3. 在手表睡眠详情点 **刷新睡眠**，可重读本机记录并请求手机更新。请求未能即时送达时可排队等待系统交付。手表每晚只选一个来源，优先采用完整可评分的主睡眠，质量相当时选本机记录。分期不足时可能只显示部分项目。[两端通信由 Watch Connectivity 交付](https://developer.apple.com/documentation/watchconnectivity/wcsession)

### HRV、压力与表盘

- 在手表首页点「压力参考」，选择心率和 HRV 读取权限。也可以在下方点「允许读取 HRV」单独授权心率变异性。手机在「压力」页按提示授权。「趋势与历史」里查看静息心率时，可以另外授权该项。
- 手表首页的压力参考值来自标为静止的心率与个人历史的对照，实测 HRV 和睡眠用于补充判断。下方的 HRV 显示苹果健康中已有的 SDNN 测量。手表应用在前台或手机压力页可见时，每 6 分钟复查已有记录，新记录也可提前触发更新。**复查不会启动一次新测量。** 数据不足时可能显示等待新读数或正在积累记录。
- 如需表盘显示，在 iPhone 的 Watch App 编辑当前表盘，选支持圆形或矩形的复杂功能位置，添加「知息 · 最近 HRV」或「知息 · 压力估计」。表盘更新时间由系统安排，可能晚于应用内显示。

### 饮水与通知

- 手表向左滑一次，在「今日饮水」点「＋300 mL 水」，6 秒内可原位撤销。手机在「饮水记录」也能一键记水。两端的「其他饮品」初始容量均为 300 mL，可调整。两端通过配对连接交换最近一周的记录，离线时可以先记，恢复连接后等待系统同步。
- 首次记录时按需允许通知。手表左上角齿轮 → **喝水提醒**，可查看下次提醒。默认每次记录后重新计时 2 小时，到点提醒一次。默认时段为当地时间 09:00–19:00，超过截止时间顺延至次日开始。手机记录传到手表后才会改变提醒时间。
- 如需其他提醒，在手表设置里分别开启「压力偏高提醒」或「低 HRV 提醒」。压力提醒需同时满足静止心率持续偏高、同期 HRV 偏低和睡眠对照条件，刚安装时常要先积累记录。提醒用于个人观察，不能用于诊断。详见[功能与计算说明](../README.md)。

关闭过权限时，可在 iPhone **健康 → 个人头像 → 隐私 → App → 知息** 检查每个项目及可读日期范围。系统版本不同，入口也可能叫「App 和服务」。HealthKit 会保护读取选择，知息无法仅凭空结果判断是无记录还是缺少权限。[Apple 的健康权限管理](https://support.apple.com/zh-cn/guide/iphone/iph5ede58c3d/ios) · [HealthKit 读取限制](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)

## 更新与续签

**已有安装请保留原来的团队和基础 ID，先不要卸载。** 两端各自保存本机写入的饮水日志，同步的最近一周记录不能替代完整备份。卸载可能丢失本地历史。更换基础 ID 会产生另一个应用，更换团队也可能无法覆盖原安装。

1. 在原工程里更新源码，或在新副本中沿用原来的 `Config/Local.xcconfig`。确认三个目标都使用原团队，各自的 Bundle Identifier 与旧版一致。
2. 用原 Apple 账户登录 Xcode，联网连接设备。按[安装步骤](#先手机再手表)分别运行 `CalmPhone` 和 `CalmWatch`。自动签名会在需要时处理描述文件。无需每次换一个应用标识，也不必为了续签改版本号。
3. 停止调试，手动打开两端，核对原有记录、健康权限与提醒设置。若系统提示签名不匹配，先回查旧团队和标识。没有可用原签名身份时，不能保证原地更新。

Personal Team 的 7 天从**描述文件签发**算起，提前重复运行不保证期限重新计算。使用其他团队时，以 Xcode 实际签发的描述文件和证书有效期为准。源码安装不会通过 App Store 自动更新。[Apple 对描述文件和有效期的说明](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)

## 常见问题

| 现象 | 建议按顺序检查 |
| --- | --- |
| 方案没有 CalmPhone 或 CalmWatch | 重新打开 `CalmWatch.xcodeproj`，在 Product → Scheme → Manage Schemes 检查同名共享方案。若只有包测试，通常是打开了 `Package.swift`。 |
| 找不到 `heartRateVariabilityRMSSD` 或 SDK | 检查当前打开的 Xcode 是否带 iOS 27 和 watchOS 27 SDK，并在 Components 补齐相应平台。只改最低部署版本无法补上新版 API。 |
| `Signing requires a development team` | 检查 `Config/Local.xcconfig` 文件名、所在目录和团队值。若 Xcode 仍显示错误团队，在三个目标的 Build Settings 分别查 `Development Team` 和 `Product Bundle Identifier` 的最终值，注意目标级设置会覆盖工程配置。 |
| `Failed to register bundle identifier` | 首装时换成自己的唯一基础 ID，检查账户配额。续签时先确认旧 ID 所属团队，避免误换 ID。 |
| `No profiles for…`、缺少 HealthKit 权限 | 看错误指向手机、手表还是组件。核对自动签名、团队资格、设备注册和网络。手机与手表还需要 `com.apple.developer.healthkit.background-delivery`。[Apple 后台交付权限说明](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.healthkit.background-delivery) |
| 设备灰色、一直准备中 | 核对设备与 Xcode 的版本兼容，解锁两端，重新连接数据线。在 Device Hub 查看设备旁的具体提示，完成信任、重启确认和配对。 |
| 已安装，但 Xcode 提示无法启动 | 先在设备上直接点开知息。能正常打开时，可先检查调试连接。若系统提示开发者未受信任，只在确认身份是自己的开发账户后，按设备提示到「设置 → 通用 → VPN 与设备管理」检查开发者 App。若此前能打开而现在提示不可用，检查是否需要续签。 |
| 手表已安装，手机数据没过来 | 核对两端属于同一套安装，手机和手表各打开一次。在手表睡眠详情点「刷新睡眠」。若缺少某晚历史，确认手机有该晚可读记录，再点手机的「立即同步」。饮水只交换最近一周。不要通过删除应用或解除配对排查。 |
| 没有压力结果或读数不同步 | 确认两台设备分别能读到相应健康记录，查看实际测量时间。近期没有静止心率、历史样本不足或刚睡醒时，界面会等待。手机与手表可见的健康记录和保留范围可能不同。 |
| 收不到提醒 | 在手表设置检查功能开关和下次提醒时间，在 iPhone 的 Watch App → 通知检查知息，确认专注模式没有静音。手表锁定和系统后台调度都可能影响送达。[Apple 的通知说明](https://support.apple.com/zh-cn/108274) |

求助时可提供 Xcode、macOS、iOS、watchOS 版本，所选方案、目标和第一条报错。请先隐去个人账户、团队标识、设备标识、签名材料、路径中的用户名和真实健康数据。界面问题尽量使用模拟器样例复现。
