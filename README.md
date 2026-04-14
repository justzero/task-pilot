# Task Pilot

Claude Code 跨项目自动化任务调度系统。发布任务后自动执行，边做边学，越用越懂你。

## 核心理念

- **全自动执行**：所有任务自动开始，遇到问题才暂停问你
- **TDD 驱动**：先写测试再写代码，构建+类型检查+lint 全过才算完成
- **持续学习**：执行中发现的项目约定、踩坑经验、你的偏好自动记录，下次不再重复犯错
- **自我进化**：晚报自动分析效率趋势和共性问题，派生改进任务

## 快速开始

```bash
# 1. 安装（任意项目中执行一次）
/task-pilot

# 2. 注册项目（在项目目录中）
/task-register

# 3. 添加任务
/task-add                    # 项目内自助添加
/task-publish                # 从总调度发布到指定项目

# 4. 启动自动执行
/task-loop                   # 在项目目录中启动，持续轮询执行
```

## 命令一览

| 命令 | 说明 | 运行位置 |
|------|------|---------|
| `/task-pilot` | 安装 + 帮助 | 任意 |
| `/task-register` | 注册当前项目 | 项目内 |
| `/task-add` | 添加任务 | 项目内 |
| `/task-publish` | 向指定项目发布任务 | 任意 |
| `/task-loop` | 启动任务消费循环 | 项目内 |
| `/task-approve <id>` | 批准待确认/等待中的任务 | 项目内 |
| `/task-unblock <id>` | 回复阻塞任务的问题 | 项目内或总调度 |
| `/task-rollback <id>` | 回滚任务 | 项目内 |
| `/task-redo <id>` | 重做失败的任务 | 项目内 |
| `/task-status` | 查看任务状态 | 任意 |
| `/task-daily` | 生成日报 | 总调度 |

## 架构

```
你（发布任务）
  │
  ├─→ /task-publish ──→ ~/.tasks/projects/project-a/queue/
  │                      ~/.tasks/projects/project-b/queue/
  │
  ├─→ 项目 A 的 Claude Code ──→ /task-loop ──→ 自动执行 ──→ done/
  ├─→ 项目 B 的 Claude Code ──→ /task-loop ──→ 自动执行 ──→ done/
  │
  └─→ 总调度 Claude Code ──→ /task-daily ──→ 晚报分析 ──→ 派生改进任务
```

**两个角色**：
- **总调度**：在 `~/.tasks/` 下运行，负责发布任务、生成日报、全局分析
- **项目 Agent**：在各项目目录下运行，负责消费执行任务

## 任务类型

| 类型 | 说明 | 自动 merge |
|------|------|-----------|
| `bug-fix` | 修 bug | 是 |
| `self-iteration` | 重构、基础设施、技术债 | 是 |
| `feature` | 功能开发 | 小改动自动，大改动留分支 |
| `experiment` | 实验性质，验证假设 | 永远留分支，多轮迭代 |

## 任务状态

```
queued ──→ active ──→ done (自动 merge 或留分支)
              │
              ├──→ blocked (等你回复 /task-unblock)
              │
              └──→ failed (可 /task-redo 重做)

pending_approval ──→ queued (你 /task-approve 后)
waiting ──→ queued (外部条件就绪后 /task-approve)
```

| 状态 | 你需要做什么 |
|------|------------|
| queued | 不用管，loop 自动执行 |
| pending_approval | `/task-approve` 批准或忽略 |
| waiting | 条件就绪后 `/task-approve` 激活 |
| active | 不用管 |
| blocked | `/task-unblock` 回复问题 |
| done | 未 merge 的分支审查后决定是否 merge |
| failed | `/task-redo` 重试或忽略 |

## 执行流程（TDD）

每个任务按 5 个阶段执行：

```
Phase 1: 探索与规划
  读项目结构 → 读测试框架 → 读相关代码 → 读经验库 → 制定计划

Phase 2: 先写测试（RED）
  验收标准 → 测试用例 → 运行确认失败

Phase 3: 实现代码（GREEN）
  逐步实现 → 每步跑测试 → 全量 PASS

Phase 4: 重构与验证（REFACTOR）
  代码自审 → 构建 → 类型检查 → Lint

Phase 5: 提交 + 自动 merge（如适用）
```

