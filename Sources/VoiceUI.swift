import AppKit
import SwiftUI

enum PromptENVersion {
    static var current: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.4.0"
    }
}

enum CapsuleMetrics {
    /// grip 26 + 秒译 label 135 + screenshot 28 + mic 28 + divider 1 + compose 30 + close 26
    static let width: CGFloat = 274
}

enum VoiceTheme {
    static let rose = Color(red: 1.00, green: 0.36, blue: 0.47)
    static let tangerine = Color(red: 1.00, green: 0.63, blue: 0.33)
    static let rimColors: [Color] = [rose, tangerine, Color(red: 1.00, green: 0.86, blue: 0.58), rose]
}

/// Record dot for the capsule indicator; the halo breathes with the microphone level.
struct VoiceLevelDot: View {
    let level: Float

    var body: some View {
        ZStack {
            Circle()
                .fill(VoiceTheme.rose.opacity(0.30))
                .frame(width: 15, height: 15)
                .scaleEffect(0.5 + CGFloat(level) * 0.6)
            Circle()
                .fill(VoiceTheme.rose)
                .frame(width: 7, height: 7)
        }
        .frame(width: 15, height: 15)
        .animation(.easeOut(duration: 0.12), value: level)
    }
}

/// The capsule's mic key: tap to start, tap again to finish and insert.
struct CapsuleMicKey: View {
    let isListening: Bool
    let level: Float
    let hotkeyBadge: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isListening {
                    Circle()
                        .fill(VoiceTheme.rose.opacity(0.22))
                        .frame(width: 22, height: 22)
                        .scaleEffect(0.75 + CGFloat(level) * 0.45)
                }
                Image(systemName: isListening ? "stop.fill" : "mic.fill")
                    .font(.system(size: isListening ? 9 : 11, weight: .semibold))
                    .foregroundColor(isListening ? VoiceTheme.rose : .white.opacity(0.75))
            }
            .frame(width: 28, height: 38)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: level)
        }
        .buttonStyle(.plain)
        .help(isListening ? "结束并输入" : "语音输入：说中文，直接输入译文（\(hotkeyBadge)：按住说话，轻按一下免提）")
    }
}

/// Settings: voice input, replace-in-place, and the Accessibility permission both of them need.
struct VoiceAndReplaceSettingsSection: View {
    @ObservedObject var settings: AppSettings
    @State private var trusted = TextInjector.isTrusted

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("语音输入 · 自动替换")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.45))
            HStack {
                Text("语音快捷键")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Picker("", selection: $settings.voiceHotkey) {
                    ForEach(VoiceHotkeyPreset.allCases) { preset in
                        Text(preset.shortBadge).tag(preset)
                    }
                }
                .frame(width: 110)
                .labelsHidden()
            }
            HStack {
                Text("说话语言")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Picker("", selection: $settings.voiceLocale) {
                    ForEach(VoiceLocaleOption.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .frame(width: 110)
                .labelsHidden()
            }
            Toggle("🎙 说完先翻译成目标语言再输入（关闭＝直接输入原话）", isOn: $settings.voiceTranslateBeforeInsert)
                .font(.system(size: 11.5))
            Toggle("✂️ 秒译后自动替换原文（终端、编辑器和其他软件都生效）", isOn: $settings.replaceOriginalOnQuickTranslate)
                .font(.system(size: 11.5))
            Toggle("「切回粘贴」直接粘贴进原来的输入框", isOn: $settings.autoPasteOnReturn)
                .font(.system(size: 11.5))
            HStack(spacing: 6) {
                Image(systemName: trusted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5))
                    .foregroundColor(trusted ? ObsidianTheme.emerald : ObsidianTheme.amber)
                Text(trusted ? "辅助功能已授权：可自动输入、替换" : "需授权「辅助功能」才能自动输入和替换")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !trusted {
                    Button("去授权") {
                        TextInjector.requestTrust()
                        TextInjector.openAccessibilitySettings()
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(ObsidianTheme.emerald)
                    .buttonStyle(.plain)
                    .panelControl()
                }
            }
            .task {
                // Poll while Settings is open so the badge flips as soon as access is granted.
                while !Task.isCancelled {
                    trusted = TextInjector.isTrusted
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
            }
        }
    }
}
