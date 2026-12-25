# AI 智能错题本 App —— 技术架构与第一版开发方案（v1.1）

> 本文档基于前期需求计划与全部已确认决策整理而成（v1.1 已融入面向大学生期末复习的「课程知识点导入 + 背诵/自测双闭环」），作为第一版（V1）开发的基准蓝图。确认后将按五阶段逐步实现，每阶段独立测试验收。

---

## 一、核心决策对齐总览

| 决策维度 | 第一版确定方案 | 设计考量与演进预留 |
| :--- | :--- | :--- |
| **使用范围与数据存储** | 小范围自用 / 家教学生 / 大学生期末自用试用；**本地优先（SQLite）+ 极简无状态 AI 转发后端** | 免注册登录、离线可刷题、零账号隐私负担；数据层通过 Repository 抽象并保留 UUID / 软删除字段，二期可平滑接入云端同步 |
| **学段与学科范围** | **全学段（小学 / 初中 / 高中 / 大学及考试）+ 多学科通用起步**（数理化英及大学专业课、公共课等） | 不写死单一教材树；靠 AI 自动识别「学段 + 学科 + 知识点 + 题型」并配合**本地已有标签优先复用**机制，防止标签碎片化 |
| **拍照与配图处理** | 手动框选单题裁剪 + 保存原题图 + AI 提取文字与 LaTeX 公式（可人工修正）；含图表时支持框选配图或附原图展示 | 兼顾几何、函数、理化实验图、电路/数据结构图等复杂场景的准确性；在图片预处理管道中预留「自动去手写」插件位 |
| **题库与推荐策略** | **AI 变式题为主 + 自有/授权题库导入（Excel/JSON）为辅** | 解决早期冷启动缺题问题；AI 生成题自动缓存入本地库避免重复消费，自有导入题库在推荐排序中优先级更高 |
| **期末知识点导入（新增）** | **轻量大纲导入 + 背诵/自测双闭环**：支持粘贴复习大纲、导入 TXT/MD/Excel 或拍重点清单图，由 AI 拆成「知识点 + 核心要点卡片」；支持直接**背诵自评**（适配概念/背诵课）或勾选知识点让 **AI 出期末自测题**（做错自动收录错题本） | 精准解决大学生期末「老师划重点各校不同、缺少现成对口题库」的痛点；二期可按需扩展 PDF / Word / PPT 整份课件解析 |
| **刷题作答与判分** | **通用轻量闭环**：选择/判断题自动判分；填空、计算、证明、实验、简答/名词解释、翻译等非选择题纸上/口头作答，查看解析后自评（完全掌握 / 有点模糊 / 不会） | 全学段、全学科统一流畅交互，避免手机键盘输入复杂公式、证明步骤或长段论述的糟糕体验 |
| **AI 路线与后端栈** | 客户端 **Flutter**；轻量后端 **Python (FastAPI) + Docker**；默认国产多模态大模型（阿里云百炼 `qwen3-vl-plus` / 备选豆包视觉）+ 推理模型（DeepSeek `deepseek-flash` / `deepseek-v4-pro` 或百炼统一家族） | 国内手机直连稳定、多学科中文语境好、单次成本极低；统一采用 OpenAI 兼容协议适配器，随时热切换任意模型 |
| **第一版增值能力** | 纳入 **① 智能复习调度（轻量 SM-2 间隔重复，无强制打卡）**、**② 本地数据一键备份与恢复（ZIP 包）**、**③ 错题/重点一键导出 PDF 试卷（空白卷 + 答案页）** | 直接服务线下打印练习、期末冲刺复盘、防本地数据丢失与长期记忆巩固 |

---

## 二、总体技术架构

### 2.1 系统架构图

```mermaid
flowchart TB
    subgraph Mobile["Flutter 移动端 App (Android 优先 / 保留 iOS)"]
        UI["UI 层 (首页 / 错题与知识 / 刷题 / 学情 / 设置)"]
        State["状态与用例层 (Riverpod + Domain UseCases)"]
        MathUI["安全公式渲染引擎 (Markdown + LaTeX 容错降级)"]
        PDF["离线 PDF 试卷导出 (HTML + 本地 KaTeX -> 系统打印/PDF)"]
        Backup["本地 ZIP 备份与恢复引擎"]
        Repo["Repository 抽象层 (预留云同步扩展点)"]
        LocalDB[("Drift / SQLite 本地数据库 (10 张核心表)")]
        Media[("本地图片沙盒 (originals / figures / outlines)")]
    end

    subgraph Gateway["Python FastAPI 轻量 AI 网关 (Docker / 云函数)"]
        Auth["访问口令校验 + 设备每日限额中间件"]
        Router["业务路由 (/ocr-analyze, /variants, /knowledge-extract, /knowledge-quiz, /classify)"]
        Guard["Prompt 模板管理 + Pydantic 结构化校验 + 长文本分段"]
        Adapter["可替换 AI Provider 适配器 (OpenAI 兼容协议)"]
    end

    subgraph Providers["上游 AI 模型服务 (可随时切换)"]
        VL["视觉理解模型 (阿里云百炼 qwen3-vl-plus / 豆包视觉)"]
        Reason["变式题、大纲提炼与出题模型 (DeepSeek flash / v4-pro / Qwen)"]
    end

    UI --> State
    UI --> MathUI
    State --> PDF
    State --> Backup
    State --> Repo
    Repo --> LocalDB
    Repo --> Media
    Backup --> LocalDB
    Backup --> Media

    State -->|"HTTPS + 访问口令 (仅传裁剪图或大纲文本, 网关不落盘)"| Auth
    Auth --> Router
    Router --> Guard
    Guard --> Adapter
    Adapter --> VL
    Adapter --> Reason
```

