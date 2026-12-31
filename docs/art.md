# 画稿与动画图集

打开 [previews/index.html](../previews/index.html) 可直接查看工作摸头、休息摸头、翻身和跑动。按空格播放或暂停，左右方向键逐帧移动。选「桌宠尺寸」可在 132 × 143 点下检查线条。保留 `previews/` 与 `resources/` 的相对位置即可离线使用。

## 编辑哪一份

编辑 [assets](../assets) 下的透明逐帧。按下表的尺寸和文件名保存，保留透明通道。切勿直接在 `dist/` 的应用包内换图，构建会重新复制与签名。

| 源帧目录 | 生成位置与排列 |
| --- | --- |
| `actions/{idle,waving,jumping,failed,waiting,review,gaze}`、`office/typing` | `animations/spritesheet.png` 的常规动作和末两行的 16 个转头方向 |
| `running/frames` | `animations/drag-run.png`，第一行向右，第二行向左。同步更新基础图集的第 2、3 行 |
| `petting/standing/frames`、`office/dozing` | `animations/poses.png`，站立摸头和打盹各 6 帧 |
| `petting/working/center` | `animations/work-pats.png`，前五行分别为居中、左 2.5°、左 5°、右 2.5°、右 5°，每列一个手势。第六行来自打字首帧，睁眼向左右各偏头两档 |
| `helpers/01.png` 至 `04.png` | `animations/helpers.png`，第一行左右爪交替敲键，第二行成功和失败 |
| `helpers/{01,03,04}.png` 与 [步态脚本](../scripts/art/helper-trot.cjs) | `animations/helper-trot.png`，三行依次是空嘴、叼绿勾、叼红叉，每行 4 帧 |
| `office/quota/{up,down}.png` | `animations/quota-looks.png`，整张打字帧的仰视和俯视版本。手、键盘和电脑对齐打字首帧 |
| `office/coffee` | `animations/coffee.png`，2 行 × 6 帧，杯子和热气使用透明背景 |
| `office/typing/04.png`、`sofa/leap` | `sofa/leap.png`，首行是停手、合盖中、合盖完成，次行是从电脑前起跳、待机起跳、后仰腾空。落地后依次接 `falling.png` 和 `resting.png` |
| `sofa/frames` | `sofa/sofa.png`，16 个沙发动作，包括白天翻身和夜间入睡共用的 `on-side.png` |
| `petting/{reclining,sleeping}/frames` | `sofa/sofa-pats.png`，8 行 × 5 个头部位置 |

以上生成位置均相对 [resources](../resources)。跑步与工作摸头每格 384 × 416，其余每格 192 × 208。

打包时，[瞳色脚本](../scripts/art/helper-eyes.cjs) 按主代理打字首帧的紫色调整子代理的虹膜。全部 16 帧在缩放完成后统一调色，避免颜色扩散到眼线外。若重画时移动眼睛，请同步更新脚本里的眼睛中心坐标。

## 桌面显示

[DesktopFrames.swift](../src/animation/DesktopFrames.swift) 按普通打字帧的 192 像素宽度和 132 点显示宽度计算像素密度。主代理使用 192 × 208 像素显示在 132 × 143 点内，子代理使用 105 × 113 像素显示在 72 × 78 点内。跑步和工作摸头的高清帧在首次显示时缩小并缓存。子代理的 16 帧在载入时统一缩小。这个处理只作用于桌面显示，调试器仍能读取原始分辨率。

## 动作时序

额度耗尽时以 [打字闭眼帧](../assets/office/typing/04.png) 为合盖起点。合盖的两张图共用头部、领结和外裙轮廓。屏盖绕铰链转动，电脑底座留在原位。两条起跳路径共用同一张人物画稿，只有 `desk.png` 在脚下保留合好的电脑。修改时对照 [额度动画测试](../tests/animation/QuotaMoodTests.swift)，检查底座的两条边、圆角和屏盖标志。调整躺姿衣领和裙摆时，同步检查六张抬脚图和五张仰躺摸头图。

