---
name: task-daily
description: 生成每日任务日报，汇总所有项目的任务进展
version: 1.0.0
triggers:
  - /task-daily
  - 日报
  - 生成日报
  - daily report
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
---

# task-daily — 每日任务日报

## 概述

扫描所有项目的任务状态，生成结构化日报，写入 `~/.tasks/daily/YYYY-MM-DD.md`。

支持两种触发方式：
1. **手动触发** — 用户运行 `/task-daily`，立即生成完整日报
2. **自动触发** — dispatcher 循环调用，根据 `morning_hour` / `evening_hour` 配置决定是否生成

## 执行步骤

### 第一步：读取全局配置

用 Read 工具读取 `~/.tasks/config.yaml`，提取：

- `daily.morning_hour`（早报时间，默认 9）
- `daily.evening_hour`（晚报时间，默认 21）

如果文件不存在，**立即停止**并告知用户：

> ~/.tasks/config.yaml 不存在。请先运行 `/task-pilot` 初始化系统。

### 第二步：判断触发模式与时间槽

用 Bash 工具获取当前日期和小时：

```bash
date +"%Y-%m-%d %H"
```

记录 `today`（YYYY-MM-DD）和 `current_hour`（0-23）。

#### 手动触发（用户直接运行 `/task-daily`）

跳过时间槽检查，直接进入 **第三步**。生成的日报不带时间槽标记。

#### 自动触发（dispatcher 循环调用）

需要进行时间槽检查：

1. 判断当前属于哪个时间槽（三个时段）：
   - `current_hour >= morning_hour` 且 `current_hour < noon_hour` → 时间槽为 `morning`（晨会）
   - `current_hour >= noon_hour` 且 `current_hour < evening_hour` → 时间槽为 `noon`（午检）
   - `current_hour >= evening_hour` 或 `current_hour < morning_hour` → 时间槽为 `evening`（晚报）
2. 检查日报文件 `~/.tasks/daily/<today>.md` 是否已存在：
   - 如果 **不存在** → 继续生成
   - 如果 **已存在** → 用 Grep 工具检查文件中是否包含对应时间槽标记：
     - 晨会标记：`<!-- morning YYYY-MM-DD -->`
     - 午检标记：`<!-- noon YYYY-MM-DD -->`
     - 晚报标记：`<!-- evening YYYY-MM-DD -->`
   - 如果对应标记 **已存在** → 输出"当前时间槽已生成，跳过"并 **停止**
   - 如果对应标记 **不存在** → 继续生成，追加到现有文件

### 第三步：扫描所有项目任务

1. 用 Glob 工具扫描 `~/.tasks/projects/` 下所有项目目录：

```
~/.tasks/projects/*/
```

2. 对每个项目，分别扫描四个子目录下的任务文件：

```
~/.tasks/projects/<project>/queue/*.md
~/.tasks/projects/<project>/active/*.md
~/.tasks/projects/<project>/done/*.md
~/.tasks/projects/<project>/failed/*.md
```

3. 用 Read 工具读取每个任务文件，解析 YAML frontmatter，提取以下字段：

| 字段 | 用途 |
|------|------|
| `id` | 任务编号，用于显示 `#<id>` |
| `title` | 任务标题 |
| `type` | 任务类型（bug-fix / feature / self-iteration / experiment） |
| `status` | 任务状态（queued / active / done / failed） |
| `auto_execute` | 是否自动执行 |
| `completed_at` | 完成时间，用于显示完成时刻 |
| `started_at` | 开始时间 |

4. 将每个任务按所在目录归类到对应状态：
   - `queue/` → 队列中
   - `active/` → 进行中
   - `done/` → 已完成
   - `failed/` → 失败

### 第四步：统计汇总

计算以下统计数据：

| 指标 | 计算方式 |
|------|----------|
| 总任务 | 所有项目所有目录下的任务总数 |
| 完成 | 所有 `done/` 目录下的任务数 |
| 进行中 | 所有 `active/` 目录下的任务数 |
| 队列中 | 所有 `queue/` 目录下的任务数 |
| 失败 | 所有 `failed/` 目录下的任务数 |

### 第五步：扫描明日计划

从所有项目的 `queue/` 目录中，按 `priority` 排序（high > medium > low），取出待执行任务作为明日计划。

对于 `auto_execute: false` 的任务，标注"待确认"；对于 `auto_execute: true` 的任务，标注"待执行"。

