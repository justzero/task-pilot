# Persona Routing Rules

> 把任务标题/描述里的关键词映射到合适的执行 persona。task-add / task-publish 在创建任务时按这张表做"智能推荐"，task-loop 5d-2 在跨 type 派生任务时也参考这张表。
>
> **维护方式**：发现新关键词 / 新 persona 时直接编辑下方表格，无需改任何 SKILL.md。

## 路由原理

1. **关键词匹配**：把"任务标题 + 任务描述"拼成一个字符串，按下表从上到下扫描，**第一条命中**的规则胜出
2. **优先级**：表中**靠前的规则优先级高**（例如"安全 + 认证"会先匹配 security-engineer，而不是更通用的 senior-developer）
3. **降级**：所有规则都没命中 → 推荐 `task-pilot-default-executor`
4. **用户始终可覆盖**：推荐只是建议，task-add / task-publish 始终给用户三个选项：用推荐 / 换一个 / 用默认（default-executor）

## 路由规则表

> **排序原则**：更具体的语义/领域意图在前，通用关键词在后。例如"docker"应优先于"优化"，"用户体验"应优先于"页面"。

| # | 关键词（任一匹配，逗号分隔） | 推荐 persona | 简介（一句话） |
|---|---|---|---|
| 1 | `安全, 认证, 加密, token, vulnerability, 漏洞, OWASP, CSRF, XSS, SQL 注入` | `agency-engineering-security-engineer` | 安全工程师：威胁建模、漏洞修复、认证授权 |
| 2 | `部署, CI/CD, docker, kubernetes, helm, github actions, 发布流水线, compose, 容器` | `agency-engineering-devops-automator` | DevOps 自动化：CI/CD、容器化、IaC |
| 3 | `事故, 故障, 告警, oncall, incident, 回滚` | `agency-engineering-incident-response-commander` | 事故指挥：oncall、回滚、根因分析 |
| 4 | `SRE, 可观测性, prometheus, grafana, 日志, tracing` | `agency-engineering-sre` | SRE：可观测性、SLO、容量规划 |
| 5 | `飞书, lark, 飞书 webhook, 飞书机器人` | `agency-engineering-feishu-integration-developer` | 飞书集成开发：webhook、bot、open API |
| 6 | `微信小程序, mini program, wxapp` | `agency-engineering-wechat-mini-program-developer` | 微信小程序开发 |
| 7 | `移动端, iOS, Android, swift, kotlin, react native, flutter` | `agency-engineering-mobile-app-builder` | 移动端构建：iOS/Android/跨端 |
| 8 | `嵌入式, 单片机, esp32, stm32, 固件, firmware, RTOS` | `agency-engineering-embedded-firmware-engineer` | 嵌入式固件：MCU、RTOS、外设驱动 |
| 9 | `Solidity, 智能合约, EVM, web3` | `agency-engineering-solidity-smart-contract-engineer` | 智能合约工程师 |
| 10 | `AI, LLM, prompt, 大模型, embedding, RAG, agent 框架` | `agency-engineering-ai-engineer` | AI 工程师：LLM 集成、RAG、prompt 工程 |
| 11 | `数据工程, ETL, 数仓, spark, airflow, dbt` | `agency-engineering-data-engineer` | 数据工程师：管道、湖仓、批流 |
| 12 | `数据库, schema, 索引, sql, migration, 迁移` | `agency-engineering-database-optimizer` | 数据库优化师：schema 设计、慢查询、索引策略 |
| 13 | `API 测试, 接口测试, REST 测试, GraphQL 测试` | `agency-testing-api-tester` | API 测试专家：契约测试、Postman/Newman/Pact |
| 14 | `e2e, playwright, vitest, jest, pytest, 覆盖率, coverage, TDD` | `agency-testing-test-results-analyzer` | 测试分析师：测试覆盖、E2E 测试、结果分析 |
| 15 | `测试` | `agency-testing-test-results-analyzer` | （泛"测试"兜底，置后避免抢占更具体的测试规则） |
| 16 | `用户体验, UX, 信息架构, 可用性, 用户旅程` | `agency-design-ux-architect` | UX 架构师：信息架构、流程设计、可用性 |
| 17 | `视觉设计, 设计系统, 图标, 排版, 配色, 主题色` | `agency-design-ui-designer` | UI 设计师：视觉系统、组件设计、配色 |
| 18 | `用户反馈, 调研, 访谈, 满意度` | `agency-product-feedback-synthesizer` | 反馈综合：调研提炼、满意度趋势 |
| 19 | `产品, 需求, PRD, 功能规划, 用户故事` | `agency-product-manager` | 产品经理：需求分析、规划、优先级 |
| 20 | `代码审查, code review, PR review` | `agency-engineering-code-reviewer` | 代码审查员：风格、安全、可维护性 |
| 21 | `git, branch, rebase, merge, conflict` | `agency-engineering-git-workflow-master` | Git 工作流：分支策略、冲突解决 |
| 22 | `重构, 清理, 技术债, dead code, 规范化` | `agency-engineering-minimal-change-engineer` | 最小改动工程师：保守重构、降低连带风险 |
| 23 | `文档, README, 注释, javadoc, jsdoc, TSDoc` | `agency-engineering-technical-writer` | 技术作家：API 文档、教程、变更说明 |
| 24 | `性能, 优化, benchmark, 压测, 慢查询, 内存泄漏` | `agency-testing-performance-benchmarker` | 性能基准师：profiling、火焰图、benchmark 设计 |
| 25 | `API, 接口, REST, GraphQL, RPC, 微服务` | `agency-engineering-backend-architect` | 后端架构师：API 设计、领域建模、服务拆分 |
| 26 | `组件, 页面, UI, 弹框, modal, 按钮, 表单, css, tailwind, react, vue, 前端` | `agency-engineering-frontend-developer` | 前端开发：组件、状态管理、UI 实现 |
| _fallback_ | （以上均未命中） | `task-pilot-default-executor` | 默认执行人格（中文优先、TDD 导向、积极派生） |

