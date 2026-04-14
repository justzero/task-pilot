# Task Pilot — Claude Code 任务调度 Agent 设计文档

> 日期: 2026-04-14
> 状态: Draft
> 版本: 1.0

## 1. 概述

Task Pilot 是一个基于 Claude Code skill 体系的分布式任务调度系统。它将 Claude Code 变成你的开发小助理，能够在多个项目间自动消费和执行开发任务，并每天早晚汇总日报。

### 核心目标

- 跨项目的异步任务调度与执行
- 纯文件协议，零外部依赖
- 基于 Git 分支的任务隔离、回滚、重做
- 分级自主：安全任务全自动，高风险任务需确认

### 不做什么（第一版）

- 生活任务、学习任务（预留扩展口，不实现）
- 外部系统集成（飞书、GitHub Issues 等）
- 多人协作

## 2. 架构

### 2.1 两个角色

```
总调度 Agent (在 ~/.tasks/ 目录下运行 Claude Code)
  ├── /task-publish   → 发布任务到各项目
  ├── /task-daily     → 汇总所有项目生成日报
  ├── /task-status    → 全局总览
  └── /loop           → 定时检查，早晚生成日报

项目 Agent (在各开发项目目录下运行 Claude Code)
  ├── /task-register  → 首次注册
  ├── /task-add       → 自助添加任务
  ├── /task-loop      → 消费并执行任务
  ├── /task-rollback  → 回滚
  ├── /task-redo      → 重做
  └── /task-approve   → 确认执行待审批任务
```

### 2.2 数据流

```
总调度 /task-publish ──写入──→ ~/.tasks/projects/<name>/queue/<task>.md
                                         │
项目 /task-loop ──读取──→ queue/ ──mv──→ active/ ──执行──→ done/ 或 failed/
                                         │
总调度 /task-daily ──扫描所有 projects──→ daily/2026-04-14.md
```

### 2.3 协调机制

- **共享文件系统**：`~/.tasks/` 作为所有 agent 的共享状态
- **目录即状态**：任务文件在 queue/ → active/ → done/failed/ 间移动即为状态流转
- **并发控制**：`active/` 同一时间最多一个文件，`mv` 在同一文件系统上是原子操作
- **僵死检测**：active/ 中任务 started_at 超过 2 小时，自动判定为僵死，移到 failed/

## 3. 目录结构

### 3.1 `~/.tasks/` 全局数据目录

```
~/.tasks/
├── config.yaml                     # 全局配置
├── daily/                          # 日报
│   ├── 2026-04-14.md
│   └── 2026-04-15.md
└── projects/
    ├── my-app/
    │   ├── project.yaml            # 项目元信息
    │   ├── queue/                  # 待执行
    │   ├── active/                 # 执行中（最多 1 个）
    │   ├── done/                   # 已完成
    │   └── failed/                 # 失败
    └── aceg-wiki/
        ├── project.yaml
        ├── queue/
        ├── active/
        ├── done/
        └── failed/
```

### 3.2 `~/.claude/skills/task-pilot/` Skill 目录

```
~/.claude/skills/task-pilot/
├── SKILL.md              # 主 skill（安装 + 帮助路由）
├── task-register.md      # /task-register skill
├── task-add.md           # /task-add skill
├── task-loop.md          # /task-loop skill
├── task-publish.md       # /task-publish skill
├── task-daily.md         # /task-daily skill
├── task-status.md        # /task-status skill
├── task-rollback.md      # /task-rollback skill
├── task-redo.md          # /task-redo skill
└── task-approve.md       # /task-approve skill
```

## 4. 配置文件格式

### 4.1 config.yaml

```yaml
version: 1

# 任务类型的自动执行规则
auto_execute_rules:
  bug-fix: true
  self-iteration: true
  feature: false
  experiment: false

# 日报配置
daily:
  morning_hour: 9
  evening_hour: 21

# 任务 ID 全局自增计数器
next_id: 1
```

### 4.2 project.yaml

```yaml
name: my-app
path: /Users/aceg/workplace/my-app
description: "电商后台管理系统"
registered_at: 2026-04-14T10:00:00
default_branch: main
```

## 5. 任务文件格式

