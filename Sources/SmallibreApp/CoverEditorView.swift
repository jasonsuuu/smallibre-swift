import SwiftUI
import SmallibreCore

struct CoverEditorView: View {
    @Bindable var model: AppModel
    @State private var current: LibraryBook
    @State private var working = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, book: LibraryBook) {
        self.model = model
        _current = State(initialValue: book)
    }

    private var isEPUB: Bool { current.metadata.format == "EPUB" }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Book cover")).font(.system(size: 20, weight: .bold)).tracking(-0.4)
                Text(L("Choose an image for this book’s cover.")).font(.system(size: 13)).foregroundStyle(SmallibreTheme.text2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 14)

            ScrollView {
                VStack(spacing: 14) {
                    BookCover(book: current, root: model.root).frame(width: 156)
                    MetaPill(text: current.hasCustomCover ? L("Custom cover") : L("Original cover"), highlighted: current.hasCustomCover)
                    if let error {
                        Text(error).font(.system(size: 12)).foregroundStyle(SmallibreTheme.destructive)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(SmallibreTheme.group, in: .rect(cornerRadius: 9))
                    }
                    HStack(spacing: 8) {
                        Button(L("Restore Original Cover")) { restore() }
                            .buttonStyle(.control)
                            .disabled(!current.hasCustomCover || working)
                        Spacer(minLength: 8)
                        if working { ProgressView().controlSize(.small) }
                        Button(L("Choose Image…")) { choose() }
                            .buttonStyle(.accentAction)
                            .disabled(working)
                    }
                    Text(explanation).font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24).padding(.vertical, 8)
            }
            .frame(maxHeight: .infinity)

            VStack(spacing: 0) {
                Hairline()
                HStack {
                    Spacer(minLength: 0)
                    Button(L("Done")) { dismiss() }
                        .buttonStyle(.accentAction)
                        .keyboardShortcut(.defaultAction)
                        .disabled(working)
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
            }
            .background(SmallibreTheme.inspector)
        }
        .frame(width: 460, height: 560)
        .background(SmallibreTheme.sheet)
        .foregroundStyle(SmallibreTheme.text)
        .tint(SmallibreTheme.accent)
        .interactiveDismissDisabled(working)
    }

    private var explanation: String {
        isEPUB
            ? L("Used in your library, exported EPUB copies and Kindle conversions. Your original EPUB is never modified.")
            : L("Used for the cover shown in your library. MOBI and AZW3 files still export their original bytes and embedded cover.")
    }

    private func choose() {
        guard let url = model.chooseCoverImage() else { return }
        working = true
        error = nil
        Task {
            defer { working = false }
            do { current = try await model.applyCover(current, from: url) }
            catch { self.error = L(error.localizedDescription) }
        }
    }

    private func restore() {
        working = true
        error = nil
        Task {
            defer { working = false }
            do { current = try await model.restoreCover(current) }
            catch { self.error = L(error.localizedDescription) }
        }
    }
}