子代理每 100 毫秒移动 12 点并切换一张跑步画稿，四张循环。向右移动时倒放步伐，头部、发饰和纸条的朝向保持不变。近侧后腿的外缘与臀部共用一条连续曲线，腿根和腹线随抬腿收起。子代理从主代理身后走出，交差时停留 0.6 秒。主代理点头或歪头，每 200 毫秒切换一次姿势。修改源帧的脸、发尾或纸条轮廓时也要检查步态脚本中的分层边界。

工作摸头使用四种完整的手部姿势。单轮六拍依次为 `down → near → far → down → press → down`，时长来自 [animations.json](../resources/animations/animations.json) 的 `running`。默认前五拍各 120 毫秒，末拍 220 毫秒。鼠标只改变行，打字时钟选列，热气沿用同一时钟并跨两轮循环。

从 1.6.8 起，[work-tilt.cjs](../scripts/art/work-tilt.cjs) 在打包时用居中源帧生成左右小幅偏头，固定衣领、双手和笔记本的位置。调整角度时保持顺序与 `PetPose.Lean` 一致，并同步修改审查脚本和调试器的标签。

沙发摸头从左到右依次是 `left-2`、`left-1`、`center`、`right-1`、`right-2`。第一、二行是仰躺和侧睡，后六行对应左右脚各三档高度。打包时将对应腿部姿势写入整帧。休息摸头的头部范围由 [PetPat.swift](../src/interaction/PetPat.swift) 管理，翻身和起身的顺序由 [Beanbag.swift](../src/animation/Beanbag.swift) 管理。

## 独立动画调试器

在工程根目录运行 `./tools/animation-debugger/build.sh`，打开 `dist/NyaCompanion动画调试器.app`。调试器读取构建时复制的图集，使用模拟手势和额度，不读取真实会话。更新工程图集后重新构建调试器。

- 空格暂停或继续，左右方向键逐帧移动。缩略图下方依次显示帧号和持续毫秒数。
- 在摸头场景中点头部两侧，或选择来回轻划。选择工作摸头时可切换白天和夜间。
- 用 ⌘O 载入包含 `站姿` 或 `侧睡` 编号 PNG 的文件夹。左侧是应用图集，右侧是手修稿。保存手修稿后按 ⌘R 刷新。缺帧时会注明沿用图集。
- “周额度用尽”模拟五小时已用 40%、周额度已用 100% 的情况。白天翻身会跳过大部分静候时间。

侧睡静止帧为 [asleep.png](../assets/sofa/frames/asleep.png)，摸头动作的五张图在 [sleeping/frames](../assets/petting/sleeping/frames)。

## 校验、打包和预览

下列命令在工程根目录执行。素材工具用 Node.js 和 sharp，本机已用 Node.js 24 验证。首次使用时可执行 `npm --prefix scripts install` 安装依赖。

```sh
npm --prefix scripts run check
npm --prefix scripts run pack
./test.sh
./build.sh
./scripts/review.sh
```

`check` 只读比对每格 RGBA。若有意修改了源帧，先执行 `pack`，再执行 `check`。打包时相同的图集保持原样。修改动画逻辑或时长后，重新运行 `./scripts/review.sh`。

审查脚本调用 Swift 的手势判断、动作时钟与选帧逻辑，手势按桌宠的每秒 30 帧采样，固定姿势的六拍对照按原帧时长展示。脚本合并相同的连续画面，生成 `previews/timeline.js` 和 `previews/petting/` 下的 GIF 与对照图。播放器直接读取工程里的图集。可用 `./scripts/review.sh dist/NyaCompanion.app/Contents/Resources` 核对安装包的选帧与导出效果。白天翻身预览跳过大部分静候时间，实际程序仍保留 30～60 秒仰躺与 20～40 秒侧睡。
