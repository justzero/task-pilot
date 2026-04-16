---
name: task-add
description: 向当前项目的任务队列中添加一条新任务
version: 1.0.0
triggers:
  - /task-add
  - 添加任务
  - 新建任务
  - add task
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
  - AskUserQuestion
---

# task-add — 添加新任务

## 概述

在当前项目目录下运行，向 task-pilot 系统的任务队列中添加一条新任务。

## 执行步骤

### 第一步：识别当前项目

1. 获取当前工作目录（cwd）。
2. 扫描 `~/.tasks/projects/` 下所有子目录，读取每个项目的 `project.yaml`（或类似配置），找到 `path` 字段与 cwd 匹配的项目。
3. 如果未找到匹配的项目，**立即停止**并告知用户：

   > 当前目录未注册为 task-pilot 项目。请先运行 `/task-register` 注册项目。

4. 记录匹配的项目名称 `<project_name>`。

### 第二步：原子性读取并递增任务 ID

使用单条 Bash 命令原子性地读取并递增 `next_id`，避免并发会话产生重复 ID：

```bash
python3 -c "
import yaml, fcntl, os
path = os.path.expanduser('~/.tasks/config.yaml')
with open(path, 'r+') as f:
    fcntl.flock(f, fcntl.LOCK_EX)
    data = yaml.safe_load(f)
    task_id = data['next_id']
    data['next_id'] = task_id + 1
    f.seek(0)
    yaml.dump(data, f, default_flow_style=False, allow_unicode=True)
    f.truncate()
print(task_id)
"
```

将输出的数字作为本次任务的 `id`。此操作通过文件锁保证并发安全。

### 第二步 b：检测当前 Git 分支

用 Bash 获取当前分支名，作为 `base_branch`：

```bash
git rev-parse --abbrev-ref HEAD
```

- 如果命令成功 → 记录输出为 `base_branch`
- 如果不在 git 仓库中 → `base_branch` 留空，后续 task-loop 会回退到 project.yaml 的 `default_branch`

### 第三步：交互式收集任务信息

使用 `AskUserQuestion` 依次收集以下字段（每次一个问题）：

| 字段 | 提示语 | 合法值 |
|------|--------|--------|
| title | 请输入任务标题 | 自由文本 |
| type | 请选择任务类型 (experiment / feature / bug-fix / self-iteration) | `experiment` `feature` `bug-fix` `self-iteration` |
| priority | 请选择优先级 (high / medium / low) | `high` `medium` `low` |
| description | 请输入任务描述（尽量详细，包括背景、动机、约束） | 自由文本（多行） |
| acceptance_criteria | 请输入验收标准（多条用换行分隔） | 自由文本（多行） |

### 第三步 a1：重复任务检测

收集完 title 和 description 后，扫描队列和执行中的任务，检测潜在重复：

1. 用 Bash 列出 `~/.tasks/projects/<project_name>/queue/*.md` 和 `active/*.md`
2. 读取每个文件的 frontmatter `title` 字段
3. 如果有任务的 title 与新任务的 title **语义高度相似**（同义词、缩写展开、语序调换后含义相同），用 `AskUserQuestion` 提示：
   ```
   检测到可能的重复任务：
     #<existing_id>: <existing_title> (status: <status>)
   
   是否继续创建？
     A) 继续创建（不是重复）
     B) 取消创建
     C) 查看已有任务详情
   ```
4. 用户选 B → 终止，不创建任务
5. 用户选 C → 读取并展示已有任务文件，再次确认
6. 用户选 A 或 queue/active 无匹配 → 继续后续步骤

> 核心价值：两个重复任务会创建冲突的分支、浪费执行上下文，且 auto-merge 时可能产生冲突。
> 在创建阶段拦截比执行后发现冲突成本低得多。

### 第三步 a2：大 bugfix 升级检测（bug-fix 类型）

> 仅当 type 为 `bug-fix` 时执行。

检查 bug-fix 的描述是否涉及以下信号（任一命中即为"大 bugfix"）：
- UI 变更（描述中包含：UI、弹框、页面、布局、样式、按钮等）
- 多模块改动（描述中提到 3+ 个文件或模块）
- 需要重新设计交互

命中 → 建议升级为 feature：
```
这个 bug 修复涉及 UI 变更 / 多模块改动，建议改为 feature 类型以获得设计讨论。
  A) 改为 feature（推荐 — 会触发设计讨论环节）
  B) 保持 bug-fix
```

