//  DylixOptimizationPickerView.swift
//  Dylix — optimisation scheme picker (StudioOptimizationPicker, Studio.m).
//
//  Original structure (Build255):
//  - Sections: [project only: 配置来源 / 跟随全局] / 常用方案
//    (release-speed 默认均衡 · -O2 / release-size 体积优先 · -Os /
//    debug 调试排错 · -O0) / 高级选项 (expandable: -O1 基础优化 / -O3 激进优化 /
//    -Oz 极限体积) / 符号处理 (自动裁剪 · 推荐 / 保留完整符号；project adds
//    跟随全局).
//  - Global writes UserDefaults StudioOptimization + StudioSymbolPolicy.
//    Project writes MobileCompiler.json "optimization" (+ symbol policy
//    override — the original keeps the symbol choice global-only via
//    symbolCompletion; per-project symbol rows write the same global key,
//    so this view does the same and says so).
//  - Footer: "默认使用 -O2；项目单独指定的方案优先。" / 符号 footer:
//    "自动模式下，调试排错（-O0）保留完整符号；其他方案裁剪发布副本，
//    同时保存完整调试副本与离线符号索引。"

import SwiftUI

struct DylixOptimizationPickerView: View {
    let project: DylixProject?

    init(project: DylixProject? = nil) { self.project = project }

    @State private var selected: String = ""
    @State private var symbolPolicy = "auto"
    @State private var symbolFollowGlobal = false
    @State private var advancedExpanded = false

    static let presets: [(value: String, detail: String, icon: String)] = [
        ("release-speed", "日常推荐，兼顾运行效率与代码体积。", "slider.horizontal.3"),
        ("release-size", "更注重体积，接近 Theos 正式构建的默认级别。", "arrow.down.right.and.arrow.up.left"),
        ("debug", "关闭常规优化，便于定位问题。", "ladybug"),
    ]
    static let advanced: [(value: String, detail: String, icon: String)] = [
        ("-O1", "基础优化，适合功能测试。", "dial.low"),
        ("-O3", "更激进，可能增大体积，需实测收益。", "bolt"),
        ("-Oz", "进一步缩小代码，可能牺牲运行效率。", "arrow.down.to.line"),
    ]

    static func preset(for value: String) -> String {
        ["-O0": "debug", "-O2": "release-speed", "-Os": "release-size"][value] ?? value
    }

    static func name(for value: String) -> String {
        switch preset(for: value) {
        case "release-speed": return "默认均衡 · -O2"
        case "release-size": return "体积优先 · -Os"
        case "debug": return "调试排错 · -O0"
        case "-O1": return "基础优化 · -O1"
        case "-O3": return "激进优化 · -O3"
        case "-Oz": return "极限体积 · -Oz"
        default: return value
        }
    }

    static func globalName() -> String { name(for: globalValue()) }

    static func globalValue() -> String {
        let value = UserDefaults.standard.string(forKey: "StudioOptimization") ?? "release-speed"
        return ["debug", "release-size", "release-speed", "-O0", "-O1", "-O2", "-O3", "-Os", "-Oz"].contains(value) ? value : "release-speed"
    }

