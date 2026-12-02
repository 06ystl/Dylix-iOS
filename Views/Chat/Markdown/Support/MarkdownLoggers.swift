//
//  MarkdownLoggers.swift
//  Dylix - markdown renderer module (Views/Chat/Markdown)
//
//  Loggers shared across the module (renderer, media attachments, text view,
//  bridge, dylix:// resolution). They were file-private globals while the
//  module was one file; they are internal now that their users live in
//  separate files. Categories are unchanged, so existing log greps still
//  match: DylixImage, AttachDebug, MarkdownResponder.
//
//  Module map and conventions: Bridge/SelectableMarkdownView.swift.
//

import AVFoundation
import Combine
import CoreText
import Photos
import SwiftUI
import UIKit

let imgLogger = AppLogger(category: "DylixImage")
let attachLogger = AppLogger(category: "AttachDebug")
/// [T-ios-resign-first-responder-graph-reentry] Deferred responder-chain walks.
let responderLogger = AppLogger(category: "MarkdownResponder")
