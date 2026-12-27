# MemFinch 内存透镜

一款用 Swift 和 SwiftUI 编写的 macOS 菜单栏内存监控工具。

[下载 MemFinch](https://github.com/LCAR979/MemFinch/releases/latest) · [产品主页](https://lcar979.github.io/)

Mac 包适用于 Apple 芯片和 macOS 14 及以上版本，使用临时签名，未经 Apple 公证，系统可能阻止打开。也可按下方说明从源码构建。

自有代码采用 [MIT 许可证](LICENSE)。第三方组件保留原许可。

- 按应用汇总主进程和辅助进程，查看内存占用及进程用途。
- 回看内存压力变化时各应用的占用增减，帮助排查突增原因。
- 为应用和模拟器设置后台闲置或内存危急时的处理规则。

## 在本机运行

需要 macOS 和带有 macOS 26 SDK 的 Xcode 开发环境。在项目目录执行以下命令。

```sh
bash build.sh
open MemFinch.app
```

点击菜单栏图标查看占用，点击波形按钮打开详细监控。强制退出可能丢失未保存的工作，配置自动规则时建议优先选择请求退出。释放量为估算值。

## 测试

```sh
bash build.sh
MemFinch.app/Contents/MacOS/MemFinch --test
```

运行 `bash check.sh` 还会生成本地界面截图，分享前请检查截图中的应用名称和用量。
