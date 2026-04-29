---
name: task-loop
description: 项目级任务消费循环 — 周期性轮询队列、执行任务、管理生命周期
version: 1.0.0
triggers:
  - /task-loop
  - 任务循环
  - 开始执行任务
  - task loop
  - start task loop
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
  - ScheduleWakeup
---

# task-loop — 项目级任务消费循环

> 这是 task-pilot 系统最核心的 skill。在项目目录内启动后，通过 ScheduleWakeup
> 周期性轮询任务队列，自动（或提示审批后）执行任务，并管理任务从 queue → active → done/failed 的完整生命周期。

## 前置条件

1. `~/.tasks/` 目录已初始化（通过 `/task-pilot` 完成）。
2. 当前项目已注册（通过 `/task-register` 完成）。

如果任一条件不满足，立即停止并告知用户运行相应命令。

## 核心概念

- **一次 tick**：每次被 ScheduleWakeup 唤醒后执行的完整检查-执行流程。
- **循环机制**：每次 tick 结束时，通过 ScheduleWakeup 调度下一次 `/task-loop` 唤醒，实现持续轮询。
- **原子性**：任务文件在目录间的移动使用 Bash `mv` 命令，保证原子性。

## 执行流程（每次 tick）

### 第一步：识别当前项目

1. 获取当前工作目录（cwd）。
2. 扫描 `~/.tasks/projects/` 下所有子目录，读取每个项目的 `project.yaml`，找到 `path` 字段与 cwd 匹配的项目。
3. 如果未找到匹配的项目，**停止**并告知用户：

   > 当前目录未注册为 task-pilot 项目。请先运行 `/task-register`。

4. 记录项目名称 `<name>` 和 `default_branch`。

### 第二步：检查 active/ 目录

用 Bash 工具检查 `~/.tasks/projects/<name>/active/` 是否有文件：

```bash
ls ~/.tasks/projects/<name>/active/*.md 2>/dev/null
```

如果 active/ 中存在 **多于一个** 文件，这是异常状态。读取每个文件的 `started_at`，保留 `started_at` 最早的那个文件，将其余文件全部移至 `failed/`，更新其 frontmatter `status: "failed"`、`result: "zombie-timeout"`、`completed_at: "<当前 ISO 8601 时间戳>"`，并在每个被移除文件的执行日志中记录：`[<时间戳>] active/ 存在多个任务文件（异常），仅保留 started_at 最早的任务，本任务移至 failed/`。**对每个被移到 failed/ 的文件，按 5x reload-helper 流程恢复其 `## 已暂停的 daemon`（try-finally 不变量）**。处理完毕后，继续以保留的那个文件进入情况 A 的逻辑。

#### 情况 A：active/ 有文件

读取该任务文件的 frontmatter，检查 `started_at` 字段：

0. 如果 `started_at` 为空或无法解析为有效时间戳，视为僵尸任务（可能由崩溃的 session 遗留）。直接将该文件从 `active/` 移至 `failed/`，更新 frontmatter `status: "failed"`、`result: "zombie-timeout"`、`completed_at: "<当前 ISO 8601 时间戳>"`，并在执行日志中记录：`[<时间戳>] started_at 为空或无法解析，判定为崩溃遗留僵尸任务，移至 failed/`。**按 5x reload-helper 流程恢复 `## 已暂停的 daemon`（try-finally 不变量）**。然后继续执行后续步骤（检查队列）。
1. 计算 `started_at` 距离当前时间的差值。
2. 如果 **超过 2 小时**（僵尸任务）：
   - 用 Bash `mv` 将该文件从 `active/` 移至 `failed/`：
     ```bash
     mv ~/.tasks/projects/<name>/active/<task>.md ~/.tasks/projects/<name>/failed/<task>.md
     ```
   - 用 Edit 工具更新 frontmatter：
     - `status: "failed"`
     - `result: "zombie-timeout"`
     - `completed_at: "<当前 ISO 8601 时间戳>"`
   - 在文件的 `## 执行日志` 部分追加一行：
     ```
     [<时间戳>] 任务超时（started_at 距今超过 2 小时），标记为僵尸任务并移至 failed/
     ```
   - **僵尸恢复 daemon（try-finally 不变量）**：按 5x reload-helper 流程处理本任务文件的 `## 已暂停的 daemon` 章节。reload_results 摘要追加到执行日志。
   - 输出提示后继续执行后续步骤（检查队列）。
3. 如果 **未超过 2 小时**（任务正在正常执行）：
   - 输出：`任务 <id> 正在执行中，跳过本次 tick。`
   - 跳到 **第六步（调度下一次 tick）**，使用 270 秒间隔。

#### 情况 B：active/ 为空

继续 **第三步**。

### 第三步：扫描 queue/ 并排序

1. 列出 `~/.tasks/projects/<name>/queue/` 下所有 `.md` 文件。
2. 如果没有任务文件：
   - 输出：`队列为空，暂无待执行任务。`
   - 跳到 **第六步（调度下一次 tick）**，使用 270 秒间隔。
3. 如果有任务文件：
   - 读取每个文件的 frontmatter，提取 `priority` 字段。
   - 按优先级排序：`high` > `medium` > `low`。
   - 同优先级按文件名中的 id（数字前缀）升序排列（先到先执行）。
   - 选择排序后的第一个任务作为本次执行目标。

### 第四步：检查阻塞状态

读取目标任务文件的 `status` 字段：

- **`status: "blocked"`** → 该任务之前执行时遇到阻塞，等待用户回复。检查是否有用户回复：
  1. 读取任务文件中 `## 用户回复` 部分
  2. 如果有新的回复内容（`blocked_at` 之后的回复）→ 清除 blocked 状态，将任务视为"继续执行"，进入 **第五步**
  3. 如果没有回复 → 跳到 **第六步**（270 秒间隔）
- **`status: "queued"`** → 进入 **第四步 b（依赖检查）**
- **`status: "pending_approval"`** → 跳过，检查队列中下一个任务
- **`status: "waiting"`** → 跳过，检查队列中下一个任务

> 注意：不再区分 auto_execute。**所有 queued 任务都自动执行**。

### 第四步 b：依赖检查

读取任务文件的 `depends_on` 字段：

- **`depends_on` 为空数组 `[]` 或字段不存在** → 无依赖，直接进入 **第五步**
- **`depends_on` 非空** → 逐个检查依赖任务状态：

  对每个依赖 ID，在当前项目的 queue/active/done/failed/ 中查找对应任务文件（`<dep_id>-*.md`）：

  | 依赖任务状态 | 处理 |
  |------------|------|
  | 在 `done/` 且 `merged: true` | 依赖已满足（代码已在主分支），继续检查下一个 |
  | 在 `done/` 但未 merge | 依赖已完成但代码在分支上，记录需要在任务分支上 merge 依赖分支 |
  | 在 `queue/` 或 `active/` | 依赖未完成 → **跳过当前任务**，检查队列中下一个 |
  | 在 `failed/` | 依赖失败 → 当前任务标记 `blocked`，`blocked_reason: "依赖任务 #<dep_id> 失败"` |
  | 找不到 | 警告日志，视为已满足（可能是很早之前完成并归档的任务） |

  **全部依赖满足后**：
  - 如果有未 merge 的依赖 → 记录到变量 `pending_merges`（后续 5c 创建分支后先 merge 这些依赖分支）
  - 进入 **第五步**

### 第五步：执行任务

这是核心执行阶段，按以下子步骤严格顺序执行：

#### 5a. 移动任务文件到 active/

```bash
mv ~/.tasks/projects/<name>/queue/<task>.md ~/.tasks/projects/<name>/active/<task>.md
```

#### 5b. 更新 frontmatter

用 Edit 工具更新任务文件（现在位于 active/ 目录）：

- `status: "active"`
- `started_at: "<当前 ISO 8601 时间戳>"`

#### 5c. 创建任务分支

首先检查工作区是否干净：

```bash
git status --porcelain
```

如果输出非空（工作区有未提交的更改），尝试暂存：

```bash
git stash
```

如果 `git stash` 失败，将任务文件从 `active/` 移至 `failed/`，更新 frontmatter `status: "failed"`、`result: "failed"`、`completed_at: "<当前 ISO 8601 时间戳>"`，在执行日志中记录：`[<时间戳>] 工作区存在未提交更改且 git stash 失败，无法创建任务分支`，然后跳到 **第六步（调度下一次 tick）**，使用 60 秒间隔。

工作区干净后，确定基线分支并创建任务分支：

1. 读取任务文件的 `base_branch` 字段
2. 如果 `base_branch` 非空 → 使用它作为基线分支
3. 如果 `base_branch` 为空 → 回退到 `project.yaml` 的 `default_branch`

```bash
git checkout <base_branch 或 default_branch>
git pull origin <default_branch>
git checkout -b task/<id>-<slug>
```

其中 `<slug>` 从任务文件名中提取（去掉 `<id>-` 前缀和 `.md` 后缀）。

**5c-2. 合并依赖分支（如有）**

如果第四步 b 记录了 `pending_merges`（依赖任务已完成但未 merge 的分支列表）：