### 2.2 信息架构整合（保持 4 Tab 极简导航）

为了融入「期末知识点导入与背诵自测」而不破坏移动端简洁感，底部导航**继续保持 4 个主 Tab**：

1. **首页**：展示「今日建议复习」（错题 + 到期需背诵知识点）、正在备考的课程重点进度条、以及两大快捷入口（`拍错题` / `导入知识点大纲`）。
2. **错题本**：顶部切换「错题列表」与「课程知识清单」两个子视图——前者管错题筛选、搜题、导 PDF 卷；后者按课程/学科查看导入的期末重点卡片、核心要点、重要程度、并支持随时导新大纲或合并标签。
3. **刷题**：支持四种清晰模式——① `今日建议复习`、② `按错题练同类`、③ `期末知识点自测`（勾选重点让 AI 出题，答错自动加入错题本）、④ `知识点背诵卡`（看标题回忆要点 → 翻面看核心总结 → 自评掌握度）。
4. **学情**：同时展示「薄弱知识点排行」「各学科错题掌握度」「课程期末重点覆盖率与备考建议」以及克制的轻度成就系统。

### 2.3 核心技术选型

| 层级 | 推荐选型 | 选型理由与职责边界 |
| :--- | :--- | :--- |
| **移动端框架** | Flutter 3.x (Dart 3) | 一套代码覆盖 Android 与 iOS；macOS 本机已具备后续编译 iOS 的条件，第一阶段集中打磨 Android 测试版 |
| **状态管理与 DI** | `flutter_riverpod` | 编译期安全、无 BuildContext 强耦合、极易编写独立单元测试，方便模块化分工 |
| **路由管理** | `go_router` | 原生支持 4 Tab 底部壳导航（`StatefulShellRoute`）保留各页滚动状态，深层页面跳转清晰 |
| **本地数据库** | `drift` (SQLite) | 强类型 Dart 查询、自动版本迁移（Migration）、内置 FTS5 全文搜索、响应式 `Stream` 自动刷新 UI |
| **拍照与图片处理** | `image_picker` + `image_cropper` + `flutter_image_compress` | 支持拍单题/拍重点清单图、单题与配图裁剪；上传 AI 前压缩至长边 ≤ 1600px、JPEG 质量 82%，显著省流量与视觉 Token |
| **公式与图文渲染** | `flutter_markdown_plus` + `flutter_math_fork`（自封装 `SafeMathMarkdown`） | 比每道题开 WebView 流畅数倍且省内存；统一解析行内 `$...$` 与块级 `$$...$$`，单个公式语法异常时自动降级展示原文不闪退 |
| **PDF 试卷导出** | 离线 HTML 模板 + 内置 KaTeX 资源 + 原生打印转 PDF（`printing` / WebView Print） | 彻底绕开纯 Dart `pdf` 库无法原生渲染 LaTeX 公式的短板；支持「排版试卷模式」与「原题图拼接模式」双输出 |
| **文件导入解析** | `excel` (`.xlsx`) + `file_picker` + `dart:convert` (`.json` / `.txt` / `.md`) | 本地离线读取题库（Excel/JSON）与复习大纲（TXT/Markdown/Excel），预览校验后再入库或送网关拆解 |
| **轻量动效** | `flutter_animate` + 少量轻量 Lottie | 用于完成专项练习、期末重点清零时的柔和反馈动效，克制无视觉焦虑 |
| **轻量 AI 网关** | Python 3.12 + `FastAPI` + `Pydantic v2` + `openai` (Async) + Docker | 无状态转发、不存学生敏感数据；使用 `openai` 异步客户端通过更改 `base_url` 与 `model` 即可无缝切换百炼、DeepSeek、豆包、Gemini 或 GPT |

### 2.4 安全、隐私与防刷机制

