# Task Pilot Agent 需求规格书

| 项目 | 值 |
|------|-----|
| 客户名称 | task-pilot（自用） |
| 业务领域 | 开发者工具 / 任务调度 |
| 主要语言 | 中文 |
| Agent 用途 | Claude Code 跨项目任务调度助理 |
| 原始需求来源 | brainstorming 对话 + 设计文档 |
| 版本 | 1.0.0 |
| 创建日期 | 2026-04-14 |
| 最后更新 | 2026-04-14 |

## 1. 项目背景

开发者同时维护多个项目时，任务散落在脑海和各种 TODO 文件中，缺乏统一调度。Claude Code 已有 skill 和 /loop 机制，但没有跨项目的任务分发和自动执行能力。

Task Pilot 利用 `~/.tasks/` 作为共享文件系统，通过一组 Claude Code skill 实现：总调度 agent 发布任务和汇总日报，各项目 agent 各自 loop 消费和执行任务。

## 2. 目标与范围

### 2.1 项目目标
- Goal-1: 跨项目任务调度 — 统一分发和追踪多个项目的开发任务
- Goal-2: 异步自动执行 — 项目内 Claude Code 自动拉取并执行安全任务
- Goal-3: 每日同步与日报 — 早晚自动汇总生成结构化日报
- Goal-4: 任务安全性 — Git 分支隔离 + 回滚 + 重做
- Goal-5: 分级自主 — 按任务类型决定自动执行或需人工确认

### 2.2 范围
- **包含**: 任务创建、分发、执行、回滚、重做、日报生成、状态查看、项目注册
- **不包含**: 生活/学习任务、外部系统集成（飞书/GitHub Issues）、多人协作、通知推送

## 3. 用户角色（Persona）

| 角色 | 描述 | 主要场景 |
|------|------|----------|
| 开发者（自用） | 同时维护多个项目的独立开发者 | 发布任务、查看状态、审批任务、回滚/重做 |
| 项目 Agent | 在各项目目录下运行的 Claude Code 会话 | 消费 queue/ 中的任务并自动执行 |
| 总调度 Agent | 在 ~/.tasks/ 下运行的 Claude Code 会话 | 发布任务到各项目、生成日报、全局状态概览 |

## 4. 功能需求

### 4.1 模块 A: 安装与配置

#### REQ-A01: 一键安装
- **优先级**: P0
- **描述**: 用户在任意项目中执行 `/task-pilot`，自动创建 `~/.tasks/` 目录结构和 `~/.claude/skills/task-pilot/` 下的所有 skill 文件，并在 `~/.claude/CLAUDE.md` 中注册触发规则
- **用户故事**: 作为开发者，我希望一条命令完成安装，以便快速开始使用
- **输入**: `/task-pilot` 命令
- **期望输出**: `~/.tasks/` 目录 + config.yaml + skill 文件 + CLAUDE.md 更新
- **交互方式**: 一次性命令
- **对应目标**: Goal-1
- **实现类型**: Agent
- **验收标准**:
  - [ ] ~/.tasks/ 目录创建成功，含 config.yaml 和 daily/ 和 projects/ 子目录
  - [ ] ~/.claude/skills/task-pilot/ 下包含所有 skill 文件
  - [ ] ~/.claude/CLAUDE.md 中包含所有 skill 触发规则
  - [ ] 重复执行不会重复创建（幂等）

### 4.2 模块 B: 项目管理

#### REQ-B01: 项目注册
- **优先级**: P0
- **描述**: 在项目目录下执行 `/task-register`，将当前项目注册到 `~/.tasks/projects/<name>/`，创建 project.yaml 和 queue/active/done/failed/ 子目录
- **用户故事**: 作为开发者，我希望快速将项目纳入调度系统
- **输入**: 当前项目目录（自动检测 git remote / 目录名）
- **期望输出**: ~/.tasks/projects/<name>/ 完整目录结构 + project.yaml
- **交互方式**: 命令 + 确认（项目名和描述）
- **对应目标**: Goal-1
- **实现类型**: Agent
- **验收标准**:
  - [ ] 自动推断项目名（git repo name 优先）
  - [ ] 用户可确认或修改项目名和描述
  - [ ] project.yaml 包含 name, path, description, registered_at, default_branch
  - [ ] queue/active/done/failed/ 子目录创建成功

### 4.3 模块 C: 任务创建与发布

