# UE4SS 4.0.0 兼容内测 R1

此工具为 Steam CL-304629（build 26936481）和原版 UE4SS 4.0.0（`30afe5ff`）生成可回滚的兼容补丁。安装工具校验游戏可执行文件和加载器的 SHA-256。

在匹配到转储中的蓝图调用条件时，游戏继续使用原来的执行帧，避免钩子回调游戏时读到空的字节码指针。这条调用上的 UE4SS 前置和后置回调都会跳过，依赖这些回调的功能可能暂时缺失。离线分支与安装回滚测试通过，游戏内复测待完成。

## 本地构建

使用 Windows x64、Python 3.10+、Python 的 `pefile` 包和 MSVC 的 `ml64.exe`。在能找到 `ml64.exe` 的开发者终端里运行。也可以用 `--assembler` 指定其路径。加载器输入来自 UE4SS 4.0.0 的 Windows 发布包。[UE4SS 4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0)

```powershell
python tools/ue4ss_400_frame_compat/build_patch.py --loader "C:/ue4ss-4.0.0/ue4ss/UE4SS.dll"
python tools/ue4ss_400_frame_compat/verify_patch.py "C:/PBZ/platform/steam/PBZ.exe" --loader "C:/ue4ss-4.0.0/ue4ss/UE4SS.dll"
```

结果位于 `build/ue4ss-400-frame-compat`。ZIP 中包含安装脚本、还原脚本和字节补丁清单。验证在独立临时目录内运行安装工具，并用本机 Windows 验证分支执行和异常展开表。游戏转储、游戏程序、UE4SS 原始 DLL 和编译产物均为本地文件。
