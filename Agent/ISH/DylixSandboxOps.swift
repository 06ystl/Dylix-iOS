//
//  DylixSandboxOps.swift
//  DylixApp
//
//  v2.1 unified terminal — the operation layer of DylixSandboxCore:
//  guest file operations, the performProcess dispatcher, listener
//  preview, radare2 analysis and tool installs.
//
//  Guest files run as shell scripts through the one-shot runner (the
//  kernel resolves types/links natively in the ONE guest). Every rule,
//  cap, result shape and error text mirrors the retired runtime's
//  GuestPath / GuestTree / GuestAdvanced / fileOperation layer, which
//  was verified line by line against TFAIISHRuntime.m before removal.
//

import Foundation
import CryptoKit

enum DylixSandboxOps {

    // MARK: - Script plumbing

    /// Run a guest script; a `DYLIX_ERR <text>` line on stderr (exit 41)
    /// becomes the error, anything else non-zero is a generic failure.
    static func runChecked(sessionId: String, script: String,
                           timeout: TimeInterval = 120) async -> Result<String, DylixSandboxError> {
        let outcome = await DylixSandboxCore.runCommand(
            sessionId: sessionId, command: script, timeout: timeout)
        if outcome.exitCode != 0 {
            for line in outcome.errorOutput.split(separator: "\n") {
                if line.hasPrefix("DYLIX_ERR ") {
                    return .failure(.message(String(line.dropFirst("DYLIX_ERR ".count))))
                }
            }
            if outcome.timedOut {
                return .failure(.message("Linux 文件操作超时"))
            }
            return .failure(.message("Linux 文件操作失败（退出码 \(outcome.exitCode)）"))
        }
        return .success(outcome.output)
    }

    static func q(_ value: String) -> String { DylixSandboxCore.shellQuote(value) }

    /// Component walk, fileOperation flavor: every existing component
    /// must exist and not be a symlink; the final component may be
    /// missing when `allowMissingFinal` (write/mkdir).
    static func walkScript(path: String, allowMissingFinal: Bool) -> String {
        """
        _acc=""; _oldIFS="$IFS"; IFS='/'; set -- \(q(path)); IFS="$_oldIFS"; _n=$#; _i=0
        for _part in "$@"; do
          _i=$((_i+1)); [ -z "$_part" ] && continue; _acc="$_acc/$_part"
          if [ -L "$_acc" ]; then echo "DYLIX_ERR 文件浏览不跟随符号链接" >&2; exit 41; fi
          if [ ! -e "$_acc" ]; then
            if [ "\(allowMissingFinal ? "1" : "0")" = "1" ] && [ $_i -eq $_n ]; then break; fi
            echo "DYLIX_ERR 路径不存在或不可读取" >&2; exit 41
          fi
        done
        """
    }

    /// Component walk, GuestPath flavor (advanced ops): components must
    /// additionally be regular files or directories — no special files.
    static func guestPathScript(path: String, allowMissingFinal: Bool) -> String {
        """
        _acc=""; _oldIFS="$IFS"; IFS='/'; set -- \(q(path)); IFS="$_oldIFS"; _n=$#; _i=0
        for _part in "$@"; do
          _i=$((_i+1)); [ -z "$_part" ] && continue; _acc="$_acc/$_part"
          if [ -L "$_acc" ]; then echo "DYLIX_ERR 不跟随链接，不访问设备或特殊文件" >&2; exit 41; fi
          if [ ! -e "$_acc" ]; then
            if [ "\(allowMissingFinal ? "1" : "0")" = "1" ] && [ $_i -eq $_n ]; then break; fi
            echo "DYLIX_ERR 路径不可读取或父目录不存在" >&2; exit 41
          fi
          if [ ! -f "$_acc" ] && [ ! -d "$_acc" ]; then echo "DYLIX_ERR 不跟随链接，不访问设备或特殊文件" >&2; exit 41; fi
        done
        """
    }

