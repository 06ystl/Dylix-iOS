//  DylixProjectSettingsView.swift
//  Dylix — per-project settings (StudioProjectSettings, Studio.m).
//
//  Original behaviour (verified in Studio.m):
//  - Title "项目设置". Reads MobileCompiler.json + the "control" file (parsed
//    as "Key: value" lines: Package / Name / Version / Maintainer / Author /
//    Section / Description / Architecture) and the single "<name>.plist"
//    Filter file (Bundles array). Multiple plists → ambiguous-filter warning.
//  - Invalid manifest (ValidateProjectOptions: arrays must be string arrays,
//    string keys must be strings, packageSchemes non-empty and each one of
//    rootless/rootful/roothide) disables saving and shows "请先修正工程配置".
//  - Optimisation row shows "跟随全局 · <name>" (StudioOptimizationPicker,
//    values debug / release-size / release-speed / -O0…-Oz).
//  - Saving writes MobileCompiler.json + control atomically and stamps
//    .studio-state.json (MarkSaved).

import SwiftUI

struct DylixProjectSettingsView: View {
    let project: DylixProject
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var productName = ""
    @State private var package = ""
    @State private var version = ""
    @State private var author = ""
    @State private var maintainer = ""
    @State private var description = ""
    @State private var filterBundles = ""
    @State private var filterName: String?
    @State private var ambiguousFilter = false
    @State private var optimization = ""
    @State private var validationError: String?
    @State private var errorMessage: String?

    private var canSave: Bool { validationError == nil }

    var body: some View {
        Form {
            if let validationError {
                Section {
                    Text(validationError)
                        .foregroundStyle(Color.red)
                        .font(DylixTheme.bodyFont)
                } header: {
                    Text("请先修正工程配置")
                }
            }
            Section("工程元数据") {
                TextField("项目名称", text: $name)
                TextField("产物名称", text: $productName)
                TextField("包标识", text: $package)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("版本", text: $version)
                TextField("作者", text: $author)
                TextField("维护者", text: $maintainer)
                TextField("描述", text: $description)
            }
            Section("目标过滤") {
                if ambiguousFilter {
                    Text("发现多个 .plist 文件，无法确定目标过滤文件。")
                        .foregroundStyle(Color.orange)
                        .font(DylixTheme.bodyFont)
                } else if let filterName {
                    TextField("目标 Bundle ID（多个用逗号分隔）", text: $filterBundles)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("过滤文件：\(filterName)")
                        .font(DylixTheme.captionFont)
                        .foregroundStyle(DylixTheme.secondaryText)
                } else {
                    Text("未找到 .plist 过滤文件。")
                        .foregroundStyle(DylixTheme.secondaryText)
                }
            }
            Section("构建") {
                NavigationLink {
                    DylixBuildPreferencesView(project: project)
                } label: {
                    HStack {
                        Text("构建设置")
                        Spacer()
                        Text("SDK、最低系统与产物")
                            .font(DylixTheme.secondaryFont)
                            .foregroundStyle(DylixTheme.secondaryText)
                    }
                }
                NavigationLink {
                    DylixOptimizationPickerView(project: project)
                } label: {
                    HStack {
                        Text("优化方案")
                        Spacer()
                        Text(optimization.isEmpty ? "跟随全局 · \(DylixOptimizationPickerView.globalName())" : DylixOptimizationPickerView.name(for: optimization))
                            .font(DylixTheme.secondaryFont)
                            .foregroundStyle(DylixTheme.secondaryText)
                    }
                }
            }
        }
        .navigationTitle("项目设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { save() }
                    .disabled(!canSave)
            }
        }
        .alert("保存失败", isPresented: .constant(errorMessage != nil), presenting: errorMessage) { _ in
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { message in Text(message) }
        .onAppear(perform: load)
    }

    // MARK: - Load / save