1. **零客户端密钥**：所有上游大模型 API Key 仅存放在 FastAPI 网关的环境变量中，客户端代码与安装包中完全不包含任何上游密钥。
2. **数据最小化与内容零留存**：App 不收集姓名、手机号、学校、定位等真实身份信息；上传的错题图或复习大纲文本仅在网关内存中直传上游 AI API，推理返回后立即释放，**网关不落盘保存学生学习数据**。
3. **无账号阶段防刷保护**：
   * 网关配置 `APP_ACCESS_CODES`（发给试用用户的访问口令，App 内输入一次后加密存于 `flutter_secure_storage`）。
   * App 首次启动生成匿名随机 `device_uuid`，网关基于 `device_uuid` 执行每日软限额（如默认每日识图 30 次、生成变式/自测题 20 次、导入大纲拆解 10 次），防止口令外泄导致异常账单。
   * 同步在阿里云百炼 / DeepSeek 控制台配置**月度费用封顶预警**。

### 2.5 核心智能机制设计（可解释、低成本）

1. **多学科标签防碎片化（标签归一）**：
   * 拍照识图请求时，客户端附带当前学科（或最近使用）本地已有的知识点标签（Top 60，包含用户主动导入的期末重点清单！）。
   * 网关 Prompt 明确要求 AI **优先归入用户已导入/已存在的知识点**，让平时的错题自动挂载到对应期末重点下；同时支持在 App 内「合并重复知识点」。
2. **复习大纲导入与期末双闭环**：
   * **大纲拆解**：支持三种轻量输入——① 粘贴纯文本/大纲、② 导入 `.txt` / `.md` / `.xlsx` 知识点清单、③ 拍老师划的纸质或屏幕重点图（支持多张顺序拼接，建议单次 ≤ 5 张）。AI 提取出结构化的「章/专题 → 知识点名称 + 核心要点摘要（含公式/定义/易错提醒）+ 考频权重（必考/高频/了解）」，预览确认可增删改后入库。
   * **背诵自评闭环**：对概念/背诵型课程（如马原、近代史、管理学、生物、专业课名词解释），直接在「知识点背诵卡」里隐藏核心要点 → 回忆 → 点开核对 → 自评（完全掌握 / 有点模糊 / 不会），直接更新该知识点掌握度与下次复习时间。
   * **按知识点出期末自测题**：勾选 1~5 个知识点与期望题型（单选/判断/简答/计算）及难度，由网关基于「知识点 + 你的核心要点摘要」定向生成自测题并缓存入本地 `questions` 表；作答完毕后，**答错或自评「不会」的题目可一键（或默认自动）沉淀进 `mistakes` 错题本**。
3. **AI 出题（变式题 & 期末自测题）防幻觉护栏**：
   * **结构化强约束**：FastAPI 通过 Pydantic 校验输出 JSON，格式异常自动重试 1 次。
   * **无图可答原则**：Prompt 严格要求生成的题目必须**仅凭文字与公式即可完整作答**；若基于带几何/函数图的错题出变式，允许改数值/问法并显式标记 `reuse_original_figure: true`，严禁 AI 凭空捏造无配图几何题。
   * **先算后答自检**：理科计算题要求模型先推导并反代验算，再填最终答案与干扰项。
   * **透明标注与本地缓存**：所有 AI 题目显著标注「AI 变式 / AI 自测」徽章并提供「标错 / 编辑 / 删除」；生成后落本地库复用，不再重复扣费。
4. **同类题推荐排序 & 轻量 SM-2 间隔复习**：
   * **推荐优先级**：自有/授权导入题库（`imported`） > 本地已缓存 AI 题（`ai_variant` / `ai_from_knowledge`）；同级内按知识点重合度 + 难度贴近度 + 近期未练优先排序；本地不足时引导一键补充生成。
   * **间隔重复（SM-2 简化版）**：同时作用于 `mistakes`（错题）与 `knowledge_tags`（需背诵知识点卡片）——`答对/完全掌握` 拉长复习间隔（1→3→7→15→30 天，考前冲刺模式下可按目标考试日期压缩间隔）；`模糊` 1~2 天后再练；`错/不会` 重置为次日并置顶「今日建议复习」。**不做强制连续打卡惩罚**。

---

## 三、项目目录结构（Monorepo）

建议项目创建在 `/Users/caishenyoo/.gemini/antigravity/scratch/smart-mistake-book`（确认方案后可将此目录设为你的当前工作区）。目录按「共享契约 + 客户端业务切片 + 独立轻量网关」组织，便于 **Antigravity 与 Codex 模块化协作且互不冲突**：

