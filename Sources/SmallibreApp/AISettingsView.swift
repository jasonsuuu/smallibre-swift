import SwiftUI

/// Shared connection form, shown in Settings and in the edit sheet's AI popover.
struct AISettingsForm: View {
    @Bindable var settings: AISettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L("AI Fill")).font(.system(size: 13, weight: .semibold)).foregroundStyle(SmallibreTheme.text)
                Spacer(minLength: 8)
                Text(settings.isConfigured ? L("Configured") : L("Not configured"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(settings.isConfigured ? SmallibreTheme.accent : SmallibreTheme.text3)
            }
            FormGroup {
                FormRow(label: L("API URL"), labelWidth: 86) {
                    DesignTextField(placeholder: AISettings.defaultEndpoint, text: $settings.endpoint)
                }
                Hairline()
                FormRow(label: L("Model"), labelWidth: 86) {
                    DesignTextField(placeholder: AISettings.defaultModel, text: $settings.model)
                }
                Hairline()
                FormRow(label: L("API key"), labelWidth: 86) {
                    SecureField(L("API key"), text: $settings.apiKey)
                        .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(SmallibreTheme.text)
                        .accessibilityLabel(L("API key"))
                }
            }
            if settings.keychainFailed {
                Text(L("Could not save the API key to the Keychain. Check Keychain access and try again."))
                    .font(.system(size: 11)).foregroundStyle(SmallibreTheme.destructive).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(L("Uses DeepSeek by default (deepseek-chat). Any OpenAI-compatible Chat Completions API also works. The API key is stored in the macOS Keychain; leave it blank for local models."))
                .font(.system(size: 11)).foregroundStyle(SmallibreTheme.text3).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(L("AI Fill sends only the details shown in the edit form and the file name. Book contents are never uploaded. With DeepSeek, it may also search the web using those details to verify the ISBN."))
                .font(.system(size: 11)).foregroundStyle(SmallibreTheme.text3).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
