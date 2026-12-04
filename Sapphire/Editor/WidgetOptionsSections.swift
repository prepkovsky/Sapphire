import AppKit
import SapphireCore
import SapphireWidgets
import SwiftUI
import UniformTypeIdentifiers

/// Reads and changes one widget's options in the layout.
struct OptionsAccess<Widget: SapphireWidget> {
    let layouts: LayoutModel
    let id: WidgetInstance.ID
    let target: LayoutTarget

    var value: Widget.Options {
        layouts.widget(id, on: target).map { LayoutModel.options(of: $0, as: Widget.self) } ?? Widget.defaultOptions
    }

    func binding<Value>(_ keyPath: WritableKeyPath<Widget.Options, Value>) -> Binding<Value> {
        Binding {
            value[keyPath: keyPath]
        } set: { newValue in
            update { $0[keyPath: keyPath] = newValue }
        }
    }

    func update(_ change: (inout Widget.Options) -> Void) {
        layouts.updateOptions(of: id, as: Widget.self, on: target, change)
    }
}

/// The settings of widgets added after the first few, one section or more each. The inspector shows them under
/// the settings every widget has.
struct WidgetOptionsSections: View {
    @Environment(LayoutModel.self) private var layouts
    let widget: WidgetInstance
    let target: LayoutTarget

    var body: some View {
        switch widget.kind {
        case LyricsWidget.kind:
            Section {
                Text("Lyrics come from LRCLIB (lrclib.net), which receives each new song's title, artist, album and length.")
                    .foregroundStyle(.secondary)
            }
        case WorldClocksWidget.kind:
            WorldClocksOptions(options: access(WorldClocksWidget.self))
        case CountdownWidget.kind:
            CountdownOptions(options: access(CountdownWidget.self))
        case FocusTimerWidget.kind:
            FocusTimerOptions(options: access(FocusTimerWidget.self))
        case WeatherWidget.kind:
            WeatherOptions(options: access(WeatherWidget.self))
        case UpNextWidget.kind:
            UpNextOptions(options: access(UpNextWidget.self))
        case RemindersWidget.kind:
            RemindersOptions(options: access(RemindersWidget.self))
        case SunMoonWidget.kind:
            Section {
                PlacePicker(place: access(SunMoonWidget.self).binding(\.location))
            } header: {
                Text("Place")
            } footer: {
                Text("Sunrise, sunset and the moon are worked out on your Mac. Searching for a place uses Open-Meteo.")
            }
        case DeviceBatteriesWidget.kind:
            Section {
                Toggle("Include this Mac", isOn: access(DeviceBatteriesWidget.self).binding(\.showsMac))
            } footer: {
                Explanation("Magic Keyboard, Mouse and Trackpad, and AirPods and other Bluetooth devices while they're connected. Checked every 2 minutes while the widget is on screen.")
            }
        case TopAppsWidget.kind:
            Section {
                Picker("Sort by", selection: access(TopAppsWidget.self).binding(\.sortsByMemory)) {
                    Text("CPU").tag(false)
                    Text("Memory").tag(true)
                }
                .pickerStyle(.segmented)
            } footer: {
                Explanation("An app's helpers count with it, as in Activity Monitor. Updated every 3 seconds while the widget is on screen. The CPU and Memory layout shows both.")
            }
        case NoteWidget.kind:
            NoteOptions(options: access(NoteWidget.self))
        case QuoteWidget.kind:
            Section {
                Text("A different quote every day.")
                    .foregroundStyle(.secondary)
            }
        case PhotoFrameWidget.kind:
            PhotoFrameOptions(options: access(PhotoFrameWidget.self))
        case HabitsWidget.kind:
            HabitsOptions(options: access(HabitsWidget.self))
        case ShortcutsWidget.kind:
            ShortcutsOptions(options: access(ShortcutsWidget.self))
        default:
            EmptyView()
        }
    }

