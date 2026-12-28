# CheckpointTree Setup（一键安装器）

`Setup.cs` 是 Windows Forms 编写的自包含安装器源码；`build.ps1` 把 UE4SS 4.0.0 运行时与 Mod 打包进 `payload.zip`，再嵌入单文件 `CheckpointTree-1.2.0-Setup.exe`。

## 安装器行为

- 自动通过 Steam 注册表与 `libraryfolders.vdf` / `appmanifest_4160210.acf` 查找游戏目录；找不到时可手动“浏览...”。
- 检测游戏是否正在运行；运行中会中止安装。
- 可自动备份 `%LOCALAPPDATA%\Geri\Saved\SaveGames` 到同级的 `SaveGames-CheckpointTree-backup-<时间>`。
- 全新环境：安装内置的 UE4SS 4.0.0（`dwmapi.dll`、`ue4ss\UE4SS.dll`、`UE4SS-settings.ini`、`LICENSE`）到 `Geri\Binaries\Win64`。
- 已有 UE4SS：默认保留现有加载器核心、设置与其他 Mod，只安装/更新 CheckpointTree 并合并 `mods.txt`。
- 高级选项“强制覆盖/修复 UE4SS 核心文件”：会先把原核心文件备份到 `%LOCALAPPDATA%\Geri\Saved\CheckpointTreeBackups\UE4SS-core-<时间>`，再覆盖为内置 4.0.0；其他 Mod 与 `trees` 存档树保留。
- 若存在 `dwmapi.dll` 但没有 `ue4ss\UE4SS.dll`，视为可能有其他加载器冲突：默认停止安装并提示，只有勾选高级选项才会备份并覆盖。
- 修改 `mods.txt` 前自动备份为 `mods.txt.CheckpointTree-backup-<时间>`；移除旧的 CheckpointTree 配置行并追加 `CheckpointTree : 1`，保留其他行与注释。
- 安装只覆盖 `CheckpointTree\Scripts`，不删除已有的 `trees\`、`bridge\`；存档树会保留。
- **一键卸载**：界面上的“一键卸载”按钮（或 `--uninstall`）会先确认再执行：
  - 把 `CheckpointTree\trees` 自动备份到 `%LOCALAPPDATA%\Geri\Saved\CheckpointTreeTrees-backup-<时间>`；
  - 移除 `CheckpointTree` Mod，并从 `mods.txt` 中删除 `CheckpointTree` 配置行（原 `mods.txt` 先备份）；
  - 全新安装时安装器会在 `ue4ss\CheckpointTreeSetup.manifest` 写入管理标记。若标记存在、且没有其他 Mod 文件夹 / `mods.txt` 配置 / `enabled.txt` 条目，则一并移除 `ue4ss\` 文件夹与 `dwmapi.dll`，让游戏目录恢复干净；
  - 若检测到其他 UE4SS Mod，或 UE4SS 不是由本安装器全新安装的，则只移除 CheckpointTree，保留现有 UE4SS、设置与其他 Mod；
  - 不会修改游戏存档文件。
- 安装结果写入 `%LOCALAPPDATA%\Geri\Saved\CheckpointTreeInstaller.log`（若目录存在；静默模式可另指定 `--log=`）。

## 静默/自动化参数

```bat
CheckpointTree-1.2.0-Setup.exe --silent --game-dir="D:\Steam\steamapps\common\The Artisan of Glimmith" --log="C:\temp\checkpointtree-install.log"
```

卸载：
```bat
CheckpointTree-1.2.0-Setup.exe --silent --uninstall --game-dir="D:\Steam\steamapps\common\The Artisan of Glimmith" --log="C:\temp\checkpointtree-uninstall.log"
```

安装可选：`--no-backup`、`--force-core`。卸载始终会备份存档树。退出码 0 表示成功。

## 构建

```powershell
powershell -ExecutionPolicy Bypass -File installer\build.ps1 -Ue4ssDir "C:\path\to\directory\containing\dwmapi.dll-and-ue4ss"
```

`Ue4ssDir` 指向包含 `dwmapi.dll` 与 `ue4ss\` 的 UE4SS 4.0.0 发行目录。脚本需要 .NET Framework 4.x 的 `csc.exe`；输出 `CheckpointTree-1.2.0-Setup.exe` 与 `.sha256`。

## 注意

安装器没有 EV 代码签名证书。Windows SmartScreen 可能显示“Windows 已保护你的电脑 / 未知发布者”；需要手动点击“更多信息 → 仍要运行”，这是未签名开源安装器的正常提示。发布页同时提供 SHA-256 校验文件。
