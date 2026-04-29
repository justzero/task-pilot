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

| 类型 | auto_execute | 执行路径 | 说明 |
|------|-------------|---------|------|
| bug-fix | true | 完整 TDD | 修 bug，相对安全 |
| self-iteration | true | 完整 TDD | 自我迭代，风险可控 |
| verification | true | 轻量（跳 git/TDD/三层验证） | 端到端验证 / 烟测 / log 巡检（任务 #36 引入） |
| feature | false | 完整 TDD | 功能开发，需确认 |
| experiment | false | 完整 TDD | 实验性质，需确认 |

## 任务生命周期

```
queue/ → active/ → done/
                → failed/ ←→ queue/ (via /task-redo)
```

- 目录即状态，mv 是原子操作
- active/ 同时最多一个文件
- 每个任务在独立 Git 分支上执行

## Persona 池位置（自任务 #1/#2/#8）

| 来源 | 路径 | 数量 | 来源仓库 |
|------|------|------|---------|
| 默认兜底人格 | `~/.claude/agents/task-pilot-default-executor.md` | 1 | task-pilot/personas/ (本仓库) |
| 专家 persona 池 | `~/.claude/agents/agency-*.md` | 180+ | https://github.com/msitarzewski/agency-agents (MIT) |

- 安装路径：所有 persona 通过 symlink 落到 `~/.claude/agents/`，由 `install.sh`（默认人格）+ 任务 #1 的引入流程（专家池）共同维护
- 任务文件 frontmatter `agent` 字段填写**文件名（不含 `.md` 后缀）**，如 `agent: "agency-engineering-frontend-developer"`
- 缺失补救：当 frontmatter 指定的 persona 不存在 → task-loop 5d-2 自动降级 + 派生 self-iteration "补充缺失的 persona"

## 任务 frontmatter Persona 字段（自任务 #3）

任务文件 frontmatter 在标准字段（id/title/type/priority/status/...）外，额外含 3 个 persona 相关字段，把"流程协议（frame）"和"执行人格（persona）"解耦：

| 字段 | 类型 | 缺省 | 语义 |
|------|------|------|------|
| `agent` | string | `""` | 主执行 persona 文件名（不含 .md）；留空 = 用 `fallback_agent` |
| `reviewers` | string[] | `[]` | 5e Phase 4 自审调用的 reviewer persona 列表 |
| `fallback_agent` | string | `"task-pilot-default-executor"` | persona 缺失时的兜底人格 |

**向后兼容**：旧任务文件没有这三个字段时按缺省值处理，不需要批量回填。详见 `docs/requirements-spec.md §4.3-1`。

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