```text
smart-mistake-book/
├── docs/                                # 架构文档、设计规范与阶段验收记录
│   ├── architecture.md                  # 架构决策与迭代记录
│   ├── api-spec.md                      # 网关 REST 接口文档
│   └── import-templates/                # 题库导入 & 知识点清单导入标准 Excel/JSON/MD 模板
├── contracts/                           # 前后端共享 JSON Schema (并行开发契约)
│   ├── ocr_analyze.schema.json          # 错题识图分析请求/响应结构
│   ├── generate_variants.schema.json    # 错题变式题生成请求/响应结构
│   ├── knowledge_extract.schema.json    # 复习大纲/重点图拆解为知识点树结构
│   ├── knowledge_quiz.schema.json       # 按知识点生成期末自测题请求/响应结构
│   └── question_import.schema.json      # 外部题库导入标准结构
├── apps/
│   └── mobile/                          # Flutter 客户端 (Android + iOS)
│       ├── assets/
│       │   ├── katex/                   # 离线打包的 KaTeX JS/CSS/字体 (供 PDF 导出使用)
│       │   ├── lottie/                  # 轻量正向反馈动效资源
│       │   └── seeds/                   # 初始基础学科列表与示例引导数据
│       ├── lib/
│       │   ├── main.dart
│       │   ├── app/                     # App 入口、主题设计系统、GoRouter 4 Tab 路由配置
│       │   ├── core/
│       │   │   ├── database/            # Drift 10 表定义、DAO、Schema 迁移、FTS 索引
│       │   │   ├── network/             # Dio 客户端、口令拦截器、统一错误映射
│       │   │   ├── storage/             # 本地图片沙盒管理、ZIP 备份与恢复服务
│       │   │   ├── review/              # 轻量 SM-2 间隔重复与推荐排序纯算法 (高单测覆盖)
│       │   │   ├── pdf/                 # HTML + KaTeX 组装与 PDF 试卷/复习单导出服务
│       │   │   └── widgets/             # SafeMathMarkdown 公式组件、通用卡片与空状态
│       │   └── features/
│       │       ├── home/                # 首页 (今日建议复习、课程备考进度、拍题/导大纲入口)
│       │       ├── capture/             # 拍照/相册裁剪、手动录题、AI 识别确认与编辑
│       │       ├── mistakes/            # 错题本列表、多维筛选搜索、详情复盘、PDF 导出
│       │       ├── knowledge/           # 课程资料与大纲导入 (文本/MD/Excel/清单图)、知识点卡片管理与背诵自评
│       │       ├── bank/                # 题库管理、Excel/JSON 导入向导、AI 缓存题管理
│       │       ├── practice/            # 智能刷题 (错题/同类题/期末知识点自测)、判分与自评、正向反馈
│       │       ├── analytics/           # 学情统计、薄弱点排行、课程期末覆盖率、轻度成就
│       │       └── settings/            # 网关配置、访问口令、本地备份恢复、关于页
│       └── test/                        # 单元测试 (数据库/算法/导入解析) 与 Widget 测试
└── services/
    └── ai-gateway/                      # Python FastAPI 轻量 AI 网关
        ├── app/
        │   ├── main.py                  # FastAPI 启动入口与生命周期
        │   ├── config.py                # Pydantic Settings (环境变量与模型配置)
        │   ├── middleware/
        │   │   └── auth_ratelimit.py    # 访问口令鉴权 + 匿名设备每日配额控制
        │   ├── schemas/                 # 请求/响应 Pydantic v2 模型 (与 contracts 对齐)
        │   ├── providers/
        │   │   ├── base.py              # 抽象 Provider 协议
        │   │   └── openai_compat.py     # OpenAI 兼容实现 (百炼/DeepSeek/豆包/海外一键切)
        │   ├── prompts/                 # 版本化 Prompt 模板 (识图/变式自检/大纲拆解/按点出题/打标)
        │   └── routers/                 # /health, /v1/ocr/analyze, /v1/variants/generate, /v1/knowledge/*, /v1/bank/classify
        ├── tests/                       # pytest 接口测试与 Mock Provider 契约测试
        ├── Dockerfile
        ├── docker-compose.yml
        └── .env.example
```

---

## 四、数据库设计（SQLite / Drift，共 10 张表）

### 4.1 实体关系图（ER Diagram）

