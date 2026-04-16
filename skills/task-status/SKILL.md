---
name: task-status
description: 显示任务状态概览 —— 支持全局模式和项目模式
version: 1.0.0
triggers:
  - /task-status
  - 任务状态
  - 查看任务
allowed-tools:
  - Read
  - Bash
  - Glob
  - Grep
---

# task-status

显示任务状态概览，自动检测当前工作目录决定运行模式。

## 模式检测逻辑

1. 获取当前工作目录 `$CWD`
2. 扫描 `~/.tasks/projects/*/project.yaml`，读取每个文件中的 `path` 字段
3. 如果 `$CWD` 匹配某个已注册项目的 `path`（精确匹配或子目录匹配）→ **项目模式**
4. 否则 → **全局模式**

```
CWD = 当前工作目录
for each ~/.tasks/projects/*/project.yaml:
  读取 path 字段
  if CWD == path 或 CWD 以 path/ 开头:
    → 项目模式（project = 该目录名）
    break
若未匹配 → 全局模式
```

---

## 项目模式（PROJECT）

### 数据读取

读取匹配项目目录下的四个状态子目录中的所有 `.yaml` / `.md` 任务文件：

```
~/.tasks/projects/<project>/queue/
~/.tasks/projects/<project>/active/
~/.tasks/projects/<project>/done/
~/.tasks/projects/<project>/failed/
```

对每个任务文件，解析 YAML frontmatter，提取字段：
- `id` — 任务 ID
- `title` — 任务标题
- `type` — 任务类型（feat / fix / refactor / chore 等）
- `priority` — 优先级（P0 / P1 / P2 / P3）
- `created_at` — 创建时间
- `started_at` — 开始时间（仅 active）
- `completed_at` — 完成时间（仅 done）
- `result` — 执行结果（仅 done）

### 输出格式

```
## 📊 项目任务状态：<project>

### 统计
| 状态 | 数量 |
|------|------|
| 队列 | N |
| 待审批 | N |
| 等待中 | N |
| 执行中 | N |
| 阻塞 | N |
| 已完成 | N |
| 失败 | N |
| **总计** | **N** |

### 队列中（Queue） — 即将自动执行
| ID | 标题 | 类型 | 优先级 | 依赖 | 来源 | 创建时间 |
|----|------|------|--------|------|------|----------|
| #1 | 实现用户登录 | feature | high | — | dispatch | 2026-04-10 |
| #3 | 引入 Vitest | self-iteration | high | #1,#2 | derived | 2026-04-14 |

> 依赖列显示 `depends_on` 中的任务 ID。如果依赖任务未完成，显示为红色标记 `#1(!)` 表示阻塞中。

### 待审批（Pending Approval） — 需要你决定是否执行
| ID | 标题 | 类型 | 来源 | 创建时间 |
|----|------|------|------|----------|
| #6 | 重构缓存模块 | self-iteration | derived | 2026-04-13 |

> 运行 `/task-approve <id>` 批准执行

### 等待中（Waiting） — 等待外部条件就绪
| ID | 标题 | 等待条件 | 关联任务 | 创建时间 |
|----|------|---------|---------|----------|
| #4 | 替换心跳 mock | 后端心跳接口开发完成 | #1 | 2026-04-14 |

> 条件就绪后运行 `/task-approve <id>` 激活

### 执行中（Active）
| ID | 标题 | 类型 | 开始时间 | 已耗时 |
|----|------|------|----------|--------|
| #2 | 修复缓存失效 | bug-fix | 2026-04-13 14:00 | 1h 30m |

### 阻塞（Blocked） — 执行中遇到问题，等待你回复
| ID | 标题 | 阻塞原因 | 阻塞时间 |
|----|------|---------|---------|
| #7 | 新增导出功能 | 导出格式未确定 | 2026-04-14 15:00 |

> 运行 `/task-unblock <id>` 回复问题

### 已完成（Done）
| ID | 标题 | 类型 | 完成时间 | 结果 |
|----|------|------|----------|------|
| #3 | 添加日志模块 | feature | 2026-04-12 | success |

### 失败（Failed）
| ID | 标题 | 类型 | 完成时间 | 结果 |
|----|------|------|----------|------|
| #5 | 数据迁移 | self-iteration | 2026-04-11 | failed |
```

> 如果某个状态分组下没有任务，显示 `（无）` 并跳过表格。

### 健康指标（仅有异常时显示）

扫描完所有任务后，检查以下健康条件。任一命中 → 输出 `⚠ 健康提醒` 区块：

| 检查项 | 条件 | 提示 |
|--------|------|------|
| 长期阻塞 | active/ 中有任务 blocked 超过 24h | `⚠ 任务 #<id> 已阻塞 <N>h，请检查并 /task-unblock` |
| 陈旧队列 | queue/ 中有任务创建超过 72h 未执行 | `⚠ 任务 #<id> 在队列中已 <N>天，检查是否被依赖阻塞` |
| 失败未处理 | failed/ 中有任务 result=failed 且无 rolled-back 标记 | `⚠ <N> 个失败任务未处理，建议 /task-redo 或 /task-rollback` |

无异常时不输出此区块（不显示"一切正常"——无噪声原则）。

---

## 全局模式（GLOBAL）

### 数据读取

扫描 `~/.tasks/projects/` 下所有项目目录，对每个项目分别统计四个状态子目录中的任务文件数量。

### 输出格式

```
## 📊 全局任务状态概览

| 项目 | 队列 | 执行中 | 完成 | 失败 | 总计 |
|------|------|--------|------|------|------|
| project-a | 3 | 1 | 5 | 0 | 9 |
| project-b | 1 | 0 | 2 | 1 | 4 |
| **合计** | **4** | **1** | **7** | **1** | **13** |
```

### 全局活跃任务

如果存在任何执行中的任务，额外输出：

```
### 全局执行中任务
| 项目 | ID | 标题 | 类型 | 开始时间 | 已耗时 |
|------|-----|------|------|----------|--------|
| project-a | task-002 | 修复缓存失效 | fix | 2026-04-13 14:00 | 1天2小时 |
```

> 如果没有活跃任务，显示 `当前无执行中的任务。`

---

## 执行步骤

1. **检测模式**
   - 用 `Glob` 查找 `~/.tasks/projects/*/project.yaml`
   - 用 `Read` 读取每个 `project.yaml`，提取 `path` 字段
   - 与当前工作目录比较，确定模式

2. **收集数据**
   - 项目模式：用 `Glob` 查找目标项目的 `queue/*.md`、`active/*.md`、`done/*.md`、`failed/*.md`
   - 全局模式：对每个项目执行上述操作
   - 用 `Read` 读取每个任务文件的 YAML frontmatter

3. **计算派生字段**
   - 已耗时：用 `Bash` 执行日期计算（macOS 兼容）：`python3 -c "from datetime import datetime; print(int((datetime.now()-datetime.fromisoformat('$started_at'.replace('Z','+00:00'))).total_seconds()))"`
   - 格式化为 `Xd Xh Xm`

4. **输出结果**
   - 按上述格式渲染 Markdown 表格
   - 直接输出到对话中，不写入文件