## 关键词匹配伪代码

```python
import re

def recommend_persona(title: str, description: str) -> str:
    text = (title + " " + description).lower()
    for rule in RULES:                          # 按表中顺序遍历
        for kw in rule.keywords:
            kw_lower = kw.lower().strip()
            if is_ascii_short(kw_lower):
                # ASCII 短 token (如 "ai", "rag", "ux", "css") 必须用词边界
                # 避免 "rag" 误命中 "coverage" 中的 "rag" 这种问题
                if re.search(rf"\b{re.escape(kw_lower)}\b", text):
                    return rule.persona
            else:
                # 中文 / 长 ASCII (如 "数据库", "playwright") 用子串匹配
                if kw_lower in text:
                    return rule.persona
    return "task-pilot-default-executor"

def is_ascii_short(s: str) -> bool:
    """ASCII 字母数字组成且 ≤4 字符 → 走词边界（避免短 token 误命中）"""
    return s.isascii() and len(s) <= 4 and all(c.isalnum() for c in s)
```

**实现要点**：
- **中文关键词**：直接子串匹配（中文每字独立，"按钮"匹配"按钮组"是符合直觉的）
- **ASCII 短 token (≤4 字符)**：词边界匹配 (`\b<kw>\b`)，避免 "rag" 误中 "coverage"、"ai" 误中 "main"、"css" 误中 "discuss" 等
- **长英文 token**（playwright、kubernetes 等 >4 字符）：子串匹配即可，碰撞概率低
- 全部统一 lowercase 比较
- 任务文件 frontmatter 已有 `agent` 非空时**跳过推荐**，尊重用户显式选择

## reviewers 推荐（5e Phase 4 多 reviewer 自审，由任务 #6 实现）

reviewer 选择基于任务 type，附加于主 agent 之外：

| 任务 type | 默认 reviewers |
|---|---|
| feature | `[agency-engineering-code-reviewer, agency-testing-test-results-analyzer]` |
| bug-fix | `[agency-engineering-code-reviewer]` |
| self-iteration | `[]`（多数情况 default-executor 自审够了） |
| experiment | `[agency-testing-reality-checker]`（实验结论需现实校验） |
| verification | `[]`（无 diff 可 review，验证类轻量路径，自任务 #36） |

**reviewers 由 task-add / task-publish 在创建任务时**询问用户、或按 type 缺省自动填入；可被用户跳过为 `[]`。具体加载与执行由任务 #6 实现。

### verification type 的主 agent 推荐（自任务 #36）

verification 类的主 agent 推荐顺序：
1. `agency-testing-test-results-analyzer`（专做"读 log / 解读测试结果 / 派生修复任务"）
2. `agency-testing-reality-checker`（同样擅长"对照预期校验真实输出"）
3. `task-pilot-default-executor`（默认兜底）

task-publish 的"第四步 c2 选择 persona"在用户选 type=verification 时，应在三选一里把上面 1/2/3 提供给用户选；用户选"全部交给 agent" → 默认 default-executor。

## 最常用 Persona 速查表（Top-15）

> 创建任务时主人快速选 `agent` 字段的参考。按"使用频率预期"排列，配一句话职责。

| # | persona | 一句话用途 |
|---|---------|----------|
| 1 | `task-pilot-default-executor` | 默认兜底 — 中文优先 / TDD 导向 / 边做边记 / 积极派生 |
| 2 | `agency-engineering-frontend-developer` | 组件 / 页面 / UI / 状态管理 / React/Vue/Svelte |
| 3 | `agency-engineering-backend-architect` | API / 接口 / 微服务 / 领域建模 |
| 4 | `agency-engineering-database-optimizer` | schema / 索引 / sql / migration / 慢查询 |
| 5 | `agency-engineering-security-engineer` | 认证 / 加密 / OWASP / 漏洞修复 |
| 6 | `agency-engineering-devops-automator` | CI/CD / docker / kubernetes / 发布流水线 |
| 7 | `agency-engineering-incident-response-commander` | 事故 / oncall / 回滚 / 根因分析 |
| 8 | `agency-engineering-sre` | 可观测性 / SLO / prometheus / grafana |
| 9 | `agency-engineering-mobile-app-builder` | iOS / Android / Swift / Kotlin / RN / Flutter |
| 10 | `agency-engineering-ai-engineer` | LLM / RAG / prompt / embedding |
| 11 | `agency-engineering-minimal-change-engineer` | 重构 / 清理 / 技术债 / 风险最小 |
| 12 | `agency-engineering-code-reviewer` | code review / PR review（也常作 reviewers 候选） |
| 13 | `agency-testing-test-results-analyzer` | 测试覆盖 / E2E / 结果分析（reviewers 首选） |
| 14 | `agency-testing-performance-benchmarker` | benchmark / profiling / 压测 |
| 15 | `agency-design-ux-architect` | 用户体验 / 信息架构 / 流程设计 |

> 完整池见 `~/.claude/agents/agency-*.md` 共 180+ 个；推荐规则按上方"路由规则表"匹配，速查表是给主人手动选的捷径。

## 扩展规则

- **新关键词**：直接编辑表格，关键词放对应 persona 行的 keywords 字段（保持表中位置 = 优先级）
- **新 persona**：先在 `~/.claude/agents/` 安装好（或派生自 agency-agents），再补一行规则
- **派生 persona-routing 改进**：发现某个推荐总是不准 → task-loop 派生 self-iteration 任务"调整 persona 路由规则 X"，在 PR 中给出统计证据