```mermaid
erDiagram
    STUDY_MATERIALS ||--o{ KNOWLEDGE_TAGS : "extracts"
    KNOWLEDGE_TAGS ||--o{ MISTAKE_TAGS : "tags"
    MISTAKES ||--o{ MISTAKE_TAGS : "has"
    KNOWLEDGE_TAGS ||--o{ QUESTION_TAGS : "tags"
    QUESTIONS ||--o{ QUESTION_TAGS : "has"
    MISTAKES ||--o{ QUESTIONS : "generates_variants"
    KNOWLEDGE_TAGS ||--o{ QUESTIONS : "generates_quiz"
    IMPORT_BATCHES ||--o{ QUESTIONS : "imports"
    PRACTICE_SESSIONS ||--o{ PRACTICE_ATTEMPTS : "contains"
    MISTAKES ||--o{ PRACTICE_ATTEMPTS : "reviewed_in"
    QUESTIONS ||--o{ PRACTICE_ATTEMPTS : "practiced_in"
    KNOWLEDGE_TAGS ||--o{ PRACTICE_ATTEMPTS : "recalled_in"

    STUDY_MATERIALS {
        text id PK
        text stage
        text subject
        text title
        text source_type
        text raw_content
        text image_paths_json
        datetime exam_date
        datetime created_at
        datetime updated_at
        datetime deleted_at
    }
    KNOWLEDGE_TAGS {
        text id PK
        text material_id FK
        text stage
        text subject
        text name
        text normalized_name
        text parent_id
        text summary
        int exam_weight
        int mastery_score
        real ease_factor
        int interval_days
        int repetitions
        datetime next_review_at
        datetime created_at
        datetime updated_at
        datetime deleted_at
    }
    MISTAKES {
        text id PK
        text stage
        text subject
        text chapter_note
        text question_type
        int difficulty
        text stem
        text options_json
        text answer
        text analysis
        text original_image_path
        text figure_image_path
        text error_reason_type
        text error_note
        int mastery_score
        real ease_factor
        int interval_days
        int repetitions
        datetime next_review_at
        text source
        datetime created_at
        datetime updated_at
        datetime deleted_at
    }
    QUESTIONS {
        text id PK
        text source_type
        text source_mistake_id FK
        text source_tag_id FK
        text import_batch_id FK
        text stage
        text subject
        text question_type
        int difficulty
        text stem
        text options_json
        text answer
        text analysis
        text figure_image_path
        int reuse_original_figure
        text quality_status
        text ai_model_used
        datetime created_at
        datetime updated_at
        datetime deleted_at
    }
    IMPORT_BATCHES {
        text id PK
        text file_name
        text format
        int imported_count
        int failed_count
        datetime created_at
    }
    PRACTICE_SESSIONS {
        text id PK
        text mode
        text filter_snapshot_json
        int total_count
        int completed_count
        int duration_sec
        datetime started_at
        datetime finished_at
    }
    PRACTICE_ATTEMPTS {
        text id PK
        text session_id FK
        text target_type
        text mistake_id FK
        text question_id FK
        text tag_id FK
        text user_answer
        text outcome
        int duration_sec
        datetime created_at
    }
    ACHIEVEMENTS {
        text code PK
        text title
        text description
        int progress
        int target
        datetime unlocked_at
    }
```

### 4.2 关键表与字段说明

* **统一演进规范**：所有主表采用 UUIDv4 (`TEXT`) 主键 + `created_at` / `updated_at` / `deleted_at`（软删除），保证 ZIP 备份无冲突恢复以及二期无缝扩展云端同步；图片路径全部存相对路径（`media/originals/`、`media/figures/`、`media/outlines/`）。
* **核心枚举定义**：
  * `stage`：`primary`（小学）/ `junior_high`（初中）/ `senior_high`（高中）/ `university`（大学/考研/考证）/ `other`
  * `subject`：预置常见中小学与大学通用分类（`math`、`physics`、`chemistry`、`english`、`chinese`、`biology`、`history`、`geography`、`politics`、`cs` 计算机、`economics` 经管、`other`），并**允许大学生自定义任意专业课名称**（如「数据结构」「高等数学上」「微观经济学」）。
  * `study_materials.source_type`：`paste_text` / `markdown` / `txt` / `excel` / `image_outline`（二期可平滑新增 `pdf` / `docx` / `pptx`）
  * `knowledge_tags.exam_weight`：`1`（了解）/ `2`（高频）/ `3`（期末必考核心）；`summary` 字段存 Markdown + LaTeX 格式的核心概念、公式与易错提醒，既是背诵卡片的背面答案，也是 AI 定向出题的上下文依据。
  * `study_materials.exam_date`（可选）：如果大学生填了某门课的期末考试日期，复习调度与学情页可直观显示倒计时与「重点掌握覆盖率」。
  * `question_type`：`single_choice` / `multi_choice` / `judge` / `fill_blank` / `short_answer`（计算/证明/简答/名词解释）/ `essay`
  * `questions.source_type`：`imported`（自有导入题库）/ `ai_variant`（错题 AI 变式）/ `ai_from_knowledge`（基于导入知识点生成的期末自测题）/ `builtin`
  * `practice_sessions.mode`：`mistake_review`（错题重做）/ `similar_drill`（同类题专项）/ `knowledge_quiz`（期末知识点自测）/ `knowledge_flashcard`（知识点背诵自评）
  * `practice_attempts.target_type`：`mistake` / `question` / `knowledge_tag`，统一复用同一套判分与自评枚举（`correct | wrong | self_mastered | self_vague | self_forgot`）。
