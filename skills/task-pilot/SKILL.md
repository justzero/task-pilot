---
name: task-pilot
description: 跨项目分布式任务调度系统 — 安装、初始化与帮助入口
version: 1.0.0
triggers:
  - /task-pilot
  - /任务调度
  - task-pilot
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
---

# Task Pilot — 安装与入口

> 跨项目分布式任务调度系统的主入口。首次运行自动安装，已安装则显示帮助。

## 执行流程

当用户触发 `/task-pilot` 时，按以下步骤执行：

### 第一步：检测安装状态

用 Bash 工具检查 `~/.tasks/` 目录是否存在：

```bash
test -d ~/.tasks && echo "INSTALLED" || echo "NOT_INSTALLED"
```

- 如果输出 `INSTALLED` → 跳到 **第四步（显示帮助）**
- 如果输出 `NOT_INSTALLED` → 继续 **第二步（安装）**

### 第二步：创建目录结构与配置

用 Bash 工具创建 `~/.tasks/` 目录结构：

```bash
mkdir -p ~/.tasks/daily ~/.tasks/projects
```

然后用 Bash 工具检查配置文件是否已存在：

```bash
test -f ~/.tasks/config.yaml && echo "EXISTS" || echo "NOT_EXISTS"
```

- 如果输出 `EXISTS` → 跳过 config.yaml 创建，直接继续
- 如果输出 `NOT_EXISTS` → 用 Write 工具创建配置文件 `~/.tasks/config.yaml`，内容如下：

```yaml
version: 1
auto_execute_rules:
  bug-fix: true
  self-iteration: true
  verification: true
  feature: false
  experiment: false
daily:
  morning_hour: 9
  noon_hour: 13
  evening_hour: 21
next_id: 1
```

安装完成后输出：

```
✅ ~/.tasks/ 目录结构已创建
   ├── config.yaml
   ├── daily/
   └── projects/
```

### 第三步：注册 CLAUDE.md 触发规则

读取 `~/.claude/CLAUDE.md`。检查文件中是否已包含 `# task-pilot` 标记行。

- **如果已包含** → 跳过，输出"触发规则已存在，跳过"
- **如果不包含** → 在文件末尾追加以下内容（用 Edit 工具）：

```markdown

# task-pilot
- **task-pilot** — 跨项目任务调度系统入口，安装与帮助。Trigger: `/task-pilot`
When the user types `/task-pilot`, invoke the Skill tool with `skill: "task-pilot"` before doing anything else.
- **task-register** — 将当前项目注册到调度系统。Trigger: `/task-register`
When the user types `/task-register`, invoke the Skill tool with `skill: "task-register"` before doing anything else.
- **task-add** — 在当前项目创建新任务。Trigger: `/task-add`
When the user types `/task-add`, invoke the Skill tool with `skill: "task-add"` before doing anything else.
- **task-publish** — 从总调度向指定项目发布任务。Trigger: `/task-publish`
When the user types `/task-publish`, invoke the Skill tool with `skill: "task-publish"` before doing anything else.
- **task-loop** — 启动项目内任务消费循环。Trigger: `/task-loop`
When the user types `/task-loop`, invoke the Skill tool with `skill: "task-loop"` before doing anything else.
- **task-approve** — 审批待确认任务。Trigger: `/task-approve`
When the user types `/task-approve`, invoke the Skill tool with `skill: "task-approve"` before doing anything else.
- **task-rollback** — 回滚已完成或失败的任务。Trigger: `/task-rollback`
When the user types `/task-rollback`, invoke the Skill tool with `skill: "task-rollback"` before doing anything else.
- **task-redo** — 将失败任务重新入队。Trigger: `/task-redo`
When the user types `/task-redo`, invoke the Skill tool with `skill: "task-redo"` before doing anything else.
- **task-status** — 查看全局或项目任务状态。Trigger: `/task-status`
When the user types `/task-status`, invoke the Skill tool with `skill: "task-status"` before doing anything else.
- **task-daily** — 生成每日任务日报。Trigger: `/task-daily`
When the user types `/task-daily`, invoke the Skill tool with `skill: "task-daily"` before doing anything else.
```

追加后输出：

```
✅ ~/.claude/CLAUDE.md 已更新，注册了 10 个 skill 触发规则
```

### 第四步：显示帮助

无论是首次安装还是已安装状态，最后都输出以下帮助信息：

```
╔══════════════════════════════════════════════════════╗
║              Task Pilot — 任务调度系统               ║
╠══════════════════════════════════════════════════════╣
║                                                      ║
║  📋 项目管理                                          ║
║    /task-register   将当前项目注册到调度系统           ║
║                                                      ║
║  ✏️  任务创建                                         ║
║    /task-add        在当前项目创建新任务               ║
║    /task-publish    从总调度向指定项目发布任务          ║
║                                                      ║
║  ▶️  任务执行                                         ║
║    /task-loop       启动项目内任务消费循环             ║
║    /task-approve    审批待确认任务                     ║
║                                                      ║
║  🔄 任务恢复                                          ║
║    /task-rollback   回滚已完成或失败的任务             ║
║    /task-redo       将失败任务重新入队                 ║
║                                                      ║
║  📊 监控与日报                                        ║
║    /task-status     查看全局或项目任务状态             ║
║    /task-daily      生成每日任务日报                   ║
║                                                      ║
║  ⚙️  系统                                             ║
║    /task-pilot      显示本帮助                        ║
║                                                      ║
╚══════════════════════════════════════════════════════╝

数据目录: ~/.tasks/
配置文件: ~/.tasks/config.yaml
```

## 幂等性保证

- **目录创建**：`mkdir -p` 天然幂等，目录已存在时不报错
- **config.yaml**：仅在文件不存在时写入，已存在则跳过
- **CLAUDE.md**：通过检查 `# task-pilot` 标记判断是否已注册，避免重复追加
- **帮助输出**：每次都显示，无副作用

## 任务类型与自动执行规则

| 任务类型 | auto_execute 默认值 | 说明 |
|----------|---------------------|------|
| bug-fix | true | Bug 修复，自动执行 |
| self-iteration | true | 自迭代优化，自动执行 |
| feature | false | 新功能，需人工确认 |
| experiment | false | 实验性任务，需人工确认 |

## 目录结构参考

```
~/.tasks/
├── config.yaml          # 全局配置
├── daily/               # 日报存放
│   └── 2026-04-14.md
└── projects/            # 各项目任务
    └── <project-name>/
        ├── project.yaml # 项目元信息
        ├── queue/       # 待执行任务
        ├── active/      # 正在执行
        ├── done/        # 已完成
        └── failed/      # 执行失败
```
