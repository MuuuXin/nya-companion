import SwiftUI
import AppKit

// The command-line SDK includes the property wrapper but may omit the newer State macro plugin.
private typealias PlayerState<Value> = SwiftUI.State<Value>

struct Player: View {
    let library: SceneLibrary
    @PlayerState private var scene = Scene.sleepPat
    @PlayerState private var night = false
    @PlayerState private var gesture = GestureMode.left
    @PlayerState private var frames: [Cel]
    @PlayerState private var index = 0
    @PlayerState private var playing = true
    @PlayerState private var loop = true
    @PlayerState private var speed = 1.0
    @PlayerState private var width = 288
    @PlayerState private var dark = true
    @PlayerState private var draft: Draft?
    @PlayerState private var compare = false
    @PlayerState private var error: String?
    @PlayerState private var generation = 0

    init(_ library: SceneLibrary) {
        self.library = library
        _frames = State(initialValue: library.timeline(.sleepPat, night: false, gesture: .left))
    }

    private func replay(_ new: Scene, mode: GestureMode? = nil, atNight: Bool? = nil) {
        scene = new
        if let mode { gesture = mode }
        if let atNight { night = atNight }
        index = 0
        frames = library.timeline(new, night: night, gesture: gesture)
        playing = true
        generation += 1
    }

    private func seek(_ i: Int) {
        playing = false
        index = (i + frames.count) % frames.count
    }

    private var cel: Cel { frames[index] }
    private var comparison: Bool { compare && scene.supportsEdits && draft != nil }
    private var duration: Int { frames.reduce(0) { $0 + $1.ms } }

