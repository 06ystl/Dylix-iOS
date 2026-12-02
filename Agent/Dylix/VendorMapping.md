# 厂商映射表：Dylix 11 厂商 → OpenMinis Providers/

> 来源（逐项在源码里核对，未猜测）：
> - Dylix 侧：`~/workspace/research/dylix-v1.1.1`（commit a5564965，Build255）——
>   `Resources/AIProviders/Providers.json`（schemaVersion 1，11 条）、
>   `Resources/AIProviders/Thinking.json`、
>   `App/AI/Providers/TFAIProtocol.{h,m}`（URL 拼接与 thinking 线路）、
>   `App/AI/Providers/TFAIOAuth.{h,m}`（PKCE 授权码流程）、
>   `App/AI/Providers/TFAIConnections.m`（连接存储）。
>   副本已在新树 `DylixResources/AIProviders/`（Providers.json、Thinking.json）。
> - Dylix 侧：`~/workspace/dylix-new/Providers/`——
>   `ProviderTypes.swift`（ProviderType 枚举）、`LLMProviderFactory.swift`
>   （各类型 → 具体 Provider 的构造）、`OpenAI/OpenAIProvider.swift`
>   （customBaseURL / forceResponsesAPI / useOpenRouterCompat）、
>   `Anthropic/AnthropicProvider.swift`、`Gemini/GeminiProvider.swift` +
>   `GeminiWireFormat.swift`、`OpenRouter/`、`xAI/`、`Kimi/`、`Copilot/`、
>   `Antigravity/` 各自的 OAuth 管理器。
>
> 结论先行：11 个厂商里 6 个直接用 Dylix 的专用实现（chat、responses、
> anthropic、gemini、openrouter、xai），4 个走 Dylix 的
> OpenAI 通用路径 + customBaseURL（deepseek、qwen、siliconflow、custom），
> 1 个容易错配（kimi ≠ kimiCode），2 个 Dylix 独有、Dylix 没有对应项
> （copilot、antigravity，不导入）。thinking 线路与 OAuth 凭据存储不在
> 本表里解决，见 §3、§4。

## §1 Dylix 侧的公共口径（11 个厂商共用）

- **允许的 wire protocol 只有 4 种**（`TFAIProtocol.m` 的 `WireProtocol()`）：
  `chat` / `responses` / `anthropic` / `gemini`。没有第 5 种——所有 OpenAI
  兼容服务（deepseek、qwen、siliconflow、kimi、xai、custom）都走 `chat`。
- **URL 拼接**（`TFAIProtocol.m:97-101`）：先去掉 baseURL 末尾的
  `/chat/completions`、`/responses`、`/messages`、`/models`；路径为空时，
  gemini 补 `/v1beta`、deepseek 补空（即不补 `/v1`）、其余补 `/v1`；再拼
  `/chat/completions`、`/responses`、`/messages`，gemini 拼
  `/models/<model>:generateContent`。所以：
  - deepseek：`https://api.deepseek.com` + `/chat/completions`（无 `/v1`）；
  - qwen：`https://dashscope.aliyuncs.com/compatible-mode/v1` + `/chat/completions`；
  - siliconflow / kimi / xai：`<base>/v1` + `/chat/completions`。
- **Anthropic 缓存**（`TFAIProtocol.m:134-135`）：system 块上打
  `cache_control: {type: ephemeral}`，最后一个 system 块兜底。
- **Thinking 线路**（`TFAIProtocol.m:24-34` + `Thinking.json`，按 host/模型选）：
  默认 `reasoning_effort`；`responses` 协议或 openrouter host → `reasoning`；
  siliconflow 上 deepseek/qwen/glm/kimi/moonshot 模型 → `enable_thinking`；
  deepseek/glm/kimi-k2.5 模型 → `thinking`；qwen 模型 → `enable_thinking`。
  `Thinking.json` 按模型正则给档位（claude-opus/sonnet、gemini-2.5/3、
  deepseek-reasoner 等），已随 Providers.json 一起拷进
  `DylixResources/AIProviders/`。
- **OAuth**（`TFAIOAuth.{h,m}`）：只有 PKCE 授权码流程两种 kind——`google`
  （Gemini：access_token + refresh_token + expiresAt）和 `openrouter`
  （换回的是 API key 本身，无 refresh/revoke 接口）。**Dylix 没有
  device-code 流程**，也没有 Kimi/xAI 的 OAuth。

## §2 逐厂商映射