用户选 A → 将 type 改为 `feature`，后续走第三步 d 设计讨论。
用户选 B → 保持 bug-fix，继续下方目标确认。

### 第三步 a3：目标确认（bug-fix / self-iteration 类型）

> 仅当 type 为 `bug-fix` 或 `self-iteration` 时执行。`feature` 和 `experiment` 跳过（它们有更详细的设计讨论）。

用一个问题确认最终目标，让 agent 执行时有明确的判定标准：

**bug-fix**：
```
这个 bug 修复后，预期的正确行为是什么？
（一句话描述修复后应该看到的状态）
```

**self-iteration**：
```
这个改进完成后，目标状态是什么？
（一句话描述改进后应该达到的效果）
```

将用户回答作为验收标准的**第一条**插入（最核心的判定依据），格式：
```
- 目标: <用户的回答>
```

### 第三步 b：自动收集项目上下文

在用户填写完毕后，**自动**收集以下上下文信息（不需要用户操作），写入任务文件：

1. **项目技术栈**：读取 `package.json`、`Cargo.toml`、`go.mod`、`pyproject.toml` 等判断语言和框架
2. **相关文件提示**：基于任务 title 和 description 中的关键词，用 Grep 搜索可能相关的文件路径（最多 10 个）
3. **项目约定**：读取项目 `CLAUDE.md`（如存在），提取关键约定
4. **经验库参考**：读取 `~/.tasks/projects/<project_name>/learnings.md`（如存在），提取与当前任务类型相关的历史经验

### 第三步 b2：意图推断（WHY→WHAT 上推）

> 仅当 type 为 `feature` 时执行。bug-fix / self-iteration / experiment 跳过。

检查用户的任务描述是否描述了**技术方案**而非**用户问题**：

**跳过条件**（不触发上推）：
- 描述已包含用户可见的具体操作（如"在 XX 页面增加一个 YY 按钮"、"让用户可以 XX"）→ 已在 WHAT 层级，无需上推
- 描述明确说明了用户价值（如"提升用户体验"、"让用户能反馈问题"）→ 已在 WHY 层级

**信号检测**（触发上推）：描述中包含以下特征时，可能是"方案描述"而非"问题描述"：
- 包含后端/基础设施技术词汇但缺少用户视角（如"添加日志上报"、"集成 WebSocket"、"增加缓存层"、"接入 XX SDK"）
- 描述的是 HOW（怎么做）而非 WHY（为什么做）或 WHAT（用户得到什么）

**命中时**，用 `AskUserQuestion` 上推一层：
```
你描述的 "<title>" 听起来是一个技术方案。
想确认一下背后的用户需求，这样可能有更好的实现方式：

这个功能最终是为了解决什么用户问题？
  A) <基于描述推断的用户问题，如"让用户能反馈使用中遇到的问题">
  B) <另一个可能的用户问题>
  C) 就是我说的这样，不需要上推（直接执行原始描述）
```

**用户选 A/B 时**：
- 基于用户问题重新思考方案，可能建议更完整的解决方案
- 例：用户说"添加日志上报" → 推断需求是"用户反馈问题" → 建议"问题反馈弹框（含描述表单 + 自动附带日志）"
- 将扩展后的方案更新到 description 和 acceptance_criteria

**用户选 C 时**：
- 尊重用户判断，不修改描述，继续后续步骤

> 核心价值：从"实现用户说的方案"升级为"解决用户真正的问题"。
> 好的 PM 不是照搬需求，而是追问"为什么要这个"然后给出更好的方案。

### 第三步 c：预判问题

基于收集的上下文和任务描述，**自动生成**可能会遇到的问题，并尝试预先回答：

1. 分析任务描述中是否有模糊表述（如"优化"、"改进"、"重构"没有具体目标）
2. 检查是否涉及多个可选方案（如技术选型、UI 布局选择）
3. 检查是否涉及破坏性操作（删除、迁移、改接口）
4. 如果发现潜在问题，用 `AskUserQuestion` 逐个询问用户（单问题原则）：

```
任务描述中提到"优化性能"，具体指哪方面？
  A) 减少首屏加载时间
  B) 减少内存占用
  C) 减少 API 调用延迟
  D) 其他（请说明）
```