* **索引与检索**：
  * `mistakes` 建立 `(subject, stage, deleted_at)`、`(next_review_at)`、`(mastery_score)` 索引，配合 SQLite FTS5 支持题干/解析/错因笔记秒搜。
  * `knowledge_tags` 建立 `(subject, normalized_name)` 唯一索引防重，建立 `(material_id, exam_weight)` 与 `(next_review_at)` 索引加速课程重点进度聚合与背诵卡片调度。

### 4.3 本地备份包规范（ZIP）

```text
mistake_book_backup_20261225_143000.zip
├── manifest.json     # 应用版本、数据库 schema_version、导出时间、记录计数、校验哈希
├── data.json         # 上述 10 张表的完整 JSON 快照
└── media/            # originals/、figures/ 与 outlines/ 下所有被引用图片文件
```

---

## 五、潜在技术难点与应对策略评估

| 序号 | 技术难点 | 风险等级 | 务实应对方案 |
| :---: | :--- | :---: | :--- |
| **1** | **多学科（含大学高数/线代/物化）公式混排渲染**（微积分符号、矩阵、化学式，及 AI 偶发非法 LaTeX 语法） | 高 | 后端统一规范公式分隔符并清理非常规宏；前端封装 `SafeMathMarkdown`，以公式块为粒度捕获渲染异常，单块异常降级展示原文，**绝不导致页面崩溃** |
| **2** | **AI 变式题与期末自测题的准确性**（理科计算失误、干扰项重复、编造无配图几何题、专业课偏题） | 高 | 出题严格锚定用户导入的知识点要点（或原错题），强制「无图可答或显式沿用原图」+「先完整推导验算再填最终答案」；UI 清晰标注「AI 生成」并支持一键纠错与删除 |
| **3** | **含中文 + 公式 + 配图的 PDF 试卷/复习单导出**（纯 Dart `pdf` 库不支持 LaTeX 排版） | 中高 | 采用「**离线 HTML 模板 + 内置 KaTeX 静态资源 + 原生打印通道转 PDF**」，天然支持中文字体、数学公式与配图，同时保留「原图拼接模式」零排版故障兜底，排期放在第 4 阶段不阻断核心闭环 |
| **4** | **较长期末复习大纲/多张重点图的拆解超时与截断**（学生一次粘贴上万字或拍 5 页纸） | 中 | 客户端限制单次图片张数（如 ≤ 5 张）与文本长度提示；网关端对超长文本（如 > 4,000 字）自动按标题/段落分片提取再合并去重，避免单次输出超 Token 上限被截断 |
| **5** | **多学科与自建课程下的标签碎片化** | 中 | 识图时自动注入本地已有及已导入课程的知识点做优先匹配；表层做 `(subject, normalized_name)` 唯一约束；错题本内提供「合并知识点」工具 |
| **6** | **图片存储膨胀与无登录网关防刷** | 中 | 图片统一压缩至长边 ≤ 1600px、JPEG 82%（单张约 150~250KB）；网关实施「访问口令 + 设备每日限额」双保险，并在上游平台设置月度封顶预警 |

---

## 六、AI API 与基础设施使用成本估算

> 以下单价参考 **2026 年公开按量牌价**（阿里云百炼、DeepSeek、火山方舟），实际以控制台实时报价为准；通过 OpenAI 兼容适配器可随时切换更优性价比模型。

### 6.1 单次操作 Token 消耗与单价测算

| 业务操作 | 典型单次 Token 估算 | 推荐默认模型与参考费率 | 估算单次成本（人民币） |
| :--- | :--- | :--- | :---: |
| **拍照识错题 + 公式提取 + 分类 + 解析**（1 题） | 输入 ≈ 2,000（压缩单题图 ~1,200 + 提示词与标签 ~800）<br>输出 ≈ 900（JSON） | **默认**：百炼 `qwen3-vl-plus`（≤32K：输入 ¥1 / 百万，输出 ¥10 / 百万）<br>**经济备选**：`qwen-vl-max`（¥1.6 / ¥4）或豆包视觉 | **约 ¥0.011 / 题**（约 1.1 分钱）<br>经济备选约 **¥0.007 / 题** |
| **导入 1 份课程期末复习大纲**（约 3,000~5,000 字，提炼 25~35 个知识点+要点） | 输入 ≈ 4,500；输出 ≈ 3,500 | `deepseek-flash`（闲时约 ¥1.08 / ¥4.32 每百万；高峰 2 倍，汇率按 7.2 估）或百炼文本模型 | **约 ¥0.02 ~ ¥0.04 / 门课**（2~4 分钱） |
| **拍 3 张纸质/屏幕重点清单图提炼知识点** | 输入 ≈ 4,200；输出 ≈ 2,500 | `qwen3-vl-plus`（≤32K 档） | **约 ¥0.029 / 次**（不到 3 分钱） |
| **生成 1 组 AI 变式题或期末自测题（3~5 题含解析自检）** | 输入 ≈ 1,500（系统提示词可命中缓存）<br>输出 ≈ 3,500 | **日常题**：`deepseek-flash`<br>**高难理科/高数压轴深校**：`deepseek-v4-pro`（闲时输出约 ¥14.3 / 百万） | 常规：**¥0.017 ~ ¥0.034 / 组**<br>压轴深校：**¥0.06 ~ ¥0.12 / 组** |
| **自有题库导入自动打标**（每批 10 题） | 输入 ≈ 2,000；输出 ≈ 1,000 | `deepseek-flash` / 百炼轻量文本模型 | **约 ¥0.006 / 10 题**（几乎可忽略） |

