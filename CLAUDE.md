# Task Pilot — 项目上下文

> 跨项目开发任务调度系统，基于 Claude Code skill + /loop 机制。

## Skill 一览

| Skill | 触发词 | 类型 | 运行位置 | 说明 |
|-------|--------|------|---------|------|
| task-pilot | `/task-pilot` | Agent | 任意 | 安装入口 + 帮助 |
| task-register | `/task-register` | Agent | 项目内 | 注册项目到调度系统 |
| task-add | `/task-add` | Agent | 项目内 | 添加任务到当前项目 |
| task-publish | `/task-publish` | Agent | 总调度 | 向指定项目发布任务 |
| task-loop | `/task-loop` | Agent | 项目内 | 启动任务消费循环 |
| task-approve | `/task-approve <id>` | Agent | 项目内 | 审批待确认任务 |
| task-rollback | `/task-rollback <id>` | Agent | 项目内 | 回滚任务 |
| task-redo | `/task-redo <id>` | Agent | 项目内 | 重做失败的任务 |
| task-status | `/task-status` | Agent | 任意 | 查看任务状态 |
| task-daily | `/task-daily` | Agent | 总调度 | 生成日报 |

## 目录结构

```
~/.tasks/                          # 任务数据根目录
├── config.yaml                    # 全局配置
├── daily/                         # 日报
│   └── YYYY-MM-DD.md
└── projects/
    └── <project-name>/
        ├── project.yaml           # 项目元信息
        ├── queue/                 # 待执行任务
        ├── active/                # 执行中（最多 1 个）
        ├── done/                  # 已完成
        └── failed/                # 失败
```

## 任务类型与自动执行规则

| 类型 | auto_execute | 说明 |
|------|-------------|------|
| bug-fix | true | 修 bug，相对安全 |
| self-iteration | true | 自我迭代，风险可控 |
| feature | false | 功能开发，需确认 |
| experiment | false | 实验性质，需确认 |

## 任务生命周期

```
queue/ → active/ → done/
                → failed/ ←→ queue/ (via /task-redo)
```

- 目录即状态，mv 是原子操作
- active/ 同时最多一个文件
- 每个任务在独立 Git 分支上执行

## 两个角色

**总调度 Agent**：在 `~/.tasks/` 目录下运行 Claude Code
- `/task-publish` 发布任务
- `/task-daily` 生成日报
- `/task-status` 全局总览
- `/loop` 定时日报

**项目 Agent**：在各开发项目目录下运行 Claude Code
- `/task-loop` 消费执行任务
- `/task-add` 自助添加任务
- `/task-approve` 审批任务
- `/task-rollback` / `/task-redo` 回滚重做

## 开发约束

- 纯 Markdown + YAML 文件协议，零外部依赖
- 声明式优先，不引入脚本（除非精确计算需要）
- 所有文件操作在 `~/.tasks/` 下，不修改项目代码（除任务执行阶段）
- Git 分支命名：`task/<id>-<slug>`