    private func open(_ url: URL? = nil) {
        let folder: URL
        if let url { folder = url }
        else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.prompt = "载入手修帧"
            panel.directoryURL = draft?.root ?? Bundle.main.bundleURL.deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("assets/petting")
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            folder = chosen
        }
        do {
            let loaded = try Draft(folder: folder)
            draft = loaded
            compare = true
            if !frames.contains(where: { loaded.frames[$0.manualKey ?? ""] != nil }) {
                replay(loaded.frames.keys.contains(where: { $0.hasPrefix("侧睡/") }) ? .sleepPat : .standPat)
            }
        } catch { self.error = error.localizedDescription }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Scene.sections.indices, id: \.self) { i in
                    Text(Scene.sections[i].0).font(.caption.bold()).foregroundStyle(.secondary)
                        .padding(.top, 9).padding(.bottom, 3).padding(.leading, 10)
                    ForEach(Scene.sections[i].1) { item in
                        Button { replay(item) } label: {
                            Text(item.rawValue).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10).frame(height: 25)
                                .foregroundColor(scene == item ? .white : .primary)
                                .background(scene == item ? Color.indigo : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(.horizontal, 10).padding(.bottom, 12)
        }.frame(width: 158).background(.thinMaterial)
    }

    private func sprite(_ cell: Cel, override: CGImage? = nil) -> some View {
        ZStack {
            Image(decorative: override ?? cell.art, scale: 1).resizable().interpolation(.high)
            if let coffee = cell.steam { Image(decorative: coffee, scale: 1).resizable().interpolation(.high) }
        }.aspectRatio(12/13, contentMode: .fit)
    }

    private func stageImage(_ image: CGImage? = nil, _ label: String = "") -> some View {
        VStack(spacing: 4) {
            GeometryReader { area in
                let w = min(CGFloat(width), area.size.width, area.size.height * 12/13)
                sprite(cel, override: image).frame(width: w, height: w * 13/12)
                    .contentShape(Rectangle())
                    .onTapGesture { point in
                        guard let head = scene.head else { return }
                        let bounds = CGRect(x: 0, y: 0, width: w, height: w * 13/12)
                        let region = head.area(in: bounds)
                        if region.contains(point) { replay(scene, mode: point.x < region.midX ? .left : .right) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if comparison { Text(label).font(.callout).foregroundColor(dark ? .white : .black) }
        }
    }

    private var stage: some View {
        HStack(spacing: 0) {
            stageImage(nil, "应用图集")
            if comparison {
                Divider()
                let other = draft?.frames[cel.manualKey ?? ""]
                stageImage(other, other == nil ? "缺少此帧，沿用图集" : "手修稿")
            }
        }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(dark ? Color(white: 0.115) : Color(red: 0.95, green: 0.94, blue: 0.98),
                        in: RoundedRectangle(cornerRadius: 12))
    }

    private var timeline: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(frames.indices, id: \.self) { i in
                        Button { seek(i) } label: {
                            VStack(spacing: 3) {
                                sprite(frames[i]).frame(width: 60, height: 65)
                                Text("\(i+1) · \(frames[i].ms)").font(.caption.monospacedDigit())
                            }.padding(5).background(index == i ? Color.indigo.opacity(0.2) : Color.secondary.opacity(0.08),
                                                    in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(index == i ? Color.indigo : .clear, lineWidth: 2))
                        }.buttonStyle(.plain).id(i)
                    }
                }.padding(3)
            }.frame(height: 104)
                .onChange(of: index) { scroll.scrollTo($0) }
                .onChange(of: generation) { _ in scroll.scrollTo(0, anchor: .leading) }
        }
    }

    private var transport: some View {
        HStack(spacing: 12) {
            Button { seek(index-1) } label: { Image(systemName: "backward.end.fill") }
                .keyboardShortcut(.leftArrow, modifiers: []).help("上一帧  ←")
            Button {
                if !playing && index == frames.count-1 { index = 0 }
                playing.toggle()
            } label: { Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 22) }
                .keyboardShortcut(.space, modifiers: []).help("播放或暂停  空格")
            Button { seek(index+1) } label: { Image(systemName: "forward.end.fill") }
                .keyboardShortcut(.rightArrow, modifiers: []).help("下一帧  →")
            Text("\(index+1) / \(frames.count)   ·   \(cel.ms) ms").monospacedDigit()
            Spacer()
            Text(cel.label).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Picker("速度", selection: $speed) {
                ForEach([0.25, 0.5, 1, 1.5, 2], id: \.self) { v in Text(String(format: "%g×", v)).tag(v) }
            }.labelsHidden().frame(width: 72)
            Toggle("循环", isOn: $loop)
        }
    }

    private var header: some View {
        HStack {
            Text(scene.rawValue).font(.title2.bold())
            Text(String(format: "%.2f s", Double(duration)/1000)).foregroundStyle(.secondary)
            Spacer()
            if scene.head != nil {
                Picker("手势", selection: Binding(get: { gesture }, set: { replay(scene, mode: $0) })) {
                    ForEach(GestureMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            if scene.supportsNight {
                Picker("时段", selection: Binding(get: { night }, set: { replay(scene, atNight: $0) })) {
                    Text("白天").tag(false)
                    Text("夜间").tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Picker("显示宽度", selection: $width) {
                ForEach([132, 192, 288, 384, 576], id: \.self) { Text("\($0) pt").tag($0) }
            }.labelsHidden().frame(width: 85)
            Button { dark.toggle() } label: { Image(systemName: "circle.lefthalf.filled") }.help("切换底色")
        }.frame(height: 30)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                header
                stage
                Text(scene.hint).font(.callout).foregroundStyle(.secondary)
                transport
                timeline
                Divider()
                HStack {
                    Button("载入手修目录…") { open() }.keyboardShortcut("o")
                    Button("刷新") { open(draft?.root) }.keyboardShortcut("r").disabled(draft == nil)
                    Text(draft?.root.lastPathComponent ?? "支持站姿和侧睡编号 PNG").lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                    Toggle("并排对照", isOn: $compare).disabled(!scene.supportsEdits || draft == nil)
                }
            }.padding(18)
        }.frame(minWidth: 912, minHeight: 640)
            .background(Color(nsColor: .windowBackgroundColor))
            .alert("手修目录载入失败", isPresented: Binding(get: { error != nil }, set: { _ in error = nil })) {
                Button("好") { error = nil }
            } message: { Text(error ?? "") }
            .task(id: "\(generation)-\(playing)-\(index)-\(speed)") {
                guard playing, frames.count > 1 else { return }
                do { try await Task.sleep(nanoseconds: UInt64(Double(cel.ms) * 1_000_000 / speed)) }
                catch { return }
                if index+1 < frames.count { index += 1 }
                else if loop { index = 0 }
                else { playing = false }
            }
    }
}
