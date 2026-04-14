---
name: task-learn
description: 从当前会话的手动开发工作中提取经验，写入项目经验库
version: 1.0.0
triggers:
  - /task-learn
  - 记录经验
  - 学习总结
  - learn from session
allowed-tools:
  - Read
  - Write
  - Edit
  - Bash
  - Glob
  - Grep
---

# task-learn — 手动会话经验提取

> 当你没有通过 /task-loop 执行任务，而是直接在 Claude Code 中手动开发时，
> 用 /task-learn 将本次会话的工作成果和经验提取到项目经验库中。

## 何时使用

- 直接在项目中用 Claude Code 写了代码，没走 /task-loop
- 和 Claude Code 对话中做了重要的技术决策
- 调试了一个棘手的 bug，想记录排查过程
- 发现了项目的某个约定或坑点

## 执行流程

### 第一步：识别当前项目

1. 扫描 `~/.tasks/projects/` 匹配当前工作目录
2. 未注册 → 提示运行 `/task-register`，但仍可继续（经验写入全局）

### 第二步：收集本次会话的工作痕迹

自动收集以下信息（不需要用户操作）：

1. **近期 commit**：
   ```bash
   git log --oneline -20 --since="8 hours ago"
   ```
   提取 commit message 和改动文件列表

2. **未提交的改动**：
   ```bash
   git diff --stat
   git diff --stat --staged
   ```

3. **改动文件内容摘要**：对每个改动的文件，读取 diff 理解做了什么

4. **当前分支信息**：
   ```bash
   git branch --show-current
   ```

### 第三步：智能分析并提取经验

基于收集到的工作痕迹，分析并提取以下类别的经验：

| 类别 | 从什么信号提取 |
|------|-------------|
| `pattern` | commit 中反复出现的文件修改模式、新建的目录/模块结构 |
| `pitfall` | revert commit、修了又改的文件、debug 相关的改动 |
| `decision` | 新引入的依赖、架构变更、配置修改 |
| `style` | 代码风格的一致性模式（命名、缩进、注释风格） |

### 第四步：向用户确认

展示提取出的经验列表，让用户确认、修改或补充：

```
从本次会话中提取了以下经验：

1. [pattern] IPC 通道注册在 ipcMain.ts 集中管理
   → 确认 / 修改 / 跳过？

2. [pitfall] electron-log 的 transports 配置必须在 app.ready 之后
   → 确认 / 修改 / 跳过？

3. [decision] 选择 vitest 而非 jest 作为测试框架
   → 确认 / 修改 / 跳过？

还有其他想记录的经验吗？（输入或留空跳过）
```

### 第五步：写入 learnings.md

将用户确认的经验追加到 `~/.tasks/projects/<name>/learnings.md`：

```markdown
### [<类别>] <一句话总结>
- **来源**: 手动会话 — <当前日期> <分支名>
- **日期**: <YYYY-MM-DD>
- **详情**: <具体描述>
- **应用场景**: <什么情况下应该参考这条经验>
```

去重：写入前检查 learnings.md 是否已有相似条目。

### 第六步：可选 — 关联到任务

如果本次手动工作对应某个已有任务（如用户说"我刚手动修了 #4 的问题"）：

1. 在对应任务文件的执行日志中追加：
   ```
   [<时间戳>] 用户手动处理（非 task-loop），经验已记录到 learnings.md
   ```
2. 如果任务在 queue/ 或 failed/ 中，询问是否标记为 done

### 第七步：输出摘要

```
经验已记录到 ~/.tasks/projects/<name>/learnings.md

新增 N 条经验:
  - [pattern] ...
  - [pitfall] ...

本次关联任务: #<id>（如有）
```

## 快捷模式

如果用户直接描述经验而不需要自动分析：

```
/task-learn 这个项目的 preload 脚本必须用 contextBridge.exposeInMainWorld 暴露 API
```

→ 直接写入 learnings.md，类别自动推断（这个是 pattern），不做 git 分析。