    static func validGuestPath(_ path: String) -> String? {
        guard path.hasPrefix("/"), path.count <= 4096,
              !(path as NSString).pathComponents.contains(".."),
              !path.unicodeScalars.contains(where: { $0.value < 32 }) else {
            return nil
        }
        return (path as NSString).standardizingPath
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - fileOperation

    static func fileOperation(sessionId: String, operation: String, path rawPath: String,
                              arguments: [String: Any]) async -> Result<[String: Any], DylixSandboxError> {
        let operations = ["list", "read", "write", "mkdir", "copy", "move",
                          "rename", "search", "tree", "probe", "read_range"]
        guard operations.contains(operation), let path = validGuestPath(rawPath) else {
            return .failure(.message("文件操作或路径无效"))
        }
        do { try DylixSandboxCore.ensureGuestReady() }
        catch { return .failure(DylixSandboxCore.boxError(error)) }
        switch operation {
        case "probe": return await probe(sessionId: sessionId, path: path)
        case "list": return await list(sessionId: sessionId, path: path)
        case "read": return await read(sessionId: sessionId, path: path)
        case "read_range": return await readRange(sessionId: sessionId, path: path, arguments: arguments)
        case "write": return await write(sessionId: sessionId, path: path, arguments: arguments)
        case "mkdir": return await mkdir(sessionId: sessionId, path: path)
        case "search", "tree":
            return await searchOrTree(sessionId: sessionId, operation: operation,
                                      path: path, arguments: arguments)
        default:
            return await advanced(sessionId: sessionId, operation: operation,
                                  path: path, arguments: arguments)
        }
    }

    private static func probe(sessionId: String, path: String) async -> Result<[String: Any], DylixSandboxError> {
        let script = """
        set -f
        if [ -e \(q(path)) ]; then _e=1; else _e=0; fi
        if [ -f \(q(path)) ] && [ -x \(q(path)) ]; then _x=1; else _x=0; fi
        if [ -d \(q(path)) ]; then _d=1; else _d=0; fi
        printf '%s %s %s' "$_e" "$_x" "$_d"
        """
        switch await runChecked(sessionId: sessionId, script: script) {
        case .failure(let error): return .failure(error)
        case .success(let output):
            let parts = output.split(separator: " ").map { $0 == "1" }
            guard parts.count == 3 else { return .failure(.message("路径不可读取或父目录不存在")) }
            return .success(["path": path, "exists": parts[0],
                             "executable": parts[1], "directory": parts[2]])
        }
    }

    private static func list(sessionId: String, path: String) async -> Result<[String: Any], DylixSandboxError> {
        let script = """
        set -f
        \(walkScript(path: path, allowMissingFinal: false))
        [ -d \(q(path)) ] || { echo "DYLIX_ERR 无法读取目录" >&2; exit 41; }
        for _f in \(q(path))/* \(q(path))/.[!.]* \(q(path))/..?*; do
          [ -e "$_f" ] || [ -L "$_f" ] || continue
          _name="${_f##*/}"
          if [ -L "$_f" ]; then _kind=symlink
          elif [ -d "$_f" ]; then _kind=directory
          elif [ -f "$_f" ]; then _kind=file
          else _kind=special; fi
          _bytes=$(stat -c %s -- "$_f" 2>/dev/null); [ -z "$_bytes" ] && _bytes=0
          printf '%s\\t%s\\t%s\\n' "$_kind" "$_bytes" "$(printf %s "$_name" | base64 | tr -d '\\n')"
        done
        """
        switch await runChecked(sessionId: sessionId, script: script) {
        case .failure(let error): return .failure(error)
        case .success(let output):
            var items: [[String: Any]] = []
            var truncated = false
            for line in output.split(separator: "\n") {
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
                guard fields.count == 3,
                      let nameData = Data(base64Encoded: String(fields[2])),
                      let name = String(data: nameData, encoding: .utf8) else { continue }
                if items.count >= 2000 { truncated = true; break }
                items.append([
                    "name": name,
                    "path": (path as NSString).appendingPathComponent(name),
                    "kind": String(fields[0]),
                    "bytes": Int(fields[1]) ?? 0,
                ])
            }
            items.sort {
                let ad = ($0["kind"] as? String) == "directory"
                let bd = ($1["kind"] as? String) == "directory"
                if ad != bd { return ad }
                return ($0["name"] as? String ?? "")
                    .localizedStandardCompare($1["name"] as? String ?? "") == .orderedAscending
            }
            return .success(["path": path, "items": items, "truncated": truncated])
        }
    }

    /// Shared read payload: base64 of the whole file after the walk and
    /// the regular-file / 256 KiB checks.
    private static func readPayload(sessionId: String, path: String) async -> Result<Data, DylixSandboxError> {
        let script = """
        set -f
        [ -e \(q(path)) ] || { echo "DYLIX_ERR 文件不存在或无法读取" >&2; exit 41; }
        \(walkScript(path: path, allowMissingFinal: false))
        [ -f \(q(path)) ] || { echo "DYLIX_ERR 只支持普通 UTF-8 文件" >&2; exit 41; }
        _size=$(stat -c %s -- \(q(path)))
        [ "$_size" -le 262144 ] || { echo "DYLIX_ERR 文本预览与编辑上限为 256 KiB，可改用导出分享" >&2; exit 41; }
        base64 -- \(q(path)) | tr -d '\\n'
        """
        switch await runChecked(sessionId: sessionId, script: script) {
        case .failure(let error): return .failure(error)
        case .success(let output):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = Data(base64Encoded: trimmed) else {
                return .failure(.message("文件读取失败"))
            }
            return .success(data)
        }
    }

    private static func read(sessionId: String, path: String) async -> Result<[String: Any], DylixSandboxError> {
        switch await readPayload(sessionId: sessionId, path: path) {
        case .failure(let error): return .failure(error)
        case .success(let data):
            guard let text = String(data: data, encoding: .utf8) else {
                return .failure(.message("文件不是 UTF-8 文本，可直接导出分享"))
            }
            return .success(["path": path, "content": text, "bytes": data.count,
                             "sha256": sha256Hex(data), "project_modified": false])
        }
    }

    private static func readRange(sessionId: String, path: String,
                                  arguments: [String: Any]) async -> Result<[String: Any], DylixSandboxError> {
        let offset = (arguments["offset"] as? NSNumber)?.uint64Value ?? 0
        let maxBytes = min(16384, max(1, (arguments["max_bytes"] as? NSNumber)?.intValue ?? 16384))
        let script = """
        set -f
        [ -f \(q(path)) ] || { echo "DYLIX_ERR 分页只支持普通文件" >&2; exit 41; }
        \(walkScript(path: path, allowMissingFinal: false))
        _size=$(stat -c %s -- \(q(path)))
        printf 'SIZE %s\\n' "$_size"
        tail -c +\((offset) + 1) -- \(q(path)) | head -c \(maxBytes) | base64 | tr -d '\\n'
        printf '\\n'
        """
        switch await runChecked(sessionId: sessionId, script: script) {
        case .failure(let error): return .failure(error)
        case .success(let output):
            let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
            guard let first = lines.first, first.hasPrefix("SIZE "),
                  let total = UInt64(first.dropFirst("SIZE ".count)) else {
                return .failure(.message("分页读取失败"))
            }
            guard offset <= total else {
                return .failure(.message("读取偏移超出文件范围"))
            }
            let b64 = lines.dropFirst().joined()
            var data = Data(base64Encoded: b64) ?? Data()
            // The retired runtime dropped a trailing partial UTF-8
            // sequence (up to 3 bytes) instead of failing the page.
            var text = String(data: data, encoding: .utf8)
            if text == nil {
                for drop in 1...3 where data.count > drop {
                    let candidate = data.subdata(in: 0..<(data.count - drop))
                    if let decoded = String(data: candidate, encoding: .utf8) {
                        text = decoded
                        data = candidate
                        break
                    }
                }
            }
            guard let text else {
                if data.isEmpty {
                    return .success(["path": path, "content": "", "bytes_read": 0,
                                     "offset": NSNumber(value: offset),
                                     "next_offset": NSNumber(value: offset),
                                     "hasMore": false,
                                     "total_bytes": NSNumber(value: total),
                                     "project_modified": false])
                }
                return .failure(.message("所选范围不是 UTF-8 或偏移切入字符内部，可导出二进制文件"))
            }
            let next = offset + UInt64(data.count)
            return .success(["path": path, "content": text, "bytes_read": data.count,
                             "offset": NSNumber(value: offset),
                             "next_offset": NSNumber(value: next),
                             "hasMore": next < total,
                             "total_bytes": NSNumber(value: total),
                             "project_modified": false])
        }
    }

    private static func write(sessionId: String, path: String,
                              arguments: [String: Any]) async -> Result<[String: Any], DylixSandboxError> {
        guard let content = arguments["content"] as? String,
              let next = content.data(using: .utf8), next.count <= 256 * 1024,
              let expected = arguments["sha256"] as? String else {
            return .failure(.message("文件已变化或正文无效，请重新打开后编辑"))
        }
        let temp = ((path as NSString).deletingLastPathComponent as NSString)
            .appendingPathComponent(".dylix-edit-" + UUID().uuidString)
        let b64 = next.base64EncodedString()
        let script = """
        set -f
        \(walkScript(path: path, allowMissingFinal: true))
        if [ -f \(q(path)) ]; then _cur=$(sha256sum -- \(q(path)) | cut -d' ' -f1)
        elif [ -e \(q(path)) ]; then echo "DYLIX_ERR 只支持普通 UTF-8 文件" >&2; exit 41
        else _cur=missing; fi
        [ "$_cur" = \(q(expected)) ] || { echo "DYLIX_ERR 文件已变化或正文无效，请重新打开后编辑" >&2; exit 41; }
        printf %s '\(b64)' | base64 -d > \(q(temp)) || { rm -f \(q(temp)); echo "DYLIX_ERR 无法创建临时文件" >&2; exit 41; }
        mv -- \(q(temp)) \(q(path)) || { rm -f \(q(temp)); echo "DYLIX_ERR 原子替换失败，原文件保留" >&2; exit 41; }
        """
        switch await runChecked(sessionId: sessionId, script: script) {
        case .failure(let error): return .failure(error)
        case .success:
            return .success(["path": path, "content": content, "bytes": next.count,
                             "sha256": sha256Hex(next), "project_modified": false])
        }
    }

    private static func mkdir(sessionId: String, path: String) async -> Result<[String: Any], DylixSandboxError> {
        let script = """
        set -f
        \(walkScript(path: path, allowMissingFinal: true))
        mkdir -m 0700 -- \(q(path)) 2>/dev/null || { echo "DYLIX_ERR 创建目录失败，可能已经存在" >&2; exit 41; }
        """
        switch await runChecked(sessionId: sessionId, script: script) {
        case .failure(let error): return .failure(error)
        case .success: return .success(["path": path, "created": true])
        }
    }

    // MARK: - search / tree (GuestTree + GuestAdvanced)

    /// Walk rows for a tree root: kind/bytes/path per entry, root first.
    private static func treeRows(sessionId: String, path: String) async -> Result<[[String: Any]], DylixSandboxError> {
        let script = """
        set -f
        \(guestPathScript(path: path, allowMissingFinal: false))
        find \(q(path)) -maxdepth 24 2>/dev/null | while IFS= read -r _f; do
          if [ -L "$_f" ]; then echo "DYLIX_ERR 不跟随链接，不访问设备或特殊文件" >&2; exit 41; fi
          if [ -d "$_f" ]; then _kind=directory
          elif [ -f "$_f" ]; then _kind=file
          else echo "DYLIX_ERR 不跟随链接，不访问设备或特殊文件" >&2; exit 41; fi
          _bytes=$(stat -c %s -- "$_f" 2>/dev/null); [ -z "$_bytes" ] && _bytes=0
          printf '%s\\t%s\\t%s\\n' "$_kind" "$_bytes" "$(printf %s "$_f" | base64 | tr -d '\\n')"
        done
        """
        switch await runChecked(sessionId: sessionId, script: script) {
        case .failure(let error): return .failure(error)
        case .success(let output):
            var rows: [[String: Any]] = []
            var totalBytes: UInt64 = 0
            for line in output.split(separator: "\n") {
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
                guard fields.count == 3,
                      let pathData = Data(base64Encoded: String(fields[2])),
                      let entryPath = String(data: pathData, encoding: .utf8) else { continue }
                let bytes = UInt64(fields[1]) ?? 0
                if fields[0] == "file" { totalBytes += bytes }
                rows.append(["path": entryPath, "kind": String(fields[0]),
                             "bytes": NSNumber(value: bytes)])
                if rows.count >= 1000 {
                    return .failure(.message("目录超过 24 层或 1000 项，请缩小范围"))
                }
            }
            guard totalBytes <= 64 * 1024 * 1024 else {
                return .failure(.message("目录处理上限为 64 MiB"))
            }
            return .success(rows)
        }
    }

    private static func searchOrTree(sessionId: String, operation: String, path: String,
                                     arguments: [String: Any]) async -> Result<[String: Any], DylixSandboxError> {
        if operation == "search" {
            guard let query = arguments["query"] as? String,
                  !query.isEmpty, query.count <= 200 else {
                return .failure(.message("请输入 1–200 字符搜索词"))
            }
            switch await treeRows(sessionId: sessionId, path: path) {
            case .failure(let error): return .failure(error)
            case .success(let rows):
                var items: [[String: Any]] = []
                var skipped: [String] = []
                for row in rows {
                    guard let rowPath = row["path"] as? String,
                          rowPath.range(of: query, options: .caseInsensitive) != nil else { continue }
                    if items.count < 200 { items.append(row) } else { skipped.append(rowPath) }
                }
                return .success(["items": items, "skipped": skipped,
                                 "truncated": !skipped.isEmpty, "path": path,
                                 "project_modified": false])
            }
        }
        // tree
        switch await treeRows(sessionId: sessionId, path: path) {
        case .failure(let error): return .failure(error)
        case .success(let rows):
            var items: [[String: Any]] = []
            var skipped: [String] = []
            var textBytes = 0
            for row in rows {
                guard (row["kind"] as? String) == "file",
                      let rowPath = row["path"] as? String else { continue }
                let bytes = (row["bytes"] as? NSNumber)?.intValue ?? 0
                var content: String?
                if bytes <= 256 * 1024, items.count < 24, textBytes + bytes <= 1024 * 1024,
                   case .success(let data) = await readPayload(sessionId: sessionId, path: rowPath),
                   data.count <= 256 * 1024 {
                    content = String(data: data, encoding: .utf8)
                    if content != nil {
                        textBytes += data.count
                        let relative = rowPath == path
                            ? (path as NSString).lastPathComponent
                            : String(rowPath.dropFirst(path.count + (path.hasSuffix("/") ? 0 : 1)))
                        items.append(["path": rowPath, "relative": relative,
                                      "content": content!, "sha256": sha256Hex(data),
                                      "bytes": data.count])
                        continue
                    }
                }
                skipped.append(rowPath)
            }
            return .success(["items": items, "skipped": skipped,
                             "truncated": !skipped.isEmpty, "path": path,
                             "project_modified": false])
        }
    }

    // MARK: - copy / move / rename (GuestAdvanced)

    private static func advanced(sessionId: String, operation: String, path: String,
                                 arguments: [String: Any]) async -> Result<[String: Any], DylixSandboxError> {
        let move = operation == "move" || operation == "rename"
        var sources: [String] = operation == "rename"
            ? [path]
            : (arguments["paths"] as? [String]) ?? []
        guard !sources.isEmpty, sources.count <= 50,
              let rawDestination = arguments["destination"] as? String,
              let destination = validGuestPath(rawDestination) else {
            return .failure(.message("请选择 1–50 项及有效目标目录"))
        }
        sources = sources.map { ($0 as NSString).standardizingPath }
        guard destination == "/workspace" || destination.hasPrefix("/workspace/") else {
            return .failure(.message("复制与移动目标仅限 /workspace"))
        }
        if move {
            for source in sources where !source.hasPrefix("/workspace/") {
                return .failure(.message("移动与改名仅限 /workspace 内的文件"))
            }
        }
        var targets: [String] = []
        for source in sources {
            let target = operation == "rename"
                ? destination
                : (destination as NSString).appendingPathComponent(
                    (source as NSString).lastPathComponent)
            let standardized = (target as NSString).standardizingPath
            if standardized == source || standardized.hasPrefix(source + "/")
                || targets.contains(standardized) {
                return .failure(.message("目标已存在、重复或处于源目录内部，未覆盖任何文件"))
            }
            targets.append(standardized)
        }
        for i in sources.indices {
            for j in sources.indices where j > i {
                if sources[j].hasPrefix(sources[i] + "/") || sources[i].hasPrefix(sources[j] + "/") {
                    return .failure(.message("不能同时选择目录及其子项"))
                }
            }
        }
        // One guest script: GuestPath checks, existence checks, 64 MiB
        // total, execute with rollback. Control characters are already
        // rejected host-side, so newline-separated bookkeeping is safe.
        var script = "set -f\n"
        for source in sources {
            script += guestPathScript(path: source, allowMissingFinal: false) + "\n"
            script += "[ -e \(q(source)) ] || { echo \"DYLIX_ERR 路径不存在或不可读取\" >&2; exit 41; }\n"
            script += "if find \(q(source)) -type l 2>/dev/null | head -n 1 | grep -q .; then echo \"DYLIX_ERR 不跟随链接，不访问设备或特殊文件\" >&2; exit 41; fi\n"
        }
        script += guestPathScript(path: destination, allowMissingFinal: operation == "rename") + "\n"
        for target in targets {
            script += "if [ -e \(q(target)) ] || [ -L \(q(target)) ]; then echo \"DYLIX_ERR 目标已存在、重复或处于源目录内部，未覆盖任何文件\" >&2; exit 41; fi\n"
        }
        let totalExpr = sources.map { "find \(q($0)) -type f -exec stat -c %s {} \\; 2>/dev/null" }
            .joined(separator: " | ")
        script += "_total=$( { \(totalExpr); } | awk '{s+=$1} END {print s+0}' )\n"
        script += "[ \"$_total\" -le 67108864 ] || { echo \"DYLIX_ERR 目录处理上限为 64 MiB\" >&2; exit 41; }\n"
        script += "_created=\"\"; _moved=\"\"\n"
        script += """
        _rollback() {
          printf %s "$_moved" | while IFS= read -r _line; do
            [ -z "$_line" ] && continue
            _t="${_line%%	*}"; _s="${_line##*	}"
            mv -- "$_t" "$_s" 2>/dev/null
          done
          printf %s "$_created" | while IFS= read -r _t; do
            [ -z "$_t" ] && continue
            rm -rf -- "$_t" 2>/dev/null
          done
        }
        """
        for (source, target) in zip(sources, targets) {
            if move {
                script += "mv -- \(q(source)) \(q(target)) || { _rollback; echo \"DYLIX_ERR 移动失败，正在回滚本次已移动项\" >&2; exit 41; }\n"
                script += "_moved=\"${_moved}\(target)::\(source)\n\"\n"
            } else {
                script += "cp -r -- \(q(source)) \(q(target)) || { _rollback; echo \"DYLIX_ERR 目录复制失败\" >&2; exit 41; }\n"
                script += "_created=\"${_created}\(target)\n\"\n"
                script += "find \(q(target)) -type d -exec chmod 700 {} + 2>/dev/null; find \(q(target)) -type f -exec chmod 600 {} + 2>/dev/null\n"
            }
        }
        script += "printf 'TOTAL %s' \"$_total\"\n"
        switch await runChecked(sessionId: sessionId, script: script) {
        case .failure(let error): return .failure(error)
        case .success(let output):
            let bytes = output.split(separator: " ").last.flatMap { Int($0) } ?? 0
            return .success(["operation": operation, "count": sources.count,
                             "bytes": bytes, "destination": destination,
                             "project_modified": false])
        }
    }
}

// MARK: - performProcess / preview / analyze / installs

extension DylixSandboxOps {

