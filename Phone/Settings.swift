import SwiftUI
import UniformTypeIdentifiers

struct Offset: View {
  @EnvironmentObject var s: Store
  var scope: String?
  @State var minutes = 45
  func set(_ value: Int) {
    s.change {
      if let scope { $0.overrides[scope] = value == -2 ? nil : value } else { $0.offset = value }
    }
    if value >= 0 { Task { await s.permissions(request: true) } }
  }
  var body: some View {
    let current = scope.map { s.p.overrides[$0] ?? -2 } ?? s.p.offset
    Section("Reminder") {
      Picker("Before kickoff", selection: Binding(get: { current }, set: set)) {
        if scope != nil { Text("Inherit").tag(-2) }
        Text("Off").tag(-1)
        Text("One day").tag(1440)
        Text("One hour").tag(60)
        Text("30 minutes").tag(30)
        Text("15 minutes").tag(15)
        Text("Kickoff").tag(0)
        if ![-2, -1, 0, 15, 30, 60, 1440].contains(current) { Text("\(current) min").tag(current) }
      }
      DisclosureGroup("Custom") {
        Stepper("\(minutes) minutes", value: $minutes, in: 1...10080)
        TextField("Minutes", value: $minutes, format: .number).keyboardType(.numberPad)
        Button("Apply") { set(minutes) }.disabled(!(1...10080).contains(minutes))
      }
      if s.permission == "Denied" { Text("Alerts denied in iPhone Settings.") }
    }
  }
}
struct NotificationsView: View {
  @EnvironmentObject var s: Store
  var body: some View {
    Form {
      Section {
        LabeledContent("Permission", value: s.permission)
        Button("Send test in 5 seconds") { Task { await s.testAlert() } }
        Toggle("Fresh score and result alerts", isOn: s.binding(\.events)).onChange(of: s.p.events)
        { _, on in if on { Task { await s.permissions(request: true) } } }
      } footer: {
        Text(
          "Schedule changes require a successful sync. Score alerts require fresh data while the app runs."
        )
      }
      Offset()
      Section("Quiet hours") {
        Toggle("Silence alerts", isOn: s.binding(\.quiet))
        if s.p.quiet {
          Stepper("Start \(s.p.quietStart):00", value: s.binding(\.quietStart), in: 0...23)
          Stepper("End \(s.p.quietEnd):00", value: s.binding(\.quietEnd), in: 0...23)
        }
      }
      ForEach(Sport.allCases) { sp in
        Section(sp.id) {
          NavigationLink("Sport default") { Form { Offset(scope: sp.id) } }
          ForEach(s.items.filter { $0.sport == sp }) { item in
            NavigationLink(item.name) { Form { Offset(scope: item.id) } }
          }
        }
      }
    }
  }
}
struct KeyView: View {
  @EnvironmentObject var s: Store
  let sport: Sport
  @State var key = ""
  @State var remove = false
  var body: some View {
    Form {
      Section {
        Text(Vault.read(sport) == nil ? "No key saved" : "Key stored on this device")
        SecureField("Personal API key", text: $key).textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        Button("Save or replace") {
          s.cancel()
          let ok = Vault.write(sport, key.trimmingCharacters(in: .whitespacesAndNewlines))
          key = ""
          s.report[sport] = ok ? "Saved" : "Keychain unavailable"
        }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button("Test connection") { Task { await s.test(sport) } }.disabled(s.p.offline)
        Button("Remove key", role: .destructive) { remove = true }
        if let text = s.report[sport] { Text(text) }
      } footer: {
        Text(
          "Personal use only. Confirm your plan permits local caching. Season access varies. Scores may be delayed."
        )
      }
      if let date = s.library.synced[sport.id] {
        Text("Last sync " + s.p.format(date, "d MMM yyyy HH:mm"))
      }
      Section("Coverage targets · unverified") {
        ForEach(Catalog.base.filter { $0.league && $0.sport == sport }) { Text($0.name) }
      }
    }.navigationTitle(sport.provider).confirmationDialog("Remove key?", isPresented: $remove) {
      Button("Remove", role: .destructive) {
        s.cancel()
        s.report[sport] = Vault.write(sport, "") ? "Removed" : "Keychain unavailable"
      }
    }
  }
}
struct PreferencesFile: FileDocument {
  static let readableContentTypes: [UTType] = [.json]
  var prefs: Prefs
  init(_ p: Prefs) { prefs = p }
  init(configuration: ReadConfiguration) throws {
    prefs = try JSONDecoder().decode(
      Prefs.self, from: configuration.file.regularFileContents ?? Data())
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: try JSONEncoder().encode(prefs))
  }
}
struct SettingsView: View {
  @EnvironmentObject var s: Store
  @State var picker = false
  @State var exporting = false
  @State var importing = false
  @State var clear = false
  @State var reset = false
  @State var incoming: Prefs?
  var body: some View {
    Form {
      Section {
        Button("Interests and follows") { picker = true }
        NavigationLink("Following and exclusions") { Following() }
        Button("Reset recommendations") {
          s.change {
            $0.hiddenSuggestions = []
            $0.reduced = []
          }
        }
        Picker("Open on", selection: s.binding(\.tab)) {
          ForEach(0..<4, id: \.self) { Text(Root.tabs[$0]).tag($0) }
        }
      }
      Section("Appearance") {
        Picker("Theme", selection: s.binding(\.theme)) {
          Text("System").tag(0)
          Text("Light").tag(1)
          Text("Dark").tag(2)
        }
        Toggle("Compact rows", isOn: s.binding(\.compact))
        Toggle("Team symbols", isOn: s.binding(\.crests))
        Toggle("Haptics", isOn: s.binding(\.haptics))
        Toggle(
          "Hide spoilers",
          isOn: Binding(
            get: { s.p.spoiler },
            set: { value in
              s.change {
                $0.spoiler = value
                $0.revealed = []
              }
            }))
      }
      Section("Calendar") {
        Picker("Start week", selection: s.binding(\.week)) {
          Text("Monday").tag(2)
          Text("Sunday").tag(1)
        }
        Picker("Time zone", selection: s.binding(\.zone)) {
          ForEach(["Device"] + TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
        }
        Toggle("24-hour clock", isOn: s.binding(\.hours24))
      }
      Section {
        NavigationLink("Notifications · " + s.permission) { NotificationsView() }
        #if FULL
          Stepper("Widget fixtures: \(s.p.widgetCount)", value: s.binding(\.widgetCount), in: 1...5)
          Toggle("Live Activities", isOn: s.binding(\.activities))
          if Snapshot.url == nil { Text("Shared widget storage unavailable.").font(.caption) }
        #endif
      }
      Section("Updates") {
        Toggle("Offline mode", isOn: s.binding(\.offline))
        Toggle("Allow cellular", isOn: s.binding(\.cellular))
        Toggle("Live polling", isOn: s.binding(\.poll))
        Toggle("Background refresh", isOn: s.binding(\.background))
        LabeledContent("Background access", value: s.canRefresh ? "Available" : "Inactive")
        ForEach(Sport.allCases) { sp in NavigationLink(sp.provider) { KeyView(sport: sp) } }
        Button(s.busy ? "Updating…" : "Sync now") { Task { await s.refresh(force: true) } }
          .disabled(s.p.offline || s.busy)
      }
      Section("On this iPhone") {
        LabeledContent("Local data", value: s.bytes)
        Button("Export preferences") { exporting = true }
        Button("Import preferences") { importing = true }
        Button("Clear provider cache", role: .destructive) { clear = true }
        Button("Reset all", role: .destructive) { reset = true }
      }
    }.navigationTitle("Settings")
      .sheet(isPresented: $picker) { PickerFlow() }
      .confirmationDialog("Remove downloaded fixtures and details?", isPresented: $clear) {
        Button("Clear cache", role: .destructive) { s.clear(all: false) }
      }
      .confirmationDialog("Remove all fixtures, keys and preferences?", isPresented: $reset) {
        Button("Reset all", role: .destructive) { s.clear(all: true) }
      }
      .fileExporter(
        isPresented: $exporting, document: PreferencesFile(s.p), contentType: .json,
        defaultFilename: "Matchday"
      ) { if case .failure = $0 { s.message = "Export failed" } }
      .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
        do {
          let url = try result.get()
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          let value = try JSONDecoder().decode(Prefs.self, from: Data(contentsOf: url))
          guard (0...3).contains(value.tab), (1...2).contains(value.week),
            (1...5).contains(value.widgetCount)
          else { throw Problem.response }
          incoming = value
        } catch { s.message = "Invalid preferences" }
      }
      .confirmationDialog(
        "Replace current preferences?",
        isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }),
        presenting: incoming
      ) { value in Button("Replace", role: .destructive) { s.change { $0 = value } } }
  }
}