### 第六步：按时段生成内容

根据当前时间槽（或手动触发时生成完整版），选择对应模板：

#### 晨会模板（morning）

```markdown
<!-- morning YYYY-MM-DD -->
# 晨会 YYYY-MM-DD

## 昨晚进展
- 自上次晚报以来完成: N 个
- 新增队列: N 个（含派生）

## 今日计划
### <project-name>
- [ ] #<id> <title> (type) — 优先级: high/medium/low
- [~] #<id> <title> — 等待中: <waiting_for>

## 阻塞/待审批提醒
- #<id> <title> — 待审批（/task-approve）
- #<id> <title> — 阻塞中（/task-unblock）

## 元反思
- corrections.md 新增: N 条
- 系统性盲区: <标签>（如有）
- 昨日用户介入: N 次（阻塞 N + 拒绝 N + 手动操作 N）
```

#### 午检模板（noon）

```markdown
<!-- noon YYYY-MM-DD -->
# 午检 YYYY-MM-DD

## 上午进度
- 完成: N 个
- 进行中: N 个
- 新增派生: N 个

## 下午优先
### <project-name>
- [ ] #<id> <title> — 优先级: high
- 优先级调整说明（如有变化）

## 阻塞状态
- #<id> — 已阻塞 Xh，等待: <reason>

## 元反思
- 上午纠正/阻塞模式: <分析>
- 需要调整方向的任务: <如有>
- 上午改进成效: <之前的改进是否生效>
```

#### 晚报模板（evening）

```markdown
<!-- evening YYYY-MM-DD -->
# 晚报 YYYY-MM-DD

## 全天概览
- 总任务: N | 完成: N | 进行中: N | 队列中: N | 失败: N

## 各项目进展
### <project-name>
- [x] #<id> <title> (type) — HH:MM 完成
- [!] #<id> <title> — 失败/拒绝

## 明日计划
- <project>: #<id> <title> — 待执行

## 智能分析
### 跨项目经验
### 效率趋势
### 知识生命周期管理（仅晚报执行）

## 元反思
### 全天 corrections 汇总
- 总纠正: N 次 | 未解决: N 条
- 系统性盲区: <标签分布>
### 反事实推理
- 今日最重要的用户纠正: <描述>
- 如果用户没提出: <影响评估>
### 改进成效
- 之前实施的改进是否生效？<评估>
### 自动派生改进任务
- #<id> <title> → <project>（auto/pending）
```

#### 手动触发模板

手动运行 `/task-daily` 时，生成完整版（合并晨会 + 午检 + 晚报的全部内容），不带时间槽标记。

格式规则：
- 已完成任务（done）：使用 `- [x]`，从 `completed_at` 提取 `HH:MM` 显示完成时间
- 队列中任务（queue）：使用 `- [ ]`，根据 `auto_execute` 显示"待执行"或"待确认"
- 进行中任务（active）：使用 `- [-]`，显示"进行中"
- 失败任务（failed）：使用 `- [!]`，显示"失败"
- 如果某个项目没有任何任务，显示 `（无任务）`
- 每个任务括号内显示 `type`

### 第七步：写入日报文件

目标路径：`~/.tasks/daily/YYYY-MM-DD.md`

#### 手动触发

- 如果文件 **不存在** → 用 Write 工具直接创建
- 如果文件 **已存在** → 用 Write 工具覆盖（手动触发视为刷新）

#### 自动触发

- 如果文件 **不存在** → 用 Write 工具创建，在文件末尾附加对应时间槽标记
- 如果文件 **已存在** → 用 Edit 工具在文件末尾追加新内容

时间槽标记格式：

- 早报：在生成的内容开头插入 `<!-- morning -->`
- 晚报：在生成的内容开头插入 `<!-- evening -->`

当同一天同时有早报和晚报时，文件结构如下：

```markdown
<!-- morning -->
# 日报 YYYY-MM-DD（早报）

## 概览
...

<!-- evening -->
# 日报 YYYY-MM-DD（晚报）

## 概览
...
```

### 第八步：智能分析与改进派生（晚报时执行）

> 仅在生成**晚报**时执行此步骤。早报跳过（早报重在展望，晚报重在复盘）。

#### 8a. 跨项目经验分析

读取所有项目的 `learnings.md`，做跨项目分析：

