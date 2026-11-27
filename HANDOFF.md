# 校园网登录故障工作记录

## 当前状态

- 项目目录：`E:\校园网`，分支：`main`，关联仓库：`Camellia-Garden/fix-wxut-network`。
- 用户授权：排查和修复校园网登录页面问题；本项目产生的可公开文件、每次更新和工作日志都需提交并同步到关联仓库。
- 本轮已通过 Clash Verge 2.5.2 原生界面保存代理直连例外，并完成配置和 Windows 代理选路验证。
- 校园网内的登录页渲染和账号认证尚未验证，不能宣称整个问题已经解决。当前诊断是在手机热点上进行。
- 未索取或保存校园网账号密码。不要把订阅、节点、密钥、浏览器资料、原始抓包、SSID、MAC 或客户端完整配置上传仓库。

## 工作日志

### 2026-11-27：只读调查与暂停

1. 仓库最初为空，没有既有提交或项目文件。
2. 查到系统代理开启，地址为本机 `127.0.0.1:7897`，Clash Verge 与 Mihomo 正在运行，TUN 关闭。
3. 原 Windows 代理例外仅含本机和私网模式，没有校园网登录地址和微软网络检测地址。
4. 热点下校园网门户域名可解析；直连端口连接超时，显式经过代理得到 HTTP 502；热点下微软 redirect 返回 HTTP 302。这不能证明校园网内的服务器故障。
5. 用户确认：手机连接同一校园网可以打开登录页，电脑当前通过手机热点维持聊天。
6. 用户要求先暂停并自行切网测试；当时未改网络设置、未创建项目文件、未提交。

### 2026-11-27 会话续接，跨午夜：针对性修复

1. 用户返回并提供截图：浏览器停在 `www.msftconnecttest.com/redirect`，显示 HTTP ERROR 502。
2. 当前热点下再次重现：门户直连连接超时，经本机代理得到 502；截图与代理链路问题相符，但尚缺校园网直连/代理对照测试。
3. 通过 Windows UI Automation 操作 Clash 原生“设置 → 系统代理设置”界面，没有停止代理进程或修改网卡、DNS、hosts、Winsock、网络检测开关。
4. Clash 2.5.2 的自定义绕过编辑器仅在关闭“始终使用默认绕过”后显示。切到自定义列表，完整保留原来的全部默认项，再追加六个主机名：`net.wxut.edu.cn`、`loginsuccessful.wxit.edu.cn`、`www.msftconnecttest.com`、`ipv6.msftconnecttest.com`、`www.msftncsi.com`、`dns.msftncsi.com`。
5. 保存后，核对应用 `verge.yaml` 与 Windows `ProxyOverride` 一致；`enable_system_proxy=true`、`enable_tun_mode=false`、`proxy_auto_config=false` 保持不变。
6. 对比应用配置各键的哈希，变化仅为 `use_default_bypass`、`system_proxy_bypass` 和应用保存时自动展开的 `pac_file_content`。PAC 模式仍关闭，该模板不参与当前连接。
7. Windows PowerShell 5.1 的 `GetSystemWebProxy()` 检查通过：六个主机均直连，本机和私网样例仍直连，GitHub 样例仍走本机代理。不能直接用继承 HTTP_PROXY 环境变量的 PowerShell 7 结果替代浏览器的系统代理选路。
8. 调用 UI Automation 后界面更新存在短暂延迟；输入值的即时检查曾报告失败，随后重新读取确认值已完整写入，再执行唯一的保存按钮。没有重复盲写或丢失原列表。
9. 创建脱敏变更证据 `evidence/proxy-change.json` 和本工作日志；不发布截图、完整 Clash 配置或原始诊断输出。用户已明确要求上传工作日志，因此本项目的 HANDOFF.md 会进入仓库。
10. 创建 `README.md`，说明测试步骤、原生界面修改、撤销、限制和参考。创建 `校园网登录.url`，指向用户提供的 HTTP 地址。
11. 创建 `Test-CampusNetwork.ps1` 和 `Run-Diagnostics.cmd`：离线读取系统代理选路、DNS 成功与否和直连/系统代理 HTTP 响应，写入独立脱敏报告；不保存响应正文或凭据，不自动认证、不改变网络设置。
12. PowerShell 语法解析通过；以 Windows PowerShell 5.1 实跑 `Test-CampusNetwork.ps1 -NetworkContext Hotspot`，退出码 0，生成 `reports/network-20261128-001127-970.json`。六个目标及原本机/私网样例均为不使用代理，GitHub 样例继续使用代理；微软 redirect 的直连和系统代理选路均返回 302，校园网门户两种模式均直连超时。热点下未再通过代理请求门户；校园网内的实际恢复仍待验证。
13. 添加 `CHANGELOG.md` 记录首次修复；同步前检查明确文件、JSON 结构、敏感信息和差异。分支保持 `main`，通过 Git 提交记录追溯发布版本；最终远端 SHA 在推送后核对。

## 后续验证

1. 用户保持 Clash 系统代理开启，切回校园网，重新打开 HTTP 校园网登录链接。
2. 若能显示账号密码页面，则验证登录页恢复；账号由用户自行输入。只有用户成功认证后才能记录登录成功。
3. 如仍失败，先读取离线诊断结果，按当前错误继续分析，不预先重置网络。若要以关闭代理作对照，需在校园网上进行；热点上的门户超时不能替代该对照。
4. 后续每次实际更新都维护本记录，审查变更范围与敏感信息，使用明确文件列表提交，推送后核对远端 SHA。
