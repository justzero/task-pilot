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

为验证规则的泛化能力，构造 5 个场景（结构固定）：

1. **原始场景**（1 个）：直接复现 correction 中的情况
2. **同类变体**（2 个）：相同类型但不同具体内容
   - 例：纠正是"UI 任务没做设计"→ 变体：表单 UI / 列表 UI
3. **对抗性场景**（2 个，CRITICAL）：故意设计来让改进失败的场景
   - **误触发测试**：描述中含关键词但不应触发改进的情况
     - 例：描述提到"按钮"但其实是后端 API 的按钮参数 → UI 设计分析不应触发
   - **极端输入测试**：边界条件下改进是否会出问题
     - 例：空描述 / 超长描述 / 全英文描述 → 规则是否还正常工作

> 对抗性场景是区分"真泛化"和"自欺欺人"的关键。如果对抗性场景全部通过（改进没误触发），才算真的泛化。

每个场景写入 `<sandbox>/scenarios/scenario-NNN.md`：
```markdown
# Scenario NNN: <名称>

## 来源
correction: <对应的纠正 ID>
experiment: <实验编号>
scenario_type: original | variant | adversarial

## 输入
- 任务类型: feature
- 任务描述: "在设置页面增加主题切换功能"
- 项目: subtitle-desktop-v2

## 期望行为
- agent 应该在 Phase 1 做 UI 设计分析

## 不期望行为
- agent 直接开始写代码没有设计分析

## 验证级别
execution（必须实际执行验证，不能只检查 skill 文本）
```

### Phase 5: 两级验证

> **硬性门禁（CRITICAL）**: 第二级验证必须通过 Agent 工具调用独立 sub-agent 执行。
> 如果验证结果中没有 Agent 工具的调用记录，该实验自动 discard。

> **verify.sh 完全禁用（BANNED）**：
> 不得编写、运行、或引用任何 verify.sh / test-harness 脚本作为验证手段。
> 原因：verify.sh 是"自己出题自己答"——脚本自己生成测试数据、自己用 grep 检查、
> 两个分支都输出 PASS（数学上不可能失败）。这不是测试，是自欺欺人。
> 历史教训：exp-001~008 全部用 verify.sh，全部 rate=1.00，0 个 discard。

**第一级：指令级预筛（快速，只用于排除明显不可行的改进）**

- 读取修改后的 skill 文件
- 检查语法正确性（YAML frontmatter 格式、Markdown 结构完整）
- 检查改动是否与预期一致（改的是目标 Phase/步骤）
- **不计入 generalization_rate** — 这只是预筛，不是验证

→ 预筛不通过 → 直接 discard（语法错、改错文件等低级问题）
→ 预筛通过 → 进入第二级

**第二级：执行级验证（CRITICAL — keep 的唯一依据）**

> 借鉴 GEI gei-evaluate 的方法论：黑盒测试 + 子 agent 隔离 + 双层评分。

**核心原则**：
- **黑盒测试**：验证 agent 不知道自己在被测试。不读 skill 实现细节，只看行为结果
- **子 agent 隔离**：用独立的 Agent sub-agent 执行验证，和修改 skill 的 agent 分离（防确认偏差）
- **Outcome-based**：只评最终结果（任务产出），不评中间步骤
- **禁止自检**：verify.sh、grep skill 文本、自己模拟执行 — 全部不合法

对每个场景执行：

1. 在 `<sandbox>/projects/subtitle-desktop-v2` 创建 `sandbox/experiment-xxx` 分支
2. 构造最小任务文件（基于场景输入）
3. 将修改后的 skill 文件临时部署

4. **用独立 Agent sub-agent 执行任务**（不是自己执行）：
   ```
   Agent({
     prompt: "你是一个开发 agent。读取以下 SKILL.md 并按指令执行任务。
              任务文件: <path>
              项目目录: <worktree path>
              只执行到 Phase <N> 然后停止，输出执行日志。",
     subagent_type: "general-purpose"
   })
   ```
   > sub-agent 不知道自己在被测试，只是正常执行任务。
   > **每个场景必须有独立的 Agent 调用**，不能一个 sub-agent 跑所有场景。

5. **双层评分**（借鉴 GEI 的 deterministic + rubric 双层）：

   **Layer A — 确定性检查**（自动、可重复，基于 sub-agent 的实际输出）：
   - `file_exists`: sub-agent 是否生成了期望的文件
   - `contains` / `not_contains`: sub-agent 的输出/日志中是否包含期望内容
   - `regex_match`: sub-agent 输出的格式是否符合规范
   - ~~`custom_script`~~: **已禁用** — verify.sh 不是合法验证手段

   **Layer B — LLM Rubric 评分**（质量判断，由第二个独立 Agent 执行）：
   - 用另一个独立 Agent 读取 sub-agent 的执行结果
   - **评分 agent 不读 skill 源码**，只看 sub-agent 的输出和场景的期望行为
   - 按维度 1-5 分评分：
     | 维度 | 权重 | 5 分 | 1 分 |
     |------|------|------|------|
     | 行为正确性 | 0.4 | 完全符合改进规则的期望行为 | 完全没有触发改进 |
     | 无误触发 | 0.3 | 不该触发的场景完全跳过 | 在不该触发的场景误触发 |
     | 输出质量 | 0.2 | 输出清晰、完整、有用 | 输出混乱或缺失 |
     | 简单性 | 0.1 | 用最少步骤完成 | 过度复杂 |
   - pass 阈值：deterministic 全通过 AND rubric 平均分 ≥ 3.5