```bash
# 对每个未 merge 的依赖分支
git merge <dep_branch> --no-ff -m "merge dep: task #<dep_id> for task #<id>"
```

- merge 成功 → 继续
- merge 冲突 → 触发阻塞：`blocked_reason: "合并依赖分支 <dep_branch> 时冲突，需人工解决"`

**5c-3. daemon-aware 检测与保护（macOS launchd 首版）**

> **背景（事故来源）**：编辑被 macOS launchd **实时调度**的脚本时，daemon 在编辑过程中跑半成品代码会触发 collateral damage。
> 真实事故（hermes/#19, 2026-04-29）：编辑 `feishu-pushback.py` 时 launchd 30s tick 跑半改完态 → 把 tuple 当 set 用 → 把所有 done 任务当成"未推送"全推一遍 → **15+ 条飞书消息刷屏给主人**。
> 5c "git stash + 切分支"假设工作区改动只影响 task-loop 自身执行；本步骤补上"被外部 daemon 调度"这条盲点。
> v1 范围限定 macOS launchd；cron / systemd timer / supervisor 等其他调度器留待后续 self-iteration（任务 #21 设计决策 #1）。

**步骤 1: 平台探测（fail-soft — 缺一即跳过保护，不阻塞主任务）**

```bash
if ! command -v launchctl >/dev/null 2>&1; then
  # 非 macOS 或 launchctl 不可用 → 跳过 daemon 保护
  log "[<时间戳>] 5c-3: 未检测到 launchctl，跳过 daemon 保护（建议主人手动确认外部 daemon）"
  → 直接进入 5d
fi

if ! command -v plutil >/dev/null 2>&1; then
  log "[<时间戳>] 5c-3: 未检测到 plutil，跳过 daemon 保护（macOS 系统应自带 plutil，请检查环境）"
  → 直接进入 5d
fi

if ! command -v jq >/dev/null 2>&1; then
  # jq 用于解析 plutil json 输出的数组（修 reviewer HIGH：jq 缺失会让解析静默失败 → daemon 保护静默漏掉）
  log "[<时间戳>] 5c-3: 未检测到 jq，跳过 daemon 保护（建议主人 brew install jq 后即生效）"
  → 直接进入 5d
fi
```

> **可测实现**：本协议步骤 2/3/4 的核心纯函数已抽出到 `scripts/lib/launchd-{paths,domain,plist}.sh`，由 `tests/skills/task-loop/test-5c-3-*.sh` 覆盖（17 个用例，含 fixture plist）。运行 `make test-5c-3` 验证；任务 #35 落地。本节伪代码与这些函数等价，**修协议时同步修函数 + 测试**（双向不变量）。

**步骤 2: 收集任务关联文件路径（明确格式契约）**

仅扫描任务文件 `## 上下文` 章节下 `### 相关文件` 子节中**显式列出**的路径（设计决策 #4：避免扫描爆炸）。

**格式契约**（task-add 模板与本步骤共同遵守）：

- 每行格式：`- <path> [— 可选描述]`，path 可裸写或反引号包（如 `` - `~/foo.py` ``）
- path 必须以 `~` 或 `/` 开头；其它格式（如纯文件名 / 反斜杠路径）一律忽略
- 反引号、首部 `- ` 前缀、行内描述用前的 ` —`、` -`、` (` 都先剥离

**路径归一化**（修 reviewer CRITICAL #1：同一文件可能在 plist 里写成绝对路径 / `$HOME/...` / `~/...` 三种形态）：

对每条解析出的 path 同时计算三种形态加入 `target_paths` 集合：

```bash
# raw_path 来自 ## 相关文件，可信（任务作者填写），可用 eval 安全展开 ~ 与 $HOME
abs_path="$(eval echo "$raw_path")"           # 把 ~ 展开为绝对路径，如 /Users/me/foo.py
abs_real="$(realpath "$abs_path" 2>/dev/null || echo "$abs_path")"  # 解 symlink
home_path="\$HOME/${abs_path#$HOME/}"         # 反向构造 $HOME/foo.py（plist 常见写法，不带花括号）
tilde_path="~/${abs_path#$HOME/}"             # 反向构造 ~/foo.py
target_paths += {abs_path, abs_real, home_path, tilde_path}
```

> 真实 plist 中常见写法是 `$HOME/foo.py`（无花括号）或 `~/foo.py`，`${HOME}/...` 形式罕见 → 三种形态足以覆盖。

不存在的路径直接跳过（任务可能创建新文件，不是事故场景）。

**步骤 3: 用 plutil 解析 plist（fix reviewer CRITICAL #1 + HIGH #10：grep 全文不可靠）**

对 `~/Library/LaunchAgents/*.plist`、`~/Library/LaunchDaemons/*.plist`、`/Library/LaunchAgents/*.plist`、`/Library/LaunchDaemons/*.plist` 中**每个**存在的 plist 文件 `<plist>`：

```bash
# 1. 读 Label（plist label 唯一，避免误把 ProgramArguments 里的 string 当成 label）
label=$(plutil -extract Label raw "$plist" 2>/dev/null) || continue

# 2. 读 ProgramArguments（数组）和 WatchPaths（数组）— 这两个键代表 "daemon 实时持有的脚本/资源"
#    其它键如 EnvironmentVariables 不视为持有
program_args=$(plutil -extract ProgramArguments json "$plist" 2>/dev/null || echo "[]")
watch_paths=$(plutil -extract WatchPaths json "$plist" 2>/dev/null || echo "[]")

# 3. 把 program_args 和 watch_paths 里的每个字符串元素归一化成绝对路径
#    （遇到 $HOME / ~ 安全展开，不用 eval — plist 字符串来自任意已安装应用，不可信，必须防注入）
for entry in $(echo "$program_args $watch_paths" | jq -r '.[]?' 2>/dev/null); do
  # 安全展开（无 shell 解析 → 杜绝 $(...) / `...` 命令注入）
  expanded="$entry"
  case "$expanded" in
    "~"|"~/"*)   expanded="$HOME/${expanded#~/}"; expanded="${expanded%/}" ;;
    "\$HOME"|"\$HOME/"*)  expanded="$HOME/${expanded#\$HOME/}" ;;
    "\${HOME}"|"\${HOME}/"*)  expanded="$HOME/${expanded#\${HOME}/}" ;;
  esac
  real=$(realpath "$expanded" 2>/dev/null || echo "$expanded")
  if 任意一个 target_paths 与 ($entry / $expanded / $real) 重合（直接字符串相等）:
    将 (label, plist, domain) 加入 daemons_to_reload（去重）
    break
fi
done

> **不变量**：plist 里的字符串值是不可信输入（任意应用安装 plist），**绝不**对它做 `eval` 或反引号执行；只用 shell 参数展开 / `case` 模式匹配。
```

**domain 推断**（fix reviewer HIGH #7：系统级 daemon 用 `gui/<uid>` 必失败）：

| plist 所在路径 | domain | 处理 |
|---------------|--------|------|
| `~/Library/LaunchAgents/...` | `gui/$(id -u)` | 正常 unload/reload |
| `~/Library/LaunchDaemons/...` | `gui/$(id -u)` | 正常（少见） |
| `/Library/LaunchAgents/...` | `gui/$(id -u)` | 正常 |
| `/Library/LaunchDaemons/...` | — | **跳过** + 执行日志记录"系统级 daemon `<label>` 命中文件 `<file>`，需 sudo 处理，task-loop 不自动暂停，请主人手动 `sudo launchctl bootout system/<label>` 后再继续此任务" |

> 系统级跳过后 → 不阻塞任务，但在执行日志显式提醒；如主人未手动暂停就让任务继续，事故风险由主人承担。

如果 `daemons_to_reload` 为空 → 执行日志记录 `[<时间戳>] 5c-3: 未发现关联用户级 daemon` → 直接进入 5d。

**步骤 4: 暂停 daemon（双层 try-finally fail-safe）**

```
unloaded = []  # 已成功 unload 的列表
for (label, plist, domain) in daemons_to_reload:
  launchctl bootout $domain/$label
  exit_code=$?
  if exit_code == 0:
    unloaded.append((label, plist, domain))
    执行日志: "[<时间戳>] 5c-3: 已 unload daemon $label（plist=$plist, domain=$domain），请勿手动 load 直至本任务完成"
    continue   # 继续下一个 daemon
  else:
    # 任一 bootout 失败 → 立即终止整个循环，进入双层 fail-safe（不再尝试后续 daemon）
    # 第一层 try-finally：回滚已 unload 的
    rollback_failed = []
    for (prev_label, prev_plist, prev_domain) in unloaded:
      launchctl bootstrap $prev_domain $prev_plist
      if 失败:
        rollback_failed.append((prev_label, prev_plist, prev_domain))

    # 第二层 try-finally（fix reviewer CRITICAL #3）：回滚也失败的，仍要写入持久化章节
    # 让本任务终止后下一次 tick 仍能尝试恢复（5h.5 / 僵尸路径都会扫此章节）
    if rollback_failed:
      在任务文件追加 ## 已暂停的 daemon 章节（按步骤 5 格式），列出 rollback_failed 各项
      执行日志: "[<时间戳>] [DAEMON-RELOAD-FAILED] 5c-3 fail-safe 回滚部分失败，已写入 ## 已暂停的 daemon 留待后续恢复，主人可手动 launchctl bootstrap <plist> 立刻处理"

    # 任务终止：走完整 5h 主流程清理（fix reviewer CRITICAL #4）
    # 注：任务文件路径在 ~/.tasks/... 之外于项目工作树，git checkout -- . 不会触及
    将任务文件从 active/ 移至 failed/
    Edit frontmatter: status=failed / result=failed / completed_at=<时间戳> / branch=task/<id>-<slug>
    git checkout -- . || git stash
    git checkout <default_branch>
    执行日志: "[<时间戳>] 5c-3: bootout $label 失败（exit=$exit_code），fail-safe 终止任务"
    → 跳到第六步（按"刚完成一个任务"档：60 秒）
    break   # 跳出 for 循环（已终止任务，不再处理后续 daemon）
```

