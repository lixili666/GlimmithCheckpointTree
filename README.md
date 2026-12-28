# CheckpointTree — 存档树 Mod for The Artisan of Glimmith

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Release](https://img.shields.io/badge/release-v1.2.0-blue.svg)](https://github.com/lixili666/GlimmithCheckpointTree/releases/latest)

一个面向 **分类讨论 / 分支推演** 的本地 UE4SS Mod：在谜题右下角、难度显示正上方提供三个独立的羊皮纸风格按钮，为每个关卡维护一棵可分支、可持久化、可撤销的存档树。

![界面预览](docs/preview-1.2.png)

> 非官方粉丝 Mod，与 Lunarch Studios 或《The Artisan of Glimmith》开发团队无关联。请先备份游戏存档。

> **推荐使用一键安装器**：下载 Release 中的 `CheckpointTree-1.2.0-Setup.exe`，双击后点击“一键安装”。安装器已内置 UE4SS 4.0.0，会自动查找游戏目录、备份存档、安装/更新 Mod 并合并 `mods.txt`；已有其他 Mod 与存档树会保留。

## 功能

- **三个独立竖排按钮**：`保存存档点`、`回到上一个存档点`、`显示存档树`。
  - 采用关卡内原生按钮材质（`M_UI_Button`）与 `UI_FancyFonts` 字体，和游戏内的撤消/重新开始按钮同一美术风格。
  - 三个按钮各自独立、不共用背景板，竖直排列在右下角难度控件正上方，并按难度控件实际尺寸动态居中。
- **每关一棵存档树**：
  - 每个谜题、每个战役存档槽都有独立的存档树文件。
  - 每次保存都会把新节点挂到“当前存档点”下面，可形成多个分支。
  - **直接点击存档点那一行**即可回到该节点并设为当前存档点；每行右侧只保留 `删除` 按钮，点击行文字/行区域不会误触发删除，点击删除也不会误触发行回档。
  - 删除父节点会**级联删除整棵子树**；一次撤销可恢复整棵被删子树、原有父子关系及当前指针。
  - 界面编号按树从上到下从 `1` 连续编排，新增、删除、撤销后自动重排，没有跳号。
  - 节点较多时分页显示（每页最多 10 行，含起点行）。
- **“回到上一个存档点”**：
  - 如果当前棋盘已经离开当前存档点，则先回到当前存档点本身；
  - 如果当前棋盘正好停在当前存档点，则沿当前路径回到它的父存档点；
  - 当前路径上没有更早的存档点时给出提示。
- **与游戏撤销键联动**：
  - 使用游戏原本的撤销键（键盘 `Z`、Undo 按钮、绑定到撤销的鼠标侧键）即可撤销保存、删除和“回到存档点”。
  - 存档操作与棋盘操作按时间顺序交错：先撤销之后做出的棋盘操作，再撤销更早的存档操作。
  - 存档操作不支持重做（Redo）；棋盘操作仍由游戏自身负责重做。
- **持久化**：每次保存、回档、删除、撤销后立即写入磁盘，退出重进/重启电脑后保留。
- **界面反馈**：悬停行有暖色高亮，操作结果以同样的羊皮纸提示条显示在面板上方。

## 环境要求

- Windows 10/11 x64
- Steam 版《The Artisan of Glimmith》
- 已在游戏构建 **`27636403`**（2026-12-24，含 Lunar Lights 扩展）上测试
- 一键安装器已内置 [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) **4.0.0**；如果手动安装 Mod，需要自行先安装 UE4SS 4.0.0

> 其他游戏版本可能可以运行，但 Mod 启动时会校验所依赖的游戏函数签名；若签名不匹配会禁用原生功能并写入日志，而不是盲写内存。

## 安装（推荐：一键安装器）

1. 退出游戏（建议顺手备份 `%LOCALAPPDATA%\Geri\Saved\SaveGames`）。
2. 从 [Releases](https://github.com/lixili666/GlimmithCheckpointTree/releases/latest) 下载 **`CheckpointTree-1.2.0-Setup.exe`**（也可同时下载 `.sha256` 校验）。
3. 双击 `CheckpointTree-1.2.0-Setup.exe`。这是未签名的开源安装器，Windows 可能显示“Windows 已保护你的电脑 / 未知发布者”，点击 **更多信息 → 仍要运行**。
4. 安装器会自动查找 Steam 游戏目录：
   - 找到后直接点击 **一键安装**；找不到时点击 **浏览...**，选择包含 `Geri.exe` 的游戏文件夹。
   - 若游戏正在运行，请先退出游戏再点安装。
5. 安装器会：
   - 备份游戏存档到 `%LOCALAPPDATA%\Geri\Saved\SaveGames-CheckpointTree-backup-<时间>`；
   - 全新环境安装内置 UE4SS 4.0.0（`dwmapi.dll` 与 `ue4ss\` 到 `Geri\Binaries\Win64`）；
   - 已有 UE4SS 时默认保留现有核心、设置与其他 Mod；
   - 安装/更新 `ue4ss\Mods\CheckpointTree`，保留已有 `trees\` 存档树；
   - 备份并合并 `ue4ss\Mods\mods.txt`，确保包含 `CheckpointTree : 1`。
6. 看到“安装完成”后点确定/退出，从 Steam 正常启动游戏，进入任意谜题即可看到三个按钮。

高级选项：如果现有 UE4SS 损坏、版本过旧，或检测到 `dwmapi.dll` 与其他加载器冲突，可勾选 **强制覆盖/修复 UE4SS 核心文件**。安装器会先把原核心备份到 `%LOCALAPPDATA%\Geri\Saved\CheckpointTreeBackups\UE4SS-core-<时间>`，再替换为内置 4.0.0；其他 Mod 与存档树不会被删除。

### 一键卸载

- 安装器界面上有 **一键卸载** 按钮；勾选确认后即可自动卸载。
- 卸载前会先把 `CheckpointTree\trees` 中的存档树备份到 `%LOCALAPPDATA%\Geri\Saved\CheckpointTreeTrees-backup-<时间>`。
- 自动移除 `ue4ss\Mods\CheckpointTree` 并从 `mods.txt` 删除 `CheckpointTree : 1`（原 `mods.txt` 会先备份），不会改动游戏存档。
- 如果是本安装器在干净环境中全新安装的 UE4SS，且没有检测到其他 Mod/配置，会连同 `ue4ss\` 与 `dwmapi.dll` 一起清理，游戏目录恢复干净。
- 如果检测到其他 UE4SS Mod，或 UE4SS 不是由本安装器全新安装的，则只移除 CheckpointTree，保留现有 UE4SS、设置与其他 Mod。

安装日志位于 `%LOCALAPPDATA%\Geri\Saved\CheckpointTreeInstaller.log`（若该目录存在）。安装器源码与构建方法见 [`installer/`](installer/README.md)。

## 手动安装（Advanced）

1. 退出游戏，先备份 `%LOCALAPPDATA%\Geri\Saved\SaveGames`。
2. 确认 UE4SS 4.0.0 已安装到游戏的 `Geri\Binaries\Win64\`（该目录应包含 `dwmapi.dll` 与 `ue4ss\`）。具体安装方式见 UE4SS 官方文档。
3. 从 [Releases](https://github.com/lixili666/GlimmithCheckpointTree/releases/latest) 下载 `CheckpointTree-1.2.zip` 并解压。
4. 把压缩包里的 `CheckpointTree` 文件夹放进：
   ```
   <游戏目录>\Geri\Binaries\Win64\ue4ss\Mods\CheckpointTree\
   ```
   最终目录结构应包含 `Scripts\main.lua`、`Scripts\cp_native.dll`、`trees\`、`bridge\`。
5. 在 `<游戏目录>\Geri\Binaries\Win64\ue4ss\Mods\mods.txt` 中加入一行（已有其他 Mod 时保留原内容）：
   ```
   CheckpointTree : 1
   ```
6. 从 Steam 正常启动游戏，进入任意谜题即可看到三个按钮。

`trees\` 与 `bridge\` 目录如果缺失，Mod 首次加载时会自动创建。

## 使用

### 三个按钮

| 按钮 | 行为 |
| --- | --- |
| 保存存档点 | 把当前棋盘保存为新节点，父节点为按下前的当前存档点；没有当前存档点时挂在“起点”下。 |
| 回到上一个存档点 | 当前棋盘已离开当前存档点 → 回到当前存档点；棋盘正好停在当前存档点 → 回到路径上的父存档点；没有更早存档点时提示。 |
| 显示存档树 | 打开/关闭存档树面板。面板在按钮组正上方、右边缘对齐，不遮挡按钮和难度控件。 |

### 存档树面板

- 点击某个存档点所在的行（文字或左侧空白区域）即可回到该局面，并把该节点设为当前存档点。
- 每行右侧的 `删除` 会删除该节点及其全部子孙节点。若当前指针在被删子树内，会回到被删节点的父节点。
- `起点（本关初始）` 是只读虚拟根节点，不是存档点，不能删除。
- 当前存档点行有暖色高亮和 `●` 标记。

### 撤销

- 用游戏原本的撤销键（键盘 `Z` / Undo 按钮 / 绑定到撤销的鼠标侧键）。
- 保存、删除、点行回档都会进入撤销序列，并与棋盘操作按实际深度交错。
- 撤销“删除”会恢复整棵被删子树；撤销“回到存档点”会恢复回档前的棋盘与当前指针。
- 存档树操作的撤销记录只在本次游戏进程内有效，重启游戏后清空（与游戏自身 Undo 栈一致）；存档树本身会保留。

## 存档点包含什么

每个存档点只保存以下棋盘状态：

- 水平/垂直边框状态
- 格子颜色
- 区域/连通块 ID

**不包含**：笔记/手绘、游戏撤销历史。Mod 不读取、不保存、也不主动修改笔记图层；回到存档点只恢复棋盘局面，笔记仍按游戏原有逻辑处理（退出谜题时游戏会清空笔记）。回档使用游戏原生 setter，并在恢复期间把变更重定向到 redo 栈后清空，因此实测棋盘 Undo 深度不变，已有 Undo 历史保持可用。

恢复局面不会改变谜题的“已解决”记录或成就。

## 数据存放位置

- 存档树：`<游戏目录>\Geri\Binaries\Win64\ue4ss\Mods\CheckpointTree\trees\`
- 文件命名：`CheckpointTree-<战役存档槽>-<谜题哈希>.ct`
- 不写入游戏 `.sav`。备份或迁移进度时，除游戏存档外请一并复制 `trees\`。
- 删除某一关的 `.ct` 文件即可重置该关的存档树。

## 卸载

退出游戏，删除 `ue4ss\Mods\CheckpointTree` 文件夹，并从 `ue4ss\Mods\mods.txt` 中移除 `CheckpointTree : 1`。如需保留存档树，先备份 `trees\`。

## 已知边界

- 笔记/手绘不随存档点保存或恢复，也没有做带手绘笔记的专项实机验证。
- 存档点操作（保存/删除/点行回档）不支持重做。
- 仅测试 Windows Steam 版；Linux/Proton、其他商店版本未验证。
- 游戏更新可能改变内部函数地址。Mod 会校验签名，不匹配时不会尝试写入内存，需要更新后才能使用。
- 社区谜题、DLC 谜题按同一套谜题 ID/尺寸机制隔离；已在基础战役多个关卡上验证独立存档树。

## 从源码构建

`CheckpointTree/Scripts/cp_native.dll` 由 `native/cp_native.cpp` 构建，Lua 部分通过 `package.loadlib(..., "cp_run")` 在游戏线程调用该 DLL，不链接 UE4SS C++ SDK。

需要 Visual Studio（MSVC x64）与 Windows SDK。在 **x64 Native Tools Command Prompt** 中进入 `native\`：

```bat
cl /nologo /LD /MD /O2 /std:c++20 /EHsc /utf-8 cp_native.cpp /Fe:cp_native.dll
```

把生成的 `cp_native.dll` 放到 `CheckpointTree/Scripts/cp_native.dll`。Lua 代码位于 `CheckpointTree/Scripts/main.lua`，`tests/dev_harness.lua` 是开发时的自动化测试夹具（追加在 `main.lua` 后仅供开发，不随 Release 安装包发布）。

一键安装器源码位于 `installer/Setup.cs`，可用 `installer/build.ps1` 重新构建；构建脚本需要本机有一份包含 `dwmapi.dll` 与 `ue4ss\` 的 UE4SS 4.0.0 运行时目录。

## 更新记录

- **v1.2.0**：移除每行“回到”按钮；点击存档点行本身直接回档，并增加行悬停高亮。
- 提供自包含一键安装器 `CheckpointTree-1.2.0-Setup.exe`（内置 UE4SS 4.0.0，自动检测游戏、备份存档、保留其他 Mod 与存档树）。
- 安装器新增“一键卸载”：自动备份存档树、移除 Mod、清理 `mods.txt`，并在安全条件满足时一并移除 UE4SS 与 `dwmapi.dll`。
- **v1.1.0**：界面改用关卡内原生羊皮纸按钮材质与 FancyFonts；三个按钮独立竖排并移至右下角难度控件正上方；删除改为级联删除整棵子树；编号按树从上到下动态连续重排。
- **v1.0.0**：初始版本：每关独立可持久化存档树、三个按钮、任意节点回档、删除、与游戏 Undo 键联动的可撤销存档操作。

## 致谢与参考

- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS)（MIT）— Mod 加载与 Lua 运行时。
- [GlimmithCoop](https://github.com/tyler-marr/GlimmithCoop) — 公开的棋盘状态、原生函数偏移与游戏构建 `27636403` 研究笔记。
- GlimmithGlass 2.3.1 — 运行时 UMG 控件、点击轮询与游戏内按钮材质的探索参考。
- [GlimmithSolutionView](https://github.com/mevinagrise/GlimmithSolutionView)（MIT）— UE4SS 下独立原生组件的加载方式参考。
- 《The Artisan of Glimmith》由 Lunarch Studios 开发；所有游戏素材与商标归其各自权利人所有。

## License

[MIT](LICENSE)

---

### English overview

A local UE4SS 4.0.0 mod for *The Artisan of Glimmith* that adds a per-puzzle, branchable checkpoint tree for proof-by-cases puzzle solving. Three independent parchment-style buttons sit directly above the bottom-right difficulty widget: **Save checkpoint**, **Back to previous checkpoint**, and **Show save tree**. Click a checkpoint row to restore it; use the right-side **Delete** button to remove the node and its whole subtree (undoable). Checkpoint numbers are re-assigned top-to-bottom starting from 1. The game's normal Undo key (`Z`) undoes saves/deletes/restores in chronological order with board moves. Checkpoints store board edges, cell colours and region IDs only — not notes/drawings or undo history. Tree files are stored per campaign/save slot and puzzle under `ue4ss\Mods\CheckpointTree\trees\`. Tested on Steam build `27636403` (Windows x64) with UE4SS 4.0.0.
