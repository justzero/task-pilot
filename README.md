# Task Pilot

Claude Code 跨项目自动化任务调度系统。发布任务后自动执行，边做边学，越用越懂你。

## 三个核心设计理念

1. **文件即协议，目录即状态** — 所有协调通过文件系统完成。任务文件在 queue/active/done/failed 目录间移动就是状态流转，`mv` 是原子操作。零依赖、可调试、随时 `ls ~/.tasks/` 看全局状态。

2. **执行中自我学习 + 知识分层沉淀** — 不是做完才总结，而是边做边记。发现项目约定、踩坑、用户偏好都立刻写入经验库。知识按稳定性分三层流动：反复验证的晋升为永久知识，临时的自然过期。越用越懂你。

3. **用户纠正是最强信号** — 每次用户纠正都自动记录到 corrections.md，分析标签聚合找系统性盲区，反事实推理评估影响。把"被动接受纠正"变成"主动发现自己的认知缺陷"。

## Frame × Persona 两层架构

task-pilot 把"**做什么 / 怎么走流程**"（frame）和"**谁来做 / 用什么风格做**"（persona）拆成正交两层。一个比喻：frame 是剧本结构，persona 是演员；同一份剧本，换演员风格变但情节节奏不变。

```
              ┌─────────────────────────────────┐
              │           Task                  │
              │  (queue → active → done)        │
              └────────────┬────────────────────┘
                           │
            ┌──────────────┴──────────────┐
            │                             │
            ▼                             ▼
   ┌──────────────────┐          ┌──────────────────┐
   │  frame（流程层）   │          │ persona（人格层）  │
   │  ─────────────   │          │ ──────────────   │
   │  skills/task-    │          │ ~/.claude/agents/ │
   │  loop/SKILL.md   │          │ ├─ task-pilot-   │
   │                  │          │ │   default-     │
   │  • FSM 状态机     │  ⊥(正交)  │ │   executor.md  │
   │  • TDD 五阶段     │          │ │  (兜底人格)     │
   │  • 5f-2 复盘门禁   │          │ ├─ agency-eng-  │
   │  • 派生三分类     │          │ │   frontend-    │
   │  • 阻塞 + 恢复     │          │ │   developer.md │
   │  • allowed-tools │          │ │  (180+ 专家)   │
   │                  │          │ └─ ...           │
   │ 所有任务共享 1 份 │          │ 每任务独立挑 1 个 │
   └────────┬─────────┘          └────────┬─────────┘
            │                             │
            └──────────┬──────────────────┘
                       │
                       ▼
                ┌──────────────────────┐
                │  task-loop 5d-2      │
                │  加载顺序:           │
                │  1. frame (前缀)     │
                │  2. 全局/项目知识     │
                │  3. persona          │
                │  4. 任务文件          │
                └──────────────────────┘
```

### Frame（流程层 — 由 `task-loop` SKILL.md 单点定义）

- 永远不变的"流程协议"：状态机、步骤顺序、工具约束、硬性门禁
- 全局共享一份，跨任务稳定 → 占据 prompt cache 前缀，命中率最高
- 详见 `skills/task-loop/SKILL.md`

### Persona（人格层 — 由 `~/.claude/agents/*.md` 提供）