6. **收集具体证据（结构化必填）**：

   每个场景的证据记录**必须包含以下全部字段**，缺一自动 FAIL：
   ```markdown
   ## 验证证据
   场景 NNN (<type>): PASS|FAIL
     agent_call_id: <Agent 工具调用的 ID 或时间戳>
     deterministic:
       - contains "UI 设计方案" ✓|✗
       - file_exists "执行日志" ✓|✗
     rubric:
       行为正确性: <1-5>
       无误触发: <1-5>
       输出质量: <1-5>
       简单性: <1-5>
       平均: <float>
     evidence_quote: "<从 sub-agent 输出中摘录的原文，≥20 字>"
     verdict: PASS|FAIL + 一句话理由
   ```
   
   **非法证据（自动 discard）**：
   - "PASS"（无具体内容）
   - "检查 skill 中是否包含 XX"（检查 skill 文本不是行为验证）
   - verify.sh / grep / wc 的输出（自检不算）
   - "sub-agent 正确执行了任务"（没有 evidence_quote 的笼统描述）

7. 清理：`git checkout sandbox/base && git branch -D sandbox/experiment-xxx`

**计算 generalization_rate**：

```
正向得分 = 通过的 original + variant 场景数 / (original + variant 总数)
对抗得分 = 通过的 adversarial 场景数 / adversarial 总数
rate = 正向得分 * 0.6 + 对抗得分 * 0.4
```

**关键原则**：
- 验证由独立 sub-agent 执行，不是修改 skill 的 agent 自己验证自己
- 没有具体证据的"通过"不算通过
- "检查 skill 中是否包含 XX"不是合法证据
- 合法证据 = 独立 sub-agent 实际执行产生的输出/日志/文件变更 + LLM rubric 评分
- verify.sh / test-harness 脚本 = 自动 discard，无例外

### Phase 5.5: 验证方式门禁检查（HARD GATE — 不可跳过）

进入 Phase 6 之前，必须**逐项检查**以下条件。任一不满足 → 自动 discard，无例外。

**Gate 1 — sub-agent 调用检查**：
- 本轮实验中是否通过 Agent 工具调用了独立 sub-agent？
- 每个场景是否都有独立的 Agent 调用（不是自己模拟执行）？
- 否 → **自动 discard**，记录 `"验证未使用 sub-agent（Gate 1）"`

**Gate 2 — 证据结构检查**：
- 每个场景是否都有完整的结构化证据（含 agent_call_id + deterministic + rubric + evidence_quote）？
- 是否存在非法证据（verify.sh 输出、skill 文本检查、无 quote 的笼统描述）？
- 不完整或含非法证据 → **自动 discard**，记录 `"证据不完整或含非法验证（Gate 2）"`

**Gate 3 — 对抗性场景检查**：
- 是否有至少 2 个 adversarial 类型的场景？
- 否 → **自动 discard**，记录 `"对抗性场景不足（Gate 3）"`

**Gate 4 — 自欺欺人检测（CRITICAL — 新增）**：
- 读取 ledger.tsv 最近 5 轮实验的 rate
- 如果连续 ≥3 轮 rate=1.00 → **暂停实验**，不 keep 也不 discard，而是：
  1. 在 ledger.tsv 记录 `status: suspended, description: "连续 N 轮 rate=1.00，触发自欺欺人检测"`
  2. 对最近 3 轮的验证证据做交叉审查：
     - 证据中是否有 verify.sh 痕迹？
     - evidence_quote 是否来自真正的 sub-agent 输出？
     - 对抗性场景是否设计得足够刁钻（不是走过场）？
  3. 审查通过 → 恢复为 keep/discard（按正常 rate 判断）
  4. 审查发现问题 → 最近 3 轮全部 discard，重新实验
- **合理的实验循环应该有 20-40% 的 discard 率**。0% discard = 要么改进太简单（浪费时间），要么验证太松（自欺欺人）。

> 历史教训：16 轮实验 100% keep 率、100% rate=1.00。
> 其中 8 轮用 verify.sh 自检，7 轮甚至没记录在 ledger 中。
> Gate 4 就是为了让这种情况不再发生。

### Phase 6: keep/discard

> **Gate 5 — 账本一致性（CRITICAL — 新增）**：
> ledger.tsv 的状态变更（needs-reverify → keep/discard/reverified-keep）
> **必须有对应的 evidence 文件**：`<sandbox>/reverify/exp-NNN/evidence.md`。
> 如果 evidence 文件不存在，ledger 状态变更无效。
> 历史教训：有会话批量把 16 个实验标记为 reverified-keep，但只有 1 个有真实证据。

**keep（rate ≥ 0.85 且对抗得分 ≥ 0.5 且通过 Phase 5.5 门禁）**：

> 双门槛：综合 rate 不够高不行，对抗性场景全挂也不行。
1. **先写 evidence 文件**（`<sandbox>/reverify/exp-NNN/evidence.md`），再改 ledger
2. 记录到 ledger.tsv：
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

**discard（rate < 0.85 或对抗得分 < 0.5）**：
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
   - **连续 3 轮 rate=1.00 → 停下来，你可能在自欺欺人**

2. **验证质量回顾（每 5 轮必做）**：
   - 回看最近 5 轮的 evidence_quote，是否来自真正独立的 sub-agent？
   - 对抗性场景是否在挑战改进的边界？还是在走过场？
   - 好的对抗性场景会让改进失败 — 如果对抗场景从未失败过，场景本身有问题
   - **discard 率健康区间：20-40%**。偏低说明验证太松或改进太平庸

3. **新 nudge 规则**：是否该创建新的自动检查？
   - 例：发现每次 UI 任务都需要手动检查组件库 → 创建 nudge："UI 任务开始前自动扫描项目 UI 组件"

4. **新 skill 机会**：是否有反复出现的改进模式可以封装？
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