### 6.2 典型使用场景总成本预估

| 使用场景 | 用量假设 | AI API 成本 | 后端托管成本 | 总支出预估 |
| :--- | :--- | :---: | :---: | :---: |
| **中小学家教学生（1 人/月）** | 月录 100 道错题 + 生成 60 组变式题 + 缓存复用 | **¥2.5 ~ ¥5 / 月** | 阿里云函数计算 FC 按量：**¥0 ~ ¥10 / 月**<br>（或轻量服 2C2G：**¥30 ~ ¥50 / 月**） | **约 ¥3 ~ ¥15 / 月**（云函数） |
| **大学生期末复习季（1 人 6 门课全套冲刺）** | 导入 6 门课大纲/清单 + 每门课生成 10 组共 30~50 道自测题 + 拍 50 道错题 | **¥2 ~ ¥4 / 整个期末季** | 同上 | **一整个期末季不到一杯奶茶钱** |
| **小班共用（10 名学生并行/月）** | 共录 1,000 道错题 + 30 份大纲 + 500 组变式/自测题 | **¥28 ~ ¥55 / 月** | 同上 | **约 ¥30 ~ ¥105 / 月** |

> [!TIP]
> 阿里云百炼新开通账号通常提供主流模型 **100 万 Token 限时免费体验额度**，配合本地题库/知识点缓存复用，开发调试与初期内测阶段前 1~2 个月的 AI 费用几乎为零。

---

## 七、第一版分阶段开发清单与验收标准

### 第一阶段：项目搭建、共享契约与数据底座
* **主要任务**：
  1. 初始化 Monorepo 目录结构与 Git 规范（`.gitignore`、提交约定、`.env.example`）。
  2. 编写 `contracts/` 下 5 份前后端共享 JSON Schema 契约（识图、变式题、知识大纲拆解、知识点自测、外部题库导入）。
  3. 搭建 Flutter 客户端骨架：现代简洁浅色设计系统、Riverpod 容器、GoRouter 4 Tab 底部导航（首页 / 错题本 / 刷题 / 学情）。
  4. 建立 Drift SQLite 数据库 **10 张表**（含 `study_materials` 与扩展 `knowledge_tags`）、索引、FTS5 全文检索表与单元测试。
  5. 搭建 FastAPI AI 网关骨架：`/health`、访问口令与匿名设备每日限额中间件、OpenAI 兼容适配器框架、`Dockerfile` 与 `pytest` 契约测试。
* **阶段验收标准**：
  * Flutter App 在 Android 模拟器/真机成功启动，4 个底部 Tab 流畅切换无报错。
  * 10 张表 CRUD、关联查询与迁移单元测试 100% 通过。
  * 本地 Docker 启动 FastAPI 网关，`/health` 正常返回，口令错误返回 `401`、超额返回 `429`。

### 第二阶段：基础错题、课程知识清单与本地备份（无 AI 也可独立跑通）
* **主要任务**：
  1. 封装并压测 `SafeMathMarkdown` 容错公式混排组件（覆盖初高中数理化、大学高数微积分/矩阵与英语样例）。
  2. 实现错题录入：拍照/相册选图、单题与配图裁剪、图片压缩落本地沙盒、手动录入表单。
  3. 实现错题本双视图：
     * 「错题列表」：多维筛选（学段/学科/知识点/题型/掌握度）、全文搜索、详情复盘、错因记录、编辑删除、重复知识点合并。
     * 「课程知识清单」：按课程/学科创建与管理复习资料、手动/本地结构化导入（Markdown/TXT/Excel）知识点与核心要点卡片、设置考频与可选考试日期。
  4. 实现设置页：网关 URL / 访问口令加密存储、**本地数据一键导出与恢复（ZIP 备份包）**。
* **阶段验收标准**：
  * 可完整录入射盖中小学及大学课程的带图/公式错题，并能创建课程知识点清单与要点卡片。
  * 筛选与全文搜索准确；导出的 ZIP 备份包在清空 App 数据后可 100% 无损恢复（含全部图片与知识清单）。

