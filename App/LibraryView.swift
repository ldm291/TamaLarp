import SwiftUI
import AppKit

private struct UserCollection: Codable, Identifiable, Hashable {
    enum Category: String, CaseIterable, Codable, Identifiable {
        case items, characters, mixed
        var id: String { rawValue }
        func title(_ language: AppLanguage) -> String {
            switch (self, language) {
            case (.items, .vietnamese): return "Vật phẩm"
            case (.characters, .vietnamese): return "Nhân vật"
            case (.mixed, .vietnamese): return "Hỗn hợp"
            case (.items, _): return "Items"
            case (.characters, _): return "Characters"
            case (.mixed, _): return "Mixed"
            }
        }
        func accepts(_ member: Member) -> Bool {
            self == .mixed || (self == .items && member.itemKey != nil) || (self == .characters && member.characterID != nil)
        }
    }
    enum Member: Codable, Hashable {
        case item(String)
        case character(Int)
        var itemKey: String? { if case .item(let key) = self { return key }; return nil }
        var characterID: Int? { if case .character(let id) = self { return id }; return nil }
    }
    let id: UUID
    var name: String
    var category: Category
    var members: [Member]
}

/// Tab Library: duyệt toàn bộ assets đóng gói — vật phẩm .tamago và danh sách nhân vật.
/// Hỗ trợ chọn + highlight nhân vật/vật phẩm và gửi thẳng sang Marriage, Studio hoặc Custom Character.
struct LibraryView: View {
    private enum Section: String, CaseIterable {
        case items
        case characters
        case collections

        func title(_ lang: AppLanguage) -> String {
            switch (self, lang) {
            case (.items, .vietnamese): return "Vật phẩm (Items)"
            case (.items, _): return "Items"
            case (.characters, .vietnamese): return "Nhân vật (Characters)"
            case (.characters, _): return "Characters"
            case (.collections, .vietnamese): return "Bộ sưu tập"
            case (.collections, _): return "Collections"
            }
        }
    }

    @EnvironmentObject var state: AppState
    @State private var section: Section = .characters
    @State private var search = ""
    @State private var itemThumbnails: [URL: NSImage] = [:]
    @State private var characterPreviews: [Int: NSImage] = [:]
    @State private var selectedCharacterID: Int?
    @State private var selectedItemURL: URL?
    @State private var collections: [UserCollection] = []
    @State private var selectedCollectionID: UUID?
    @State private var showCollectionCreator = false
    @State private var collectionName = ""
    @State private var collectionCategory: UserCollection.Category = .mixed
    @State private var pendingCollectionMember: UserCollection.Member?

    private var filteredItems: [TamagoManager.Entry] {
        state.itemLibrary.entries.filter {
            search.isEmpty
                || $0.displayName.localizedCaseInsensitiveContains(search)
                || "\($0.file.id)".contains(search)
        }
    }

    private var filteredIDs: [Int] {
        state.characterLibrary.ids.filter {
            search.isEmpty || "\($0)".contains(search)
        }
    }

