//  DylixAboutView.swift
//  Dylix — 关于 Dylix (StudioAbout, Studio.m).
//  Product information and bundled license texts.

import QuickLook
import SwiftUI
import UIKit

struct DylixAboutView: View {
    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version)（\(build)）"
    }

    private var deviceLine: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(validatingUTF8: $0) ?? "unknown" }
        }
        return "\(machine) / \(UIDevice.current.systemVersion)"
    }

    private struct ThirdPartyComponent: Decodable, Identifiable {
        let name: String
        let license: String
        let source: String
        let file: String
        var id: String { file }
        var sourceURL: URL? {
            guard let url = URL(string: source), url.scheme == "https", url.host != nil else { return nil }
            return url
        }
    }

    private var thirdPartyComponents: [ThirdPartyComponent] {
        guard let url = Bundle.main.url(forResource: "components", withExtension: "json", subdirectory: "ThirdPartyNotices"),
              let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([ThirdPartyComponent].self, from: data) else { return [] }
        return values
    }

    var body: some View {
        List {
            Section("Dylix") {
                LabeledContent("版本", value: versionString + " · 开源版")
                LabeledContent("作者", value: "Xuegao")
                LabeledContent("本机工具链", value: "Clang / LLD 14 · Perl 5.34.0 · SDK 16.4 / 26.0")
            }
            Section("功能与使用") {
                NavigationLink("软件功能说明") {
                    DylixAboutArticle { TMCHelpTextArticle("软件功能说明", Self.featureText) }
                }
                NavigationLink("编译与使用说明") {
                    DylixAboutArticle { TMCHelpTextArticle("编译与使用说明", Self.buildText) }
                }
                NavigationLink("隐私与本地存储") {
                    DylixAboutArticle { TMCHelpTextArticle("隐私与本地存储", Self.privacyText) }
                }
                NavigationLink("如何获取 PAT") {
                    DylixAboutArticle { TMCGitPATGuideController() }
                }
            }
            Section("工具链与本机") {
                LabeledContent("Clang / LLD", value: "14 / 14")
                LabeledContent("SDK / Perl", value: "16.4、26.0 / 5.34.0")
                LabeledContent("设备 / 系统", value: deviceLine)
            }
            Section("项目许可证") {
                NavigationLink("Dylix 软件许可证（GPL-3.0-or-later）") {
                    DylixLicenseDetailView(
                        name: "Dylix", license: "GPL-3.0-or-later",
                        source: URL(string: "https://github.com/yangokok886/Dylix-iOS"),
                        file: Bundle.main.resourceURL?.appendingPathComponent("LICENSE.Dylix")
                    )
                }
                NavigationLink("OpenMinis 软件许可证（GPL-3.0-or-later）") {
                    DylixLicenseDetailView(
                        name: "OpenMinis", license: "GPL-3.0-or-later",
                        source: URL(string: "https://github.com/OpenMinis/OpenMinis"),
                        file: Bundle.main.resourceURL?.appendingPathComponent("LICENSE.OpenMinis")
                    )
                }
            }
            Section("联系与项目") {
                Link("官方网站", destination: URL(string: "https://dylib.cn")!)
                Link("项目开源地址", destination: URL(string: "https://github.com/yangokok886/Dylix-iOS")!)
            }
            Section {
                if thirdPartyComponents.isEmpty {
                    Text("组件清单暂不可用。请查看项目内 DylixResources/ThirdPartyNotices。")
                        .foregroundStyle(DylixTheme.secondaryText)
                }
                if !thirdPartyComponents.isEmpty {
                    LabeledContent("收录条目", value: thirdPartyComponents.count.formatted())
                }
                ForEach(thirdPartyComponents) { component in
                    NavigationLink {
                        DylixLicenseDetailView(
                            name: component.name, license: component.license,
                            source: component.sourceURL,
                            file: Bundle.main.resourceURL?.appendingPathComponent("ThirdPartyNotices/\(component.file)"),
                            supplementalFile: component.file == "Rust-LICENSE.txt"
                                ? Bundle.main.url(forResource: "Rust-COPYRIGHT-library", withExtension: "html", subdirectory: "ThirdPartyNotices")
                                : nil
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(component.name)
                            Text(component.license).font(.caption).foregroundStyle(DylixTheme.secondaryText)
                        }
                    }
                }
            } header: {
                Text("开源组件与许可证")
            } footer: {
                Text("各组件版权归原作者所有。点击查看来源及完整许可证。SDK 与系统框架适用 Apple 条款；此处未将其标为开源组件。")
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("dylixAbout.list")
        .navigationTitle("关于 Dylix")
        .navigationBarTitleDisplayMode(.inline)
    }

    static let featureText = """
    Dylix 是在 iPhone 本机工作的插件开发工具。

    • 创建、打开与压缩包导入项目，管理最近与本机项目。
    • 文件编辑、语法着色、行号、查找替换、错误位置跳转。
    • Makefile 常用静态配置识别、Objective-C / C / C++ / Objective-C++、多 Logos 源文件构建。
    • 导出 dylib 与 DEB，按项目覆盖全局构建设置，自定义产物名称。
    • 实时构建日志、结果导出、离线诊断与兼容修复。
    • Git 本地暂存、提交、差异、历史、分支合并、版本恢复与撤回。
    • HTTPS 克隆、获取、拉取、推送；冲突逐文件处理；认证令牌存钥匙串。
    """

    static let buildText = """
    工具链在应用内执行本地编译。支持有根、无根和隐根包布局；包布局与 CPU 架构是两个不同设置。

    当前以 arm64 为主要编译目标。复杂 Makefile、真实外部依赖及新语言特性需逐项核对；不包含 Xcode / MonkeyDev 导入器。

    产物的签名、安装和宿主加载需要相应工具与运行环境。
    """

    static let privacyText = """
    规则匹配与兼容修复离线运行，不连接 AI 或云端。AI 助手连接你配置的模型服务；明确选择的上下文和工具读取结果会发送给该服务，源码修改须经本机审批。

    项目、日志、备份及适配历史保存在本机应用目录。分享仅在你主动操作时导出。

    Git 本地操作离线执行；克隆、获取、拉取、推送按你指定的远程仓库联网。用户名和访问令牌保存在设备钥匙串，不写入源码或仓库地址。Git 远程传输当前支持 HTTPS，不包含 SSH、Git LFS 下载和子模块递归克隆。删除项目时，其项目内备份及适配历史也随之删除。
    """
}

/// Hosts the original sectioned help and PAT guide with their own chapter menus.
private struct DylixAboutArticle: View {
    let makeArticle: @MainActor () -> UIViewController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ArticleNavigation(makeArticle: makeArticle, onBack: { dismiss() })
            .toolbar(.hidden, for: .navigationBar)
    }

    private struct ArticleNavigation: UIViewControllerRepresentable {
        let makeArticle: @MainActor () -> UIViewController
        let onBack: @MainActor () -> Void

        func makeUIViewController(context: Context) -> UINavigationController {
            let article = makeArticle()
            let back = UIBarButtonItem(image: UIImage(systemName: "chevron.left"), primaryAction: UIAction { _ in
                onBack()
            })
            back.accessibilityLabel = "返回关于 Dylix"
            article.navigationItem.leftBarButtonItem = back
            return UINavigationController(rootViewController: article)
        }

        func updateUIViewController(_ controller: UINavigationController, context: Context) {}
    }
}

