#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Unknown', 'Campus', 'Hotspot')]
    [string]$NetworkContext = 'Unknown',
    [ValidateRange(1, 15)]
    [int]$TimeoutSeconds = 5
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Use Windows PowerShell (powershell.exe), not pwsh.exe, to test Windows proxy settings independently of HTTP_PROXY environment variables.'
}

function Invoke-SafeHttpProbe {
    param([string]$Url, [string]$Mode, [System.Net.IWebProxy]$WindowsProxy)
    $request = [System.Net.HttpWebRequest]::Create($Url)
    $request.Method = 'GET'
    $request.AllowAutoRedirect = $false
    $request.Timeout = $TimeoutSeconds * 1000
    $request.ReadWriteTimeout = $TimeoutSeconds * 1000
    $request.UseDefaultCredentials = $false
    $request.PreAuthenticate = $false
    $request.UserAgent = 'CampusNetworkDiagnostics/1.0'
    if ($Mode -eq 'Direct') { $request.Proxy = $null }
    else { $request.Proxy = $WindowsProxy }

    $response = $null
    $failure = $null
    $httpStatus = $null
    $redirectHost = $null
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        try { $response = $request.GetResponse() }
        catch [System.Net.WebException] {
            $response = $_.Exception.Response
            if ($null -eq $response) { $failure = $_.Exception.Status.ToString() }
        }
        if ($null -ne $response) {
            $httpStatus = [int]$response.StatusCode
            if ($httpStatus -ge 400) { $failure = 'HttpError' }
            $location = $response.Headers['Location']
            if ($location) {
                $destination = $null
                if ([Uri]::TryCreate([Uri]$Url, $location, [ref]$destination)) {
                    $redirectHost = $destination.DnsSafeHost
                }
            }
        }
    } finally {
        $timer.Stop()
        if ($null -ne $response) { $response.Close() }
        $request.Abort()
    }
    [PSCustomObject]@{
        Host = ([Uri]$Url).DnsSafeHost
        Mode = $Mode
        HttpStatus = $httpStatus
        Failure = $failure
        RedirectHost = $redirectHost
        ElapsedMilliseconds = $timer.ElapsedMilliseconds
    }
}

$windowsProxy = [System.Net.WebRequest]::GetSystemWebProxy()
$hosts = @(
    'net.wxut.edu.cn', 'loginsuccessful.wxit.edu.cn',
    'www.msftconnecttest.com', 'ipv6.msftconnecttest.com',
    'www.msftncsi.com', 'dns.msftncsi.com',
    'localhost', '192.168.1.1', '10.0.0.1', '172.31.0.1',
    'www.github.com'
)
$routes = @(foreach ($target in $hosts) {
    [PSCustomObject]@{
        Host = $target
        UsesProxy = -not $windowsProxy.IsBypassed([Uri]('http://' + $target + '/'))
    }
})
$dns = @(foreach ($target in @('net.wxut.edu.cn', 'www.msftconnecttest.com')) {
    $resolved = $false
    try {
        $answers = @(Resolve-DnsName -Name $target -Type A -DnsOnly -QuickTimeout -ErrorAction Stop)
        $resolved = @($answers | Where-Object { $_.Type -eq 'A' }).Count -gt 0
    } catch { $resolved = $false }
    [PSCustomObject]@{ Host = $target; ARecordFound = $resolved }
})
$probes = @(foreach ($url in @(
    'http://www.msftconnecttest.com/redirect',
    'http://net.wxut.edu.cn/index.php?url=aHR0cDovL2xvZ2luc3VjY2Vzc2Z1bC53eGl0LmVkdS5jbi8='
)) {
    foreach ($mode in @('Direct', 'WindowsSystemProxy')) {
        Invoke-SafeHttpProbe -Url $url -Mode $mode -WindowsProxy $windowsProxy
    }
})
$settings = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$localTime = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTimeOffset]::UtcNow, 'China Standard Time')
$report = [PSCustomObject]@{
    SchemaVersion = 1
    RecordedAt = $localTime.ToString('o')
    NetworkContext = $NetworkContext
    SystemProxyEnabled = ([int]$settings.ProxyEnable -eq 1)
    Routes = $routes
    Dns = $dns
    HttpProbes = $probes
    CampusPortalRendering = 'Not tested: HTTP status does not prove that the login UI rendered.'
    AccountAuthentication = 'Not tested; no credentials collected.'
    Privacy = 'No SSID, MAC, client IP, DNS server IP, cookies, response bodies, URL query values, subscription data, or credentials recorded.'
}
$directory = Join-Path $PSScriptRoot 'reports'
[void][IO.Directory]::CreateDirectory($directory)
$path = Join-Path $directory ('network-' + $localTime.ToString('yyyyMMdd-HHmmss-fff') + '.json')
[IO.File]::WriteAllText($path, ($report | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
Write-Host ('Report saved: ' + $path)
$routes | Format-Table -AutoSize | Out-Host
$probes | Format-Table -AutoSize | Out-Host
Write-Host 'Read-only diagnostics: no proxy, DNS, adapter, browser, or login changes.'
