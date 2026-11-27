# 校园网登录页 HTTP 502 排查与修复

记录 Windows 无法跳转到校园网登录页的问题、已应用的代理例外和离线复查方法。

## 当前进展

用户截图显示：浏览器停在 `www.msftconnecttest.com/redirect`，错误为 **HTTP ERROR 502**。手机在同一校园网可以打开登录页。电脑启用了 Clash Verge 2.5.2 系统代理，TUN 关闭，原例外列表没有校园网和联网检测主机。

已通过 Clash 自身设置保存直连例外，并核对持久化配置与 Windows 代理设置一致。Windows PowerShell 5.1 检查确认：六个目标主机改为直连，原有本机/私网例外保留，其他网站样例继续使用原代理。

**用户已确认恢复正常跳转（2026-11-28）**，原话为“我直接打开就正常跳转了”。结合修改前后的现象，代理介入认证跳转是本次故障的主要原因判断。此处记录用户的实际反馈；账号认证结果未报告，不据此宣称已完成账号登录。之前热点下的门户超时不代表校园网内不可用。

## 日常使用与复查

1. 保持 Clash 当前设置，连接校园网。切换网络可能暂时中断聊天。
2. 关闭旧的报错标签页，新建标签页打开本目录的“校园网登录.url”，或访问下方 HTTP 登录链接。
3. 看到账号密码页面后自行填写，无需向聊天或仓库提供密码。
4. 若仍失败，记下当前错误代码，双击 `Run-Diagnostics.cmd`。脚本在 `reports` 中生成脱敏 JSON；恢复热点后可继续分析和同步。

```text
http://net.wxut.edu.cn/index.php?url=aHR0cDovL2xvZ2luc3VjY2Vzc2Z1bC53eGl0LmVkdS5jbi8=#/login
```

## 实际修改与撤销

进入 Clash“设置 → 系统代理右侧设置按钮 → 系统代理设置”，关闭“始终使用默认绕过”，将原列表完整保留到自定义列表，再追加以下六项并保存：

```text
net.wxut.edu.cn;loginsuccessful.wxit.edu.cn;www.msftconnecttest.com;ipv6.msftconnecttest.com;www.msftncsi.com;dns.msftncsi.com
```

Clash 2.5.2 开启“始终使用默认绕过”时不显示自定义编辑器，故切换到自定义列表；原本机和私网例外的实际行为保留。未修改 DNS、网卡、hosts、Windows 联网检测开关或代理端口。

Clash 原生保存同时将当前主机和端口展开到存储的 PAC 模板；PAC 模式保持关闭，该模板不参与当前连接。非敏感字段的前后对照见 `evidence/proxy-change.json`。

**撤销：**在相同设置中重新开启“始终使用默认绕过”并保存，即恢复修复前使用默认例外列表的行为。此操作保留系统代理开启状态。如要再次应用，关闭该开关，核对原例外和六个主机仍在自定义列表中，再保存。

## 离线诊断

无需管理员权限、账号或 Python。双击 `Run-Diagnostics.cmd`，或使用 Windows 自带的 **Windows PowerShell 5.1**：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Test-CampusNetwork.ps1 -NetworkContext Campus
```

脚本读取配置、检查选路和 DNS，并发送不带账号的 HTTP GET。不会修改网络、自动登录、跟随重定向或保存响应正文。每次创建独立报告。HTTP 200/302 不等于登录页面已经渲染或认证成功。

报告只含目标域名、是否使用代理、DNS 是否成功、HTTP 状态、错误类别、重定向主机和耗时等字段；不记录 SSID、MAC、本机地址、DNS 服务器地址、Cookie、查询参数、凭据或代理订阅。

注意：PowerShell 7 的 .NET 默认代理可能优先使用进程的 HTTP_PROXY 等变量。本机存在这些变量，因此脚本限定 Windows PowerShell，以检查浏览器的系统代理路径。

## 文件和同步

- `HANDOFF.md`：持续维护的工作日志和下一步，按本项目授权上传。
- `evidence/proxy-change.json`：筛选后的修复前后配置与验证事实。
- `Test-CampusNetwork.ps1` / `Run-Diagnostics.cmd`：离线诊断工具。
- `reports/*.json`：脱敏报告，审查后同步。
- `.gitignore`：排除本地私密目录、环境文件、原始日志、HAR 和抓包。不要将完整 Clash 配置或浏览器资料放入仓库。

每次实际更新后维护日志，明确暂存已审查的文件，提交推送到 `origin/main`，核对远端 SHA。

## 官方参考

- Microsoft NCSI overview：https://learn.microsoft.com/en-us/windows-server/networking/ncsi/ncsi-overview
- Microsoft NCSI troubleshooting：https://learn.microsoft.com/en-us/troubleshoot/windows-server/networking/troubleshoot-ncsi-guidance
- Clash Verge Rev 绕过说明：https://www.clashverge.dev/guide/bypass.html
- Clash 2.5.2 设置源码：https://github.com/clash-verge-rev/clash-verge-rev/blob/v2.5.2/src/components/setting/mods/sysproxy-viewer.tsx
