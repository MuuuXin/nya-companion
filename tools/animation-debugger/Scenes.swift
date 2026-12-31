import Foundation
import CoreGraphics
import ImageIO

enum Scene: String, CaseIterable, Identifiable {
    case standPat = "站姿摸头", sleepPat = "侧睡摸头", reclinePat = "仰躺摸头", workPat = "工作摸头"
    case idle = "待机", work = "敲键盘", wait = "等待审批", wave = "挥手提醒"
    case finish = "任务完成", failed = "任务失败", review = "审阅", nod = "夜间打盹"
    case limit = "五小时额度用尽", weekLimit = "周额度用尽", rest = "仰躺", swing = "晃脚", roll = "白天翻身"
    case sleep = "侧睡", rise = "起床待机", resume = "起床办公"
    case runLeft = "向左跑", runRight = "向右跑", gaze = "转头观察"

    var id: String { rawValue }
    static let sections: [(String, [Scene])] = [
        ("摸头", [.standPat, .sleepPat, .reclinePat, .workPat]),
        ("工作与待机", [.idle, .work, .wait, .wave, .finish, .failed, .review, .nod]),
        ("休息与恢复", [.limit, .weekLimit, .rest, .swing, .roll, .sleep, .rise, .resume]),
        ("移动", [.runLeft, .runRight, .gaze])
    ]
    var head: PetPat.Head? {
        switch self {
        case .standPat, .workPat: return .upright
        case .sleepPat: return .sleeping
        case .reclinePat: return .reclining
        default: return nil
        }
    }
    var supportsNight: Bool { [.workPat, .work, .limit, .weekLimit, .rise, .resume].contains(self) }
    var supportsEdits: Bool { self == .standPat || self == .sleepPat }
    var hint: String {
        switch self {
        case .standPat: return "右偏时对照 04、05、06 的小腿与鞋底。点头顶两侧可重播。"
        case .sleepPat: return "对照 00 和 01 的睫毛位置。轻点左侧或右侧，分别查看两边的动作。"
        case .reclinePat: return "轻点头顶，观察蹭头与晃脚同时发生时的衔接。"
        case .workPat: return "头部从居中向两侧各偏 2.5°、5°。双手按原来的节奏敲键。"
        case .roll: return "跳过仰躺和小睡的长停留，保留翻身和回正的动作时长。"
        case .weekLimit: return "模拟五小时用量为 40%、周用量为 100% 时的休息动作。"
        case .limit: return "原地合上电脑，向后跳进沙发。夜间落稳后翻身侧睡。"
        case .rise, .resume: return "模拟额度恢复。白天从仰躺起身，夜间从侧睡起身。"
        case .wave: return "跳过 15 秒等待，直接检查审批提醒的挥手动作。"
        case .gaze: return "从正上方开始，顺时针检查 16 个视线方向。"
        case .swing: return "先抬左脚，再抬右脚，保留每次抬脚和落脚的过渡。"
        case .work: return "切换昼夜，检查键盘节拍与咖啡热气。"
        default: return "点击下方缩略图定位，按左右方向键逐帧检查。"
        }
    }
}

enum GestureMode: String, CaseIterable {
    case left = "点左侧", right = "点右侧", stroke = "来回轻划"
}

struct Cel {
    let art: CGImage
    var steam: CGImage?
    var label: String
    var manualKey: String?
    var ms = 0
}

struct Draft {
    let root: URL
    let frames: [String: CGImage]

    init(folder: URL) throws {
        var loaded = [String: CGImage]()
        let fm = FileManager.default
        let dir = ["站姿", "侧睡"].contains(folder.lastPathComponent) ? folder.deletingLastPathComponent() : folder
        for (name, count) in [("站姿", 7), ("侧睡", 6)] {
            let sub = dir.appendingPathComponent(name)
            guard fm.fileExists(atPath: sub.path) else { continue }
            let files = try fm.contentsOfDirectory(at: sub, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            for index in 0..<count {
                let prefix = String(format: "%02d", index)
                let matches = files.filter { $0.pathExtension.lowercased() == "png" && $0.lastPathComponent.hasPrefix(prefix + "-") }
                guard !matches.isEmpty else { continue }
                let key = name + "/" + prefix
                guard matches.count == 1 else { throw ConfigurationError("\(key) 有多个同号文件。") }
                guard let source = CGImageSourceCreateWithURL(matches[0] as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
                      image.width == PetArt.width, image.height == PetArt.height,
                      [.first,.last,.premultipliedFirst,.premultipliedLast].contains(image.alphaInfo),
                      CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
                    throw ConfigurationError("\(key) 应为 192 × 208 的透明 PNG。")
                }
                loaded[key] = image
            }
        }
        guard !loaded.isEmpty else { throw ConfigurationError("请选择包含站姿或侧睡编号 PNG 的手修文件夹。") }
        frames = loaded
        root = dir
    }
}

struct SceneLibrary {
    let art: PetArt
    let poses: PetPoseAtlas
    let sofa: BeanbagAtlas

