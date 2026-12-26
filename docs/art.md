# 画稿与动画图集

打开 [previews/index.html](../previews/index.html) 可直接查看工作摸头、休息摸头、翻身和跑动。按空格播放或暂停，左右方向键逐帧移动。选「桌宠尺寸」可在 132 × 143 点下检查线条。保留 `previews/` 与 `resources/` 的相对位置即可离线使用。

## 编辑哪一份

编辑 [assets](../assets) 下的透明逐帧。按下表的尺寸和文件名保存，保留透明通道。切勿直接在 `dist/` 的应用包内换图，构建会重新复制与签名。

| 源帧目录 | 生成位置与排列 |
| --- | --- |
| `actions/{idle,waving,jumping,failed,waiting,review,gaze}`、`office/typing` | `animations/spritesheet.png` 的常规动作和末两行的 16 个转头方向 |
| `running/frames` | `animations/drag-run.png`，第一行向右，第二行向左。同步更新基础图集的第 2、3 行 |
| `petting/standing/frames`、`office/dozing` | `animations/poses.png`，站立摸头和打盹各 6 帧 |
| `petting/working/center` | `animations/work-pats.png`，五行分别为居中、左 2.5°、左 5°、右 2.5°、右 5°，每列一个手势 |
| `office/coffee` | `animations/coffee.png`，2 行 × 6 帧，杯子和热气使用透明背景 |
| `sofa/frames` | `sofa/sofa.png`，16 个沙发动作，包括白天翻身和夜间入睡共用的 `on-side.png` |
| `petting/{reclining,sleeping}/frames` | `sofa/sofa-pats.png`，8 行 × 5 个头部位置 |

以上生成位置均相对 [resources](../resources)。跑步与工作摸头每格 384 × 416，其余每格 192 × 208。

## 动作时序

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
