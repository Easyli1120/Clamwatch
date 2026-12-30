# 参与知息开发

欢迎报告问题、改进无障碍体验、补充测试或讨论计算规则。想先跑起来，可以从[模拟器示例](docs/INSTALL.md#用模拟器体验)开始。

## 报告问题

GitHub Issues 是公开的。请写清应用版本、设备型号或模拟器尺寸、系统版本、复现步骤、预期和实际结果。尽量用一两条自造的记录说明问题。例如「傍晚 18:30 记录茶，提醒窗口为 09:00–19:00，预期次日 09:00 提醒」。

请勿上传真实健康记录、Apple 健康导出文件、完整测试报告、个人签名配置、证书或设备标识。截图可用模拟数据重现。发现可能暴露个人信息的问题时，请勿在公开讨论中粘贴敏感内容。详见[隐私说明](PRIVACY.md)。

## 从哪里开始改

| 目录 | 职责 |
| --- | --- |
| [Core](Core) | HRV 参考值、静止心率、压力判断、睡眠分段与评分、提醒排程 |
| [App](App)、[Health](Health)、[Widget](Widget) | 手表界面、健康数据读取和表盘组件 |
| [Phone](Phone)、[SharedPhoneSleep](SharedPhoneSleep) | 手机界面、睡眠读取和跨设备睡眠摘要 |
| [SharedHealth](SharedHealth)、[Journal](Journal) | 两端通用的健康信号处理、饮品记录及同步 |
| [Tests](Tests)、[UITests](UITests) | Swift Package 单元测试和手表交互测试 |

## 验证修改

在 Mac 上，从含有 `Package.swift` 的项目根目录执行以下命令。第一条运行全部核心测试，第二条单独验证睡眠计分。

```sh
swift test
swift test --filter SleepScoreTests
```

应用改动还需打开 `CalmWatch.xcodeproj`。选 **CalmPhone** 和 iPhone 模拟器构建，可以一并检查嵌入的手表应用和组件。改动手表界面时选 **CalmWatch** 和专用 Apple Watch 模拟器，在测试导航器中运行相关的 [WatchFlows](UITests/WatchFlows.swift) 用例。部分用例会修改本地设置和饮品记录，请使用空白测试环境。

签名、系统健康授权、后台送达和跨设备同步需要真机验证。在提交说明中区分自动化测试、手工验证和仍待验证的情况。

## 提交变更

- 每个拉取请求聚焦一个问题，说明对手表和手机用户的影响。界面改动附上模拟器截图，留意较小屏幕和较大字号。
- 调整阈值或分数时，补充边界值与数据缺失的回归测试，更新[计算规则](docs/GUIDE.md)。写明依据、误报和漏报的取舍。
- 保持旧记录可读。变更同步格式时，考虑手机和手表分别升级的过程。
- 提交前检查 `git diff --cached --check` 和 `git diff --cached --stat`。本地签名只放在已忽略的 `Config/Local.xcconfig`。
- 只贡献自己有权按本项目 [MIT 许可证](LICENSE)公开的代码和素材。

## 复现项目首页

- 执行 `./Scripts/demo.sh`，用固定的模拟记录运行应用的 Swift 核心代码。加上 `--json` 可查看结构化结果，示例值变化时请同时核对实现、测试和文档。
- 执行 `python3 Scripts/check_docs.py`，检查已纳入 Git 的文件名和文档相对路径。它只覆盖已知的本机文件类型，仍需手动检查暂存内容和截图。
- [Swift checks](.github/workflows/swift.yml) 在 macOS 上执行文档检查、Swift Package 测试与演示。完整的 Xcode 构建和设备验证单独进行。
- 封面由 [cover.html](docs/artwork/cover.html) 直接引用项目图标和模拟器截图。用 1600 × 656、缩放 100% 的浏览器视口渲染，截图存为 `docs/images/cover.png`。发布前确认画面使用模拟数据。
