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
| type | 请选择任务类型 (experiment / feature / bug-fix / self-iteration / verification) | `experiment` `feature` `bug-fix` `self-iteration` `verification` |
| priority | 请选择优先级 (high / medium / low) | `high` `medium` `low` |
| description | 请输入任务描述（尽量详细，包括背景、动机、约束） | 自由文本（多行） |
| acceptance_criteria | 请输入验收标准（多条用换行分隔） | 自由文本（多行） |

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

### 第三步 a3：目标确认（bug-fix / self-iteration / verification 类型）

> 仅当 type 为 `bug-fix`、`self-iteration` 或 `verification` 时执行。`feature` 和 `experiment` 跳过（它们有更详细的设计讨论）。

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

**verification**（自任务 #36）：
```
要验证什么？
（一句话描述：要看哪个 log / 跑哪个命令 / 期望看到什么状态）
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

### 第三步 c2：选择 persona（智能推荐 + 用户确认）

> 给任务挑一个执行人格（persona），写入 frontmatter `agent` 字段。任务 #3 已经在 frontmatter 里加了 agent / reviewers / fallback_agent 三件套；本步骤负责填好它们。
>
> **背景**：persona = 「谁来做」（执行风格 + 偏好），与任务 #5 实现的 task-loop 5d-2 加载逻辑配合。

**步骤 1: 智能推荐主 agent**

读取 `docs/persona-routing.md` 中的关键词路由表，按"任务标题 + 任务描述"做子串匹配，**第一条命中**的规则胜出：

```python
text = (title + " " + description).lower()
for rule in load_rules("docs/persona-routing.md"):
    for kw in rule.keywords:
        if kw.lower() in text:
            recommended = rule.persona
            break
else:
    recommended = "task-pilot-default-executor"
```

如果命中规则 → 记录推荐 persona 与命中关键词；未命中 → fallback 到 default-executor。

**verification 类例外（自任务 #36）**：当 `type=verification` 时，绕过关键词路由，直接把 `recommended = "agency-testing-test-results-analyzer"`，并在步骤 2 的"换一个"候选列表中优先列出 `agency-testing-test-results-analyzer` / `agency-testing-reality-checker` / `task-pilot-default-executor` 三个推荐选项。

**步骤 2: 用 AskUserQuestion 让用户三选一**

```
为这个任务选一个执行 persona（执行人格 = 风格 + 偏好，不影响流程）：
  A) 用推荐: <recommended_persona> — <一句话简介>
     （命中规则: <kw1>, <kw2>...）
  B) 换一个 — 显示候选列表（agency-engineering-* / agency-design-* / agency-testing-* 等）
  C) 全部交给 agent 决定（用 default-executor）
```

- 用户选 A → `agent = recommended_persona`
- 用户选 B → 二级 AskUserQuestion 列出 agency-* 池中最常用的 8-10 个供选；如果用户的目标 persona 不在列表，给"输入文件名（不含 .md）"的兜底
- 用户选 C → `agent = ""`（task-loop 会用 fallback_agent，等价 default-executor）

**步骤 3: 询问 reviewers（可选，可跳过）**

> 默认 reviewers 由任务 type 决定（见 docs/persona-routing.md 的 reviewers 推荐表），用户可加/减。

```
是否指定 reviewer persona（5e Phase 4 自审阶段调用）？
  A) 用类型默认（feature → [code-reviewer, test-results-analyzer]）
  B) 自定义（多选）
  C) 不要 reviewers（reviewers: []）
```

- 用户选 A → `reviewers = TYPE_DEFAULT[type]`
- 用户选 B → 多选 AskUserQuestion 从 agency-testing-* + agency-engineering-code-reviewer 等候选中挑
- 用户选 C → `reviewers = []`

**步骤 4: 写入 frontmatter**

将三个字段写入任务文件 frontmatter（位置在第六步生成模板时确定）：

```yaml
agent: "<选定值或空>"
reviewers: [<选定列表或空>]
fallback_agent: "task-pilot-default-executor"
```

`fallback_agent` 始终为 `"task-pilot-default-executor"`（不询问用户，由 install.sh symlink 保证可用）。

**降级**：如果 `docs/persona-routing.md` 不存在或解析失败，跳过推荐直接给用户"全部交给 agent (default-executor)"选项，并记录到 learnings.md。

### 第三步 d：设计讨论（feature / experiment 类型）

> 仅当 type 为 `feature` 或 `experiment` 时执行。`bug-fix` 和 `self-iteration` 跳过此步。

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
agent: ""
reviewers: []
fallback_agent: "task-pilot-default-executor"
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