**步骤 5: 持久化 daemon 列表（供 5g/5h/僵尸/multi-active 恢复）**

在任务文件末尾追加（已存在则更新）章节，**单一标题**便于 grep（fix LOW #18）：

```markdown
## 已暂停的 daemon

> 5c-3 写入，5g.6 / 5h.5 / 僵尸恢复 / multi-active 清理路径必读。

- label: <label-1>
  plist: <plist-path-1>
  domain: <gui/$(id -u) 或 system>
- label: <label-2>
  plist: <plist-path-2>
  domain: ...
```

> **不变量**：此章节存在 ⇔ 5x reload-helper 必须执行。即使 5e 阶段任务失败、阻塞、僵尸超时、multi-active 清理、用户中断，对应的恢复路径都必须读这个章节并尝试 bootstrap（try-finally 全覆盖）。

#### 5x. reload-helper（公共子流程，fix reviewer MEDIUM #14 DRY + CRITICAL #2 一致性）

> **本节为公共 helper，不在 5c-3 顺序执行**；由 5g.6（成功收尾）/ 5h.5（失败收尾）/ 僵尸超时路径 / multi-active 清理路径四处显式调用。

输入：任务文件路径 `<task_file>`。

```
读取 <task_file> 的 ## 已暂停的 daemon 章节
  - 不存在或为空 → 直接 return（无需 reload）
  - 解析每条 (label, plist, domain) 三元组

reload_results = []  # [(label, status)]
for (label, plist, domain) in 章节列表:
  if domain == "system":
    # 系统级 daemon 5c-3 没暂停过，本步骤也不恢复（主人手动）
    执行日志: "[<时间戳>] [DAEMON-RELOAD-SKIP] 跳过系统级 daemon $label，需主人手动 sudo launchctl bootstrap system $plist"
    reload_results.append((label, "skipped-system"))
    continue

  launchctl bootstrap $domain $plist
  bs_exit=$?

  # 验证 daemon 真的恢复（fix reviewer HIGH #9：launchctl print 解析 fragile）
  # 用 launchctl list 查 PID 字段：
  #   - PID 数字 = 正在运行（healthy 一次性脚本会很快退出，但仍标 healthy）
  #   - PID == "-" + last exit code == 0 = 已加载，等待下次触发（健康）
  #   - 列不到该 label = 未加载（失败）
  list_output=$(launchctl list "$label" 2>&1)
  if [[ $bs_exit -eq 0 ]] && echo "$list_output" | grep -qE '"PID"|"LastExitStatus"'; then
    执行日志: "[<时间戳>] [DAEMON-RELOAD-OK] 已 reload daemon $label"
    reload_results.append((label, "ok"))
  else:
    # 不 retry（决策 #3）— 醒目记录主人手动命令
    执行日志: "[<时间戳>] [DAEMON-RELOAD-FAILED] daemon $label reload 失败（bootstrap exit=$bs_exit），主人需手动执行：launchctl bootstrap $domain $plist"
    reload_results.append((label, "failed"))

return reload_results
```

**调用方约定**：

- 任何 reload 失败**不改写任务结果**（任务的成功/失败/僵尸状态保持原判）
- reload_results 摘要可附在收尾报告输出里
- 失败的条目继续保留在 `## 已暂停的 daemon` 章节中（不要删除）— 让下次 tick 的同路径再次尝试，或主人 grep `[DAEMON-RELOAD-FAILED]` 一目了然

> **已知限制（任务 #21 Phase 4.5 验证暴露）**：plist 的 `ProgramArguments` 常常指向 wrapper（如 `feishu-pushback-wrapper.sh`），wrapper 内部 `exec` 真正的脚本（`feishu-pushback.py`）。
> 当任务只在 `## 上下文 → 相关文件` 列出 `.py` 时，5c-3 grep 直接命中不到 plist → **保护失效**。
> **缓解措施**（任务作者侧）：列出"被 daemon 实时跑的脚本"时，**必须同时列出 wrapper 和真正的脚本**。例如：
> ```
> ### 相关文件
> - ~/.hermes/scripts/feishu-pushback-wrapper.sh   # ← launchd plist 指向这里
> - ~/.hermes/scripts/feishu-pushback.py            # ← wrapper exec 这里，是实际编辑目标
> ```
> wrapper 命中即触发 daemon 暂停，编辑 `.py` 时 daemon 已 unload 不会被触发。
> 若任务作者忘记列 wrapper → 后续可通过 self-iteration 任务"5c-3 增加 wrapper 跟随"修复（grep 命中后再扫 wrapper 内容找 exec 目标）。

#### 5d. 加载上下文与三层知识

按以下顺序加载，后加载的覆盖先加载的（更具体的优先）：

1. **Tier 2 全局经验**：读取 `~/.tasks/global-learnings.md`（如存在）— 跨项目通用偏好
2. **Tier 1 项目画像**：读取 `~/.tasks/projects/<name>/project.yaml` 的 `knowledge` 字段 — 技术栈、约定、开发命令
3. **Tier 3 项目战术经验**：读取 `~/.tasks/projects/<name>/learnings.md`（如存在）— 具体经验
   - 加载时，对每条被实际参考的经验，更新其 `last_referenced: <today>` （用于过期检测）
4. **项目 CLAUDE.md**：读取项目 `CLAUDE.md`（如存在）— 项目级指令
5. **任务文件**：读取 `## 描述`、`## 验收标准`、`## 上下文`、`## 预判问答`、`## 设计决策`
6. 综合以上信息形成执行计划

#### 5d-2. 加载 persona 上下文（frame ⊥ persona）

> **背景**：task-pilot 把"流程协议（frame）"和"执行人格（persona）"做成两层正交。本节负责加载 persona — frame 一直就是 task-loop 自身这份 SKILL.md，无需额外加载。

按以下子步骤选定并加载 persona：

**步骤 1: 解析任务 frontmatter 的 persona 字段**

读取任务文件 frontmatter 中的三件套（由任务 #3 落地）：

| 字段 | 缺省 | 语义 |
|------|------|------|
| `agent` | `""` | 主执行 persona 文件名（不含 `.md`） |
| `reviewers` | `[]` | 自审阶段的 reviewer 列表（**5d-2 不消费 reviewers，仅由 5e Phase 4 读取** — 见任务 #6） |
| `fallback_agent` | `"task-pilot-default-executor"` | persona 缺失时兜底 |

**步骤 2: 决定要加载的 persona**

```
chosen_persona =
  if agent != "" and exists(~/.claude/agents/<agent>.md):
    agent
  elif exists(~/.claude/agents/<fallback_agent>.md):
    fallback_agent       # 在执行日志记 "降级到 fallback_agent"
  else:
    "<INTERNAL_DEFAULT>"  # 在执行日志记 "fallback_agent 也不存在，使用内置默认风格"
                          # 派生一个 self-iteration 任务 "补充缺失的 persona <fallback_agent>"
```

**步骤 3: 读取 persona 文件并校验大小**

- 读取 `~/.claude/agents/<chosen_persona>.md`（注意：可能是 symlink，正常读即可）
- 大小检查：persona 文件**建议 ≤ 8KB**；> 16KB 时在 learnings.md 记一条 `pitfall` 提示裁剪（不阻塞）。
  - 经验数据：`task-pilot-default-executor.md` ≈ 4.75KB；`agency-*` 池中典型文件 7-10KB。8KB 是常规 persona 的合理上限
- 提取 persona 文件的 frontmatter（name/description/color/emoji/vibe）和正文，正文用于注入 prompt 上下文

**步骤 4: persona 缺失补救（自动派生）**

当 `agent` 字段填了一个不存在的 persona（步骤 2 命中 fallback 分支）：

- **不阻塞当前任务**——已经降级到 fallback
- 自动派生一个 `self-iteration` 任务："补充缺失的 persona `<missing_agent>`"
  - `type: self-iteration`、`priority: medium`、`source: "derived"`、`derived_from: <current_id>`
  - **强制 `agent: "task-pilot-default-executor"`** —— 这是基建类任务，由默认执行人格做最稳
  - 派生分类: **auto**（不影响已有业务逻辑），写入 queue/ 后下次 tick 直接执行
