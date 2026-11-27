SET NAMES utf8mb4;

-- Configure the seeded text-evaluation templates, not user evaluators or versions.
-- This file runs after evaluator_template.sql for fresh and existing databases.
-- Keep the image-understanding template unchanged: this vLLM is text-only.
START TRANSACTION;

UPDATE `evaluator_template`
SET `metainfo` = JSON_SET(
    CONVERT(`metainfo` USING utf8mb4),
    '$.model_config.model_id', 122,
    '$.model_config.model_name', 'Qwen3.5-122B-A10B-GPTQ-Int4'
)
WHERE `space_id` = 7565071389755228204
  AND `evaluator_type` = 1
  AND `deleted_at` IS NULL
  AND `id` IN (
    7566895595357470722, 7567662337339949057, 7567662766564048897,
    7567662767532933121, 7567662768254353409, 7567662769118380034,
    7567662769944657921, 7567662770733187073, 7567662781101506562,
    7567662785681686530, 7567662789448171521, 7567662793059467266,
    7567662800252698625, 7567662803801079809, 7567662807005528066,
    7567662811673788418, 7567662818254651393, 7567662827746361345,
    7567662831860973570, 7567662835388383233
  )
  AND JSON_UNQUOTE(JSON_EXTRACT(CONVERT(`metainfo` USING utf8mb4), '$.model_config.model_id')) = '1';

-- Qwen3.5's serving chat template requires a User message, including tool calls.
-- Preserve the System prompt and any existing User message; never append twice.
UPDATE `evaluator_template`
SET `metainfo` = JSON_ARRAY_APPEND(
    CONVERT(`metainfo` USING utf8mb4),
    '$.message_list',
    JSON_OBJECT(
        'role', 2,
        'content', JSON_OBJECT(
            'content_type', 'Text',
            'format', 1,
            'text', '请按上述评分标准评估当前样本，调用 eval 工具返回 reason 和数值类型的 score。'
        )
    )
)
WHERE `space_id` = 7565071389755228204
  AND `evaluator_type` = 1
  AND `deleted_at` IS NULL
  AND `id` IN (
    7566895595357470722, 7567662337339949057, 7567662766564048897,
    7567662767532933121, 7567662768254353409, 7567662769118380034,
    7567662769944657921, 7567662770733187073, 7567662781101506562,
    7567662785681686530, 7567662789448171521, 7567662793059467266,
    7567662800252698625, 7567662803801079809, 7567662807005528066,
    7567662811673788418, 7567662818254651393, 7567662827746361345,
    7567662831860973570, 7567662835388383233
  )
  AND JSON_UNQUOTE(JSON_EXTRACT(CONVERT(`metainfo` USING utf8mb4), '$.model_config.model_id')) = '122'
  AND JSON_CONTAINS(
      JSON_EXTRACT(CONVERT(`metainfo` USING utf8mb4), '$.message_list'),
      JSON_OBJECT('role', 2)
  ) = 0;

COMMIT;
