# Clamwatch 更新记录

## 1.5 · 构建 20

### 一键记 300 mL 水

手机和手表的快捷按钮、保存逻辑和其他饮品的初始容量共用[一个默认值](Journal/JournalStore.swift)。仍可选择 250 mL 或自定容量。更改只影响新记录，不改写历史、每日目标和已有提醒时段。

[手表饮品交互](Journal/JournalView.swift) · [手机饮水页](Phone/PhoneWaterHome.swift) · [记录、撤销和目标测试](UITests/WatchFlows.swift)

## 1.5 · 构建 19

### 先看静止心率，再看判断依据

- 手表首页显示压力参考和心率距今多久。点下方 HRV 能看实测 SDNN，以及最近七天同一来源自动记录的典型间隔。
- 手机冷启动进入压力页，先显示可用的静止心率结果，随后补齐 HRV 和睡眠信息。
- 静止心率满 15 分钟后标为「上次参考」，满 2 小时隐藏。历史不足时显示积累进度。参考值不直接触发通知。

[计算规则](docs/GUIDE.md#如何理解压力参考) · [时效和采样间隔测试](Tests/LivePressureTests.swift)

## 1.5 · 构建 18

### 手表独立读取睡眠

- 手表直接查询本机获准访问的睡眠记录。iPhone 补全缺少的夜晚或更完整的摘要。
- 同一晚只采用一份记录。手机暂时不可达时可以排队请求更新，不阻塞本机结果。
- 这次更新沿用原来的六项评分规则。已经装过旧版的用户，需要在手表睡眠详情单独允许读取睡眠。

[来源选择](Core/SleepRecordMerge.swift) · [同步状态测试](Tests/SleepSyncStateTests.swift)

## 1.5 · 构建 17

首个公开的源码版本，包含两端应用、表盘组件、Swift Package 测试和 MIT 许可证。

[查看初始版本](https://github.com/Easyli1120/Clamwatch/tree/71e49d3) · [从源码安装与续签](docs/INSTALL.md)
