import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var localization = Localization.shared
    @State private var appearance = Appearance.mode
    @State private var ai = AISettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("Settings")).font(.system(size: 20, weight: .bold))
            Text(L("Choose the language of the interface and how Smallibre looks."))
                .font(.system(size: 13)).foregroundStyle(SmallibreTheme.text2)
            FormGroup {
                FormRow(label: L("Language"), labelWidth: 86) {
                    PillPicker(selection: Binding(get: { localization.mode }, set: { localization.select($0) }),
                               options: LanguageMode.allCases) { $0.title }
                    Spacer(minLength: 0)
                }
                Hairline()
                FormRow(label: L("Appearance"), labelWidth: 86) {
                    PillPicker(selection: Binding(get: { appearance }, set: { appearance = $0; Appearance.set($0) }),
                               options: AppearanceMode.allCases) { $0.title }
                    Spacer(minLength: 0)
                }
            }
            Text(L("Translations are added gradually; text that is not translated yet stays in English."))
                .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3)
            Hairline()
            AISettingsForm(settings: ai)
            HStack {
                Spacer()
                Button(L("Done")) { dismiss() }.buttonStyle(.accentAction).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 500)
        .background(SmallibreTheme.sheet).foregroundStyle(SmallibreTheme.text)
    }
}

extension AppearanceMode {
    @MainActor var title: String {
        switch self {
        case .system: L("System")
        case .light: L("Light")
        case .dark: L("Dark")
        }
    }
}