5. 将预判问答写入任务文件的 `## 预判问答` 部分

> 目标：把可能导致阻塞的问题在创建阶段就解决掉。

### 第三步 d：设计讨论（feature / experiment 类型）

> 仅当 type 为 `feature` 或 `experiment` 时执行。`bug-fix` 和 `self-iteration` 跳过此步。

**简单任务快速通道**：先判断任务是否需要设计讨论。满足以下**全部条件**时跳过设计讨论：
- 描述明确指定了实现方式（如"在 XX 组件中添加一个按钮"，无歧义）
- 不涉及 UI 布局选择（无"弹框/页面/侧边栏"等选项）
- 不涉及技术选型（无"用 A 还是 B"的决策）
- 不涉及新的数据存储（无数据库/缓存/文件存储选择）

→ 全部满足 → 跳过设计讨论，在 `## 设计决策` 中写 `"任务描述已明确，无需设计讨论"`
→ 任一不满足 → 进入下方完整设计讨论流程

feature 和 experiment 类任务在执行前需要明确设计方向，否则 agent 会自行决定，结果可能不符合用户预期。

**流程**：

1. 基于任务的 title 和 description，智能生成 2-3 个关键设计问题。问题类型取决于任务内容：

   | 任务涉及 | 典型设计问题 |
   |---------|-----------|
   | UI / 交互 | 入口位置？交互方式（弹框/页面/侧边栏）？需要表单吗？ |
   | API / 接口 | 接口设计（RESTful/GraphQL）？错误处理策略？鉴权方式？ |
   | 数据 / 存储 | 存储方案（本地/云端/数据库）？数据结构？ |
   | 架构 | 模块拆分？依赖关系？渐进式还是一步到位？ |

2. 每个问题用 `AskUserQuestion` 逐个询问（单问题原则），提供选项 + 推荐：

   ```
   设计问题 1/3: 问题反馈的入口放在哪里？
     A) 设置页"更多"菜单（推荐 — 低频操作，不占主界面）
     B) 设置页独立入口
     C) 帮助/关于页面
     D) 全部交给 agent 决定，不讨论
   ```

   > 如果用户选 D → 跳过剩余设计问题，任务文件标注"设计决策：全部交给 agent"。

3. 将讨论结果写入任务文件的 `## 设计决策` 部分：

   ```markdown
   ## 设计决策

   | # | 问题 | 决策 | 决定方 |
   |---|------|------|--------|
   | 1 | 入口位置 | 设置页"更多"菜单 | 用户确认 |
   | 2 | 是否需要表单 | 是，问题描述（必填）+ 联系方式（选填） | 用户确认 |
   | 3 | 弹框组件选型 | — | 交给 agent |
   ```

### 第三步 e：依赖关系（可选）

> 原"第三步 d"重编号为 e。

检查任务是否依赖其他任务：

1. 如果任务描述中提到"基于 #X"、"需要 #X 先完成"、"在 #X 基础上"等表述 → 自动提取依赖 ID
2. 使用 `AskUserQuestion` 确认：
   ```
   检测到可能的依赖关系：本任务依赖 #<id>（<title>）。确认吗？
     A) 确认，添加依赖
     B) 不需要依赖
     C) 添加其他依赖（请输入 ID，逗号分隔）
   ```
3. 如果用户主动指定依赖 → 记录到 `depends_on` 字段
4. 无依赖 → `depends_on` 留空数组 `[]`

**循环依赖检测**：如果指定了依赖，检查是否形成循环（A→B→A）。发现循环 → 拒绝并提示用户调整。

### 第四步：推断 auto_execute

1. 读取 `~/.tasks/config.yaml` 中的 `auto_execute_rules` 部分。
2. 根据任务的 `type` 和规则配置，判断该任务是否可以自动执行。
3. 如果规则中该 `type` 标记为允许自动执行，则 `auto_execute: true`，否则为 `false`。

### 第五步：生成 slug

从 `title` 生成 slug：

1. 转为小写。
2. 将非字母数字字符替换为 `-`。
3. 合并连续的 `-`。
4. 去除首尾 `-`。
5. 截断至最多 **30** 个字符（在单词边界处截断，避免截断单词中间）。

### 第六步：写入任务文件

在 `~/.tasks/projects/<project_name>/queue/` 目录下创建任务文件，文件名格式：