- 描述"我是谁、我擅长什么、我的偏好与禁忌"，**不写步骤**
- 可逐任务切换：任务文件 frontmatter 设 `agent: <persona-name>` 即可
- 默认/兜底：`task-pilot-default-executor`（由 `install.sh` symlink）
- 专家池：通过 [agency-agents](https://github.com/msitarzewski/agency-agents) 引入 180+ 个 `agency-*` persona

### 加载顺序（cache 命中考量）

```
prompt 注入顺序（自上而下，稳定在前 / 可变在后）:
  1. frame                       ← 跨所有任务稳定（task-loop SKILL.md）
  2. ~/.tasks/global-learnings.md ← 跨项目稳定
  3. project.yaml.knowledge       ← 跨任务稳定
  4. CLAUDE.md（项目）             ← 跨任务稳定
  5. learnings.md（项目）          ← 慢变
  6. persona                      ← 任务级可变 ← 本节
  7. 任务文件正文                  ← 每任务必变
```

### 推荐与降级（智能 + 容错）

- **智能推荐**：`task-add` / `task-publish` 根据任务标题/描述按 `docs/persona-routing.md` 关键词路由表推荐主 persona（用户三选一：用推荐 / 换一个 / 用默认）
- **多视角自审**：5e Phase 4 可派生多个 reviewer 子 agent 互审（≤ 3 个；diff > 1000 行回退主 agent 自检）
- **三层降级**：`agent` 不存在 → `fallback_agent`；fallback 也不存在 → 内置默认风格（永远不阻塞主任务）
- **缺失自动补救**：缺失 persona 自动派生 self-iteration "补充缺失的 persona"

### 向后兼容

任务 #3 引入 `agent` / `reviewers` / `fallback_agent` 三件套字段；**旧任务文件无这些字段视为缺省值，不需要批量回填**。

## 快速开始

```bash
# 安装（两种方式）

# 方式 A：install.sh（推荐，symlink 即改即生效）
git clone <repo> && cd task-pilot && ./install.sh

# 方式 B：skill 命令
/task-pilot

# 注册项目 → 添加任务 → 启动自动执行
/task-register
/task-add
/task-loop
```

## 命令一览

| 命令 | 说明 | 运行位置 |
|------|------|---------|
| `/task-pilot` | 安装 + 帮助 | 任意 |
| `/task-register` | 注册当前项目（自动探测技术栈） | 项目内 |
| `/task-add` | 添加任务（含设计讨论 + 预判问题） | 项目内 |
| `/task-publish` | 向指定项目发布任务 | 任意 |
| `/task-loop` | 启动任务消费循环（TDD + 三层验证） | 项目内 |
| `/task-approve <id>` | 批准待确认/等待中的任务 | 项目内 |
| `/task-unblock <id>` | 回复阻塞任务的问题 | 项目内或总调度 |
| `/task-reject <id>` | 用户验收拒绝（记录原因，重做时针对性改进） | 项目内 |
| `/task-rollback <id>` | 回滚任务 | 项目内 |
| `/task-redo <id>` | 重做失败/拒绝的任务 | 项目内 |
| `/task-status` | 查看任务状态（7 种状态分组） | 任意 |
| `/task-daily` | 生成日报（晚报含智能分析 + 知识管理） | 总调度 |
| `/task-learn` | 从当前会话对话中提取经验 | 项目内 |
| `/task-audit` | 定期自审（六维审计 + 改进建议） | 总调度 |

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
  ├─→ 总调度 Claude Code ──→ /task-daily ──→ 晚报分析 ──→ 知识管理 + 派生改进
  │
  └─→ task-pilot 自身 ──→ /task-loop ──→ 自我迭代（改进自己的 skill）
```

**三个角色**：
- **总调度**：在 `~/.tasks/` 下运行，负责发布任务、生成日报、全局分析
- **项目 Agent**：在各项目目录下运行，负责消费执行任务
- **task-pilot 自身**：作为 git 仓库自我管理，skill 修改通过 symlink 即时生效

## 任务类型与创建流程

| 类型 | 创建时交互 | 自动 merge | 执行路径 | 说明 |
|------|----------|-----------|---------|------|
| `bug-fix` | 目标确认（一句话）+ 大 bugfix 建议升级为 feature | 是 | 完整 TDD | 修 bug |
| `self-iteration` | 目标确认（一句话） | 是 | 完整 TDD | 重构、基础设施 |
| `feature` | 2-3 个设计问题讨论 | 小改动自动，大改动留分支 | 完整 TDD | 功能开发 |
| `experiment` | 2-3 个设计问题讨论 | 永远留分支，多轮迭代 | 完整 TDD | 验证假设 |
| `verification` | 一句话目标确认（要看哪个 log / 跑哪个命令） | 不需要 merge（无 commit） | **轻量路径**（跳过 git/TDD/三层验证） | 端到端验证 / 烟测 / log 巡检 |

> verification 类专为"已实现功能的端到端验证"而设计——不写代码，只跑命令 + 看 log + 写日志关闭。预算 ~5-8 分钟而非完整路径的 ~25 分钟。详见 `skills/task-loop/SKILL.md` "5e_verification" 章节。

## 任务状态

```
queued ──→ active ──→ done (自动 merge 或留分支)
  │          │         │
  │          ├→ blocked (等 /task-unblock 回复)
  │          │
  │          └→ failed (可 /task-redo)
  │
  │       done ──→ rejected (用户 /task-reject，可 /task-redo 针对性改进)
  │
pending_approval ──→ queued (/task-approve 后)
waiting ──→ queued (外部条件就绪后 /task-approve)
```

| 状态 | 你需要做什么 |
|------|------------|
| queued | 不用管，loop 自动执行 |
| pending_approval | `/task-approve` 批准或忽略 |
| waiting | 条件就绪后 `/task-approve` 激活 |
| active | 不用管 |
| blocked | `/task-unblock` 回复问题 |
| done | 未 merge 的分支审查后 merge，不满意则 `/task-reject` |
| rejected | `/task-redo` 重做（agent 会针对拒绝原因改进） |
| failed | `/task-redo` 重试或忽略 |

## 执行流程（TDD + 三层验证）

```
Phase 1:   探索与规划
  ├── 探索项目结构、测试框架、相关代码
  ├── 无测试框架？→ 暂停当前任务，先派生高优先级测试环境任务
  ├── UI 任务？→ 分析项目 UI 风格，制定设计方案
  └── 制定 3-8 步执行计划

Phase 2:   先写测试（RED）
  └── 验收标准 → 测试用例 → 运行确认失败

Phase 3:   实现代码（GREEN）
  └── 逐步实现 → 每步跑测试 → 全量 PASS

Phase 4:   重构 + 静态验证
  └── 代码自审 → 构建 → 类型检查 → Lint

Phase 4.5: 三层验证（不可跳过）
  ├── 第一层：自动化测试（vitest/jest/playwright）
  ├── 第二层：启动应用功能验证（dev server + 日志/curl）
  └── 第三层：UI 视觉验证（Playwright 截图，仅当前两层无截图时）

Phase 5:   提交 + 自动 merge（按类型和规模决定）

5f-2:      强制复盘检查点（不可跳过）
  ├── 学到了什么？→ 写入 learnings.md 或记录"无新发现"
  ├── 有无派生任务？→ 创建或记录"无需派生"
  └── 能做得更好吗？→ 可选反思
```

## Daemon-aware 编辑保护（5c-3）

> 编辑被 macOS **launchd** 实时调度的脚本时，task-loop 在切分支前 `launchctl bootout` 暂停对应 daemon，做完任务再 `launchctl bootstrap` 恢复，避免 daemon 跑半成品代码触发 collateral damage。
>
> 事故来源：hermes/#19（2026-04-29）编辑 `feishu-pushback.py` 时 launchd 30s tick 跑半改完态，发出 15+ 条错误飞书消息。

- **触发**：任务 `## 上下文 → ### 相关文件` 中显式列出的路径，命中 `~/Library/LaunchAgents/*.plist`、`~/Library/LaunchDaemons/*.plist`、`/Library/LaunchAgents/*.plist`、`/Library/LaunchDaemons/*.plist` 中任意 plist 的 `ProgramArguments` / `WatchPaths`（用 `plutil` 解析，自动归一化 `~`/`$HOME`/绝对路径三种形态）
- **恢复路径**：5g.6（成功）/ 5h.5（失败）/ 僵尸超时 / multi-active 清理 — 4 处统一调用 5x reload-helper（try-finally 不变量）
- **失败处理**：bootout 失败 → fail-safe 终止任务并尽量回滚已 unload；reload 失败 → 执行日志 `[DAEMON-RELOAD-FAILED]` 标记，主人手动 bootstrap
- **范围**：v1 仅 macOS launchd 用户级 daemon；系统级 `/Library/LaunchDaemons/` 跳过并日志提醒（需 sudo）；cron / systemd / supervisor 留待后续 self-iteration

详细协议见 `skills/task-loop/SKILL.md` 5c-3 / 5x / 5g.6 / 5h.5 章节。

## Daemon 生命周期管理（事件驱动 + 闲时关停）

> task-pilot 的 processor（项目内长跑的 Claude Code session）默认按需启动、闲时自动回收，不强制 24×7 常驻。
>
> 三个脚本在 `scripts/`，由 `install.sh` 自动 `chmod +x`：

| 脚本 | 用途 | 用法 |
|------|------|------|
| `scripts/wake-processor.sh` | 幂等唤醒指定项目的 processor | `./scripts/wake-processor.sh <project>` |
| `scripts/watchdog.sh` | 扫描所有 processor，闲置 ≥ 30 min 且 queue/active 空 → 关停 | `./scripts/watchdog.sh`（建议 cron/launchd 每 5 min） |
| `scripts/kill-processor.sh` | 主人手动关停 | `./scripts/kill-processor.sh [<project>]`（不传参 → 关全部） |

### 行为约定

- **session 命名**：`tp-processor-<project-name>`，多项目互不阻塞（决策 #4）
- **节能**：用 `caffeinate -is` 包裹 — 系统活跃时不睡，闲时不耗电
- **幂等**：wake 脚本检查 `tmux has-session`，已运行 → 跳过
- **闲置阈值**：默认 30 分钟，可通过环境变量 `TP_IDLE_THRESHOLD_MIN=N` 覆盖
- **watchdog 永不误杀**：必须同时满足 (1) queue 空 (2) active 空 (3) done/failed 最新文件 mtime ≥ 阈值

### 调度集成（按需选一种）

第一版**不集成**调度，由用户选择 launchd 或 cron 接入：

**macOS launchd 示例**（推荐 macOS 用户）：

```xml
<!-- ~/Library/LaunchAgents/com.taskpilot.watchdog.plist -->
<plist version="1.0"><dict>
  <key>Label</key><string>com.taskpilot.watchdog</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>/Users/<you>/workplace/task-pilot/scripts/watchdog.sh</string>
  </array>
  <key>StartInterval</key><integer>300</integer> <!-- 5 min -->
  <key>StandardOutPath</key><string>/tmp/tp-watchdog.out</string>
  <key>StandardErrorPath</key><string>/tmp/tp-watchdog.err</string>
</dict></plist>
```

加载：`launchctl load ~/Library/LaunchAgents/com.taskpilot.watchdog.plist`

**Linux/macOS cron 示例**：

```cron
*/5 * * * * /Users/<you>/workplace/task-pilot/scripts/watchdog.sh >> ~/.tasks/watchdog.cron.log 2>&1
```

### 日志

`watchdog.sh` 写日志到 `~/.tasks/watchdog.log`（每次扫描追加，rotate 由后续派生任务实现）。

## 知识三层架构

```
Tier 1: 项目画像（永久事实）
  └── project.yaml → knowledge 字段
  └── 技术栈、框架、测试工具、UI 库、开发命令、项目约定
  └── 来源：注册时自动探测 + learnings.md 晋升（3+ 任务引用）

Tier 2: 全局经验（跨项目通用）
  └── ~/.tasks/global-learnings.md
  └── 用户编码偏好、对 Claude Code 的行为纠正、通用技术决策
  └── 来源：2+ 个项目出现相同经验 → 自动晋升

Tier 3: 项目战术经验（可能过期）
  └── ~/.tasks/projects/<name>/learnings.md
  └── 具体踩坑、模块职责、临时 workaround
  └── 30 天未引用 → 标记 stale → 引用代码不存在 → 删除
```

**知识生命周期**：
```
新发现 → Tier 3（learnings.md）
  ↓ 多次验证
晋升 Tier 1（project.yaml）或 Tier 2（global）→ 从 Tier 3 删除
  ↓ 长期未引用
过期检测 → 标记 stale → 清理
```

## 自动派生任务

执行中发现问题自动创建后续任务，分三类：

| 分类 | 判定条件 | 状态 | 示例 |
|------|---------|------|------|
| **auto** | 只影响新增代码/基础设施 | `queued`（直接执行） | 引入测试框架、补类型定义 |
| **pending** | 涉及修改已有业务逻辑 | `pending_approval`（等确认） | 发现已有 bug、重构已有模块 |
| **waiting** | 等待外部条件就绪 | `waiting`（等 approve） | 替换 mock 为真实接口 |

## 元反思系统

让 agent 不只是执行任务，还能主动发现系统性改进：

### 用户纠正模式分析
- `/task-reject` 和 `/task-unblock` 时自动记录到 `~/.tasks/corrections.md`
- 晚报分析标签聚合：同标签 2+ 次 = 系统性盲区 → 派生改进任务
- 反事实推理：评估"如果用户没提出，会怎样"

### 定期自审（/task-audit）
六维审计评分卡：

| 维度 | 对标什么 |
|------|---------|
| 需求工程 | 任务描述是否充分？blocked 率？ |
| 测试策略 | TDD 覆盖率？测试发现了多少 bug？ |
| 验证质量 | reject 率？UI 视觉验证完成率？ |
| 知识管理 | 重复阻塞率？经验在积累吗？ |
| 自动化程度 | 用户介入频率？自动 merge 率？ |
| 自我改进 | agent 自发现了多少改进？ |

### 晚报智能分析
- 跨项目经验分析 + 纠正模式分析
- 效率趋势（完成速度、阻塞率、派生率）
- 知识生命周期管理（晋升 + 过期清理）
- 自动派生改进任务（每次最多 3 个）

## 目录结构

```
~/.tasks/                          # 数据根目录
├── config.yaml                    # 全局配置
├── corrections.md                 # 用户纠正记录（元反思）
├── global-learnings.md            # Tier 2 全局经验
├── daily/                         # 日报
│   └── 2026-04-15.md
├── weekly-audit/                  # 周审计报告
│   └── 2026-W16.md
└── projects/
    └── my-project/
        ├── project.yaml           # 项目元信息 + knowledge（Tier 1）
        ├── learnings.md           # 项目经验（Tier 3）
        ├── queue/                 # 待执行
        ├── active/                # 执行中（最多 1 个）
        ├── done/                  # 已完成
        └── failed/                # 失败 + 拒绝

task-pilot/                        # 源码仓库（git 管理）
├── personas/                      # 默认执行人格（symlink 到 ~/.claude/agents/）
│   └── task-pilot-default-executor.md
├── skills/                        # 14 个 skill 源码（symlink 到 ~/.claude/skills/）
│   ├── task-pilot/
│   ├── task-register/
│   ├── task-add/
│   ├── task-publish/
│   ├── task-loop/
│   ├── task-approve/
│   ├── task-unblock/
│   ├── task-reject/
│   ├── task-rollback/
│   ├── task-redo/
│   ├── task-status/
│   ├── task-daily/
│   ├── task-learn/
│   └── task-audit/
├── install.sh                     # 安装脚本（symlink + 初始化）
├── docs/                          # 设计文档
├── CLAUDE.md
├── SOUL.md
└── README.md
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
depends_on: ["2"]           # 依赖的任务 ID
base_branch: "main"         # 从哪个分支拉任务分支
branch: "task/1-heartbeat"  # 执行时创建的分支
status: "queued"            # queued | active | blocked | done | failed
                            # | pending_approval | waiting | rejected
created_at: "2026-04-14T18:10:00+08:00"
started_at: ""
completed_at: ""
result: ""                  # success | failed | rolled-back | zombie-timeout | rejected
merged: false
agent: ""                              # 主执行 persona 名（~/.claude/agents/<agent>.md）；留空则用 fallback_agent
reviewers: []                          # 自审阶段调用的 reviewer persona 列表（如 [agency-engineering-code-reviewer]）
fallback_agent: "task-pilot-default-executor"  # persona 缺失时回退的兜底人格
---

## 描述
...

## 验收标准
- ...

## 上下文
### 技术栈 / 相关文件 / 项目约定 / 历史经验

## 设计决策（feature/experiment）
| # | 问题 | 决策 | 决定方 |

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
  └─ 完成的任务自动 merge（小改动）或留分支等你审查

晚上 9:00
  └─ 总调度自动生成晚报
  └─ 智能分析：跨项目经验 + 纠正模式 + 效率趋势
  └─ 知识管理：晋升稳定知识 + 清理过期知识
  └─ 自动派生改进任务

每周
  └─ /task-audit 六维自审 → 发现系统性改进 → 派生任务
```

## 安装

```bash
# 克隆仓库
git clone <repo> task-pilot
cd task-pilot

# 运行安装脚本（symlink + 初始化 ~/.tasks/ + 更新 CLAUDE.md）
./install.sh
```

## 配置

`~/.tasks/config.yaml`:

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
  evening_hour: 21
next_id: 1
```