    private func load() {
        let manifest = DylixProjectStore.manifest(at: project.root)
        validationError = DylixProjectSettingsView.validate(manifest: manifest)
        name = manifest["name"] as? String ?? DylixProjectStore.displayName(at: project.root)
        productName = manifest["productName"] as? String ?? ""
        optimization = manifest["optimization"] as? String ?? ""
        var meta: [String: String] = [:]
        if let control = try? String(contentsOf: project.root.appendingPathComponent("control"), encoding: .utf8) {
            for line in control.components(separatedBy: "\n") {
                if let colon = line.firstIndex(of: ":") {
                    meta[String(line[..<colon])] = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        package = meta["Package"] ?? ""
        version = meta["Version"] ?? ""
        author = meta["Author"] ?? ""
        maintainer = meta["Maintainer"] ?? ""
        description = meta["Description"] ?? ""
        let fm = FileManager.default
        let plists = (try? fm.contentsOfDirectory(atPath: project.root.path).filter { $0.hasSuffix(".plist") }) ?? []
        if plists.count > 1 {
            ambiguousFilter = true
        } else if let first = plists.first {
            filterName = first
            if let data = try? Data(contentsOf: project.root.appendingPathComponent(first)),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
               let filter = plist["Filter"] as? [String: Any],
               let bundles = filter["Bundles"] as? [String] {
                filterBundles = bundles.joined(separator: ", ")
            }
        }
    }

    /// ValidateProjectOptions (manifest-only, no source check): arrays must be
    /// string arrays, string keys must be strings, bool keys must be bools,
    /// packageSchemes non-empty and each one of rootless/rootful/roothide.
    static func validate(manifest: [String: Any]) -> String? {
        for key in ["packageSchemes", "sources", "includeDirectories", "defines", "warningFlags", "frameworks", "libraries", "forcedIncludes"] {
            guard let value = manifest[key] else { continue }
            guard let array = value as? [Any], array.allSatisfy({ $0 is String }) else {
                return "\(key) 只能包含字符串"
            }
        }
        for key in ["name", "productName", "prefixHeader", "optimization", "logosGenerator", "sdkVersion", "deploymentTarget", "cxxStandard", "outputPattern-deb", "outputPattern-dylib"] {
            if manifest[key] != nil, !(manifest[key] is String) { return "\(key) 应为字符串" }
        }
        if let schemes = manifest["packageSchemes"] as? [String] {
            if schemes.isEmpty { return "packageSchemes 至少选择一项" }
            for scheme in schemes where !["rootless", "rootful", "roothide"].contains(scheme) {
                return "包类型无效"
            }
        }
        if let name = manifest["name"] as? String, !DylixProjectStore.isValidName(name) {
            return "项目名称不应包含路径字符"
        }
        for key in ["package", "exportDylib", "collectErrors", "objcArc"] {
            if manifest[key] != nil, !(manifest[key] is Bool) { return "\(key) 应为布尔值" }
        }
        return nil
    }

    private func save() {
        var manifest = DylixProjectStore.manifest(at: project.root)
        manifest["name"] = name.trimmingCharacters(in: .whitespacesAndNewlines)
        manifest["productName"] = productName.trimmingCharacters(in: .whitespacesAndNewlines)
        if optimization.isEmpty { manifest.removeValue(forKey: "optimization") }
        else { manifest["optimization"] = optimization }
        if let error = Self.validate(manifest: manifest) {
            errorMessage = error
            return
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: manifest, options: .prettyPrinted)
            try data.write(to: project.root.appendingPathComponent("MobileCompiler.json"), options: .atomic)
            // Rewrite the control file, preserving unknown lines.
            let controlURL = project.root.appendingPathComponent("control")
            var lines = (try? String(contentsOf: controlURL, encoding: .utf8))?.components(separatedBy: "\n") ?? []
            let values: [String: String] = [
                "Package": package.trimmingCharacters(in: .whitespacesAndNewlines),
                "Name": name.trimmingCharacters(in: .whitespacesAndNewlines),
                "Version": version.trimmingCharacters(in: .whitespacesAndNewlines),
                "Maintainer": maintainer.trimmingCharacters(in: .whitespacesAndNewlines),
                "Author": author.trimmingCharacters(in: .whitespacesAndNewlines),
                "Description": description.trimmingCharacters(in: .whitespacesAndNewlines),
            ]
            for (key, value) in values {
                if let index = lines.firstIndex(where: { $0.hasPrefix("\(key):") }) {
                    lines[index] = "\(key): \(value)"
                } else if !value.isEmpty {
                    lines.insert("\(key): \(value)", at: 0)
                }
            }
            if !lines.isEmpty {
                try lines.joined(separator: "\n").write(to: controlURL, atomically: true, encoding: .utf8)
            }
            if let filterName, !ambiguousFilter {
                let bundles = filterBundles.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                let plist: [String: Any] = ["Filter": ["Bundles": bundles]]
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: project.root.appendingPathComponent(filterName), options: .atomic)
            }
            DylixProjectStore.markSaved(project.root)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
