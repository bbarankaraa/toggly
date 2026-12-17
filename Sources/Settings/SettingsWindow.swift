import AppKit
import SwiftUI

final class SettingsWindowController: AppWindowController {
    static let shared = SettingsWindowController()

    private init() {
        super.init(Spec(title: "Toggly Ayarları", size: NSSize(width: 480, height: 640)))
    }

    override func makeContent() -> AnyView { AnyView(SettingsView(settings: .shared)) }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section("Genel") {
                Toggle("Oturum açıldığında Toggly'yi başlat", isOn: $settings.launchAtLogin)
                Toggle(isOn: $settings.compactPanel) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kompakt mod")
                        Text("Paneldeki kutucuklar küçülür, yalnızca özelliğin adı görünür")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Toggle("Tam kapla", isOn: $settings.snapMaximizeEnabled)
                HStack {
                    Text("Kısayol").foregroundStyle(.secondary)
                    Spacer()
                    ShortcutRecorder(shortcut: settings.snapMaximizeShortcut) { settings.snapMaximizeShortcut = $0 }
                }
                .disabled(!settings.snapMaximizeEnabled)

                Toggle("Neredeyse kapla (ekranın %90'ı, ortada)", isOn: $settings.snapAlmostEnabled)
                HStack {
                    Text("Kısayol").foregroundStyle(.secondary)
                    Spacer()
                    ShortcutRecorder(shortcut: settings.snapAlmostShortcut) { settings.snapAlmostShortcut = $0 }
                }
                .disabled(!settings.snapAlmostEnabled)
            } header: {
                Text("Pencere yerleştirme")
            } footer: {
                Text("Herhangi bir uygulamadayken kısayola bas, öndeki pencere yeniden boyutlanır. Kısayolu değiştirmek için düğmeye tıklayıp yeni tuşlara bas; ⌫ siler, ESC vazgeçer. Erişilebilirlik izni gerekir.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Paneldeki kutucuklar")
                        Text("\(settings.visibleFeatures.count)/\(Feature.allCases.count) kutucuk panelde · sırala, kaldır veya geri ekle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Özelleştir…") { PanelOrderWindowController.shared.show() }
                }
            }

            Section("Klavye ışığı") {
                HStack {
                    Text("Açılış parlaklığı")
                    Slider(value: $settings.keyboardLevel, in: 0.1...1.0, step: 0.1)
                    Text("%\(Int((settings.keyboardLevel * 100).rounded()))")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }

            Section("Metin kopyalama") {
                Picker("Tanıma dili", selection: $settings.ocrLanguage) {
                    ForEach(OCRLanguage.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Satırları tek paragrafta birleştir", isOn: $settings.ocrJoinLines)
            }

            Section("Temizlik modu") {
                Stepper("Çıkmak için ESC sayısı: \(settings.escCount)",
                        value: $settings.escCount, in: 2...10)
            }

            Section("Çöp sepeti") {
                Toggle("Boşaltmadan önce onay sor", isOn: $settings.confirmTrash)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
    }
}
