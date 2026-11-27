# 评测实验状态展示与重试对接说明

实验列表和详情页应区分“全部成功”“已完成但部分样本失败”和“任务失败”。例如 30 条样本中成功 27 条、失败 3 条且没有待执行或执行中的样本，应显示“已完成（部分失败）”，不能让用户误以为全部结果都失败。

本次只修改后端查询返回的说明，不修改前端代码，不增加接口、状态码或数据库字段。后端保留 `status = 12`，避免影响现有重试、筛选和任务调度；前端需要结合 `status` 和 `expt_stats` 调整展示。

## 接口与字段

服务地址：`http://172.18.36.230:8082`。沿用浏览器登录态和现有 `/promptApi` 代理；只有 HTTP 成功且响应 `code === 0` 才算请求成功。

| 用途 | 方法 | 路径 |
| --- | --- | --- |
| 实验列表，包括 Prompt 关联实验列表 | POST | `/api/evaluation/v1/experiments/list` |
| 实验详情和状态刷新 | POST | `/api/evaluation/v1/experiments/batch_get` |
| 重试失败和未执行的样本 | POST | `/api/evaluation/v1/experiments/{expt_id}/retry` |

详情请求示例，所有 ID 均作为字符串传递：

```json
{
  "workspace_id": "7670078211023175681",
  "expt_ids": ["7707202001888608257"]
}
```

列表和详情响应的 `experiments[]` 包含以下相关字段，其他字段省略：

```json
{
  "code": 0,
  "msg": "",
  "experiments": [
    {
      "id": "7707202001888608257",
      "expt_type": 1,
      "status": 12,
      "status_message": "评测已完成，部分样本执行失败（成功 27 条，失败 3 条）；成功结果已保留，可重试失败及未执行的样本。",
      "expt_stats": {
        "success_turn_cnt": 27,
        "fail_turn_cnt": 3,
        "pending_turn_cnt": 0,
        "processing_turn_cnt": 0,
        "terminated_turn_cnt": 0
      }
    }
  ]
}
```

`expt_stats` 的上述计数在当前接口中来自样本级统计，虽然字段名沿用 `turn_cnt`，此处不要解释成模型调用次数或 Token 数。多轮样本中某一轮执行失败也可能使该样本计入失败。

后端仅对非在线实验的已结束混合结果补充上述 `status_message`，且不会覆盖已有的具体任务异常。历史实验在重新查询时也可获得说明，无需重新评测。成功样本、得分和状态值均不修改。

## 前端状态判断

使用已有 `Experiment` 数据，不需要额外请求或解析中文 `status_message`。该字段适合展示悬浮提示或说明，不作为机器判断条件。

```ts
import { type Experiment, ExptStatus, ExptType } from '@cozeloop/api-schema/evaluation';

function isPartialFailure(experiment: Experiment): boolean {
  const stats = experiment.expt_stats;
  if (
    experiment.status !== ExptStatus.Failed ||
    experiment.expt_type === ExptType.Online ||
    !stats
  ) {
    return false;
  }

  const success = Number(stats.success_turn_cnt ?? 0);
  const failed = Number(stats.fail_turn_cnt ?? 0);
  const total = Number(experiment.total_item_count ?? 0);
  return (
    success > 0 && failed > 0 &&
    stats.pending_turn_cnt === 0 &&
    stats.processing_turn_cnt === 0 &&
    stats.terminated_turn_cnt === 0 &&
    (total <= 0 || success + failed === total)
  );
}
```

`total_item_count` 在部分实验中未提供或为 0，此时使用现有五项计数判断；有明确总数时必须与成功加失败数一致，避免统计尚未更新就宣称全部完成。统计缺失时保留原状态，不凭已有几条结果猜测任务完成。

