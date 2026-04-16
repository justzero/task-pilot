---
name: task-loop
description: 项目级任务消费循环 — 周期性轮询队列、执行任务、管理生命周期
version: 1.0.0
triggers:
  - /task-loop
  - 任务循环
  - 开始执行任务
  - task loop
  - start task loop
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
  - ScheduleWakeup
---

# task-loop — 项目级任务消费循环

> 这是 task-pilot 系统最核心的 skill。在项目目录内启动后，通过 ScheduleWakeup
> 周期性轮询任务队列，自动（或提示审批后）执行任务，并管理任务从 queue → active → done/failed 的完整生命周期。

## 关键规则速查（CRITICAL — 执行时随时参考）

| 阶段 | 规则 | 详见 |
|------|------|------|
| **Phase 1** | 修改型任务必须做依赖影响扫描 (grep import) | step 3b |
| **Phase 1** | UI 关键词触发 UI 设计分析 | step 4 |
| **Phase 1** | 两维度复杂度预检（步数+放大词，排除引号） | step 5b |
| **Phase 1** | 方案对比 2-3 个（仅 5b 预警触发；有锚点跳过） | step 5c |
| **5d 加载** | 多 redo 块取最后一个，搜索限定在 ## 执行日志 | step 6 |
| **5d 加载** | 主动 Nudge — top 3 相关经验写入执行日志 | step 8 |
| **Phase 4** | code-reviewer 三级跳过：文档skip/配置安全审/源码全审 | step 9 |
| **Phase 4.5** | dev server 启动最多等 60 秒 | step 14 |
| **Phase 4.5** | 功能验证必须 [AC-N] 映射 + 可观测证据（防 success theater） | step 15 |
| **Phase 2** | RED 完整性 — 新测试意外 PASS 必须诊断（实现已存在/弱断言/错 mock/D 类豁免） | step 6 |
| **5g 报告** | Spec 一致性声明（否/是+scope/是+format，三行，括号必填） | step 1b |
| **5f-2** | 复盘 3 问：学到什么/派生什么/知识鲜度 | 强制检查点 |
| **5g merge** | 分支新鲜度检查（0/1-10/10+ commit） | merge 前 |
| **5g merge** | post-merge canary (build+test)，失败自动 revert | merge 后 |
| **5g 报告** | diff 在 checkout 前收集，空 diff 有提示文案 | step 5 |
| **5g 报告** | 耗时含阻塞声明 | step 7 |
| **5h 失败** | 日志记录 Phase 编号（Phase <N>） | step 1 |
| **派生** | 深度限制 3 层，链中断用已知深度 | 派生规则 8 |

## 前置条件

1. `~/.tasks/` 目录已初始化（通过 `/task-pilot` 完成）。
2. 当前项目已注册（通过 `/task-register` 完成）。

如果任一条件不满足，立即停止并告知用户运行相应命令。

## 核心概念

- **一次 tick**：每次被 ScheduleWakeup 唤醒后执行的完整检查-执行流程。
- **循环机制**：每次 tick 结束时，通过 ScheduleWakeup 调度下一次 `/task-loop` 唤醒，实现持续轮询。
- **原子性**：任务文件在目录间的移动使用 Bash `mv` 命令，保证原子性。

## 执行流程（每次 tick）

### 第一步：识别当前项目

1. 获取当前工作目录（cwd）。
2. 扫描 `~/.tasks/projects/` 下所有子目录，读取每个项目的 `project.yaml`，找到 `path` 字段与 cwd 匹配的项目。
3. 如果未找到匹配的项目，**停止**并告知用户：

   > 当前目录未注册为 task-pilot 项目。请先运行 `/task-register`。

4. 记录项目名称 `<name>` 和 `default_branch`。

### 第二步：检查 active/ 目录

用 Bash 工具检查 `~/.tasks/projects/<name>/active/` 是否有文件：

```bash
ls ~/.tasks/projects/<name>/active/*.md 2>/dev/null
```

如果 active/ 中存在 **多于一个** 文件，这是异常状态。读取每个文件的 `started_at`，保留 `started_at` 最早的那个文件，将其余文件全部移至 `failed/`，更新其 frontmatter `status: "failed"`、`result: "zombie-timeout"`、`completed_at: "<当前 ISO 8601 时间戳>"`，并在每个被移除文件的执行日志中记录：`[<时间戳>] active/ 存在多个任务文件（异常），仅保留 started_at 最早的任务，本任务移至 failed/`。处理完毕后，继续以保留的那个文件进入情况 A 的逻辑。

#### 情况 A：active/ 有文件

读取该任务文件的 frontmatter，检查 `status` 和 `started_at` 字段：

**首先检查 status**：如果 `status: "blocked"` → 这是等待用户回复的合法阻塞任务，**跳过僵尸检测**，直接进入第四步处理。blocked 任务可能在 active/ 中待数天，这是正常的。

0. 如果 `started_at` 为空或无法解析为有效时间戳，视为僵尸任务（可能由崩溃的 session 遗留）。直接将该文件从 `active/` 移至 `failed/`，更新 frontmatter `status: "failed"`、`result: "zombie-timeout"`、`completed_at: "<当前 ISO 8601 时间戳>"`，并在执行日志中记录：`[<时间戳>] started_at 为空或无法解析，判定为崩溃遗留僵尸任务，移至 failed/`。然后继续执行后续步骤（检查队列）。
1. 计算 `started_at` 距离当前时间的差值。
2. 如果 **超过 2 小时**（僵尸任务）：
   - 用 Bash `mv` 将该文件从 `active/` 移至 `failed/`：
     ```bash
     mv ~/.tasks/projects/<name>/active/<task>.md ~/.tasks/projects/<name>/failed/<task>.md
     ```
   - 用 Edit 工具更新 frontmatter：
     - `status: "failed"`
     - `result: "zombie-timeout"`
     - `completed_at: "<当前 ISO 8601 时间戳>"`
   - 在文件的 `## 执行日志` 部分追加一行：
     ```
     [<时间戳>] 任务超时（started_at 距今超过 2 小时），标记为僵尸任务并移至 failed/
     ```
   - 输出提示后继续执行后续步骤（检查队列）。
3. 如果 **未超过 2 小时**（任务正在正常执行）：
   - 输出：`任务 <id> 正在执行中，跳过本次 tick。`
   - 跳到 **第六步（调度下一次 tick）**，使用 270 秒间隔。

#### 情况 B：active/ 为空

继续 **第三步**。

### 第三步：扫描 queue/ 并排序

1. 列出 `~/.tasks/projects/<name>/queue/` 下所有 `.md` 文件。
2. 如果没有任务文件：
   - 输出：`队列为空，暂无待执行任务。`
   - 跳到 **第六步（调度下一次 tick）**，使用 270 秒间隔。
3. 如果有任务文件：
   - 读取每个文件的 frontmatter，提取 `priority` 字段。
   - 按优先级排序：`high` > `medium` > `low`。
   - 同优先级按文件名中的 id（数字前缀）升序排列（先到先执行）。
   - 选择排序后的第一个任务作为本次执行目标。

### 第四步：检查阻塞状态

读取目标任务文件的 `status` 字段：

- **`status: "blocked"`** → 该任务之前执行时遇到阻塞，等待用户回复。检查是否有用户回复：
  1. 读取任务文件中 `## 用户回复` 部分
  2. 如果有新的回复内容（`blocked_at` 之后的回复）→ 清除 blocked 状态，将任务视为"继续执行"，进入 **第五步**
  3. 如果没有回复 → 跳到 **第六步**（270 秒间隔）
- **`status: "queued"`** → 进入 **第四步 b（依赖检查）**
- **`status: "pending_approval"`** → 跳过，检查队列中下一个任务
- **`status: "waiting"`** → 跳过，检查队列中下一个任务

