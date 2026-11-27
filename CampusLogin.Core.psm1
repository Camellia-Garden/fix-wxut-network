#requires -Version 5.1
Set-StrictMode -Version Latest

function Get-CampusProfilePath {
    Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'WxutCampusLogin\profile.bin'
}

function Save-CampusProfile {
    param([Parameter(Mandatory)]$Profile, [string]$Path = (Get-CampusProfilePath))
    Add-Type -AssemblyName System.Security
    $bytes = [Text.Encoding]::UTF8.GetBytes(($Profile | ConvertTo-Json -Compress -Depth 5))
    $encrypted = $null
    $temporary = $null
    try {
        $encrypted = [Security.Cryptography.ProtectedData]::Protect($bytes, $null, 'CurrentUser')
        $parent = Split-Path -Parent $Path
        [void][IO.Directory]::CreateDirectory($parent)
        $temporary = Join-Path $parent ([IO.Path]::GetRandomFileName())
        [IO.File]::WriteAllBytes($temporary, $encrypted)
        if ([IO.File]::Exists($Path)) {
            [IO.File]::Replace($temporary, $Path, [System.Management.Automation.Language.NullString]::Value)
        } else {
            [IO.File]::Move($temporary, $Path)
        }
    } finally {
        [Array]::Clear($bytes, 0, $bytes.Length)
        if ($encrypted) { [Array]::Clear($encrypted, 0, $encrypted.Length) }
        if ($temporary -and [IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Read-CampusProfile {
    param([string]$Path = (Get-CampusProfilePath))
    if (-not [IO.File]::Exists($Path)) { return $null }
    Add-Type -AssemblyName System.Security
    $bytes = $null
    try {
        $bytes = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($Path), $null, 'CurrentUser')
        $profile = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
        if ($profile.Version -ne 1 -or [string]::IsNullOrWhiteSpace($profile.UserName) -or
            [string]::IsNullOrEmpty($profile.Password) -or $null -eq $profile.ChannelId -or
            $null -eq $profile.ChannelName -or $null -eq $profile.WifiProfile) { throw 'Invalid profile' }
        return $profile
    } catch {
        throw '无法读取本机保存的设置。请双击 Configure-CampusLogin.cmd 重新设置；请勿将凭据文件复制到其他电脑。'
    } finally {
        if ($bytes) { [Array]::Clear($bytes, 0, $bytes.Length) }
    }
}

function New-CampusSession {
    param([scriptblock]$Transport)
    [pscustomobject]@{ Cookies = (New-Object Net.CookieContainer); Transport = $Transport }
}

function Invoke-CampusRequest {
    param(
        [Parameter(Mandatory)]$Session,
        [Parameter(Mandatory)][ValidateSet('/api/v1/ip', '/api/v1/pre_login', '/api/v1/login')][string]$Path,
        $Body
    )
    if ($Session.Transport) { return (& $Session.Transport $Path $Body) }
    # Match the official web client: JSON is UTF-8 on the wire even though its header says gbk.
    $request = [Net.HttpWebRequest]::Create('http://net.wxut.edu.cn' + $Path)
    $request.Proxy = $null
    $request.AllowAutoRedirect = $false
    $request.Timeout = 8000
    $request.ReadWriteTimeout = 8000
    $request.CookieContainer = $Session.Cookies
    $request.UserAgent = 'WxutCampusLogin/1.0 (Windows)'
    $request.Accept = 'application/json, text/plain, */*'
    $request.Referer = 'http://net.wxut.edu.cn/index.php'
    $request.Headers['Origin'] = 'http://net.wxut.edu.cn'
    $response = $null
    $stream = $null
    $memory = $null
    $payload = $null
    try {
        if ($null -ne $Body) {
            $request.Method = 'POST'
            $request.ContentType = 'application/json;charset=gbk'
            $payload = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Compress -Depth 5))
            $request.ContentLength = $payload.Length
            $output = $request.GetRequestStream()
            try { $output.Write($payload, 0, $payload.Length) } finally { $output.Dispose() }
        }
        $response = $request.GetResponse()
        if ([int]$response.StatusCode -ne 200) { throw 'Unexpected HTTP status' }
        $stream = $response.GetResponseStream()
        $memory = New-Object IO.MemoryStream
        $buffer = New-Object byte[] 4096
        while (($count = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            if ($memory.Length + $count -gt 262144) { throw 'Response too large' }
            $memory.Write($buffer, 0, $count)
        }
        $raw = $memory.ToArray()
        try {
            $utf8 = New-Object Text.UTF8Encoding($false, $true)
            $json = $utf8.GetString($raw)
        } catch [Text.DecoderFallbackException] {
            $json = [Text.Encoding]::GetEncoding('GB18030').GetString($raw)
        }
        $parsed = $json | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $parsed.PSObject.Properties['code'] -or $null -eq $parsed.PSObject.Properties['data']) {
            throw 'Invalid portal response'
        }
        return $parsed
    } catch {
        # Do not leak raw response bodies, credentials, addresses, or exception details.
        throw '校园网接口访问失败。请确认已连接学校网络；如需网页验证，请打开“校园网登录.url”。未自动重试账号认证。'
    } finally {
        if ($payload) { [Array]::Clear($payload, 0, $payload.Length) }
        if ($stream) { $stream.Dispose() }
        if ($memory) { $memory.Dispose() }
        if ($response) { $response.Dispose() }
    }
}

function Assert-CampusReply {
    param([Parameter(Mandatory)]$Reply)
    if ($null -eq $Reply.PSObject.Properties['code'] -or $Reply.code -ne 200) {
        throw '学校未接受本次请求。请检查账号、密码、套餐或使用网页完成验证；本工具不会反复尝试密码。'
    }
}

function Get-CampusStatus {
    param([Parameter(Mandatory)]$Session)
    $ipReply = Invoke-CampusRequest -Session $Session -Path '/api/v1/ip'
    Assert-CampusReply $ipReply
    $ip = $null
    if (-not [Net.IPAddress]::TryParse([string]$ipReply.data, [ref]$ip)) { throw '学校返回的网络地址无效。' }
    $reply = Invoke-CampusRequest -Session $Session -Path '/api/v1/pre_login' -Body @{
        getuseronlinestate = 'on_or_off'; user_ipadress = [string]$ipReply.data
    }
    Assert-CampusReply $reply
    $state = $reply.data.PSObject.Properties['useronlinestate']
    if ($null -eq $state -or $state.Value -notin @('on', 'off')) { throw '无法确认学校认证状态，请使用网页检查。' }
    [pscustomobject]@{ Online = ($state.Value -eq 'on'); Address = [string]$ipReply.data }
}

function New-CampusLoginBody {
    param([Parameter(Mandatory)]$Profile, [Parameter(Mandatory)][string]$Address, [string]$Channel = '_GET')
    if ($Channel -eq '0' -or [string]::IsNullOrWhiteSpace($Channel)) { throw '拒绝提交关闭网络选项。' }
    @{
        username = $Profile.UserName; password = $Profile.Password; ifautologin = '0'
        channel = $Channel; pagesign = $(if ($Channel -eq '_GET') { 'firstauth' } else { 'secondauth' })
        usripadd = $Address
    }
}

function Get-CampusChannels {
    param([Parameter(Mandatory)]$Reply)
    $property = $Reply.data.PSObject.Properties['channels']
    if ($null -eq $property) { return }
    foreach ($item in @($property.Value)) {
        if ($null -ne $item -and $item.PSObject.Properties['id'] -and $item.PSObject.Properties['name']) {
            $id = [string]$item.id
            if ($id -ne '0' -and $id -ne '_GET' -and -not [string]::IsNullOrWhiteSpace($id) -and
                -not [string]::IsNullOrWhiteSpace([string]$item.name)) {
                [pscustomobject]@{ Id = $id; Name = [string]$item.name }
            }
        }
    }
}

function Invoke-CampusSignIn {
    param([Parameter(Mandatory)]$Session, [Parameter(Mandatory)]$Profile,
          [Parameter(Mandatory)][scriptblock]$SelectChannel)
    $status = Get-CampusStatus $Session
    if ($status.Online) { return 'AlreadyOnline' }
    $reply = Invoke-CampusRequest $Session '/api/v1/login' (New-CampusLoginBody $Profile $status.Address)
    Assert-CampusReply $reply
    $channelProperty = $reply.data.PSObject.Properties['channels']
    $channels = @(Get-CampusChannels $reply)
    if ($channelProperty -and $null -ne $channelProperty.Value -and @($channelProperty.Value).Count -gt 0 -and $channels.Count -eq 0) {
        throw '学校未返回可用的联网方式，请使用网页登录。'
    }
    if ($channels.Count -gt 0) {
        $selected = @($channels | Where-Object { $_.Id -ceq $Profile.ChannelId })
        if ($selected.Count -ne 1) {
            $choice = & $SelectChannel $channels
            if ($null -eq $choice) { return 'Cancelled' }
            $selected = @($channels | Where-Object { $_.Id -ceq [string]$choice })
        }
        if ($selected.Count -ne 1) { throw '选中的登录方式已不可用，请重新设置。' }
        $reply = Invoke-CampusRequest $Session '/api/v1/login' (New-CampusLoginBody $Profile $status.Address $selected[0].Id)
        Assert-CampusReply $reply
        $Profile.ChannelId = $selected[0].Id
        $Profile.ChannelName = $selected[0].Name
    }
    for ($attempt = 0; $attempt -lt 3; $attempt++) {
        if ((Get-CampusStatus $Session).Online) { return 'Connected' }
        if ($attempt -lt 2) { Start-Sleep -Milliseconds 700 }
    }
    throw '学校已响应登录请求，但尚未确认在线。请打开登录网页检查；本工具不会重复提交密码。'
}

function Get-CampusWifiProfiles {
    $lines = @(& netsh.exe wlan show profiles 2>$null)
    foreach ($line in $lines) {
        if ($line -match '^\s*(?:所有用户配置文件|当前用户配置文件|All User Profile|Current User Profile)\s*[:：]\s*(.+?)\s*$') {
            $Matches[1]
        }
    }
}

function Connect-CampusWifi {
    param([Parameter(Mandatory)][string]$Name)
    if ($Name -match '["\x00-\x1f]' -or [string]::IsNullOrWhiteSpace($Name)) { throw 'Wi-Fi 配置名无效，请在 Windows 中手动连接。' }
    $known = @(Get-CampusWifiProfiles)
    if ($Name -cnotin $known) { throw '保存的 Wi-Fi 配置已不存在，请重新设置或手动连接校园网。' }
    $null = & netsh.exe wlan connect "name=$Name" 2>$null
    if ($LASTEXITCODE -ne 0) { throw '无法连接保存的 Wi-Fi，请在 Windows 网络菜单中手动连接。' }
}

Export-ModuleMember -Function Get-CampusProfilePath, Save-CampusProfile, Read-CampusProfile, New-CampusSession, Invoke-CampusRequest, Get-CampusStatus, New-CampusLoginBody, Get-CampusChannels, Invoke-CampusSignIn, Get-CampusWifiProfiles, Connect-CampusWifi
