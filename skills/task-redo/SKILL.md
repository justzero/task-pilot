---
name: task-redo
description: 将一个失败的任务重新排入队列以重新执行
version: 1.0.0
triggers:
  - /task-redo
  - 重做任务
  - redo task
  - 重新执行任务
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
---

# task-redo — 重做失败任务

## 概述

将一个处于 `failed` 状态的任务重置为 `queued`，并移回队列目录，以便重新执行。

用法：`/task-redo <id>`

## 执行步骤

### 第一步：识别当前项目

1. 获取当前工作目录（cwd）。
2. 扫描 `~/.tasks/projects/` 下所有子目录，读取每个项目的 `project.yaml`，找到 `path` 字段与 cwd 匹配的项目。
3. 如果未找到匹配的项目，**立即停止**并告知用户：

   > 当前目录未注册为 task-pilot 项目。请先运行 `/task-register` 注册项目。

4. 记录匹配的项目名称 `<project_name>` 及项目目录 `~/.tasks/projects/<project_name>`。

### 第二步：定位失败任务文件

1. 在 `~/.tasks/projects/<project_name>/failed/` 目录下，使用 Glob 查找匹配模式 `<id>-*.md` 的文件。
2. 如果找不到匹配文件，**立即停止**并告知用户：

   > 在 failed/ 目录下未找到 ID 为 `<id>` 的任务。请确认任务 ID 是否正确，以及该任务是否处于失败状态。

3. 记录找到的任务文件名 `<task_file>`（例如 `42-some-task.md`）。

### 第三步：读取并重置 YAML frontmatter

1. 使用 Read 读取 `~/.tasks/projects/<project_name>/failed/<task_file>` 的完整内容。
2. **在修改前，读取并记住当前 `branch` 字段的值**（第五步清理旧分支时需要用到）。
3. 读取 `~/.tasks/config.yaml` 中的 `auto_execute_rules`，查找当前任务 `type` 对应的默认 `auto_execute` 值。
4. 使用 Edit 修改 YAML frontmatter 中的以下字段：
   - `status`: 改为 `"queued"`
   - `started_at`: 清空为 `""`
   - `completed_at`: 清空为 `""`
   - `result`: 清空为 `""`
   - `branch`: 清空为 `""`
   - `auto_execute`: 重置为该任务类型在 `config.yaml` `auto_execute_rules` 中的默认值

### 第三步 b：提取失败上下文 + 分类失败类型

在重置 frontmatter 前，从任务文件中提取上次失败的关键信息，并分类失败类型以生成针对性的重做指导：

1. 读取 `result` 字段，提取 `failure_context`：
   - `"failed"` → 从执行日志中提取最后一条 `执行失败：` 记录；如果执行日志中无 `执行失败：` 条目 → failure_context 设为"执行日志中无失败记录，请人工审查"
   - `"rejected"` → 读取 `rejected_reason` 字段
   - `"zombie-timeout"` → 原因固定为"任务超时（僵尸检测）"
   - **其他值**（未识别的 result）→ failure_context 设为"未识别的 result 类型: <result 值>，请人工审查执行日志"

2. 分类 `failure_type`（决定重做策略）：
   | result | failure_type | 重做策略 |
   |--------|-------------|---------|
   | `"rejected"` | `approach` | 上次方案被用户否定，必须用不同的方案重新实现，不能在原方案上微调 |
   | `"failed"` 且日志含 build/compile/type error | `technical` | 技术问题（构建/类型错误），方案本身可能没问题，优先修复技术问题再继续 |
   | `"failed"` 且日志含 test failure | `test` | 测试未通过，检查是实现有 bug 还是测试本身有问题，针对性修复 |
   | `"failed"` 其他 | `unknown` | 原因不明，审查执行日志后再决定策略 |
   | `"zombie-timeout"` | `scope` | 任务可能过大导致超时，考虑在执行计划中精简范围或拆分子步骤 |
   | 其他未识别值 | `unknown` | 原因不明（result 类型未识别），审查执行日志后再决定策略 |

3. 记录 `failure_context` 和 `failure_type`，用于第四步注入

### 第四步：追加重做记录到执行日志

1. 检查文件中是否存在 `## 执行日志` 部分。如果不存在，先在文件末尾追加：

   ```
   ## 执行日志
   ```

2. 在 `## 执行日志` 部分末尾追加重做上下文块（注意行根据 failure_type 不同而不同）：

   ```
   --- Redo at <ISO-8601 时间戳> ---
   上次结果: <result 值>
   失败类型: <failure_type>
   上次失败原因: <failure_context>
   重做策略: <根据 failure_type 对应的重做策略文本>
   ```

3. 使用 Edit 工具完成追加。

### 第五步：清理旧任务分支

1. 使用第三步中记住的旧 `branch` 值（Edit 重置前保存的值）。
2. 如果 `branch` 非空，使用 Bash 执行：

   ```bash
   git branch -D <branch>
   ```

   如果分支不存在（命令返回非零退出码），忽略错误，继续执行。

3. 如果 `branch` 为空，尝试按约定模式查找分支：

   ```bash
   git branch --list "task/<id>-*"
   ```

   如果找到匹配分支，逐一执行 `git branch -D <branch_name>`。如果未找到，跳过此步。

### 第六步：移动任务文件到队列

使用 Bash 执行：

```bash
mv ~/.tasks/projects/<project_name>/failed/<task_file> ~/.tasks/projects/<project_name>/queue/<task_file>
```

如果 `queue/` 目录不存在，先创建它：

```bash
mkdir -p ~/.tasks/projects/<project_name>/queue
```

### 第七步：确认完成

向用户输出确认信息：

> 任务已重新排队：`~/.tasks/projects/<project_name>/queue/<task_file>`
>
> - ID: `<id>`
> - 状态: queued（已从 failed 重置）
> - 执行日志已追加重做记录
> - 旧分支已清理（如果存在）

## 注意事项

- 所有时间戳使用 ISO 8601 格式（例如 `2026-04-14T10:30:00+08:00`）。
- 移动文件必须使用 Bash 的 `mv` 命令，不要用 Write 重新创建文件。
- 清理分支时如果当前不在 git 仓库中，跳过分支清理步骤，不报错。
- YAML frontmatter 中的字符串值如果包含特殊字符，需用引号包裹。