> 注意：不再区分 auto_execute。**所有 queued 任务都自动执行**。

### 第四步 b：依赖检查

读取任务文件的 `depends_on` 字段：

- **`depends_on` 为空数组 `[]` 或字段不存在** → 无依赖，直接进入 **第五步**
- **`depends_on` 非空** → 逐个检查依赖任务状态：

  对每个依赖 ID，在当前项目的 queue/active/done/failed/ 中查找对应任务文件（`<dep_id>-*.md`）：

  | 依赖任务状态 | 处理 |
  |------------|------|
  | 在 `done/` 且 `merged: true` | 依赖已满足（代码已在主分支），继续检查下一个 |
  | 在 `done/` 但未 merge | 依赖已完成但代码在分支上，记录需要在任务分支上 merge 依赖分支 |
  | 在 `queue/` 或 `active/` | 依赖未完成 → **跳过当前任务**，检查队列中下一个 |
  | 在 `failed/` | 依赖失败 → 当前任务标记 `blocked`，`blocked_reason: "依赖任务 #<dep_id> 失败"` |
  | 找不到 | 警告日志，视为已满足（可能是很早之前完成并归档的任务） |

  **全部依赖满足后**：
  - 如果有未 merge 的依赖 → 记录到变量 `pending_merges`（后续 5c 创建分支后先 merge 这些依赖分支）
  - 进入 **第五步**

### 第五步：执行任务

这是核心执行阶段，按以下子步骤严格顺序执行：

#### 5a. 移动任务文件到 active/

```bash
mv ~/.tasks/projects/<name>/queue/<task>.md ~/.tasks/projects/<name>/active/<task>.md
```

#### 5b. 更新 frontmatter

用 Edit 工具更新任务文件（现在位于 active/ 目录）：

- `status: "active"`
- `started_at: "<当前 ISO 8601 时间戳>"`

#### 5b-2. 任务文件结构验证（fail-fast 门禁）

在创建分支之前，验证任务文件的完整性。不完整的任务浪费执行上下文：

1. **YAML frontmatter**：`id`、`title`、`type`、`status` 字段必须存在且非空
2. **## 描述**：section 必须存在且内容非空（不含 `<placeholder>` 或纯空白）
3. **## 验收标准**：section 必须存在且至少有 1 条 `- ` 开头的条目

任一条不满足 → 任务文件回到 `queue/`（mv active/ → queue/），恢复 status 为 queued，清空 started_at，在执行日志记录：`[时间戳] 任务文件结构不完整（缺少: <具体缺失项>），放回队列`。跳到第六步（60 秒间隔）。

> 来源于 "测试框架缺失应事前拦截" 和 "条件分支导致正常路径被跳过" 两条经验的泛化：
> 所有前置条件都应在开始执行前校验，而不是执行到一半才发现缺失。

#### 5c. 创建任务分支

首先检查工作区是否干净：

```bash
git status --porcelain
```

如果输出非空（工作区有未提交的更改），尝试暂存：

```bash
git stash
```

如果 `git stash` 失败，将任务文件从 `active/` 移至 `failed/`，更新 frontmatter `status: "failed"`、`result: "failed"`、`completed_at: "<当前 ISO 8601 时间戳>"`，在执行日志中记录：`[<时间戳>] 工作区存在未提交更改且 git stash 失败，无法创建任务分支`，然后跳到 **第六步（调度下一次 tick）**，使用 60 秒间隔。

工作区干净后，确定基线分支并创建任务分支：

1. 读取任务文件的 `base_branch` 字段
2. 如果 `base_branch` 非空 → 使用它作为基线分支
3. 如果 `base_branch` 为空 → 回退到 `project.yaml` 的 `default_branch`

```bash
git checkout <base_branch 或 default_branch>
git pull origin <default_branch>
git checkout -b task/<id>-<slug>
```

其中 `<slug>` 从任务文件名中提取（去掉 `<id>-` 前缀和 `.md` 后缀）。

**5c-2. 合并依赖分支（如有）**

如果第四步 b 记录了 `pending_merges`（依赖任务已完成但未 merge 的分支列表）：

```bash
# 对每个未 merge 的依赖分支
git merge <dep_branch> --no-ff -m "merge dep: task #<dep_id> for task #<id>"
```

- merge 成功 → 继续
- merge 冲突 → 触发阻塞：`blocked_reason: "合并依赖分支 <dep_branch> 时冲突，需人工解决"`

#### 5d. 加载上下文与三层知识

按以下顺序加载，后加载的覆盖先加载的（更具体的优先）：

1. **Tier 2 全局经验**：读取 `~/.tasks/global-learnings.md`（如存在）— 跨项目通用偏好
2. **Tier 1 项目画像**：读取 `~/.tasks/projects/<name>/project.yaml` 的 `knowledge` 字段 — 技术栈、约定、开发命令
3. **Tier 3 项目战术经验**：读取 `~/.tasks/projects/<name>/learnings.md`（如存在）— 具体经验
   - 加载时，对每条被实际参考的经验，更新其 `last_referenced: <today>` （用于过期检测）
4. **项目 CLAUDE.md**：读取项目 `CLAUDE.md`（如存在）— 项目级指令
5. **任务文件**：读取 `## 描述`、`## 验收标准`、`## 上下文`、`## 预判问答`、`## 设计决策`
6. **重做上下文**（如有）：在 `## 执行日志` section 内检查是否包含 `--- Redo at` 标记
   - **搜索范围**：仅限 `## 执行日志` section（从 `## 执行日志` 到下一个 `##` 或文件末尾），不扫描 `## 描述` 等其他 section
   - **多次重做**：如果存在多个 `--- Redo at` 块，取**最后一个**（最近一次重做的上下文最相关）
   - 存在 → 这是一个重做任务。读取最后一个 redo 块下方的 `上次结果`、`上次失败原因`、`重做策略` 行
   - 将失败原因和重做策略作为**最高优先级约束**纳入执行计划 — 必须针对上次失败点做出不同选择
   - 在执行日志记录：`[时间戳] 检测到重做任务（第 N 次），上次失败原因: <原因>，策略: <策略>`
   - 不存在 → 跳过（首次执行的任务）
7. 综合以上信息形成执行计划

8. **主动 Nudge（hermes 机制）**：从已加载的 learnings 中，筛选与当前任务最相关的 `[pitfall]` 和 `[feedback]` 条目（按关键词匹配任务的 title + description + type）。取 top 3 条，以 **⚠ NUDGE** 格式写入执行日志：
   ```
   [时间戳] ⚠ NUDGE（基于项目经验库）:
     1. [pitfall] 桌面版设置页用 index.tsx 而非 more.tsx — 关联: 任务涉及设置页
     2. [feedback] 功能测试必须启动真实 app 验证 — 关联: 任务涉及 UI
     3. [compiled] 验证策略必须覆盖多层 — 关联: 任务类型为 feature
   ```
   - Nudge 条目在 Phase 4 自审时作为**必检清单**（不是可选参考）
   - `[compiled]` 条目优先于未编译的单条经验
   - 无匹配条目 → 跳过 nudge，记录 `[时间戳] Nudge: 无相关经验`

#### 5e. 执行任务（核心 — TDD + 边做边学）

根据任务描述、验收标准和已加载的上下文，按 TDD 流程执行任务。

**Phase 1: 探索与规划（不写代码）**

