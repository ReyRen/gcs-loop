# 基于评测实验优化 Prompt：前端页面规范

接口字段和完整请求示例见 [evaluation-prompt-optimization-frontend-integration.md](./evaluation-prompt-optimization-frontend-integration.md)。本页面规范只覆盖 GCS Loop 已实现的“基于评测实验优化 Prompt”，不展示其他优化入口。

2026-11-12 补充：第 3 节“模型调用量预估确认”为本次待实现的前端需求。后端预估接口已提供，当前前端仅在后台调用后立即创建任务，尚未展示预估结果。本文及接口说明用于前端交接，不代表本次已经修改了前端页面。

## 1. 页面流程

```text
成功的 Prompt 评测实验
  → 智能优化
  → 选择 20～500 条实验结果
  → 映射 Prompt 变量、参考答案和实际输出
  → 资源预估确认
  → 创建优化任务
  → 运行进度/结果页
  → 提交新版本（先 drafts/save）
  → Prompt 编辑器确认
  → drafts/commit 正式创建版本
```

官网结果页的信息层级可参考：

![Loop 官网优化结果页](./assets/prompt-optimization/official-result-overview-cropped.png)

## 2. 页面与接口

| 页面 | 接口 | 要求 |
|---|---|---|
| 实验选择 | 复用实验列表、实验详情、实验结果接口 | 只显示成功完成、目标为当前 Prompt 版本且有评估器的实验 |
| 参数配置 | `POST .../optimize_tasks/evaluate` | 样本 20～500；映射全部 Prompt 变量；不能全选满分样本 |
| 启动任务 | `POST .../optimize_tasks` | 请求参数与预估保持一致，并带回资源预估值 |
| 运行/结果 | `POST .../optimize_tasks/{task_id}` | `Created`/`Running` 每 2 秒轮询，终态停止 |
| 终止任务 | `POST .../optimize_tasks/{task_id}/terminate` | 仅运行中或等待中的任务显示；成功后按 `Terminated` 终态展示 |
| Prompt 的“优化”标签 | `POST .../optimize_tasks/list` | 使用 Prompt 级任务列表，显示正在运行和历史任务 |
| 应用结果 | `POST .../drafts/save` | 用户明确点击后才把优化消息保存为草稿，不自动发布 |
| 正式发布 | `POST .../drafts/commit` | 继续使用已有版本提交弹窗和冲突处理 |

五个优化接口的共同前缀：

```text
/api/prompt/v1/prompts/{prompt_id}/optimize_tasks
```

禁止再调用旧 `/api/evaluation/v1/experiments/{expt_id}/prompt_optimizations/**` 路径。

## 3. 创建页

### 第一步：选择实验数据

- 表格展示实验结果原有字段、模型实际输出、评估器得分和理由。
- 默认不自动勾选；选择不足 20 条时禁用“下一步”。
- 最多 500 条；只向后端提交 `item_id`。
- 如果已选样本全部满分，提示“请选择包含改进空间的数据”。

### 第二步：配置字段映射

- `eval_set_to_target`：左侧评测集字段，右侧 Prompt 变量；必须完整覆盖所有变量。
- `eval_set_to_reference`：可选参考答案字段。
- `eval_set_to_actual_output`：必选实验实际输出字段。
- `optimize_factor`：0～1，默认 0.5。当前组件固定使用 0.5，优化模式控件仍被注释；本次不要求同时实现滑杆。
- `engine` 固定 `Ark`，`optimize_task_type` 固定 `Score`，无需让用户选择。

当前按钮文案为“创建任务”。本次将其行为改为先调用 `evaluate`，成功后进入下面的确认步骤，不能在预估成功后立即创建任务。

### 第三步：模型调用量预估确认（本次新增界面）

#### 放置位置与交互

复用当前“新建智能优化”Modal，在 `form → table → prompt_detail` 后增加 `resource_confirm` 视图，不新增侧栏、独立页面或叠加第二个 Modal。保持当前 Coze 组件样式，确认视图建议宽度 560 px。

```text
现有流程
选择实验与版本 → 选择样本 → 查看 Prompt / 配置字段映射
                                      │
                              点击“创建任务”
                                      │
                             预估中…（不创建任务）
                                      ↓
新增：模型调用量预估确认 → 确认并开始优化 → 原优化任务页
            │
            └─ 返回修改 → 原字段映射步骤，保留所填内容
```

字段映射步骤的按钮和内容位置保持不变：

```text
┌ 新建智能优化 ─────────────────────────────────── × ┐
│ Prompt 详情（原有折叠内容）                         │
│ 问题变量映射                                      │
│ 模型回答映射                                      │
│ 参考回答映射                                      │
│                                                   │
│                          [上一步]  [创建任务]      │
└───────────────────────────────────────────────────┘
```