    /// The retired runtime's performProcess dispatch, on the PTY table.
    static func performProcess(sessionId: String, operation: String,
                               arguments: [String: Any]) async -> Result<[String: Any], DylixSandboxError> {
        guard !sessionId.isEmpty else {
            return .failure(.message("进程必须属于有效会话"))
        }
        let table = DylixPTYSessionTable.shared
        do { try DylixSandboxCore.ensureGuestReady() }
        catch { return .failure(DylixSandboxCore.boxError(error)) }
        DylixSandboxCore.installTableHook()
        switch operation {
        case "list":
            return .success(["processes": table.listProcesses(sessionId: sessionId),
                             "appRestartResumesProcesses": false])
        case "start":
            // Tool autoload first, exactly where the retired runtime did
            // it (its autoInstallForSession ran on process start).
            await DylixToolBatch.shared.autoInstallForSession(sessionId)
            do {
                let info = try table.startProcess(
                    sessionId: sessionId,
                    command: arguments["command"] as? String ?? "",
                    columns: (arguments["columns"] as? NSNumber)?.intValue ?? 100,
                    rows: (arguments["rows"] as? NSNumber)?.intValue ?? 30,
                    timeout: (arguments["timeout"] as? NSNumber)?.doubleValue ?? 0)
                return .success(info)
            } catch { return .failure(DylixSandboxCore.boxError(error)) }
        case "read":
            do {
                let info = try await table.readProcess(
                    sessionId: sessionId,
                    processId: arguments["process_id"] as? String ?? "",
                    offset: (arguments["offset"] as? NSNumber)?.uint64Value ?? 0,
                    maxBytes: (arguments["max_bytes"] as? NSNumber)?.intValue ?? 8192,
                    waitSeconds: (arguments["wait_seconds"] as? NSNumber)?.doubleValue ?? 0)
                return .success(info)
            } catch { return .failure(DylixSandboxCore.boxError(error)) }
        case "write":
            do {
                return .success(try table.writeProcess(
                    sessionId: sessionId,
                    processId: arguments["process_id"] as? String ?? "",
                    input: arguments["input"] as? String ?? ""))
            } catch { return .failure(DylixSandboxCore.boxError(error)) }
        case "resize":
            do {
                return .success(try table.resizeProcess(
                    sessionId: sessionId,
                    processId: arguments["process_id"] as? String ?? "",
                    columns: (arguments["columns"] as? NSNumber)?.intValue ?? 80,
                    rows: (arguments["rows"] as? NSNumber)?.intValue ?? 24))
            } catch { return .failure(DylixSandboxCore.boxError(error)) }
        case "stop":
            do {
                return .success(try table.stopProcess(
                    sessionId: sessionId,
                    processId: arguments["process_id"] as? String ?? ""))
            } catch { return .failure(DylixSandboxCore.boxError(error)) }
        default:
            return .failure(.message("不支持此进程操作"))
        }
    }

