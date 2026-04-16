---
name: task-rollback
description: 回滚已完成或失败的任务，删除或 revert 对应分支
version: 1.0.0
triggers:
  - /task-rollback
  - 回滚任务
  - rollback task
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
---

# task-rollback — 回滚任务

## 概述

回滚一个已完成或失败的任务（REQ-E01）。根据任务分支是否已合并到默认分支，选择删除分支或 revert 合并提交。

## 用法

```
/task-rollback <id> [原因]
```

- `原因` 为可选参数。如未提供，在第二步后用 `AskUserQuestion` 询问。

## 执行步骤

### 第一步：识别当前项目

1. 获取当前工作目录（cwd）。
2. 扫描 `~/.tasks/projects/` 下所有子目录，读取每个项目的 `project.yaml`，找到 `path` 字段与 cwd 匹配的项目。
3. 如果未找到匹配的项目，**立即停止**并告知用户：

   > 当前目录未注册为 task-pilot 项目。请先运行 `/task-register` 注册项目。

4. 记录匹配的项目名称 `<project_name>` 和项目目录 `<project_dir>`（即 `~/.tasks/projects/<project_name>`）。

### 第二步：查找任务文件

1. 在 `<project_dir>/done/` 和 `<project_dir>/failed/` 目录中查找文件名以 `<id>-` 开头的 `.md` 文件：
   ```bash
   ls ~/.tasks/projects/<project_name>/done/<id>-*.md 2>/dev/null
   ls ~/.tasks/projects/<project_name>/failed/<id>-*.md 2>/dev/null
   ```
2. 如果未找到匹配的任务文件，**立即停止**并告知用户：

   > 未找到 ID 为 <id> 的已完成或失败任务。请确认任务 ID 是否正确。

3. 读取任务文件的 YAML frontmatter，提取 `title`、`status`、`result` 等字段。
4. 如果任务的 `result` 已经是 `rolled-back`，**立即停止**并告知用户：

   > 任务 <id> 已经处于 rolled-back 状态，无需重复回滚。

### 第三步：读取项目配置

1. 读取 `<project_dir>/project.yaml`，提取 `default_branch` 和 `path` 字段。
2. 后续 git 操作均在 `path` 指定的项目目录中执行。

### 第四步：检查工作目录状态

1. 在项目目录中执行：
   ```bash
   cd <project_path> && git status --porcelain
   ```
2. 如果输出非空（工作目录不干净），**立即停止**并告知用户：

   > 工作目录存在未提交的更改，请先提交或暂存后再执行回滚。

### 第五步：检查任务分支

1. 从任务文件名中提取 slug（文件名去掉 `<id>-` 前缀和 `.md` 后缀）。
2. 检查分支是否存在：
   ```bash
   cd <project_path> && git branch --list "task/<id>-*" | grep "^..task/<id>-"
   ```
   > 注意：`grep "^..task/<id>-"` 确保精确匹配，避免 id=1 误匹配 task/10-foo 等无关分支。
3. 如果分支不存在，跳到**第八步**（仅更新任务状态，告知用户分支已不存在）。
4. 记录完整的分支名 `<branch_name>`（格式为 `task/<id>-<slug>`）。

### 第六步：判断分支是否已合并

1. 先拉取远程默认分支的最新状态，再检查分支是否已合并：
   ```bash
   cd <project_path> && git fetch origin <default_branch>
   ```
   ```bash
   cd <project_path> && git branch --merged origin/<default_branch> | grep "task/<id>-"
   ```
2. 根据结果走不同路径：
   - **未合并** → 执行第七步 A
   - **已合并** → 执行第七步 B

### 第七步 A：删除未合并分支

1. 切换到默认分支：
   ```bash
   cd <project_path> && git checkout <default_branch>
   ```
2. 删除任务分支：
   ```bash
   cd <project_path> && git branch -D <branch_name>
   ```
3. 记录回滚方式为 `branch-deleted`。

### 第七步 B：Revert 已合并分支

1. 切换到默认分支：
   ```bash
   cd <project_path> && git checkout <default_branch>
   ```
2. 查找合并提交：
   ```bash
   cd <project_path> && git log --merges --oneline --grep="<branch_name>" <default_branch>
   ```
   如果未通过 `--grep` 找到，使用备选方式查找：
   ```bash
   cd <project_path> && git log --merges --oneline <default_branch> | head -20
   ```
   然后逐条检查是否与任务分支相关。
