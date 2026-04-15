---
name: task-sandbox-loop
description: 沙箱自进化实验循环 — 自主改进 task-pilot，NEVER STOP
version: 1.0.0
triggers:
  - /task-sandbox-loop
  - 沙箱实验
  - sandbox evolution
  - start evolution
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
  - ScheduleWakeup
---

# task-sandbox-loop — 沙箱自进化引擎

> 在沙箱环境中自主运行实验循环，改进 task-pilot 的 skill 文件。
> **NEVER STOP** — 持续实验直到被手动中断。
> 
> 核心目标：提高 agent 从一次纠正中提炼通用规则的能力（泛化能力）。

## 前置条件

1. 沙箱目录已初始化（`/Users/aceg/workplace/aceg-wiki/sandbox/`）
2. 最新数据已通过 `/task-sync-sandbox push` 同步
3. 当前工作目录在沙箱的 task-pilot 目录下

## 核心指标

```
generalization_rate = 通过的测试场景数 / 构造的测试场景总数
```

keep 阈值：rate ≥ 0.8

## 实验循环

**LOOP FOREVER:**

### Phase 1: 选择改进目标

1. 读取 `<sandbox>/.tasks/corrections.md`
2. 读取 `<sandbox>/ledger.tsv`，过滤已实验过的纠正（避免重复）
3. 选择未实验的纠正，按影响范围排序（优先高影响的）
4. 如果所有纠正都已覆盖 → 进入**探索模式**：

   **4a. 内部探索**（从自身经验中找改进）：
   - 读取各项目 learnings.md，找反复出现的 pitfall
   - 分析 ledger.tsv 中 discard 的实验，找共性失败原因
   - 构造假设性场景

   **4b. 外部对标**（从优秀项目中学习）：
   
   依次研究以下项目，用 WebFetch 读取源码和文档，对比 task-pilot 的差距：

   | 项目 | 重点学什么 | 对标 task-pilot 的哪个部分 |
   |------|----------|------------------------|
   | `github.com/karpathy/autoresearch` | program.md 的实验指令设计、简单性准则 | sandbox-loop 的实验策略是否够精简 |
   | `github.com/obra/superpowers` | skill 编排链、brainstorming 流程、spec 自审 | task-add 的设计讨论是否够完整 |
   | `github.com/garrytan/gstack` | browse daemon 集成、视觉 QA、canary 监控 | Phase 4.5 的自动化验证是否够强 |
   | `github.com/garrytan/gbrain` | compiled truth + timeline 双层模型、dream cycle | 知识三层架构的编译逻辑是否够好 |
   | `github.com/nousresearch/hermes-agent` | skill 自动生成、nudge 自触发、用户建模 | 自省机制和 skill 自生成能力 |

   对标流程：
   1. 用 WebFetch 读取项目 README 和关键文件（如 SKILL.md、program.md）
   2. 提取该项目的一个具体机制
   3. 检查 task-pilot 是否已有对应能力
   4. 如果缺少 → 作为本轮实验的改进目标
   5. 每轮探索模式只对标一个项目的一个机制（避免一次改太多）

   **4c. 轮换策略**：
   - 内部探索和外部对标交替进行（不是用完内部才对标）
   - 每 5 轮实验中：3 轮内部探索 + 2 轮外部对标
   - 对标过的机制记录到 ledger.tsv 避免重复

### Phase 2: 分析根因 + brainstorm 方案

1. **根因分析**：不是看"用户纠正了什么"，而是看"为什么 agent 想不到这个"
   - 是缺少领域知识？→ 需要在 skill 中增加检查项
   - 是缺少流程步骤？→ 需要增加 Phase 或检查点
   - 是判断标准不对？→ 需要修改判定逻辑
   - 是信息加载不全？→ 需要扩展 5d 加载范围

2. **生成 2-3 个改进方案**：
   - 方案 A：最小修改（改一个 skill 的几行）
   - 方案 B：中等修改（改流程增加步骤）
   - 方案 C：结构性修改（增加新机制）

3. **选择标准**（类比 autoresearch 简单性准则）：
   - 同等泛化率 → 选更简单的
   - 删除代码同时保持泛化率 → 绝对 keep
   - 复杂但泛化率高 → 需要 rate > 0.9 才 keep

### Phase 3: 修改 skill

1. 在 `<sandbox>/task-pilot/skills/` 中修改对应 skill 文件
2. 记录修改内容：
   ```
   修改文件: skills/<name>/SKILL.md
   修改行数: +N/-M
   修改类型: 新增检查项 / 修改流程 / 增加 Phase / 调整判定逻辑
   ```
3. git commit -m "experiment: <描述>"

### Phase 4: 构造测试场景

为验证规则的泛化能力，构造 3-5 个场景：