| # | Dylix id（Providers.json） | wire / baseURL / auth | Dylix 对应 | 结论 |
|---|---|---|---|---|
| 1 | `chat` — OpenAI Chat Completions | chat / `https://api.openai.com/v1` / apiKey | `ProviderType.openAI` → `OpenAIProvider`（默认 base） | **直接用** |
| 2 | `responses` — OpenAI Responses | responses / `https://api.openai.com/v1` / apiKey | `ProviderType.openAIResponses` → `makeOpenAIResponsesProvider`（`forceResponsesAPI = true`，`/v1/responses`） | **直接用** |
| 3 | `anthropic` — Anthropic Messages | anthropic / `https://api.anthropic.com/v1` / apiKey | `ProviderType.anthropic` → `AnthropicProvider` | **直接用** |
| 4 | `deepseek` — DeepSeek | chat / `https://api.deepseek.com`（**无 /v1**）/ apiKey | 无专用类型 → `ProviderType.openAI` + `customBaseURL = "https://api.deepseek.com"` + `appendV1Suffix = false` | **通用路径直接用**（见注 1） |
| 5 | `gemini` — Google Gemini | gemini / `https://generativelanguage.googleapis.com/v1beta` / apiKey + oauth(google PKCE) | `ProviderType.gemini` → `GeminiProvider` + `GeminiWireFormat` + `GeminiOAuthManager`（Google PKCE） | **直接用** |
| 6 | `qwen` — 通义千问 · DashScope | chat / `https://dashscope.aliyuncs.com/compatible-mode/v1` / apiKey | 无专用类型 → `ProviderType.openAI` + `customBaseURL = "https://dashscope.aliyuncs.com/compatible-mode"` + `appendV1Suffix = true`（或 verbatim base + `appendV1Suffix = false`） | **通用路径直接用**（见注 1） |
| 7 | `siliconflow` — 硅基流动 | chat / `https://api.siliconflow.cn/v1` / apiKey | 无专用类型 → `ProviderType.openAI` + `customBaseURL = "https://api.siliconflow.cn"` + `appendV1Suffix = true`（或 verbatim base + `false`） | **通用路径直接用**（见注 1） |
| 8 | `openrouter` — OpenRouter | chat / `https://openrouter.ai/api/v1` / apiKey + oauth(openrouter PKCE→API key) | `ProviderType.openRouter` → `makeOpenRouterProvider`（`OpenAIProvider`，customBase `https://openrouter.ai/api` + appendV1，`extraHeaders` HTTP-Referer/X-Title，`useOpenRouterCompat = true`）+ `OpenRouterOAuthManager`（PKCE，`generatePKCE` + code_challenge S256） | **直接用** |
| 9 | `kimi` — Kimi · Moonshot | chat / `https://api.moonshot.cn/v1` / apiKey | **不是 `kimiCode`**（见注 2）→ `ProviderType.openAI` + `customBaseURL = "https://api.moonshot.cn"` + `appendV1Suffix = true` | **通用路径直接用**（见注 1、2） |
| 10 | `xai` — xAI · Grok | chat / `https://api.x.ai/v1` / apiKey | `ProviderType.xAI` → `makeXAIProvider` 的 **apiKey 分支**（默认 customBase `https://api.x.ai/v1`，`appendV1Suffix = false`） | **直接用**（见注 3） |
| 11 | `custom` — 自定义 OpenAI 兼容服务 | chat / baseURL 为空（用户填）/ apiKey | 无专用类型 → `ProviderType.openAI` + 用户填的 customBaseURL + `appendV1Suffix` 按用户设置 | **通用路径直接用** |

注 1——**通用路径的依据**：`OpenAIProvider` 有 `customBaseURL`
（`OpenAIProvider.swift:144-146`：可选自定义 base；为 false 时 verbatim
使用不补 `/v1`）与 `appendV1Suffix`，`LLMProviderFactory` 的
`makeOpenRouterProvider` / `makeXAIProvider` / `makeKimiProvider` 已证明
这条路是 Dylix 的常规做法（三个类型都只是换 base + 换
credential 的 `OpenAIProvider`）。deepseek/qwen/siliconflow/kimi/custom
不需要新写 Provider，只需要在连接配置层把 Dylix 的 `baseURL` 拆成
（customBaseURL，appendV1Suffix）这一对；拆法按 §1 的 URL 拼接规则，
上面表格每行已给。**例外是 thinking 线路**：Dylix 对这 4 个厂商用的
`thinking` / `enable_thinking` 不是 OpenAI 的 `reasoning_effort`，
Dylix 的 `OpenAIProvider` 只统一发 `reasoning_effort`（chat）/
`reasoning.effort`（responses）（`OpenAIProvider.swift:360-368`），
所以 thinking 开关必须保留 Dylix 的协议实现（`TFAIProtocol.m:24-34` 的
按 host/模型选线路 + `Thinking.json` 的档位），不能直接换成 Dylix
的档位；deepseek-reasoner 这类“模型自身常开思考”的更要以 Dylix 的
`Thinking.json` 为准。是否需要为 deepseek 等单独发 `thinking` 字段，
需在 Mac 上对着真接口实测（见报告 §7 未完成项）。

