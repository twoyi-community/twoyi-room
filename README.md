# twoyi-room

为 [`twoyi-community/twoyi-app`](https://github.com/twoyi-community/twoyi-app)（twoyi 0.5.4 分支）制作的可复现**精简版 guest rootfs**。

> ## 先说结论：交付的是 Android 8.1.0 精简版，不是 Android 12
>
> twoyi 0.5.4 的宿主 APK 与它的 guest rootfs 是**强绑定**的：预编译的 `libloader.so`、guest 的 `init`、ART/OAT 运行时、sepolicy、HAL（`goldfish`/`twoyi` composer）全部按 **Android 8.1.0（SDK 27）** 构建。
> 直接把 AOSP 12 / GSI 的 rootfs 塞进来，`libloader.so` 无法引导它；这不是替换一个 `rootfs.7z` 就能解决的，需要移植 loader/tracer 并重做 guest init、ART 与 HAL 适配。
>
> 上游 twoyi 0.5.4 发布的唯一 guest ROM 就是 8.1.0；社区活跃分支 [`GreyCodeNetwork/twoyi_disableop`](https://github.com/GreyCodeNetwork/twoyi_disableop) 也只有 8.1 是可用基线，AOSP 11 arm64 仍在开发中且尚未完整启动（截至 2026-09，worklog 记录 SurfaceFlinger/system_server/init 仍崩溃或卡死）。目前公开渠道**不存在**可直接被 twoyi-app 引导的 Android 12 rootfs。
>
> 另外，`RomManager.isAndroid12()` 判断的是**宿主手机**的系统版本（用于兼容处理），并不是 guest 的 Android 版本。
>
> 因此本仓库交付的是经过静态验证的 **Android 8.1.0 精简 rootfs**（两个变体：`slim` / `ultra`），并已打包进本地 `twoyi-app` 的 debug APK。若必须追求 Android 12 guest，只能单独立项做实验性的 loader/AOSP 移植，见文末。

## 变体对比

| 项目 | 官方 twoyi 0.5.4 ROM | **slim（默认，已打包进 APK）** | **ultra** |
| --- | ---: | ---: | ---: |
| Guest 版本 | Android 8.1.0 (SDK 27) | Android 8.1.0 (SDK 27) | Android 8.1.0 (SDK 27) |
| `rootfs.7z` 大小 | 202,007,512 B (192.65 MiB) | 170,986,646 B (163.07 MiB) | 149,064,997 B (142.16 MiB) |
| 压缩后体积变化 | — | **-15.36%** | **-26.21%** |
| 解压后体积 (`du -sm`) | 614 MiB | 558 MiB | 480 MiB |
| 文件数 / 符号链接数 | 1902 文件 / 196 目录 | 1152 / 332 | 1145 / 331 |
| AOSP LatinIME（英文键盘） | 有（默认） | 保留 | 保留 |
| GooglePinyin（中文输入法） | 有 | 移除 | 移除 |
| Android System WebView 61 | 有 | 保留 | 移除 |
| Bluetooth（官方 `build.prop` 已禁用） | 有 | 保留 | 移除 |
| 中/日/韩字体、Emoji、Latin 字体 | 有 | 保留 | 保留 |
| 其他语种 fallback 字体 | 有 | 移除 | 移除 |
| 适用场景 | — | 日常使用，兼容性优先 | 追求最小体积、不需要 WebView |

## 精简内容

### slim（默认）

- `system/app/GooglePinyin`（约 31 MiB）：第二个输入法；保留框架默认的 AOSP `LatinIME`。代价：guest 内没有中文输入法，需要中文输入时请自行在 guest 内安装第三方输入法 APK。
- `system/tts`（约 6 MiB）：Pico TTS 语音数据；该 rootfs 本身并未捆绑 TTS 引擎 APK。
- `system/usr/hyphen-data`（约 1.5 MiB）：断词词典，删除后排版回退为不断词。
- `system/fonts` 下的 136 个非 CJK/Emoji/Symbols/Serif 字体：只保留 37 个核心字体（Roboto 全系、NotoSerif、NotoSansCJK-Regular.ttc、NotoColorEmoji、NotoSansSymbols、DroidSans、DroidSansMono、CutiveMono、DancingScript、ComingSoon、CarroisGothicSC、AndroidClock）。`system/etc/fonts.xml` 未改动；Android 8.1 的 `Typeface` 加载器会跳过缺失的未命名 fallback family，所有命名 family 与 alias 依赖的字体均保留。
- `system/media/audio`：只保留 `system/build.prop` 引用的 `ringtones/Ring_Synth_04.ogg`、`notifications/pixiedust.ogg`、`alarms/Alarm_Classic.ogg`，删除其余铃声/通知音/闹钟音；`audio/ui/` 保留。

### ultra = slim + 以下移除

- `system/app/webview`（约 74 MiB，Android System WebView 61，包名 `com.android.webview`）及 `system/etc/permissions/android.software.webview.xml`。代价：依赖 WebView 的应用不可用，`Settings` 中基于 WebView 的关于/法律页面可能无法显示。
- `system/app/Bluetooth`（约 4 MiB）。官方 `build.prop` 已有 `config.disable_bluetooth=true`。

### 明确未改动（引导/系统关键部分）

`init`、`init.rc`、`init.*.rc`、`default.prop`、`sepolicy`、`*_contexts`、`system/bin`、`system/xbin/su`、`system/lib64`、`system/framework`（含 boot OAT/VDEX/ART 镜像与 `framework-res.apk`）、`system/vendor`（经 `vendor -> system/vendor` 符号链接，含 composer HAL）、`system/etc` 其余配置、`system/priv-app`（Settings、SystemUI、Launcher3、PackageInstaller 等）全部保留。

- 符号链接使用 Linux 版 p7zip（`7z a -snl`）原样保留，例如 `vendor -> system/vendor`、`etc -> system/etc`、`sdcard -> storage/self/primary`、`sbin/ueventd -> ../init`、`system/bin/su -> ../xbin/su`、toybox applets。
- 官方包里的 `system/etc/fs_config_dirs`、`system/etc/fs_config_files` 权限为 `000`；打包脚本仅执行 `chmod u+r` 让非 root 打包用户可读，guest 运行时不依赖这两个文件。
- 已用 `diff` 对比原始解包目录与 slim 解包目录：除 `rom.ini` 和上述删除项外无其他差异。

## rom.ini

```ini
author=twoyi-community
code=20261223000001
version=1.1.0-slim-8.1.0
desc=Twoyi slim rootfs (slim, WebView kept, Android 8.1.0 base)
md5=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
```

- `code=20261223000001` 大于官方 `20220321182552`，已安装官方 ROM 的设备在装上带新 assets 的 APK 后会自动升级替换。
- `author` 不是 `weishu`/`twoyi`，因此可以用应用内“替换 ROM”导入 ultra 版。
- `md5` 与官方一样保留占位符，`RomManager` 不校验它。

## 构建 / 复现

需要在 **Linux 或 WSL** 中运行（Windows 版 7z 解包会丢失符号链接，不能用于制作 rootfs）。依赖：`p7zip-full`（`7z`）、coreutils、findutils。

```bash
sudo apt-get update && sudo apt-get install -y p7zip-full

# 输入：官方 twoyi_0.5.4.apk 里的 assets/rootfs.7z
scripts/build-slim-rom.sh --input /path/to/official/rootfs.7z \
    --variant slim --output dist/rootfs.7z
scripts/build-slim-rom.sh --input /path/to/official/rootfs.7z \
    --variant ultra --output dist/rootfs-ultra.7z

scripts/verify-rom.sh dist/rootfs.7z
scripts/verify-rom.sh dist/rootfs-ultra.7z
```

脚本行为：

1. 用 `7z x` 重新解包官方归档（保证符号链接完整）。
2. 校验关键文件存在后按变体执行删除。
3. 写入新的 `rom.ini`。
4. 校验删除结果、符号链接数量（≥200）。
5. 用 `7z a -t7z -m0=lzma2 -mx=9 -fb=64 -md=32m -snl` 打包顶层目录 `rootfs/`。
6. 输出同名 `.rom.ini`、`.removed.txt` 侧车文件，并执行 `7z t` 与 `rootfs/init`、`rootfs/rom.ini` 存在性检查。

`scripts/verify-rom.sh <rootfs.7z>` 会解包到临时目录并检查：归档完整性、顶层只有 `rootfs/`、关键引导/系统文件存在、精简项确实不存在、关键符号链接方向、可执行位、`rom.ini` 内容、符号链接数量。本次两个变体均输出 `RESULT: OK`。

### 打包进 twoyi-app

```powershell
# 把 dist/rootfs.7z 放到 app/src/main/assets/rootfs.7z
# 把 dist/rootfs.rom.ini 放到 app/src/main/assets/rom.ini
$env:JAVA_HOME='D:\Java\jdk-11'
$env:ANDROID_HOME='D:\Android\AndroidSDK'
$env:ANDROID_SDK_ROOT='D:\Android\AndroidSDK'
$env:ANDROID_NDK_HOME='D:\Android\AndroidSDK\ndk\25.1.8937393'
.\gradlew.bat assembleDebug
```

本地已构建的 APK：

- 路径：`twoyi-app/app/build/outputs/apk/debug/twoyi_0.5.4-12231237-debug.apk`
- 大小：179,359,602 B (171.05 MiB)，比官方 APK 209,364,444 B 小 **14.33%**
- 签名：Android Debug key（v2 签名验证通过），仅适合侧载测试
- APK 内 `assets/rootfs.7z`、`assets/rom.ini` 的 SHA-256 与 `dist/` 产物完全一致，`zipfile.testzip()` 通过

## 使用方式

1. 在 arm64-v8a Android 手机（宿主系统 Android 8.1+）上安装打包好的 APK；首次启动会自动把 assets 解压到应用数据目录的 `rootfs/`。
2. 已装过官方版的设备：直接覆盖安装带 `code=20261223000001` 的 APK，启动时检测到 asset code 更大，会自动重装 rootfs。
3. 想换用 **ultra**：把 `rootfs-ultra.7z` 传到手机 → 应用内 `设置 → 替换 ROM` 选择该文件 → 确认重启（应用会读取归档里的 `rootfs/rom.ini`，author 为 `twoyi-community` 会被接受；随后以 `rootfs_3rd.7z` 方式重装）。
4. 想恢复 slim：重新安装 APK 后执行 `设置 → 恢复出厂设置`，或清除应用数据。

## 验证情况与已知限制

已完成的验证：

- 两个 `rootfs.7z`：`7z t` 通过，`verify-rom.sh` 通过（关键文件、符号链接、权限、`rom.ini`、顶层结构）。
- 符号链接数量：slim 332、ultra 331；关键链接目标逐一比对通过。
- slim/ultra 与原始 rootfs 的差异仅包含预期删除项与 `rom.ini`。
- APK：v2 签名校验通过、zip 完整性通过、assets 哈希与产物一致。

**未完成**：没有在真实 arm64 Android 设备或可用的 arm64 Android 模拟器上实际启动 guest（构建机没有可用设备；社区 AOSP E2E 是 x86_64，无法安装 arm64-only 的 twoyi 宿主 APK）。因此“能启动”目前依据的是官方 8.1 基座未动 + 仅删除可选数据/应用 + 静态校验，而非真机 boot 测试；如遇启动问题请抓取 `logcat`（关键字 `RomManager`、`libloader`、`init`）反馈。

其他限制：

- Guest 仍是 Android 8.1.0（SDK 27）：越来越多新应用要求更高 minSdk，无法安装属于 guest 版本限制，与精简无关。
- 无中文输入法（GooglePinyin 已移除）；可自行在 guest 内安装第三方输入法。
- 阿拉伯语、泰语、天城文等非 CJK 脚本字体已移除，对应文字可能显示为方框；中文、日文、韩文、英文、Emoji 正常。
- 铃声只剩 3 个默认提示音。
- ultra 无 WebView、无 Bluetooth 应用；依赖 WebView 的应用会报错。

## 关于 Android 12

当前仓库**不提供** Android 12 rootfs，因为按现有 twoyi 0.5.4 架构无法直接实现：

1. 宿主 `app/src/main/jniLibs/arm64-v8a/libloader.so` 是预编译二进制，负责以 ptrace/tracer 方式在 guest 内加载并启动 8.1 的 `init`、处理 bionic/ART 兼容；它并不支持任意版本的 AOSP 用户态。
2. Guest rootfs 的 `init`、`sepolicy`、`system/lib64`、`system/framework`（含预编译 boot OAT/VDEX）、HAL 均与 8.1 的 kernel/loader 接口绑定；AOSP 12/GSI 需要对应的 12 版内核接口、linker/ART、HAL 和 SELinux 策略。
3. 公开的持续开发分支 `GreyCodeNetwork/twoyi_disableop` 截至 2026-09 仍停留在“8.1 可用、AOSP 11 arm64 实验性且无法完整启动”的阶段，尚无 Android 12 可用成果。

如果要继续向 Android 12 推进，合理路线是单独 fork 并移植：以 AOSP 12 arm64（或 GSI）为 guest、为 twoyi loader 补齐 tracer/bionic/ART 兼容层、适配 `init.rc`/SELinux/HAL（goldfish 或 twoyi composer）、再反推 rootfs 结构与 `libloader.so` 的交互。这是一个需要持续调试的研发项目，不是本仓库的精简脚本能覆盖的；需要的话可以单独立项做实验分支。

## 校验和

```text
# 官方 twoyi 0.5.4 assets/rootfs.7z (202,007,512 B)
6ddd7424eb897310ee5858f2e392750ec5ad1f5bbef1e30c7d3493142cbf4ff1  official/rootfs.7z

# slim（默认）
d2efc8118884f9432958411bc483a50295e0496edf2a670be373e34f4c2f3ee8  rootfs.7z (170,986,646 B)

# ultra
aee5dc051b92186b8f54c1ad71495268d27ea8c6070d5e0c525689b1e5f7aa26  rootfs-ultra.7z (149,064,997 B)

# 本地构建的 debug APK（assets 为 slim rootfs）
f5af3c71ba70bcb6bf58e032c86d3dcdbab2076240eb5e44b56b5711518f04f0  twoyi_0.5.4-12231237-debug.apk (179,359,602 B)
```

## 许可与来源说明

脚本与文档由 twoyi-community 维护。基础 rootfs 来自官方 twoyi 0.5.4 APK 的 `assets/rootfs.7z`，其原始权利与许可归上游 twoyi 项目及相关组件作者所有；本仓库只提供精简/重打包脚本，请在分发修改后的 rootfs 时遵守原始项目的许可与条款。

---

## English summary

This repo builds a slimmed **Android 8.1.0 (SDK 27)** rootfs for `twoyi-app` 0.5.4 from the official `assets/rootfs.7z`. **Android 12 is not provided**: twoyi 0.5.4's prebuilt `libloader.so`, guest `init`, ART/OAT images, sepolicy and HALs are 8.1-specific, and no public Android 12 rootfs exists that this app can boot (the active `GreyCodeNetwork/twoyi_disableop` fork still only has a working 8.1 guest; its AOSP 11 arm64 work does not boot yet). `RomManager.isAndroid12()` checks the *host* Android version, not the guest.

- **slim** (default, embedded in the debug APK): 202,007,512 B → 170,986,646 B (-15.36%), 614 → 558 MiB unpacked. Removes GooglePinyin, Pico TTS data, hyphenation data, 136 non-CJK/emoji/symbol/serif fonts, and all but three referenced stock sounds. Keeps LatinIME, WebView 61, all binaries/libs/framework/init/HALs.
- **ultra**: 149,064,997 B (-26.21%), 480 MiB unpacked. Adds removal of WebView 61 and Bluetooth (already disabled in `build.prop`).
- Reproducible scripts: `scripts/build-slim-rom.sh`, `scripts/verify-rom.sh` (run on Linux/WSL with `p7zip-full`; Windows 7z drops symlinks).
- Validation: `7z t`, critical-file/symlink/exec-bit/rom.ini checks, diff against original rootfs, zip integrity, v2 signature. **Not boot-tested on a real arm64 Android device** (no such device/emulator available here). See checksums above and GitHub Release assets.
