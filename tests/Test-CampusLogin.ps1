#requires -Version 5.1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '..\CampusLogin.Core.psm1') -Force
$script:passed = 0

function Assert-True { param([bool]$Value, [string]$Because); if (-not $Value) { throw $Because } }
function Assert-Throws {
    param([scriptblock]$Action, [string]$Pattern = '*')
    $thrown = $false
    try { & $Action | Out-Null } catch { $thrown = $true; Assert-True ($_.Exception.Message -like $Pattern) 'Unexpected error category.' }
    Assert-True $thrown 'Expected failure, but operation completed.'
}
function Test-Case {
    param([string]$Name, [scriptblock]$Action)
    & $Action
    $script:passed++
    Write-Host ('PASS: ' + $Name)
}
function New-TestProfile {
    param([string]$Channel = '')
    [pscustomobject]@{ Version = 1; UserName = 'dummy-account'; Password = 'dummy-only-校园!'; ChannelId = $Channel; ChannelName = ''; WifiProfile = '' }
}
function New-TestSession {
    param([string]$Mode = 'normal')
    $state = @{ Calls = (New-Object Collections.ArrayList); Online = ($Mode -eq 'online'); PreChecks = 0 }
    $transport = {
        param($Path, $Body)
        [void]$state.Calls.Add([pscustomobject]@{ Path = $Path; Body = $Body })
        if ($Path -eq '/api/v1/ip') { return [pscustomobject]@{ code = 200; data = '192.0.2.123' } }
        if ($Path -eq '/api/v1/pre_login') {
            $state.PreChecks++
            Assert-True ($Body.getuseronlinestate -eq 'on_or_off' -and $Body.user_ipadress -eq '192.0.2.123') 'Status request did not use the fresh address.'
            if ($Mode -eq 'bad-status') { return [pscustomobject]@{ code = 200; data = [pscustomobject]@{ other = 'ignored' } } }
            return [pscustomobject]@{ code = 200; data = [pscustomobject]@{ useronlinestate = $(if ($state.Online) { 'on' } else { 'off' }) } }
        }
        if ($Path -ne '/api/v1/login') { throw 'Unexpected endpoint.' }
        Assert-True ($Body.username -eq 'dummy-account' -and $Body.password -eq 'dummy-only-校园!') 'Credentials were not preserved.'
        Assert-True ($Body.usripadd -eq '192.0.2.123' -and $Body.ifautologin -eq '0') 'Unexpected login fields.'
        if ($Mode -eq 'bad-password') { return [pscustomobject]@{ code = 403; data = [pscustomobject]@{ text = 'do not echo dummy credentials' } } }
        if ($Body.channel -eq '_GET') {
            Assert-True ($Body.pagesign -eq 'firstauth') 'Wrong first step.'
            if ($Mode -in @('single-step', 'single-step-null', 'single-step-empty')) {
                $state.Online = $true
                if ($Mode -eq 'single-step-null') { return [pscustomobject]@{ code = 200; data = [pscustomobject]@{ channels = $null } } }
                if ($Mode -eq 'single-step-empty') { return [pscustomobject]@{ code = 200; data = [pscustomobject]@{ channels = @() } } }
                return [pscustomobject]@{ code = 200; data = [pscustomobject]@{ username = 'dummy-account' } }
            }
            $channels = @([pscustomobject]@{ id = '1'; name = '测试方式一' }, [pscustomobject]@{ id = '2'; name = '测试方式二' }, [pscustomobject]@{ id = '0'; name = '关闭网络' })
            if ($Mode -eq 'five-methods') {
                $channels = @(
                    [pscustomobject]@{ id = '1'; name = '校园网' },
                    [pscustomobject]@{ id = '2'; name = '中国移动' },
                    [pscustomobject]@{ id = '3'; name = '中国电信' },
                    [pscustomobject]@{ id = '4'; name = '中国联通' },
                    [pscustomobject]@{ id = '0'; name = '关闭网络' }
                )
            }
            if ($Mode -eq 'no-channel') { $channels = @([pscustomobject]@{ id = '0'; name = '关闭网络' }) }
            return [pscustomobject]@{ code = 200; data = [pscustomobject]@{ channels = $channels } }
        }
        Assert-True ($Body.pagesign -eq 'secondauth' -and $Body.channel -in @('1', '2')) 'Unsafe second step.'
        if ($Mode -eq 'channel-error') { return [pscustomobject]@{ code = 403; data = [pscustomobject]@{} } }
        if ($Mode -ne 'never-online') { $state.Online = $true }
        return [pscustomobject]@{ code = 200; data = [pscustomobject]@{} }
    }.GetNewClosure()
    [pscustomobject]@{ Session = (New-CampusSession -Transport $transport); State = $state }
}

