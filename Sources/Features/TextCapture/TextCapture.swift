import AppKit
import SwiftUI
import Vision

enum TextCapture {
    private static var running = false

    static func start() {
        guard !running else { return }
        StatusBarController.shared.closePopover()

        running = true
        let file = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("toggly-ocr-\(UUID().uuidString).png")

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
            runShell("/usr/sbin/screencapture", ["-i", "-x", file.path])
            defer {
                try? FileManager.default.removeItem(at: file)
                DispatchQueue.main.async { running = false }
            }
            guard waitForFile(file, timeout: 8),
                  let src = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }

            let text = recognize(image)
            DispatchQueue.main.async {
                if text.isEmpty {
                    HUD.show("Seçilen alanda yazı bulunamadı", icon: "text.magnifyingglass")
                } else {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    HUD.show("Metin kopyalandı (\(text.count) karakter)", icon: "doc.on.clipboard.fill")
                }
            }
        }
    }

    private static func waitForFile(_ url: URL, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var lastSize: Int = -1
        while Date() < deadline {
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
            if let size, size > 0 {
                if size == lastSize { return true }
                lastSize = size
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return lastSize > 0
    }

    private static func recognize(_ image: CGImage) -> String {
        let settings = AppSettings.shared
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let wanted = settings.ocrLanguage.codes.filter { code in
            supported.contains { $0.lowercased().hasPrefix(String(code.prefix(2)).lowercased()) }
        }
        if !wanted.isEmpty { request.recognitionLanguages = wanted }
        if settings.ocrLanguage == .auto { request.automaticallyDetectsLanguage = true }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do { try handler.perform([request]) } catch { return "" }

        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: settings.ocrJoinLines ? " " : "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum HUD {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?

    static func show(_ text: String, icon: String) {
        hideWork?.cancel()
        panel?.orderOut(nil)

        let view = HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
            Text(text).font(.system(size: 14, weight: .medium))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Capsule().fill(Color.black.opacity(0.78)))
        .fixedSize()

        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let p = NSPanel(contentRect: NSRect(x: screen.midX - size.width / 2, y: screen.minY + 80,
                                            width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; p.animator().alphaValue = 1 }
        panel = p

        let work = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; p.animator().alphaValue = 0 },
                                                 completionHandler: { p.orderOut(nil) })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }
}