    // MARK: - Preview (listener URLs)

    static func ownsPreviewURL(_ url: URL, processId: String, sessionId: String) -> Bool {
        let state = DylixPTYSessionTable.shared
            .listenerState(sessionId: sessionId, processId: processId)
        guard state.exists, state.running,
              url.scheme == "http", url.host == "127.0.0.1",
              url.user == nil, url.password == nil,
              let port = url.port, port > 0 else { return false }
        return state.ports.contains(port)
    }

    static func preview(sessionId: String, processId: String,
                        port: Int, path: String) -> Result<[String: Any], DylixSandboxError> {
        let state = DylixPTYSessionTable.shared
            .listenerState(sessionId: sessionId, processId: processId)
        var selected = port
        if selected == 0, let first = state.ports.first { selected = first }
        let relative = path.isEmpty ? "/" : path
        guard relative.hasPrefix("/"), !relative.hasPrefix("//"),
              relative.count <= 4096,
              !relative.unicodeScalars.contains(where: { $0.value < 32 }) else {
            return .failure(.message("请输入预览路径，例如 /index.html，不是外部 URL"))
        }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = selected
        components.percentEncodedPath = relative.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed) ?? relative
        guard let url = components.url,
              ownsPreviewURL(url, processId: processId, sessionId: sessionId) else {
            return .failure(.message("该进程没有对应的本机 HTTP 监听端口；请先启动服务器，再列出进程确认 ports"))
        }
        return .success(["url": url.absoluteString, "process_id": processId,
                         "port": selected, "local_only": true])
    }

