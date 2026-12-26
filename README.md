# Doxie

移动鼠标，黑棕腊肠犬 Biscuit 就会追着网球走、小跑或奔跑。停下来，它会追上球、坐下歇一会儿。单击左键或右键，它会伸出前爪拍球，落爪时发出一声轻响。快速奔跑时，它还会兴奋地叫一声。

Doxie 常驻 Windows 系统托盘或 macOS 菜单栏。Windows 版在系统指针旁显示网球，点击位置仍由系统指针决定。macOS 版用网球中心标记点击位置。两端均支持实时渲染的 3D 腊肠犬。

**[下载 Windows x64 版](https://github.com/ThreeArisesAll/doxie/releases/download/v1.3.0/Doxie-v1.3.0-windows-x64.zip)** · **[下载 macOS Apple Silicon 版](https://github.com/ThreeArisesAll/doxie/releases/download/v1.2.0/Doxie-v1.2.0-macOS-arm64.zip)** · [所有版本与校验文件](https://github.com/ThreeArisesAll/doxie/releases) · [Windows 构建](#windows-编译与打包) · [macOS 构建](#编译) · [查看三维模型](#三维检查器)

![Biscuit 的 Metal 着色、三角网格、骨骼、多个视角与前爪拍击动作](Docs/Doxie-3D.png)

## 切换菜单语言

菜单默认使用英文，包括从旧版本升级时。点击系统托盘或菜单栏的小狗图标，选择 **Language → 简体中文**。想切回英文时，选择 **语言 → English**。选择后立即生效，重启后仍会保留。切换语言不会改变系统语言、暂停状态、尺寸、跟随速度、音效或登录项。

The menu defaults to English. Select **Language → 简体中文** for Simplified Chinese or **语言 → English** to switch back. Doxie remembers your choice.

## 安装与日常使用

### Windows 10 / 11 x64

完整解压 `Doxie-v1.3.0-windows-x64.zip`，保留 `Doxie` 文件夹内的 `Resources` 和 `Characters`，双击 `doxie.exe`。从系统托盘的小狗图标选择 **Character** 切换角色。更新前请先退出旧版。程序未进行 Windows 代码签名。

[Windows 发布说明与校验文件](https://github.com/ThreeArisesAll/doxie/releases/tag/v1.3.0) · [Windows 编译与打包](#windows-编译与打包)

### macOS

1. 下载并解压 Release 中的 `Doxie-v1.2.0-macOS-arm64.zip`。如已运行旧版本，先从菜单栏退出。
2. 将 `Doxie.app` 拖入「应用程序」，双击打开。
3. 点击菜单栏的小狗图标来调整设置或恢复原生指针。

预编译包适用于 Apple 芯片，最低部署目标为 macOS 14。实机测试环境为 macOS 27.3.1、Apple M1 Pro、内置 2× Retina 屏。应用采用 ad hoc 签名，未经过 Apple 公证。如果 Gatekeeper 阻止打开，可按下文在自己的 Mac 上构建。

| English | 简体中文 | 行为 |
| --- | --- | --- |
| Pause and Restore System Pointer | 暂停并恢复系统指针 | 立即移走小狗和网球，恢复原生指针。暂停状态会保存。 |
| Enable Doxie | 启用动态光标 | 从暂停恢复追球。 |
| Dog Size | 小狗尺寸 | 小、标准、大、特大。标准档侧向行走的可见长度约 110 pt，随姿势变化。 |
| Ball Size | 网球直径 | 10、13、17 pt，默认 13 pt。工字光标内的球会缩小。 |
| Follow Speed | 跟随速度 | 悠闲、自然、敏捷。只调节小狗的追逐响应。 |
| Paw Tap Sounds | 拍击音效 | 默认开启。左、右前爪各有一种轻拍声，随爪子落地触发。 |
| Bark Sounds | 犬吠音效 | 默认开启。快速冲刺时短叫一声，持续快跑不会反复叫，两次犬吠至少相隔 4 秒。 |
| Language | 语言 | 在 English 和简体中文之间切换，勾选项表示当前语言。 |
| Launch at Login | 登录时启动 | 默认关闭。系统要求确认时，在「系统设置 → 通用 → 登录项与扩展」中允许 Doxie。关闭此菜单项可取消。 |
| Quit Doxie | 退出 Doxie | 释放指针并停止后台进程。 |

如果菜单栏空间不足，在「应用程序」重新打开正在运行的 Doxie，可调出菜单。遇到界面异常也可以在「活动监视器」中搜索 Doxie 并结束该进程。日常使用不要求开启辅助功能、输入监控或屏幕录制权限。应用不访问网络，不监听全局键盘，不拦截或重发鼠标事件，也不改动系统指针偏好。Release 不启用坐标日志。

两个音效开关互相独立，退出后会保留设置。暂停动态光标会停止播放。声音使用 Mac 当前的输出设备和系统音量，应用不需要麦克风权限。

## 指针和兼容性

- 默认箭头位置显示网球。链接会多一个小箭头，水平和竖直文本光标保留工字形。窗口缩放、十字线、抓手等未知或需要精确信号的形状会交还给原应用。小狗在文本停留和拖动期间淡出一部分，原生弹出菜单能盖在小狗上方。
- 热点从 `NSEvent.mouseLocation` 直接读取，不经过运动滤波。网球用单独的 32 pt 图层显示，保留分数点坐标。实际点击由 macOS 交给原来的窗口。屏幕合成和刷新仍有时间开销，高速移动时不能保证每个显示帧都和硬件在同一瞬间采样。
- macOS 对后台应用修改系统光标有约束。[Apple 关于隐藏光标的说明](https://developer.apple.com/documentation/coregraphics/cgdisplayhidecursor%28_%3A%29)提到通常需要前台应用。在测试设备上，后台调用会出现接口返回成功、箭头仍可见的情况。默认构建在当前进程的窗口服务连接上尝试开启未公开的 `SetsCursorInBackground` 属性，再成对调用 `CGDisplayHideCursor` 和 `CGDisplayShowCursor`。可见性检查还使用已弃用的 `CGCursorIsVisible`。指针样式识别使用已弃用的 [NSCursor.currentSystem](https://developer.apple.com/documentation/appkit/nscursor/currentsystem)。这些接口未来可能变化，不能承诺以后所有系统版本或 Mac App Store 审核兼容。
- 如果接口不可用、无法隐藏箭头或指针类型无法识别，保留系统指针，让小狗继续跟随。调度中心可能强制显示系统箭头。锁屏、切换用户、睡眠和屏保期间会尝试暂停。解锁、唤醒和切换空间后重新同步。登录界面、安全桌面、专用游戏光标、远程桌面及受保护的视频界面不保证覆盖。
- 每块显示器分别使用自身的全局边界和 `backingScaleFactor`。接缝附近两块屏幕分别裁切同一个姿态。实际只接入了一块屏幕，多屏数据来自坐标与投影测试。

## 三维检查器

在终端运行下面这条命令，打开同一应用内的独立检查窗口。它和正常模式使用相同的网格、骨骼求解器和 Metal 着色器。检查时可先在菜单栏暂停小狗，避免它跟着指针进入检查区域。

```bash
open -n /Applications/Doxie.app --args --studio
```

| 操作 | 作用 |
| --- | --- |
| 拖动、滚轮 | 水平环绕、改变俯仰、缩放 |
| W、B、C | 分别切换线框、骨骼、白色几何轮廓 |
| 1–9 | 站立、行走、小跑、奔跑、转向、刹停、坐下、左拍、右拍 |
| 空格、左右方向键 | 播放或暂停、逐帧查看 |
| R、Esc | 开关自动环绕、关闭检查窗口 |

也可以在 Blender 打开 [Art/Biscuit.blend](Art/Biscuit.blend)，选中 `Biscuit` 骨架，打开骨骼叠加显示与「始终在前」，在动作编辑器切换动作。选中连续身体网格后，可以进入编辑模式或权重绘制模式。Blender 工程保留细分前的控制网格、顶点组、骨骼、颜色和烘焙动作。最终三渲二明暗和白色轮廓由应用中的 [Coat.metal](Resources/Coat.metal) 生成。

## 编译

需要 Xcode Command Line Tools 和 macOS SDK，已使用 Apple Swift 6.4.4 验证。脚本使用 Swift 5 语言模式。仓库包含可直接使用的模型数据，编译应用无需安装 Blender 或第三方库。Metal 会在初始化设备时编译着色器。

在终端执行以下命令。启动前请退出已在运行的 Doxie，应用会阻止重复启动。

```bash
git clone https://github.com/ThreeArisesAll/doxie.git
cd doxie
bash build.sh
codesign --verify --deep --strict build/Doxie.app
open build/Doxie.app
```

构建脚本使用当前 Mac 的 CPU 架构，默认输出到 `build/Doxie.app`。可以传入另一个输出目录。自有签名证书可通过 `SIGN_IDENTITY` 指定。

公开接口兼容版不加载后台光标连接属性和旧的可见性查询，效果是系统指针加跟随的小狗。它保留同一套动画和菜单。

```bash
PUBLIC_SYSTEM_ONLY=1 bash build.sh build/Public
```

## 从工程再生成模型与动作

使用 Blender 5.3.1 验证。脚本以后台、出厂配置启动，默认写入独立的 `build/Regenerated`，保留仓库中的原件。若 Blender 在别处，可用 `BLENDER_BIN` 指定可执行文件。

```bash
bash Art/rebuild.sh
cmp Resources/Doxie.mesh build/Regenerated/Resources/Doxie.mesh
cmp Resources/Doxie.json build/Regenerated/Resources/Doxie.json
```

[Art/doxie.py](Art/doxie.py) 生成控制笼、四肢连接拓扑、脸部细节、材料、骨架、权重及运行时网格。[Tools/main.swift](Tools/main.swift) 用同一套 Swift 关节变换导出动作和真实渲染图。脚本二次启动 Blender 完成烘焙，再逐帧检查所有矩阵。手工编辑 Blender 工程时，需另外保存自己的版本。普通构建读取 `Resources`，不会自动把手工改过的 `.blend` 转回模型。修改生成参数后，将新生成的 `Doxie.mesh`、`Doxie.json`、`Doxie.icns` 一起换入 `Resources`，再编译应用。

## 实现与测试

- [Sources/Chase.swift](Sources/Chase.swift) 用屏幕点坐标和 29° 斜俯视地面转换，整合速度、加速度、距离、转向和迟滞。追逐目标与真实鼠标分开。连续点击时会压缩抬爪动作，在爪子落地后衔接下一次拍击。极密集的输入会合并动画，底层鼠标事件不变。
- [Sources/SoundEffects.swift](Sources/SoundEffects.swift) 使用 AVAudioPlayer 在独立队列上播放[四段本地音效](Resources/Sounds)。拍击与爪尖接触特效共用触发时刻。犬吠同时参考奔跑步态、小狗实际速度与鼠标移动速度，减速后再冲刺才会重新触发。两组声音由 Sound 生成，经剪辑、淡入淡出和音量调整后保存为 48 kHz 单声道 WAV。
- [Sources/Skeleton.swift](Sources/Skeleton.swift) 处理分节脊柱、四足逆运动学、着地锁定、尾巴、耳朵、表情、抬爪与回弹。骨架有 40 根骨骼，每个顶点最多 4 个归一化影响。检查器和桌面渲染共用相同网格。
- [Sources/Renderer.swift](Sources/Renderer.swift) 在 GPU 上执行蒙皮、深度遮挡、分层光照和多重采样。轮廓来自已通过深度测试的几何覆盖率。标准尺寸只渲染 158 × 158 pt 的区域。外层透明窗口为图层移动留出余量，避免持续移动整个窗口和全屏重绘。
- [Sources/Cursor.swift](Sources/Cursor.swift) 和 [Sources/Application.swift](Sources/Application.swift) 处理光标所有权、非激活窗口、全局与本地鼠标监听、显示刷新和睡眠恢复。形状识别在独立队列运行，同时最多一个未完成请求。位置更新不等待形状识别。

```bash
bash test.sh
bash Tests/metal.sh 120
bash Tests/overlay.sh 75
```

第一组检查网格、权重、步态、接地、连续转向、急转、连击、屏幕边缘与混合缩放投影，也会校验音频文件、落爪时序和犬吠冷却。第二组离屏提交 Metal 帧并等待完成。第三组用近乎透明的实际 AppKit 窗口和图层施加位置更新负载，不移动真实鼠标。

菜单回归测试会短暂打开菜单并测试默认英文、中英文切换、暂停时的状态保留、尺寸、速度和两组音效开关。运行前请退出菜单栏实例，把指针停在普通箭头区域。脚本使用独立测试程序，结束时恢复测试偏好。

```bash
bash Tests/menu.sh
```

独立的桌面验收程序位于 [Tests/Desktop/main.swift](Tests/Desktop/main.swift)，不进入交付应用。它显示一份临时文稿，验证底层的 AppKit 鼠标事件。仅手动运行下列测试时，才会在文稿内控制鼠标约 27 秒。测试需要启动它的终端有辅助功能权限。可按 Esc 停止。若要验证全屏，在命令末尾加 `--full`。录制实机视频的工具需要屏幕录制权限，Doxie 本身不需要。

```bash
mkdir -p build
xcrun swiftc -O Tests/Desktop/main.swift -o build/NoteProbe
build/NoteProbe --exercise
```

诊断构建可用 `DIAGNOSTICS=1 bash build.sh build/Diagnostics` 生成。只有给诊断构建显式传入 `--trace` 与新文件路径才会写入测试坐标和帧时序。请仅在受控测试中开启。

## 卸载

先取消菜单栏中的 Launch at Login（登录时启动），再选择 Quit Doxie（退出 Doxie）。从「应用程序」把 Doxie 移到废纸篓。无需重置鼠标、停用系统保护或卸载驱动。若也要删除语言、尺寸、速度、音效和暂停偏好，可在应用退出后执行下面的可选命令。

```bash
defaults delete studio.biscuit.Doxie
```

---

## Windows 版（原生 Rust + Win32 + Direct3D 11 + DirectComposition）

Windows 客户端位于 [`Windows/`](Windows/)。Biscuit 使用 29° 斜俯视摄像机、40 根骨骼和四足逆运动学。角色扩展包的结构见 [`Characters/SCHEMA.md`](Characters/SCHEMA.md)。

![Doxie Windows Direct3D 11 实时着色、三角网格、多视角、拍击特效与坐姿](Docs/Doxie-Windows.png)

### Windows 核心特性

- **双渲染后端 + 统一贴纸轮廓**：`mesh3d`（直接加载上游 `Resources/Doxie.mesh` 与 `Doxie.json`，并原生支持 28 骨 `biped_chibi` 3D 动漫骨架）与 `anime2d`（高清 2.5D 多视角透明图集）共用 `Windows/shaders/coat.hlsl` 的白色贴纸外描边与 5 射线拍击特效。
- **置顶穿透叠层**。Windows 版在输入、拖拽、打开托盘菜单时保持角色原色和完整不透明度，保留轮廓抗锯齿。移动不改变窗口层级，切角色复用原有窗口。暂停、锁屏、休眠或独占全屏时让位。
- **原生指针**。道具在指针旁的独立穿透层绘制。程序只注册鼠标 RAWINPUT，保留系统箭头、手型和文本光标。退出或强杀时道具随进程销毁。旧版恢复命令 `--restore-cursors` 和 `--cursor-guard` 仍可显式调用。
- **完整中英文托盘菜单与内置 `--studio` 检查器**：默认英文并支持实时切换简体中文，配置保存在 `%APPDATA%\Doxie\settings.json`，支持热加载 `Characters/*/character.json` 扩展角色包。

桌面回归使用两组独立观测。当前桌面只读采样前台窗口、焦点和插入符归属，检查置顶、点击穿透、系统指针及正常退出和强杀。另一组在未切入的私有桌面创建 Win32 Edit，向控件发送字符，用线程局部键盘状态模拟右 Alt 长按，回放拖拽、切角色、候选窗层级和托盘菜单。私有桌面没有系统前台窗口。该测试不操作物理键鼠，也不验证第三方输入法实际唤醒。旧的 `smoke.ps1` 会注入鼠标事件，仅适用于专用测试机。

### Windows 编译与打包

需要 Rust 工具链（`x86_64-pc-windows-msvc`）与 Visual Studio Build Tools：

```powershell
# 运行全部单元测试（含上游物理、骨骼、多屏投影、音频与 D3D11 离屏渲染回归）
cargo test --manifest-path Windows/Cargo.toml

# 构建 Release 便携包与 SHA-256 校验文件（输出至 Windows/build/windows/）
$env:CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS = '-C target-feature=+crt-static'
pwsh -File Windows/build.ps1

# 关闭已运行的 Doxie，保持普通应用前台稳定。需要 Python 3.10+ 和 pywin32
pwsh -File Windows/verify_core.ps1

# 启动 3D / 动漫角色检查器
Windows\build\windows\Doxie\doxie.exe --studio

# 仅保留系统指针的安全跟随模式
Windows\build\windows\Doxie\doxie.exe --public-system-only
```

### 动漫角色扩展包（打工猫 + 大模型 9 位全员 · Windows & macOS 双端 2.5D 专属动作版）

在原版 3D 黑棕腊肠犬 `Biscuit` 之外，[`Characters/`](Characters/) 提供 **10 位原创 2.8 头身 2.5D 动漫角色**（共 11 位可选角色），**Windows（Direct3D 11）与 macOS（Metal）双端原生热切换**。每位角色均拥有量身定制的 12 帧专属动作、差异化物理节奏参数（`performance`）、前景精准落点点击特效（`contact_uv` + 8 种矢量原语）、**独立专属指针道具**与 **50 条物理材质拟音 WAV**，并在高速狂甩或连续猛点鼠标时触发各自专属「过载宕机」喜剧彩蛋：

![Doxie 11 位全角色实机渲染阵容](Docs/Anime-Roster.png)

| 系列分组 | 角色 | 角色目录 | 专属指针道具 | 专属点击特效与标志动作 |
| :--- | :--- | :--- | :--- | :--- |
| **原版** | Biscuit（黑棕腊肠犬 · 3D） | 内置 `Resources/` | 网球 | 经典 5 射线 · 40 骨四足追球 |
| **打工猫** | 打工猫 · 极丧侠（S1 动漫版） | `Characters/workercat/` | 蓝绳空白工牌 | 深蓝 5 射线 · 死鱼眼跑酷 / 超低滑铲 / 砸桌 |
| **大模型系列** | 大肥鱼（DeepSeek） | `Characters/dafeiyu/` | 竹叶三角饭团 | 冰青扁水环 · 水滑 / 尾鳍水刹 / 鲸尾拍水 |
| **大模型系列** | 豆姐（Doubao） | `Characters/doubao/` | 红蒸笼热白包子 | 绛红射线 · 宽袖兜刹 / 捧吹热包子 / 马步掌击 |
| **大模型系列** | Claude / Fable | `Characters/claude/` | 橙结青玉葫芦 | 橙金刀弧 · 顶鞘截击 / 居合拔刀 / 空葫芦冒烟 |
| **大模型系列** | 千问（Qwen） | `Characters/qwen/` | 展开金边深蓝铁扇 | 金色三扇弧 · 开扇兜风刹 / 开合扇击 / 卡扇 |
| **大模型系列** | GPT（白龙娘） | `Characters/gpt/` | 金色六角护盾 | 暖金六角盾 · 龙翼滑翔 / 叠盾 / 金盾自困 |
| **大模型系列** | Gemini（星猫娘） | `Characters/gemini/` | 紫芯碳晶凹边四角镖 | 蓝紫四尖碎星 · 猫扑低跳 / 响指召星 / 掷镖 |
| **大模型系列** | Grok（夜蝠） | `Characters/grok/` | 暗红西洋细剑圆护手 | 暗红直刺光锋 · 击剑步 / 纸鸢佯攻 / 细剑直刺 |
| **大模型系列** | Kimi（望月玉兔） | `Characters/kimi/` | 月牙棱镜卷扣 | 靛青月弧 · 分节竹简长卷冲刺 / 抽卷 / 缠茧弹耳 |
| **大模型系列** | 智谱 GLM（阔耳狐） | `Characters/glm/` | 黑鞘金纹弯刀 | 暗金刀弧 · 低掠狐步 / 推鞘露刃 / 落眼罩打盹 |

- 2.5D 动漫切片打包、物理拟音合成与校验链路见 [`Tools/anime_pipeline/README.md`](Tools/anime_pipeline/README.md)。