#### REQ-C01: 项目内自助添加任务
- **优先级**: P0
- **描述**: 在项目目录下执行 `/task-add`，创建新任务到当前项目的 `queue/`
- **用户故事**: 作为开发者，我在开发过程中发现 bug 或改进点，希望随手记录一个任务
- **输入**: title, type (experiment/feature/bug-fix/self-iteration), priority (high/medium/low), description, 验收标准；可选 persona 字段（agent / reviewers / fallback_agent，见 §4.3-1）
- **期望输出**: `~/.tasks/projects/<name>/queue/<id>-<slug>.md` 任务文件
- **交互方式**: 命令 + 交互式填写
- **对应目标**: Goal-1, Goal-2
- **实现类型**: Agent
- **验收标准**:
  - [ ] 全局 ID 自增（config.yaml next_id）
  - [ ] 根据 type 自动推断 auto_execute（bug-fix/self-iteration=true, feature/experiment=false）
  - [ ] 任务文件包含完整 YAML frontmatter + 描述 + 验收标准
  - [ ] source 字段设为 "self"
  - [ ] frontmatter 包含 persona 字段三件套（agent / reviewers / fallback_agent），缺省值见 §4.3-1

#### REQ-C02: 总调度发布任务
- **优先级**: P0
- **描述**: 在 ~/.tasks/ 下执行 `/task-publish`，向指定项目发布任务
- **用户故事**: 作为开发者，我希望在总调度视角向某个项目分配任务
- **输入**: 目标项目名 + 任务信息（同 REQ-C01，包含 persona 字段三件套）
- **期望输出**: 目标项目 queue/ 下的任务文件，source 设为 "dispatch"
- **交互方式**: 命令 + 选择目标项目 + 交互式填写
- **对应目标**: Goal-1
- **实现类型**: Agent
- **验收标准**:
  - [ ] 列出所有已注册项目供选择
  - [ ] source 字段设为 "dispatch"
  - [ ] 其余行为与 REQ-C01 一致（含 persona 字段三件套）

#### §4.3-1: 任务 frontmatter Persona Schema 扩展（自任务 #3）

REQ-C01 / REQ-C02 创建的任务文件 frontmatter 在原有字段基础上增加 3 个 persona 相关字段，用于把 task-loop 的"流程协议（frame）"和"执行人格（persona）"解耦：

| 字段 | 类型 | 缺省值 | 语义 |
|------|------|--------|------|
| `agent` | string | `""` | 主执行 persona 文件名（不含 `.md`），对应 `~/.claude/agents/<agent>.md`。留空等价于使用 `fallback_agent` |
| `reviewers` | string[] | `[]` | 5e Phase 4 自审时调用的 reviewer persona 列表。例如 `[agency-engineering-code-reviewer, agency-testing-test-engineer]`。具体加载逻辑见 REQ-D01 / 任务 #6 |
| `fallback_agent` | string | `"task-pilot-default-executor"` | persona 缺失或加载失败时的兜底人格（永远应该可用，由 task-pilot 仓库 `personas/` 提供） |

**向后兼容性**：缺这三个字段的旧任务文件视为 `agent=""` / `reviewers=[]` / `fallback_agent="task-pilot-default-executor"`，task-loop 加载时容错处理，**不需要批量回填已有任务文件**。

**字段由谁消费**：
- task-add / task-publish 写入字段（本任务）
- task-loop 5d-2 读取并加载 persona 上下文（任务 #5）
- task-loop 5e Phase 4 多 reviewer 自审（任务 #6）
- task-audit / task-daily 统计 persona 命中率与质量维度（任务 #7）

### 4.4 模块 D: 任务执行

#### REQ-D01: 项目 Loop 消费任务
- **优先级**: P0
- **描述**: 在项目目录下执行 `/task-loop`，启动 /loop 轮询 queue/ 并按优先级执行任务
- **用户故事**: 作为开发者，我启动 loop 后可以去做其他事，Claude Code 自动消费任务
- **输入**: /task-loop 命令
- **期望输出**: 持续轮询，自动执行 auto_execute=true 的任务，提示 auto_execute=false 的任务
- **交互方式**: /loop 持续运行
- **对应目标**: Goal-2, Goal-5
- **实现类型**: Agent
- **验收标准**:
  - [ ] 每次 tick 检查 active/ 是否有文件（有则跳过）
  - [ ] 按 priority 排序取最高优先级任务
  - [ ] auto_execute=true 的任务自动执行
  - [ ] auto_execute=false 的任务仅在终端提示，不执行
  - [ ] 执行前 mv queue/ → active/，更新 frontmatter
  - [ ] 执行前创建 git 分支 task/<id>-<slug>
  - [ ] 执行完成后 mv active/ → done/ 或 failed/
  - [ ] 执行后回到 default_branch
  - [ ] 僵死检测：active/ 中 started_at 超 2 小时自动移到 failed/
  - [ ] 间隔策略：刚完成任务 60s，队列空/需确认 270s

