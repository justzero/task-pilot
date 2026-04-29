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
| type | 请选择任务类型 (experiment / feature / bug-fix / self-iteration / verification) | `experiment` `feature` `bug-fix` `self-iteration` `verification` |
| priority | 请选择优先级 (high / medium / low) | `high` `medium` `low` |
| description | 请输入任务描述 | 自由文本（多行） |
| acceptance_criteria | 请输入验收标准（多条用换行分隔） | 自由文本（多行） |
| base_branch | 基于哪个分支执行？（留空则使用项目默认分支） | 分支名或空 |
| depends_on | 依赖哪些任务？（留空则无依赖，多个用逗号分隔如 1,2） | 任务 ID 或空 |

### 第四步 a2：大 bugfix 升级检测（bug-fix 类型）

> 仅当 type 为 `bug-fix` 时。检查描述是否涉及 UI 变更或多模块改动 → 建议升级为 feature。
> 详细逻辑与 task-add 的"第三步 a2"相同。

### 第四步 a3：目标确认（bug-fix / self-iteration / verification 类型）

> 仅当 type 为 `bug-fix`、`self-iteration` 或 `verification` 时执行。`feature` 和 `experiment` 跳过。

- **bug-fix** → 问：`这个 bug 修复后，预期的正确行为是什么？`
- **self-iteration** → 问：`这个改进完成后，目标状态是什么？`
- **verification**（自任务 #36）→ 问：`要验证什么？（一句话：要看哪个 log / 跑哪个命令 / 期望看到什么状态）`

将回答作为验收标准的第一条插入。

### 第四步 b：解析依赖

如果用户输入了 `depends_on`：
1. 将逗号分隔的 ID 字符串解析为数组，如 `"1,2"` → `["1", "2"]`
2. 检查每个依赖 ID 是否存在于目标项目的 queue/active/done/failed/ 中
3. 不存在的 ID → 警告用户并确认是否继续
4. 循环依赖检测：如果依赖的任务反过来也依赖当前任务 → 拒绝

如果用户留空 → `depends_on: []`

### 第四步 b2：选择 persona（智能推荐 + 用户确认）

> 复用 task-add 的"第三步 c2: 选择 persona"流程，给任务 frontmatter 填好 agent / reviewers / fallback_agent 三件套。详见 `skills/task-add/SKILL.md` 第三步 c2，要点：

1. **推荐**：按 `docs/persona-routing.md` 的关键词路由表对"任务标题 + 描述"做子串匹配，第一条命中胜出，否则 fallback 到 `task-pilot-default-executor`
   - **verification 类例外**（自任务 #36）：当 `type=verification` 时，绕过关键词路由，直接给出三选项：`agency-testing-test-results-analyzer`（默认推荐，专做 log 解读）/ `agency-testing-reality-checker`（对照预期校验真实输出）/ `task-pilot-default-executor`（兜底）
2. **三选一**：用 AskUserQuestion 让用户在「用推荐 / 换一个 / 全部交给 agent (default-executor)」之间选
3. **reviewers**：可选，默认按 type 推荐（feature → `[agency-engineering-code-reviewer, agency-testing-test-results-analyzer]` / bug-fix → `[agency-engineering-code-reviewer]` / self-iteration → `[]` / experiment → `[agency-testing-reality-checker]` / verification → `[]`（无 diff 可 review））
4. **fallback_agent**：始终写 `"task-pilot-default-executor"`

降级：路由文件缺失 → 跳过推荐直接给 default-executor 选项 + 记 learnings.md。

### 第四步 c：设计讨论（feature / experiment 类型）

> 仅当 type 为 `feature` 或 `experiment` 时执行。`bug-fix` 和 `self-iteration` 跳过。

基于任务描述，智能生成 2-3 个关键设计问题，逐个用 `AskUserQuestion` 询问用户：

- 每个问题提供选项 + 推荐
- 最后一个选项始终是"全部交给 agent 决定"
- 讨论结果写入任务文件的 `## 设计决策` 部分

详细流程与 task-add 的"第三步 d"相同，参见 task-add SKILL.md。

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
agent: ""
reviewers: []
fallback_agent: "task-pilot-default-executor"
---

## 描述

<description>

## 验收标准

<acceptance_criteria，每条一行，以 - 开头>

## 执行日志

（暂无）
```

注意：`source` 字段固定为 `"dispatch"`，这是与 `/task-add`（`source: "self"`）的关键区别。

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
