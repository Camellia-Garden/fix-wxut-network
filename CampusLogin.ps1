#requires -Version 5.1
[CmdletBinding()]
param([switch]$Configure, [switch]$Forget, [switch]$CheckOnly, [switch]$UiSmokeTest)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    Write-Host '请使用 Start-CampusLogin.cmd（Windows PowerShell 5.1）启动。'
    exit 1
}
Import-Module (Join-Path $PSScriptRoot 'CampusLogin.Core.psm1') -Force
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

function Show-CampusMessage {
    param([string]$Message, [switch]$Failure)
    $icon = if ($Failure) { 'Warning' } else { 'Information' }
    [void][Windows.Forms.MessageBox]::Show($Message, '校园网一键登录', 'OK', $icon)
}

function New-LoginForm {
    param([string]$Title, [int]$Height = 360)
    $form = New-Object Windows.Forms.Form
    $form.Text = $Title
    $form.ClientSize = New-Object Drawing.Size(520, $Height)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.AutoScaleMode = 'Dpi'
    $form.Font = New-Object Drawing.Font('Microsoft YaHei UI', 10)
    return $form
}

function Add-LoginLabel {
    param($Form, [string]$Text, [int]$X, [int]$Y, [int]$Width = 460, [int]$Height = 28)
    $label = New-Object Windows.Forms.Label
    $label.Text = $Text
    $label.SetBounds($X, $Y, $Width, $Height)
    $Form.Controls.Add($label)
}

