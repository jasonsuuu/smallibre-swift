import Foundation

enum EPUBEditor {
    static func prepare(_ epub: EPUBBook, metadata: BookMetadata, typography: TypographySettings, cover: Data? = nil) throws -> Data {
        guard !typography.enabled || epub.allowsTypography else { throw BookError.unsupported("Typography changes are available for reflowable books without scripts or media overlays.") }
        guard typography.lineHeight.isFinite, (1...2.4).contains(typography.lineHeight), typography.marginPercent.isFinite, (0...12).contains(typography.marginPercent) else { throw BookError.invalid("Typography settings are outside the supported range.") }
        if let cover {
            guard cover.count > 0, cover.count <= CoverImage.maximumOutputBytes, cover.starts(with: [0xff, 0xd8, 0xff]) else {
                throw BookError.invalid("The cover image could not be prepared.")
            }
        }
        var changes: [String: Data] = [:]
        let metadataChanged = metadata.writableFields != epub.metadata.writableFields
        if metadataChanged || cover != nil {
            let package = try SafeXML.document(epub.archive.data(named: epub.packagePath))
            guard let metadataElement = try package.nodes(forXPath: "//*[local-name()='metadata']").first as? XMLElement else { throw BookError.invalid("Missing book metadata.") }
            if metadataElement.resolveNamespace(forName: "dc") == nil { metadataElement.addNamespace(XMLNode.namespace(withName: "dc", stringValue: "http://purl.org/dc/elements/1.1/") as! XMLNode) }
            if metadataChanged {
                let fields = [("title", [metadata.title], [epub.metadata.title]), ("creator", metadata.authors, epub.metadata.authors), ("language", [metadata.language], [epub.metadata.language]), ("publisher", [metadata.publisher], [epub.metadata.publisher]), ("description", [metadata.description], [epub.metadata.description]), ("identifier", [metadata.identifier], [epub.metadata.identifier]), ("date", [metadata.published ?? ""], [epub.metadata.published ?? ""])]
                for (name, requested, original) in fields where requested != original {
                    let values = requested.filter { !$0.isEmpty }
                    let existing = try metadataElement.nodes(forXPath: "./*[local-name()='\(name)']").compactMap { $0 as? XMLElement }
                    for (index, value) in values.enumerated() {
                        if index < existing.count {
                            let element = existing[index]
                            if element.stringValue != value, let id = element.attribute(forName: "id")?.stringValue {
                                // Refinements (role, file-as, alternate-script) describe the old value and must not be rebound to the new one.
                                for refined in try metadataElement.nodes(forXPath: "./*[@refines]") where (refined as? XMLElement)?.attribute(forName: "refines")?.stringValue == "#" + id { refined.detach() }
                            }
                            element.stringValue = value
                        } else {
                            metadataElement.addChild(XMLElement(name: "dc:\(name)", stringValue: value))
                        }
                    }
                    // Extra existing nodes and the refinements that would otherwise dangle are removed for every field.
                    for old in existing.dropFirst(values.count) {
                        if let id = old.attribute(forName: "id")?.stringValue {
                            for refined in try metadataElement.nodes(forXPath: "./*[@refines]") where (refined as? XMLElement)?.attribute(forName: "refines")?.stringValue == "#" + id { refined.detach() }
                        }
                        old.detach()
                    }
                }
            }
            if let cover {
                try embedCover(cover, into: package, metadataElement: metadataElement, packagePath: epub.packagePath, archive: epub.archive, changes: &changes)
            }
            changes[epub.packagePath] = package.xmlData
        }
        if typography.enabled {
            let line = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), typography.lineHeight)
            let margin = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), typography.marginPercent)
            let font: String
            switch typography.font { case .original: font = ""; case .serif: font = "font-family: serif !important;"; case .sansSerif: font = "font-family: sans-serif !important;" }
            let css = "body { margin-left: \(margin)% !important; margin-right: \(margin)% !important; } body, p { line-height: \(line) !important; \(font) }"
            for path in epub.chapters {
                let chapter = try SafeXML.document(epub.archive.data(named: path), preservingTextWhitespace: true)
                guard let head = try chapter.nodes(forXPath: "//*[local-name()='head']").first as? XMLElement else { throw BookError.invalid("A chapter has no document head.") }
                for node in try head.nodes(forXPath: "./*[local-name()='style'][@id='smallibre-typography' or @id='nova-typography']") { node.detach() }
                let prefix = head.prefix.flatMap { $0.isEmpty ? nil : $0 }
                let style = XMLElement(name: prefix.map { "\($0):style" } ?? "style", uri: "http://www.w3.org/1999/xhtml")
                style.stringValue = css
                style.addAttribute(XMLNode.attribute(withName: "id", stringValue: "smallibre-typography") as! XMLNode)
                style.addAttribute(XMLNode.attribute(withName: "type", stringValue: "text/css") as! XMLNode)
                head.addChild(style)
                changes[path] = chapter.xmlData
            }
        }
        if changes.isEmpty { return try epub.archive.writing(replacements: [:]) }
        let result = try epub.archive.writing(replacements: changes)
        let validated = try EPUBBook(data: result)
        guard validated.chapters == epub.chapters else { throw BookError.invalid("Preparation changed the book's reading order.") }
        if let cover, validated.metadata.cover != cover { throw BookError.invalid("Could not add the cover to this EPUB.") }
        for name in changes.keys { _ = try validated.archive.data(named: name) }
        return result
    }

    /// Replace cover declarations with one deterministic manifest entry. Old cover files stay in
    /// the package as ordinary resources; no original bytes are touched.
    private static func embedCover(_ cover: Data, into package: XMLDocument, metadataElement: XMLElement, packagePath: String, archive: ZIPArchive, changes: inout [String: Data]) throws {
        guard let manifest = try package.nodes(forXPath: "//*[local-name()='manifest']").first as? XMLElement else {
            throw BookError.invalid("Missing book manifest.")
        }
        let version = package.rootElement()?.attribute(forName: "version")?.stringValue ?? ""
        let epub3 = version.hasPrefix("3")
        let items = try package.nodes(forXPath: "//*[local-name()='manifest']/*[local-name()='item']").compactMap { $0 as? XMLElement }
        var existingIDs = Set<String>()
        var manifestPaths = Set<String>()
        for item in items {
            if let id = item.attribute(forName: "id")?.stringValue { existingIDs.insert(id) }
            if let href = item.attribute(forName: "href")?.stringValue, let path = try? EPUBBook.resolve(href, relativeTo: packagePath) {
                manifestPaths.insert(path.precomposedStringWithCanonicalMapping)
            }
            guard let properties = item.attribute(forName: "properties")?.stringValue else { continue }
            let tokens = properties.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" }).map(String.init)
            let filtered = tokens.filter { $0 != "cover-image" }
            if filtered.count != tokens.count {
                if filtered.isEmpty { item.removeAttribute(forName: "properties") }
                else { item.attribute(forName: "properties")?.stringValue = filtered.joined(separator: " ") }
            }
        }
        for node in try package.nodes(forXPath: "//*[local-name()='metadata']/*[local-name()='meta'][@name='cover']") { node.detach() }
        let archiveNames = Set(archive.names.map { $0.precomposedStringWithCanonicalMapping })
        let directory = packagePath.split(separator: "/").dropLast().joined(separator: "/")
        var chosen: (id: String, href: String, path: String)?
        for index in 0..<1000 {
            let suffix = index == 0 ? "" : "-\(index)"
            let filename = "smallibre-cover\(suffix).jpg"
            let path = directory.isEmpty ? filename : directory + "/" + filename
            let id = "smallibre-cover\(suffix)"
            let normalizedPath = path.precomposedStringWithCanonicalMapping
            if !archiveNames.contains(normalizedPath), !manifestPaths.contains(normalizedPath), !existingIDs.contains(id) {
                chosen = (id, filename, path)
                break
            }
        }
        guard let chosen else { throw BookError.invalid("Could not add the cover to this EPUB.") }
        let itemName = items.first?.name ?? "item"
        let coverItem = XMLElement(name: itemName)
        var attributes = [("id", chosen.id), ("href", chosen.href), ("media-type", "image/jpeg")]
        if epub3 { attributes.append(("properties", "cover-image")) }
        for (name, value) in attributes {
            coverItem.addAttribute(XMLNode.attribute(withName: name, stringValue: value) as! XMLNode)
        }
        manifest.addChild(coverItem)
        if !epub3 {
            let metaName = metadataElement.children?.compactMap { $0 as? XMLElement }.first(where: { $0.localName == "meta" })?.name ?? "meta"
            let coverMeta = XMLElement(name: metaName)
            coverMeta.addAttribute(XMLNode.attribute(withName: "name", stringValue: "cover") as! XMLNode)
            coverMeta.addAttribute(XMLNode.attribute(withName: "content", stringValue: chosen.id) as! XMLNode)
            metadataElement.addChild(coverMeta)
        }
        changes[chosen.path] = cover
    }
}