预估成功后，同一 Modal 切换为以下确认视图。下图数值仅为说明示例，必须使用接口实际返回值：

```text
┌ 新建智能优化 ─────────────────────────────────── × ┐
│ 模型调用量预估                                    │
│                                                   │
│ Prompt          客服问答                           │
│ 源版本          0.0.4                              │
│ 来源实验        客服问答评测实验                     │
│ 已选样本        20 条                              │
│                                                   │
│ 基础调用量参考区间                                 │
│             21～126 次（参考）                      │
│                                                   │
│ ℹ 当前为简化预估，不是调用上限。实际调用量可能更高； │
│   不代表 Token、费用或耗时。                        │
│                                                   │
│                      [返回修改] [确认并开始优化]    │
└───────────────────────────────────────────────────┘
```

#### 展示字段

| 界面字段 | 数据来源 | 展示要求 |
|---|---|---|
| Prompt / 源版本 | 当前已加载的 Prompt 与本次 `target_version` | 使用提交版本，不改用草稿内容 |
| 来源实验 | 当前选择的实验 | 名称可省略溢出并提供 Tooltip |
| 已选样本 | 本次预估请求的 `selected_item_id_list.length` | 使用冻结的请求快照，不读取变化后的表格勾选数量 |
| 基础调用量参考区间 | `min_total_resource_usage`、`max_total_resource_usage` | 展示为 `21～126 次（参考）`，不能命名为“最多调用”或“保证上限” |
| 说明文案 | 上述固定说明 | 必须可见，不能只藏在 Tooltip 内 |

不增加“预计费用”“剩余积分”“预计 Token”或“预计耗时”。现有接口没有这些字段，也不返回优化模型名称和最大轮次；前端不要自行推算或写死。原 Prompt 详情中的模型是**被测 Prompt 模型**，不能拿来标注成“优化器模型”。

当前预估算法并未完整计入每条样本的 Prompt 重新执行、多评估器调用及重试开销，实际调用量可能超过返回的 `max_total_resource_usage`。详细口径见接口说明第 4 节。

#### 状态与操作

| 状态 | 当前界面 | 按钮与处理 |
|---|---|---|
| 等待预估 | `prompt_detail` | 保留“上一步 / 创建任务” |
| 预估中 | `prompt_detail` | “创建任务”显示 Loading；禁用重复提交和会改变请求参数的操作 |
| 预估失败 | `prompt_detail` | 展示后端 `msg` 或网络错误，保留选择及映射，可再次点击重试；不调用创建接口 |
| 预估成功 | `resource_confirm` | 展示范围及摘要，提供“返回修改 / 确认并开始优化” |
| 创建中 | `resource_confirm` | 确认按钮显示 Loading，禁止重复提交和返回修改 |
| 创建成功 | 原任务页 | 使用响应中的 Prompt ID 和任务 ID 跳转，沿用原轮询逻辑 |
| 创建明确失败 | `resource_confirm` | 保留摘要与预估值，展示错误；用户可以返回修改或手动重试 |

补充约定：

- “返回修改”只切回 `prompt_detail`，保留实验、样本、字段映射等输入；清空旧预估及请求快照。不要复用会清空样本的 `handleBackToTable`。
- 返回修改后，再点击“创建任务”必须重新预估；不能沿用上一次的范围。若未来允许在确认页直接改实验、版本、样本、映射或优化设置，也必须使原预估失效。
- 用户在预估中关闭弹窗时，取消请求或忽略迟到响应，不能在弹窗已关闭后创建任务或重新打开确认视图。
- 预估阶段尚未创建优化任务，无须调用任务终止接口。预估接口本身不调用模型生成 Prompt。
- 创建请求超时或断网时，不能自动重复创建。提示“创建结果尚未确认，请先查看该 Prompt 的优化任务列表”，避免重复调用模型。

#### 前端最小改动位置

组件：`frontend/packages/loop-modules/evaluate/src/components/experiment/smart-optimization-modal.tsx`。

1. 在 `step` 中新增 `resource_confirm`，新增预估结果与本次请求快照状态。
2. 将当前 `handleCreateTask` 拆成“校验并预估”和“确认后创建”两段；保留原有参数构建逻辑。
3. 预估成功后保存请求快照和范围，切换视图，不调用 `CreatePromptOptimizeTask`。
4. 确认按钮使用**同一份请求快照**创建任务，并带回预估值；返回/关闭时清空相应状态。
5. 保留现有创建成功后的跳转和任务轮询，不修改运行页、结果页或 Prompt 发布流程。