function Show-CampusSetup {
    param($Existing, [switch]$Smoke)
    $form = New-LoginForm '校园网一键登录 · 首次设置 / 修改设置' 415
    Add-LoginLabel $form '只在本机填写；成功认证后记住学校返回的登录方式。' 24 18
    Add-LoginLabel $form '校园网账号' 24 60 115
    $account = New-Object Windows.Forms.TextBox
    $account.SetBounds(145, 57, 345, 30)
    $form.Controls.Add($account)
    Add-LoginLabel $form '密码' 24 106 115
    $password = New-Object Windows.Forms.TextBox
    $password.SetBounds(145, 103, 345, 30)
    $password.UseSystemPasswordChar = $true
    $form.Controls.Add($password)
    Add-LoginLabel $form '可选：需要时连接 Windows 已保存的校园 Wi-Fi 配置' 24 151
    $wifi = New-Object Windows.Forms.ComboBox
    $wifi.SetBounds(24, 181, 466, 30)
    $wifi.DropDownStyle = 'DropDownList'
    $form.Controls.Add($wifi)
    [void]$wifi.Items.Add('不自动切换 Wi-Fi（先手动连接校园网）')
    $profiles = @(Get-CampusWifiProfiles | Sort-Object -Unique)
    foreach ($name in $profiles) { [void]$wifi.Items.Add($name) }
    $wifi.SelectedIndex = 0
    if ($Existing) {
        $account.Text = $Existing.UserName
        $password.AccessibleDescription = '留空以保留原密码；修改账号时必须填写新密码'
        if ($Existing.WifiProfile -and $wifi.Items.Contains($Existing.WifiProfile)) { $wifi.SelectedItem = $Existing.WifiProfile }
    }
    Add-LoginLabel $form '密码以 Windows 用户加密方式保存在本机，凭据不上传仓库。' 24 230 468 28
    Add-LoginLabel $form '修改设置时：账号不变且密码留空会保留原密码。' 24 260 468 28
    $errorLabel = New-Object Windows.Forms.Label
    $errorLabel.ForeColor = [Drawing.Color]::Firebrick
    $errorLabel.SetBounds(24, 295, 466, 28)
    $form.Controls.Add($errorLabel)
    $save = New-Object Windows.Forms.Button
    $save.Text = '保存并连接'
    $save.SetBounds(260, 352, 125, 36)
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = '取消'
    $cancel.SetBounds(399, 352, 90, 36)
    $cancel.DialogResult = 'Cancel'
    $form.Controls.AddRange(@($save, $cancel))
    $form.AcceptButton = $save
    $form.CancelButton = $cancel
    $save.Add_Click({
        $name = $account.Text.Trim()
        $secret = $password.Text
        if (-not $secret -and $Existing -and $name -ceq $Existing.UserName) { $secret = $Existing.Password }
        if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrEmpty($secret)) {
            $errorLabel.Text = '请填写校园网账号和密码。'
            return
        }
        $wifiName = if ($wifi.SelectedIndex -gt 0) { [string]$wifi.SelectedItem } else { '' }
        $form.Tag = [pscustomobject]@{
            Version = 1; UserName = $name; Password = $secret; ChannelId = ''; ChannelName = ''; WifiProfile = $wifiName
        }
        $form.DialogResult = 'OK'
        $form.Close()
    })
    if ($Smoke) {
        $timer = New-Object Windows.Forms.Timer
        $timer.Interval = 2000
        $timer.Add_Tick({
            $timer.Stop()
            $directory = Join-Path $PSScriptRoot '.local'
            [void][IO.Directory]::CreateDirectory($directory)
            $bitmap = New-Object Drawing.Bitmap($form.Width, $form.Height)
            try {
                $form.DrawToBitmap($bitmap, (New-Object Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
                $bitmap.Save((Join-Path $directory 'ui-setup.png'), [Drawing.Imaging.ImageFormat]::Png)
            } finally { $bitmap.Dispose() }
            # Exercise both validation and successful submission using disposable dummy values.
            $save.PerformClick()
            if ([string]::IsNullOrEmpty($errorLabel.Text)) {
                $form.DialogResult = 'Cancel'
                $form.Close()
                return
            }
            $account.Text = 'dummy-ui-account'
            $password.Text = 'dummy-ui-password'
            $save.PerformClick()
        })
        $timer.Start()
    }
    try {
        $result = $form.ShowDialog()
        if ($result -eq 'OK') { return $form.Tag }
    } finally {
        $password.Clear()
        if ($Smoke) { $timer.Dispose() }
        $form.Dispose()
    }
}

function Show-CampusChannels {
    param([object[]]$Channels, [switch]$Smoke)
    $form = New-LoginForm '校园网一键登录 · 选择登录方式' 255
    Add-LoginLabel $form '默认选择“中国移动”，请确认；成功后会自动记住。' 24 22
    $list = New-Object Windows.Forms.ComboBox
    $list.SetBounds(24, 70, 466, 32)
    $list.DropDownStyle = 'DropDownList'
    foreach ($channel in $Channels) { [void]$list.Items.Add($channel.Name) }
    if ($Channels.Count -eq 1) { $list.SelectedIndex = 0 }
    $mobileIndices = @(for ($i = 0; $i -lt $Channels.Count; $i++) { if ($Channels[$i].Name -ceq '中国移动') { $i } })
    if ($mobileIndices.Count -eq 1) { $list.SelectedIndex = $mobileIndices[0] }
    $form.Controls.Add($list)
    Add-LoginLabel $form '这些选项来自学校；取消后不会继续提交登录。' 24 119
    $ok = New-Object Windows.Forms.Button
    $ok.Text = '使用此方式'
    $ok.SetBounds(260, 188, 125, 36)
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = '取消'
    $cancel.SetBounds(399, 188, 90, 36)
    $cancel.DialogResult = 'Cancel'
    $form.Controls.AddRange(@($ok, $cancel))
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel
    $ok.Add_Click({
        if ($list.SelectedIndex -lt 0) { return }
        $form.Tag = [string]$Channels[$list.SelectedIndex].Id
        $form.DialogResult = 'OK'
        $form.Close()
    })
    if ($Smoke) {
        $timer = New-Object Windows.Forms.Timer
        $timer.Interval = 2000
        $timer.Add_Tick({
            $timer.Stop()
            $directory = Join-Path $PSScriptRoot '.local'
            [void][IO.Directory]::CreateDirectory($directory)
            $bitmap = New-Object Drawing.Bitmap($form.Width, $form.Height)
            try {
                $form.DrawToBitmap($bitmap, (New-Object Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
                $bitmap.Save((Join-Path $directory 'ui-channel.png'), [Drawing.Imaging.ImageFormat]::Png)
            } finally { $bitmap.Dispose() }
            $ok.PerformClick()
        })
        $timer.Start()
    }
    try { if ($form.ShowDialog() -eq 'OK') { return $form.Tag } }
    finally { if ($Smoke) { $timer.Dispose() }; $form.Dispose() }
}

$mutex = New-Object Threading.Mutex($false, 'Local\WxutCampusLogin')
$ownsMutex = $false
try {
    try { $ownsMutex = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $ownsMutex = $true }
    if (-not $ownsMutex) { throw '校园网登录工具已在运行，请完成或关闭已有窗口。' }
    if ($UiSmokeTest) {
        $testProfile = Show-CampusSetup -Smoke
        $testChannel = Show-CampusChannels -Channels @(
            [pscustomobject]@{ Id = 'dummy-campus'; Name = '校园网' },
            [pscustomobject]@{ Id = 'dummy-mobile'; Name = '中国移动' },
            [pscustomobject]@{ Id = 'dummy-telecom'; Name = '中国电信' },
            [pscustomobject]@{ Id = 'dummy-unicom'; Name = '中国联通' }
        ) -Smoke
        if ($null -eq $testProfile -or $testProfile.UserName -ne 'dummy-ui-account' -or $testChannel -ne 'dummy-mobile') {
            throw 'UI interaction test failed.'
        }
        $testProfile = $null
        Write-Host 'UI smoke test completed: validation, submission, channel selection. No credentials saved or sent to school.'
        exit 0
    }
    if ($Forget) {
        $answer = [Windows.Forms.MessageBox]::Show('删除本机保存的账号、密码和登录方式？不会注销当前校园网。', '清除校园网设置', 'YesNo', 'Question')
        if ($answer -eq 'Yes') {
            $path = Get-CampusProfilePath
            if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
            Show-CampusMessage '已清除本机设置。下次运行时重新填写即可。'
        }
        exit 0
    }
    $session = New-CampusSession
    if ($CheckOnly) {
        $status = Get-CampusStatus $session
        [pscustomobject]@{ PortalReachable = $true; Authenticated = $status.Online } | ConvertTo-Json -Compress
        exit 0
    }
    $profile = $null
    try { $profile = Read-CampusProfile } catch { if (-not $Configure) { throw } }
    $changed = $false
    if ($Configure -or $null -eq $profile) {
        $profile = Show-CampusSetup $profile
        if ($null -eq $profile) { exit 0 }
        $changed = $true
    }
    Write-Host '正在检查校园网认证状态……'
    try { $status = Get-CampusStatus $session } catch {
        if ($profile -and $profile.WifiProfile) {
            Write-Host '正在连接你保存的校园 Wi-Fi……'
            Connect-CampusWifi $profile.WifiProfile
            $status = $null
            for ($attempt = 0; $attempt -lt 4; $attempt++) {
                Start-Sleep -Seconds 2
                try { $status = Get-CampusStatus $session; break } catch {}
            }
            if ($null -eq $status) { throw '已请求连接校园 Wi-Fi，但仍无法访问认证接口。请检查 Wi-Fi 和信号后重新运行。' }
        } else {
            throw '无法访问校园网。请先连接校园 Wi-Fi / 网线，或运行 Configure-CampusLogin.cmd 选择已保存的 Wi-Fi。'
        }
    }
    if ($status.Online) {
        if ($changed) {
            Save-CampusProfile $profile
            Show-CampusMessage '当前已通过校园网认证。新设置已加密保存在本机；下次需要登录时校验凭据并选择登录方式。'
        } else { Show-CampusMessage '当前已通过校园网认证，可以正常使用。' }
        exit 0
    }
    Write-Host '正在向学校提交登录；首次认证可能需要选择登录方式……'
    $result = Invoke-CampusSignIn -Session $session -Profile $profile -SelectChannel { param($channels) Show-CampusChannels $channels }
    if ($result -eq 'Cancelled') { exit 0 }
    Save-CampusProfile $profile
    Show-CampusMessage '已确认通过校园网认证！设置已加密保存在本机，下次双击即可连接。'
    exit 0
} catch {
    $safeMessages = @('无法读取本机', '校园网接口', '学校未', '学校返回', '无法确认学校', '拒绝提交', '选中的', '学校已', '保存的 Wi-Fi', 'Wi-Fi 配置', '无法连接保存', '校园网登录工具', '已请求连接', '无法访问校园网')
    $message = [string]$_.Exception.Message
    if (-not @($safeMessages | Where-Object { $message.StartsWith($_) }).Count) {
        $message = '工具运行失败，请使用 Windows PowerShell 5.1，并检查本机凭据目录是否可写。可运行 Configure-CampusLogin.cmd 重新设置。'
    }
    if ($CheckOnly -or $UiSmokeTest) { Write-Host $message } else { Show-CampusMessage $message -Failure }
    exit 1
} finally {
    $profile = $null
    if ($ownsMutex) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