    private func access<Widget: SapphireWidget>(_ type: Widget.Type) -> OptionsAccess<Widget> {
        OptionsAccess(layouts: layouts, id: widget.id, target: target)
    }
}

// MARK: Shared controls

/// A row of colour swatches.
struct WidgetColorPicker: View {
    @Binding var selection: WidgetColor

    var body: some View {
        HStack(spacing: 6) {
            ForEach(WidgetColor.allCases, id: \.self) { color in
                Button {
                    selection = color
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 18, height: 18)
                        .padding(3)
                        .overlay {
                            if selection == color {
                                Circle().strokeBorder(Color.primary.opacity(0.7), lineWidth: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(color.displayName)
                .accessibilityLabel(color.displayName)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
    }
}

/// A menu of symbols to pick from, showing the chosen one.
struct SymbolMenu: View {
    @Binding var selection: String
    let symbols: [String]

    var body: some View {
        Menu {
            ForEach(symbols, id: \.self) { symbol in
                Button {
                    selection = symbol
                } label: {
                    Image(systemName: symbol)
                }
            }
        } label: {
            Image(systemName: selection)
                .frame(width: 18)
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Symbol")
    }

    static let general = ["star.fill", "heart.fill", "bolt.fill", "flame.fill", "leaf.fill", "drop.fill", "moon.fill", "sun.max.fill",
                          "book.fill", "pencil", "dumbbell.fill", "figure.walk", "figure.run", "bicycle", "bed.double.fill",
                          "cup.and.saucer.fill", "fork.knife", "pills.fill", "brain.head.profile", "music.note", "gamecontroller.fill",
                          "briefcase.fill", "house.fill", "car.fill", "airplane", "gift.fill", "party.popper.fill", "birthday.cake.fill",
                          "graduationcap.fill", "camera.fill", "phone.fill", "envelope.fill", "message.fill", "cart.fill", "dollarsign.circle.fill",
                          "checkmark.circle.fill", "clock.fill", "calendar", "globe", "sparkles"]
}

/// Picks a place by searching Open-Meteo, or leaves it to the city of the Mac's time zone.
struct PlacePicker: View {
    @Binding var place: GeoLocation?
    @State private var query = ""
    @State private var results: [GeoLocation] = []
    @State private var failed = false

    var body: some View {
        LabeledContent("Showing") {
            if let place {
                HStack {
                    Text([place.name, place.region].compactMap { $0 }.joined(separator: ", "))
                    Button("Use Time Zone") { self.place = nil }
                        .help("Show the city of your Mac's time zone")
                }
            } else {
                Text("Your time zone's city").foregroundStyle(.secondary)
            }
        }
        TextField("Search", text: $query, prompt: Text("Search for a city"))
        if failed {
            Text("Couldn't search. Check your internet connection.").foregroundStyle(.secondary)
        }
        ForEach(results) { result in
            Button {
                place = result
                query = ""
                results = []
            } label: {
                HStack {
                    Text(result.name)
                    if let region = result.region { Text(region).foregroundStyle(.secondary) }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .task(id: query) {
            // Searches once typing pauses.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            do {
                let found = try await PlaceSearch.places(matching: query)
                guard !Task.isCancelled else { return }
                results = found
                failed = false
            } catch {
                if !Task.isCancelled { failed = !query.isEmpty }
            }
        }
    }
}

// MARK: Time

private struct WorldClocksOptions: View {
    let options: OptionsAccess<WorldClocksWidget>
    @State private var query = ""

    static let limit = 6

    var body: some View {
        let zones = options.value.zones
        Section {
            ForEach(Array(zones.enumerated()), id: \.element) { index, zone in
                HStack {
                    Text(WorldClocksWidget.cityName(zone))
                    Spacer()
                    Button {
                        options.update { $0.zones.swapAt(index, index - 1) }
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .disabled(index == 0)
                    .help("Move up")
                    Button {
                        options.update { $0.zones.remove(at: index) }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .help("Remove")
                }
                .buttonStyle(.borderless)
            }
            if zones.count < Self.limit {
                TextField("Add", text: $query, prompt: Text("Add a city"))
                ForEach(matches(excluding: zones), id: \.self) { zone in
                    Button {
                        options.update { $0.zones.append(zone) }
                        query = ""
                    } label: {
                        HStack {
                            Text(WorldClocksWidget.cityName(zone))
                            Text(zone).foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "plus.circle")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            Text("Cities")
        } footer: {
            Explanation("Up to \(Self.limit). Cities are found among time zones, so pick the nearest big city.")
        }
    }

    private func matches(excluding zones: [String]) -> [String] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { return [] }
        return TimeZone.knownTimeZoneIdentifiers
            .filter { !zones.contains($0) && $0.contains("/") }
            .filter { WorldClocksWidget.cityName($0).localizedCaseInsensitiveContains(query) || $0.localizedCaseInsensitiveContains(query) }
            .prefix(6)
            .map { $0 }
    }
}

private struct CountdownOptions: View {
    let options: OptionsAccess<CountdownWidget>

    var body: some View {
        Section("Counts Down To") {
            TextField("Title", text: options.binding(\.title))
            DatePicker("Date", selection: options.binding(\.date), displayedComponents: [.date, .hourAndMinute])
            LabeledContent("Symbol") {
                SymbolMenu(selection: options.binding(\.symbol), symbols: SymbolMenu.general)
            }
            LabeledContent("Colour") {
                WidgetColorPicker(selection: options.binding(\.color))
            }
        }
    }
}

private struct FocusTimerOptions: View {
    let options: OptionsAccess<FocusTimerWidget>

    var body: some View {
        let value = options.value
        Section {
            Stepper("Focus: \(value.focusMinutes) min", value: options.binding(\.focusMinutes), in: 5...120, step: 5)
            Stepper("Break: \(value.restMinutes) min", value: options.binding(\.restMinutes), in: 1...60)
            Toggle("Play a sound when time's up", isOn: options.binding(\.playsSound))
        } footer: {
            Explanation("There's one timer: every Focus Timer widget, on the desktop and the lock screen, shows it. New lengths count from the next time it's started.")
        }
    }
}

// MARK: At a glance

private struct WeatherOptions: View {
    let options: OptionsAccess<WeatherWidget>

    var body: some View {
        Section {
            PlacePicker(place: options.binding(\.location))
        } header: {
            Text("Place")
        } footer: {
            Text("Forecasts come from Open-Meteo (open-meteo.com), every 30 minutes while the widget is on screen. Without a place, it shows your time zone's city.")
        }
        Section {
            Picker("Temperature", selection: options.binding(\.unit)) {
                Text("Automatic").tag(TemperatureUnit.automatic)
                Text("Celsius").tag(TemperatureUnit.celsius)
                Text("Fahrenheit").tag(TemperatureUnit.fahrenheit)
            }
        }
    }
}

private struct UpNextOptions: View {
    @Environment(CalendarState.self) private var calendar
    let options: OptionsAccess<UpNextWidget>

    var body: some View {
        Section {
            switch calendar.access {
            case .notAsked:
                Button("Allow Access to Calendars…") {
                    Task { await calendar.requestAccess() }
                }
            case .denied:
                Text("Sapphire isn't allowed to see your calendars.")
                Button("Open Privacy Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
            case .granted:
                Label("Showing events from all your calendars", systemImage: "checkmark.circle.fill")
            }
            Toggle("All-day events", isOn: options.binding(\.showsAllDay))
        } header: {
            Text("Calendars")
        } footer: {
            Explanation("Events from today to a week ahead. They never leave your Mac.")
        }
    }
}

private struct RemindersOptions: View {
    @Environment(RemindersState.self) private var reminders
    let options: OptionsAccess<RemindersWidget>

    var body: some View {
        Section {
            switch reminders.access {
            case .notAsked:
                Button("Allow Access to Reminders…") {
                    Task { await reminders.requestAccess() }
                }
            case .denied:
                Text("Sapphire isn't allowed to see your reminders.")
                Button("Open Privacy Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
                        NSWorkspace.shared.open(url)
                    }
                }
            case .granted:
                Picker("List", selection: list) {
                    Text("All Lists").tag(String?.none)
                    ForEach(reminders.lists) { list in
                        Text(list.title).tag(Optional(list.id))
                    }
                }
            }
            Picker("Show", selection: options.binding(\.scope)) {
                ForEach(ReminderScope.allCases, id: \.self) { scope in
                    Text(scope.displayName).tag(scope)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Reminders")
        } footer: {
            Explanation("Reminders that aren't done yet, those due soonest first. Click a reminder's circle on the desktop to complete it; on the lock screen they can't be changed. They never leave your Mac.")
        }
        // The lists, for the picker, load while something uses them.
        .onAppear { reminders.beginUse() }
        .onDisappear { reminders.endUse() }
    }

    /// A list that's been deleted shows as All Lists, which is what the widget then shows.
    private var list: Binding<String?> {
        Binding {
            options.value.listID.flatMap { id in reminders.lists.contains { $0.id == id } ? id : nil }
        } set: { id in
            options.update { $0.listID = id }
        }
    }
}

// MARK: Personal

private struct NoteOptions: View {
    let options: OptionsAccess<NoteWidget>

    var body: some View {
        Section("Note") {
            TextEditor(text: options.binding(\.text))
                .font(.body)
                .frame(minHeight: 90)
            LabeledContent("Paper") {
                WidgetColorPicker(selection: options.binding(\.color))
            }
        }
    }
}

private struct PhotoFrameOptions: View {
    let options: OptionsAccess<PhotoFrameWidget>
    @State private var count: Int?
    @State private var isImporting = false
    @State private var failed = false

    var body: some View {
        let value = options.value
        Section {
            HStack {
                Button(value.album == nil ? "Choose Photos…" : "Choose Other Photos…") { choose() }
                    .disabled(isImporting)
                Spacer()
                if isImporting {
                    ProgressView().controlSize(.small)
                } else if let count, value.album != nil {
                    Text(count == 1 ? "1 photo" : "\(count) photos").foregroundStyle(.secondary)
                }
            }
            if failed {
                Text("None of those could be read as photos.").foregroundStyle(.orange)
            }
            Picker("Next photo every", selection: options.binding(\.interval)) {
                Text("Minute").tag(60)
                Text("5 minutes").tag(300)
                Text("15 minutes").tag(900)
                Text("Hour").tag(3600)
                Text("Day").tag(86400)
            }
            Toggle("Shuffle", isOn: options.binding(\.shuffles))
        } header: {
            Text("Photos")
        } footer: {
            Explanation("Choose photos, or folders of them, up to \(PhotoAlbum.limit). Sapphire keeps its own smaller copies, so the widget never reads your folders. On the lock screen, photos are hidden until you choose to show them.")
        }
        .task(id: value.album) {
            count = value.album.map { PhotoAlbum.photos(in: $0).count }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .folder]
        panel.prompt = "Choose"
        panel.message = "Choose photos, or folders of them, for the widget."
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls
        // A new album each time, so the widget sees the change and the old one can go.
        let album = UUID()
        isImporting = true
        failed = false
        Task {
            let imported = (try? await PhotoAlbum.importPhotos(from: urls, into: album)) ?? 0
            isImporting = false
            guard imported > 0 else {
                PhotoAlbum.removeAlbum(album)
                failed = true
                return
            }
            let old = options.value.album
            options.update { $0.album = album }
            // Unless a copy of this widget on another display still shows it.
            if let old, !options.layouts.photoAlbumsInUse(except: options.id).contains(old) { PhotoAlbum.removeAlbum(old) }
            count = imported
        }
    }
}

private struct HabitsOptions: View {
    let options: OptionsAccess<HabitsWidget>

    static let limit = 6

    var body: some View {
        let habits = options.value.habits
        Section {
            ForEach(habits) { habit in
                HStack {
                    SymbolMenu(selection: field(habit.id, \.symbol, default: habit.symbol), symbols: SymbolMenu.general)
                    TextField("Name", text: field(habit.id, \.name, default: habit.name), prompt: Text("Name"))
                        .labelsHidden()
                    Menu {
                        ForEach(WidgetColor.allCases, id: \.self) { color in
                            Button(color.displayName) { field(habit.id, \.color, default: habit.color).wrappedValue = color }
                        }
                    } label: {
                        Circle().fill(habit.color.color).frame(width: 14, height: 14)
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Colour")
                    Button {
                        options.update { $0.habits.removeAll { $0.id == habit.id } }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove")
                }
            }
            Button("Add Habit") {
                let color = WidgetColor.allCases[habits.count % WidgetColor.allCases.count]
                options.update { $0.habits.append(Habit(name: "New Habit", symbol: "star.fill", color: color)) }
            }
            .disabled(habits.count >= Self.limit)
        } header: {
            Text("Habits")
        } footer: {
            Explanation("Tick a habit off on the widget each day it's done. Each habit keeps its own history, and the streak survives until the end of the next day.")
        }
    }

    private func field<Value>(_ id: UUID, _ keyPath: WritableKeyPath<Habit, Value>, default value: Value) -> Binding<Value> {
        Binding {
            options.value.habits.first { $0.id == id }?[keyPath: keyPath] ?? value
        } set: { newValue in
            options.update { options in
                if let index = options.habits.firstIndex(where: { $0.id == id }) { options.habits[index][keyPath: keyPath] = newValue }
            }
        }
    }
}

private struct ShortcutsOptions: View {
    let options: OptionsAccess<ShortcutsWidget>
    @State private var installed: [String]?

    static let limit = 16

    var body: some View {
        let items = options.value.items
        Section {
            ForEach(items) { item in
                HStack {
                    SymbolMenu(selection: field(item.id, \.symbol, default: item.symbol), symbols: SymbolMenu.general)
                    Text(item.name)
                    Spacer()
                    Menu {
                        ForEach(WidgetColor.allCases, id: \.self) { color in
                            Button(color.displayName) { field(item.id, \.color, default: item.color).wrappedValue = color }
                        }
                    } label: {
                        Circle().fill(item.color.color).frame(width: 14, height: 14)
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Colour")
                    Button {
                        options.update { $0.items.removeAll { $0.id == item.id } }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove")
                }
            }
            if let installed {
                Menu("Add Shortcut") {
                    ForEach(installed, id: \.self) { name in
                        Button(name) {
                            let color = WidgetColor.allCases[items.count % WidgetColor.allCases.count]
                            options.update { $0.items.append(ShortcutItem(name: name, color: color)) }
                        }
                    }
                }
                .disabled(installed.isEmpty || items.count >= Self.limit)
                if installed.isEmpty {
                    Text("You don't have any shortcuts yet. Make some in the Shortcuts app.").foregroundStyle(.secondary)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        } header: {
            Text("Shortcuts")
        } footer: {
            Explanation("Click one on the widget to run it. Shortcuts only go on the desktop, so nobody can run them without unlocking your Mac.")
        }
        .task {
            installed = await ShortcutsRunner.installed()
        }
    }

    private func field<Value>(_ id: UUID, _ keyPath: WritableKeyPath<ShortcutItem, Value>, default value: Value) -> Binding<Value> {
        Binding {
            options.value.items.first { $0.id == id }?[keyPath: keyPath] ?? value
        } set: { newValue in
            options.update { options in
                if let index = options.items.firstIndex(where: { $0.id == id }) { options.items[index][keyPath: keyPath] = newValue }
            }
        }
    }
}
