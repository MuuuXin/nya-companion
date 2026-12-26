import CoreGraphics
import Foundation

// Sample the same handlers and atlas lookups as PetApplication. The player reads the
// original sheets directly, so changing a drawing never leaves a second set of PNGs.
let resources = PetResources(root: URL(fileURLWithPath: CommandLine.arguments[1]))
let loaded = try resources.load()
let art = loaded.art, poses = loaded.poses, sofa = loaded.sofa
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let bounds = CGRect(x: 0, y: 0, width: 132, height: 143)
struct Sheet: Encodable {
    let file: String, columns: Int, width: Int, height: Int
}
struct Beat: Encodable {
    var ms: Int
    let cells: [[String]]
}
struct Clip: Encodable {
    let id: String, name: String, labels: [String], note: String
    var beats: [Beat] = []
    mutating func add(_ cells: [[CGImage]], _ ms: Int) {
        let refs = cells.map { $0.map { names[ObjectIdentifier($0)]! } }
        if beats.last?.cells == refs { beats[beats.count-1].ms += ms }
        else { beats.append(Beat(ms: ms, cells: refs)) }
    }
}
struct Timeline: Encodable {
    var sheets = [String: Sheet]()
    var clips = [Clip]()
}
var timeline = Timeline()
var names = [ObjectIdentifier: String]()
func register(_ key: String, _ cells: [CGImage], _ file: URL, _ columns: Int, start: Int = 0) {
    let relative = file.deletingLastPathComponent().lastPathComponent + "/" + file.lastPathComponent
    timeline.sheets[key] = Sheet(file: relative, columns: columns, width: cells[0].width, height: cells[0].height)
    for (n, cell) in cells.enumerated() { names[ObjectIdentifier(cell)] = key + "/" + String(n + start) }
}
register("p", poses.frames, resources.poses, 6)
register("w", poses.work, resources.workPats, 4)
register("c", poses.coffee, resources.coffee, 6)
register("s", sofa.frames, resources.sofa, 4)
register("r", sofa.pats, resources.sofaPats, 5)
let actions = ["idle", "running-right", "running-left", "waving", "jumping", "failed", "waiting", "running", "review"]
for (row, key) in actions.enumerated() {
    let run = row == 1 || row == 2
    register(run ? "run" : "a", art.animations[key]!.frames, run ? resources.run : resources.atlas, 8,
             start: 8 * (run ? row - 1 : row))
}
register("a", art.lookFrames, resources.atlas, 8, start: 72)

func sample(_ id: String, _ name: String, _ labels: [String], _ note: String, length: Int, rate: Int = 30,
            _ draw: (Int) -> [[CGImage]]) {
    var clip = Clip(id: id, name: name, labels: labels, note: note)
    // Gestures follow the app's display timer. GIF delays are whole centiseconds.
    // Exact beat comparisons can use all 100 slots per second.
    var tick = 0, ms = 0
    while ms < length {
        tick += 1
        let next = min(length, Int((Double(tick) * 100 / Double(rate)).rounded()) * 10)
        clip.add(draw(ms), next - ms)
        ms = next
    }
    timeline.clips.append(clip)
}
func gesture(_ pat: inout PetPat, _ head: PetPat.Head, _ ms: Int, _ x: CGFloat, _ y: CGFloat,
             tap: Bool = false, activity: Activity = .idle) -> PetPat.Reaction? {
    let point = CGPoint(x: x, y: y)
    return pat.update(mouse: point, bounds: bounds, at: Double(ms)/1000, activity: activity,
                      enabled: true, pressed: false, tap: tap ? point : nil, reduced: false, head: head)
}
let typing = art[.running]
func working(_ ms: Int, _ pat: PetPat.Reaction?) -> [CGImage] {
    let elapsed = (Double(ms) + 0.001) / 1000
    let beat = typing.timing.frame(at: elapsed)!
    let pose = PetPose.choose(pat: pat, sleep: nil, working: true, typingFrame: beat, reduced: false)
    let drawing = pose.map { poses[$0] } ?? typing.frames[beat]
    let coffee = poses.coffeeImage(typingFrame: beat, cycle: Int(elapsed / typing.timing.duration), reduced: false)
    return [drawing, coffee]
}