1. **共性模式识别**：多个项目出现相同类别的经验 → 提取为全局建议
   - 例：3 个项目都记录了"没有测试框架"→ 建议统一引入
2. **高频阻塞点**：统计所有 blocked 任务的 `blocked_reason`，找出重复的阻塞类型
   - 例：多次因"不确定 UI 布局"阻塞 → 建议建立 UI 设计规范
3. **失败模式**：统计 failed 任务的失败原因，找出系统性问题
   - 例：多次因"构建失败"failed → 建议加 CI 或 pre-commit hook

#### 8a-2. 用户纠正模式分析

读取 `~/.tasks/corrections.md`，分析最近 7 天的纠正记录：

1. **标签聚合**：统计每个标签出现的次数
   - 同标签 2+ 次 → **系统性盲区**，必须派生改进任务
   - 示例：`testing` 标签出现 3 次 → agent 的测试能力有结构性缺陷

2. **反事实影响评估**：
   - 读取每条纠正的 `counterfactual` 字段
   - 评估"如果用户没提出"的累计影响（影响了多少任务/多严重）
   - 影响最大的纠正 → 在日报中高亮

3. **未解决纠正**：
   - `resolved: false` 的条目 → 在日报中列出，提醒需要行动

写入日报：
```markdown
### 用户纠正分析
- 最近 7 天纠正: N 次
- 系统性盲区: <标签>（出现 N 次）→ 需要结构性改进
- 未解决纠正: N 条
```

#### 8b. 效率趋势

对比最近 7 天的日报（如存在），分析：
- 任务完成速度趋势（加速/减速/平稳）
- 阻塞率变化（减少说明学习机制生效）
- 派生任务占比（自动发现的问题多不多）

#### 8c. 自动派生改进任务

基于分析结果，向对应项目的 queue/ 派生改进任务：

| 分析发现 | 派生目标 | 类型 | 分类 |
|---------|---------|------|------|
| 多项目共性问题 | task-pilot 自身（`~/.tasks/`）或涉及的项目 | self-iteration | auto |
| 高频阻塞点 | 对应项目 | self-iteration | auto |
| 反复失败的任务模式 | 对应项目 | bug-fix | pending |
| task-pilot 自身的 skill 可以优化 | task-pilot 源码目录 | self-iteration | auto |

**task-pilot 自我改进**：如果分析发现 task-pilot 自身的流程有问题（如日报格式不好用、某个 skill 逻辑有缺陷），派生改进任务到 task-pilot 自己的项目目录（如已注册为项目）。

**限制**：每次晚报最多派生 3 个改进任务，避免膨胀。

#### 8c-2. 知识生命周期管理

对每个项目的 learnings.md 执行以下操作：

**晋升到 Tier 1（project.yaml knowledge）**：
- 扫描 learnings.md 中 `[pattern]` 和 `[style]` 类别的条目
- 如果某条被 3+ 个任务引用（检查 `last_referenced` 频率或 `来源` 中的任务数）→ 晋升
- 晋升方式：将内容追加到 `project.yaml` 的 `knowledge.conventions` 数组
- 晋升后从 learnings.md 中删除该条目
- 在日报中记录：`"晋升 Tier 1: [pattern] IPC 命名约定 → project.yaml"`

**晋升到 Tier 2（global-learnings.md）**：

**类别过滤**（只有以下类别考虑晋升，其他类别本身就是项目特定的）：
- 可晋升：`[pitfall]`, `[decision]`, `[feedback]`, `[compiled]`
- 不晋升：`[pattern]`（项目代码约定）、`[style]`（项目风格偏好）

**"相同主题"判定（三项全满足）**：
1. **类别相同**：上述可晋升类别中的同一种
2. **关键词重叠**：标题+详情字段中，剔除停用词后，≥3 个非停用词共现
3. **无项目特定锚点**：条目内容**不得**包含以下之一：
   - 项目名（在 `~/.tasks/projects/` 下出现的目录名）
   - 具体文件路径（`src/...`、`app/...`、`lib/...` 等）
   - 项目独有的模块/函数/类名（如 `IPCBridge`、`useSubtitle`）
   - 项目特有的命令（如 `npm run dev:subtitle`）

任一项命中 → 仍是项目特定，不晋升。