    // MARK: - sandbox_reverse analysis (radare2 command lines verbatim)

    static func analyze(sessionId: String, fileURL: URL,
                        arguments: [String: Any]) async -> Result<[String: Any], DylixSandboxError> {
        let operation = arguments["operation"] as? String ?? ""
        let operations: Set<String> = ["decompile", "functions", "cfg", "xrefs",
                                       "disassemble", "strings", "imports",
                                       "sections", "pcode"]
        guard operations.contains(operation) else {
            return .failure(.message("逆向操作无效"))
        }
        var address: UInt64 = 0
        let needsAddress: Set<String> = ["decompile", "cfg", "xrefs", "disassemble", "pcode"]
        if needsAddress.contains(operation) {
            let raw = arguments["address"] as? String ?? ""
            let scanner = Scanner(string: raw)
            var scanned: UInt64 = 0
            guard scanner.scanHexInt64(&scanned), scanner.isAtEnd, scanned & 3 == 0 else {
                return .failure(.message("请使用已确认的对齐十六进制函数地址"))
            }
            address = scanned
        }
        do { try DylixSandboxCore.ensureGuestReady() }
        catch { return .failure(DylixSandboxCore.boxError(error)) }
        // Probe radare2 first (the retired runtime's gate + text).
        let probe = await fileOperation(sessionId: sessionId, operation: "probe",
                                        path: "/opt/dylix-reverse/usr/bin/radare2",
                                        arguments: [:])
        guard case .success(let probeInfo) = probe,
              (probeInfo["executable"] as? Bool) == true else {
            return .failure(.message("本会话尚未安装逆向工具包；先 sandbox_reverse(operation=install)，用 process_read 确认退出码为 0"))
        }
        let inputPath: String
        do {
            inputPath = try DylixProjectImport.importFileIntoGuest(
                hostURL: fileURL, name: "analysis-input.macho", sessionId: sessionId)
        } catch { return .failure(DylixSandboxCore.boxError(error)) }
        var inputSHA = ""
        if let handle = try? FileHandle(forReadingFrom: fileURL) {
            var hasher = SHA256()
            while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
            inputSHA = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }
        let identifier = UUID().uuidString
        let dir = "/workspace/analysis/" + identifier
        let ext = operation == "decompile" ? "c" : (operation == "pcode" ? "txt" : "json")
        let output = dir + "/" + operation + "." + ext
        let addr = String(format: "0x%llx", address)
        let commands: [String: String] = [
            "decompile": "af @ \(addr);pdg @ \(addr)",
            "functions": "aa;aflj",
            "cfg": "af @ \(addr);agfj @ \(addr)",
            "xrefs": "aa;axtj @ \(addr)",
            "disassemble": "pdj 128 @ \(addr)",
            "strings": "izj",
            "imports": "iij",
            "sections": "iSj",
            "pcode": "s \(addr);pdgsd 32",
        ]
        let diag = dir + "/diagnostic.txt"
        let command = "mkdir -p \(q(dir)) || exit 1; "
            + "R2_PREFIX=/opt/dylix-reverse/usr "
            + "R2_LIBR_PLUGINS=/opt/dylix-reverse/usr/lib/radare2/6.2.6 "
            + "SLEIGHHOME=/opt/dylix-reverse/usr/lib/radare2/6.2.6/r2ghidra_sleigh "
            + "timeout -s KILL 120 /opt/dylix-reverse/lib/ld-musl-aarch64.so.1 "
            + "--library-path /opt/dylix-reverse/lib:/opt/dylix-reverse/usr/lib "
            + "/opt/dylix-reverse/usr/bin/radare2 -N -q -e scr.color=0 "
            + "-e scr.interactive=false -e bin.cache=true "
            + "-e dir.plugins=/opt/dylix-reverse/usr/lib/radare2/6.2.6 "
            + "-c \(q((commands[operation] ?? "") + ";q!")) \(q(inputPath)) "
            + "> \(q(output)) 2> \(q(diag)); rc=$?; "
            + "printf 'DYLIX_ANALYSIS_EXIT=%s\\n' \"$rc\"; head -c 1024 \(q(diag)); exit \"$rc\""
        do {
            var info = try DylixPTYSessionTable.shared.startProcess(
                sessionId: sessionId, command: command, timeout: 130)
            info["output_path"] = output
            info["engine"] = "radare2 6.2.6 + Ghidra native (r2ghidra)"
            info["operation"] = operation
            info["input_sha256"] = inputSHA
            info["note"] = "任务已启动，尚未证明分析成功。用 process_read 确认退出码，再 sandbox_files read 读取结果。反编译是近似 C，不是原始源码；空/null/错误 JSON 不能当成功。分析超时 120 秒，输入只读，结果留在本会话 Linux；可导出分享。"
            return .success(info)
        } catch { return .failure(DylixSandboxCore.boxError(error)) }
    }

