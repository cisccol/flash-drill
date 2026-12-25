# Smart Mistake Book AI Gateway v1

The gateway accepts UTF-8 JSON and returns JSON. Use HTTPS outside local development. Swagger UI is available at `/docs` and the generated OpenAPI document at `/openapi.json`. The [shared schemas](../contracts/) use JSON Schema Draft 2020-12. Validate HTTP bodies against `#/$defs/request` and `#/$defs/response` within each endpoint's schema document.

## Authentication and daily quota

Send both headers on `/v1/*` requests. `GET /health` is public.

| Header | Value |
| --- | --- |
| `X-App-Token` | One trial access code from the gateway's comma-separated `APP_ACCESS_CODES`. |
| `X-Device-Id` | The anonymous ID generated once per app installation. A UUID works. Accepted values use 1–128 ASCII letters, digits, periods, underscores, or hyphens. |
| `Content-Type` | `application/json` for POST bodies. |

The gateway meters requests independently per device and endpoint. A request with valid credentials and device ID counts once when admitted, including when body validation or the upstream call fails. Chunking and upstream schema retries use the same admission. Limits reset at 00:00 UTC and are kept in memory for a single gateway process. A restart resets that process's counters. Run one worker per quota instance.

| Response header | Meaning |
| --- | --- |
| `X-Request-Id` | Gateway-generated request UUID. Errors include the same ID in the body. |
| `X-RateLimit-Limit` | Daily limit on an authenticated, metered request with a valid device ID. |
| `X-RateLimit-Remaining` | Admissions left today for that device and endpoint, after this request. |
| `Retry-After` | Seconds until the next UTC day, returned with `429`. |
| `Cache-Control` | `no-store` on `/v1/*` responses. |

## Errors

```json
{"error":{"code":"unauthorized","message":"Missing or invalid app token.","request_id":"d9106c15-45dd-4f0a-a094-ee70c1a29d8d"}}
```

| HTTP | Machine-readable `error.code` | Condition |
| --- | --- | --- |
| 400 | `invalid_device_id` | Device header is missing or invalid after token validation. |
| 401 | `unauthorized` | Access header is missing or invalid. |
| 404 | `not_found` | Unrecognized endpoint. |
| 405 | `method_not_allowed` | HTTP method is unsupported at this path. |
| 422 | `validation_error` | JSON is malformed or a request field fails validation. |
| 429 | `rate_limit_exceeded` | Device has reached its daily allowance for the endpoint. |
| 500 | `internal_error` | Unexpected gateway error. |
| 502 | `invalid_provider_response` | Model output still fails validation after one retry. |
| 502 | `provider_unavailable` | Upstream request failed. |
| 504 | `provider_timeout` | Upstream request exceeded its time limit. |

## Shared field conventions

- `stage` uses `primary`, `junior_high`, `senior_high`, `university`, or `other`.
- `subject` is a nonblank string. Built-in identifiers include `math`, `physics`, `chemistry`, `english`, `chinese`, `biology`, `history`, `geography`, `politics`, `cs`, `economics`, and `other`. Custom course names such as `高等数学上` are accepted.
- `question_type` uses `single_choice`, `multi_choice`, `judge`, `fill_blank`, `short_answer`, or `essay`. Use `short_answer` for calculations, proofs, and brief explanations.
- `difficulty` is an integer from 1 to 5. `exam_weight` is an integer from 1 to 3 (recognition, frequent, core).
- `options` is an ordered list of strings without letter prefixes. Use `[]` for non-choice items. `answer` is a string. Use `"A"` for a single choice, `"A,C"` for multiple choices, and `"true"` or `"false"` for a judge item. Other types use the answer text, with LaTeX where needed.
- Use Markdown with inline `$...$` or display `$$...$$` for formulas in study text. The gateway normalizes common alternate math delimiters in model output.
- `existing_tags` accepts up to 60 local names, preferably from the relevant subject. The gateway prefers these spellings when output names normalize to a match. Normalization applies Unicode NFKC, case folding, and whitespace removal.
- Images are padded standard base64 strings of JPEG, PNG, or WebP bytes. Send the encoded bytes without a data URL prefix. Crop single questions and compress images before encoding.
- Gateway request and response objects reject undeclared fields. Optional lists shown with an empty default in the schema can be omitted on requests.

## Endpoints

| Method and path | Success | Default daily quota |
| --- | --- | --- |
| `GET /health` | 200 | Public |
| `POST /v1/ocr/analyze` | 200 | 30 |
| `POST /v1/variants/generate` | 200 | 20 |
| `POST /v1/knowledge/extract` | 200 | 10 |
| `POST /v1/knowledge/quiz` | 200 | 20 |
| `POST /v1/bank/classify` | 200 | 20 |

### GET /health

Returns `{"status":"ok"}` while the gateway can serve requests. The probe makes no upstream model call.

### POST /v1/ocr/analyze

Send `image_base64` with one cropped question, optional `stage_hint` and `subject_hint`, and optional `existing_tags`.

