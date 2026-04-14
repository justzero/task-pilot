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