每个任务是一个 Markdown 文件，文件名格式：`<id>-<slug>.md`

```markdown
---
id: "001"
title: "修复登录页面 token 过期不刷新的问题"
type: bug-fix                # experiment | feature | bug-fix | self-iteration
priority: high               # high | medium | low
auto_execute: true           # 根据 type + config 自动推断，可手动覆盖
source: dispatch             # dispatch（总调度发布）| self（项目内自助）
branch: task/001-fix-login   # 执行时自动填入
status: queued               # queued | active | done | failed
created_at: 2026-04-14T09:00:00
started_at:
completed_at:
result:                      # success | failed | rolled-back
---

## 描述
用户登录后 token 过期，页面没有自动刷新 token，导致 API 请求 401。

## 验收标准
- token 过期前 5 分钟自动刷新
- 刷新失败时跳转登录页

## 执行日志
<!-- loop 执行时自动追加 -->
```

### 自动执行规则

| type | auto_execute 默认值 | 理由 |
|------|-------------------|------|
| `bug-fix` | `true` | 修 bug 相对安全 |
| `self-iteration` | `true` | 自我迭代风险可控 |
| `feature` | `false` | 功能开发影响较大，需确认 |
| `experiment` | `false` | 实验性质，结果不确定 |

## 6. 任务生命周期

### 6.1 状态流转

```
                  ┌── /task-redo ──┐
                  │                │
queue/ ──→ active/ ──→ done/      │
  │          │                     │
  │          └──→ failed/ ────────┘
  │
  └── auto_execute=false 的任务：
      loop 发现后暂不移动，终端提示，等待 /task-approve
```

### 6.2 Git 分支策略

| 事件 | Git 操作 |
|------|---------|
| 任务开始 | `git checkout -b task/<id>-<slug>` from default_branch |
| 任务完成 | 留在分支上，标记 done，等用户决定是否 merge |
| 任务回滚（未 merge） | `git checkout default_branch && git branch -D task/<id>-<slug>` |
| 任务回滚（已 merge） | `git revert <merge-commit>` |
| 任务重做 | 删除旧分支，重新从 default_branch 创建 |

## 7. Loop 机制

### 7.1 项目 Loop (`/task-loop`)

每次 tick 执行：

```
1. 检查 active/ 是否有文件
   ├── 有 → 检查 started_at 是否超过 2 小时
   │   ├── 超过 → 判定僵死，mv → failed/，继续步骤 2
   │   └── 未超过 → 跳过本轮
   └── 无 → 继续

2. 扫描 queue/ 所有任务文件，按 priority 排序（high > medium > low）
   ├── 无任务 → 报告空闲，跳过
   └── 有任务 → 取最高优先级的第一个

3. 检查 auto_execute
   ├── true → 进入步骤 4
   └── false → 终端输出提示，跳过本轮

4. 执行任务
   a. mv queue/<task>.md → active/<task>.md
   b. 更新 frontmatter: status=active, started_at=now
   c. git checkout -b task/<id>-<slug> from default_branch
   d. 读取任务描述和验收标准，开始执行
   e. 执行完成后追加执行日志
   f. 结果处理:
      ├── 成功 → mv active/ → done/, status=done, result=success, completed_at=now
      └── 失败 → mv active/ → failed/, status=failed, result=failed, completed_at=now
   g. git checkout default_branch

5. 返回，等待下一次 tick
```

### 7.2 Loop 间隔策略

| 场景 | 间隔 | 理由 |
|------|------|------|
| 刚完成一个任务 | 60s | 快速检查下一个 |
| 队列为空 | 270s | 节省 prompt cache（5 分钟 TTL 内） |
| 提示了需确认的任务 | 270s | 等用户操作 |

### 7.3 总调度 Loop

总调度 agent 在 `~/.tasks/` 目录下跑 loop：

```
每次 tick:
  1. 获取当前时间
  2. 检查是否到了日报时间（morning_hour / evening_hour）
     ├── 到了且今天该时段未生成 → 扫描所有 projects，生成日报
     └── 没到或已生成 → 跳过
  3. 长间隔等待 (1200s ~ 20min)
```

### 7.4 错误处理

执行过程中出错：

