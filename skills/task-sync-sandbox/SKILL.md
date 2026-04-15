---
name: task-sync-sandbox
description: 在 production 和 sandbox 之间同步数据
version: 1.0.0
triggers:
  - /task-sync-sandbox
  - 同步沙箱
  - sync sandbox
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
---

# task-sync-sandbox — Production ↔ Sandbox 同步

> 手动触发，支持 push（production → sandbox）和 pull（sandbox → production）。

## 用法

```
/task-sync-sandbox push    # 晚上：将今天的真实数据同步到沙箱
/task-sync-sandbox pull    # 早上：将沙箱的候选改进同步回来
```

## 配置

沙箱路径：`/Users/aceg/workplace/aceg-wiki/sandbox`

可在 `~/.tasks/config.yaml` 中配置：
```yaml
sandbox:
  path: /Users/aceg/workplace/aceg-wiki/sandbox
```

## Push（production → sandbox）

晚上执行，将白天积累的真实数据同步到沙箱：

### 执行步骤

1. **同步 corrections.md**：
   ```bash
   cp ~/.tasks/corrections.md <sandbox>/.tasks/corrections.md
   ```

2. **同步各项目 learnings.md + project.yaml**：
   ```bash
   for project in ~/.tasks/projects/*/; do
     name=$(basename $project)
     cp $project/learnings.md <sandbox>/.tasks/projects/$name/ 2>/dev/null
     cp $project/project.yaml <sandbox>/.tasks/projects/$name/
   done
   ```

3. **同步今天完成的任务文件**：
   ```bash
   today=$(date +%Y-%m-%d)
   for project in ~/.tasks/projects/*/; do
     name=$(basename $project)
     for f in $project/done/*.md; do
       if grep -q "completed_at.*$today" "$f" 2>/dev/null; then
         cp "$f" <sandbox>/.tasks/projects/$name/done/
       fi
     done
   done
   ```

4. **同步 global-learnings.md**：
   ```bash
   cp ~/.tasks/global-learnings.md <sandbox>/.tasks/
   ```

5. **更新项目 worktree**：
   ```bash
   git -C <sandbox>/projects/subtitle-desktop-v2 fetch origin main
   git -C <sandbox>/projects/subtitle-desktop-v2 merge origin/main --ff-only
   ```
   如果 merge 失败（有本地实验改动）→ `git reset --hard origin/main`

6. **同步 task-pilot skill 最新版本**：
   ```bash
   cp -r <task-pilot-repo>/skills/* <sandbox>/task-pilot/skills/
   ```

7. **输出同步摘要**：
   ```
   Push 完成:
     corrections.md: N 条纠正
     learnings: M 个项目同步
     今日任务: K 个
     项目代码: 已更新到 <commit>
     skill 文件: 14 个同步
   ```

## Pull（sandbox → production）

早上执行，将沙箱的实验成果同步回来：

### 执行步骤

1. **读取 staging/improvements.md**：
   - 列出所有候选改进（status: keep 的实验）
   - 每个改进包含：描述、generalization_rate、对应的 skill diff

2. **展示候选改进列表**：
   ```
   沙箱实验成果:
   
   1. [rate: 0.9] UI 任务自动检测项目组件库风格
      → skills/task-loop/SKILL.md (+12 行)
   
   2. [rate: 0.8] bugfix 自动检测是否涉及 UI 变更
      → skills/task-add/SKILL.md (+5 行)
   
   应用哪些？(all / 编号 / none)
   ```

3. **对用户选择的改进**：
   - 在 production task-pilot 上创建分支 `sandbox-import/<date>`
   - 应用 staging/skills-diff/ 中的 diff
   - commit
   - 提示用户审查后 merge

4. **复制 ledger.tsv** 到 `~/.tasks/sandbox-ledger.tsv` 供查看

5. **不同步的内容**（明确排除）：
   - sandbox 的 learnings（真实数据优先）
   - sandbox 的 corrections（模拟的不算）
   - sandbox 的项目代码改动（只在 sandbox 分支上）

6. **输出摘要**：
   ```
   Pull 完成:
     候选改进: N 个
     已应用: M 个 → 分支 sandbox-import/<date>
     实验总轮次: K 轮（从 ledger.tsv）
     keep 率: X%
   ```