#### REQ-D02: 审批待确认任务
- **优先级**: P1
- **描述**: 执行 `/task-approve <id>`，将 queue/ 中待确认任务的 auto_execute 改为 true
- **用户故事**: 作为开发者，loop 提示有待确认任务后，我审批确认让它执行
- **输入**: 任务 ID
- **期望输出**: 任务文件 auto_execute 字段更新为 true
- **交互方式**: 命令
- **对应目标**: Goal-5
- **实现类型**: Agent
- **验收标准**:
  - [ ] 在 queue/ 中找到任务并更新 auto_execute
  - [ ] 下次 loop tick 自动拉取执行

### 4.5 模块 E: 任务恢复

#### REQ-E01: 回滚任务
- **优先级**: P1
- **描述**: 执行 `/task-rollback <id>`，回滚已完成或失败的任务
- **用户故事**: 作为开发者，我发现某个任务结果不理想，希望回滚
- **输入**: 任务 ID
- **期望输出**: 任务分支被删除（未 merge）或 revert（已 merge），任务标记 rolled-back
- **交互方式**: 命令
- **对应目标**: Goal-4
- **实现类型**: Agent
- **验收标准**:
  - [ ] 在 done/ 或 failed/ 中找到任务
  - [ ] 检查工作区干净
  - [ ] 未 merge 的分支：git branch -D
  - [ ] 已 merge 的分支：git revert
  - [ ] 更新任务：result=rolled-back, rolled_back_at=now

#### REQ-E02: 重做任务
- **优先级**: P1
- **描述**: 执行 `/task-redo <id>`，将失败的任务重新放入队列
- **用户故事**: 作为开发者，修复了环境问题后希望重新执行失败的任务
- **输入**: 任务 ID
- **期望输出**: 任务从 failed/ 移回 queue/，旧分支被清理
- **交互方式**: 命令
- **对应目标**: Goal-4
- **实现类型**: Agent
- **验收标准**:
  - [ ] 在 failed/ 中找到任务
  - [ ] 重置 frontmatter（清空 started_at, completed_at, result, branch）
  - [ ] 追加重做记录到执行日志
  - [ ] 删除旧分支（如存在）
  - [ ] mv failed/ → queue/

### 4.6 模块 F: 监控与日报

#### REQ-F01: 状态查看
- **优先级**: P1
- **描述**: 执行 `/task-status`，查看全局或当前项目的任务状态
- **用户故事**: 作为开发者，我想快速了解任务情况
- **输入**: /task-status 命令（自动判断全局还是项目模式）
- **期望输出**: 各状态任务数量的摘要表格
- **交互方式**: 命令
- **对应目标**: Goal-3
- **实现类型**: Agent
- **验收标准**:
  - [ ] 在 ~/.tasks/ 下运行 → 全局模式，扫描所有项目
  - [ ] 在项目目录下运行 → 项目模式，只看当前项目
  - [ ] 输出 queued/active/done/failed 各状态统计

#### REQ-F02: 日报生成
- **优先级**: P0
- **描述**: 执行 `/task-daily` 或由总调度 loop 在早晚自动触发，汇总生成当天日报
- **用户故事**: 作为开发者，我每天早晚要看一份各项目进展汇总
- **输入**: 自动或手动触发
- **期望输出**: `~/.tasks/daily/YYYY-MM-DD.md` 日报文件
- **交互方式**: 命令或 loop 自动
- **对应目标**: Goal-3
- **实现类型**: Agent
- **验收标准**:
  - [ ] 扫描所有 projects 下的 queue/active/done/failed
  - [ ] 生成概览统计 + 各项目进展 + 明日计划
  - [ ] 总调度 loop 在 morning_hour 和 evening_hour 自动触发
  - [ ] 同一时段不重复生成

### 4.7 模块 G: Persona 集成（自任务 #8）

> Persona 集成完整设计请参见 `docs/persona-routing.md` 与 `personas/task-pilot-default-executor.md`。本节列出顶层需求。