| 条件 | 标签 | 样式与行为 |
| --- | --- | --- |
| `status = 11` | 已完成 | 绿色；保留现有操作 |
| `isPartialFailure(experiment)` | 已完成（部分失败） | 黄色警告；显示成功和失败数，保留重试按钮 |
| `status = 12` 且不符合部分失败条件 | 失败 | 红色；保留原异常说明和重试入口 |
| `status = 2 / 3 / 21` | 待执行 / 进行中 / 进行中 | 沿用现有展示，不因部分样本已产生结果而提前结束 |
| `status = 13 / 14 / 15` | 已终止 / 系统终止 / 终止中 | 保持独立语义，不能转成“已完成（部分失败）” |

注意以下边界：

- 标签仅说明样本执行结果。已有具体 `status_message` 必须继续展示，不能因为出现部分成功结果就隐藏任务异常。
- 评分为 0 或低分不等于执行失败。模型调用、评估器解析等执行环节出错才属于此处的失败，不能按得分推导样本状态。
- “部分失败”是展示层分类，不把响应中的 `status` 改成 11，也不增加一个数值枚举。筛选仍使用 12，可将筛选项文案标为“失败或部分失败”；不能直接发送一个新的“部分失败”筛选值。
- 详情的数据表保留失败样本的红色标记和具体错误，其他成功样本及得分照常显示。
- 此次不改变智能优化的实验准入条件。后端仍要求源实验 `status = 11`；“部分失败”不能绕过校验直接用于创建优化任务。

## 前端修改位置

共用组件 `frontend/packages/loop-components/evaluate-components/src/components/experiments/previews/experiment-run-status.tsx` 已接收 `experiment`，在此统一计算标签名称、图标、颜色和悬浮说明即可。不要把 `ExptStatus.Failed` 的静态文案整体替换为“部分失败”，否则全失败的任务也会被误标。

以下两处已传入完整实验对象，修改共用组件即可覆盖；列表状态列可适当加宽以容纳新标签：

- 列表：`frontend/packages/loop-components/evaluate-components/src/hooks/use-experiment-list-columns/utils.tsx`。
- 详情：`frontend/packages/loop-modules/evaluate/src/pages/experiment/detail/components/experiment-header.tsx`。

筛选器仅有状态值而没有实验统计时，仍使用静态状态映射，不套用单个实验的部分失败判断。

## 重试调用

“仅重试执行失败和未执行的部分”必须显式传 `retry_mode: 2`：

```http
POST /api/evaluation/v1/experiments/7707202001888608257/retry
Content-Type: application/json
```

```json
{
  "workspace_id": "7670078211023175681",
  "retry_mode": 2
}
```

`2 = RetryFailure`，`1 = RetryAll`。后端已支持失败重试，不要为修正文案而把后端的 `RetryAll` 强行解释成失败重试。正常重试只处理符合条件的非成功样本，已有成功结果应保留；若要全部重跑，应提供独立且明确的确认文案。

前端以下两处目前传的是 `ExptRetryMode.RetryAll`，需要改为 `ExptRetryMode.RetryFailure`：

- 列表重试：`frontend/packages/loop-components/evaluate-components/src/hooks/use-experiment-list-columns/utils.tsx` 的 `handleRetry`。
- 详情重试：`frontend/packages/loop-modules/evaluate/src/components/experiment/retry-button.tsx`。

请求成功后刷新列表或详情并沿用原有运行中轮询。不要在前端先清空全部结果；重试过程中以新查询到的状态和统计为准，不继续固定显示上一次的“已完成（部分失败）”。

## 验收

1. 27 成功、3 失败、其余计数均为 0：列表与详情均显示“已完成（部分失败）”，成功的 27 条结果和得分不丢失。
2. 0 成功、30 失败：仍显示红色“失败”，不误标为部分失败。
3. 有待执行、执行中或终止样本，或明确总数与已完成数不符：不显示“已完成（部分失败）”。
4. 全部成功但评分为 0：仍显示“已完成”，不能按低分标记失败。
5. 点击“重试”：网络请求的 `retry_mode = 2`；成功样本不重跑；失败样本全部补跑成功后显示“已完成”。
6. 原有具体错误说明仍可查看；历史混合结果刷新后可获得补充说明，无需重新评测。

接口字段与在线文档入口见 [后端 API 文档与前端对接指南](./api-documentation-guide.md)。
