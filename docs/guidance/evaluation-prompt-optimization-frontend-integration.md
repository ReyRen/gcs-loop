# 基于评测实验优化 Prompt：前端接入说明

本文对应 Loop 官网“智能优化 → 基于评测实验优化 Prompt”。GCS Loop 只实现这一种优化来源，不提供“基于需求描述优化”。接口、字段名和状态值按官网调用方式定义，不再兼容旧的实验级 `prompt_optimizations` 接口。

部署地址：`http://172.18.36.230:8082`。浏览器同源场景可继续使用项目已有 `/promptApi` 代理。所有接口使用当前登录态，业务成功必须同时满足 HTTP 200 和响应 `code === 0`。JavaScript 中所有 ID 均按字符串保存。

2026-11-12 前端交接补充：本次需要把后台预估结果展示给用户，并在用户确认后再创建任务。现有组件已调用预估接口，但紧接着自动创建任务；需要增加确认视图。具体位置、界面示意和验收项见 [前端页面规范第 3 节](./evaluation-prompt-optimization-frontend-ui-spec.md#3-创建页)。本次不新增后端接口，不修改接口字段，也不把当前粗略预估宣传成精确调用次数。

## 1. 官网一致的调用流程

1. 前端从实验列表中选择“成功完成、评测对象为当前 Prompt 已提交版本、配置了评估器”的实验。
2. 读取实验结果，选择 20～500 个 `item_id`。全是满分的样本不能用于优化。
3. 配置 Prompt 变量、参考答案和模型实际输出的字段映射。
4. 先调用资源预估并展示参考区间，用户点击“确认并开始优化”后，再使用相同参数创建异步任务。
5. 创建成功后跳转 `/pe/prompts/{prompt_id}/optimization/{task_id}`，每 2 秒查询任务。
6. `Running` 且已有评测结果时展示部分 `optimize_result`，持续更新当前最佳 Prompt、指标和已完成迭代；`Success` 后展示最终结果。用户点击“提交新版本”时，前端把优化结果显式保存为 Prompt 草稿。
7. 用户在原 Prompt 编辑器中检查草稿，再调用已有 `drafts/commit` 创建正式版本。优化任务不会自动写草稿，也不会自动发布。

```mermaid
sequenceDiagram
    participant UI as 前端
    participant EXP as 实验接口
    participant OPT as 优化任务接口
    participant P as Prompt接口
    UI->>EXP: 查询成功实验和实验结果
    UI->>OPT: POST optimize_tasks/evaluate
    OPT-->>UI: 基础调用量参考区间
    Note over UI: 展示摘要，等待用户明确确认；返回修改则重新预估
    UI->>OPT: POST optimize_tasks
    OPT-->>UI: optimize_task
    loop Created 或 Running，每2秒
        UI->>OPT: POST optimize_tasks/{task_id}
        OPT-->>UI: 状态、进度、结果
    end
    UI->>P: POST drafts/save（显式应用优化结果）
    UI->>P: POST drafts/commit（用户确认后发布版本）
```

## 2. 优化任务接口清单

| 用途 | Method | Path |
|---|---|---|
| 预估资源 | POST | `/api/prompt/v1/prompts/{prompt_id}/optimize_tasks/evaluate` |
| 创建任务 | POST | `/api/prompt/v1/prompts/{prompt_id}/optimize_tasks` |
| 查询任务 | POST | `/api/prompt/v1/prompts/{prompt_id}/optimize_tasks/{task_id}` |
| 终止任务 | POST | `/api/prompt/v1/prompts/{prompt_id}/optimize_tasks/{task_id}/terminate` |
| 当前 Prompt 的优化列表 | POST | `/api/prompt/v1/prompts/{prompt_id}/optimize_tasks/list` |

旧的 `/api/evaluation/v1/experiments/{expt_id}/prompt_optimizations/**` 路由已经删除。官网的 `prompt_pilot_auth_token/get` 只用于其 PromptPilot 外部 iframe；GCS Loop 使用本地优化引擎和本地结果页，不调用该外部服务，因此不提供伪造的 token 接口。

## 3. 预估与创建的公共参数

```ts
interface PromptOptimizeFieldMapping {
  from_field_name?: string; // 评测集或实验输出字段
  field_name?: string;      // Prompt变量名；输出映射固定为 output/actual_output
  const_value?: string;
}

interface OptimizeTaskParams {
  workspace_id: string;
  target_type?: 'Prompt';
  target_version: string;
  dataset_type: 'Experiment';
  related_eval_set_id: string;
  related_eval_set_version_id: string;
  related_expt_id: string;
  selected_item_id_list: string[]; // 20～500个实验 item_id
  eval_set_to_target: PromptOptimizeFieldMapping[];
  eval_set_to_reference?: PromptOptimizeFieldMapping;
  eval_set_to_actual_output: PromptOptimizeFieldMapping;
  engine?: 'Ark';
  optimize_factor?: number; // 0～1，默认0.5
  optimize_task_type?: 'Score';
}
```

映射示例：

```json
{
  "workspace_id": "7670078211023175681",
  "target_type": "Prompt",
  "target_version": "0.0.4",
  "dataset_type": "Experiment",
  "related_eval_set_id": "7671000000000000001",
  "related_eval_set_version_id": "7671000000000000002",
  "related_expt_id": "7675204169145253889",
  "selected_item_id_list": ["7675000000000000001", "7675000000000000002"],
  "eval_set_to_target": [
    {"from_field_name": "question", "field_name": "query"}
  ],
  "eval_set_to_reference": {
    "from_field_name": "reference_answer",
    "field_name": "output"
  },
  "eval_set_to_actual_output": {
    "from_field_name": "actual_output",
    "field_name": "actual_output"
  },
  "engine": "Ark",
  "optimize_factor": 0.5,
  "optimize_task_type": "Score"
}
```

上述 JSON 仅展示字段结构，样本列表做了简写，不能原样提交。实际 `selected_item_id_list` 必须包含 20～500 个真实实验结果的 `item_id`；现有表格适配数据从 `row.groupID` 取值，不是展示行号或实验 ID。

`eval_set_to_target` 必须完整覆盖 Prompt 的全部变量；没有参考答案时省略 `eval_set_to_reference`。

## 4. 预估资源

### 4.1 请求与响应

```http
POST /api/prompt/v1/prompts/{prompt_id}/optimize_tasks/evaluate
Content-Type: application/json
```

请求体使用上一节公共参数，与随后创建任务的业务参数完全一致。沿用当前登录 Cookie 和 `StoneEvaluationApi` 请求封装；不要在组件中重复拼接 `/promptApi` 前缀。

响应示例：选择 20 条样本、`optimize_factor=0.5` 时，当前基础算法返回：

```json
{
  "min_total_resource_usage": "21",
  "max_total_resource_usage": "126",
  "code": 0,
  "msg": ""
}
```

| 字段 | 传输类型 | 前端用途 |
|---|---|---|
| `min_total_resource_usage` | i64 字符串 | 基础参考区间起点 |
| `max_total_resource_usage` | i64 字符串 | 基础参考区间终点，不是严格执行上限 |
| `code` / `msg` | 业务状态 / 提示 | `code !== 0` 时不进入确认、不创建任务 |

预估成功后进入同一个创建 Modal 的 `resource_confirm` 视图。此时任务尚未创建，只有用户点击“确认并开始优化”才调用第 5 节接口。只查看预估或返回修改，不应产生模型生成请求或优化任务记录。

### 4.2 当前口径与界面文案

当前算法为：

```text
N = 选中样本数量
R = 后端按 optimize_factor 确定的最大优化轮数
基础参考区间 = (N + 1) ～ (N + 1) × R
```

例如当前 `optimize_factor=0.5` 对应最多 6 轮，20 条样本的基础参考区间为 21～126。公式只用于解释现有实现，前端必须展示接口返回值，不自行复制公式计算。

**重要限制：现有算法未完整计入每条样本重新执行 Prompt、多评估器评分和重试的模型调用。实际调用量可能高于返回区间，尤其不能把 `max_total_resource_usage` 标注成“最多调用次数”或执行配额。**

推荐主文案：“基础调用量参考区间：21～126 次（参考）”。紧邻主数值展示说明：“当前为简化预估，不是调用上限。实际调用量可能更高；不代表 Token、费用或耗时。”

GCS Loop 不做积分扣费。本接口不返回价格、Token、耗时、优化器模型名称或精确轮次。不要把字段名里的 `credit` 显示为积分，不要把原 Prompt 的被测模型当作优化器模型，也不要在前端写死 122B 或推算优化轮数。

`engine='Ark'` 仍是当前接口要求的兼容字段，不表示使用方要接入 Ark 收费服务；不要因实际部署为 vLLM 就改传 `vllm`，也不要新增不存在的 `model_id` 请求字段。优化器专用模型由后端部署配置决定。

### 4.3 从预估到确认创建的字段映射

| 预估响应 | 创建请求 | 处理要求 |
|---|---|---|
| `min_total_resource_usage` | `estimate_resource_usage.min_credit_usage` | 原样传递 i64 字符串 |
| `max_total_resource_usage` | `estimate_resource_usage.max_credit_usage` | 原样传递 i64 字符串 |
| 本次预估所用的公共参数 | 同名创建参数 | 使用冻结快照，不能读取用户修改后的新参数却带上旧预估值 |

实际调用顺序：

```text
点击“创建任务”
  → 校验 20～500 条样本、Prompt 版本和字段映射
  → 冻结本次请求参数
  → POST .../optimize_tasks/evaluate
  → 校验业务成功、两个范围字段完整且为非负整数字符串、起点不大于终点
  → 展示 resource_confirm（此处停止，等待用户）
  → 点击“确认并开始优化”
  → POST .../optimize_tasks，带同一份参数与预估字段
  → 校验 optimize_task.id 与 optimize_target.target_id
  → 跳转既有任务页
```

前端修改示意（不是完整组件替换代码）：

```ts
// 第一段：复用现有参数构造和校验，只预估，不创建。
const requestSnapshot = structuredClone({
  ...commonParams,
  prompt_id: promptId,
});
const estimateRes =
  await StoneEvaluationApi.EstimatePromptOptimizeTaskResourceUsage(
    requestSnapshot,
  );
// 复用统一请求拦截器校验 HTTP / code；并检查两个范围字段完整、合法。
setEstimateConfirmation({
  requestSnapshot,
  minUsage: estimateRes.min_total_resource_usage,
  maxUsage: estimateRes.max_total_resource_usage,
});
setStep('resource_confirm');
// 此处不能继续调用 CreatePromptOptimizeTask。

// 第二段：仅在用户点击“确认并开始优化”的回调中执行。
const confirmation = estimateConfirmation;
if (!confirmation || submitting) return;
const resp = await StoneEvaluationApi.CreatePromptOptimizeTask({
  ...confirmation.requestSnapshot,
  estimate_resource_usage: {
    min_credit_usage: confirmation.minUsage,
    max_credit_usage: confirmation.maxUsage,
  },
});
// 成功后沿用现有 handleClose / navigate 和任务轮询逻辑。
```

两个回调都应有 Loading/防重复提交处理；不要只输出 `console.error`。预估失败展示后端 `msg`，保留原输入；预估字段缺失、非法或范围倒置时显示“预估结果异常，请重试”，不按 0 次处理，不继续创建。

返回修改、切换实验/版本、调整样本或映射后，清空旧预估；下一次点击“创建任务”重新请求。关闭弹窗时取消或忽略未完成的预估响应。创建超时不能自动重发，应先提示用户在 Prompt 优化列表确认是否已创建，当前接口没有供本弹窗使用的创建幂等键。

## 5. 创建任务

```http
POST /api/prompt/v1/prompts/{prompt_id}/optimize_tasks
Content-Type: application/json
```

请求体在公共参数基础上增加预估结果：

```json
{
  "...": "与预估请求相同",
  "estimate_resource_usage": {
    "min_credit_usage": "21",
    "max_credit_usage": "126"
  }
}
```

成功响应字段为 `optimize_task`。创建接口立即返回，任务通常处于 `Created`；不能等待任务结束后才跳转。

## 6. 查询任务和轮询

```http
POST /api/prompt/v1/prompts/{prompt_id}/optimize_tasks/{task_id}
Content-Type: application/json

{"workspace_id":"7670078211023175681"}
```

仅在 `Created`、`Running` 时每 2 秒轮询；进入 `Success`、`Failed` 或 `Terminated` 后停止。

主要返回结构：

```ts
interface PromptOptimizeTask {
  id?: string;
  task_name?: string;
  status?: 'Created' | 'Running' | 'Success' | 'Failed' | 'Terminated';
  stage?: 'Preparing' | 'Analyzing' | 'Optimizing' | 'Evaluating' | 'Finalizing' | 'Completed';
  progress?: number;
  error_message?: string;
  optimize_target?: {
    target_id?: string;
    target_name?: string;
    target_key?: string;
    target_version?: string;
    target_type?: string;
  };
  optimize_task_data_set?: {
    dataset_type?: string;
    related_eval_set_id?: string;
    related_eval_set_version_id?: string;
    related_expt_id?: string;
    selected_item_id_list?: string[];
    eval_set_to_target?: PromptOptimizeFieldMapping[];
    eval_set_to_reference?: PromptOptimizeFieldMapping;
    eval_set_to_actual_output?: PromptOptimizeFieldMapping;
    estimate_resource_usage?: {
      min_credit_usage?: string;
      max_credit_usage?: string;
    };
  };
  optimize_engine_config?: {
    engine?: string;
    optimize_factor?: number;
    balance_mode?: 'EffectFirst' | 'CostEffectiveFirst';
    optimize_task_type?: string;
  };
  optimize_result?: {
    optimized_prompt_message_list?: unknown[];
    optimized_tool_list?: unknown[];
    baseline_metrics?: unknown;
    best_metrics?: unknown;
    iterations?: unknown[];
    best_iteration?: number;
    sample_results?: PromptOptimizationSampleEvaluation[];
  };
}
```

`Running` 状态下，只要后端已经完成基线分析或至少一轮候选评测，详情接口就会返回当前可用的 `optimize_result`：

- `optimized_prompt_message_list`：当前最佳 Prompt；
- `baseline_metrics`：源 Prompt 的基线指标；
- `best_metrics`：当前选中结果的指标，可能仍是源 Prompt 的基线；
- `best_iteration`：选中轮次，`0` 表示保留源 Prompt，正整数表示选中该轮候选；
- `sample_results`：与当前选中 Prompt、`best_metrics` 对应的回答和评分，结果页直接使用此字段；
- `iterations`：各轮候选及执行明细，用于轮次查看和失败排查，不用于前端重新选择最佳轮次。

任务刚进入 `Running`、尚未产生任何指标时，`optimize_result` 可以为空。前端应继续按 2 秒间隔轮询，不能把空结果当作任务失败。

## 7. 终止任务

```http
POST /api/prompt/v1/prompts/{prompt_id}/optimize_tasks/{task_id}/terminate
Content-Type: application/json

{"workspace_id":"7670078211023175681"}
```

仅 `Created`、`Running` 状态可终止。成功响应返回最新的 `optimize_task`，其 `status` 为 `Terminated`；对已经是 `Terminated` 的任务重复调用仍成功。`Success`、`Failed` 等其他终态不能再终止。

## 8. 当前 Prompt 的优化任务列表

```http
POST /api/prompt/v1/prompts/{prompt_id}/optimize_tasks/list
Content-Type: application/json

{
  "workspace_id": "7670078211023175681",
  "status": ["Created", "Running", "Success", "Failed", "Terminated"],
  "name": "",
  "relation_type": "",
  "page_num": 1,
  "page_size": 20
}
```

响应字段为 `optimize_tasks` 和 `total`。Prompt 详情页“优化”标签只能使用这个 Prompt 级接口，不能再按实验 ID 查询。

## 9. 将结果应用到草稿并提交版本

官网没有独立的 `apply_to_draft` 优化接口。`Success` 后，前端取：

- `optimize_result.optimized_prompt_message_list`
- `optimize_result.optimized_tool_list`
- 源 Prompt 版本原有的模型配置、MCP、工具调用配置等

组合成已有 `PromptDraft`，调用：

```http
POST /api/prompt/v1/prompts/{prompt_id}/drafts/save
Content-Type: application/json

{
  "prompt_draft": {
    "draft_info": {"base_version": "0.0.4"},
    "detail": {
      "prompt_template": {
        "messages": ["使用 optimize_result.optimized_prompt_message_list"],
        "template_type": "normal"
      },
      "model_config": {},
      "tools": [],
      "tool_call_config": {},
      "mcp_config": {}
    }
  }
}
```

保存成功后跳转 Prompt 编辑器。用户确认版本信息后才调用：

```http
POST /api/prompt/v1/prompts/{prompt_id}/drafts/commit
Content-Type: application/json

{
  "commit_version": "0.0.5",
  "commit_description": "基于评测实验优化",
  "label_keys": []
}
```

不要在任务完成时自动保存草稿；不要把 `drafts/save` 显示成“发布成功”；只有 `drafts/commit` 成功才产生新版本。

## 10. Swagger

- UI：`http://172.18.36.230:8082/api-docs`
- JSON：`http://172.18.36.230:8082/api-docs/openapi.json`

Swagger 中应只出现本文件列出的五个 `optimize_tasks` 接口，不应再出现旧 `prompt_optimizations` 路由。

## 11. 执行并发与评分说明

接口及轮询方式不变，前端不需要传并发参数。部署配置位于 `release/deployment/docker-compose/.env.local`：

- `COZE_LOOP_PROMPT_OPTIMIZATION_WORKERS=6`：同时运行的优化任务数。
- `COZE_LOOP_PROMPT_OPTIMIZATION_SAMPLE_CONCURRENCY=4`：每个任务每一轮同时评估的样本数，默认 4，范围 1–32；设置 1 即串行。修改后重新创建 app 容器生效。

轮次仍依次执行，每条样本内先运行 Prompt，再逐个运行评估器。样本可乱序完成，但返回的样本结果顺序不变，进度按完成数量递增。两个并发配置共同决定上游压力；当前上限是 6×4 条样本链路，并非只增加任务数就能加速单个任务。

评估器不再从 `reasoning_content` 猜测评分，也不接受被 Token 上限截断的输出。模型评估器通过已有 `evaluation.yaml / evaluator_prompt_mapping` 选择输出解析协议；当前 122B 使用结构化工具评分。智能优化要求评分为 0–1 的有限数值；缺失、越界评分会报错，不会截断成 1 或计作成功。通用评估器在智能优化之外仍可使用自定义评分尺度。

历史错误评分不会被自动改写。已有错误优化结果应重新创建优化任务；若源实验本身存在错误评分，应先重新运行实验。应用服务重启时，未完成任务会重新排队执行，并非从样本断点续跑。

## 12. 优化结果明细对接

### 12.1 请求不变

继续调用第 6 节的任务详情接口，读取响应 `optimize_task.optimize_result`。不新增接口，不需要前端补传 User 消息、历史会话或运行参数；后端按源实验的执行输入和字段映射回放候选，并按原评估器映射对新回答评分。

本次新增两个响应字段，已同步到 Thrift IDL 和 OpenAPI 定义：

| 字段 | 类型 | 界面用途 |
| --- | --- | --- |
| `optimize_result.best_iteration` | 可选整数 | 明确最终选中轮次；`0` 为保留原版，`1` 起为候选轮次 |
| `optimize_result.sample_results` | 可选数组 | 结果表格的唯一数据源；同时包含原回答、选中回答及两侧评分 |

`optimized_prompt_message_list`、`best_metrics`、`best_iteration` 和 `sample_results` 属于同一份选中结果。不能继续对 `iterations` 按平均分排序后自行取样本明细，否则会把不同结果拼到一起。

样本明细类型：

```ts
interface PromptOptimizationSampleEvaluation {
  item_id?: string;
  turn_id?: string;
  variables?: Record<string, string>;
  reference_answer?: string;
  original_answer?: string;
  optimized_answer?: string;
  original_score?: number;
  optimized_score?: number;
  original_evaluator_scores?: Record<string, number>;
  optimized_evaluator_scores?: Record<string, number>;
  original_evaluator_reasons?: Record<string, string>;
  optimized_evaluator_reasons?: Record<string, string>;
  error_message?: string;
}
```

### 12.2 页面字段对应

| 结果页区域 | 使用字段 |
| --- | --- |
| 左侧原 Prompt | 按 `optimize_target.target_version` 查询源版本完整配置 |
| 右侧选中 Prompt | `optimize_result.optimized_prompt_message_list` |
| 顶部原评分、选中评分 | `baseline_metrics.average_score`、`best_metrics.average_score` |
| 全部回答及上升、下降、不变计数 | `best_metrics.sample_count`、`improved_count`、`regressed_count`、`unchanged_count` |
| 表格行 | `optimize_result.sample_results`，以 `item_id + turn_id` 标识同一条样本 |
| 优化前、选中后模型回答 | 行内 `original_answer`、`optimized_answer` |
| 综合得分变化 | 行内 `original_score`、`optimized_score` |
| 评估器得分与原因 | 行内两组 `*_evaluator_scores`、`*_evaluator_reasons`，按评估器版本 ID 对齐 |
| 轮次详情中的失败行 | `iterations[n].sample_results[m].error_message` |

前端最小取值方式：

```ts
const result = response.optimize_task?.optimize_result;
const rows = result?.sample_results ?? [];
const retainedOriginal = result?.best_iteration === 0;
const label = retainedOriginal ? '保留原 Prompt' : '智能优化 Prompt';
// 不使用 iterations.sort(...)[0].sample_results 作为最终结果。

function scoreDelta(row: PromptOptimizationSampleEvaluation) {
  if (row.error_message || row.original_score == null || row.optimized_score == null) {
    return null; // 未评分或执行失败，不属于“评分不变”
  }
  return row.optimized_score - row.original_score;
}
```

`0` 分是有效评分，显示时使用 `score ?? '—'`，不能使用 `score || '—'`。过滤上升、下降、不变时，先排除 `scoreDelta` 为 `null` 的行；比较容差使用 `1e-9`，与后端保持一致。评分缺失显示“未评分”，有 `error_message` 时展示错误原因，不把缺失评分补成 `0`。

### 12.3 无提升和失败状态

- `status === 'Success'` 且 `best_iteration === 0`：显示“优化已完成，未找到更优候选，保留原 Prompt”。右侧标题改为“保留原 Prompt”，回答和评分采用后端返回的原实验基线明细，两侧相同是正常结果；不显示虚假的提升标识，隐藏或禁用“提交新版本”。
- `status === 'Success'` 且 `best_iteration > 0`：正常展示选中候选的回答和评分，保留原有显式应用草稿、再提交版本的流程。
- `status === 'Failed'`：展示任务 `error_message` 并停止轮询。若有 `optimize_result`，它是失败前保留的最佳结果，可用于排查，不代表本次优化成功，不显示提交按钮。候选执行或评分错误不再作为“无提升”继续累计到成功。
- `status === 'Running'`：可以展示当前最佳快照，但不宣称已经优化完成；选中轮次尚为 `0` 时使用“当前保留原版”。

某一轮执行失败后，`iterations` 可保留已开始样本的错误和已取得回答；未执行条目可能为 `null`。该轮指标的 `average_score` 缺失，不能按 `0` 分展示或纳入最佳轮次比较。

历史任务没有存下的模型回答不能自动恢复。若 `best_iteration` 或最终 `sample_results` 缺失，显示“该历史任务暂无有效结果明细，请重新创建优化任务”，不要回退到对候选轮次排序。后端修复不会改写旧任务，也不会自动重跑；源实验本身正确时不需要修改数据或重跑源实验。

### 12.4 前端修改位置和验收

当前仓库前端的对应位置，供独立前端工程参考，本次未修改这些文件：

- `frontend/packages/loop-pages/prompt-pages/src/pages/optimization/SuccessStatus.tsx`：删除自行选择最高分候选的逻辑，改用根级 `sample_results`，增加 `best_iteration === 0` 的提示和提交按钮状态。
- 同目录 `sample-detail-section.tsx`：筛选逻辑不把缺失评分当 `0`，统计使用同一份 `best_metrics`。
- 同目录 `helpers.tsx`：展示行错误与“未评分”，保留有效的 `0` 分。

验收至少覆盖：有提升时右侧 Prompt、回答、评分均来自选中轮次；无提升时原版明细完整；模型执行错误时任务失败而不是成功；评分缺失不计入不变；有效 `0` 分正常显示；刷新任务后返回的选中结果不变。