    // MARK: - Tool installs (process-shaped, like the retired runtime)

    /// Shared install watcher: mirrors watchToolInstall /
    /// observeToolProcess bookkeeping once the install process exits.
    private static func watchInstall(processId: String, identifier: String,
                                     marker: String?, defaultsKey: String?) {
        DylixPTYSessionTable.shared.setExitObserver(processId: processId) { record in
            let output = DylixPTYSessionTable.shared.outputTail(processId: processId)
            let success = record.exitCode == 0 && !record.cancelled && !record.timedOut
                && (marker == nil || output.contains(marker!))
            if let defaultsKey {
                // Archive tiers: success sets the autoload preference.
                if success { UserDefaults.standard.set(true, forKey: defaultsKey) }
            } else {
                // Catalog packages: maintain the selected-packages list.
                var selected = UserDefaults.standard.stringArray(
                    forKey: DylixToolTiers.selectedPackagesKey) ?? []
                if success {
                    if !selected.contains(identifier) { selected.append(identifier) }
                } else {
                    selected.removeAll { $0 == identifier }
                }
                UserDefaults.standard.set(selected, forKey: DylixToolTiers.selectedPackagesKey)
            }
        }
    }

    static func installPackage(sessionId: String,
                               identifier: String) -> Result<[String: Any], DylixSandboxError> {
        guard let command = DylixToolTiers.installCommand(for: identifier) else {
            return .failure(.message("未知工具"))
        }
        do { try DylixSandboxCore.ensureGuestReady() }
        catch { return .failure(DylixSandboxCore.boxError(error)) }
        do {
            let info = try DylixPTYSessionTable.shared.startProcess(
                sessionId: sessionId, command: command, timeout: 600, toolInstall: true)
            if let pid = info["process_id"] as? String {
                DylixPTYSessionTable.shared.setToolIdentifier(identifier, processId: pid)
                watchInstall(processId: pid, identifier: identifier,
                             marker: nil, defaultsKey: nil)
            }
            return .success(info)
        } catch { return .failure(DylixSandboxCore.boxError(error)) }
    }

