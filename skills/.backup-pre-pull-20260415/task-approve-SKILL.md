---
name: task-approve
description: 批准一条待执行任务，使其在下次 loop tick 时自动执行
version: 1.0.0
triggers:
  - /task-approve
  - 批准任务
  - 审批任务
  - approve task
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
---

# task-approve — 批准待执行任务

## 概述

用户运行 `/task-approve <id>` 后，在当前项目的任务队列中找到对应任务，展示摘要并将其 `auto_execute` 设为 `true`，使 loop 在下次 tick 时自动执行该任务。

## 执行步骤

### 第一步：解析参数

1. 从用户输入中提取任务 ID `<id>`（纯数字）。
2. 如果未提供 ID，**立即停止**并告知用户：

   > 请提供任务 ID。用法：`/task-approve <id>`

### 第二步：识别当前项目

1. 获取当前工作目录（cwd）。
2. 扫描 `~/.tasks/projects/` 下所有子目录，读取每个项目的 `project.yaml`，找到 `path` 字段与 cwd 匹配的项目。
3. 如果未找到匹配的项目，**立即停止**并告知用户：

   > 当前目录未注册为 task-pilot 项目。请先运行 `/task-register` 注册项目。

4. 记录匹配的项目名称 `<project_name>`。

### 第三步：查找任务文件

1. 使用 Glob 在 `~/.tasks/projects/<project_name>/queue/` 目录下查找匹配模式 `<id>-*.md` 的文件。
2. 如果未找到匹配文件，**立即停止**并告知用户：

   > 未在队列中找到任务 #<id>。请确认任务 ID 正确且任务处于 queue/ 目录中。

3. 如果找到多个匹配文件（不应发生），取第一个并发出警告。
4. 记录任务文件路径 `<task_file>`。

### 第四步：读取并展示任务摘要

1. 使用 Read 工具读取 `<task_file>` 的完整内容。
2. 解析 YAML frontmatter，提取以下字段：
   - `id`
   - `title`
   - `type`
   - `priority`
   - `auto_execute`（当前值）
   - `description`（正文中 `## 描述` 下的内容）
3. 向用户展示任务摘要：

   ```
   任务 #<id> 摘要：

     标题：<title>
     类型：<type>
     优先级：<priority>
     当前自动执行：<auto_execute>

   描述：
     <description 首 3 行>
   ```

4. 如果 `auto_execute` 已经为 `true`，告知用户该任务已处于批准状态，无需重复操作，然后**结束流程**。

### 第五步：更新 auto_execute

1. 使用 Edit 工具将任务文件 YAML frontmatter 中的 `auto_execute: false` 替换为 `auto_execute: true`。
2. 确保只修改 `auto_execute` 字段，不影响文件其他内容。

### 第六步：确认完成

向用户输出确认信息：

> 任务 #<id> 已批准，下次 loop tick 将自动执行。

## 注意事项

- 只能批准位于 `queue/` 目录中的任务；`active/`、`done/`、`failed/` 中的任务不在查找范围内。
- 如果任务文件中不存在 `auto_execute` 字段，视为异常，提示用户任务文件格式不正确。
- 不修改任务的 `status` 字段，仅修改 `auto_execute`。
