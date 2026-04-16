---
name: task-publish
description: 从总调度向指定项目发布任务
version: 1.0.0
triggers:
  - /task-publish
  - 发布任务
  - publish task
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
  - AskUserQuestion
---

# task-publish — 发布任务到指定项目

## 概述

从总调度视角向已注册的某个项目发布任务（REQ-C02）。可在 `~/.tasks/` 目录下运行，也可在任意位置运行。与 `/task-add` 的区别在于：用户需要先选择目标项目，且任务的 `source` 字段固定为 `"dispatch"`。

## 执行步骤

### 第一步：扫描已注册项目

1. 列出 `~/.tasks/projects/` 下所有子目录。
2. 逐个读取每个子目录中的 `project.yaml` 文件。
3. 从每个 `project.yaml` 中提取 `name`、`path`、`description` 字段。
4. 如果没有找到任何已注册项目，**立即停止**并告知用户：

   > 尚无已注册项目。请先在目标项目目录下运行 `/task-register` 注册项目。

### 第二步：选择目标项目

使用 `AskUserQuestion` 向用户展示所有已注册项目列表，并请求选择：

```
请选择要发布任务的目标项目：

  1. <name> — <description>（<path>）
  2. <name> — <description>（<path>）
  ...

请输入编号或项目名称：
```

记录用户选择的项目名称 `<project_name>` 和对应的项目路径。

### 第三步：原子性读取并递增任务 ID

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

### 第四步：交互式收集任务信息

使用 `AskUserQuestion` 依次收集以下字段（每次一个问题）：

| 字段 | 提示语 | 合法值 |
|------|--------|--------|
| title | 请输入任务标题 | 自由文本 |
| type | 请选择任务类型 (experiment / feature / bug-fix / self-iteration) | `experiment` `feature` `bug-fix` `self-iteration` |
| priority | 请选择优先级 (high / medium / low) | `high` `medium` `low` |
| description | 请输入任务描述 | 自由文本（多行） |
| acceptance_criteria | 请输入验收标准（多条用换行分隔） | 自由文本（多行） |
| base_branch | 基于哪个分支执行？（留空则使用项目默认分支） | 分支名或空 |
| depends_on | 依赖哪些任务？（留空则无依赖，多个用逗号分隔如 1,2） | 任务 ID 或空 |

### 第四步 a1：重复任务检测（与 task-add 对齐）

收集完 title 后，扫描目标项目的队列和执行中任务，检测潜在重复：

1. 用 Bash 列出目标项目的任务文件（容错处理目录不存在或为空的情况）：
   ```bash
   ls ~/.tasks/projects/<project_name>/queue/*.md 2>/dev/null
   ls ~/.tasks/projects/<project_name>/active/*.md 2>/dev/null
   ```
   如果两个命令都无输出（目录不存在或为空）→ 跳过重复检测，继续后续步骤
2. 读取每个找到的文件的 frontmatter `title` 字段
3. 如果有任务的 title 与新任务的 title **语义高度相似**（同义词、缩写展开、语序调换后含义相同），用 `AskUserQuestion` 提示：
   ```
   目标项目 <project_name> 中检测到可能的重复任务：
     #<existing_id>: <existing_title> (status: <status>)
   
   是否继续发布？
     A) 继续发布（不是重复）
     B) 取消发布
     C) 查看已有任务详情
   ```
4. 用户选 B → 终止
5. 用户选 A 或无匹配 → 继续

> 与 task-add 第三步 a1（Rule 018）相同的逻辑，但扫描的是目标项目（非当前项目）的队列。

### 第四步 a2：大 bugfix 升级检测（bug-fix 类型）

> 仅当 type 为 `bug-fix` 时。检查描述是否涉及 UI 变更或多模块改动 → 建议升级为 feature。
> 详细逻辑与 task-add 的"第三步 a2"相同。

### 第四步 a3：目标确认（bug-fix / self-iteration 类型）

> 仅当 type 为 `bug-fix` 或 `self-iteration` 时执行。`feature` 和 `experiment` 跳过。

- **bug-fix** → 问：`这个 bug 修复后，预期的正确行为是什么？`
- **self-iteration** → 问：`这个改进完成后，目标状态是什么？`

将回答作为验收标准的第一条插入。

### 第四步 b：解析依赖

如果用户输入了 `depends_on`：
1. 将逗号分隔的 ID 字符串解析为数组，如 `"1,2"` → `["1", "2"]`
2. 检查每个依赖 ID 是否存在于目标项目的 queue/active/done/failed/ 中
3. 不存在的 ID → 警告用户并确认是否继续
4. 循环依赖检测：如果依赖的任务反过来也依赖当前任务 → 拒绝

如果用户留空 → `depends_on: []`

### 第四步 c：设计讨论（feature / experiment 类型）