**晋升操作**：
1. 从 2+ 项目中选取**最具体且通用**的一条作为主文本（或合并）
2. 写入 `global-learnings.md`：
   ```markdown
   ### [<类别>] <规则摘要>
   - **来源**: <project1> #<id1>, <project2> #<id2>, ...
   - **日期**: <首次出现日期> — <最新合并日期>
   - **详情**: <合并后的通用描述>
   - **应用场景**: <跨项目适用的典型情形>
   ```
3. 原各项目 learnings.md 的对应条目**保留但追加标记**：`- **promoted_to**: global-learnings.md (<日期>)`
   - 不删除（保留时间线证据，gbrain 原则）
   - task-loop 5d 加载时，遇到 `promoted_to` 标记 → 不重复读项目条目（已由 Tier 2 覆盖）
4. 日报记录：`"晋升 Tier 2: [decision] <规则摘要> ← <project1>, <project2>"`

**排除测试示例**（不晋升）：
- "[pattern] IPC handler 命名用 camelCase" — [pattern] 类别直接排除
- "[pitfall] src/electron/main/window.ts 中不能用 nodeIntegration" — 含具体路径，排除
- "[decision] subtitle-desktop 统一用 Vitest" — 含项目名，排除

**过期检测**：
- 扫描 `last_referenced` 字段
- 超过 30 天未引用 → 标记 `[stale]`（在条目标题后追加）
- 已标记 `[stale]` 的条目：检查其引用的文件/函数是否仍存在（用 Bash 检查路径）
  - 不存在 → 删除该条目，日报记录 `"过期删除: [pattern] XX（引用的文件已不存在）"`
  - 仍存在 → 保留，重置 last_referenced

#### 8d. 写入分析到日报

在日报末尾追加分析部分：

```markdown
## 智能分析（晚报）

### 跨项目经验
- <发现 1>
- <发现 2>

### 今日新增经验
扫描所有项目的 learnings.md，列出 `日期` 字段为今天的条目：
- [<project>] [<类别>] <标题>
- [<project>] [<类别>] <标题>
如无新增 → 不显示此区块（无噪声原则）

### 效率趋势
- 本周完成: N 个（上周: M 个）
- 阻塞率: X%（上周: Y%）

### 自动派生的改进任务
- #<id> <title> → <project>（auto/pending）
- #<id> <title> → <project>（auto/pending）

### 无改进建议
如果分析后没有发现需要改进的问题，写："本日无改进建议，系统运行正常。"
```

### 第九步：输出确认

向用户输出确认信息：

```
日报已生成: ~/.tasks/daily/YYYY-MM-DD.md

概览: 总任务 N | 完成 N | 进行中 N | 队列中 N | 失败 N
改进任务: 派生 N 个（如有）
```

## 自动触发检测逻辑（供 dispatcher 使用）

dispatcher 循环在每次迭代中调用 task-daily 时，skill 内部自行判断是否需要生成日报。
判断流程如下：

```
读取 config.yaml → 获取 morning_hour / evening_hour
                  ↓
获取当前小时 current_hour
                  ↓
判断时间槽 slot = morning | evening
                  ↓
检查 ~/.tasks/daily/YYYY-MM-DD.md
  ├── 文件不存在 → 生成日报（带 slot 标记）
  └── 文件存在 → grep "<!-- <slot> -->"
        ├── 标记已存在 → 跳过，输出"已生成"
        └── 标记不存在 → 追加生成（带 slot 标记）
```

这样保证：
- 每个时间槽（早/晚）最多生成一次
- dispatcher 可以高频调用而不会重复生成
- 手动触发不受时间槽限制，随时可刷新

## YAML frontmatter 解析规则

任务文件的 frontmatter 格式：

```yaml
---
id: 3
title: "修复登录 token 刷新"
type: bug-fix
priority: high
auto_execute: true
status: "done"
completed_at: "2026-04-14T12:30:00+08:00"
---
```

解析时：
- frontmatter 位于文件开头，由 `---` 分隔
- 字段值可能带引号也可能不带，均需正确解析
- `completed_at` 如果为空字符串或缺失，则不显示完成时间
- `id` 以零填充三位显示（如 `#003`），通过格式化处理

## 注意事项

- 日报目录 `~/.tasks/daily/` 不存在时用 Bash 工具 `mkdir -p` 创建
- 如果没有任何项目注册（`~/.tasks/projects/` 为空），仍然生成日报，但内容为：
  > 暂无注册项目。请运行 `/task-register` 注册项目。
- 所有时间使用本地时区
- 日报文件使用 UTF-8 编码
