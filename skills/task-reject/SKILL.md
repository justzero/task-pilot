---
name: task-reject
description: 用户验收拒绝已完成的任务，记录原因，支持带原因重做
version: 1.0.0
triggers:
  - /task-reject
  - 拒绝任务
  - 验收不通过
  - reject task
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
  - AskUserQuestion
---

# task-reject — 用户验收拒绝

> 任务执行完成（done）但用户审查后不满意时使用。
> 与 /task-redo 不同：reject 记录拒绝原因，重做时 agent 知道哪里要改。

## 用法

```
/task-reject <id> <原因>
/task-reject <id>              # 不带原因会交互式询问
```

## 执行流程

### 第一步：定位任务

1. 识别当前项目
2. 在 `done/` 中查找 `<id>-*.md`
3. 未找到 → 提示"该任务不在已完成列表中"

### 第二步：收集拒绝原因

- 如果命令参数中有原因 → 直接使用
- 如果没有 → 用 `AskUserQuestion` 询问：
  ```
  任务 #<id>: <title>
  请说明拒绝原因（agent 重做时会参考这个原因改进）:
  ```

### 第三步：更新任务状态

用 Edit 更新 frontmatter：
- `status: "rejected"`
- `result: "rejected"`
- `rejected_at: "<ISO-8601>"`
- `rejected_reason: "<用户说的原因>"`

在执行日志追加：
```
[<时间戳>] 用户验收拒绝: <原因>
```

### 第三步 b：记录纠正到 corrections.md

在 `~/.tasks/corrections.md` 追加纠正记录：

```markdown
### [correction] <YYYY-MM-DD> 任务 #<id> 验收拒绝: <一句话总结>
- **用户说了什么**: <rejected_reason>
- **之前的做法**: <从任务执行日志中提取 agent 的做法>
- **纠正后的做法**: <基于拒绝原因推断应该怎么做>
- **影响范围**: <这类任务都会受影响>
- **标签**: <从原因中提取关键词，如 ui, testing, design, verification>
- **resolved**: false
- **counterfactual**: 如果用户没有拒绝，这个质量问题会被带到后续任务中
```

### 第三步 c：写入项目经验库（learnings.md）

> 拒绝原因不仅影响当前任务的重做，还应影响未来同类任务的执行。
> 通过 learnings.md → nudge 机制，未来任务在 Phase 1 就能收到相关警告。

将拒绝原因作为 `[feedback]` 条目追加到 `~/.tasks/projects/<name>/learnings.md`：

```markdown
### [feedback] 任务 #<id> 验收拒绝: <一句话总结>
- **来源**: 用户验收拒绝 — <YYYY-MM-DD>
- **日期**: <YYYY-MM-DD>
- **详情**: <rejected_reason>。任务类型: <type>，涉及: <从描述中提取关键领域>
- **应用场景**: <同类任务（相同 type + 相似领域）应注意此反馈>
```

写入后执行编译检查（与 task-loop 5f-2 和 task-learn 对齐）：检查是否有 2+ 条相关经验，有则编译为 [compiled] 规则。

### 第四步：移动到 failed/

```bash
mv ~/.tasks/projects/<name>/done/<task>.md ~/.tasks/projects/<name>/failed/<task>.md
```

### 第五步：输出确认

```
任务 #<id> 已标记为验收拒绝。
  原因: <rejected_reason>
  
运行 /task-redo <id> 可重新执行（agent 会针对拒绝原因改进）。
```

## 注意事项

- rejected 任务的旧分支保留（供 agent 重做时参考对比）
- /task-redo 处理 rejected 任务时，会在执行日志开头写入拒绝原因
- agent 重做时必须针对拒绝原因改进，不能重复同样的实现