3. 找到合并提交 `<merge_commit>` 后执行 revert：
   ```bash
   cd <project_path> && git revert <merge_commit> --no-edit
   ```
   如果是 merge commit（有两个 parent），使用 `-m 1` 参数：
   ```bash
   cd <project_path> && git revert -m 1 <merge_commit> --no-edit
   ```
4. 记录回滚方式为 `merge-reverted`。
5. 如果 `git revert` 执行失败或找不到合并提交：
   - **不要**将 result 更新为 `rolled-back`。
   - 将 result 设为 `rollback-failed`。
   - 将错误信息追加到任务文件的 `execution_log` 字段中。
   - 告知用户回滚无法自动完成，需要手动介入处理。
   - **立即停止**，不再执行后续步骤。

6. **Post-revert canary（借鉴 exp-046 merge-canary 对称逻辑）**：
   revert 成功后，在默认分支上立即跑构建和测试，确认 revert 本身没引入新问题：
   ```bash
   # 构建检查（如项目有构建步骤）
   npm run build / pnpm build / go build ./... 2>&1
   # 测试检查（如项目有测试框架）
   npm test / pnpm test / pytest / go test ./... 2>&1
   ```
   
   | 结果 | 动作 |
   |------|------|
   | 两者均 PASS 或项目无 build/test 脚本 | 记录 `[时间戳] post-revert canary: build ✓, test ✓`（或 `N/A`），继续第七步 C |
   | 至少一项 FAIL | 记录警告 `[时间戳] post-revert canary 失败: <build or test 的关键错误摘要>`，**仍继续**（用户已确认要回滚，其他 commit 依赖被回滚代码是更大问题，需用户手动介入）。在任务文件末尾追加 `post_revert_canary: failed` 和失败摘要。**不**尝试撤销 revert（撤销 revert 的 revert 会让历史极难阅读）|
   | build/test 命令不存在 | 记录 `[时间戳] post-revert canary: 跳过（项目无构建/测试脚本）` |
   
   核心价值：revert 可能让主干状态变坏（被回滚的 commit 之后有其他 commit 依赖它）。canary 至少让用户**知道**出了问题，不要让静默的坏状态进入下一次部署。

### 第七步 C：收集回滚原因

1. 如果用户在命令中提供了原因 → 使用该原因
2. 如果未提供 → 用 `AskUserQuestion` 询问：
   ```
   为什么回滚任务 #<id>（<title>）？
   （简述原因，帮助未来避免类似问题）
   ```
3. 记录为 `rollback_reason`

### 第八步：更新任务文件

1. 编辑任务文件的 YAML frontmatter，更新以下字段：
   - `result: "rolled-back"`
   - 新增 `rolled_back_at: "<当前 ISO-8601 时间戳>"`
   - 新增 `rollback_reason: "<rollback_reason>"`
2. 任务文件保留在原目录（`done/` 或 `failed/`），不移动，保留历史记录。

### 第八步 b：写入项目经验库（回滚 → learnings 闭环）

将回滚原因作为 `[pitfall]` 写入 `~/.tasks/projects/<project_name>/learnings.md`：

```markdown
### [pitfall] 任务 #<id> 回滚: <一句话总结>
- **来源**: 回滚 — <rolled_back_at>
- **日期**: <YYYY-MM-DD>
- **详情**: 任务"<title>"（type: <type>）回滚原因: <rollback_reason>。回滚方式: <branch-deleted|merge-reverted>
- **应用场景**: <同类任务应注意此问题>
```

写入后执行编译检查（与 task-loop 5f-2、task-learn、task-reject 对齐）。

> 核心价值：回滚是最强的负反馈信号 — 不仅执行结果不满意（reject），而且代码必须撤销。
> 这种信号进入 learnings → nudge 循环后，未来同类任务会在 Phase 1 就收到警告。

### 第九步：输出回滚摘要

向用户展示回滚结果：

```
回滚完成

  任务 ID：<id>
  标题：<title>
  原状态：<原 result 值>
  回滚方式：<branch-deleted | merge-reverted | branch-not-found>
  回滚时间：<rolled_back_at>
  任务文件：<任务文件路径>

当前 result 已更新为 rolled-back。
```

## 注意事项

- 所有时间戳使用 ISO-8601 格式（例如 `2026-04-14T10:30:00+08:00`）。
- 任务文件保留在 `done/` 或 `failed/` 目录中，不做移动，以保留完整历史。
- 如果分支已不存在（例如被手动删除），仍然更新任务状态为 `rolled-back`。
- 回滚操作不会删除远程分支，仅处理本地分支。如需清理远程分支，提示用户手动执行。
- 执行 `git revert` 时使用 `--no-edit` 保持默认 commit message。