    init(_ resources: PetResources = .bundled) throws {
        (art, poses, sofa) = try resources.load()
    }

    func timeline(_ scene: Scene, night: Bool, gesture: GestureMode) -> [Cel] {
        switch scene {
        case .standPat, .sleepPat, .reclinePat, .workPat:
            return pats(scene, night: night, gesture: gesture)
        case .limit, .weekLimit, .rest, .swing, .sleep, .roll, .rise, .resume:
            return lounge(scene, night: night)
        case .work: return sampled(typingDuration(night ? 2 : 1)) { work($0, night: night, pat: nil) }
        case .nod:
            return sampled(12000) { t in
                let p = PetPose.doze(at: t, reduced: false)
                return Cel(art: poses[p], label: "打盹 0\(p.frame + 1)")
            }
        case .gaze:
            return art.lookFrames.enumerated().map { i, frame in
                Cel(art: frame, label: String(format: "%.1f°", Double(i) * 22.5), ms: 240)
            }
        case .idle: return animation("idle")
        case .runLeft: return animation(PetDrag.Direction.left.rawValue)
        case .runRight: return animation(PetDrag.Direction.right.rawValue)
        case .wave: return animation("waving")
        case .wait: return animation("waiting")
        case .review: return animation("review")
        case .finish: return animation("jumping")
        case .failed: return animation("failed")
        }
    }

    private func animation(_ name: String) -> [Cel] {
        let a = art.animations[name]!
        return a.frames.enumerated().map { i, frame in
            let start = i == 0 ? 0 : a.timing.endings[i-1]
            return Cel(art: frame, label: "\(name) · \(i+1)", ms: Int(((a.timing.endings[i] - start) * 1000).rounded()))
        }
    }

    private func typingDuration(_ cycles: Int) -> Int {
        Int((art[.running].timing.duration * 1000 * Double(cycles)).rounded())
    }

    private func work(_ t: Double, night: Bool, pat: PetPat.Reaction?) -> Cel {
        let a = art[.running]
        let beat = a.timing.frame(at: t) ?? 0
        let pose = PetPose.choose(pat: pat, sleep: nil, working: true, typingFrame: beat, reduced: false)
        let cycle = Int(t / a.timing.duration)
        let steam = night ? poses.coffeeImage(typingFrame: beat, cycle: cycle, reduced: false) : nil
        let tilt = pose.map { ["正中", "左 2.5°", "左 5°", "右 2.5°", "右 5°"][$0.lean.rawValue] } ?? "办公"
        return Cel(art: pose.map { poses[$0] } ?? a.frames[beat], steam: steam,
                   label: "\(tilt) · 第 \(beat + 1) 拍" + (night ? " · 热气 \(cycle % 2 * 6 + beat + 1)" : ""))
    }

    // Freeze the results of a single forward simulation so stepping back and forth
    // never retriggers the gesture or draws a new random wait interval.
    private func sampled(_ length: Int, rate: Int = 1000, _ draw: (Double) -> Cel) -> [Cel] {
        var frames = [Cel]()
        var ms = 0, tick = 0
        while ms < length {
            let current = draw(Double(tick) / Double(rate) + 0.000001)
            if let last = frames.last, last.art === current.art, last.steam === current.steam {
                // Consecutive identical drawings share one thumbnail.
            } else { frames.append(current) }
            tick += 1
            let next = min(length, Int((Double(tick) * 1000 / Double(rate)).rounded()))
            frames[frames.count - 1].ms += next - ms
            ms = next
        }
        return frames
    }

