---
name: task-unblock
description: 回复阻塞任务的问题，使其恢复自动执行
version: 1.0.0
triggers:
  - /task-unblock
  - 解除阻塞
  - 回复任务
  - unblock task
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
---

# task-unblock — 回复阻塞任务

> 当 task-loop 执行任务时遇到需要用户决策的阻塞点，任务会进入 blocked 状态。
> 本 skill 用于回复阻塞问题，使任务恢复到可执行状态。

## 前置条件

1. `~/.tasks/` 目录已初始化。
2. 当前项目已注册。

## 用法

```
/task-unblock <id>
```

不带参数时，列出当前项目所有 blocked 任务供选择。

## 执行流程

### 第一步：识别当前项目

1. 扫描 `~/.tasks/projects/` 下所有项目的 `project.yaml`。
2. 匹配 `path` 字段与当前工作目录。
3. 未找到 → 停止，提示运行 `/task-register`。

### 第二步：定位阻塞任务

**有参数（指定 ID）**：
1. 在 `~/.tasks/projects/<name>/active/` 中查找 `<id>-*.md`。
2. 读取 frontmatter，确认 `status: "blocked"`。
3. 如果不是 blocked 状态 → 提示"该任务不在阻塞状态"并停止。

**无参数**：
1. 扫描 `active/` 下所有 `.md` 文件。
2. 过滤 `status: "blocked"` 的任务。
3. 如果没有 → 提示"当前没有阻塞的任务"并停止。
4. 如果有多个 → 列出所有 blocked 任务的 ID、标题和阻塞原因，让用户选择。

### 第三步：展示问题

1. 读取任务文件中的 `## 待回答问题` 部分。
2. 展示每个问题（Q1, Q2, ...）给用户。
3. 同时展示 `blocked_reason` 和已完成的工作摘要（从执行日志中提取）。

### 第四步：收集回答

对每个问题，使用 `AskUserQuestion` 收集用户回答：

```
任务 #<id>: <title>
阻塞原因: <blocked_reason>

Q1: <问题内容>
请回答:
```

如果有多个问题，逐个询问。

### 第五步：写入回复并恢复状态

1. 在任务文件中追加 `## 用户回复` 部分（如已存在则追加新回复）：

```markdown
## 用户回复

**回复时间**: <ISO-8601>

**A1**: <用户回答>
**A2**: <用户回答>
```

2. **记录纠正到 corrections.md**（阻塞 = agent 缺少信息或判断力的信号）：

   在 `~/.tasks/corrections.md` 追加：
   ```markdown
   ### [correction] <YYYY-MM-DD> 任务 #<id> 阻塞后用户补充: <blocked_reason>
   - **用户说了什么**: <用户回答摘要>
   - **之前的做法**: agent 无法判断，触发阻塞
   - **纠正后的做法**: <用户提供的决策/信息>
   - **影响范围**: 同类任务
   - **标签**: <从 blocked_reason 提取>
   - **resolved**: true
   - **counterfactual**: 如果用户没有回复，任务会一直阻塞
   ```

3. **写入项目经验库（learnings.md）**：

   > 用户的决策回答不仅解决当前阻塞，还应影响未来同类任务。
   > 通过 learnings.md → nudge 机制，未来任务在 Phase 1 就能获得此决策。

   对用户回答做判断：
   - 如果回答包含**技术决策**（选了 A 方案 / 偏好 X 方式）→ 写入 `[decision]`
   - 如果回答包含**事实信息**（API 地址 / 配置值 / 业务规则）→ 写入 `[pattern]`
   - 如果回答是纯操作指令（"继续" / "跳过"）→ 不写入（无泛化价值）

   写入格式：
   ```markdown
   ### [decision] 用户决策: <一句话总结>
   - **来源**: 任务 #<id> 阻塞回复 — <YYYY-MM-DD>
   - **日期**: <YYYY-MM-DD>
   - **详情**: 问题: <blocked_reason>。决策: <用户回答>
   - **应用场景**: <同类场景应采用此决策>
   ```

   写入后执行编译检查（与 task-loop 5f-2、task-learn、task-reject 对齐）。

4. 用 Edit 更新 frontmatter：
   - `status: "blocked"` → `status: "active"`
   - 清除 `blocked_at`（设为空）
   - 清除 `blocked_reason`（设为空）

3. 输出确认：

```
任务 #<id> 已解除阻塞，将在下次 loop tick 时恢复执行。
```

### 第六步（可选）：批量回复

如果用户在总调度（`~/.tasks/`）下运行 `/task-unblock`（不带参数）：

1. 扫描所有项目的 `active/` 目录。
2. 收集所有 blocked 任务。
3. 按项目分组展示：

```
当前阻塞任务:

### subtitle-desktop-v2
  #3 — 重构设置页面 — Q: 使用 tabs 还是 accordion 布局？

### my-app
  #7 — 新增导出功能 — Q: 导出格式支持哪些？

请选择要回复的任务（输入 ID）:
```

4. 用户选择后，按 第三步~第五步 处理。

## 注意事项

- 回复会写入任务文件的 `## 用户回复` 部分，task-loop 恢复执行时会读取这些回复作为上下文
- 一个任务可以被多次 block/unblock（每次追加新的问答）
- 不修改任务分支上的代码——回复只影响任务文件元数据