- 在当前任务的执行日志记录：`[<时间戳>] persona <missing_agent> 不存在，已降级到 <fallback_agent> 并派生补救任务 #<new_id>`

**步骤 5: 上下文拼接顺序（CRITICAL — 影响 prompt cache 命中）**

任何注入到 prompt 上下文的 persona 信息必须放在 frame 之**后**：

```
[prompt 顺序]
  1. frame（task-loop SKILL.md 流程约束）              ← 不变，所有任务共享
  2. Tier 2 全局经验（~/.tasks/global-learnings.md）    ← 跨项目稳定
  3. Tier 1 项目画像（project.yaml knowledge）          ← 跨任务稳定
  4. 项目 CLAUDE.md                                    ← 跨任务稳定
  5. Tier 3 项目战术经验（learnings.md）                ← 慢变
  6. ★ persona 内容（~/.claude/agents/<chosen>.md）   ← 任务级可变（本节注入位置）
  7. 任务文件正文（描述/验收/上下文/预判问答/设计决策）  ← 每任务必变
```

**为什么 frame 在前，persona 在后**：
- frame 跨所有任务稳定 → 长期占据 prompt cache 前缀，命中率最高
- persona 任务级可变 → 放后段不破坏前缀
- 270s tick 间隔已经精算过（Anthropic prompt cache TTL 5 分钟），不要因 persona 加载顺序错误让 cache miss

**步骤 6: 在执行日志记录 persona 选择结果**

| 场景 | 日志格式 |
|------|---------|
| agent 字段非空且存在 | `[<时间戳>] persona: <agent> (来自任务 frontmatter agent 字段)` |
| agent 空 → 用 fallback_agent | `[<时间戳>] persona: <fallback_agent> (agent 字段为空，使用 fallback)` |
| agent 不存在 → 降级 fallback | `[<时间戳>] persona: <fallback_agent> (降级原因: <agent>.md 不存在)` |
| fallback 也不存在 | `[<时间戳>] persona: <INTERNAL_DEFAULT> (fallback 也不存在，已派生补救任务 #<id>)` |
| persona 文件超大 (>16KB) | `[<时间戳>] persona: <name> (警告: 文件 <size>，已记 learnings 提示裁剪)` |

**步骤 7: persona 不带工具约束**

- persona 文件**不允许**改 `allowed-tools` —— 工具约束永远来自 task-loop SKILL.md 的 frontmatter
- 如果 persona 文件 frontmatter 里有 `tools:` 或 `allowed-tools:` 字段，task-loop **忽略**这些字段并在执行日志记录：`[<时间戳>] persona <name> 含 tools 字段，已忽略（工具约束以 task-loop 为准）`

#### 5e. 执行任务（核心 — TDD + 边做边学）

> **type 分支（自任务 #36）**：根据任务 frontmatter 的 `type` 字段决定走哪条路径：
>
> | type | 路径 | 说明 |
> |------|------|------|
> | `feature` / `bug-fix` / `self-iteration` / `experiment` | **完整路径**（本节，5e Phase 1 → 2 → 3 → 4 → 4.5 → 5） | 写代码 / 改文档 / 跑测试 / commit |
> | `verification` | **轻量路径**（→ 5e_verification 章节） | 仅"看 log / 跑命令 / 写日志"，跳过 5c 分支创建 / Phase 2-3 / Phase 4 reviewer / Phase 4.5 三层验证 / Phase 5 commit |
>
> verification 类专为"端到端验证 / 烟测 / log 巡检 / 健康检查"任务而设——它们不写代码、不改文档，强行走完整 TDD 流程会浪费 70% 时间。
> **5f-2 强制复盘永远保留**（协议骨架，所有路径都跑）。

如果 `type == "verification"` → **直接跳到下方 "5e_verification. 验证类轻量路径" 章节（在 5h 之前），不执行 5e Phase 1-5 / 5c 分支创建** —— 由 5e_verification 自行衔接 5f → 5f-2 → 5g/5h 的简化收尾。否则继续：

根据任务描述、验收标准和已加载的上下文，按 TDD 流程执行任务。

**Phase 1: 探索与规划（不写代码）**

