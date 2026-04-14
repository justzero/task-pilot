# Task Pilot 评价指标框架

## 价值漏斗

```
L0 输入层: Skill 是否正确识别触发意图、解析参数？
L1 处理层: 文件系统操作、Git 操作是否正确执行？
L2 输出层: 任务文件格式是否规范、状态流转是否正确？
L3 价值层: 用户的任务是否真正被调度和执行？
```

## 北极星指标（2 个）

| 指标 | level | 说明 |
|------|-------|------|
| 任务生命周期完整率 | north_star | 从创建到完成/失败，状态流转无中断 |
| 指令遵从率 | north_star | Skill 指令被 Claude Code 正确理解和执行的比率 |

## 各 Skill 指标体系

### task-pilot（安装入口）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 幂等性 | 重复执行不产生副作用 | 30% | deterministic |
| 完整性 | 目录结构完整创建 | 30% | deterministic |
| 配置正确 | config.yaml 格式和默认值正确 | 20% | deterministic |
| CLAUDE.md 更新 | 触发规则正确注入 | 20% | deterministic |

### task-register（项目注册）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 项目检测 | 正确推断项目名和 default_branch | 25% | rubric |
| 目录创建 | queue/active/done/failed/ 全部创建 | 25% | deterministic |
| project.yaml | 字段完整且路径正确 | 25% | deterministic |
| 幂等性 | 已注册项目不重复创建 | 25% | deterministic |

### task-add（添加任务）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| ID 管理 | next_id 正确自增且不冲突 | 25% | deterministic |
| 格式规范 | YAML frontmatter 所有字段正确 | 25% | deterministic |
| 自动推断 | auto_execute 根据 type 正确推断 | 25% | deterministic |
| slug 生成 | kebab-case、不超过 30 字符 | 25% | deterministic |

### task-publish（发布任务）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 项目选择 | 正确列出并定位目标项目 | 30% | rubric |
| source 标记 | source 字段设为 "dispatch" | 30% | deterministic |
| 跨项目写入 | 任务写入正确项目的 queue/ | 40% | deterministic |

### task-loop（任务消费循环）— 核心
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 并发控制 | active/ 非空时正确跳过 | 15% | deterministic |
| 优先级排序 | high > medium > low 正确排序 | 10% | deterministic |
| 分级自主 | auto_execute=false 时仅提示不执行 | 15% | deterministic |
| 原子性 | mv 操作正确执行状态流转 | 10% | deterministic |
| Git 分支 | 创建/切换分支正确 | 15% | deterministic |
| 任务执行 | 根据描述和验收标准正确执行 | 20% | rubric |
| 错误恢复 | 失败时正确清理并回到主分支 | 10% | deterministic |
| 僵死检测 | started_at > 2h 时正确处理 | 5% | deterministic |

### task-approve（审批任务）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 定位准确 | 在 queue/ 中正确找到任务 | 40% | deterministic |
| 字段更新 | auto_execute 正确更新为 true | 40% | deterministic |
| 错误处理 | 任务不存在时正确报错 | 20% | deterministic |

### task-rollback（回滚）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 任务定位 | 在 done/failed 中正确找到 | 20% | deterministic |
| 工作区检查 | 脏工作区时拒绝操作 | 20% | deterministic |
| 未 merge 路径 | 正确删除分支 | 20% | deterministic |
| 已 merge 路径 | 正确执行 git revert | 20% | deterministic |
| 状态更新 | result=rolled-back 正确标记 | 20% | deterministic |

### task-redo（重做）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 来源验证 | 仅从 failed/ 中取任务 | 25% | deterministic |
| 字段重置 | 所有执行相关字段正确清空 | 25% | deterministic |
| 分支清理 | 旧分支正确删除 | 25% | deterministic |
| 重新入队 | mv 到 queue/ 成功 | 25% | deterministic |

### task-status（状态查看）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 模式检测 | 正确判断全局/项目模式 | 30% | deterministic |
| 统计准确 | 各状态计数正确 | 40% | deterministic |
| 输出格式 | 表格格式清晰可读 | 30% | rubric |

### task-daily（日报）
| Dimension | Sub-Indicator | 权重 | 检查方式 |
|-----------|--------------|------|---------|
| 数据准确 | 任务统计与实际文件一致 | 30% | deterministic |
| 格式规范 | 日报模板完整（概览+项目+计划） | 25% | deterministic |
| 幂等性 | 同一时段不重复生成 | 25% | deterministic |
| 明日计划 | 正确提取 queue 中待办 | 20% | rubric |
