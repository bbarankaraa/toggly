import SwiftUI

enum Feature: String, CaseIterable, Identifiable {
    case mic, keyboard, appearance, trash, cleaner, memory, startup, servers, files, uninstaller, eject, hidden, textCapture, cleaning
    var id: String { rawValue }

    var title: String {
        switch self {
        case .mic: return "Mikrofon"
        case .keyboard: return "Klavye Işığı"
        case .appearance: return "Koyu / Açık Mod"
        case .trash: return "Çöpü Boşalt"
        case .cleaner: return "Sistem Temizliği"
        case .memory: return "Bellek Temizliği"
        case .startup: return "Başlangıç ve Arka Plan"
        case .servers: return "Açık Sunucular"
        case .files: return "Büyük ve Kopya Dosyalar"
        case .uninstaller: return "Uygulama Kaldır"
        case .eject: return "Diskleri Çıkar"
        case .hidden: return "Gizli Dosyalar"
        case .textCapture: return "Metin Kopyala"
        case .cleaning: return "Temizlik Modu"
        }
    }

    var panelTitle: String {
        switch self {
        case .appearance: return "Görünüm"
        case .cleaner: return "Temizlik"
        case .memory: return "Bellek"
        case .startup: return "Başlangıç"
        case .servers: return "Sunucular"
        case .files: return "Dosyalar"
        case .uninstaller: return "Kaldırıcı"
        default: return title
        }
    }

    var icon: String {
        switch self {
        case .mic: return "mic.fill"
        case .keyboard: return "light.max"
        case .appearance: return "moon.fill"
        case .trash: return "trash.fill"
        case .cleaner: return "wand.and.stars"
        case .memory: return "memorychip"
        case .startup: return "bolt.fill"
        case .servers: return "server.rack"
        case .files: return "doc.on.doc.fill"
        case .uninstaller: return "xmark.app.fill"
        case .eject: return "eject.fill"
        case .hidden: return "eye.fill"
        case .textCapture: return "text.viewfinder"
        case .cleaning: return "sparkles"
        }
    }

    var tint: Color {
        switch self {
        case .mic: return .red
        case .keyboard: return .orange
        case .appearance: return .indigo
        case .trash: return .gray
        case .cleaner: return .teal
        case .memory: return .cyan
        case .startup: return .yellow
        case .servers: return .mint
        case .files: return .brown
        case .uninstaller: return .pink
        case .eject: return .blue
        case .hidden: return .purple
        case .textCapture: return .green
        case .cleaning: return .indigo
        }
    }

    var caption: String {
        switch self {
        case .trash: return "Kalıcı"
        case .cleaner: return "Çöp dosyalar"
        case .memory: return "RAM boşalt"
        case .startup: return "Arka plan"
        case .files: return "Büyük, kopya"
        case .uninstaller: return "Uygulama sil"
        case .eject: return "Harici"
        case .textCapture: return "Ekrandan"
        case .cleaning: return "Klavye kilidi"
        case .mic, .keyboard, .appearance, .hidden, .servers: return ""
        }
    }
}

struct TileModel {
    var icon: String
    var title: String
    var subtitle: String
    var active: Bool
    var tint: Color
}