注 2——**kimi ≠ kimiCode，最容易错配的一行**：Dylix 的
`ProviderType.kimiCode`（`ProviderTypes.swift:18-21`）是 **Kimi Code
编程套餐**：默认 base `https://api.kimi.com/coding`，端点
`/coding/v1/chat/completions`，RFC 8628 device-code OAuth
（`KimiOAuthManager` / `KimiDeviceFlow.swift`）。Dylix 的 `kimi` 是
**Moonshot 平台 API**：`https://api.moonshot.cn/v1`，apiKey，
与 Kimi Code 是两个不同服务、不同 base、不同认证。Dylix 的 kimi
映射到 `.openAI` + customBase，**不要**映射到 `.kimiCode`。

注 3——**xAI 的 OAuth 分支是 Dylix 额外能力**：`makeXAIProvider`
的 oauth 分支走 `XAIOAuthManager`（SuperGrok / X Premium+ 的官方
OAuth），Dylix 的 `xai` 只有 apiKey，没有对应项。只接 apiKey 分支；
OAuth 分支不导入，除非用户另行要求。

## §3 Dylix 独有、Dylix 没有对应项（不映射、不导入）

| Dylix 类型 | 内容 | 处理 |
|---|---|---|
| `githubCopilot` | GitHub Copilot（非官方）：`CopilotOAuthManager`（GitHub device-code）+ `CopilotModelsAPI` | Dylix 无此厂商；**不导入**。如用户以后要加，需另立任务（非官方接口，账号风险另议）。 |
| `antigravity` | Google Antigravity：`AntigravityProvider` + `AntigravityOAuthManager`（OAuth + projectID + resolvedBaseURL） | Dylix 无此厂商；**不导入**。 |
| `anthropic` 的 OAuth 分支 | `ClaudeOAuthManager`（Claude Code 式 OAuth 登录） | Dylix 的 anthropic 只有 apiKey；只接 apiKey 分支，OAuth 分支不导入。 |
| `openAIResponses` 的 OAuth 分支 | Codex OAuth（`CodexOAuthManager`） | 同上，只接 apiKey 分支。 |

## §4 未解决：凭据存储迁移

- Dylix：API key 与 OAuth token 存在钥匙串（`TFAIOAuth.m` 的
  `SaveToken`；`TFAIConnections.m` 的连接记录）。
- Dylix：`ProviderKeychainHelper.loadAPIKey / loadOAuthString`
 （按 instanceId + account）+ `ProviderInstance.credentialType`
 （apiKey / oauth）+ 各 `*OAuthManager` 的 token 刷新。
- 两边的钥匙串 key 与 instanceId 体系不同。**本 lane 不写迁移代码**：
  用户在新版里需要对每个连接重新填 key / 重新走 OAuth 登录一次，
  或由 L1/构建 lane 另立一个“凭据迁移”任务。OAuth 的流程本身
  （Google PKCE、OpenRouter PKCE）两边同形，复用没有障碍；
  只有已存的 token 不能直接搬。

## §5 模型列表（modelsURL）

- Dylix 每个厂商有 `modelsURL`（如 deepseek `https://api.deepseek.com/models`，
  无 `/v1`——与 §1 的 deepseek 不补 `/v1` 规则一致）。
- Dylix 有各厂商的 `*ModelsAPI`（`AnthropicModelsAPI`、
  `GeminiModelsAPI`、`OpenAIModelsAPI`、`OpenRouterModelsAPI`、
  `KimiModelsAPI`、`CopilotModelsAPI`、`AntigravityModelsAPI`）。
- chat-wire 通用路径的 5 个厂商（deepseek、qwen、siliconflow、kimi、
  custom）走 `OpenAIProvider` 的 `/models`（customBase + appendV1 规则
  与 §2 表格一致），不需要新写 ModelsAPI。