Test-Case 'First login asks for real channel then verifies online' {
    $test = New-TestSession
    $profile = New-TestProfile
    $result = Invoke-CampusSignIn $test.Session $profile {
        param($channels)
        Assert-True ($channels.Count -eq 2 -and @($channels | Where-Object Id -eq '0').Count -eq 0) 'Unsafe channel shown.'
        '2'
    }
    Assert-True ($result -eq 'Connected' -and $profile.ChannelId -eq '2' -and $profile.ChannelName -eq '测试方式二') 'Choice not remembered.'
    Assert-True (@($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 2) 'Wrong number of login submissions.'
}
Test-Case 'Next login reuses saved channel without asking' {
    $test = New-TestSession
    $profile = New-TestProfile '1'
    $result = Invoke-CampusSignIn $test.Session $profile { throw 'Selection must not open.' }
    Assert-True ($result -eq 'Connected' -and $profile.ChannelId -eq '1') 'Saved channel not reused.'
}
Test-Case 'User five-method flow selects China Mobile before going online' {
    $test = New-TestSession 'five-methods'
    $profile = New-TestProfile
    $result = Invoke-CampusSignIn $test.Session $profile {
        param($channels)
        Assert-True ($channels.Count -eq 4) 'Shutdown option was not filtered.'
        ($channels | Where-Object Name -CEQ '中国移动').Id
    }
    $logins = @($test.State.Calls | Where-Object Path -eq '/api/v1/login')
    Assert-True ($result -eq 'Connected' -and $profile.ChannelName -eq '中国移动') 'China Mobile was not remembered.'
    Assert-True ($logins.Count -eq 2 -and $logins[1].Body.channel -eq '2' -and $logins[1].Body.pagesign -eq 'secondauth') 'Mobile second step not submitted.'
    Assert-True ($test.State.PreChecks -eq 2) 'Online confirmation was skipped.'
}
Test-Case 'Already online makes zero login submissions' {
    $test = New-TestSession 'online'
    $result = Invoke-CampusSignIn $test.Session (New-TestProfile) { throw 'Unexpected selection.' }
    Assert-True ($result -eq 'AlreadyOnline' -and @($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 0) 'Redundant authentication.'
}
Test-Case 'Wrong password stops after one request' {
    $test = New-TestSession 'bad-password'
    Assert-Throws { Invoke-CampusSignIn $test.Session (New-TestProfile) { throw 'Unexpected selection.' } } '学校未*'
    Assert-True (@($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 1) 'Password retried.'
}
Test-Case 'Cancel selection does not submit second step' {
    $test = New-TestSession
    $result = Invoke-CampusSignIn $test.Session (New-TestProfile) { return $null }
    Assert-True ($result -eq 'Cancelled' -and @($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 1) 'Cancellation ignored.'
}
Test-Case 'Changed channel list requires selection again' {
    $test = New-TestSession
    $profile = New-TestProfile 'old-channel'
    $result = Invoke-CampusSignIn $test.Session $profile { '2' }
    Assert-True ($result -eq 'Connected' -and $profile.ChannelId -eq '2') 'Stale channel not replaced.'
}
Test-Case 'Shutdown channel cannot be chosen' {
    $test = New-TestSession
    Assert-Throws { Invoke-CampusSignIn $test.Session (New-TestProfile) { '0' } } '选中的*'
    Assert-True (@($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 1) 'Shutdown submitted.'
    Assert-Throws { New-CampusLoginBody (New-TestProfile) '192.0.2.1' '0' } '拒绝提交*'
}
Test-Case 'No usable channel fails closed' {
    $test = New-TestSession 'no-channel'
    Assert-Throws { Invoke-CampusSignIn $test.Session (New-TestProfile) { throw 'Unexpected selection.' } } '学校未返回*'
}
Test-Case 'Successful HTTP response alone is not authenticated' {
    $test = New-TestSession 'never-online'
    Assert-Throws { Invoke-CampusSignIn $test.Session (New-TestProfile '1') { throw 'Unexpected selection.' } } '学校已响应*'
    Assert-True (@($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 2) 'Verification retried credentials.'
    Assert-True ($test.State.PreChecks -eq 4) 'Wrong number of status checks.'
}
Test-Case 'Unknown online status stops before login' {
    $test = New-TestSession 'bad-status'
    Assert-Throws { Invoke-CampusSignIn $test.Session (New-TestProfile) { throw 'Unexpected selection.' } } '无法确认学校*'
    Assert-True (@($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 0) 'Unknown state allowed login.'
}
Test-Case 'Single-step portal also verifies online' {
    $test = New-TestSession 'single-step'
    $result = Invoke-CampusSignIn $test.Session (New-TestProfile) { throw 'Unexpected selection.' }
    Assert-True ($result -eq 'Connected' -and @($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 1) 'Single-step flow failed.'
}
Test-Case 'Channel authentication failure is not retried' {
    $test = New-TestSession 'channel-error'
    Assert-Throws { Invoke-CampusSignIn $test.Session (New-TestProfile '1') { throw 'Unexpected selection.' } } '学校未*'
    Assert-True (@($test.State.Calls | Where-Object Path -eq '/api/v1/login').Count -eq 2) 'Channel auth retried.'
}
Test-Case 'Null and empty channel lists follow official single-step behavior' {
    foreach ($mode in @('single-step-null', 'single-step-empty')) {
        $test = New-TestSession $mode
        $result = Invoke-CampusSignIn $test.Session (New-TestProfile) { throw 'Unexpected selection.' }
        Assert-True ($result -eq 'Connected') 'Empty channel response was misclassified.'
    }
}
Test-Case 'DPAPI encrypts entire profile and supports atomic replacement' {
    $directory = Join-Path $PSScriptRoot ('..\.local\test-' + [guid]::NewGuid().ToString('N'))
    $path = Join-Path $directory 'dummy.bin'
    try {
        $profile = New-TestProfile '2'
        $resolvedDirectory = [IO.Path]::GetFullPath($directory)
        $expectedParent = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\.local')) + [IO.Path]::DirectorySeparatorChar
        Assert-True ($resolvedDirectory.StartsWith($expectedParent, [StringComparison]::OrdinalIgnoreCase)) 'Test path escaped workspace .local.'
        Save-CampusProfile $profile $path
        $raw = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($path))
        Assert-True (-not $raw.Contains($profile.Password) -and -not $raw.Contains($profile.UserName)) 'Plaintext persisted.'
        $read = Read-CampusProfile $path
        Assert-True ($read.Password -ceq $profile.Password -and $read.ChannelId -eq '2') 'DPAPI round trip failed.'
        $profile.ChannelId = '1'
        Save-CampusProfile $profile $path
        Assert-True ((Read-CampusProfile $path).ChannelId -eq '1') 'Atomic replacement failed.'
        [IO.File]::WriteAllBytes($path, [byte[]]@(1, 2, 3))
        Assert-Throws { Read-CampusProfile $path } '无法读取本机*'
        Assert-True ($null -eq (Read-CampusProfile (Join-Path $directory 'absent.bin'))) 'Absent profile not null.'
    } finally {
        if ([IO.Directory]::Exists($directory)) { Remove-Item -LiteralPath $directory -Recurse -Force }
    }
}
Test-Case 'Only three fixed campus endpoints are accepted' {
    $test = New-TestSession
    Assert-Throws { Invoke-CampusRequest $test.Session 'http://example.invalid/login' @{} }
    Assert-Throws { Invoke-CampusRequest $test.Session '/api/v1/logout' @{} }
    Assert-True ($test.State.Calls.Count -eq 0) 'Invalid route was invoked.'
}
Test-Case 'Wi-Fi invalid names rejected without connecting' {
    Assert-Throws { Connect-CampusWifi 'bad"name' } 'Wi-Fi 配置*'
}
Test-Case 'All PowerShell files parse on Windows PowerShell 5.1' {
    foreach ($file in Get-ChildItem (Join-Path $PSScriptRoot '..') -File -Recurse -Include *.ps1,*.psm1 | Where-Object FullName -NotMatch '\\.local\\') {
        $tokens = $null
        $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
        Assert-True ($errors.Count -eq 0) ('Syntax error in ' + $file.Name)
    }
}
Write-Host ('All ' + $script:passed + ' tests passed. No real account used; no school login sent.')
