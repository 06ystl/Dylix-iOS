//  DylixAnswerSettingsView.swift
//  Dylix — 执行与回答 (TFAIOptimizationSettings, App/AI/UI/TFAISettings.m).
//
//  Original: 3 sections — 回答风格 / 工具加载 / 请求缓存.
//  - 回答风格: Dylix.AI.AnswerStyle — concise / standard / detailed.
//    Guidance (TFAIRequestOptimization.h TFAIAnswerGuidance):
//    concise "简洁回答，先给结论，只保留必要依据和下一步。";
//    detailed "按需详细解释实现、依据和限制。";
//    standard "回答长度与任务复杂度匹配，先给结果，避免重复叙述。"
//    Footer: "默认标准。不改变模型或思考档位，不截断代码；用户在消息中明确指定的格式优先。"
//  - 工具加载: 按需加载工具 (Dylix.AI.LazyTools, default off — existing
//    conversations keep full tools until enabled). Footer: "按需加载可减少每轮
//    工具定义；AI 先发现工具再使用，可能增加一次往返。关闭即恢复完整工具。
//    原有工具、权限和审批保留，从下一次请求生效。"
//  - 请求缓存: Anthropic 短时缓存 (Dylix.AI.AnthropicCache). Footer: "仅对
//    api.anthropic.com 官方 Messages 请求添加短时缓存断点，不发送保活请求。
//    命中与价格取决于服务商；OpenAI 等自动缓存不受此开关影响。兼容中转不添加此字段。"

import SwiftUI

struct DylixAnswerSettingsView: View {
    @AppStorage("Dylix.AI.AnswerStyle") private var answerStyle = "standard"
    @AppStorage("Dylix.AI.LazyTools") private var lazyTools = false
    @AppStorage("Dylix.AI.AnthropicCache") private var anthropicCache = false

    private let styles: [(value: String, title: String, detail: String)] = [
        ("concise", "简洁", "简洁回答，先给结论，只保留必要依据和下一步。"),
        ("standard", "标准", "回答长度与任务复杂度匹配，先给结果，避免重复叙述。"),
        ("detailed", "详细", "按需详细解释实现、依据和限制。"),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(styles, id: \.value) { style in
                    Button {
                        answerStyle = style.value
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(style.title).font(DylixTheme.bodyFont)
                                Text(style.detail)
                                    .font(DylixTheme.secondaryFont)
                                    .foregroundStyle(DylixTheme.secondaryText)
                            }
                            Spacer()
                            if answerStyle == style.value {
                                Image(systemName: "checkmark").foregroundStyle(DylixTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("回答风格")
            } footer: {
                Text("默认标准。不改变模型或思考档位，不截断代码；用户在消息中明确指定的格式优先。")
            }
            Section {
                Toggle("按需加载工具", isOn: $lazyTools)
                    .tint(DylixTheme.accent)
                    .accessibilityIdentifier("ai.lazyTools")
            } header: {
                Text("工具加载")
            } footer: {
                Text("按需加载可减少每轮工具定义；AI 先发现工具再使用，可能增加一次往返。关闭即恢复完整工具。原有工具、权限和审批保留，从下一次请求生效。")
            }
            Section {
                Toggle("Anthropic 短时缓存", isOn: $anthropicCache)
                    .tint(DylixTheme.accent)
                    .accessibilityIdentifier("ai.anthropicCache")
            } header: {
                Text("请求缓存")
            } footer: {
                Text("仅对 api.anthropic.com 官方 Messages 请求添加短时缓存断点，不发送保活请求。命中与价格取决于服务商；OpenAI 等自动缓存不受此开关影响。兼容中转不添加此字段。")
            }
        }
        .navigationTitle("执行与回答")
        .navigationBarTitleDisplayMode(.inline)
    }
}