    private func pats(_ scene: Scene, night: Bool, gesture: GestureMode) -> [Cel] {
        let head = scene.head!
        let bounds = CGRect(x: 0, y: 0, width: 132, height: 143)
        let area = head.area(in: bounds)
        var handler = PetPat()
        let swing = Beanbag.Swing(start: 0.32, leftFirst: true, both: true)
        let duration = scene == .workPat ? typingDuration(gesture == .stroke ? 4 : 2) :
            (gesture == .stroke ? 3200 : scene == .reclinePat ? 2600 : 1740)
        return sampled(duration, rate: 30) { t in
            var offset: CGFloat = gesture == .right ? 21 : -21
            if gesture == .stroke {
                // Begin at the left and reverse inside the head to trigger PetPat.
                offset = -24 * cos(min(4, max(0, t - 0.18) / 0.52) * .pi)
            }
            let point = CGPoint(x: area.midX + offset, y: area.midY)
            let tap = gesture != .stroke && t >= 0.3 && t < 0.33
            let reaction = handler.update(mouse: point, bounds: bounds, at: t,
                activity: scene == .workPat ? .running : .idle, enabled: true, pressed: false,
                tap: tap ? point : nil, reduced: false, head: head)
            if scene == .workPat { return work(t, night: night, pat: reaction) }
            if scene == .standPat {
                let pose = PetPose.choose(pat: reaction, sleep: nil, working: false, typingFrame: 0, reduced: false)
                let key = String(format: "站姿/%02d", (pose?.frame ?? -1) + 1)
                return Cel(art: pose.map { poses[$0] } ?? art[.idle].frames[0], label: key, manualKey: key)
            }
            let state: Beanbag.Frame = scene == .sleepPat ? .asleep : swing.frame(at: t) ?? .resting
            let image = sofa.image(state, poses: poses, pat: reaction)
            if scene == .sleepPat {
                let n = reaction.map { [1,2,3,1,4,5][$0.frame] } ?? 0
                let key = String(format: "侧睡/%02d", n)
                return Cel(art: image, label: key, manualKey: key)
            }
            return Cel(art: image, label: "\(state) · 摸头 \(reaction.map { String($0.frame + 1) } ?? "—")")
        }
    }

    private func lounge(_ scene: Scene, night: Bool) -> [Cel] {
        let date = Date(timeIntervalSince1970: 0)
        func quota(_ used: Double) -> QuotaDisplay {
            QuotaDisplay(QuotaReading(reported: date, reset: date.addingTimeInterval(18000), used: used), at: date)
        }
        var bag = Beanbag()
        let swing = Beanbag.Swing(start: 0.24, leftFirst: true, both: true)
        let waking = scene == .rise || scene == .resume
        if scene == .limit || scene == .weekLimit {
            bag.update(quota(60), at: 0)
            _ = bag.frame(at: 0, activity: .running, reduced: false, night: night)
        }
        if scene == .weekLimit {
            let spent = QuotaReading(reported: date, reset: date.addingTimeInterval(18000), used: 40,
                                     weeklyUsed: 100, weeklyReset: date.addingTimeInterval(420000))
            bag.update(QuotaDisplay(spent, at: date), at: 0)
        } else { bag.update(quota(100), at: 0) }
        if waking || scene == .roll {
            _ = bag.frame(at: 0, activity: .idle, reduced: false, night: waking && night)
        }
        if waking { bag.update(quota(0), at: 0.35) }
        return sampled(scene == .roll ? 4020 : scene == .resume ? 2900 : 2560) { t in
            let state: Beanbag.Frame?
            if scene == .swing { state = swing.frame(at: t) ?? .resting }
            else if waking && t < 0.35 { state = night ? .asleep : .resting }
            else {
                // Skip only the long holds on either side of the real turning sequence.
                let now = scene == .roll ? t + (t < 2.75 ? 61 : 102) : t
                let dark = scene == .sleep || (scene.supportsNight && night)
                state = bag.frame(at: now, activity: scene == .resume ? .running : .idle, reduced: false, night: dark)
            }
            if let state {
                let coffee = night && state.atDesk ? poses.coffee[0] : nil
                return Cel(art: sofa.image(state, poses: poses), steam: coffee, label: String(describing: state))
            }
            if scene == .resume { return work(t, night: night, pat: nil) }
            return Cel(art: art[.idle].frames[0], label: "待机")
        }
    }
}