Returns `stage`, `subject`, `question_type`, `difficulty`, `stem`, `options`, `answer`, `analysis`, `knowledge_tags`, `has_figure`, and `confidence_note`. Each tag has `name` and `is_existing`. Review `confidence_note` before saving an OCR result. An undetermined answer or analysis may be an empty string. [OCR schema](../contracts/ocr_analyze.schema.json)

### POST /v1/variants/generate

Send `source_mistake` with `stage`, `subject`, `question_type`, `difficulty`, and `stem`. Its optional fields are `options`, `answer`, `analysis`, `knowledge_tags` (strings), and `has_figure` (defaults to false). Include `count` (1–5) and optionally `difficulty_target` and `existing_tags`.

```json
{
  "source_mistake": {
    "stage": "junior_high", "subject": "math", "question_type": "short_answer",
    "difficulty": 2, "stem": "Solve $2x+3=11$.", "answer": "$x=4$",
    "knowledge_tags": ["一元一次方程"]
  },
  "count": 2,
  "difficulty_target": 2
}
```

Returns `variants` with exactly the requested count. Each variant contains `stem`, `question_type`, `difficulty`, `options`, `answer`, `analysis`, `verification_steps`, `knowledge_tags` (strings), `reuse_original_figure`, and `ai_model_used`. If `reuse_original_figure` is true, display the locally stored source figure with the variant. [Variant schema](../contracts/generate_variants.schema.json)

### POST /v1/knowledge/extract

Send `stage`, `subject`, `material_title`, `source_type`, and optionally `existing_tags`. For `paste_text`, `markdown`, `txt`, or `excel`, include `text_content`. Parse spreadsheets locally and send the relevant rows as text. For `image_outline`, send 1–5 images in reading order in `images_base64` and optionally add supporting `text_content`.

Returns `extracted_tags`, `chunk_count`, and `ai_model_used`. Each tag has `name`, `parent_name` (null at the top level), `summary`, `exam_weight`, and `suggested_question_types`. The gateway splits long text by section and paragraph and merges duplicate names across chunks. All images go in order with the first chunk. In mixed image/text mode `ai_model_used` identifies the vision model used for that chunk. [Extraction schema](../contracts/knowledge_extract.schema.json)

### POST /v1/knowledge/quiz

Send `stage`, `subject`, `knowledge_items` (1–5, each with `name`, `summary`, and `exam_weight`), a nonempty `question_types` list, `difficulty`, and `count` (1–10).

Returns `questions` with exactly the requested count. Each question has `source_tag_name`, `question_type`, `difficulty`, `stem`, `options`, `answer`, `analysis`, `verification_steps`, `knowledge_tags` (strings), and `ai_model_used`. `source_tag_name` identifies a selected item and each question is designed to be answerable from its text and formulas. [Quiz schema](../contracts/knowledge_quiz.schema.json)

### POST /v1/bank/classify

Send `questions` (1–10) and optionally `existing_tags`. Every input requires `stem`. A partial item may also supply `external_id`, `stage`, `subject`, `question_type`, `difficulty`, `options`, `answer`, `analysis`, and `knowledge_tags` (strings).

Returns `classifications` in input order and `ai_model_used`. Each classification contains `index` (zero-based input position), `stage`, `subject`, `question_type`, `difficulty`, and `knowledge_tags`. Merge the metadata back into the source item using `index`. The gateway preserves supplied classification fields. [Bank schema](../contracts/question_import.schema.json)

## Import templates

- The question bank sample is a JSON array of complete items. Validate the file against `#/$defs/import_file`, or individual items against `#/$defs/import_item` in the bank schema. Items require `stage`, `subject`, `question_type`, `difficulty`, `stem`, and `answer`. Send partial items for classification if metadata needs filling in. [Question bank sample](import-templates/questions_sample.json)
- The Markdown outline is grouped by class or subject. Select a course section and pass it as `text_content` using `source_type: "markdown"`. [Markdown outline](import-templates/knowledge_outline_sample.md)
- The JSON outline contains prestructured `materials`, each with course metadata and knowledge cards. A client can read those cards directly. For quiz generation, project each selected card to `name`, `summary`, and `exam_weight`. [JSON outline](import-templates/knowledge_outline_sample.json)

## Local and live operation

From `services/ai-gateway`, create a local environment. The example config runs deterministic mock fixtures and makes no upstream calls.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install '.[test]'
cp .env.example .env
.venv/bin/python -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --no-access-log
```

Alternatively, after creating `.env`, run `docker compose up --build` from that directory. The Compose port is bound to localhost. In live mode, set `AI_PROVIDER_MODE=openai_compat` and supply both server-side model API keys. The example config uses Bailian for vision and DeepSeek for text, with comments for switching text to Bailian Qwen. Use a private app access code for live service. In live mode the gateway forwards necessary study data to the configured upstream service. Gateway requests and responses are processed in memory, and the gateway does not log or store study content.