/// Plain scrolling text page (TMCHelpTextArticle equivalent).
struct DylixHelpTextView: View {
    let title: String
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(DylixTheme.bodyFont)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .textSelection(.enabled)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Offline license reader for both project and component licenses.
private struct DylixLicenseDetailView: View {
    let name: String
    let license: String
    let source: URL?
    let file: URL?
    var supplementalFile: URL? = nil

    @State private var previewFile: URL?
    @State private var contents: String?
    @State private var finishedLoading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("开源许可", systemImage: "doc.text")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(name)
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(license)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    if let source {
                        Link(destination: source) {
                            Label("查看项目来源", systemImage: "arrow.up.right.square")
                                .frame(minHeight: 44)
                        }
                    }
                }

                if let supplementalFile {
                    Button {
                        previewFile = supplementalFile
                    } label: {
                        Label("查看 Rust 依赖版权清单", systemImage: "doc.text.magnifyingglass")
                            .frame(minHeight: 44)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    Text("许可证原文")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if let contents {
                        Text(contents)
                            .font(.body)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("license.body")
                    } else if finishedLoading {
                        Text(source == nil ? "无法读取内置文本。" : "无法读取内置文本，请通过项目来源查阅。")
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView("正在读取许可证…")
                    }
                }
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .quickLookPreview($previewFile)
        .navigationTitle("许可证详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if contents != nil, let file {
                ToolbarItem(placement: .navigationBarTrailing) {
                    ShareLink(item: file) {
                        Label("分享原文", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .task {
            guard !finishedLoading else { return }
            let document = file
            contents = await Task.detached(priority: .userInitiated) {
                document.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            }.value
            finishedLoading = true
        }
    }
}

/// 适配前后诊断记录: reads each project's .studio-repair-history/*.json.
struct DylixRepairHistoryView: View {
    @State private var projects: [DylixProject] = []
    @State private var selectedProject: DylixProject?
    @State private var historyText = ""

    var body: some View {
        List {
            if projects.isEmpty {
                Text("本项目暂无适配记录。")
                    .foregroundStyle(DylixTheme.secondaryText)
            } else {
                ForEach(projects) { project in
                    Button(project.name) {
                        selectedProject = project
                        historyText = Self.history(for: project)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("适配前后诊断记录")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedProject) { project in
            NavigationStack {
                DylixHelpTextView(title: "\(project.name) · 适配记录", text: historyText.isEmpty ? "本项目暂无适配记录。" : historyText)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("完成") { selectedProject = nil }
                        }
                    }
            }
        }
        .onAppear {
            projects = DylixProjectStore.loadProjects().filter { project in
                let dir = project.root.appendingPathComponent(".studio-repair-history")
                return (try? FileManager.default.contentsOfDirectory(atPath: dir.path).count) ?? 0 > 0
            }
        }
    }

    static func history(for project: DylixProject) -> String {
        let folder = project.root.appendingPathComponent(".studio-repair-history")
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() else { return "" }
        var text = ""
        for name in names where name.hasSuffix(".json") {
            let record = (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
            text += "\(name)\n\(record)\n\n"
        }
        return text
    }
}