    static func installArchiveTier(sessionId: String,
                                   tierId: String) async -> Result<[String: Any], DylixSandboxError> {
        guard let tier = DylixToolTiers.archiveTier(for: tierId) else {
            return .failure(.message("未知工具包"))
        }
        do { try DylixSandboxCore.ensureGuestReady() }
        catch { return .failure(DylixSandboxCore.boxError(error)) }
        // Already installed: the retired runtime returned immediately
        // and (re)armed the autoload preference.
        if let inventory = try? await DylixToolBatch.shared.toolInventory(sessionId: sessionId),
           inventory[tierId]?.installed == true {
            if let key = DylixToolTiers.autoloadPreference(for: tierId) {
                UserDefaults.standard.set(true, forKey: key)
            }
            return .success(["installed": true, "state": "installed"])
        }
        let archivePath: String
        do {
            archivePath = try await DylixPinnedResourceStore.shared.fetch(tierId) { _ in }
        } catch { return .failure(DylixSandboxCore.boxError(error)) }
        guard DylixRootCatalog.sha256Hex(ofFileAtPath: archivePath) == tier.sha256 else {
            return .failure(.message(tierId == "developer-tools"
                ? "离线开发工具包缺失或校验失败，请重新安装完整版本"
                : "离线逆向工具包缺失或哈希不符"))
        }
        if tierId == "developer-tools" {
            let marker = RootfsManager.shared.rootfsMarkerSHA()
            if let marker, marker != DylixRootCatalog.rootfsSHA321 {
                return .failure(.message("离线开发包仅适配 Alpine 3.21；当前版本请在终端通过官方签名 apk 源安装 python3 py3-pip nodejs npm git 等工具，或恢复 3.21 快照。"))
            }
        }
        let guestPath: String
        do {
            guestPath = try DylixProjectImport.importFileIntoGuest(
                hostURL: URL(fileURLWithPath: archivePath),
                name: tierId + ".tar", sessionId: sessionId)
        } catch { return .failure(DylixSandboxCore.boxError(error)) }
        let command = tierId == "developer-tools"
            ? DylixToolTiers.developerInstallCommand(archiveGuestPath: guestPath)
            : DylixToolTiers.reverseInstallCommand(archiveGuestPath: guestPath)
        do {
            let info = try DylixPTYSessionTable.shared.startProcess(
                sessionId: sessionId, command: command, timeout: 600, toolInstall: true)
            if let pid = info["process_id"] as? String {
                DylixPTYSessionTable.shared.setToolIdentifier(tierId, processId: pid)
                watchInstall(processId: pid, identifier: tierId,
                             marker: tier.installedMarker,
                             defaultsKey: DylixToolTiers.autoloadPreference(for: tierId))
            }
            return .success(info)
        } catch { return .failure(DylixSandboxCore.boxError(error)) }
    }