1. **探索项目结构**：读取项目根目录文件列表、`package.json`/`Cargo.toml`/`go.mod` 等，理解技术栈、目录结构、构建方式
2. **探索现有测试（关键检查点）**：
   - 查找项目已有的测试目录和测试框架（`__tests__/`、`test/`、`*.test.*`、`*.spec.*`）
   - 检查 `package.json` / `pyproject.toml` / `go.mod` 中是否有测试相关依赖（vitest/jest/pytest/go test）
   - 检查是否有测试配置文件（`vitest.config.*`、`jest.config.*`、`pytest.ini`、`conftest.py`）
   - 检查 learnings.md 中是否有关于测试框架的记录

   **如果发现项目没有测试框架**（无测试目录 + 无测试依赖 + 无测试配置）：

   > 这是一个阻塞性前置条件 — 没有测试框架就无法走 TDD 流程。

   a) 将当前任务**放回 queue/**（mv active/ → queue/），恢复 status 为 queued，清空 started_at
   b) 切换回默认分支，删除刚创建的任务分支
   c) 创建一个 **high 优先级**的前置任务到 queue/：
      ```
      title: "引入测试框架（TDD 前置条件）"
      type: self-iteration
      priority: high
      source: derived
      status: queued
      ```
      描述中根据项目技术栈推荐合适的框架（JS/TS→Vitest，Python→pytest，Go→内置 go test）
   d) 在执行日志记录：`[时间戳] 项目缺少测试框架，当前任务放回队列，先派生测试环境任务`
   e) 跳到第六步（60 秒间隔）— 下次 tick 会先执行 high 优先级的测试框架任务，完成后再回到当前任务

3. **探索相关代码**：基于任务描述中的关键词，搜索并阅读相关模块代码 — **同时观察编码模式并记录到 learnings.md**

3b. **依赖影响扫描**（修改型任务必做）：
   如果任务涉及修改已有代码（bug-fix / self-iteration / 修改型 feature），对每个计划修改的文件/函数：
   ```bash
   # 查找所有 import/require 该模块的文件
   grep -r "import.*from.*<module>" src/ --include="*.ts" --include="*.tsx" -l
   grep -r "require.*<module>" src/ --include="*.js" -l
   ```
   - 记录依赖方列表到执行日志：`[时间戳] 依赖影响: <module> 被 N 个文件引用: <列表>`
   - 如果修改涉及 export 名称变更 / 函数签名变更 / 接口变更 → 所有依赖方必须在执行计划中列为需更新项
   - 在 Phase 3 实现时，**同步更新所有依赖方**，不留"下次再改"

   > 来源: exp-015 canary 场景 — 重构 export 未更新外部消费方导致 merge 后 build 失败。
   > 防线前移：在 Phase 1 就识别影响范围，而非在 Phase 4.5/canary 才发现。

4. **UI 设计分析**（仅当任务涉及 UI 变动时）：

   **检测信号**：任务描述或标题中包含以下关键词之一：UI、弹框、弹窗、modal、按钮、button、页面、布局、样式、style、CSS、设计、dialog、表单、form、菜单、图标

   如果命中，执行 UI 设计子步骤：
   - a) 分析项目现有 UI 风格：主题色、组件库（antd/shadcn/自定义）、间距规范、圆角/阴影风格
   - b) 查看相关页面/组件的现有代码和样式，截取设计模式
   - c) 查看项目中其他类似组件的实现作为参考（如已有 modal，新 modal 应风格一致）
   - d) 制定 UI 设计方案，记录到执行日志：
     ```
     [时间戳] UI 设计方案:
       - 布局: <描述>
       - 尺寸: <宽高/间距>
       - 配色: <使用的色值>
       - 组件: <使用哪些组件>
       - 参考: <项目中的参考组件>
     ```
   - e) 如果任务文件有 `## 设计决策` 且某项标注"交给 agent"→ 在此步骤做出决策并记录

5. **制定执行计划**：基于探索结果，将任务拆解为 3-8 个子步骤，每步有明确的产出物

5a. **可执行性判断**（Phase 1 探索后的最后检查）：
   如果探索阶段发现以下情况，**defer 该任务**（放回 queue 而非阻塞）：
   - 外部依赖未就绪（API 未上线、设计稿未完成、第三方服务不可用）
   - 前置任务的代码虽已 merge 但效果需要观察（需要等数据积累）
   - 项目环境有临时问题（CI 挂了、构建环境坏了）但不是本任务造成的
   
   **defer 操作**：
   1. 检查执行日志中已有的 `延期:` 记录数量（`defer_count`）
   2. 在执行日志追加 `[时间戳] 延期(第<defer_count+1>次): <原因>，放回队列`
   3. 根据 defer_count 决定处理方式：
      - **第 1-2 次**：将任务从 active/ 移回 queue/，恢复 status 为 queued，清空 started_at
      - **第 3 次**：将 status 改为 `waiting`，`waiting_for` 设为延期原因。waiting 状态的任务不会被 loop 自动拉取，需用户通过 `/task-approve` 手动激活（确认外部条件已就绪）
   4. 如果 queue/ 中有其他任务 → 跳到第六步（60 秒间隔）
   5. 如果 queue/ 为空 → 跳到第六步（270 秒间隔）
   
   > 与 blocked 的区别：blocked 是有具体问题需要用户回答，defer 是客观条件不满足但不需要用户操作。
   > 与 failed 的区别：failed 是执行出错，defer 是主动判断不适合现在执行。

5b. **复杂度预检（防超时）**：计划制定后，快速评估执行风险。两个维度同时检查：

   **维度 A — 数量指标**（步骤数 + 文件数）：
   - **正常**：≤8 步且 ≤10 文件 → 继续
   - **高复杂度**：>8 步或 >10 文件 → 记录 `[时间戳] ⚠ 复杂度预警: <N>步/<M>文件`，继续执行但聚焦核心路径
   - **过大**：>15 步或 >20 文件 → 阻塞，`blocked_reason: "任务范围过大（<N>步/<M>文件），建议拆分"`

   **维度 B — 范围放大词检测**（防止"少步骤但每步巨大"的隐性超时）：
   - 扫描每个子步骤的描述，检查是否含范围放大词：`整个`、`全面`、`所有`、`重写`、`整套`、`完整重构`
   - **排除引号内文本**：引号（`'...'` 或 `"..."`）内的放大词不计入（可能是用户反馈原文引用，非步骤本身的范围）
   - 含放大词的步骤 ≥2 个 → 视为高复杂度（等同维度 A 的高复杂度），记录预警
   - 含放大词的步骤 ≥3 个 → 视为过大任务（等同维度 A 的过大），触发阻塞
   - 含放大词 1 个且维度 A 正常 → 不升级，但在日志记录 `[时间戳] 注意: 步骤 "<步骤名>" 范围较大`

   > 核心价值：zombie-timeout 是 2 小时后才发现任务太大。预检在 Phase 1 就给出预警。维度 B 弥补了纯数量指标的盲区（3 个 massive 步骤看似简单但实际超时）。

5c. **方案对比（仅当 5b 复杂度触发预警时必做，借鉴 superpowers brainstorming）**：
   
   5b 任一维度命中"高复杂度"或"过大"（未 skip/阻塞）→ 本步强制执行。维度 A 和 B 都"正常"的任务 → **跳过 5c**（避免为简单任务增加负担）。
   
   **跳过情况**（满足任一即跳过，记录理由）：
   1. 任务描述明确指定实现路径（含"按 X 实现"/"用 Y 方案"/"参考 Z 做法"等锚点）—— 用户已选好方案
   2. bug-fix 类型且根因定位明确（堆栈指向具体代码位置）—— 修复点唯一
   3. 任务是某 compiled rule 的直接应用（Phase 1 nudge 命中明确执行路径）
   
   **对比内容**（写入执行日志）：
   ```
   [<时间戳>] 方案对比（complexity 预警触发）:
     方案 A: <一句话概要>
       优点: <1-2 点>
       缺点: <1-2 点>
     方案 B: <一句话概要>
       优点: <1-2 点>
       缺点: <1-2 点>
     [方案 C: ...]  # 可选，≥2 个必填
     选择: <方案名>
     理由: <基于任务约束/既有架构/简单性等的决策依据>
   ```
   
   **最少 2 个方案**。"选择"必须明确指向其中之一（不能是"综合 A+B"）。
   
   **跳过格式**：
   ```
   [<时间戳>] 方案对比: 跳过（理由: <跳过情况编号 1/2/3 + 具体 anchor 引用>）
   ```
   
   核心价值：复杂任务的默认失败模式是"走第一个想到的方案"。强制对比 2+ 方案并写下缺点，让 agent 必须直面权衡，而不是在 Phase 3 中途发现方案不可行。

**Phase 2: 先写测试（RED）**

5. **根据验收标准写测试**：为每条验收标准编写至少 1 个测试用例
   - 使用项目已有的测试框架和风格（从 Phase 1 探索中获得）
   - 如果项目没有测试框架，根据技术栈选择合适的：Jest/Vitest（TS/JS）、pytest（Python）、go test（Go）
   - 测试覆盖：正常路径 + 至少 1 个边界/异常路径
6. **运行测试确认失败（RED 完整性检查）**：
   ```bash
   # 根据项目测试命令运行
   npm test / pnpm test / pytest / go test ./...
   ```
   - 已有测试应该仍然 **PASS**（确认没有破坏环境）；已有测试失败 → 先修复环境问题
   - 新写的测试应该 **FAIL**（因为实现还没写）
   
   **如果新写的测试在 RED 阶段意外通过**（任一条 AC 对应的新测试 PASS）— **不得直接进入 Phase 3**，先诊断：
   
   | 可能原因 | 诊断动作 | 应对 |
   |---------|---------|------|
   | A. 实现已存在 | grep 被测符号是否已在代码库中 | 确认存在 → 任务可能已完成，move to done 并记录；不完全覆盖 → 把 AC 精化到当前未实现部分 |
   | B. 测试断言过弱 | 检查断言是否为同义重复（expect(x).toBeDefined() 类、`expect(true).toBe(true)` 类、未用到被测符号） | 强化断言到真正触达业务行为，重跑 |
   | C. 测试引入逻辑错 | 检查 mock/stub 是否把被测对象替换成返回固定值 | 修正 mock 只 stub 依赖，保留被测逻辑 |
   | D. 部分 PASS 为正常 | 任务是"为已有模块补充 X 功能"，已有覆盖的 AC 本就 PASS | 仅新增 AC 对应的测试必须 FAIL；记录区分 |
   
   把诊断结果写入执行日志：
   ```
   [<时间戳>] RED 完整性: <N> 条新测试中 <M> 条意外 PASS
     分类:
       - <测试名>: 原因 <A|B|C|D>，<应对摘要>
     结果: <已强化断言 | 已标记任务完成 | 已修正 mock | D 类可接受>
   ```
   
   只有当**所有新增 AC 对应的测试**至少有一条 FAIL（或全部因 D 类确认可接受）→ 继续 Phase 3。否则循环此步直至 RED 清晰。

**Phase 3: 实现代码（GREEN）**

7. **写最小实现让测试通过**：
   - 按 Phase 1 的计划逐步实现
   - 每完成一个子步骤就运行一次测试，确认进展
   - 遵循项目已有的代码风格（从 learnings.md 和 CLAUDE.md 获取）
8. **全量运行测试**：
   ```bash
   npm test / pnpm test / pytest / go test ./...
   ```
   - 所有测试（新写的 + 已有的）必须 **ALL PASS**
   - 如果有失败 → 修复，不跳过

**Phase 4: 重构与验证（REFACTOR）**

9. **独立代码审查（code-reviewer subagent）**：
   先运行 `git diff <base_branch>...HEAD`，按 diff 内容三档处理：
   - **diff 为空** → 跳过 review，记录 `[时间戳] code-review: diff 为空，跳过`，进入 step 10
   - **diff 仅含纯文档文件**（.md / .txt / 图片等）→ 跳过 review，记录 `[时间戳] code-review: 仅文档变更，跳过`，进入 step 10
   - **diff 含配置文件但无源码**（.json / .yaml / .toml，无 .ts/.tsx/.js/.jsx/.py/.go/.rs）→ 调用 code-reviewer，指示只关注安全和依赖变更
   - **diff 含源码变更** → 将 diff 发给 `code-reviewer` subagent 做独立审查
   
   code-reviewer subagent 必须检查：
   - 编码风格（是否符合项目规范）
   - 硬编码（应提取为配置的值）
   - 重复代码（可复用已有模块的段落）
   - 安全问题（未校验输入、SQL 注入、XSS、secrets 泄露）
   - CSS 布局（box-sizing、overflow、z-index）— 前端相关
   - 与项目现有代码风格的不一致
   
   处置：CRITICAL/HIGH 必须修复后继续；MEDIUM 尽量修复；LOW 记录到执行日志不阻塞。
   
   **为什么不先做"自审"再外审**：agent 自己刚写完代码，存在确认偏差；独立 subagent 基于 diff 而非作者视角审查，更客观。自审 + 外审双重检查在实践中只是重复同一视角，合并为一次外审足矣。
10. **构建验证**（如项目有构建步骤）：
    ```bash
    npm run build / pnpm build / go build ./... / cargo build
    ```
    - 构建必须成功，0 error 0 warning（或不新增 warning）
11. **类型检查**（如适用）：
    ```bash
    npx tsc --noEmit / mypy / go vet
    ```
12. **Lint 检查**（如项目有配置）：
    ```bash
    npm run lint / eslint / ruff / golangci-lint
    ```

**Phase 4.5: 实际运行验证（CRITICAL — 不能跳过）**

> 单元测试验证的是隔离后的纯逻辑，不能替代真实环境下的功能验证。
> 验证分两层，按顺序执行：自动化测试 → 启动应用 + AC 级功能验证（含必要的视觉证据）。

**第一层：自动化测试（优先使用项目已有的测试框架）**

13. **检测并运行项目自动化测试**：

    在 Phase 1 第 2 步中已经探索了项目的测试框架。此处按探索结果运行：

    | 测试类型 | 检测方式 | 运行命令 |
    |---------|---------|---------|
    | 单元测试 | vitest/jest/pytest/go test 配置存在 | `pnpm test` / `npm test` / `pytest` / `go test ./...` |
    | E2E 测试 | playwright/cypress 配置存在 | `pnpm test:e2e` / `npx playwright test` |
    | 集成测试 | 项目 package.json 中有 test:integration | 对应命令 |

    - 全部 PASS → 在日志记录测试结果摘要，继续第二层
    - 有失败 → 回到 Phase 3 修复，不跳过

    > 如果项目没有自动化测试（不应该发生 — Phase 1 第 2 步会拦截），跳到第二层。

**第二层：启动应用功能验证**

14. **启动应用**：

    | 项目类型 | 启动方式 | 验证方式 |
    |---------|---------|---------|
    | Electron 桌面应用 | `npm run dev` / `pnpm dev`（tmux 后台） | DevTools 日志 + computer-use |
    | Web 前端 | `npm run dev`（tmux 后台） | 浏览器访问 + computer-use |
    | API 后端 | `npm start` / `go run`（tmux 后台） | curl 请求 |
    | CLI 工具 | 直接运行命令 | 检查输出 |
    | 纯库/SDK | 跳过（自动化测试足够） | — |

    启动命令放在 tmux 中后台运行：
    ```bash
    tmux new-session -d -s task-verify "<启动命令>"
    ```
    启动后等待最多 **60 秒**检查应用是否正常运行（通过 tmux capture-pane 检查日志输出）：
    - 60 秒内看到 ready/listening/started 等信号 → 继续
    - 60 秒无响应或出现 error → 记录 `[时间戳] 应用启动超时或出错，跳过功能验证`，直接进入 step 17 清理，不阻塞任务（自动化测试已在第一层通过）

15. **功能验证**（对每条验收标准做真实验证）：

    **AC-N 映射规则（CRITICAL — 防 success theater）**：
    
    先列举 ## 验收标准 中的每条，按顺序编号 AC-1、AC-2、...。**每条 AC 必须有独立的验证行**，格式：`[<PASS|FAIL>][AC-N] <criterion 摘要>: <具体可观测证据>`。
    
    - **具体可观测证据** = 日志片段 / HTTP 状态码+响应片段 / 文件路径+行号 / 截图文件名 / 测试名+断言结果。至少能让一个第三方 reviewer 重新查证。
    - **非法证据**（发现立即判 FAIL）：
      - "测试通过"（未指明哪个测试、验证了什么断言）
      - "功能正常"（无具体操作或输出）
      - "符合预期"（无对照）
    - 测试覆盖是独立条目（非 AC）：`[PASS][tests] <count> 个测试全部通过`，不占用 AC 编号。
    - 如果某条 AC 只能通过代码存在来验证（如"添加 X 配置项"）→ 证据必须是 `grep` 输出或文件:行号，不是"已添加"。

    | 验证手段 | 适用场景 | 证据形式 |
    |---------|---------|---------|
    | 读取 dev server 日志（tmux capture-pane） | 检查后台服务是否正常运行 | 日志关键行摘录 |
    | curl / fetch 请求 | API 端点验证 | 状态码 + 响应片段 |
    | 检查文件系统 | 日志/配置文件是否正确生成 | 文件路径 + 内容片段 |
    | computer-use 操作界面 | Electron/Web 应用的 UI 交互验证 | 操作序列 + 截图文件名 |
    | grep 代码 | 纯配置/常量类 AC | 文件路径 + 行号 |

> **第三层已合并入第二层**：原 Playwright 兜底流程（"仅当前两层无截图时"的条件分支）已并入 step 15 的 AC-N 证据格式——UI 任务的 AC 证据本就要求"截图文件名"或"操作序列 + 观察到的状态变化"。当 AC-N 需要视觉证据时，直接在 step 15 中用 Playwright/computer-use 产生截图即可。

    每条验证结果记录到执行日志（**每条 AC 一行，证据必须具体**）：
    ```
    [<时间戳>] 实际验证:
      - [PASS][tests] 13 个测试全部通过（包含 Feedback.test.ts::弹框触发/关闭 2 条 AC 关联断言）
      - [PASS][AC-1] 设置页新增"问题反馈"入口: src/renderer/Settings.tsx:42 <FeedbackEntry/> 渲染
      - [PASS][AC-2] 点击后弹框打开: 操作日志 click(#feedback-btn) → 截图 verify-feedback-modal.png 显示 modal.visible=true
      - [PASS][AC-3] 提交后显示成功 toast: curl POST /api/feedback → 200, UI 日志 "toast.success fired"
      - [FAIL][AC-4] 小窗口无溢出: 截图 verify-small-window.png 显示文本超出 modal.width, 需修复
    ```
    
    **完整性检查**：验证日志行中 `[AC-N]` 编号必须覆盖 `## 验收标准` 的每一条。缺失任一条 → 视为 FAIL。

16. **验证失败处理**：
    - 任何一层有 FAIL → 回到 Phase 3 修复 → 重新跑 Phase 4 + 4.5
    - 两层全 PASS → 继续 Phase 5

17. **清理验证环境**：
    ```bash
    tmux kill-session -t task-verify 2>/dev/null
    ```

**Phase 5: 提交**

13. **提交代码**：
    ```bash
    git add <具体文件>   # 不用 git add .，只添加本次修改的文件
    git commit -m "feat(#<id>): <任务标题>"
    ```
    - commit message 格式：`<type>(#<id>): <描述>`
    - type 对应任务 type：feature→feat, bug-fix→fix, self-iteration→refactor, experiment→experiment
14. **如果任务较大，可以多次 commit**：每个逻辑单元一个 commit，保持原子性

**整个过程中出现测试失败/构建失败/lint 错误 → 必须修复后才能继续，不能跳过。如果修复不了 → 触发阻塞或标记失败。**

**执行中持续学习（边做边记）：**

在执行过程中，遇到以下情况时**立即**追加到 `~/.tasks/projects/<name>/learnings.md`（不等任务完成）：

| 触发条件 | 记录什么 | 类别 |
|---------|---------|------|
| 发现项目中未记录的约定（如命名规范、目录结构规律） | 约定描述 + 示例 | `pattern` |
| 第一次接触某个模块，理解了它的职责和接口 | 模块概述 + 关键文件 | `pattern` |
| 尝试了一种方式失败，换了另一种成功 | 失败原因 + 正确做法 | `pitfall` |
| 发现某个依赖/工具的用法有坑 | 坑点 + workaround | `pitfall` |
| 执行中做了一个技术决策（如选了 A 方案而非 B） | 决策理由 + 上下文 | `decision` |
| 观察到用户代码中一致的风格偏好 | 风格描述 + 代码示例 | `style` |

**去重规则**：写入前先用 Grep 检查 learnings.md 中是否已有相似条目（关键词匹配），已有则跳过。

**写入时机**：发现即写入，不攒到最后。这样即使任务执行失败或中断，学到的东西也不会丢失。

**自动派生任务（发现问题 → 自动创建后续任务）：**

执行过程中如果发现**当前任务能绕过但影响长期质量的问题**，自动创建新任务到 `queue/`：

| 触发条件 | 自动创建的任务 | type |
|---------|-------------|------|
| 项目没有测试框架，TDD 无法执行 | "引入 XX 测试框架" | self-iteration |
| 发现一个不影响当前任务但需要修的 bug | "修复 XX bug" | bug-fix |
| 代码中发现明显的技术债务 | "重构 XX 模块" | self-iteration |
| 当前任务的 mock 需要后续替换为真实实现 | "将 XX mock 替换为真实接口" | feature |
| 发现缺少类型定义、文档等基础设施 | "补充 XX" | self-iteration |

**派生规则**：
1. 读取 `~/.tasks/config.yaml` 的 `next_id`，原子递增（使用与 task-add 相同的 fcntl 锁）
2. 写入 `~/.tasks/projects/<name>/queue/<id>-<slug>.md`，格式与正常任务一致
3. `source` 设为 `"derived"`（区别于 dispatch 和 self）
4. 在描述中注明来源：`由任务 #<parent_id> 执行过程中自动发现并创建`
5. 在当前任务的执行日志中记录：`[<时间戳>] 自动派生任务 #<new_id>: <title> [auto/pending]`
6. **每个任务最多派生 3 个子任务**（防止膨胀），超过的记录到 learnings.md 待人工决定
7. 不阻塞当前任务 — 派生完继续执行当前任务
8. **派生深度限制**：检查当前任务的 `derived_from` 链（递归查找 parent 任务的 `derived_from`），如果链深度已达 3 层 → 不再自动派生，改为在执行日志记录 `[时间戳] 派生深度已达上限（3层），跳过自动派生，建议用户手动评估后续任务` 并继续执行。这防止 A→B→C→D→... 的无限派生链消耗队列。
   - **链查找中断处理**：递归查找 `derived_from` 时，如果 parent 任务文件不存在（已归档/删除）→ 在该节点停止查找，用已知的链长度判断。记录 `[时间戳] 派生链查找: parent #<id> 文件不存在，已知深度=<N>`。不因 parent 缺失而阻塞派生。

**派生任务分两类 — 按是否涉及修改已有业务逻辑判定**：

| 分类 | 判定条件 | status | 处理 |
|------|---------|--------|------|
| **auto（直接执行）** | 只影响新增代码或基础设施 | `queued` | 写入 queue/ 后下次 tick 直接执行 |
| **pending（需确认）** | 涉及修改已有业务逻辑 | `pending_approval` | 写入 queue/，通知用户确认后才执行 |

**auto 类（直接执行）示例**：
- 引入/配置测试框架、lint、类型检查等基础设施
- 补充缺失的类型定义、文档
- 替换任务描述中已明确说明"后续要替换"的 mock
- 为刚写的新代码补测试

**pending 类（需用户确认）示例**：
- 发现已有代码中的 bug（可能是有意为之的行为）
- 重构已有模块（影响范围不确定）
- 涉及架构变更的改进建议
- 删除或大幅修改已有文件

pending 类任务写入 queue/ 后，通知用户（lark-cli 或终端），用户通过 `/task-approve <id>` 确认后才会被 loop 拉取执行。loop 扫描 queue/ 时跳过 `status: "pending_approval"` 的任务。

**waiting 类（等待外部条件就绪）**：

当任务中使用了 mock/临时方案，且明确说明"后续要替换为真实实现"时，自动派生一个 waiting 任务：

| 字段 | 值 |
|------|-----|
| status | `waiting` |
| waiting_for | 简明描述等待条件（如"后端心跳接口开发完成"） |
| source | `derived` |

**waiting 类示例**：
- 当前用了 mock 接口，等后端接口就绪后替换
- 当前用了临时方案，等某个依赖库发版后升级
- 当前功能做了一半，等设计稿/产品确认后继续

**waiting 任务的生命周期**：
1. 派生时写入 queue/，`status: "waiting"`
2. loop 扫描 queue/ 时**跳过** waiting 任务（与 pending_approval 相同）
3. 用户确认外部条件就绪后，运行 `/task-approve <id>` 将 status 改为 queued
4. 下次 tick 自动拉取执行

**waiting 任务的描述中必须包含**：
- `waiting_for`: 等待什么条件
- 当条件就绪时，具体要做什么（替换哪个文件、改哪个 adapter）
- 关联的原始任务 ID（`derived_from: #<id>`）

执行过程中将关键操作记录到执行日志变量中（稍后写入文件）。

**如果执行中遇到以下情况，触发阻塞暂停（而非失败）：**

| 阻塞条件 | 示例 |
|---------|------|
| 需求描述不足以做出明确决策 | "优化性能"但没说优化哪部分 |
| 需要架构/设计抉择 | 选 A 方案还是 B 方案 |
| 需要外部信息 | 缺少 API 密钥、不确定业务规则 |
| 破坏性操作需确认 | 删除文件、改数据库 schema、改公共 API |

**阻塞处理流程：**

1. 在执行日志中记录已完成的工作和阻塞点
2. 用 Edit 更新 frontmatter：
   - `status: "blocked"`
   - `blocked_at: "<当前 ISO 8601 时间戳>"`
   - `blocked_reason: "<简明描述阻塞原因>"`
3. 在任务文件末尾追加 `## 待回答问题` 部分。**每个问题必须提供结构化选项**（减少用户认知负担）：
   ```markdown
   ## 待回答问题

   **Q1**: <具体问题描述>
     A) <推荐选项>（推荐 — 原因）
     B) <备选选项>
     C) <另一个选项或"其他（请说明）">
   
   **Q2**: <如有多个问题，同样格式>
   ```
   > 开放式问题（"你觉得应该怎么做？"）会增加用户回复的成本。
   > 提供选项 + 推荐 = 用户只需确认或选择，大幅降低阻塞时间。
   > 如果无法生成有意义的选项（纯信息缺失如"API 密钥是什么？"），可以不加选项。
4. **通知用户**（按优先级尝试）：
   - 首选：通过 lark-cli 发消息（如果 lark-im skill 可用）：
     ```bash
     lark-cli im send --to <user> --text "任务 #<id> 阻塞: <blocked_reason>\n问题: <Q1>\n回复: /task-unblock <id> <回答>"
     ```
   - 兜底：在终端输出通知
5. **不移动文件**——任务留在 active/，status 为 blocked
6. 切换回默认分支（保留任务分支上的已有进度）：
   ```bash
   git checkout <default_branch>
   ```
7. 跳到 **第六步**，使用 270 秒间隔

8. 在执行日志中标记用户介入点（供 /task-audit 统计分析）：
   ```
   [<时间戳>] [user-intervention] 阻塞等待用户决策: <blocked_reason>
   ```

**恢复执行**：用户通过 `/task-unblock <id> <回答>` 回复后，下次 loop tick 会：
1. 检测到 blocked 任务有新回复
2. 清除 `blocked_at`、`blocked_reason`、`status` 恢复为 `active`
3. 切换到任务分支，继续从阻塞点执行

#### 5f. 写入执行日志

在任务文件的 `## 执行日志` 部分追加执行记录：

```markdown
## 执行日志

[<时间戳>] 开始执行
[<时间戳>] 切换到分支 task/<id>-<slug>
[<时间戳>] <执行的关键操作描述>
...
[<时间戳>] 执行完成
```

#### 5f-2. 强制复盘检查点（CRITICAL — 不可跳过）

> **这是一个硬性门禁**。无论任务成功还是失败，必须完成以下 3 个问题才能进入 5g/5h。
> 不允许以"没什么可记录的"为由跳过 — 至少在执行日志中写明"已检查，无新发现"。

**问题 1: 本次执行中学到了什么？**

回顾本次执行过程，检查以下方面是否有新发现：
- 项目结构/代码组织有没有之前不知道的约定？
- 有没有踩坑或走弯路？
- 有没有做技术决策（选了 A 不选 B）？
- 有没有发现用户的编码风格偏好？
- 如果任务被阻塞过 → 阻塞原因和用户回答必须记录为经验
- 如果任务失败 → 失败根因必须记录为经验

→ 有新发现 → 写入 `~/.tasks/projects/<name>/learnings.md`（格式见下）
→ 无新发现 → 在执行日志记录：`[<时间戳>] 复盘：无新发现`

**问题 2: 有没有可以派生的后续任务？**

检查以下方面：
- 执行中绕过了什么问题（能用但不完美）？
- 用了 mock/临时方案需要后续替换的？
- 发现了不影响当前任务的 bug？
- 代码有明显的技术债务？
- 缺少测试/文档/类型定义？

→ 有 → 创建派生任务（遵循派生规则：auto/pending/waiting 分类）
→ 无 → 在执行日志记录：`[<时间戳>] 派生检查：无需派生`

**问题 3: 本次执行是否推翻或修正了已有经验？**

对照 5d 加载的 learnings（特别是 nudge 命中的条目），检查：
- 有没有 learning 在本次执行中被证明是**错误的**？（如"设置页用 index.tsx"但发现已迁移到新路径）
- 有没有 learning 需要**更新**？（如"用 flexbox 布局"但项目已切换到 grid）
- 有没有 [compiled] 规则过于笼统，需要**加限定条件**？

→ 发现过时 → 在该 learning 末尾追加 `- **已过时**: <YYYY-MM-DD> <原因>`，不删除原文（保留时间线证据）
→ 需要修正 → 直接编辑该 learning 的 **详情** 和 **应用场景**，并追加 `- **修正于**: <YYYY-MM-DD> 由任务 #<id> 修正`
→ 无需更新 → 在执行日志记录 `[时间戳] 知识检查：已有经验仍然有效`

**写入格式**：

```markdown
### [<类别>] <一句话总结>
- **来源**: 任务 #<id> — <title>
- **日期**: <YYYY-MM-DD>
- **详情**: <具体描述>
- **应用场景**: <什么情况下应该参考这条经验>
```

> 经验库是项目级的（`~/.tasks/projects/<name>/learnings.md`），task-add 创建任务时自动读取并注入上下文。

**写入后编译检查（gbrain compiled truth 机制）**：

每次写入新 learning 后，用 Grep 检查 learnings.md 中是否有 2+ 条相关经验（关键词重叠或同一模块/同一类型）。如果发现重复模式：

1. 在 learnings.md 顶部（`# <项目名> 项目经验库` 之后）追加 `[compiled]` 规则：
   ```markdown
   ### [compiled] <一句话通用规则>
   - **来源**: 合并自 #<id1>, #<id2>, ...
   - **日期**: <编译日期>
   - **详情**: <提炼后的通用规则，不是简单拼接而是归纳抽象>
   - **应用场景**: <统一的应用条件>
   ```
2. 在被合并的原始条目末尾追加 `- **compiled_into**: "<compiled 规则标题>"`
3. 5d 加载 learnings.md 时，`[compiled]` 条目优先级高于未编译的单条经验（compiled = 已验证的通用规则）

> compiled truth 是当前最佳理解（可被新证据覆写），原始条目是时间线证据（不删除）。
> 借鉴 gbrain 的双层模型：编译层给出答案，时间线层提供证据。

#### 5g. 执行成功

任务判定为成功的条件（**全部满足**才算成功）：
- [ ] 所有验收标准对应的测试通过
- [ ] 项目已有测试未被破坏（全量 PASS）
- [ ] 构建成功（如项目有构建步骤）
- [ ] 类型检查通过（如适用）
- [ ] 代码已提交到任务分支

全部满足后：

1. 在任务文件 `## 执行日志` 追加验证摘要：
   ```markdown
   [<时间戳>] 验证通过:
     - 新增测试: N 个，全部 PASS
     - 已有测试: M 个，全部 PASS
     - 构建: 成功
     - 类型检查: 通过
     - Commit: <commit-hash> <commit-message>
   ```

1b. **Spec 一致性声明（防范围漂移）**：
   
   在追加验证摘要后立即追加"spec 变更声明"。用 `git log --follow --format=%H <task file>` 取第一条（创建 commit），用 `git show <create-commit>:<path>` 对比以下字段是否变化：
   - frontmatter 的 `title`、`type`
   - `## 描述` section 内容
   - `## 验收标准` section 的条目（新增/删除/修改的 AC 数）
   
   输出固定格式（**三行全部必填，每行必须以"否" 或 "是" 开头**）：
   ```
   [<时间戳>] Spec 一致性声明:
     - title/type 变更: 否 | 是 (scope: 原"<>"→新"<>"；理由: <>) | 是 (format: <typo/大小写/顺序/空格/标点>)
     - 描述变更: 否 | 是 (scope: 变更概要: <>；理由: <>) | 是 (format: <typo/大小写/空格/标点>)
     - AC 变更: 否 | 是 (scope: +N/-M 新增"<>" 删除"<>"；理由: <>) | 是 (format: +0/-0 <顺序/编号/标点>)
   ```
   
   **决策流程（两步）**：
   
   1. **git diff 有行变化？**
      - 否 → 写"否"
      - 是 → 进入第 2 步
   
   2. **变化是否改变实现决策？**（自问：只读新版，会不会做出与旧版不同的实现？）
      - 会 → `是 (scope: ...)` + 必填理由
      - 不会 → `是 (format: ...)` + 必填变更类型（typo/大小写/顺序/空格/标点）
   
   不包括 `## 执行日志`、`## 设计决策`、`## 上下文` 的追加（这三者在执行中本就应追加/细化）。
   
   **禁止含糊**（出现即违规）：
   - "部分变更"、"轻微调整"、"按需更新"（无具体信息）
   - 只写"否"或只写"是"而无括号内容
   - "否 (format:...)" 或 "是 (no-change)"（自相矛盾的混合）
   
   核心价值：scope creep 通常在完成时被掩盖（完成报告只讲产出，不讲"任务本身被偷偷改过"）。强制声明创造纸质证据。scope 与 format 分档避免"行 diff vs 语义变化"的歧义陷阱。

2. **判定是否自动 merge**（按任务类型和规模决定）：

   | 类型 | 自动 merge？ | 条件 |
   |------|------------|------|
   | bug-fix | 是 | 验证全通过即 merge |
   | self-iteration | 是 | 验证全通过即 merge |
   | feature（小改动） | 是 | 验证全通过 + 改动文件 ≤ 5 个 + 新增代码 ≤ 200 行 |
   | feature（大改动） | 否 | 留分支等审查 |
   | experiment | 否 | 永远留分支等审查（见下方 experiment 特殊处理） |

   **判定小/大改动**：
   ```bash
   # 统计改动规模
   git diff <base_branch>...HEAD --stat
   ```
   - 改动文件数 ≤ 5 且 新增行数 ≤ 200 → 小改动
   - 否则 → 大改动

   **自动 merge 流程**：
   
   **merge 前分支新鲜度检查**：
   ```bash
   git fetch origin <base_branch> 2>/dev/null
   ```
   - fetch 失败（无网络等）→ 记录 `[时间戳] git fetch 失败，使用本地缓存的 origin/<base_branch> 继续`，不阻塞（使用本地已有的 remote ref）
   ```bash
   git rev-list --count task/<id>-<slug>..origin/<base_branch>
   ```
   - 0 个 commit → base 未变动，直接 merge
   - 1-10 个 commit → base 有少量更新，先 `git merge origin/<base_branch>` 到 task 分支（同步最新代码），如有冲突→留分支等人工处理
   - >10 个 commit → base 大幅变动，记录 `[时间戳] base 分支已前进 <N> 个 commit，建议 rebase 后再合并`，留分支等审查（不自动 merge）
   
   **新鲜度检查通过后**：
   ```bash
   git checkout <base_branch>
   git merge task/<id>-<slug> --no-ff -m "merge: task #<id> <title>"
   ```
   - merge 成功 → **post-merge 健康检查（canary，借鉴 gstack）**：
     合并后立即在 base branch 上运行构建和测试，确认合并未引入回归：
     ```bash
     # 构建检查（如项目有构建步骤）
     npm run build / pnpm build / go build ./... 2>&1
     # 测试检查（如项目有测试框架）
     npm test / pnpm test / pytest / go test ./... 2>&1
     ```
     - 全部通过 → 在执行日志记录 `[时间戳] post-merge canary: build ✓, test ✓`，继续清理分支
     - 构建或测试失败 → **自动 revert merge**：
       ```bash
       git revert HEAD --no-edit  # revert 刚才的 merge commit
       ```
       在执行日志记录 `[时间戳] post-merge canary FAILED: <失败原因>，已 revert merge`
       任务留在 active/，status 改为 blocked，blocked_reason: "auto-merge 后 canary 失败: <具体错误>"
       跳到第六步（270 秒间隔）
     
     继续清理所有已合入基线的 task 分支（不仅是当前任务分支）：
     ```bash
     # 清理当前任务分支
     git branch -d task/<id>-<slug>
     # 清理通过依赖链（5c-2）间接合入的分支
     for branch in $(git branch --merged <base_branch> --list "task/*"); do
       git branch -d "$branch" 2>/dev/null
     done
     ```
     在执行日志记录清理的分支列表。
   - merge 冲突 → 放弃 merge（`git merge --abort`），留分支等人工处理，在执行日志记录冲突

   **不自动 merge 的情况**（留分支）：
   - 在执行日志记录：`[<时间戳>] 分支保留待审查（原因: <大改动/experiment/merge冲突>）`

3. 用 Bash `mv` 将任务文件从 `active/` 移至 `done/`：
   ```bash
   mv ~/.tasks/projects/<name>/active/<task>.md ~/.tasks/projects/<name>/done/<task>.md
   ```
4. 用 Edit 工具更新 frontmatter：
   - `status: "done"`
   - `result: "success"`
   - `completed_at: "<当前 ISO 8601 时间戳>"`
   - `branch: "task/<id>-<slug>"`（如已 merge 则追加 `merged: true`）
5. **在切换分支前**收集变更摘要（避免 checkout 后 HEAD 指向错误分支）：
   ```bash
   # 仍在 task 分支上运行，确保 diff 引用正确
   git diff --stat <base_branch>...HEAD
   ```
   将输出存为 `diff_summary` 变量。
   - 如果 diff 为空（0 文件变更）→ `diff_summary` 设为 `"无代码变更（可能为配置/环境/数据库迁移等非文件操作）"`
6. 切换回默认分支：
   ```bash
   git checkout <default_branch>
   ```
7. 输出完成报告（含变更摘要）：
   ```
   任务 #<id> 执行成功。
     分支:    task/<id>-<slug>
     耗时:    <completed_at - started_at，格式如 "25分钟" 或 "1小时12分钟">（如任务曾被 blocked，注明"含阻塞等待 Xh Ym"）
     新增测试: N 个
     验收标准: X/Y 已覆盖
     Commits: N 个
     已合并:  是/否（原因）
     状态:    done
   
   变更摘要:
     <diff_summary 的内容>
     共 N 个文件变更，+X/-Y 行
   ```
   - 如果变更文件 >15 个 → 只列前 15 个并注明 `...及其余 M 个文件`
   - 变更摘要同时写入执行日志（供 task-audit 和 task-daily 引用）

#### 5g-1b. 用户验收拒绝处理

当用户审查完成的任务后不满意（通过 `/task-reject <id> <原因>` 触发），任务进入 `rejected` 状态：

- **与 failed 的区别**：failed 是执行过程中出错，rejected 是执行完成但用户不满意
- **与 redo 的区别**：redo 是重新执行同样的任务，rejected 会带上拒绝原因让 agent 第二次知道哪里不对

**rejected 任务文件变更**：
- `status: "rejected"`
- `result: "rejected"`
- `rejected_at: "<ISO-8601>"`
- `rejected_reason: "<用户说的原因>"`
- 任务文件移到 `failed/`（和 failed 放一起，但 result 不同可区分）
- 旧分支保留（供参考对比，但重做时会删掉）

**重做 rejected 任务**（通过 `/task-redo <id>`）：
- 读取 `rejected_reason`，写入重做后任务文件的执行日志开头：
  ```
  --- Redo (rejected) ---
  上次拒绝原因: <rejected_reason>
  ```
- agent 执行时必须针对拒绝原因做出改进，不能重复同样的实现
- 删除旧分支，从头创建新分支

#### 5g-2. experiment 类型特殊处理

experiment 任务不同于其他类型 — 它的目标是**验证一个假设**，可能需要多轮迭代才有结论。

**执行策略**：
1. experiment 永远在独立分支上工作，不自动 merge
2. 完成后在执行日志中记录**实验结论**：
   ```markdown
   [<时间戳>] 实验结论:
     - 假设: <原始假设>
     - 结果: 验证通过 / 验证失败 / 需要更多数据
     - 建议: 合并到主分支 / 舍弃 / 继续迭代
   ```
3. 如果结论是"需要继续迭代"→ 自动派生一个新 experiment 任务（`derived_from` 指向当前任务），`base_branch` 设为当前实验分支（在实验分支上继续工作）
4. 最终由用户决定：
   - `/task-approve <id>` → 触发 merge 到主分支
   - 直接忽略或 `git branch -D` → 舍弃实验

#### 5h. 执行失败

如果任务执行过程中发生错误：

1. 在执行日志中记录错误信息，**包含失败所在的 Phase**：
   ```
   [<时间戳>] 执行失败（Phase <N>）：<错误描述>
   ```
   Phase 编号：1=探索规划, 2=写测试, 3=实现, 4=重构验证, 4.5=实际运行验证, 5=提交
   > 核心价值：task-redo 加载此信息后，可指导重做 agent 从失败 Phase 之前开始（而非每次从 Phase 1 重来）。
   > 例：Phase 4 失败 → 重做时 Phase 1-3 的代码还在分支上，只需从 Phase 4 继续。
2. 清理工作区（保留分支以便调试）：
   ```bash
   git checkout -- . || git stash
   git checkout <default_branch>
   ```
3. 用 Bash `mv` 将任务文件从 `active/` 移至 `failed/`：
   ```bash
   mv ~/.tasks/projects/<name>/active/<task>.md ~/.tasks/projects/<name>/failed/<task>.md
   ```
4. 用 Edit 工具更新 frontmatter：
   - `status: "failed"`
   - `result: "failed"`
   - `completed_at: "<当前 ISO 8601 时间戳>"`
   - `branch: "task/<id>-<slug>"`
5. 输出：
   ```
   任务 <id> 执行失败。
     分支: task/<id>-<slug>（已保留，可用于调试）
     状态: failed
     错误: <错误概要>
   ```

### 第六步：调度下一次 tick

使用 ScheduleWakeup 机制调度下一次唤醒，传回 `/task-loop` 作为唤醒提示词。

#### 间隔策略

| 场景 | 间隔（秒） | 说明 |
|------|-----------|------|
| 刚完成一个任务（成功或失败） | 60 | 快速检查是否有后续任务 |
| 队列为空 | 270 | 节省 prompt cache 成本 |
| 有待审批任务（auto_execute=false） | 270 | 等待人工审批 |
| active/ 有正在执行的任务 | 270 | 等待任务完成 |

调度方式：

```
ScheduleWakeup(delay=<间隔秒数>, prompt="/task-loop")
```

## 错误处理策略

执行任务期间（第五步）的所有错误都必须被捕获并妥善处理，绝不允许循环因异常而中断：

1. **捕获错误**：记录错误信息到执行日志。
2. **清理 git 状态**：
   ```bash
   git checkout -- . || git stash
   git checkout <default_branch>
   ```
3. **移动到 failed/**：
   ```bash
   mv ~/.tasks/projects/<name>/active/<task>.md ~/.tasks/projects/<name>/failed/<task>.md
   ```
4. **更新 frontmatter**：标记为 `status: "failed"`、`result: "failed"`。
5. **保留任务分支**：不删除 `task/<id>-<slug>` 分支，方便后续调试或 `/task-redo`。
6. **继续调度**：无论成功还是失败，都要在第六步调度下一次 tick。

## 幂等性与安全性

- **文件移动原子性**：使用 `mv` 命令，同一文件系统内为原子操作。
- **僵尸检测**：每次 tick 都检查 active/ 中任务的 `started_at`，超过 2 小时自动标记为失败。
- **单任务执行**：每次 tick 最多执行一个任务，避免资源争抢。
- **分支隔离**：每个任务在独立分支上执行，互不影响。
- **失败恢复**：失败任务保留分支，可通过 `/task-redo` 重新入队。

## 输出格式参考

每次 tick 开始时输出：

```
[task-loop] tick @ <时间戳>
  项目: <name>
  active/: <有/无任务>
  queue/:  <N 个任务>
```

每次 tick 结束时输出：

```
[task-loop] 下一次 tick: <N> 秒后
```
