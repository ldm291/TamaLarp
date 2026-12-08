import SwiftUI
import AppKit

/// Tab Catalogue (từ MyMeets): gửi vật phẩm bất kỳ + điểm Gotchi tới máy qua BLE.
struct CatalogueView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var session = BLESessionViewModel()
    @State private var language: TamagoString.Language = .english
    @State private var selectedType: TamagoDestination = .wallpaper
    @State private var selectedEntry: URL?
    @State private var search = ""
    @State private var gotchiText = "0"
    @State private var thumbnails: [URL: NSImage] = [:]
    @State private var initialized = false

    private struct TypeOption: Identifiable {
        let destination: TamagoDestination
        let label: String
        var id: TamagoDestination { destination }
    }

    private static let types: [TypeOption] = [
        TypeOption(destination: .wallpaper, label: "Wallpaper"),
        TypeOption(destination: .storageFood, label: "Food (Storage)"),
        TypeOption(destination: .storageDessert, label: "Dessert (Storage)"),
        TypeOption(destination: .restaurantFood, label: "Food (Restaurant)"),
        TypeOption(destination: .restaurantDessert, label: "Dessert (Restaurant)"),
        TypeOption(destination: .accessoire, label: "Accessory"),
        TypeOption(destination: .item, label: "Item"),
    ]

    private var entries: [TamagoManager.Entry] {
        state.itemLibrary.entries.filter { entry in
            entry.file.destination == selectedType
                && entry.language == language
                && (search.isEmpty
                    || entry.displayName.localizedCaseInsensitiveContains(search)
                    || "\(entry.file.id)".contains(search))
        }
    }

    private var gotchiPoints: UInt32 {
        UInt32(min(max(Int(gotchiText) ?? 0, 0), 99_999))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BLEPanel(session: session, defaultFlow: .download)

            // Hai hàng co giãn để giữ các điều khiển thao tác được ở cỡ giao diện lớn.
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                Picker("", selection: $language) {
                    Text("Japanese").tag(TamagoString.Language.japanese)
                    Text("English").tag(TamagoString.Language.english)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 190)
                .onChange(of: language) { _ in selectedEntry = nil }

                TextField(state.t("Tìm tên hoặc ID…", "Search name or ID…"), text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
                    .layoutPriority(1)
                }

                HStack(spacing: 8) {
                    Text("Gotchi Points").foregroundStyle(.secondary)
                    TextField("0", text: $gotchiText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 76)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.body, design: .monospaced))
                    ForEach(["0", "1000", "10000", "99999"], id: \.self) { preset in
                        Button(preset) { gotchiText = preset }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 32)
                    }

                    Spacer(minLength: 8)
                    Button {
                        sendSelected()
                    } label: {
                        Label(state.t("Gửi vật phẩm", "Send Item"), systemImage: "paperplane.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedEntry == nil || !state.device.isConnected || session.isBusy)
                    .onHover { hovering in
                        session.hoveredFlow = hovering ? .download : nil
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Picker("", selection: $selectedType) {
                ForEach(CatalogueView.types) { type in
                    Text(type.label).tag(type.destination)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .onChange(of: selectedType) { _ in selectedEntry = nil }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 124))], spacing: 10) {
                    ForEach(entries, id: \.url) { entry in
                        itemCell(entry)
                    }
                }
                .padding(10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))

            if entries.isEmpty {
                Text(state.t("Không tìm thấy vật phẩm phù hợp trong thư viện.",
                             "No matching items of this type/language in the bundled library."))
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if !initialized {
                initialized = true
                language = state.defaultContentLanguage
            }
            applyPendingEntry()
        }
        .onChange(of: state.pendingImportToken) { _ in
            applyPendingEntry()
        }
    }

    private func applyPendingEntry() {
        guard let url = state.pendingCatalogueEntryURL else { return }
        state.pendingCatalogueEntryURL = nil
        guard let entry = state.itemLibrary.entries.first(where: { $0.url == url }) else { return }
        language = entry.language
        selectedType = entry.file.destination
        search = ""
        selectedEntry = url
    }

    private func itemCell(_ entry: TamagoManager.Entry) -> some View {
        let id = entry.url
        let isSelected = selectedEntry == id
        return VStack(spacing: 5) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .textBackgroundColor))
                    if let thumb = thumbnails[id] {
                        Image(nsImage: thumb)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .padding(4)
                    } else {
                        Color.secondary.opacity(0.12)
                    }
                }
                .frame(width: 68, height: 68)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
                        .padding(2)
                }
            }
            Text(entry.displayName)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(height: 30, alignment: .top)
            Text(entry.priceText)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(isSelected ? Color.accentColor.opacity(0.16) : Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                    lineWidth: isSelected ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { selectedEntry = id }
        .task(id: id) {
            if thumbnails[id] == nil, let thumb = entry.thumbnail {
                thumbnails[id] = Imaging.nsImage(from: thumb.rgbaImage())
            }
        }
    }

    private func sendSelected() {
        guard let id = selectedEntry,
              let entry = entries.first(where: { $0.url == id }) else { return }
        let data = entry.file.compile()
        let points = gotchiPoints
        session.run(flow: .download) {
            let ok = await state.flows.sendItem(itemData: data, gotchiPoints: points)
            if ok {
                return (state.t("Đã gửi vật phẩm!", "Item sent successfully!"), nil)
            }
            let msg = state.t(
                "Không gửi được vật phẩm — kiểm tra kết nối BLE và đặt máy ở Connection → App → Download rồi bấm Thử lại.",
                "Failed to send item — check BLE connection and keep Tamagotchi at Connection → App → Download, then Retry."
            )
            return (state.t("Gửi vật phẩm thất bại.", "Failed to send the item."), msg)
        }
    }
}