> 仅当 type 为 `feature` 或 `experiment` 时执行。`bug-fix` 和 `self-iteration` 跳过。

基于任务描述，智能生成 2-3 个关键设计问题，逐个用 `AskUserQuestion` 询问用户：

- 每个问题提供选项 + 推荐
- 最后一个选项始终是"全部交给 agent 决定"
- 讨论结果写入任务文件的 `## 设计决策` 部分

详细流程与 task-add 的"第三步 d"相同，参见 task-add SKILL.md。

### 第四步 d：自动收集项目上下文

> 与 task-add 的"第三步 b"相同。task-publish 在非项目目录运行，需要 cd 到目标项目目录执行。

在目标项目路径（从 project.yaml 的 `path` 字段获取）下自动收集：

1. **项目技术栈**：读取 `package.json`、`Cargo.toml`、`go.mod` 等判断语言和框架
2. **相关文件提示**：基于任务 title 和 description 中的关键词，用 Grep 搜索相关文件路径（最多 10 个）
3. **项目约定**：读取项目 `CLAUDE.md`（如存在），提取关键约定
4. **经验库参考**：读取 `~/.tasks/projects/<project_name>/learnings.md`，提取与当前任务类型相关的历史经验

### 第五步：推断 auto_execute

1. 读取 `~/.tasks/config.yaml` 中的 `auto_execute_rules` 部分。
2. 根据任务的 `type` 和规则配置，判断该任务是否可以自动执行。
3. 如果规则中该 `type` 标记为允许自动执行，则 `auto_execute: true`，否则为 `false`。

### 第六步：生成 slug

从 `title` 生成 slug：

1. 转为小写。
2. 将非字母数字字符替换为 `-`。
3. 合并连续的 `-`。
4. 去除首尾 `-`。
5. 截断至最多 **30** 个字符（在单词边界处截断，避免截断单词中间）。

### 第七步：写入任务文件

确保 `~/.tasks/projects/<project_name>/queue/` 目录存在（不存在则创建）。

在该目录下创建任务文件，文件名格式：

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
source: "dispatch"
depends_on: []
base_branch: ""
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
<如有则写预判结果，如无则写"无需预判">

## 执行日志

（暂无）
```

注意：`source` 字段固定为 `"dispatch"`，这是与 `/task-add`（`source: "self"`）的关键区别。

### 第七步 b：任务文件自审（与 task-add 第六步 b 对齐）

> dispatch 的任务不应比 self 任务质量低。与 task-add 的 5 项自审使用相同检查逻辑，避免跨入口的 spec 质量漂移。

重新读取刚写入的任务文件，执行 5 项检查（发现问题用 Edit 修复）：

1. **占位符扫描**：`TBD`/`TODO`/空 section/未替换模板变量。排除规则参见 task-add：PascalCase 泛型、HTML 标签、代码块内尖括号不算。
2. **内部一致性**：描述 vs 验收标准是否矛盾；设计决策与描述是否冲突。
3. **范围检查**：任务是否聚焦到可一次执行完成；涉及 3+ 独立子系统 → 建议拆分。
4. **歧义检查**：验收标准是否有两种解读；有则明确化。
5. **AC 可观测性检查**：每条 AC 必须能产出具体可观测证据（文件/日志/状态码/截图/断言）。笼统质量词（稳定/正常/符合预期/好用/合理/良好/清晰/流畅/体验佳）且无量化条件 → 改写为 `<原意> — 具体观察：<可测 1>；<可测 2>`。排除：专有名词/版本名、已含可测条件、描述性限定+具体锚点。

修复后继续，无需用户重新确认（自审非用户审）。

核心价值：exp-056 Rule 056 的 AC 可观测性检查原本只在 task-add 生效，task-publish 是另一个任务创建入口，必须同样应用——否则 exp-055 Rule 055 的 Phase 4.5 AC-N 证据要求在 dispatched 任务里会遭遇不可观测的 AC。

### 第八步：更新 config.yaml

编辑 `~/.tasks/config.yaml`，将 `next_id` 的值加 1。

### 第九步：确认完成

向用户输出确认信息：

> 任务已发布：`~/.tasks/projects/<project_name>/queue/<id>-<slug>.md`
>
> - ID: <id>
> - 目标项目: <project_name>
> - 标题: <title>
> - 类型: <type>
> - 优先级: <priority>
> - 自动执行: <auto_execute>
> - 来源: dispatch
> - 状态: queued

## 注意事项

- 所有时间戳使用 ISO 8601 格式（例如 `2026-04-14T10:30:00+08:00`）。
- `queue/` 目录不存在时自动创建。
- YAML frontmatter 中的字符串值如果包含特殊字符，需用引号包裹。
- 验收标准在写入时每条前加 `- `，形成 Markdown 无序列表。
- 本命令可在任意目录下运行，不需要在目标项目目录内。
