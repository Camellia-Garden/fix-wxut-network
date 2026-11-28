# 校园网一键登录与登录页修复

Windows 本地一键登录工具，并记录登录页 HTTP 502 的排查、已应用的代理例外和离线复查方法。

## 一键登录：先看这里

**双击本目录的 `Start-CampusLogin.cmd`。无需安装 Python、下载依赖或取得管理员权限。**

桌面上也已创建 **“校园网一键登录”** 快捷方式；双击它与双击 `Start-CampusLogin.cmd` 效果相同。快捷方式指向本项目目录中的启动文件，移动或重命名项目目录后需重新创建快捷方式。

1. 第一次运行，在本机窗口中填写校园网账号、密码。可选一个 **Windows 已经保存的校园 Wi-Fi 配置**；不选则先自己连接校园 Wi-Fi 或网线。
2. 工具在学校需要认证时提交第一步校验，然后显示学校实际返回的登录方式。按用户已确认的选择，列表中若有唯一的“中国移动”则默认选中，确认后提交第二步；在线状态确认后自动记住对应编号。
3. 以后双击同一个文件即可使用保存的凭据和方式登录。已通过认证时直接提示已在线，不会重复提交密码。

第一次设置时如果当前已经在线，工具会加密保存你输入的凭据，但不会为测试而注销网络；等下次真正需要认证时，再校验这份凭据并让你选择一次登录方式。此时尚不能认定输入的账号密码已经验证通过。

“没有网也能用”指 **已连校园网但未通过网页认证**。若选择了保存的校园 Wi-Fi 配置，工具会在校园接口不可达时尝试连接它；只能连接附近可用、Windows 已保存的配置，不能在校外凭空连接校园网。不要把手机热点选成校园 Wi-Fi。没有选择 Wi-Fi 时，不会自动切换网络。

| 文件 | 用途 |
| --- | --- |
| `Start-CampusLogin.cmd` | 日常双击登录；首次运行自动设置 |
| `Configure-CampusLogin.cmd` | 修改账号、密码、Wi-Fi 或重新选择登录方式；账号不变时密码留空保留旧密码 |
| `Forget-CampusLogin.cmd` | 确认后删除本机保存的设置，不会注销当前网络 |
| `CampusLogin.ps1` / `CampusLogin.Core.psm1` | 界面和登录逻辑，需与启动文件一起保留 |

三个入口均调用系统自带的 **Windows PowerShell 5.1**。只对本次进程指定执行策略，不修改系统持久策略。程序只在双击时运行，不设置开机启动或后台常驻任务，也不修改代理、DNS 或网卡配置。

### 凭据保存和失败处理

- 账号、密码、登录方式和选定的 Wi-Fi 配置名整体使用 Windows DPAPI `CurrentUser` 加密，保存在 `%LOCALAPPDATA%\WxutCampusLogin\profile.bin`，位于仓库之外。应由本机原 Windows 用户使用；换电脑/用户时重新设置。DPAPI 不是用于抵御当前 Windows 用户自己运行的恶意程序。
- 无需向聊天提供密码。脚本不会把凭据写入命令行、工作日志、诊断报告或仓库。`.gitignore` 额外排除凭据文件常用扩展名；请勿手工上传真实凭据文件，即使它已加密。
- 登录沿用学校现有 **HTTP 接口**，与用户提供的网页入口一致。本地加密只保护落盘数据，不会把学校的 HTTP 服务改成 HTTPS。
- 先动态取得当前地址及认证状态，再按学校页面使用的 `firstauth → secondauth` 流程认证。请求固定到 `net.wxut.edu.cn`，绕过代理，不跟随 HTTP 重定向，不访问未知登录地址。不会手工拼接运营商后缀或猜测方式编号。
- 只显示服务器返回的可用方式，排除“关闭网络”（`id=0`）。保存方式若失效，会重新要求选择。
- 密码错误、套餐问题、网页确认/验证码或接口异常时停止并提示使用学校网页；不循环猜密码、不注销其他设备。最多只轮询三次在线状态，不重发失败的账号请求。
- 学校确认 `useronlinestate=on` 才提示认证成功；HTTP 200 或第一步返回方式列表不等于联网成功。该状态确认不代表每一个外网网站都已单独测试。
- Wi-Fi 列表兼容本机中文/英文 `netsh` 输出；若系统语言不同、未保存配置或系统权限使列表为空，请手动连接 Wi-Fi。工具不导出 Wi-Fi 密钥。

### 已做验证与实际登录边界

- `tests/Test-CampusLogin.ps1`：18 项离线测试通过，覆盖首次选择、记住方式、方式变更、已在线跳过、密码/方式错误不重试、取消、禁止关闭网络、只返回 200 不报成功、空方式列表兼容、DPAPI 加密/覆盖/损坏、端点限制和 Windows PowerShell 5.1 语法。另以用户说明的五种方式构造模拟响应，验证第二步提交中国移动对应的模拟编号并确认在线；模拟编号不作为实际学校编号。
- `CampusLogin.ps1 -UiSmokeTest`：用虚拟数据验证首次窗口的空值校验/提交及方式选择，窗口自身渲染检查通过。该模式不保存凭据、不提交学校登录；测试截图只在忽略目录 `.local`。
- `CampusLogin.ps1 -CheckOnly`：实际访问学校的地址查询和在线状态接口，得到 `PortalReachable=true`、`Authenticated=true`。该模式不读取凭据、不提交登录、不切换网络。
- **2026-11-28 用户确认首次实际登录可用**，原话为“确认了首次登录 使用没问题”。首次登录验收依据用户本机反馈，未收集凭据。后续重新认证时自动复用保存密码和“中国移动”方式的实际效果，尚待下一次使用反馈；此前只读在线检查不作为本工具登录成功的证据。

运行离线测试：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-CampusLogin.ps1
```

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

- `CampusLogin.ps1` / `CampusLogin.Core.psm1` / 三个 `*-CampusLogin.cmd`：一键登录与本机设置。
- `tests/Test-CampusLogin.ps1`：虚拟账号和内存模拟接口测试，不向学校发起登录。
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
- Microsoft DPAPI / ProtectedData：https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.protecteddata?view=netframework-4.8
- Microsoft netsh wlan：https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/netsh-wlan
- 登录参数依据：实际学校页面加载的 `/js/app.763e2b48.js` 与 `/js/chunk-564a82b7.2d0b3448.js`（2026-11-28 直连读取）。仅在 `.local/portal` 暂存源码供本地核对，不将第三方完整包或原始响应上传仓库。