1. 捕获错误信息，写入任务文件「执行日志」
2. `git checkout -- .` 或 `git stash` 清理未完成修改
3. `git checkout default_branch` 回到主分支
4. `mv active/ → failed/`
5. 保留任务分支（方便排查）

## 8. Skill 详细流程

### 8.1 `/task-pilot` — 安装 + 帮助

```
1. 检查 ~/.tasks/ 是否存在
   ├── 存在 → 跳过创建，显示帮助
   └── 不存在 → 创建：
       ~/.tasks/config.yaml (默认配置)
       ~/.tasks/daily/
       ~/.tasks/projects/

2. 检查 ~/.claude/CLAUDE.md 中是否已有 task-pilot 配置
   ├── 有 → 跳过
   └── 无 → 追加 skill 触发规则

3. 创建/更新 skill 文件到 ~/.claude/skills/task-pilot/

4. 输出安装成功 + 快速上手指南
```

### 8.2 `/task-register` — 注册项目

```
1. 读取当前目录 git remote / 目录名 → 推断项目名
2. 让用户确认或修改项目名和描述
3. 创建 ~/.tasks/projects/<name>/
4. 创建 project.yaml
5. 创建 queue/ active/ done/ failed/
6. 输出注册成功提示
```

### 8.3 `/task-add` — 添加任务

```
1. 确定目标项目（当前项目 或 指定项目名）
2. 读取 config.yaml 中 next_id，自增
3. 收集任务信息：title, type, priority, description, 验收标准
4. 根据 type 推断 auto_execute
5. 生成任务文件写入 queue/
6. 更新 config.yaml next_id
```

### 8.4 `/task-publish` — 总调度发布任务

```
1. 列出已注册项目，让用户选择目标项目
2. 收集任务信息（同 /task-add）
3. source 设为 dispatch
4. 写入目标项目的 queue/
```

### 8.5 `/task-status` — 状态查看

```
1. 判断运行位置
   ├── ~/.tasks/ 目录 → 全局模式，扫描所有项目
   └── 项目目录 → 项目模式，只看当前项目

2. 统计各状态任务数量
3. 输出摘要表格
```

### 8.6 `/task-rollback <id>` — 回滚任务

```
1. 在 done/ 或 failed/ 中找到任务文件
2. 检查任务分支是否存在
3. 确认工作区干净
4. 检查分支是否已 merge
   ├── 未 merge → git branch -D task/<id>-<slug>
   └── 已 merge → git revert <merge-commit>
5. 更新任务: result=rolled-back, rolled_back_at=now
```

### 8.7 `/task-redo <id>` — 重做任务

```
1. 在 failed/ 中找到任务文件
2. 重置 frontmatter（清空 started_at, completed_at, result, branch）
3. 追加重做记录到执行日志
4. 删除旧分支（如存在）
5. mv failed/ → queue/
```

### 8.8 `/task-approve <id>` — 审批任务

```
1. 在 queue/ 中找到任务文件
2. 将 auto_execute 改为 true
3. 下次 loop tick 自动拉取执行
```

## 9. 日报格式

```markdown
# 日报 2026-04-14

## 概览
- 总任务: 8 | 完成: 3 | 进行中: 1 | 队列中: 2 | 失败: 2

## 各项目进展

### my-app
- [x] #003 修复登录 token 刷新 (bug-fix) — 12:30 完成
- [x] #005 优化数据库查询 (self-iteration) — 15:20 完成
- [ ] #007 新增导出 PDF 功能 (feature) — 队列中，待确认

### aceg-wiki
- [x] #004 修复搜索索引 (bug-fix) — 14:00 完成
- [!] #006 实验 RAG 检索优化 (experiment) — 失败，见日志

## 明日计划
- my-app: #007 待确认后执行
- aceg-wiki: #006 待重做或关闭
```

## 10. 扩展预留

以下能力在第一版不实现，但设计上预留扩展口：

- **生活/学习任务**：`config.yaml` 中可增加非代码类 task type，`projects/` 下可注册非 git 目录
- **外部导入**：可增加 `/task-import` skill 从 GitHub Issues / 飞书任务同步
- **多人协作**：`~/.tasks/` 可改为 git 仓库 push 到远程
- **通知集成**：日报可扩展为推送到飞书/Slack
