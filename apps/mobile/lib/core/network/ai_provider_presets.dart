class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.defaultVisionModel,
    required this.defaultTextModel,
    required this.note,
    required this.apiKeyHint,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String defaultVisionModel;
  final String defaultTextModel;
  final String note;
  final String apiKeyHint;
  final bool isCustom;

  static AiProviderPreset byId(String id) => kAiProviderPresets.firstWhere(
    (preset) => preset.id == id,
    orElse: () => kAiProviderPresets.first,
  );
}

const kAiProviderPresets = [
  AiProviderPreset(
    id: 'aliyun_bailian',
    name: '阿里云百炼（通义千问）',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultVisionModel: 'qwen3-vl-plus',
    defaultTextModel: 'qwen-plus',
    note: '国内直连，拍照识图与同类出题一站式支持（推荐）',
    apiKeyHint: 'sk-...',
  ),
  AiProviderPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    defaultVisionModel: '',
    defaultTextModel: 'deepseek-flash',
    note: '出题、解析与知识点提炼性价比高（可选 deepseek-flash / deepseek-v4-pro）；官方接口暂不支持看图，拍照识图建议切换阿里云百炼/智谱/Gemini',
    apiKeyHint: 'sk-...',
  ),
  AiProviderPreset(
    id: 'volcengine_ark',
    name: '火山方舟（豆包）',
    baseUrl: 'https://ark.cn-beijing.volces.com/api/v3',
    defaultVisionModel: 'doubao-1-5-vision-pro-32k-250115',
    defaultTextModel: 'doubao-1-5-pro-32k-250115',
    note: '支持直接填写模型名，或在高级设置填入你的推理接入点 ID（ep-...）',
    apiKeyHint: 'ark-... 或平台 API Key',
  ),
  AiProviderPreset(
    id: 'zhipu',
    name: '智谱清言（GLM）',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    defaultVisionModel: 'glm-4v-plus',
    defaultTextModel: 'glm-4-plus',
    note: '国内直连，同时支持拍照识图与文字出题',
    apiKeyHint: '智谱 API Key',
  ),
  AiProviderPreset(
    id: 'moonshot',
    name: 'Moonshot（Kimi）',
    baseUrl: 'https://api.moonshot.cn/v1',
    defaultVisionModel: 'moonshot-v1-8k-vision-preview',
    defaultTextModel: 'kimi-k2',
    note: '擅长长文档大纲提炼，同时支持图片识别',
    apiKeyHint: 'sk-...',
  ),
  AiProviderPreset(
    id: 'siliconflow',
    name: '硅基流动（SiliconFlow）',
    baseUrl: 'https://api.siliconflow.cn/v1',
    defaultVisionModel: 'Qwen/Qwen2.5-VL-72B-Instruct',
    defaultTextModel: 'deepseek-ai/DeepSeek-V3',
    note: '一个 Key 可调用多种主流开源视觉与推理模型',
    apiKeyHint: 'sk-...',
  ),
  AiProviderPreset(
    id: 'openai',
    name: 'OpenAI（ChatGPT）',
    baseUrl: 'https://api.openai.com/v1',
    defaultVisionModel: 'gpt-4o-mini',
    defaultTextModel: 'gpt-4o-mini',
    note: '支持拍照识图与文本出题（需可访问 OpenAI 的网络环境）',
    apiKeyHint: 'sk-...',
  ),
  AiProviderPreset(
    id: 'gemini',
    name: 'Google Gemini（OpenAI 兼容）',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    defaultVisionModel: 'gemini-2.5-flash',
    defaultTextModel: 'gemini-2.5-flash',
    note: '数学公式与图像识别表现强（需可访问 Google 的网络环境）',
    apiKeyHint: 'AIza...',
  ),
  AiProviderPreset(
    id: 'custom',
    name: '自定义 OpenAI 兼容接口',
    baseUrl: '',
    defaultVisionModel: '',
    defaultTextModel: '',
    note: '支持各类中转站、自建代理或本地 Ollama / vLLM 等 OpenAI 兼容服务',
    apiKeyHint: '粘贴该服务提供的 API Key',
    isCustom: true,
  ),
];