```
<id>-<slug>.md
```

文件内容使用以下模板：

```markdown
---
id: <id>
title: "<title>"
type: <type>
priority: <priority>
auto_execute: <true|false>
source: "self"
depends_on: []
base_branch: "<当前 Git 分支名>"
branch: ""
status: "queued"
created_at: "<ISO 8601 时间戳>"
started_at: ""
completed_at: ""
result: ""
---

## 描述

<description>

## 验收标准

<acceptance_criteria，每条一行，以 - 开头>

## 上下文

### 技术栈
<自动检测的语言、框架、构建工具>

### 相关文件
<基于关键词搜索匹配的文件路径列表>

### 项目约定
<从项目 CLAUDE.md 提取的关键约定，如无则写"无">

### 历史经验
<从 learnings.md 提取的相关经验，如无则写"首次处理此类任务">

## 设计决策
<feature/experiment 类型的设计讨论结果，bug-fix/self-iteration 写"不适用">

## 预判问答
<创建时预判的问题和用户回答，如无则写"无需预判">

## 执行日志

（暂无）
```

### 第六步 b：任务文件自审（Spec Self-Review）

> 借鉴 superpowers brainstorming 的 spec self-review — 写完立即用"新鲜眼光"检查。

重新读取刚写入的任务文件，检查以下 4 项（发现问题立即用 Edit 修复）：

1. **占位符扫描**：是否有 "TBD"、"TODO"、空的 section、模板变量格式的未替换占位符？
   - 模板变量特征：`<lowercase-with-hyphens>` 或 `<全小写中文描述>`（如 `<your-name>`、`<项目名称>`）
   - **不是**占位符：TypeScript/泛型语法（PascalCase 如 `<ComponentProps>`、单字母如 `<T>`、`<K, V>`）、HTML 标签（`<div>`、`<span>`）、代码块（```）内的尖括号
2. **内部一致性**：`## 描述` 和 `## 验收标准` 是否矛盾？设计决策和描述是否冲突？
3. **范围检查**：任务是否聚焦到可以一次执行完成？如果描述涉及 3+ 个独立子系统 → 建议拆分
4. **歧义检查**：验收标准中是否有可以被两种方式解读的条款？有则明确化
5. **AC 可观测性检查**（与 task-loop Phase 4.5 AC-N 证据要求对齐）：每条验收标准必须在完成时能产出**具体可观测证据**（文件/日志/状态码/截图/断言）。
   - **触发条件**：AC 条目中含笼统质量词（"稳定"/"正常"/"符合预期"/"好用"/"合理"/"良好"/"清晰"/"流畅"/"体验佳"）且**没有**可量化条件（数字阈值 / 可枚举状态 / 明确操作序列）。
   - **排除情况**（不视为笼统）：
     - 专有名词／版本名（"稳定版 Node 18"、"GA 版本"）
     - 已带可测量条件（"P95 < 200ms"、"连续 10 次无错误"、"DOM className 变为 dark"）
     - 描述性限定（"保持与旧版本一致"后面跟着具体锚点）
   - **修复动作**：将笼统 AC 改写为可观测形式，原句作为补充说明。模板：`<原 AC 大意> — 具体观察：<可测 1>；<可测 2>`。
   - 例：`- 登录页稳定可用` → `- 登录页稳定可用 — 具体观察：连续 20 次登录无 white screen；Chrome 控制台无 TypeError；LoginPage.test.tsx 回归用例通过`

修复后继续，无需用户重新确认（这是自审，不是用户审）。

### 第七步：更新 config.yaml

编辑 `~/.tasks/config.yaml`，将 `next_id` 的值加 1。

### 第八步：确认完成

向用户输出确认信息：

> 任务已创建：`~/.tasks/projects/<project_name>/queue/<id>-<slug>.md`
>
> - ID: <id>
> - 标题: <title>
> - 类型: <type>
> - 优先级: <priority>
> - 自动执行: <auto_execute>
> - 状态: queued

## 注意事项

- 所有时间戳使用 ISO 8601 格式（例如 `2026-04-14T10:30:00+08:00`）。
- `queue/` 目录不存在时自动创建。
- YAML frontmatter 中的字符串值如果包含特殊字符，需用引号包裹。
- 验收标准在写入时每条前加 `- `，形成 Markdown 无序列表。