    var body: some View {
        Form {
            if project != nil {
                Section {
                    Button {
                        clearProjectOverride()
                    } label: {
                        HStack {
                            Text("跟随全局")
                            Spacer()
                            if selected.isEmpty {
                                Image(systemName: "checkmark").foregroundStyle(DylixTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("配置来源")
                } footer: {
                    Text("未单独指定时，跟随软件设置中的方案。")
                }
            }
            Section {
                ForEach(Self.presets, id: \.value) { row in
                    optionRow(value: row.value, detail: row.detail, icon: row.icon)
                }
                Button {
                    advancedExpanded.toggle()
                } label: {
                    HStack {
                        Image(systemName: advancedExpanded ? "chevron.up" : "chevron.down")
                            .foregroundStyle(DylixTheme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("高级选项").font(DylixTheme.bodyFont)
                            Text(advancedExpanded ? "收起其他编译参数" : "-O1、-O3、-Oz")
                                .font(DylixTheme.secondaryFont)
                                .foregroundStyle(DylixTheme.secondaryText)
                        }
                    }
                }
                .buttonStyle(.plain)
                if advancedExpanded {
                    ForEach(Self.advanced, id: \.value) { row in
                        optionRow(value: row.value, detail: row.detail, icon: row.icon)
                    }
                }
            } header: {
                Text("常用方案")
            } footer: {
                Text(project == nil ? "默认使用 -O2；项目单独指定的方案优先。" : "选择后自动保存到当前项目。")
            }
            Section {
                if project != nil {
                    symbolRow(value: "", title: "跟随全局",
                              detail: (UserDefaults.standard.string(forKey: "StudioSymbolPolicy") == "keep") ? "当前全局：保留完整符号" : "当前全局：自动裁剪",
                              icon: "arrow.triangle.branch")
                }
                symbolRow(value: "auto", title: "自动裁剪 · 推荐",
                          detail: "发布产物更小，完整副本另存本机。", icon: "scissors")
                symbolRow(value: "keep", title: "保留完整符号",
                          detail: "导出的 dylib 与 deb 使用未裁剪产物。", icon: "doc.text.magnifyingglass")
            } header: {
                Text("符号处理")
            } footer: {
                Text("自动模式下，调试排错（-O0）保留完整符号；其他方案裁剪发布副本，同时保存完整调试副本与离线符号索引。")
            }
        }
        .navigationTitle("优化方案")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        if let project {
            selected = DylixProjectStore.manifest(at: project.root)["optimization"] as? String ?? ""
        } else {
            selected = Self.globalValue()
        }
        symbolPolicy = UserDefaults.standard.string(forKey: "StudioSymbolPolicy") ?? "auto"
        // The original keeps the symbol choice on the global key even from the
        // per-project picker; "跟随全局" means "leave the global key alone".
        symbolFollowGlobal = project != nil
        advancedExpanded = ["-O1", "-O3", "-Oz"].contains(Self.preset(for: selected))
    }

    private func optionRow(value: String, detail: String, icon: String) -> some View {
        Button {
            selected = value
            if let project {
                var manifest = DylixProjectStore.manifest(at: project.root)
                manifest["optimization"] = value
                let data = try? JSONSerialization.data(withJSONObject: manifest, options: .prettyPrinted)
                try? data?.write(to: project.root.appendingPathComponent("MobileCompiler.json"), options: .atomic)
                DylixProjectStore.markSaved(project.root)
            } else {
                UserDefaults.standard.set(value, forKey: "StudioOptimization")
            }
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(DylixTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.name(for: value)).font(DylixTheme.bodyFont)
                    Text(detail).font(DylixTheme.secondaryFont).foregroundStyle(DylixTheme.secondaryText)
                }
                Spacer()
                if Self.preset(for: selected) == value {
                    Image(systemName: "checkmark").foregroundStyle(DylixTheme.accent)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func symbolRow(value: String, title: String, detail: String, icon: String) -> some View {
        Button {
            if value.isEmpty {
                symbolFollowGlobal = true
            } else {
                symbolFollowGlobal = false
                symbolPolicy = value
                // The original writes the symbol choice to the global key even
                // from the per-project picker (symbolCompletion writes
                // StudioSymbolPolicy); "跟随全局" leaves the global key alone.
                UserDefaults.standard.set(value, forKey: "StudioSymbolPolicy")
            }
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(DylixTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DylixTheme.bodyFont)
                    Text(detail).font(DylixTheme.secondaryFont).foregroundStyle(DylixTheme.secondaryText)
                }
                Spacer()
                if (value.isEmpty && symbolFollowGlobal) || (!value.isEmpty && !symbolFollowGlobal && symbolPolicy == value) {
                    Image(systemName: "checkmark").foregroundStyle(DylixTheme.accent)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func clearProjectOverride() {
        guard let project else { return }
        selected = ""
        var manifest = DylixProjectStore.manifest(at: project.root)
        manifest.removeValue(forKey: "optimization")
        let data = try? JSONSerialization.data(withJSONObject: manifest, options: .prettyPrinted)
        try? data?.write(to: project.root.appendingPathComponent("MobileCompiler.json"), options: .atomic)
        DylixProjectStore.markSaved(project.root)
    }
}