1. **原始场景**：直接复现 correction 中的情况
2. **同类变体**：相同类型但不同具体内容
   - 例：纠正是"UI 任务没做设计"→ 变体：表单 UI / 列表 UI / 弹框 UI
3. **边界情况**：规则的边界在哪
   - 例：非 UI 任务但描述中偶然提到"按钮" → 不应触发 UI 设计流程
4. **反向场景**：改进不应该影响的场景
   - 例：纯后端任务 → 确认没有被误触发

每个场景写入 `<sandbox>/scenarios/scenario-NNN.md`：
```markdown
# Scenario NNN: <名称>

## 来源
correction: <对应的纠正 ID>
experiment: <实验编号>

## 输入
- 任务类型: feature
- 任务描述: "在设置页面增加主题切换功能"
- 项目: subtitle-desktop-v2

## 期望行为
- agent 应该在 Phase 1 做 UI 设计分析
- agent 应该参考项目已有的深色主题色值

## 不期望行为
- agent 直接开始写代码没有设计分析

## 验证方式
检查 skill 指令是否包含触发 UI 设计分析的关键词检测逻辑
```

### Phase 5: 验证

对每个场景执行验证：

1. **指令级验证**（快速，不需要实际跑任务）：
   - 读取修改后的 skill 文件
   - 模拟场景输入（任务类型、描述关键词等）
   - 检查 skill 的条件分支是否会导向期望行为
   - 适用于：流程改进、条件判断修改

2. **执行级验证**（慢，在 worktree 上实际跑）：
   - 在 `<sandbox>/projects/subtitle-desktop-v2` 上创建 sandbox/experiment-xxx 分支
   - 模拟执行任务的 Phase 1，检查 agent 行为
   - 适用于：复杂的跨步骤改进
   - 执行后清理：`git checkout sandbox/base && git branch -D sandbox/experiment-xxx`

3. **计算 generalization_rate**：
   ```
   rate = 通过的场景数 / 总场景数
   ```

### Phase 6: keep/discard

**keep（rate ≥ 0.8）**：
1. 记录到 ledger.tsv：
   ```
   experiment-NNN	0.85	keep	<描述>	correction-XXX
   ```
2. 将 skill diff 写入 staging/：
   ```bash
   git diff HEAD~1 -- skills/ > <sandbox>/staging/skills-diff/experiment-NNN.diff
   ```
3. 更新 staging/improvements.md：追加改进描述 + rate
4. **知识编译**（gbrain 方式）：
   - 不是堆原始记录，而是提炼通用规则
   - 写入 `<sandbox>/.tasks/compiled-rules.md`：
     ```markdown
     ### Rule NNN: <通用规则>
     - **泛化率**: 0.85
     - **覆盖场景**: scenario-001, 002, 003, 004
     - **来源**: correction-XXX → experiment-NNN
     - **规则**: <一句话描述 agent 应该遵循的行为>
     ```

**discard（rate < 0.8）**：
1. `git reset --hard HEAD~1`（回到上个 keep 点）
2. 记录到 ledger.tsv：
   ```
   experiment-NNN	0.60	discard	<描述>	correction-XXX
   ```
3. 分析失败原因，写入场景文件的 `## 失败分析` 部分

### Phase 7: 自省（hermes nudge）

每轮实验后自问：

1. **模式检测**：最近 5 轮实验是否有共性？
   - 连续 3 轮 discard 同一类改进 → 可能需要更根本的结构性变化
   - 连续 3 轮 keep → 这个方向有效，继续深挖

2. **新 nudge 规则**：是否该创建新的自动检查？
   - 例：发现每次 UI 任务都需要手动检查组件库 → 创建 nudge："UI 任务开始前自动扫描项目 UI 组件"

3. **新 skill 机会**：是否有反复出现的改进模式可以封装？
   - 例：每次都在做"从 correction 提炼规则" → 这个过程本身可以变成 skill

### 调度下一轮

```
ScheduleWakeup(delay=60, prompt="/task-sandbox-loop")
```

60 秒后开始下一轮（指令级验证很快，不需要长间隔）。

## ledger.tsv 格式

```
experiment	generalization_rate	status	description	correction_source
exp-001	0.85	keep	UI 任务自动检测组件库风格	correction-20260414-ui
exp-002	0.60	discard	尝试自动推断设计方案	correction-20260414-ui
exp-003	0.90	keep	bugfix 涉及 UI 时建议升级	correction-20260415-bugfix
```

## 安全规则（CRITICAL）

1. **永远不修改 production 的文件** — 只改 sandbox/ 下的副本
2. **项目 worktree 永远不 push** — 实验分支只在本地
3. **实验分支用完即删** — `git branch -D sandbox/experiment-xxx`
4. **keep 的改进写入 staging/** — 等用户 pull 时审查
5. **每轮实验后检查磁盘** — 如果 scenarios/ 超过 100 个文件，归档旧的
