import PhotosUI
import SwiftUI

@main struct JharokhaApp: App {
  @StateObject var lib = Library()
  @StateObject var voice = Voice()
  @Environment(\.scenePhase) var phase
  init() { Delivery.clean() }
  var body: some Scene {
    WindowGroup {
      ZStack {
        if lib.open { Home().privacySensitive() } else { Welcome() }
        if lib.working {
          ProgressView().padding(24).background(
            .regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
        if phase != .active {
          Color(uiColor: .systemBackground).ignoresSafeArea().overlay {
            Image(systemName: "lock.fill").font(.largeTitle)
          }
        }
      }.environmentObject(lib).environmentObject(voice)
        .onChange(of: phase) { _, p in
          if p == .background {
            voice.stop()
            lib.lock()
            Delivery.clean()
          }
          if p == .inactive && voice.recording { voice.stop() }
        }.alert(
          "Jharokha",
          isPresented: Binding(get: { !lib.message.isEmpty }, set: { if !$0 { lib.message = "" } })
        ) {
          Button("OK") { lib.message = "" }
        } message: {
          Text(lib.message)
        }
    }
  }
}
struct Welcome: View {
  @EnvironmentObject var lib: Library
  var body: some View {
    VStack(spacing: 18) {
      Spacer()
      Image(systemName: "photo.stack.fill").symbolRenderingMode(.hierarchical).font(
        .system(size: 66)
      ).foregroundStyle(.tint)
      Text("Jharokha").font(.largeTitle.bold())
      Text("Find the photos you love.\nChoose where they appear.").multilineTextAlignment(.center)
        .foregroundStyle(.secondary)
      Spacer()
      Label("Protected on this iPhone", systemImage: "lock.shield").font(
        .subheadline.weight(.medium))
      Button {
        lib.run { try await lib.signIn() }
      } label: {
        Text("Sign in with Google").frame(maxWidth: .infinity)
      }.buttonStyle(.borderedProminent).controlSize(.large).disabled(lib.working)
      if !Google.shared.configured {
        Text("Google sign-in needs the owner and client ID in Xcode. Your library stays locked.")
          .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
      }
      #if DEBUG
        Button("Explore sample library") {
          lib.demo = true
          lib.data.shots = [
            "mountain.2.fill", "sunset.fill", "water.waves", "heart.fill", "camera.fill",
            "leaf.fill",
          ].map { Shot(id: $0, date: Date(), words: ["travel", "outdoors"]) }
          lib.open = true
        }
      #endif
    }.padding(28)
  }
}
struct Thumb: View {
  @EnvironmentObject var lib: Library
  let shot: Shot
  var body: some View {
    Color.secondary.opacity(0.1).overlay {
      if let image = lib.image(shot.id) {
        if lib.demo {
          Image(uiImage: image).resizable().scaledToFit().padding(22).foregroundStyle(.tint)
        } else {
          Image(uiImage: image).resizable().scaledToFill()
        }
      }
    }.clipped().overlay(alignment: .bottomTrailing) {
      if let route = shot.route {
        Image(systemName: route.symbol).font(.caption.bold()).padding(6).background(
          .regularMaterial, in: Circle()
        ).padding(5)
      }
    }
  }
}
struct ReviewPhoto: View {
  @EnvironmentObject var lib: Library
  @Environment(\.dismiss) var dismiss
  let ids: [String]
  @State var index: Int
  @State var tags = ""
  @State var editing = false
  @State var pending: Route?
  @State var lastIndex: Int?
  var shot: Shot? {
    guard ids.indices.contains(index) else { return nil }
    return lib.data.shots.first { $0.id == ids[index] }
  }
  func next() { if index + 1 < ids.count { index += 1 } else { dismiss() } }
  func choose(_ r: Route) {
    guard let shot else { return }
    lastIndex = index
    lib.choose(shot.id, r)
    next()
  }
  var body: some View {
    NavigationStack {
      if let shot {
        VStack(spacing: 14) {
          if let image = lib.image(shot.id, full: true) {
            Image(uiImage: image).resizable().scaledToFit().frame(
              maxWidth: .infinity, maxHeight: .infinity
            ).accessibilityLabel("Selected photo")
          }
          Text(shot.date?.formatted(date: .abbreviated, time: .omitted) ?? "Date unknown").font(
            .subheadline
          ).foregroundStyle(.secondary)
          if !shot.names.isEmpty { Text(shot.names).font(.footnote) }
          HStack(spacing: 8) {
            ForEach([Route.living, .bedroom, .both]) { r in
              Button {
                if r != .bedroom && !shot.safe { pending = r } else { choose(r) }
              } label: {
                VStack(spacing: 7) {
                  Image(systemName: r.symbol).font(.title2)
                  Text(r == Route.both ? "Both" : r.rawValue).font(.footnote.weight(.medium))
                    .minimumScaleFactor(0.7).lineLimit(1)
                }.frame(maxWidth: .infinity, minHeight: 68)
              }.buttonStyle(.bordered).tint(shot.route == r ? .blue : .primary)
            }
          }
          HStack {
            Button("None") { choose(.none) }
            Spacer()
            Button("Undo", systemImage: "arrow.uturn.backward") {
              if let old = lib.last, let lastIndex {
                lib.edit { $0.shots = old }
                lib.last = nil
                index = lastIndex
                self.lastIndex = nil
              }
            }.disabled(lastIndex == nil)
            Spacer()
            Button("Pass") { next() }
          }.padding(.horizontal, 10).frame(minHeight: 44)
          Text("Choices stay here until you review them.").font(.caption).foregroundStyle(
            .secondary)
        }.padding().navigationTitle("\(index+1) of \(ids.count)").navigationBarTitleDisplayMode(
          .inline
        )
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
          ToolbarItem(placement: .primaryAction) {
            Button("Add tags", systemImage: "person.crop.circle.badge.plus") {
              tags = shot.names
              editing = true
            }
          }
        }
        .alert("Add names and tags", isPresented: $editing) {
          TextField("Ravi, me, wife, calm", text: $tags)
          Button("Save") {
            if let i = lib.data.shots.firstIndex(where: { $0.id == shot.id }) {
              lib.edit { $0.shots[i].names = String(tags.prefix(200)) }
            }
          }
          Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
          "Is this photo safe for all guests?",
          isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
          titleVisibility: .visible
        ) {
          if let pending { Button("Approve for guests · " + pending.rawValue) { choose(pending) } }
          Button("Cancel", role: .cancel) {}
        }
      }
    }
  }
}
struct GridPhotos: View {
  @EnvironmentObject var lib: Library
  let ids: [String]
  @State var start: Int?
  var body: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
      ForEach(Array(ids.enumerated()), id: \.element) { index, id in
        if let shot = lib.data.shots.first(where: { $0.id == id }) {
          Button {
            start = index
          } label: {
            Thumb(shot: shot).aspectRatio(1, contentMode: .fit)
          }.buttonStyle(.plain).accessibilityLabel("Photo \(index+1)")
        }
      }
    }.fullScreenCover(isPresented: Binding(get: { start != nil }, set: { if !$0 { start = nil } }))
    { if let start { ReviewPhoto(ids: ids, index: start) } }
  }
}
struct Home: View {
  @EnvironmentObject var lib: Library
  @EnvironmentObject var voice: Voice
  @State var picks: [PhotosPickerItem] = []
  @State var title = ""
  @State var saving = false
  @State var tab = 0
  var body: some View {
    TabView(selection: $tab) {
      Tab("Library", systemImage: "photo.on.rectangle", value: 0) {
        NavigationStack {
          ScrollView {
            VStack(alignment: .leading, spacing: 16) {
              HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find photos or describe an album", text: $lib.query, axis: .vertical)
                  .lineLimit(1...4)
                Button {
                  if voice.recording {
                    voice.stop()
                  } else {
                    lib.run { try await voice.start { lib.query = $0 } }
                  }
                } label: {
                  Image(systemName: voice.recording ? "stop.circle.fill" : "mic.fill").font(.title3)
                    .frame(width: 36, height: 40).foregroundStyle(
                      voice.recording ? Color.red : .accentColor)
                }.accessibilityLabel(voice.recording ? "Stop dictation" : "Speak request")
              }.padding(.horizontal, 12).padding(.vertical, 4).background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 16))
              if voice.recording {
                Label("Listening on this iPhone…", systemImage: "waveform").foregroundStyle(.red)
              }
              if !lib.query.isEmpty {
                Button("Create Draft") {
                  voice.stop()
                  lib.search()
                }.buttonStyle(.borderedProminent).disabled(lib.working)
              }
              if lib.demo {
                Text("Sample library · No personal photos").font(.footnote).foregroundStyle(
                  .secondary)
              } else {
                VStack(spacing: 0) {
                  PhotosPicker(selection: $picks, maxSelectionCount: 100, matching: .images) {
                    Label("Apple Photos", systemImage: "photo.on.rectangle.angled").frame(
                      maxWidth: .infinity, alignment: .leading
                    ).padding()
                  }
                  Divider().padding(.leading, 45)
                  Button {
                    lib.run { try await lib.pickGoogle() }
                  } label: {
                    Label(
                      lib.data.pickerID == nil ? "Google Photos" : "Import Google selection",
                      systemImage: "photo.badge.plus"
                    ).frame(maxWidth: .infinity, alignment: .leading).padding()
                  }
                  if lib.data.pickerID != nil {
                    Button("Cancel selection") { lib.edit { $0.pickerID = nil } }.padding(.bottom)
                  }
                }.background(
                  Color(uiColor: .secondarySystemGroupedBackground),
                  in: RoundedRectangle(cornerRadius: 18)
                ).disabled(lib.working)
              }
              HStack {
                Text(lib.showDraft ? "Draft" : "Recent").font(.title2.bold())
                Spacer()
                if lib.showDraft {
                  Button("Clear") {
                    lib.showDraft = false
                    lib.query = ""
                  }
                  if !lib.draft.isEmpty {
                    Button("Save") {
                      title = String(lib.query.prefix(60))
                      saving = true
                    }
                  }
                }
              }
              if lib.showDraft && lib.draft.isEmpty {
                ContentUnavailableView(
                  "No matches", systemImage: "photo.badge.exclamationmark",
                  description: Text("Try a date, a scene, or a name you’ve added."))
              } else if lib.data.shots.isEmpty {
                ContentUnavailableView(
                  "Add your first photos", systemImage: "photo.stack",
                  description: Text("Only the photos you choose are imported."))
              } else {
                GridPhotos(ids: lib.showDraft ? lib.draft : lib.data.shots.map(\.id))
              }
              Text("Tap a photo to choose a frame or add names and tags.").font(.footnote)
                .foregroundStyle(.secondary)
            }.padding()
          }.background(Color(uiColor: .systemGroupedBackground)).navigationTitle("Jharokha")
            .toolbar {
              Button("Lock", systemImage: "lock") {
                voice.stop()
                lib.lock()
                Delivery.clean()
              }
            }
            .alert("Save Album", isPresented: $saving) {
              TextField("Name", text: $title)
              Button("Save") { lib.edit { $0.albums.append(Album(title: title, ids: lib.draft)) } }
                .disabled(title.isEmpty)
              Button("Cancel", role: .cancel) {}
            }
            .onChange(of: picks) { _, list in
              guard !list.isEmpty else { return }
              lib.run {
                defer { picks = [] }
                for p in list {
                  guard lib.open else { return }
                  if let data = try await p.loadTransferable(type: Data.self) {
                    try await lib.add(data)
                  }
                }
              }
            }
        }
      }
      Tab("Albums", systemImage: "rectangle.stack", value: 1) {
        NavigationStack {
          List(lib.data.albums) { a in
            NavigationLink {
              ScrollView { GridPhotos(ids: a.ids) }.navigationTitle(a.title)
            } label: {
              Label(a.title, systemImage: "photo.stack")
              Spacer()
              Text("\(a.ids.count)").foregroundStyle(.secondary)
            }
          }.overlay {
            if lib.data.albums.isEmpty {
              ContentUnavailableView(
                "No albums yet", systemImage: "rectangle.stack",
                description: Text("Save a search draft to keep it here."))
            }
          }.navigationTitle("Albums")
        }
      }
      Tab("Review", systemImage: "rectangle.on.rectangle", value: 2) { Delivery() }.badge(
        lib.data.shots.filter { $0.coversBedroom || $0.coversLiving }.count)
    }.onChange(of: tab) { voice.stop() }
  }
}