    static func uninstallTool(sessionId: String,
                              identifier: String) async -> Result<[String: Any], DylixSandboxError> {
        do {
            try await DylixToolBatch.shared.uninstall(identifier, sessionId: sessionId)
            return .success(["installed": false, "state": "notInstalled",
                             "identifier": identifier])
        } catch { return .failure(DylixSandboxCore.boxError(error)) }
    }

    /// Inventory rows for the façade to finish (it adds the ObjC-side
    /// DXResourceStore cached/download fields for the tiers, exactly
    /// where the retired runtime's .inc composed them).
    static func toolInventory(sessionId: String) async -> [String: [String: Any]] {
        let table = DylixPTYSessionTable.shared
        var rows: [String: [String: Any]] = [:]
        let inventory = (try? await DylixToolBatch.shared.toolInventory(sessionId: sessionId)) ?? [:]
        for (identifier, row) in inventory {
            var composed: [String: Any] = ["installed": row.installed,
                                           "managed": row.managed,
                                           "state": row.state]
            if let active = table.activeToolRecord(sessionId: sessionId, identifier: identifier) {
                composed["state"] = active.running ? "installing" : (active.exitCode == 0 ? "installed" : "failed")
                composed["process_id"] = active.id
                if !active.running, active.exitCode != 0 {
                    composed["error"] = "安装进程退出码 \(active.exitCode ?? -1)"
                }
            }
            rows[identifier] = composed
        }
        return rows
    }
}