var workPat = PetPat()
sample("work", "工作摸头", ["白天", "夜间"], "先靠向左侧，再靠向右侧。手按原来的节奏敲键，热气每两轮循环一次。", length: 4920) { ms in
    let x: CGFloat
    switch ms {
    case ..<440: x = 39
    case ..<560: x = 39 + CGFloat(ms - 440) * 0.45
    case ..<690: x = 93 - CGFloat(ms - 560) * 0.4
    case ..<1820: x = 41 + CGFloat(ms / 100 % 2) * 4
    case ..<2160: x = 65
    case ..<3380: x = 91 - CGFloat(ms / 100 % 2) * 4
    default: x = 128
    }
    let pat = gesture(&workPat, .upright, ms, x, 43, activity: .running)
    let pair = working(ms, pat)
    return [[pair[0]], pair]
}
sample("hands", "偏头与敲键", ["左 5°", "左 2.5°", "居中", "右 2.5°", "右 5°"], "横向对照五个角度。每个角度都按同一套六拍敲键。", length: 820, rate: 100) { ms in
    [2, 1, 0, 4, 5].map { [working(ms, .init(frame: $0))[0]] }
}
var tapPat = PetPat()
sample("tap", "工作时单击", ["白天", "夜间"], "单击头顶，自动向两边各蹭一次，再回到工作。", length: 3280) { ms in
    let pat = gesture(&tapPat, .upright, ms, 43, 42, tap: ms == 430, activity: .running)
    let pair = working(ms, pat)
    return [[pair[0]], pair]
}

var backPat = PetPat(), sidePat = PetPat()
sample("rest", "休息摸头", ["仰躺", "侧睡"], "先轻点左侧，再轻点右侧。仰躺向两侧蹭头，侧睡只朝手指方向轻蹭一次。", length: 3740) { ms in
    let tap = ms == 330 || ms == 2070, left = ms < 2000
    let a = gesture(&backPat, .reclining, ms, left ? 54 : 80, 56, tap: tap)
    let b = gesture(&sidePat, .sleeping, ms, left ? 70 : 96, 74, tap: tap)
    return [[sofa.image(.resting, poses: poses, pat: a)], [sofa.image(.asleep, poses: poses, pat: b)]]
}
var still = Clip(id: "still", name: "休息姿势对照", labels: ["仰躺", "侧睡"], note: "第一格是休息原姿，后五格从左到右排列。可前后逐格查看脸颊、手臂与沙发接触的位置。")
for index: Int? in [nil, 2, 1, 0, 4, 5] {
    let pat = index.map { PetPat.Reaction(frame: $0) }
    still.add([.resting, .asleep].map { [sofa.image($0, poses: poses, pat: pat)] }, 450)
}
timeline.clips.append(still)
var swingPat = PetPat()
let swing = Beanbag.Swing(start: 0.25, leftFirst: true, both: true)
sample("swing", "边晃脚边摸头", ["仰躺"], "晃脚与摸头同时进行。手臂和沙发保持原位。", length: 2700) { ms in
    let pat = gesture(&swingPat, .reclining, ms, 55, 58, tap: ms == 330)
    let feet = swing.frame(at: Double(ms)/1000) ?? .resting
    return [[sofa.image(feet, poses: poses, pat: pat)]]
}
var standingPat = PetPat()
sample("standing", "站立摸头", ["站立"], "轻点头顶后向两边蹭头。", length: 1860) { ms in
    let pat = gesture(&standingPat, .upright, ms, 55, 42, tap: ms == 300)
    let pose = PetPose.choose(pat: pat, sleep: nil, working: false, typingFrame: 0, reduced: false)
    return [[pose.map { poses[$0] } ?? art[.idle].frames[0]]]
}
var beanbag = Beanbag()
let time = Date(timeIntervalSince1970: 0)
beanbag.update(QuotaDisplay(QuotaReading(reported: time, reset: time.addingTimeInterval(900), used: 100), at: time), at: 0)
_ = beanbag.frame(at: 0, activity: .idle, reduced: false)
sample("roll", "白天翻身", ["翻身与回正"], "为便于审查，跳过仰躺等待和大部分侧睡停留时间。", length: 4140) { ms in
    let t = 61 + Double(ms)/1000 + (ms >= 2900 ? 41 : 0)
    let state = beanbag.frame(at: t, activity: .idle, reduced: false)!
    return [[sofa.image(state, poses: poses)]]
}
sample("run", "左右跑动", ["向左", "向右"], "左右各八帧，保持当前版本的头饰和脚步。", length: 800, rate: 100) { ms in
    ["running-left", "running-right"].map {
        let run = art.animations[$0]!
        return [run.frames[run.timing.frame(at: (Double(ms)+0.001)/1000)!]]
    }
}
sample("typing", "日夜办公", ["白天", "夜间"], "普通办公的六拍和夜间的十二帧热气。", length: 1640, rate: 100) { ms in
    let pair = working(ms, nil)
    return [[pair[0]], pair]
}
sample("doze", "夜间打盹", ["打盹"], "静息呼吸和点头，十二秒一轮。", length: 12000, rate: 100) { ms in
    [[poses[PetPose.doze(at: Double(ms)/1000, reduced: false)]]]
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
try encoder.encode(timeline).write(to: output, options: .atomic)