    private var selectedItem: TamagoManager.Entry? {
        guard let selectedItemURL else { return nil }
        return state.itemLibrary.entries.first { $0.url == selectedItemURL }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
            HStack(spacing: 12) {
                Picker("", selection: $section) {
                    ForEach(Section.allCases, id: \.self) { sec in
                        Text(sec.title(state.uiLanguage)).tag(sec)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 440)

                TextField(state.t("Tìm theo tên hoặc ID…", "Search name or ID…"), text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 140, maxWidth: 280)

                Spacer()

                Text(section == .items
                     ? state.t("\(filteredItems.count) / \(state.itemLibrary.totalCount) vật phẩm",
                               "\(filteredItems.count) / \(state.itemLibrary.totalCount) items")
                     : section == .characters
                        ? state.t("\(filteredIDs.count) / \(state.characterLibrary.characterCount) nhân vật",
                                  "\(filteredIDs.count) / \(state.characterLibrary.characterCount) characters")
                        : state.t("\(collections.count) bộ sưu tập", "\(collections.count) Collections"))
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            .fixedSize(horizontal: true, vertical: false)
            }
            .scrollIndicators(.visible)

            switch section {
            case .items:
                itemsGrid.frame(maxWidth: .infinity, maxHeight: .infinity)
                itemActionBar
            case .characters:
                charactersGrid.frame(maxWidth: .infinity, maxHeight: .infinity)
                characterActionBar
            case .collections:
                collectionsGrid.frame(maxWidth: .infinity, maxHeight: .infinity)
                collectionActionBar
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear(perform: loadCollections)
        .sheet(isPresented: $showCollectionCreator) {
            VStack(alignment: .leading, spacing: 14) {
                Text(state.t("Tạo Collection", "New Collection")).font(.headline)
                TextField(state.t("Tên Collection", "Collection name"), text: $collectionName)
                    .textFieldStyle(.roundedBorder)
                Picker(state.t("Phân loại", "Category"), selection: $collectionCategory) {
                    ForEach(UserCollection.Category.allCases) { category in
                        Text(category.title(state.uiLanguage)).tag(category)
                    }
                }
                .pickerStyle(.segmented)
                HStack {
                    Spacer()
                    Button(state.t("Huỷ", "Cancel")) { showCollectionCreator = false }
                    Button(state.t("Tạo", "Create")) { createCollection() }
                        .buttonStyle(.borderedProminent)
                        .disabled(collectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 380)
        }
    }

    // MARK: - Lazy grid vật phẩm

    private var itemsGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                ForEach(filteredItems, id: \.url) { entry in
                    let isSelected = selectedItemURL == entry.url
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor))
                                if let image = itemThumbnails[entry.url] {
                                    Image(nsImage: image).resizable().interpolation(.none)
                                        .scaledToFit().padding(8)
                                } else {
                                    Color.secondary.opacity(0.1)
                                }
                            }
                            .aspectRatio(1, contentMode: .fit)
                            Text(entry.priceText)
                                .font(.system(.caption, design: .monospaced).bold())
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .background(.regularMaterial)
                                .clipShape(Capsule())
                                .padding(7)
                        }
                        Text(entry.displayName)
                            .font(.body.weight(.semibold)).lineLimit(2)
                        Text("\(entry.url.path.contains("/Library/Items/") ? state.t("Custom", "Custom") : entry.file.itemType.displayName) · \(entry.language.code) · ID \(entry.file.id)")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(isSelected ? Color.purple : Color.secondary.opacity(0.2), lineWidth: isSelected ? 2 : 1))
                    .contentShape(Rectangle())
                    .onTapGesture { selectedItemURL = entry.url }
                    .onTapGesture(count: 2) { state.openInCatalogue(entry: entry) }
                    .task(id: entry.url) {
                        if itemThumbnails[entry.url] == nil, let thumb = entry.thumbnail {
                            itemThumbnails[entry.url] = Imaging.nsImage(from: thumb.rgbaImage())
                        }
                    }
                }
            }
            .padding(10)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
    }

    private var itemActionBar: some View {
        HStack(spacing: 12) {
            if let entry = selectedItem {
                let canEditInStudio = [.wallpaper, .food, .item].contains(entry.file.itemType)
                if let thumb = itemThumbnails[entry.url] {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(width: 36, height: 36)
                        .background(Color(nsColor: .textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.displayName).font(.headline)
                    Text("\(entry.url.path.contains("/Library/Items/") ? state.t("Custom", "Custom") : entry.file.itemType.displayName) · \(entry.language.code) · ID \(entry.file.id)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(String(format: "fp %016llx", entry.fingerprint))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    state.openInCatalogue(entry: entry)
                } label: {
                    Label(state.t("Mở trong Catalogue", "Open in Catalogue"), systemImage: "shippingbox")
                }
                Button {
                    state.openInStudio(file: entry.file)
                } label: {
                    Label(state.t("Chỉnh sửa trong Studio", "Edit in Studio"), systemImage: "paintbrush")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canEditInStudio)
                .help(canEditInStudio
                      ? state.t("Nạp vật phẩm vào Studio để sửa pixel hoặc biên dịch lại", "Load item into Studio for editing")
                      : state.t("Loại vật phẩm này chưa hỗ trợ sửa trong Studio", "This item type is not editable in Studio"))
            } else {
                Image(systemName: "hand.tap").foregroundStyle(.secondary)
                Text(state.t("Chọn một vật phẩm để mở trong Studio hoặc Catalogue.",
                             "Select an item to edit in Studio or send in Catalogue."))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2)))
    }

    // MARK: - Lưới nhân vật

    private var charactersGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                ForEach(filteredIDs, id: \.self) { id in
                    let isSelected = selectedCharacterID == id
                    VStack(spacing: 5) {
                        ZStack(alignment: .topTrailing) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                if let preview = characterPreviews[id] {
                                    Image(nsImage: preview)
                                        .resizable()
                                        .interpolation(.none)
                                        .scaledToFit()
                                        .padding(4)
                                } else {
                                    Color.secondary.opacity(0.12)
                                }
                            }
                            .frame(width: 128, height: 128)

                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                                    .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
                                    .padding(3)
                            }
                        }
                        Text(state.t("Nhân vật #\(id)", "Character #\(id)"))
                            .font(.body.weight(.semibold))
                            .fontWeight(isSelected ? .semibold : .regular)
                        Text("\(state.t("Nhân vật", "Character")) · ID \(id)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(6)
                    .background(isSelected ? Color.accentColor.opacity(0.16) : Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                                    lineWidth: isSelected ? 2 : 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedCharacterID = id
                    }
                    .onTapGesture(count: 2) { state.openInMarriage(characterID: id) }
                    .task(id: id) {
                        if characterPreviews[id] == nil {
                            let selection: [CharacterPart: (id: Int, palette: Int)] = [
                                .body: (id, 0), .face: (id, 0), .head: (id, 0), .back: (id, 0),
                            ]
                            if let rgba = state.renderer.compose(selection: selection, small: true) {
                                characterPreviews[id] = Imaging.nsImage(from: rgba, chromaKeyGreen: true)
                            }
                        }
                    }
                }
            }
            .padding(10)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
    }

    private var collectionsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(state.t("Bộ sưu tập của bạn", "Your Collections")).font(.headline)
                Spacer()
                Button {
                    pendingCollectionMember = nil
                    collectionName = ""
                    collectionCategory = .mixed
                    showCollectionCreator = true
                } label: { Label(state.t("Tạo Collection", "New Collection"), systemImage: "plus") }
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                    ForEach(collections) { collection in
                        let selected = selectedCollectionID == collection.id
                        Button { selectedCollectionID = collection.id } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: collection.category == .items ? "shippingbox" : (collection.category == .characters ? "person.3" : "square.grid.2x2"))
                                    .font(.system(size: 28))
                                    .foregroundStyle(.purple)
                                Text(collection.name).font(.headline).lineLimit(2)
                                Text("\(collection.category.title(state.uiLanguage)) · \(collection.members.count) \(state.t("mục", "items"))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
                            .padding(12)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .stroke(selected ? Color.purple : Color.secondary.opacity(0.2), lineWidth: selected ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var collectionActionBar: some View {
        HStack {
            if let collection = collections.first(where: { $0.id == selectedCollectionID }) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(collection.name).font(.headline)
                    Text("\(collection.category.title(state.uiLanguage)) · \(collection.members.count) \(state.t("mục", "items"))")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(collection.members.map(collectionMemberTitle).joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button(state.t("Xoá Collection", "Delete Collection")) {
                    collections.removeAll { $0.id == collection.id }
                    selectedCollectionID = nil
                    saveCollections()
                }
                .foregroundStyle(.red)
            } else {
                Text(state.t("Tạo Collection để phân loại nội dung đã custom.", "Create a Collection to organize customized content."))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func collectionMenu(for member: UserCollection.Member) -> some View {
        Menu {
            ForEach(collections.filter { $0.category.accepts(member) }) { collection in
                Button(collection.name) { add(member, to: collection.id) }
            }
            if !collections.isEmpty { Divider() }
            Button {
                pendingCollectionMember = member
                collectionName = ""
                collectionCategory = member.itemKey == nil ? .characters : .items
                showCollectionCreator = true
            } label: { Label(state.t("Tạo Collection mới…", "New Collection…"), systemImage: "plus") }
        } label: {
            Label(state.t("Thêm vào Collection", "Add to Collection"), systemImage: "folder.badge.plus")
        }
    }

    private func collectionMemberTitle(_ member: UserCollection.Member) -> String {
        if let id = member.characterID { return state.t("Nhân vật #\(id)", "Character #\(id)") }
        if let key = member.itemKey { return URL(fileURLWithPath: key).lastPathComponent }
        return ""
    }

    private func collectionKey(for entry: TamagoManager.Entry) -> String {
        "\(entry.url.deletingLastPathComponent().lastPathComponent)/\(entry.url.lastPathComponent)"
    }

    private func add(_ member: UserCollection.Member, to id: UUID) {
        guard let index = collections.firstIndex(where: { $0.id == id }),
              collections[index].category.accepts(member),
              !collections[index].members.contains(member) else { return }
        collections[index].members.append(member)
        saveCollections()
    }

    private func createCollection() {
        let newCollection = UserCollection(id: UUID(), name: collectionName.trimmingCharacters(in: .whitespacesAndNewlines),
                                           category: collectionCategory, members: [])
        collections.append(newCollection)
        selectedCollectionID = newCollection.id
        if let member = pendingCollectionMember, newCollection.category.accepts(member) {
            add(member, to: newCollection.id)
        } else {
            saveCollections()
        }
        showCollectionCreator = false
    }

    private func collectionsURL() -> URL {
        state.userLibraryDirectory.appendingPathComponent("collections.json")
    }

    private func loadCollections() {
        let url = collectionsURL()
        guard let data = try? Data(contentsOf: url),
              let loaded = try? JSONDecoder().decode([UserCollection].self, from: data) else { return }
        collections = loaded
    }

    private func saveCollections() {
        let url = collectionsURL()
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(collections)
            try data.write(to: url, options: .atomic)
        } catch {
            state.assetsError = state.t("Không lưu được Collection: ", "Could not save Collection: ") + error.localizedDescription
        }
    }

    private var characterActionBar: some View {
        HStack(spacing: 12) {
            if let id = selectedCharacterID {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .textBackgroundColor))
                    if let preview = characterPreviews[id] {
                        Image(nsImage: preview)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .padding(4)
                    }
                }
                .frame(width: 48, height: 48)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))

                VStack(alignment: .leading, spacing: 3) {
                    Text(state.t("Nhân vật #\(id)", "Character #\(id)"))
                        .font(.headline)
                    HStack(spacing: 6) {
                        ForEach(CharacterPart.allCases, id: \.self) { part in
                            let hasImages = !(state.characterLibrary.part(id: id, part)?.images.isEmpty ?? true)
                            Text(part.rawValue)
                                .font(.system(.caption2, design: .monospaced).bold())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(hasImages ? Color.green.opacity(0.18) : Color.secondary.opacity(0.15))
                                .foregroundStyle(hasImages ? Color.green : Color.secondary)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }

                Spacer()

                Button {
                    state.openInCustomCharacter(characterID: id)
                } label: {
                    Label(state.t("Tạo từ template", "From Template"), systemImage: "person.crop.rectangle")
                }

                Button {
                    state.openInMarriage(characterID: id)
                } label: {
                    Label(state.t("Dùng trong Ghép nhân vật", "Use in Compose Character"), systemImage: "heart.fill")
                }
                .buttonStyle(.borderedProminent)
            } else {
                Image(systemName: "hand.tap").foregroundStyle(.secondary)
                Text(state.t("Bấm chọn một nhân vật để dùng làm đối tác Marriage hoặc nhập sang Studio / Custom Character để tuỳ chỉnh.",
                             "Click a character to select it for Marriage or import to Studio / Custom Character."))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2)))
    }
}