#### REQ-G01: 持久人格库
- **优先级**: P0
- **描述**: task-pilot 内置一个默认执行人格 + 通过 install.sh symlink 引入第三方 agency-agents 专家 persona 池到 `~/.claude/agents/`
- **用户故事**: 作为开发者，我希望 task-pilot 有一个"默认执行 agent"兜底，并能按任务领域挑专家 agent（前端/后端/安全/测试 等）
- **输入**: agency-agents 仓库（克隆到 `~/workplace/agency-agents/`）+ task-pilot/personas/*.md
- **期望输出**: `~/.claude/agents/` 下含 `task-pilot-default-executor.md` (1) + `agency-*.md` (180+) 共 181+ 个 persona 文件
- **交互方式**: 一次性安装（`./install.sh`）+ 后续可选周期同步（任务 #9）
- **对应目标**: Goal-2（自动化）+ Goal-5（边做边学）
- **实现类型**: Shell 脚本 + symlink
- **验收标准**:
  - [ ] `~/.claude/agents/task-pilot-default-executor.md` 由 task-pilot/personas/ symlink 提供
  - [ ] `~/.claude/agents/agency-*.md` 由 ~/workplace/agency-agents/ 各 domain 子目录 symlink 提供（≥ 100 个）
  - [ ] persona 文件保留原始 frontmatter（name / description / color / emoji / vibe）
  - [ ] persona 不带工具约束 — `tools` / `allowed-tools` 字段被 task-loop 忽略

#### REQ-G02: 多视角自审（reviewer 多 agent）
- **优先级**: P1
- **描述**: 任务执行 Phase 4 自审阶段，可派生多个 reviewer persona 子 agent 做多视角 code review，结果汇总后由主 agent 决定修复
- **用户故事**: 作为开发者，希望 review 不止一个角度（如同时用 security-engineer 看安全 + test-engineer 看测试），让 review 更全面
- **输入**: 任务 frontmatter 的 `reviewers` 字段（string[]）+ Phase 5 的 git diff
- **期望输出**: 任务执行日志末尾的 reviewer 反馈区，按 [CRITICAL]/[HIGH]/[MEDIUM]/[LOW] 分级
- **交互方式**: task-loop 5e Phase 4 第 9 步自动派生
- **对应目标**: Goal-2（自动化）+ Goal-5（自我改进）
- **实现类型**: Skill（Task / Agent 子 agent）
- **验收标准**:
  - [ ] reviewers 为空 → 走主 agent 自检（保留原行为）
  - [ ] reviewers 非空 → 每个 reviewer 派生独立子 agent（**不修改代码**）
  - [ ] CRITICAL / HIGH 必须修复后才能进入 Phase 4.5 三层验证
  - [ ] reviewer 缺失 → 跳过 + 派生补救任务（沿用 5d-2 降级策略）
  - [ ] reviewer 数量 ≤ 3 软性建议；diff > 1000 行回退主 agent 自检

## 5. 非功能需求

| 项目 | 要求 |
|------|------|
| 依赖 | 零外部依赖，纯 Claude Code skill + 文件系统 |
| 数据格式 | Markdown + YAML frontmatter |
| 并发控制 | active/ 目录同时最多 1 个文件，mv 原子操作 |
| 幂等性 | 安装、注册等操作重复执行不产生副作用 |
| 僵死检测 | active/ 中 started_at 超 2 小时自动移到 failed/ |

## 6. 知识库需求

| 编号 | 名称 | 数据来源 | 格式 | 备注 |
|------|------|----------|------|------|
| 无 | — | — | — | 本项目不需要外部知识库 |

## 7. 集成需求

无。第一版不集成外部系统。

## 8. 约束与假设

### 约束
- 纯 Claude Code skill 实现，不引入 Python/Node.js 脚本（除非精确计算需要）
- 所有状态存储在 ~/.tasks/ 下的文件中
- 任务执行依赖目标项目是 Git 仓库

### 假设
- 用户在同一台机器上运行所有 Claude Code 会话
- 文件系统 mv 操作在同一分区上是原子的
- Claude Code /loop 机制稳定可用

## 9. 原始需求附录

> 完整设计文档见 `docs/intake/2026-04-14-task-pilot-design.md`

## 规格自审记录（Step 1.5）

- **自审日期**: 2026-04-14
- **占位符扫描**: ✅ 0 个
- **内部一致性**: ✅ 无矛盾
- **范围检查**: ✅ 合理（10 个功能需求，单一业务域）
- **歧义检查**: ✅ 无歧义（所有功能需求已在设计文档中明确定义）

**未解决问题**: 无