## 学习机制

Task Pilot 有三层学习能力：

### 1. 实时学习（执行中）

执行任务时发现的项目约定、编码风格、踩坑经验**立即**写入 `~/.tasks/projects/<name>/learnings.md`。

```markdown
### [pattern] IPC 通信命名约定
- **来源**: 任务 #1
- **详情**: IPC 通道使用 `模块:操作` 格式，如 `heartbeat:update-info`
- **应用场景**: 新增 IPC 通道时遵循此命名格式
```

### 2. 任务创建时注入（预防阻塞）

`/task-add` 创建任务时自动：
- 检测技术栈、搜索相关文件
- 读取 learnings.md 中的历史经验
- 预判可能的问题并提前询问

### 3. 晚报全局分析（自我进化）

每天晚报自动：
- 跨项目分析 learnings.md，找共性模式
- 统计阻塞率和失败模式
- 派生改进任务（包括改进 task-pilot 自身）

## 自动派生任务

执行中发现问题会自动创建后续任务：

| 发现 | 派生任务 | 分类 |
|------|---------|------|
| 没有测试框架 | 引入测试框架 | auto（直接执行） |
| mock 需要后续替换 | 替换为真实接口 | waiting（等后端就绪） |
| 发现已有 bug | 修复 bug | pending（等你确认） |
| 技术债务 | 重构任务 | auto |

## 目录结构

```
~/.tasks/                          # 数据根目录
├── config.yaml                    # 全局配置（next_id、auto_execute_rules、日报时间）
├── daily/                         # 日报
│   └── 2026-04-14.md
└── projects/
    └── my-project/
        ├── project.yaml           # 项目元信息
        ├── learnings.md           # 项目经验库（自动积累）
        ├── queue/                 # 待执行
        ├── active/                # 执行中（最多 1 个）
        ├── done/                  # 已完成
        └── failed/                # 失败

~/.claude/skills/                  # Skill 文件
├── task-pilot/SKILL.md
├── task-register/SKILL.md
├── task-add/SKILL.md
├── task-publish/SKILL.md
├── task-loop/SKILL.md
├── task-approve/SKILL.md
├── task-unblock/SKILL.md
├── task-rollback/SKILL.md
├── task-redo/SKILL.md
├── task-status/SKILL.md
└── task-daily/SKILL.md
```

## 任务文件格式

```yaml
---
id: "1"
title: "实现心跳检测"
type: feature
priority: medium
auto_execute: false
source: "dispatch"          # dispatch | self | derived
base_branch: "main"        # 从哪个分支拉任务分支
branch: "task/1-heartbeat"  # 执行时创建的分支
status: "queued"            # queued | active | blocked | done | failed | pending_approval | waiting
created_at: "2026-04-14T18:10:00+08:00"
started_at: ""
completed_at: ""
result: ""                  # success | failed | rolled-back | zombie-timeout
---

## 描述
...

## 验收标准
- ...

## 上下文
### 技术栈 / 相关文件 / 项目约定 / 历史经验

## 预判问答
**Q1**: ... **A1**: ...

## 执行日志
[timestamp] ...
```

## 日常工作流

```
早上 9:00
  └─ 总调度自动生成早报 → 你看一眼今天的计划

上班时间
  └─ 各项目 /task-loop 自动执行任务
  └─ 遇到阻塞 → 飞书通知你 → 你固定时间批量 /task-unblock

晚上 9:00
  └─ 总调度自动生成晚报 + 智能分析
  └─ 自动派生改进任务
  └─ 你看一眼日报，审查未 merge 的分支
```

## 配置

`~/.tasks/config.yaml`:

```yaml
version: 1
auto_execute_rules:
  bug-fix: true
  self-iteration: true
  feature: false
  experiment: false
daily:
  morning_hour: 9
  evening_hour: 21
next_id: 1
```