1. **探索项目结构**：读取项目根目录文件列表、`package.json`/`Cargo.toml`/`go.mod` 等，理解技术栈、目录结构、构建方式
2. **探索现有测试（关键检查点）**：
   - 查找项目已有的测试目录和测试框架（`__tests__/`、`test/`、`*.test.*`、`*.spec.*`）
   - 检查 `package.json` / `pyproject.toml` / `go.mod` 中是否有测试相关依赖（vitest/jest/pytest/go test）
   - 检查是否有测试配置文件（`vitest.config.*`、`jest.config.*`、`pytest.ini`、`conftest.py`）
   - 检查 learnings.md 中是否有关于测试框架的记录

   **如果发现项目没有测试框架**（无测试目录 + 无测试依赖 + 无测试配置）：

   > 这是一个阻塞性前置条件 — 没有测试框架就无法走 TDD 流程。

   a) 将当前任务**放回 queue/**（mv active/ → queue/），恢复 status 为 queued，清空 started_at
   b) 切换回默认分支，删除刚创建的任务分支
   c) 创建一个 **high 优先级**的前置任务到 queue/：
      ```
      title: "引入测试框架（TDD 前置条件）"
      type: self-iteration
      priority: high
      source: derived
      status: queued
      ```
      描述中根据项目技术栈推荐合适的框架（JS/TS→Vitest，Python→pytest，Go→内置 go test）
   d) 在执行日志记录：`[时间戳] 项目缺少测试框架，当前任务放回队列，先派生测试环境任务`
   e) 跳到第六步（60 秒间隔）— 下次 tick 会先执行 high 优先级的测试框架任务，完成后再回到当前任务

3. **探索相关代码**：基于任务描述中的关键词，搜索并阅读相关模块代码 — **同时观察编码模式并记录到 learnings.md**
4. **UI 设计分析**（仅当任务涉及 UI 变动时）：

   **检测信号**：任务描述或标题中包含以下关键词之一：UI、弹框、弹窗、modal、按钮、button、页面、布局、样式、style、CSS、设计、dialog、表单、form、菜单、图标

   如果命中，执行 UI 设计子步骤：
   - a) 分析项目现有 UI 风格：主题色、组件库（antd/shadcn/自定义）、间距规范、圆角/阴影风格
   - b) 查看相关页面/组件的现有代码和样式，截取设计模式
   - c) 查看项目中其他类似组件的实现作为参考（如已有 modal，新 modal 应风格一致）
   - d) 制定 UI 设计方案，记录到执行日志：
     ```
     [时间戳] UI 设计方案:
       - 布局: <描述>
       - 尺寸: <宽高/间距>
       - 配色: <使用的色值>
       - 组件: <使用哪些组件>
       - 参考: <项目中的参考组件>
     ```
   - e) 如果任务文件有 `## 设计决策` 且某项标注"交给 agent"→ 在此步骤做出决策并记录

5. **制定执行计划**：基于探索结果，将任务拆解为 3-8 个子步骤，每步有明确的产出物

**Phase 2: 先写测试（RED）**

5. **根据验收标准写测试**：为每条验收标准编写至少 1 个测试用例
   - 使用项目已有的测试框架和风格（从 Phase 1 探索中获得）
   - 如果项目没有测试框架，根据技术栈选择合适的：Jest/Vitest（TS/JS）、pytest（Python）、go test（Go）
   - 测试覆盖：正常路径 + 至少 1 个边界/异常路径
6. **运行测试确认失败**：
   ```bash
   # 根据项目测试命令运行（从 package.json scripts 或项目约定获取）
   npm test / pnpm test / pytest / go test ./...
   ```
   - 新写的测试应该 **FAIL**（因为还没实现）
   - 已有测试应该仍然 **PASS**（确认没有破坏环境）
   - 如果已有测试就失败了 → 先修复环境问题再继续

**Phase 3: 实现代码（GREEN）**

7. **写最小实现让测试通过**：
   - 按 Phase 1 的计划逐步实现
   - 每完成一个子步骤就运行一次测试，确认进展
   - 遵循项目已有的代码风格（从 learnings.md 和 CLAUDE.md 获取）
8. **全量运行测试**：
   ```bash
   npm test / pnpm test / pytest / go test ./...
   ```
   - 所有测试（新写的 + 已有的）必须 **ALL PASS**
   - 如果有失败 → 修复，不跳过

**Phase 4: 重构与验证（REFACTOR）**

9. **代码自审 — 多 reviewer persona 模式**（自任务 #6）：

   读取任务 frontmatter 的 `reviewers` 字段决定路径：

   **路径 A: reviewers 为空 `[]` → 主 agent 自检（保留原行为）**

   主 agent 自己检查刚写的代码：
   - 是否符合项目编码风格？
   - 有没有硬编码的值应该提取为配置？
   - 有没有重复代码可以复用已有模块？
   - 有没有安全问题（未校验输入、SQL 注入、XSS 等）？

   **路径 B: reviewers 非空 → 派生子 agent 多视角 review**

   核心约束（CRITICAL）:
   - reviewer 子 agent **只 review，不改代码**（决策 #1）；任何修复都由主 agent 在汇总后执行
   - 软性建议 **reviewers ≤ 3 个**（决策 #4）；> 3 个 → 仍然全跑但记一条 learnings.md `pitfall` 提醒主人精简
   - **diff 阈值 1000 行**（决策 #3）；超过则**回退到主 agent 自检**（路径 A），日志记录降级原因

   流程：

   ```
   1) 计算 diff 大小: lines = $(git diff <base_branch>...HEAD | wc -l)
      if lines > 1000:
        log "[<时间戳>] diff <lines> 行 > 1000，回退到主 agent 自检"
        → 走路径 A，结束
   2) 对每个 reviewer in reviewers (顺序进入但 launch 时优先并行):
        a) 检查 ~/.claude/agents/<reviewer>.md 是否存在
           - 不存在 → 跳过 + 派生 self-iteration "补充缺失的 reviewer persona <reviewer>"
                     （沿用任务 #5 5d-2 步骤 4 的降级派生策略）+ 日志记录
        b) 通过 Claude Code 内置的 Task / Agent 子 agent 机制派生 reviewer 子 agent
        c) 给 reviewer 子 agent 的 prompt:
             """
             你是 <reviewer-persona-name>。请按你的 persona 描述（已加载）review 以下 diff。
             任务验收标准:
               <任务文件 ## 验收标准 全文>
             Diff (git diff <base_branch>...HEAD):
               <完整 diff 内容>
             一次性输出所有反馈，按 [CRITICAL]/[HIGH]/[MEDIUM]/[LOW] 分级，每条一行。
             不要追问，反馈给完即返回。
             """
        d) reviewer 子 agent 不允许修改文件 — 只通过 Read/Grep 看代码 + 给文字反馈
   3) 优先并行 launch 多个 reviewer 子 agent（同一回合多个 Agent 调用）；
      Claude Code 当前能力不支持并行 → 回退串行
   4) 主 agent 汇总所有 reviewer 反馈 + 去重（多 reviewer 给同一条建议时合并）
   5) 处理矩阵:
      | 级别     | 处理                                              |
      |---------|--------------------------------------------------|
      | CRITICAL | **必须修复**后重跑 Phase 4 静态验证 + Phase 4.5 三层验证 |
      | HIGH     | **必须修复**后同上                                  |
      | MEDIUM   | 主 agent 自行判断；修了 → 重跑；不修 → 在执行日志说明理由 |
      | LOW      | 写入 learnings.md 作为 `pitfall`/`style`，不阻塞    |
   6) 汇总反馈写入任务文件 `## 执行日志` 末尾的 reviewer 反馈区:
        ```
        [<时间戳>] reviewer 反馈汇总:
          - <reviewer-1> (n 条): k1 CRITICAL, k2 HIGH, k3 MEDIUM, k4 LOW
            * [CRITICAL] <内容>
            * [HIGH] <内容>
            ...
          - <reviewer-2> (m 条): ...
          总计修复: x 条 CRITICAL/HIGH，y 条 MEDIUM 主 agent 选择修复，z 条 MEDIUM 选择跳过
        ```
   7) reviewer 之间反馈冲突（决策 #2）:
        - 如果两个 reviewer 给出相互矛盾的 CRITICAL 建议（如一个要求加 try/catch，另一个要求让异常透传）
        - 主 agent 汇总后判断哪一条更符合任务上下文 → 在执行日志记录决策理由
        - 若主 agent 也无法判断 → **触发阻塞**（status: blocked），blocked_reason: "reviewer 反馈冲突需主人决策"
   8) reviewer 异常处理（预判 Q2）:
        - 子 agent 启动失败 / 返回不可解析 → 该 reviewer 视为反馈空，主 agent 继续
        - 日志记录: "[<时间戳>] reviewer <name> 异常: <error 概要>"
        - 派生 self-iteration "排查 reviewer <name> 调用异常"（auto 类，priority: low）
   ```

   **不变量**:
   - reviewer 子 agent 输出**不进 corrections.md**（corrections 是用户对 agent 的纠正，reviewer 是 agent 间互审 — 预判 Q1）
   - reviewer 数量 0 / 1 / 2 / 3 必须都跑通；首版 ≥ 4 个时跑全但记 learnings 警告
   - reviewer 调用失败不阻塞主任务，仅触发派生
10. **构建验证**（如项目有构建步骤）：
    ```bash
    npm run build / pnpm build / go build ./... / cargo build
    ```
    - 构建必须成功，0 error 0 warning（或不新增 warning）
11. **类型检查**（如适用）：
    ```bash
    npx tsc --noEmit / mypy / go vet
    ```
12. **Lint 检查**（如项目有配置）：
    ```bash
    npm run lint / eslint / ruff / golangci-lint
    ```

**Phase 4.5: 实际运行验证（CRITICAL — 不能跳过）**

> 单元测试验证的是隔离后的纯逻辑，不能替代真实环境下的功能验证。
> 验证分三层，按顺序执行：自动化测试 → 启动应用验证 → UI 视觉验证。

**第一层：自动化测试（优先使用项目已有的测试框架）**

13. **检测并运行项目自动化测试**：

    在 Phase 1 第 2 步中已经探索了项目的测试框架。此处按探索结果运行：

    | 测试类型 | 检测方式 | 运行命令 |
    |---------|---------|---------|
    | 单元测试 | vitest/jest/pytest/go test 配置存在 | `pnpm test` / `npm test` / `pytest` / `go test ./...` |
    | E2E 测试 | playwright/cypress 配置存在 | `pnpm test:e2e` / `npx playwright test` |
    | 集成测试 | 项目 package.json 中有 test:integration | 对应命令 |

    - 全部 PASS → 在日志记录测试结果摘要，继续第二层
    - 有失败 → 回到 Phase 3 修复，不跳过

    > 如果项目没有自动化测试（不应该发生 — Phase 1 第 2 步会拦截），跳到第二层。

**第二层：启动应用功能验证**

14. **启动应用**：

    | 项目类型 | 启动方式 | 验证方式 |
    |---------|---------|---------|
    | Electron 桌面应用 | `npm run dev` / `pnpm dev`（tmux 后台） | DevTools 日志 + computer-use |
    | Web 前端 | `npm run dev`（tmux 后台） | 浏览器访问 + computer-use |
    | API 后端 | `npm start` / `go run`（tmux 后台） | curl 请求 |
    | CLI 工具 | 直接运行命令 | 检查输出 |
    | 纯库/SDK | 跳过（自动化测试足够） | — |

    启动命令放在 tmux 中后台运行：
    ```bash
    tmux new-session -d -s task-verify "<启动命令>"
    ```

15. **功能验证**（对每条验收标准做真实验证）：

    | 验证手段 | 适用场景 |
    |---------|---------|
    | 读取 dev server 日志（tmux capture-pane） | 检查后台服务是否正常运行 |
    | curl / fetch 请求 | API 端点验证 |
    | 检查文件系统 | 日志/配置文件是否正确生成 |
    | computer-use 操作界面 | Electron/Web 应用的 UI 交互验证 |

**第三层：UI 视觉验证（Playwright，仅当前两层无截图时）**

16. **判断是否需要第三层**：

    - 如果第一层的 E2E 测试已经生成了 UI 截图 → **跳过第三层**
    - 如果第二层已通过 Playwright 截取了页面快照 → **跳过第三层**
    - 只有当任务涉及 UI 变动，且前两层都没有产出 UI 截图时 → 用 Playwright 做视觉验证：

    **Playwright 视觉验证流程**：

    a) 检查项目是否已安装 Playwright（`npx playwright --version`）
       - 未安装 → `npx playwright install --with-deps chromium`
    b) 编写临时视觉验证脚本（或使用项目已有的 E2E 测试）：
       ```typescript
       // e2e/visual-verify.spec.ts
       import { test, expect } from '@playwright/test'
       
       test('验证 UI 变更', async ({ page }) => {
         // 导航到目标页面/触发目标组件
         // 截图对比
         await expect(page).toHaveScreenshot('feedback-modal.png')
       })
       ```
    c) 对于 Electron 应用：使用 `electron` 作为 Playwright 的 browserType，或通过 `--remote-debugging-port` 连接已启动的 dev 实例
    d) 运行并检查截图：
       ```bash
       npx playwright test e2e/visual-verify.spec.ts --update-snapshots  # 首次生成基线
       ```
    e) 将截图保存到执行日志中引用的路径，供用户审查

    验证内容：
    - 截图 UI 布局是否符合设计方案
    - 交互操作：点击按钮、填写表单、检查状态变化
    - 不同窗口尺寸下的表现（如需要）

    每条验证结果记录到执行日志：
    ```
    [<时间戳>] 实际验证:
      - [PASS] 自动化测试: 13 个全部通过
      - [PASS] 应用启动正常，心跳日志可见
      - [PASS] 问题反馈按钮可点击，弹框正常弹出
      - [FAIL] 弹框在小窗口下文本溢出 → 需修复
    ```

17. **验证失败处理**：
    - 任何一层有 FAIL → 回到 Phase 3 修复 → 重新跑 Phase 4 + 4.5
    - 三层全 PASS → 继续 Phase 5

18. **清理验证环境**：
    ```bash
    tmux kill-session -t task-verify 2>/dev/null
    ```

**Phase 5: 提交**

13. **提交代码**：
    ```bash
    git add <具体文件>   # 不用 git add .，只添加本次修改的文件
    git commit -m "feat(#<id>): <任务标题>"
    ```
    - commit message 格式：`<type>(#<id>): <描述>`
    - type 对应任务 type：feature→feat, bug-fix→fix, self-iteration→refactor, experiment→experiment
14. **如果任务较大，可以多次 commit**：每个逻辑单元一个 commit，保持原子性

**整个过程中出现测试失败/构建失败/lint 错误 → 必须修复后才能继续，不能跳过。如果修复不了 → 触发阻塞或标记失败。**

**执行中持续学习（边做边记）：**

在执行过程中，遇到以下情况时**立即**追加到 `~/.tasks/projects/<name>/learnings.md`（不等任务完成）：

| 触发条件 | 记录什么 | 类别 |
|---------|---------|------|
| 发现项目中未记录的约定（如命名规范、目录结构规律） | 约定描述 + 示例 | `pattern` |
| 第一次接触某个模块，理解了它的职责和接口 | 模块概述 + 关键文件 | `pattern` |
| 尝试了一种方式失败，换了另一种成功 | 失败原因 + 正确做法 | `pitfall` |
| 发现某个依赖/工具的用法有坑 | 坑点 + workaround | `pitfall` |
| 执行中做了一个技术决策（如选了 A 方案而非 B） | 决策理由 + 上下文 | `decision` |
| 观察到用户代码中一致的风格偏好 | 风格描述 + 代码示例 | `style` |

**去重规则**：写入前先用 Grep 检查 learnings.md 中是否已有相似条目（关键词匹配），已有则跳过。

**写入时机**：发现即写入，不攒到最后。这样即使任务执行失败或中断，学到的东西也不会丢失。

**自动派生任务（发现问题 → 自动创建后续任务）：**

执行过程中如果发现**当前任务能绕过但影响长期质量的问题**，自动创建新任务到 `queue/`：

| 触发条件 | 自动创建的任务 | type |
|---------|-------------|------|
| 项目没有测试框架，TDD 无法执行 | "引入 XX 测试框架" | self-iteration |
| 发现一个不影响当前任务但需要修的 bug | "修复 XX bug" | bug-fix |
| 代码中发现明显的技术债务 | "重构 XX 模块" | self-iteration |
| 当前任务的 mock 需要后续替换为真实实现 | "将 XX mock 替换为真实接口" | feature |
| 发现缺少类型定义、文档等基础设施 | "补充 XX" | self-iteration |

**派生规则**：
1. 读取 `~/.tasks/config.yaml` 的 `next_id`，原子递增（使用与 task-add 相同的 fcntl 锁）
2. 写入 `~/.tasks/projects/<name>/queue/<id>-<slug>.md`，格式与正常任务一致
3. `source` 设为 `"derived"`（区别于 dispatch 和 self）
4. 在描述中注明来源：`由任务 #<parent_id> 执行过程中自动发现并创建`
5. 在当前任务的执行日志中记录：`[<时间戳>] 自动派生任务 #<new_id>: <title> [auto/pending]`
6. **每个任务最多派生 3 个子任务**（防止膨胀），超过的记录到 learnings.md 待人工决定
7. 不阻塞当前任务 — 派生完继续执行当前任务

**派生任务的 persona 继承策略（自任务 #5）：**

派生任务在写入 frontmatter 时按以下规则决定 `agent` 字段：

| 派生场景 | 派生任务 type 与父关系 | persona 继承 |
|---------|--------------------|-------------|
| 普通同类派生 | type 与父任务**相同** | **继承父任务的 `agent`**（保持执行风格连贯） |
| 跨 type 派生 | type 与父任务**不同**（如 feature → self-iteration） | **重新走推荐规则**（参考 `docs/persona-routing.md`，由任务 #4 提供）；推荐失败 → fallback_agent |
| 基建补救类派生 | "补充缺失的 persona X" / "引入测试框架" / "补类型定义" 等 | **强制 `agent: "task-pilot-default-executor"`**（基建类由默认人格最稳） |

**`fallback_agent` 字段始终继承**（不论上述哪种场景），确保派生任务 persona 缺失时还能兜底。

**`reviewers` 字段始终重置为 `[]`**：reviewer 由父任务的特定上下文决定，派生任务应根据自己的 type / 触发原因重新选择（首版无自动选择，留空交给人类或后续 tick 自审决定）。

派生写入示例（伪代码）：

```yaml
# 父任务: id=42, type=feature, agent="agency-engineering-frontend-developer"
# 派生场景: 发现已有 bug，派生 type=bug-fix
agent: ""                                       # 跨 type → 重新推荐；首版无路由 → 留空
fallback_agent: "task-pilot-default-executor"   # 继承
reviewers: []                                   # 始终重置
```

```yaml
# 父任务: id=42, type=feature
# 派生场景: 发现 mock 需后续替换，派生 type=feature（同类）
agent: "agency-engineering-frontend-developer"  # 继承父任务
fallback_agent: "task-pilot-default-executor"   # 继承
reviewers: []                                   # 始终重置
```

```yaml
# 派生场景: persona 缺失补救（5d-2 步骤 4 触发）
agent: "task-pilot-default-executor"            # 强制 default
fallback_agent: "task-pilot-default-executor"   # 同
reviewers: []                                   # 始终重置
```

**派生任务分两类 — 按是否涉及修改已有业务逻辑判定**：

| 分类 | 判定条件 | status | 处理 |
|------|---------|--------|------|
| **auto（直接执行）** | 只影响新增代码或基础设施 | `queued` | 写入 queue/ 后下次 tick 直接执行 |
| **pending（需确认）** | 涉及修改已有业务逻辑 | `pending_approval` | 写入 queue/，通知用户确认后才执行 |

**auto 类（直接执行）示例**：
- 引入/配置测试框架、lint、类型检查等基础设施
- 补充缺失的类型定义、文档
- 替换任务描述中已明确说明"后续要替换"的 mock
- 为刚写的新代码补测试

**pending 类（需用户确认）示例**：
- 发现已有代码中的 bug（可能是有意为之的行为）
- 重构已有模块（影响范围不确定）
- 涉及架构变更的改进建议
- 删除或大幅修改已有文件

pending 类任务写入 queue/ 后，通知用户（lark-cli 或终端），用户通过 `/task-approve <id>` 确认后才会被 loop 拉取执行。loop 扫描 queue/ 时跳过 `status: "pending_approval"` 的任务。

**waiting 类（等待外部条件就绪）**：

当任务中使用了 mock/临时方案，且明确说明"后续要替换为真实实现"时，自动派生一个 waiting 任务：

| 字段 | 值 |
|------|-----|
| status | `waiting` |
| waiting_for | 简明描述等待条件（如"后端心跳接口开发完成"） |
| source | `derived` |

**waiting 类示例**：
- 当前用了 mock 接口，等后端接口就绪后替换
- 当前用了临时方案，等某个依赖库发版后升级
- 当前功能做了一半，等设计稿/产品确认后继续

**waiting 任务的生命周期**：
1. 派生时写入 queue/，`status: "waiting"`
2. loop 扫描 queue/ 时**跳过** waiting 任务（与 pending_approval 相同）
3. 用户确认外部条件就绪后，运行 `/task-approve <id>` 将 status 改为 queued
4. 下次 tick 自动拉取执行

**waiting 任务的描述中必须包含**：
- `waiting_for`: 等待什么条件
- 当条件就绪时，具体要做什么（替换哪个文件、改哪个 adapter）
- 关联的原始任务 ID（`derived_from: #<id>`）

执行过程中将关键操作记录到执行日志变量中（稍后写入文件）。

**如果执行中遇到以下情况，触发阻塞暂停（而非失败）：**

| 阻塞条件 | 示例 |
|---------|------|
| 需求描述不足以做出明确决策 | "优化性能"但没说优化哪部分 |
| 需要架构/设计抉择 | 选 A 方案还是 B 方案 |
| 需要外部信息 | 缺少 API 密钥、不确定业务规则 |
| 破坏性操作需确认 | 删除文件、改数据库 schema、改公共 API |

**阻塞处理流程：**

1. 在执行日志中记录已完成的工作和阻塞点
2. 用 Edit 更新 frontmatter：
   - `status: "blocked"`
   - `blocked_at: "<当前 ISO 8601 时间戳>"`
   - `blocked_reason: "<简明描述阻塞原因>"`
3. 在任务文件末尾追加 `## 待回答问题` 部分，列出具体问题（每个问题编号）：
   ```markdown
   ## 待回答问题

   **Q1**: <具体问题描述，给出选项或需要的信息>
   **Q2**: <如有多个问题>
   ```
4. **通知用户**（按优先级尝试）：
   - 首选：通过 lark-cli 发消息（如果 lark-im skill 可用）：
     ```bash
     lark-cli im send --to <user> --text "任务 #<id> 阻塞: <blocked_reason>\n问题: <Q1>\n回复: /task-unblock <id> <回答>"
     ```
   - 兜底：在终端输出通知
5. **不移动文件**——任务留在 active/，status 为 blocked
6. 切换回默认分支（保留任务分支上的已有进度）：
   ```bash
   git checkout <default_branch>
   ```
7. 跳到 **第六步**，使用 270 秒间隔

8. 在执行日志中标记用户介入点（供 /task-audit 统计分析）：
   ```
   [<时间戳>] [user-intervention] 阻塞等待用户决策: <blocked_reason>
   ```

**恢复执行**：用户通过 `/task-unblock <id> <回答>` 回复后，下次 loop tick 会：
1. 检测到 blocked 任务有新回复
2. 清除 `blocked_at`、`blocked_reason`、`status` 恢复为 `active`
3. 切换到任务分支，继续从阻塞点执行

#### 5e_verification. 验证类轻量路径（自任务 #36）

> 适用 type: `verification` 的任务，专门处理"端到端验证 / 烟测 / log 巡检 / 健康检查"——这类任务**不写代码、不改文档**，本节跳过完整路径中的 TDD / git / 三层验证环节，目标 ~5-8 分钟而非 25 分钟。

**与完整路径的差异**（明确跳过哪些环节）：

| 环节 | 完整路径 | verification 路径 | 跳过原因 |
|------|---------|------------------|---------|
| 5c 创建任务分支 + git stash | ✓ | ✗ **跳过** | 不写代码，不需要分支隔离 |
| 5c-2 合并依赖分支 | ✓ | ✗ **跳过** | 同上 |
| 5c-3 daemon-aware 检测 | ✓ | ✗ **跳过** | 不修改任何文件 |
| 5d 加载三层知识 + persona | ✓ | ✓ 保留 | 验证仍需项目上下文 |
| 5e Phase 1 探索（轻量版）| 完整 | **轻量版**（看 log / 读相关文件即可，不必拆 8 步） | 验证不规划实现 |
| 5e Phase 2 RED 写测试 | ✓ | ✗ **跳过** | 无代码可测 |
| 5e Phase 3 GREEN 实现 | ✓ | ✗ **跳过** | 无代码可写 |
| 5e Phase 4 多 reviewer 自审 | ✓ | ✗ **跳过** | 无 diff 可 review（reviewers 默认 `[]`） |
| 5e Phase 4.5 三层验证 | ✓ | ✗ **跳过** | 验证类**本身就是验证**，不需要二次验证 |
| **5e_verification Phase 2′ 执行验证** | — | ✓ **核心步骤** | 跑命令 / 看输出 / 收集证据 |
| 5e Phase 5 git commit | ✓ | ✗ **跳过** | 无代码可 commit |
| 5f 写执行日志 | ✓ | ✓ 保留 | 验证证据 |
| **5f-2 强制复盘** | ✓ | ✓ **保留**（不可跳） | 协议骨架不变，验证发现的问题要派生 follow-up |
| 5g/5h 关闭（无 merge / 无 branch 操作） | 含 merge | **简化版**（仅 mv + frontmatter，无 git 操作） | 状态机一致 |

**Phase 1: 轻量探索（必做）**

1. 读取任务文件 `## 描述`、`## 验收标准`、`## 上下文 → ### 相关文件` 中列出的 log 路径或验证命令
2. 必要时读取相关代码 / 配置文件理解"要验证什么"——但**不必规划实现步骤**（无代码要写）
3. 不必探索测试框架（无测试可写）

**Phase 2′: 执行验证（核心）**

按任务文件 `## 验收标准` 中描述的验证步骤逐条执行：

| 验证手段 | 适用场景 |
|---------|---------|
| `tail -N <log>` / `grep <pattern> <log>` | 查 daemon / 服务日志确认行为 |
| `curl` / `nc` / API 调用 | 接口端到端测试 |
| `launchctl list <label>` | 服务状态检查 |
| 文件系统检查（`ls`、`stat`、`cat`）| 配置 / 输出文件验证 |
| 子 agent 协助（如 `Agent` 工具）| 复杂验证场景 |

每条验证完成后立即在执行日志记录证据（命令 + 输出摘要），便于后续审计。

**判定结果**：
- 全部验收标准通过 → 走 5g（简化收尾，跳过 merge）
- 任一验收标准失败 → 走 5h（简化失败收尾），并**派生 bug-fix 任务**修复（auto 类）

**Phase 3′: 跳到 5f → 5f-2 → 5g/5h**

verification 类不进入 Phase 3-5。直接进入 5f 写日志、5f-2 强制复盘、5g 或 5h 关闭。

**5g 简化收尾（verification 专用）**：
- 跳过 git commit、merge、branch 删除
- 直接 `mv active/ → done/`，frontmatter `status=done` / `result=success` / `merged=false`（无分支可 merge）/ `branch=""`
- 输出报告时强调"验证类任务，无代码 commit"

**5h 简化失败收尾（verification 专用）**：
- 跳过 git checkout（无分支可清理）
- 直接 `mv active/ → failed/`，frontmatter `status=failed` / `result=failed` / `branch=""`
- 必须**派生 bug-fix 任务**修复发现的问题（在执行日志记录派生任务 ID）

#### 5f. 写入执行日志

在任务文件的 `## 执行日志` 部分追加执行记录：

```markdown
## 执行日志

[<时间戳>] 开始执行
[<时间戳>] 切换到分支 task/<id>-<slug>     # verification 类跳过此行（无分支创建）
[<时间戳>] <执行的关键操作描述>
...
[<时间戳>] 执行完成
```

#### 5f-2. 强制复盘检查点（CRITICAL — 不可跳过）

> **这是一个硬性门禁**。无论任务成功还是失败，必须完成以下 3 个问题才能进入 5g/5h。
> 不允许以"没什么可记录的"为由跳过 — 至少在执行日志中写明"已检查，无新发现"。

**问题 1: 本次执行中学到了什么？**

回顾本次执行过程，检查以下方面是否有新发现：
- 项目结构/代码组织有没有之前不知道的约定？
- 有没有踩坑或走弯路？
- 有没有做技术决策（选了 A 不选 B）？
- 有没有发现用户的编码风格偏好？
- 如果任务被阻塞过 → 阻塞原因和用户回答必须记录为经验
- 如果任务失败 → 失败根因必须记录为经验

→ 有新发现 → 写入 `~/.tasks/projects/<name>/learnings.md`（格式见下）
→ 无新发现 → 在执行日志记录：`[<时间戳>] 复盘：无新发现`

**问题 2: 有没有可以派生的后续任务？**

检查以下方面：
- 执行中绕过了什么问题（能用但不完美）？
- 用了 mock/临时方案需要后续替换的？
- 发现了不影响当前任务的 bug？
- 代码有明显的技术债务？
- 缺少测试/文档/类型定义？

→ 有 → 创建派生任务（遵循派生规则：auto/pending/waiting 分类）
→ 无 → 在执行日志记录：`[<时间戳>] 派生检查：无需派生`

**问题 3: 如果这个任务再做一次，有什么可以做得更好的？**

反思执行过程本身（不是代码质量）：
- 任务描述是否足够清晰？
- 验收标准是否合理？
- 有没有浪费时间在错误方向上？

→ 有 → 写入 learnings.md 作为 `pitfall` 或 `pattern`
→ 无 → 跳过（此问题可选）

**写入格式**：

```markdown
### [<类别>] <一句话总结>
- **来源**: 任务 #<id> — <title>
- **日期**: <YYYY-MM-DD>
- **详情**: <具体描述>
- **应用场景**: <什么情况下应该参考这条经验>
```

> 经验库是项目级的（`~/.tasks/projects/<name>/learnings.md`），task-add 创建任务时自动读取并注入上下文。

#### 5g. 执行成功

> **type 守卫（自任务 #36）**：如果 `type == "verification"`，本节的所有"git/merge"操作已在 5e_verification 的"5g 简化收尾"中内联完成，**不再执行本节**。直接由 5e_verification 走 5f → 5f-2 → mv done/ → 输出报告。

任务判定为成功的条件（**全部满足**才算成功）：
- [ ] 所有验收标准对应的测试通过
- [ ] 项目已有测试未被破坏（全量 PASS）
- [ ] 构建成功（如项目有构建步骤）
- [ ] 类型检查通过（如适用）
- [ ] 代码已提交到任务分支

全部满足后：

1. 在任务文件 `## 执行日志` 追加验证摘要：
   ```markdown
   [<时间戳>] 验证通过:
     - 新增测试: N 个，全部 PASS
     - 已有测试: M 个，全部 PASS
     - 构建: 成功
     - 类型检查: 通过
     - Commit: <commit-hash> <commit-message>
   ```

2. **判定是否自动 merge**（按任务类型和规模决定）：

   | 类型 | 自动 merge？ | 条件 |
   |------|------------|------|
   | bug-fix | 是 | 验证全通过即 merge |
   | self-iteration | 是 | 验证全通过即 merge |
   | feature（小改动） | 是 | 验证全通过 + 改动文件 ≤ 5 个 + 新增代码 ≤ 200 行 |
   | feature（大改动） | 否 | 留分支等审查 |
   | experiment | 否 | 永远留分支等审查（见下方 experiment 特殊处理） |

   **判定小/大改动**：
   ```bash
   # 统计改动规模
   git diff <base_branch>...HEAD --stat
   ```
   - 改动文件数 ≤ 5 且 新增行数 ≤ 200 → 小改动
   - 否则 → 大改动

   **自动 merge 流程**：
   ```bash
   git checkout <base_branch>
   git merge task/<id>-<slug> --no-ff -m "merge: task #<id> <title>"
   ```
   - merge 成功 → 删除任务分支 `git branch -d task/<id>-<slug>`
   - merge 冲突 → 放弃 merge（`git merge --abort`），留分支等人工处理，在执行日志记录冲突

   **不自动 merge 的情况**（留分支）：
   - 在执行日志记录：`[<时间戳>] 分支保留待审查（原因: <大改动/experiment/merge冲突>）`

3. 用 Bash `mv` 将任务文件从 `active/` 移至 `done/`：
   ```bash
   mv ~/.tasks/projects/<name>/active/<task>.md ~/.tasks/projects/<name>/done/<task>.md
   ```
4. 用 Edit 工具更新 frontmatter：
   - `status: "done"`
   - `result: "success"`
   - `completed_at: "<当前 ISO 8601 时间戳>"`
   - `branch: "task/<id>-<slug>"`（如已 merge 则追加 `merged: true`）
5. 切换回默认分支：
   ```bash
   git checkout <default_branch>
   ```

6. **5g.6 恢复 daemon（调用 5x reload-helper）**：

   按 5x reload-helper 流程读取任务文件 `## 已暂停的 daemon` 章节并恢复。
   - reload_results 摘要写入下一步的完成报告
   - 任一 reload 失败**不改写 5g 整体结果**（任务已成功；daemon 恢复失败只需主人手动 bootstrap）

7. 输出完成报告：
   ```
   任务 #<id> 执行成功。
     分支:    task/<id>-<slug>
     新增测试: N 个
     验收标准: X/Y 已覆盖
     Commits: N 个
     已合并:  是/否（原因）
     恢复 daemon: <reload_results 摘要>（若 5c-3 暂停过；含 ok / failed / skipped-system 计数）
     状态:    done
   ```

#### 5g-1b. 用户验收拒绝处理

当用户审查完成的任务后不满意（通过 `/task-reject <id> <原因>` 触发），任务进入 `rejected` 状态：

- **与 failed 的区别**：failed 是执行过程中出错，rejected 是执行完成但用户不满意
- **与 redo 的区别**：redo 是重新执行同样的任务，rejected 会带上拒绝原因让 agent 第二次知道哪里不对

**rejected 任务文件变更**：
- `status: "rejected"`
- `result: "rejected"`
- `rejected_at: "<ISO-8601>"`
- `rejected_reason: "<用户说的原因>"`
- 任务文件移到 `failed/`（和 failed 放一起，但 result 不同可区分）
- 旧分支保留（供参考对比，但重做时会删掉）

**重做 rejected 任务**（通过 `/task-redo <id>`）：
- 读取 `rejected_reason`，写入重做后任务文件的执行日志开头：
  ```
  --- Redo (rejected) ---
  上次拒绝原因: <rejected_reason>
  ```
- agent 执行时必须针对拒绝原因做出改进，不能重复同样的实现
- 删除旧分支，从头创建新分支

#### 5g-2. experiment 类型特殊处理

experiment 任务不同于其他类型 — 它的目标是**验证一个假设**，可能需要多轮迭代才有结论。

**执行策略**：
1. experiment 永远在独立分支上工作，不自动 merge
2. 完成后在执行日志中记录**实验结论**：
   ```markdown
   [<时间戳>] 实验结论:
     - 假设: <原始假设>
     - 结果: 验证通过 / 验证失败 / 需要更多数据
     - 建议: 合并到主分支 / 舍弃 / 继续迭代
   ```
3. 如果结论是"需要继续迭代"→ 自动派生一个新 experiment 任务（`derived_from` 指向当前任务），`base_branch` 设为当前实验分支（在实验分支上继续工作）
4. 最终由用户决定：
   - `/task-approve <id>` → 触发 merge 到主分支
   - 直接忽略或 `git branch -D` → 舍弃实验

#### 5h. 执行失败

> **type 守卫（自任务 #36）**：如果 `type == "verification"`，本节的所有"git/branch"操作已在 5e_verification 的"5h 简化失败收尾"中内联完成，**不再执行本节**。直接由 5e_verification 走 5f → 5f-2 → mv failed/ + 派生 bug-fix → 输出报告。

> **persona 加载失败本身不视为任务失败**（自任务 #5）：
> 5d-2 任何分支（agent 不存在 / fallback 不存在 / persona 文件超大）都走**降级处理**，不进入本节。本节只处理 5e 阶段的代码/测试/构建/lint 等"实质性"失败。

如果任务执行过程中发生错误：

1. 在执行日志中记录错误信息：
   ```
   [<时间戳>] 执行失败：<错误描述>
   ```
2. 清理工作区（保留分支以便调试）：
   ```bash
   git checkout -- . || git stash
   git checkout <default_branch>
   ```
3. 用 Bash `mv` 将任务文件从 `active/` 移至 `failed/`：
   ```bash
   mv ~/.tasks/projects/<name>/active/<task>.md ~/.tasks/projects/<name>/failed/<task>.md
   ```
4. 用 Edit 工具更新 frontmatter：
   - `status: "failed"`
   - `result: "failed"`
   - `completed_at: "<当前 ISO 8601 时间戳>"`
   - `branch: "task/<id>-<slug>"`

5. **5h.5 恢复 daemon（调用 5x reload-helper — try-finally 不变量）**：

   即使任务失败，5c-3 暂停的 daemon 必须尝试恢复。按 5x reload-helper 流程处理任务文件的 `## 已暂停的 daemon` 章节。
   - reload_results 摘要写入下一步输出
   - 任一 reload 失败**不改写任务结果**（保留原 failed 原因）

6. 输出：
   ```
   任务 <id> 执行失败。
     分支: task/<id>-<slug>（已保留，可用于调试）
     状态: failed
     错误: <错误概要>
     恢复 daemon: <reload_results 摘要>（若 5c-3 暂停过）
   ```

### 第六步：调度下一次 tick

使用 ScheduleWakeup 机制调度下一次唤醒，传回 `/task-loop` 作为唤醒提示词。

#### 间隔策略

| 场景 | 间隔（秒） | 说明 |
|------|-----------|------|
| 刚完成一个任务（成功或失败） | 60 | 快速检查是否有后续任务 |
| 队列为空 | 270 | 节省 prompt cache 成本 |
| 有待审批任务（auto_execute=false） | 270 | 等待人工审批 |
| active/ 有正在执行的任务 | 270 | 等待任务完成 |

调度方式：

```
ScheduleWakeup(delay=<间隔秒数>, prompt="/task-loop")
```

## 错误处理策略

执行任务期间（第五步）的所有错误都必须被捕获并妥善处理，绝不允许循环因异常而中断：

1. **捕获错误**：记录错误信息到执行日志。
2. **清理 git 状态**：
   ```bash
   git checkout -- . || git stash
   git checkout <default_branch>
   ```
3. **移动到 failed/**：
   ```bash
   mv ~/.tasks/projects/<name>/active/<task>.md ~/.tasks/projects/<name>/failed/<task>.md
   ```
4. **更新 frontmatter**：标记为 `status: "failed"`、`result: "failed"`。
5. **保留任务分支**：不删除 `task/<id>-<slug>` 分支，方便后续调试或 `/task-redo`。
6. **继续调度**：无论成功还是失败，都要在第六步调度下一次 tick。

## 幂等性与安全性

- **文件移动原子性**：使用 `mv` 命令，同一文件系统内为原子操作。
- **僵尸检测**：每次 tick 都检查 active/ 中任务的 `started_at`，超过 2 小时自动标记为失败。
- **单任务执行**：每次 tick 最多执行一个任务，避免资源争抢。
- **分支隔离**：每个任务在独立分支上执行，互不影响。
- **失败恢复**：失败任务保留分支，可通过 `/task-redo` 重新入队。

## 输出格式参考

每次 tick 开始时输出：

```
[task-loop] tick @ <时间戳>
  项目: <name>
  active/: <有/无任务>
  queue/:  <N 个任务>
```

每次 tick 结束时输出：

```
[task-loop] 下一次 tick: <N> 秒后
```
