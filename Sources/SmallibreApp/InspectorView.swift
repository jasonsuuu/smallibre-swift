import SwiftUI
import SmallibreCore

struct InspectorView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if model.selectedLibraryBooks.count > 1 {
                VStack(spacing: 12) {
                    Image(systemName: "books.vertical").font(.system(size: 30)).foregroundStyle(SmallibreTheme.text3)
                    Text(L("%d books selected", model.selectedLibraryBooks.count)).font(.headline)
                    Button(L("Edit Selected Details…")) { model.editSelectedBooks() }.buttonStyle(.accentAction)
                    Text(L("Choose which fields to change for all selected books."))
                        .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text2).multilineTextAlignment(.center)
                }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let book = model.selected {
                bookDetails(book)
            } else if let book = model.selectedDeviceBook {
                deviceDetails(book)
            } else {
                emptyState
            }
        }
        .background(SmallibreTheme.inspector)
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            Image(systemName: Glyph.format).font(.system(size: 30, weight: .light))
                .foregroundStyle(SmallibreTheme.text3).accessibilityHidden(true)
            Text(L("A closer look")).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(SmallibreTheme.text).padding(.top, 14)
            Text(L("Select a book to see its details, make it yours, or take it with you."))
                .font(.system(size: 13)).foregroundStyle(SmallibreTheme.text2)
                .multilineTextAlignment(.center).lineSpacing(4).padding(.top, 4)
        }
        .padding(.horizontal, 30).padding(.vertical, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func bookDetails(_ book: LibraryBook) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BookCover(book: book, root: model.root).frame(width: 136)
                    .frame(maxWidth: .infinity).padding(.top, 6).padding(.bottom, 18)
                title(book.metadata.title)
                author(book.metadata.authors)
                HStack(spacing: 6) {
                    MetaPill(text: book.metadata.format)
                    MetaPill(text: ByteCountFormatter.string(fromByteCount: Int64(book.byteCount), countStyle: .file))
                    if book.typography.enabled { MetaPill(text: L("Personalized"), highlighted: true) }
                }
                .frame(maxWidth: .infinity).padding(.top, 10)

                VStack(spacing: 8) {
                    Button { model.reader.sendToDevice(book, model: model) } label: {
                        actionLabel(model.reader.deviceMatch(book) == nil ? L("Send to Kindle") : L("On Kindle"), Glyph.send)
                    }
                    .buttonStyle(.accentAction(height: 30, fillsWidth: true))
                    .disabled(model.operation != nil || model.reader.busy || !model.reader.libraryReady || model.reader.deviceMatch(book) != nil)
                    Button { model.openPreview(book) } label: { actionLabel(L("Preview Book"), Glyph.book) }
                        .buttonStyle(.control(height: 28, fillsWidth: true))
                        .disabled(book.metadata.format != "EPUB" || model.operation != nil)
                    Button { model.editing = book } label: { actionLabel(L("Details & Typography…"), Glyph.details) }
                        .buttonStyle(.control(height: 28, fillsWidth: true))
                    Button { model.coverEditing = book } label: { actionLabel(L("Change Cover…"), Glyph.cover) }
                        .buttonStyle(.control(height: 28, fillsWidth: true))
                    Button { model.metadataBook = book } label: { actionLabel(L("Find Book Details…"), Glyph.search) }
                        .buttonStyle(.control(height: 28, fillsWidth: true))
                    if model.reader.busy {
                        ProgressView(model.reader.status ?? L("Working with device…"))
                            .progressViewStyle(.linear)
                            .font(.system(size: 11)).foregroundStyle(SmallibreTheme.text2)
                            .padding(.top, 2)
                        Button(L("Stop")) { model.reader.cancel() }
                            .buttonStyle(.control(height: 26, fontSize: 12, fillsWidth: true))
                    }
                }
                .padding(.top, 18)

                Hairline().padding(.top, 20)
                Grid(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline), horizontalSpacing: 14, verticalSpacing: 9) {
                    detailRow(L("Language"), book.metadata.language.isEmpty ? L("Not specified") : Locale.current.localizedString(forLanguageCode: book.metadata.language) ?? book.metadata.language)
                    if !book.metadata.publisher.isEmpty { detailRow(L("Publisher"), book.metadata.publisher) }
                    if let year = book.metadata.publishedYear { detailRow(L("Published"), year) }
                    detailRow(L("Reading"), book.organization.isRead ? L("Read") : L("Unread"))
                    if !book.organization.series.isEmpty { detailRow(L("Series"), book.organization.seriesLabel) }
                    if !book.organization.tags.isEmpty { detailRow(L("Tags"), book.organization.tags.joined(separator: ", ")) }
                    detailRow(L("Added"), book.addedAt.formatted(date: .abbreviated, time: .omitted))
                    GridRow {
                        Text(L("File")).foregroundStyle(SmallibreTheme.text3)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(book.originalFilename).foregroundStyle(SmallibreTheme.text2)
                                .textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                            Button { model.revealOriginal(book) } label: {
                                Image(systemName: "folder").font(.system(size: 11))
                            }
                            .buttonStyle(.control(height: 22, radius: 5, fontSize: 11))
                            .help(L("Show original in Finder"))
                            .accessibilityLabel(L("Show original in Finder"))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !book.metadata.identifier.isEmpty { detailRow(L("ISBN"), book.metadata.identifier, secondary: true) }
                }
                .font(.system(size: 12)).padding(.top, 14)

                if !book.metadata.description.isEmpty {
                    Hairline().padding(.top, 16)
                    Text(book.metadata.description)
                        .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text2).lineSpacing(4.5)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 24)
        }
    }

    /// A book found on the reader with no library counterpart: read-only, and it says so.
    private func deviceDetails(_ book: ReaderBook) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                RoundedRectangle(cornerRadius: 7).fill(SmallibreTheme.fill)
                    .frame(width: 136, height: 204)
                    .overlay { Image(systemName: Glyph.book).font(.system(size: 34, weight: .light)).foregroundStyle(SmallibreTheme.text3) }
                    .accessibilityLabel(L("Book on device"))
                    .frame(maxWidth: .infinity).padding(.top, 6).padding(.bottom, 18)
                title(book.title)
                author(book.metadata?.authors ?? [])
                HStack(spacing: 6) {
                    MetaPill(text: book.formatLabel)
                    MetaPill(text: book.byteCount > 0 ? ByteCountFormatter.string(fromByteCount: Int64(book.byteCount), countStyle: .file) : L("Size unavailable"))
                }
                .frame(maxWidth: .infinity).padding(.top, 10)
                HStack(spacing: 6) {
                    Image(systemName: Glyph.device).font(.system(size: 11))
                    Text(L("On device · not in your library"))
                }
                .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3)
                .frame(maxWidth: .infinity).padding(.top, 10)

                Hairline().padding(.top, 20)
                Grid(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline), horizontalSpacing: 14, verticalSpacing: 9) {
                    if let metadata = book.metadata {
                        if !metadata.language.isEmpty { detailRow(L("Language"), Locale.current.localizedString(forLanguageCode: metadata.language) ?? metadata.language) }
                        if !metadata.publisher.isEmpty { detailRow(L("Publisher"), metadata.publisher) }
                        if let year = metadata.publishedYear { detailRow(L("Published"), year) }
                        if !metadata.identifier.isEmpty { detailRow(L("ISBN"), metadata.identifier, secondary: true) }
                    }
                    detailRow(L("File"), book.relativePath, secondary: true)
                }
                .font(.system(size: 12)).padding(.top, 14)

                if book.metadata == nil {
                    Text(L("Book metadata is unavailable. Showing the device filename and file details."))
                        .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                }
                if let description = book.metadata?.description, !description.isEmpty {
                    Hairline().padding(.top, 16)
                    Text(description)
                        .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text2).lineSpacing(4.5)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                }
                if let issue = book.issue {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "info.circle").font(.system(size: 11))
                        Text(issue).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3).padding(.top, 12)
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 24)
        }
    }

    private func title(_ value: String) -> some View {
        Text(value).font(.system(size: 17, weight: .bold)).tracking(-0.25)
            .foregroundStyle(SmallibreTheme.text).multilineTextAlignment(.center)
            .textSelection(.enabled).frame(maxWidth: .infinity)
    }
    private func author(_ authors: [String]) -> some View {
        Text(authors.isEmpty ? L("Unknown author") : authors.joined(separator: ", "))
            .font(.system(size: 13)).foregroundStyle(SmallibreTheme.text2)
            .multilineTextAlignment(.center).textSelection(.enabled)
            .frame(maxWidth: .infinity).padding(.top, 3)
    }
    private func actionLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 7) { Image(systemName: symbol).font(.system(size: 13)); Text(title) }
    }
    private func detailRow(_ label: String, _ value: String, secondary: Bool = false) -> some View {
        GridRow {
            Text(label).foregroundStyle(SmallibreTheme.text3)
            Text(value).foregroundStyle(secondary ? SmallibreTheme.text2 : SmallibreTheme.text)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct EditBookView: View {
    @Bindable var model: AppModel
    @State var book: LibraryBook
    @State private var authors: String
    @State private var published: String
    @State private var tags: String
    @State private var seriesNumber: String
    @State private var saving = false
    @State private var validationError: String?
    @State private var supportsTypography: Bool?
    @State private var coverWorking = false
    @State private var coverError: String?
    @State private var ai = AISettings.shared
    @State private var aiWorking = false
    @State private var aiError: String?
    @State private var aiNotice: String?
    @State private var showingAISettings = false
    @State private var aiTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    init(model: AppModel, book: LibraryBook) { self.model = model; self._book = State(initialValue: book); self._authors = State(initialValue: book.metadata.authors.joined(separator: "; "))
        self._published = State(initialValue: book.metadata.published ?? "")
        self._tags = State(initialValue: book.organization.tags.joined(separator: "; "))
        self._seriesNumber = State(initialValue: book.organization.seriesNumber.map { String($0) } ?? "")
    }

    private var isEPUB: Bool { book.metadata.format == "EPUB" }
    /// nil while the store is still answering; the controls stay inert until it does.
    private var typographyLocked: Bool { supportsTypography == nil }
    private var lineLabel: String { book.typography.lineHeight.formatted(.number.precision(.fractionLength(1))) }
    private var marginLabel: String { "\(Int(book.typography.marginPercent))%" }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Make it yours")).font(.system(size: 20, weight: .bold)).tracking(-0.4).foregroundStyle(SmallibreTheme.text)
                Text(L("Small adjustments. A better reading experience.")).font(.system(size: 13)).foregroundStyle(SmallibreTheme.text2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section(L("Cover")) {
                        HStack(alignment: .top, spacing: 16) {
                            BookCover(book: book, root: model.root).frame(width: 80)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Button(L("Choose Image…")) { chooseCover() }
                                        .buttonStyle(.control(height: 26, fontSize: 12))
                                        .disabled(coverWorking)
                                    Button(L("Restore Original Cover")) { restoreCover() }
                                        .buttonStyle(.control(height: 26, fontSize: 12))
                                        .disabled(!book.hasCustomCover || coverWorking)
                                    if coverWorking { ProgressView().controlSize(.small) }
                                }
                                if let coverError {
                                    Text(coverError).font(.system(size: 12)).foregroundStyle(SmallibreTheme.destructive)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Text(isEPUB
                                     ? L("Used in your library, exported EPUB copies and Kindle conversions. Your original EPUB is never modified.")
                                     : L("Used for the cover shown in your library. MOBI and AZW3 files still export their original bytes and embedded cover."))
                                    .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3).lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(L("Cover changes apply immediately. Other fields save when you choose Save Changes."))
                                    .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3).lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text(L("Book details")).font(.system(size: 13, weight: .semibold)).foregroundStyle(SmallibreTheme.text)
                            Spacer(minLength: 8)
                            aiFillButton
                        }
                        FormGroup {
                            FormRow(label: L("Title")) { DesignTextField(placeholder: L("Title"), text: $book.metadata.title, alignment: .trailing) }
                            Hairline()
                            FormRow(label: L("Authors")) { DesignTextField(placeholder: L("Separate authors with a semicolon"), text: $authors, alignment: .trailing) }
                            Hairline()
                            FormRow(label: L("Language")) { DesignTextField(placeholder: L("en, pl, fr…"), text: $book.metadata.language, alignment: .trailing) }
                            Hairline()
                            FormRow(label: L("Publisher")) { DesignTextField(placeholder: L("Publisher"), text: $book.metadata.publisher, alignment: .trailing) }
                            Hairline()
                            FormRow(label: L("ISBN")) { DesignTextField(placeholder: L("ISBN, e.g. 9787020002207"), text: $book.metadata.identifier, alignment: .trailing) }
                            Hairline()
                            FormRow(label: L("Published")) { DesignTextField(placeholder: L("YYYY or YYYY-MM-DD"), text: $published, alignment: .trailing) }
                        }
                        if aiWorking || aiError != nil || aiNotice != nil {
                            aiStatus
                        }
                    }
                    section(L("Library organization")) {
                        FormGroup {
                            FormRow(label: L("Tags")) { DesignTextField(placeholder: L("Separate tags with a semicolon"), text: $tags, alignment: .trailing) }
                            Hairline()
                            FormRow(label: L("Series")) { DesignTextField(placeholder: L("Series name"), text: $book.organization.series, alignment: .trailing) }
                            Hairline()
                            FormRow(label: L("Number")) { DesignTextField(placeholder: L("Optional, e.g. 1.5"), text: $seriesNumber, alignment: .trailing) }
                            Hairline()
                            preferenceRow(L("Finished reading")) {
                                Toggle(L("Finished reading"), isOn: $book.organization.isRead).toggleStyle(.switch).labelsHidden()
                            }
                        }
                        Text(L("Saved in this library; not written into exported books."))
                            .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3)
                    }
                    section(L("Description")) {
                        TextEditor(text: $book.metadata.description)
                            .textEditorStyle(.plain).scrollContentBackground(.hidden)
                            .font(.system(size: 13)).foregroundStyle(SmallibreTheme.text)
                            .frame(minHeight: 72)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(SmallibreTheme.group)
                            .clipShape(.rect(cornerRadius: 9))
                            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(SmallibreTheme.separator, lineWidth: 1) }
                            .accessibilityLabel(L("Description"))
                    }
                    if isEPUB, supportsTypography != false {
                        section(L("Reading preferences")) {
                            FormGroup {
                                preferenceRow(L("Personalize body typography")) {
                                    Toggle(L("Personalize body typography"), isOn: $book.typography.enabled)
                                        .toggleStyle(.switch).labelsHidden().tint(SmallibreTheme.accent)
                                        .disabled(typographyLocked)
                                }
                                Hairline()
                                VStack(spacing: 0) {
                                    preferenceRow(L("Body font")) {
                                        PillPicker(selection: $book.typography.font, options: [.original, .serif, .sansSerif]) { font in
                                            switch font {
                                            case .original: L("Publisher’s choice")
                                            case .serif: L("Serif")
                                            case .sansSerif: L("Sans serif")
                                            }
                                        }
                                    }
                                    Hairline()
                                    sliderRow(L("Line spacing"), lineLabel) {
                                        Slider(value: $book.typography.lineHeight, in: 1...2.4, step: 0.1).accessibilityLabel(L("Line spacing"))
                                    }
                                    Hairline()
                                    sliderRow(L("Side margins"), marginLabel) {
                                        Slider(value: $book.typography.marginPercent, in: 0...12, step: 1).accessibilityLabel(L("Side margins"))
                                    }
                                }
                                .opacity(book.typography.enabled ? 1 : 0.45)
                                .disabled(!book.typography.enabled || typographyLocked)
                            }
                            Text(L("Applied when sending to a device. Your original EPUB is never modified."))
                                .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                        }
                    } else if !isEPUB {
                        note(L("These details are saved in your library. MOBI and AZW3 export their original bytes; embedded metadata and typography editing are not supported yet."))
                    } else {
                        section(L("Reading preferences")) {
                            note(L("This book uses a specialized layout. Smallibre preserves its typography."))
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
            }

            VStack(spacing: 0) {
                if let validationError {
                    Text(validationError).font(.system(size: 12)).foregroundStyle(SmallibreTheme.destructive)
                        .padding(.horizontal, 20).padding(.vertical, 8)
                }
                Hairline()
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: Glyph.assurance).font(.system(size: 11))
                        Text(L("Original preserved"))
                    }
                    .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3)
                    Spacer(minLength: 8)
                    Button(L("Cancel")) { dismiss() }.buttonStyle(.control).keyboardShortcut(.cancelAction).disabled(saving)
                    Button(L("Save Changes")) {
                        let number = seriesNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                        let parsed = number.isEmpty ? nil : Double(number)
                        guard number.isEmpty || parsed?.isFinite == true else { validationError = L("Enter a valid series number."); return }
                        book.organization.tags = tags.components(separatedBy: ";")
                        book.organization.seriesNumber = parsed
                        book.metadata.authors = authors.components(separatedBy: ";")
                        let date = published.trimmingCharacters(in: .whitespacesAndNewlines)
                        book.metadata.published = date.isEmpty ? nil : date
                        saving = true
                        Task { validationError = await model.save(book, reportError: false); saving = false }
                    }
                    .buttonStyle(.accentAction()).keyboardShortcut(.defaultAction)
                    .disabled(saving || aiWorking || book.metadata.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
            }
            .background(SmallibreTheme.inspector)
        }
        .interactiveDismissDisabled(saving)
        .frame(width: 600, height: 650)
        .background(SmallibreTheme.sheet).tint(SmallibreTheme.accent)
        .task {
            if let store = model.store { supportsTypography = (try? await store.supportsTypography(for: book.id)) ?? false }
        }
        .onDisappear { aiTask?.cancel() }
        .onChange(of: ai.isConfigured) { _, configured in
            if configured { aiError = nil }
        }
    }

    private var aiFillButton: some View {
        PopupMenuButton(items: [
            PopupMenuItem(title: L("Fill Empty Fields")) { startAIFill(overwrite: false) },
            PopupMenuItem(title: L("Replace All Fields")) { startAIFill(overwrite: true) }
        ], accessibilityLabel: L("AI Fill")) {
            HStack(spacing: 5) {
                if aiWorking { ProgressView().controlSize(.mini) }
                else { Image(systemName: Glyph.sparkles).font(.system(size: 11, weight: .semibold)) }
                Text(L("AI Fill")).font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(SmallibreTheme.accent)
            .padding(.horizontal, 8).frame(height: 24)
            .background(SmallibreTheme.control, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(SmallibreTheme.controlBorder, lineWidth: 1) }
            .opacity(aiWorking || saving || coverWorking ? 0.5 : 1)
        }
        .disabled(aiWorking || saving || coverWorking)
        .help(L("Use AI to fill in book details. Review the fields before saving."))
        .popover(isPresented: $showingAISettings, arrowEdge: .bottom) { aiSettingsPopover }
    }

    private var aiSettingsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("AI Fill settings")).font(.system(size: 15, weight: .semibold)).foregroundStyle(SmallibreTheme.text)
            AISettingsForm(settings: ai)
            HStack {
                Spacer(minLength: 0)
                Button(L("Done")) { showingAISettings = false }
                    .buttonStyle(.control(height: 26))
            }
        }
        .padding(18).frame(width: 400)
        .background(SmallibreTheme.sheet).foregroundStyle(SmallibreTheme.text).tint(SmallibreTheme.accent)
    }

    @ViewBuilder private var aiStatus: some View {
        if aiWorking {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("Asking AI to fill in details…")).font(.system(size: 12)).foregroundStyle(SmallibreTheme.text2)
                Spacer(minLength: 8)
                Button(L("Stop")) { aiTask?.cancel() }
                    .buttonStyle(.control(height: 22, radius: 5, fontSize: 11))
            }
        } else if let aiError {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(aiError).font(.system(size: 12)).foregroundStyle(SmallibreTheme.destructive)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !ai.isConfigured {
                    Button(L("AI Settings…")) { showingAISettings = true }
                        .buttonStyle(.control(height: 22, radius: 5, fontSize: 11))
                }
            }
        } else if let aiNotice {
            Text(aiNotice).font(.system(size: 12)).foregroundStyle(SmallibreTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        Text(ai.configuration.supportsWebSearch
             ? L("Uses your configured AI service. Form fields and the file name are sent; DeepSeek may search the web using the book's details to verify its ISBN. Book contents stay on your Mac.")
             : L("Uses your configured AI service. Only these form fields and the file name are sent; book contents stay on your Mac."))
            .font(.system(size: 11)).foregroundStyle(SmallibreTheme.text3).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func currentAIMetadataInput() -> AIMetadataInput {
        func list(_ value: String) -> [String] {
            value.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return AIMetadataInput(title: book.metadata.title, authors: list(authors), language: book.metadata.language,
                               publisher: book.metadata.publisher, identifier: book.metadata.identifier, published: published,
                               description: book.metadata.description, tags: list(tags), series: book.organization.series,
                               seriesNumber: seriesNumber, filename: book.originalFilename, format: book.metadata.format)
    }

    private func startAIFill(overwrite: Bool) {
        guard !aiWorking, !saving, !coverWorking else { return }
        aiError = nil; aiNotice = nil
        guard ai.isConfigured else {
            if !ai.configuration.isConfigured {
                aiError = L("Configure an AI endpoint and model first.")
            } else if ai.configuration.chatCompletionsURL == nil {
                aiError = L("Enter a valid HTTPS API URL. HTTP is allowed only for localhost.")
            } else {
                aiError = L("Enter an API key in AI settings.")
            }
            showingAISettings = true
            return
        }
        let input = currentAIMetadataInput()
        let configuration = ai.configuration
        aiWorking = true
        aiTask = Task {
            do {
                let suggestion = try await model.requestAIMetadata(input: input, configuration: configuration)
                try Task.checkCancellation()
                applyAI(suggestion, overwrite: overwrite)
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                if !Task.isCancelled { aiError = error.localizedDescription }
            }
            aiWorking = false
            aiTask = nil
        }
    }

    private func applyAI(_ suggestion: AIMetadataSuggestion, overwrite: Bool) {
        let outcome = suggestion.applying(to: currentAIMetadataInput(), overwrite: overwrite)
        guard outcome.changes > 0 || !outcome.kept.isEmpty else {
            aiError = nil
            aiNotice = L("AI found no changes to apply.")
            return
        }
        let keptNames = outcome.kept.map(aiFieldName).joined(separator: ", ")
        guard outcome.changes > 0 else {
            // Everything the AI proposed was already filled with different text; nothing changed.
            aiError = nil
            aiNotice = L("AI suggested %d fields that already have content: %@. Choose Replace All Fields to overwrite them.", outcome.kept.count, keptNames)
            return
        }
        let updated = outcome.result
        book.metadata.title = updated.title
        book.metadata.language = updated.language
        book.metadata.publisher = updated.publisher
        book.metadata.identifier = updated.identifier
        book.metadata.description = updated.description
        book.organization.series = updated.series
        authors = updated.authors.joined(separator: "; ")
        published = updated.published
        tags = updated.tags.joined(separator: "; ")
        seriesNumber = updated.seriesNumber
        validationError = nil
        aiError = nil
        if outcome.kept.isEmpty {
            aiNotice = L("AI filled %d fields. Review them, then choose Save Changes.", outcome.changes)
        } else {
            aiNotice = L("AI filled %d fields. Kept as they were: %@. Choose Replace All Fields to overwrite them.", outcome.changes, keptNames)
        }
    }

    /// Localized label for a form field, matching the labels used in the edit sheet.
    private func aiFieldName(_ field: AIMetadataField) -> String {
        switch field {
        case .title: L("Title")
        case .authors: L("Authors")
        case .language: L("Language")
        case .publisher: L("Publisher")
        case .identifier: L("ISBN")
        case .published: L("Published")
        case .description: L("Description")
        case .tags: L("Tags")
        case .series: L("Series")
        case .seriesNumber: L("Number")
        }
    }

    private func chooseCover() {
        guard let url = model.chooseCoverImage() else { return }
        coverWorking = true; coverError = nil
        Task {
            defer { coverWorking = false }
            do {
                let updated = try await model.applyCover(book, from: url)
                book.hasCustomCover = updated.hasCustomCover
                book.coverRevision = updated.coverRevision
            } catch { coverError = L(error.localizedDescription) }
        }
    }
    private func restoreCover() {
        coverWorking = true; coverError = nil
        Task {
            defer { coverWorking = false }
            do {
                let updated = try await model.restoreCover(book)
                book.hasCustomCover = updated.hasCustomCover
                book.coverRevision = updated.coverRevision
            } catch { coverError = L(error.localizedDescription) }
        }
    }
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(SmallibreTheme.text)
            content()
        }
    }
    /// A grouped row whose label takes the slack, the way the reading-preference rows do.
    private func preferenceRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(SmallibreTheme.text)
            Spacer(minLength: 8)
            content()
        }
        .font(.system(size: 13)).padding(.horizontal, 12).frame(height: 36)
    }
    private func sliderRow<Content: View>(_ label: String, _ value: String, @ViewBuilder slider: () -> Content) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(label).font(.system(size: 13)).foregroundStyle(SmallibreTheme.text)
                Spacer(minLength: 8)
                Text(value).font(.system(size: 13)).foregroundStyle(SmallibreTheme.text2).monospacedDigit()
            }
            slider()
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 10)
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(SmallibreTheme.text2).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(SmallibreTheme.fill, in: .rect(cornerRadius: 9))
    }
}
