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

### 第二步：从当前会话上下文中提取经验

> 核心思路：/task-learn 被触发时，Claude Code 已经拥有当前会话的完整对话上下文。
> 不需要额外读取数据源 — 直接回顾本次对话中发生了什么。

回顾当前会话，关注以下内容：

1. **做了什么**：本次会话中写了哪些代码、改了哪些文件、解决了什么问题
2. **决策过程**：讨论过哪些方案、为什么选了 A 不选 B、用户表达了什么偏好
3. **踩过的坑**：尝试了什么失败了、报了什么错、怎么解决的
4. **用户反馈**：用户说了"不要这样做"、"我偏好 X"、"以后都要 Y" 等指导
5. **发现的规律**：项目结构的特点、代码组织的约定、依赖的用法

辅助参考（补充对话上下文中缺失的细节）：
```bash
git log --oneline -10 --since="8 hours ago"    # 确认实际提交了什么
git diff --stat                                  # 确认未提交的改动
```

### 第三步：分类提取

从会话上下文中提取以下类别的经验：

| 类别 | 从什么对话信号提取 |
|------|-----------------|
| `pattern` | "这个项目的 XX 是这样组织的"、发现的目录结构/代码约定 |
| `pitfall` | "这样不行"、报错后换了方案、调试过程中发现的坑 |
| `decision` | 用户选了 A 方案、"我偏好 X"、技术选型讨论结论 |
| `style` | 用户要求的代码风格、提交规范、命名偏好 |
| `feedback` | 用户对 Claude Code 行为的纠正（"不要这样"、"以后要 Y"） |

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
