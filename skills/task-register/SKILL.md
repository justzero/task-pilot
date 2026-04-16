---
name: task-register
description: 将当前开发项目注册到 task-pilot 调度系统
version: 1.0.0
triggers:
  - /task-register
  - 注册项目
  - register project
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
  - AskUserQuestion
---

# task-register

将当前开发项目注册到 task-pilot 调度系统（REQ-B01）。

## 执行步骤

### 前置检查：验证调度系统已初始化

1. 检查 `~/.tasks/config.yaml` 是否存在。
2. 如果不存在，**立即停止**并告知用户：

   > 请先运行 `/task-pilot` 初始化调度系统。

### 第一步：检测项目名称

1. 尝试从 git remote origin URL 中提取仓库名：
   ```bash
   git remote get-url origin 2>/dev/null
   ```
   - 如果成功，从 URL 中提取仓库名（去掉 `.git` 后缀和路径前缀）
   - 例如：`git@github.com:aceg/my-project.git` → `my-project`
   - 例如：`https://github.com/aceg/my-project.git` → `my-project`
2. 如果 git remote 不存在，回退到当前目录名：
   ```bash
   basename "$(pwd)"
   ```

### 第二步：检测默认分支

1. 尝试获取远程默认分支：
   ```bash
   git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's|refs/remotes/origin/||'
   ```
2. 如果失败，回退为 `main`

### 第三步：检查是否已注册

1. 检查 `~/.tasks/projects/<name>/project.yaml` 是否已存在
2. 如果已存在：
   - 读取并展示当前注册信息（名称、路径、描述、注册时间、默认分支）
   - 使用 `AskUserQuestion` 询问用户是否要更新注册信息
   - 如果用户选择不更新，结束流程
   - 如果用户选择更新，继续后续步骤

### 第四步：确认项目信息

使用 `AskUserQuestion` 向用户展示检测到的信息并请求确认或修改：

```
检测到以下项目信息：

- 项目名称：<name>
- 项目路径：<absolute_path>
- 默认分支：<default_branch>

请确认或修改以上信息，并提供项目描述（一句话即可）。
```

用户可以修改项目名称、描述，或直接确认。

### 第五步：创建目录结构

```bash
mkdir -p ~/.tasks/projects/<name>/queue
mkdir -p ~/.tasks/projects/<name>/active
mkdir -p ~/.tasks/projects/<name>/done
mkdir -p ~/.tasks/projects/<name>/failed
```

### 第六步：生成 project.yaml

使用 `Write` 工具创建 `~/.tasks/projects/<name>/project.yaml`，内容格式：

```yaml
name: <项目名称>
path: <项目绝对路径>
description: <用户提供的描述>
registered_at: <ISO-8601 时间戳>
default_branch: <默认分支>
knowledge:
  tech_stack: {}
  conventions: []
  dev_setup: {}
```

- `registered_at` 使用当前时间，格式为 ISO-8601（带时区）
- `path` 必须是绝对路径
- `knowledge` 初始为空结构，task-loop 执行任务时会自动填充

### 第六步 b：自动探测项目知识（Tier 1 初始化）

注册时自动探测并填充 `knowledge` 字段：

1. **tech_stack**：检测项目文件自动推断
   - `package.json` → 提取 dependencies 中的框架（react/vue/electron 等）
   - `tsconfig.json` → language: TypeScript
   - `vitest.config.*` / `jest.config.*` → test_framework
   - `playwright.config.*` → e2e_framework
   - `go.mod` → language: Go
   - `pyproject.toml` → language: Python

2. **dev_setup**：从 package.json scripts 提取
   - `scripts.dev` → dev 命令
   - `scripts.build` → build 命令
   - `scripts.test` → test 命令

3. **conventions**：初始填充从 git log 探测的项目约定；task-loop 执行任务时继续从 learnings.md 晋升填充

   **3a. Commit 风格探测（register 时一次性执行）**：
   
   ```bash
   git log --format="%s" -n 50 2>/dev/null
   ```
   
   - 命令失败（非 git 仓库 / 无 commits）→ 跳过此步，conventions 保持 `[]`
   - 成功：分析返回的最多 50 条 subject，判定风格：
     
     | 条件 | 判定 |
     |------|------|
     | ≥70% 匹配 `^(feat|fix|chore|refactor|test|docs|perf|ci|build|style)(\(.*\))?:` | `commit_style: "conventional"`，提取实际出现过的 types |
     | ≥70% 有冒号分隔但不是标准 type（如 `backend: ...` `wip: ...`） | `commit_style: "colon-prefixed-custom"`，记录出现的前缀 |
     | 其他（混杂 / 自由文本） | `commit_style: "freeform"` |
     
   - commit 数量 **< 5** → 样本不足，`commit_style: "insufficient-data"`（不输出 types）
   - 写入 conventions：`[{ rule: "commit_style", value: "<风格>", types: [...] }]`
   
   **3b. 版本锚点探测**（如存在）：
   - `.nvmrc` 存在 → `node_version: <file content>`
   - `package.json` 含 `engines.node` → `node_version: <字段值>`
   - `.python-version` / `pyproject.toml:[tool.poetry.dependencies].python` → `python_version: <值>`
   - `go.mod` 首行 `go X.Y` → `go_version: X.Y`
   - 都不存在 → 跳过，不记录空值

### 第七步：输出注册结果

向用户展示注册成功的摘要：

```
✅ 项目已注册到 task-pilot

  名称：<name>
  路径：<path>
  描述：<description>
  分支：<default_branch>
  目录：~/.tasks/projects/<name>/

子目录：
  queue/   — 待执行任务
  active/  — 执行中任务
  done/    — 已完成任务
  failed/  — 失败任务
```

## 注意事项

- 项目名称只允许包含字母、数字、连字符（`-`）和下划线（`_`）
- 如果用户提供的名称包含非法字符，自动替换为连字符并提示用户确认
- 所有路径使用绝对路径，不使用 `~` 缩写（`project.yaml` 中的 `path` 字段）
- 目录结构中 `~/.tasks/` 展开为用户 home 目录的绝对路径