### 第三阶段：AI 智能化能力与题库/大纲智能接入
* **主要任务**：
  1. 网关完成 `/v1/ocr/analyze`（接入视觉大模型）+ 本地已有/导入知识点优先归一；客户端打通「拍错题 → 识别预览与人工修正 → 入错题本」。
  2. 网关完成 `/v1/knowledge/extract`（支持粘贴长文本自动分段、MD/TXT/Excel 提炼及拍重点清单图提取知识点树 + 核心要点 + 考频）；客户端打通「导入期末复习重点 → 预览勾选调整 → 生成课程知识清单」。
  3. 实现题库管理与导入向导：解析 Excel（`.xlsx`）与 JSON 模板，校验字段、按批次入库与回滚，支持按需调用 `/v1/bank/classify` 补全知识点。
  4. 网关完成 `/v1/variants/generate`（错题同类变式）与 `/v1/knowledge/quiz`（基于所选知识点与核心要点定向出期末自测题，带理科推导自检）；客户端实现推荐排序引擎与本地缓存沉淀。
* **阶段验收标准**：
  * 实测 20 道跨学科（含大学/中学数理化英）真实试卷照片，识图与结构化输出稳定可用、修正便捷。
  * 实测导入 1 份真实大学课程复习大纲文本 + 1 组重点清单照片，准确拆出结构化知识点卡片；选中任意知识点成功生成 3~5 道贴合要点的期末自测题并缓存复用。
  * 成功导入标准样例 Excel/JSON 题库，且在同类题推荐中优先于 AI 变式题出现。

### 第四阶段：智能刷题、背诵卡片、学情分析与 PDF 导出
* **主要任务**：
  1. 实现统一刷题引擎：支持「今日建议复习」「错题同类专项」「期末知识点自测」与难度/题型筛选；选择题自动判分 + 非选择题看解析自评；**期末自测答错/自评不会时支持一键（或自动）转入错题本**。
  2. 实现「知识点背诵卡」交互（看标题回忆 → 翻面看核心要点 → 自评掌握度），与错题共享轻量 SM-2 复习调度算法，接入首页「今日建议复习」与课程备考进度条。
  3. 实现学情分析页：学科/知识点错题分布、薄弱知识点排行、**课程期末重点覆盖率与掌握进度**、个性化复习建议。
  4. 加入克制的正向反馈：完成练习/攻克薄弱点/清空一门课未掌握重点时的柔和动效与无强制打卡轻度成就。
  5. 实现**一键导出 PDF 试卷 / 冲刺复习单**（按筛选错题或课程薄弱点输出空白题卷 + 答案页，采用离线 HTML + 本地 KaTeX 渲染，提供排版与原图双模式）。
* **阶段验收标准**：
  * 完整走通「拍错题 → 识别 → 同类题刷题 → 学情联动」与「导课程大纲 → 背诵卡/知识点自测 → 错题自动入库 → 期末重点进度更新」两条端到端闭环。
  * 导出的含复杂公式与几何配图的 PDF 试卷在手机和电脑预览排版清晰、可直接打印。

### 第五阶段：真机测试、性能调优与发布测试版
* **主要任务**：
  1. Android 真机全面联调（相机/相册/文件选择器权限、裁剪兼容性、弱网与断网离线体验、内存与滚动帧率）。
  2. 用 200+ 模拟错题与 3 门完整大学课程大纲压测检索、聚合、PDF 导出与 ZIP 备份性能。
  3. 部署 FastAPI 网关至选定国内云环境（阿里云 FC 或轻量服务器），配置 HTTPS、访问口令与月度费用封顶告警。
  4. 打包可签名的 Android Release 测试版 APK（并验证 macOS 本地 iOS 工程编译无阻断错误），输出简要使用与部署说明。
* **阶段验收标准**：
  * 真机安装测试版 APK 连接线上网关流畅走通全部功能，无崩溃与明显卡顿。
  * 网关限流与账单封顶策略生效，可供中小学家教与大学生期末场景实际投入使用。

---

## 八、待你确认的最后 3 个小问题

如果这份 v1.1 方案没有其他需要修改的地方，确认以下 3 点后我就可以立刻进入**第一阶段**动手搭建：

1. **方案 v1.1 整体是否确认通过？**
2. **项目名称**：先用暂定名（工程目录 `smart-mistake-book` / App 暂名「错题小助手」），还是你已有心仪名字？
3. **第三阶段联调 AI 时的账号偏好**：倾向**单开阿里云百炼一个账号**（Qwen 视觉 + 文本一站式最省事），还是 **百炼（识图）+ DeepSeek（大纲/变式/自测出题）双平台组合**？（第一、二阶段不依赖真实 API 密钥，可直接跑通）