两个接口的字段映射与接入示例见 [接口说明第 4 节](./evaluation-prompt-optimization-frontend-integration.md#4-预估资源)。

## 4. 运行页

状态文案：

| status | 文案 |
|---|---|
| `Created` | 等待执行 |
| `Running` | 优化进行中 |
| `Success` | 优化完成 |
| `Failed` | 优化任务失败 |
| `Terminated` | 优化已终止 |

运行时展示 `progress`、`stage`，并使用详情接口在 `Running` 状态返回的部分 `optimize_result` 实时刷新当前最佳 Prompt、指标、已完成迭代和 Token。任务刚启动且 `optimize_result` 为空时继续轮询。页面隐藏时暂停轮询；网络失败使用退避重试，不能重复创建任务。

## 5. 结果页

- 左侧展示源 Prompt，右侧展示 `optimize_result.optimized_prompt_message_list`。
- 使用现有结构化 Prompt Diff 组件，不把 Prompt 拼成 HTML。
- 展示 `baseline_metrics` 与 `best_metrics`。结果表格直接读取根级 `optimize_result.sample_results`，不自行对 `iterations` 排序选最佳；每轮 `iterations` 仅供查看轮次详情。
- `best_iteration === 0` 时提示“优化已完成，未找到更优候选，保留原 Prompt”，右侧显示原版 Prompt、原实验回答和评分，隐藏或禁用提交按钮，不能伪装成提升成功。
- 只有 `status === 'Success'`、`best_iteration > 0` 且存在优化消息时显示“提交新版本”。
- 行评分缺失显示“未评分”，不补成 `0`、不纳入“评分不变”；有效的 `0` 分正常显示。失败轮次中的 `error_message` 展示在对应样本上。
- 任务 `Failed` 时即使带有失败前最佳快照，也只作排查使用，不显示提交按钮。旧任务缺少最终明细时提示重新创建优化任务，不拼接不同轮次的数据。

完整字段和取值示例见[前端接入说明第 12 节](./evaluation-prompt-optimization-frontend-integration.md#12-优化结果明细对接)。

“提交新版本”按钮并不直接发布：

1. 读取源版本完整 Prompt 配置。
2. 仅以优化后的消息/工具替换对应草稿字段，保留模型、MCP 和其他配置。
3. 调用 `drafts/save`。
4. 跳转 Prompt 编辑器，用户检查或继续编辑。
5. 用户在原版本弹窗调用 `drafts/commit` 后，才显示发布成功。

## 6. Prompt 详情“优化”标签

页面进入或 Prompt ID 改变时调用：

```http
POST /api/prompt/v1/prompts/{prompt_id}/optimize_tasks/list

{
  "workspace_id": "7670078211023175681",
  "page_num": 1,
  "page_size": 20
}
```

列表使用 `optimize_tasks`，分页总数使用 `total`。点击一项跳转：

```text
/pe/prompts/{prompt_id}/optimization/{task_id}
```

## 7. 联调验收

- [ ] Swagger 只显示五个 `optimize_tasks` 接口，无旧 `prompt_optimizations` 路由。
- [ ] 选择少于 20 条或超过 500 条不能创建任务。
- [ ] 参数映射缺失时保留页面输入并展示后端错误。
- [ ] 点击“创建任务”仅调用一次预估接口，预估完成前不出现新优化任务。
- [ ] 确认视图真实展示调用量参考区间和说明，用户未确认时不调用创建接口。
- [ ] “返回修改”保留样本和映射，下次提交重新预估，不使用旧范围。
- [ ] 预估失败、响应缺字段或下限大于上限时停留原步骤，不按 0 次展示或继续创建。
- [ ] 预估期间关闭弹窗后，迟到响应不会触发创建；连续点击不会重复创建。
- [ ] 确认创建的参数与本次预估快照一致，两个预估字段原样映射，不改算术口径。
- [ ] 创建超时不自动重发；提示先查看优化任务列表确认是否已创建。
- [ ] 创建后能立即进入任务页，刷新后仍能恢复状态。
- [ ] `Created`/`Running` 正确轮询，终态停止。
- [ ] 结果页 Prompt、回答、评分与 `best_iteration` 对应同一份后端选中快照。
- [ ] `best_iteration === 0` 展示保留原版及完整基线明细，不显示虚假提升。
- [ ] 执行失败和未评分不计入“评分不变”，有效 `0` 分不显示为空。
- [ ] `Created`/`Running` 可终止，接口返回后立即展示 `Terminated` 并停止轮询。
- [ ] Prompt “优化”标签能看到当前 Prompt 的运行中与历史任务。
- [ ] 优化完成不会自动修改草稿或版本。
- [ ] 点击“提交新版本”先保存草稿，再由用户通过已有版本接口发布。
- [ ] 所有 ID 在前端始终按字符串处理。
