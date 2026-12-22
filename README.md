# Arista C-200 · OpenWrt 自定义固件

为 **Arista C-200** 编译 OpenWrt，将 `kmod-tun` 和内核一起构建，解决安装 Tailscale 时软件源缺少匹配 TUN 模块的问题。目标平台为 `qualcommax/ipq60xx`。

[查看构建与下载固件](https://github.com/342301004/OpenWRT-C200-with-kmod-tun/actions/workflows/c200.yml) · [查看工作流](.github/workflows/c200.yml) · [上游版本](https://github.com/WiFiGUY512/openwrt-arista-installer/releases)

> 仅适用于已运行兼容 OpenWrt 的 C-200。此仓库只输出系统升级镜像，不提供从原厂系统首次安装的镜像。工作流不会自动刷写设备。

## 用 iPhone 下载固件

1. 登录 GitHub，打开上方的「查看构建与下载固件」。
2. 选择最近一次 **`firmware` 任务成功** 的运行记录。只有 `check` 成功、`firmware` 显示跳过的记录没有新固件。
3. 在运行摘要底部找到 **Artifacts**，下载名称以 `C200-` 开头的压缩包。`attempt-` 开头的文件只记录构建尝试。
4. 在 iPhone「文件」App 中轻点 ZIP 解压。确认升级文件名为 `openwrt-qualcommax-ipq60xx-arista_c-200-squashfs-sysupgrade.bin`。

## 固件包含什么

| 组件 | 用途 |
| --- | --- |
| 内核与 `kmod-tun` | 为 Tailscale 提供匹配当前内核的 TUN 模块 |
| Tailscale + LuCI Community | 通过网页管理组网服务，使用前需自行登录授权 |
| Argon、Bootstrap、LuCI 简体中文 | 提供两套主题和中文管理界面 |
| iStore、LuCI 兼容组件、任务管理工具 | 管理扩展软件 |
| AdGuard Home + LuCI | DNS 过滤，需按自己的网络配置上游和转发 |
| ttyd + LuCI | 网页终端，全新安装默认关闭，保留旧配置时以原设置为准 |

编译后会逐项核对 C-200 的软件包清单。缺少必选包时，工作流会停止上传固件。包清单校验通过仍需在真机验证启动、无线和各项服务。

## 自动更新规则

GitHub Actions 计划在每小时第 **17 分和 47 分**检查上游。实际执行时间可能延迟。这里的稳定版指 Arista 移植项目标记为正式发布的版本，底层 OpenWrt 仍可能是 SNAPSHOT。

| 来源 | 版本选择 |
| --- | --- |
| [Arista 发布记录](https://github.com/WiFiGUY512/openwrt-arista-installer/releases) | 跳过草稿和预发布版，选择最新同时提供 C-200 升级镜像和 SHA256SUMS 的版本 |
| [Arista 移植源码](https://github.com/WiFiGUY512/openwrt-arista) | 根据发布标签定位源码提交，沿用该提交锁定的 OpenWrt 和软件源版本 |
| [Argon](https://github.com/jerrykuku/luci-theme-argon/releases/latest) | 跟随最新正式发布版 |
| [iStore](https://github.com/istoreos/istore) | 跟随 main 分支最新提交 |
| Tailscale、AdGuard Home、ttyd 等 | 随移植项目锁定的软件源更新，不单独追踪各自最新版 |

定时检查发现相同版本组合已有未过期固件时跳过编译。固件保留 **90 天**，过期后可重新构建。若只留下构建尝试记录，同一组合会等该记录过期后再自动重试，通常约 **1 天**。

需要立即重编时，在 [Actions](https://github.com/342301004/OpenWRT-C200-with-kmod-tun/actions/workflows/c200.yml) 点 **Run workflow**，选择 `main` 并确认。手动运行会跳过重复检查和重试等待。修改 `main` 上的工作流文件也会触发构建，仅修改 README 不会。

## 升级前检查

1. 确认设备型号、当前分区布局与上游升级说明兼容。先备份当前配置，另存可用的旧固件和恢复资料。
2. 将下载的 `.bin` 文件的 SHA-256 与压缩包内 `SHA256SUMS` 核对。也可以在 OpenWrt 的 LuCI 上传后、确认刷写前核对页面显示的校验值。
3. 通过有线网络进入 LuCI 的「系统 → 备份与升级」，上传解压后的 `.bin`。根据版本兼容性决定是否保留配置。校验失败或出现不兼容提示时停止操作，不要强制刷写。
4. 保持供电，待设备重启后检查网络。在终端运行以下命令确认 TUN 设备和 Tailscale 版本。

```sh
uname -r
ls -l /dev/net/tun
tailscale version
```

## 排查构建问题

- **没有新固件** — 查看运行摘要。`Already built` 表示已有相同构建，`Retry cooldown` 表示处于重试等待期。
- **版本检查失败** — 查看 `check` 日志，确认上游标签格式、发布文件和源码提交是否仍然可用。
- **编译或清单校验失败** — 查看 `firmware` 中首个失败步骤及 `Show build errors`，搜索 `Missing package selection` 或 `Not in C-200 manifest`。
- **核实具体版本** — 解压后查看 `.manifest` 中的实际包版本、`source.txt` 中的源码提交、`openwrt.lock` 中的上游锁定版本和 `ipq60xx.seed` 中的编译选项。

公开仓库中请勿提交路由器备份、密码、Tailscale 认证密钥或其他私人配置。
