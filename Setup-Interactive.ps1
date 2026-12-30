$ErrorActionPreference = 'Stop'

$scriptDir = $PSScriptRoot
$configPath = Join-Path $scriptDir 'config.json'
$enginePath = Join-Path $scriptDir 'RepoAuto.ps1'

function Write-Step {
    param([string]$Text)
    Write-Host ''
    Write-Host ('==== ' + $Text + ' ====') -ForegroundColor Cyan
}

function Read-DefaultText {
    param([string]$Prompt, [string]$Default = '')
    $suffix = if ($Default) { ' [' + $Default + ']' } else { '' }
    $value = Read-Host ($Prompt + $suffix)
    if ([string]::IsNullOrWhiteSpace($value)) {
        return $Default
    }
    return $value.Trim()
}

function Read-BinaryDecision {
    param(
        [string]$Question,
        [string]$OneMeaning,
        [string]$ZeroMeaning,
        [int]$Default = 1
    )
    Write-Host ''
    Write-Host $Question
    Write-Host ('  1 = ' + $OneMeaning)
    Write-Host ('  0 = ' + $ZeroMeaning)
    while ($true) {
        $value = (Read-DefaultText -Prompt ('请选择 1 或 0（直接回车采用推荐值 ' + $Default + '）') -Default ([string]$Default)).Trim()
        if ($value -eq '1') { return $true }
        if ($value -eq '0') { return $false }
        Write-Host '只能输入 1 或 0。' -ForegroundColor Yellow
    }
}

function Read-TimeValue {
    param([string]$Prompt, [string]$Default)
    while ($true) {
        $text = Read-DefaultText -Prompt $Prompt -Default $Default
        $parsed = [datetime]::MinValue
        if ([datetime]::TryParseExact(
                $text,
                'HH:mm',
                [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::None,
                [ref]$parsed)) {
            return $parsed.TimeOfDay
        }
        Write-Host '时间格式应为 HH:mm，例如 15:03。' -ForegroundColor Yellow
    }
}

function Resolve-SelectedProgram {
    param([string]$InputPath)
    $expanded = [Environment]::ExpandEnvironmentVariables($InputPath.Trim().Trim('"'))
    if (-not (Test-Path -LiteralPath $expanded -PathType Leaf)) {
        throw "文件不存在: $expanded"
    }
    $extension = [IO.Path]::GetExtension($expanded).ToLowerInvariant()
    if ($extension -eq '.lnk') {
        $shell = New-Object -ComObject WScript.Shell
        try {
            $link = $shell.CreateShortcut($expanded)
            $target = [Environment]::ExpandEnvironmentVariables([string]$link.TargetPath)
        }
        finally {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
        }
        if ([string]::IsNullOrWhiteSpace($target) -or -not (Test-Path -LiteralPath $target -PathType Leaf)) {
            throw "快捷方式目标不存在或无效: $expanded"
        }
        return [pscustomobject]@{
            ShortcutPath = [IO.Path]::GetFullPath($expanded)
            ExecutablePath = [IO.Path]::GetFullPath($target)
        }
    }
    if ($extension -eq '.exe') {
        return [pscustomobject]@{
            ShortcutPath = ''
            ExecutablePath = [IO.Path]::GetFullPath($expanded)
        }
    }
    throw '请选择 .lnk 快捷方式或 .exe 程序。'
}

Write-Host ''
Write-Host '国债逆回购自动唤醒助手 - 交互式安装' -ForegroundColor Green
Write-Host ''
Write-Host '开始前请确认：' -ForegroundColor Yellow
Write-Host '1. 已从同花顺官网下载并安装桌面版“独立交易”（不是手机同花顺 APP）。'
Write-Host '   官方下载地址：https://download.10jqka.com.cn/dljy/'
Write-Host '2. 已手动启动并登录过独立交易。'
Write-Host '3. 独立交易必须支持自动登录，并且已经确认能自动登录成功。'
Write-Host '4. 已在软件中设置并启用国债逆回购/通用回购自动条件单。'
Write-Host '5. 已复制桌面“独立交易”快捷方式的完整地址，下一步会要求粘贴。'
Write-Host '6. Windows 系统时间和时区必须准确，请使用当前登录的管理员账号运行安装器。'
Write-Host '7. 不要关机、重启或注销；长时间放置请保持休眠，休眠写入硬盘后几乎完全断电。'
Write-Host ''
Write-Host '安装会修改 Windows 任务计划、电源方案和部分系统策略。'
Write-Host '请确认你理解 README 中的安全提示后再继续。'

Write-Step '1. 启用系统休眠（必须）'
$enableHibernation = Read-BinaryDecision `
    -Question '是否启用 Windows 系统休眠？没有休眠，自动唤醒和合盖恢复无法可靠工作。' `
    -OneMeaning '立即启用系统休眠并继续安装（必须，推荐）' `
    -ZeroMeaning '不启用，退出安装' `
    -Default 1
if (-not $enableHibernation) {
    Write-Host '系统休眠必须启用，安装已退出，未修改任何系统设置。' -ForegroundColor Yellow
    exit 2
}

Write-Step '2. 设置交易时间'
$targetTime = Read-TimeValue -Prompt '自动委托或目标操作发生的时间（HH:mm）' -Default '15:03'
$advanceMinutes = 2
$closeDelayMinutes = 2
$networkLeadMinutes = 1
Write-Host '已固定：目标前 2 分钟启动软件，目标后 2 分钟关闭，启动前再提前 1 分钟唤醒电脑。'

$baseDate = [datetime]'2000-01-01'
$targetAt = $baseDate.Add($targetTime)
$openAt = $targetAt.AddMinutes(-1 * $advanceMinutes)
$closeAt = $targetAt.AddMinutes($closeDelayMinutes)
if ($openAt.Date -ne $baseDate.Date -or $closeAt.Date -ne $baseDate.Date) {
    throw '时间太接近午夜，启动/关闭时间跨越了日期，请调整分钟数。'
}
if ($closeAt -le $openAt) {
    throw '关闭时间必须晚于启动时间。'
}
$precheckAt = $openAt.AddMinutes(-2)

Write-Step '3. 选择交易软件快捷方式'
Write-Host '请粘贴同花顺桌面版“独立交易”的快捷方式地址，不是同花顺手机 APP。'
$launchSteps = New-Object System.Collections.Generic.List[object]
while ($true) {
    $pathInput = Read-DefaultText -Prompt '请复制“独立交易”快捷方式的完整地址并粘贴（.lnk）'
    if ([Console]::IsInputRedirected -and [string]::IsNullOrWhiteSpace($pathInput)) {
        throw '检测到非交互输入已结束，未提供程序路径。'
    }
    try {
        $resolved = Resolve-SelectedProgram -InputPath $pathInput
        break
    }
    catch {
        Write-Host $_.Exception.Message -ForegroundColor Yellow
    }
}
$sourceForName = if ($resolved.ShortcutPath) { $resolved.ShortcutPath } else { $resolved.ExecutablePath }
$name = [IO.Path]::GetFileNameWithoutExtension($sourceForName)
$launchSteps.Add([ordered]@{
        name = $name
        shortcutPath = $resolved.ShortcutPath
        fallbackExecutablePath = $resolved.ExecutablePath
        waitAfterSeconds = 0
        closeOnFinish = $true
})
Write-Host ('已识别程序: ' + $resolved.ExecutablePath) -ForegroundColor DarkGray

Write-Step '4. 电池与唤醒'
$enableWake = Read-BinaryDecision `
    -Question '是否允许电脑在充电和未充电时都能被定时唤醒？' `
    -OneMeaning '允许，充电和未充电时都可以自动唤醒（推荐）' `
    -ZeroMeaning '不修改现有唤醒设置' `
    -Default 1

Write-Step '5. 自动锁屏和唤醒密码'
$keepLockProtection = Read-BinaryDecision `
    -Question '是否保留 Windows 的闲置自动锁屏和唤醒后密码保护？' `
    -OneMeaning '保留保护（推荐、更安全）' `
    -ZeroMeaning '关闭保护，便于无人值守，但会降低电脑物理安全' `
    -Default 1
$preventIdleLock = -not $keepLockProtection

Write-Step '6. 合盖和短按电源按钮动作'
$lidHibernate = Read-BinaryDecision `
    -Question '合上笔记本盖子时，是否直接进入休眠？' `
    -OneMeaning '合盖进入休眠（推荐，最省电）' `
    -ZeroMeaning '不修改现有合盖动作' `
    -Default 1
$buttonHibernate = Read-BinaryDecision `
    -Question '短按一次电源按钮时，是否直接进入休眠？' `
    -OneMeaning '短按电源进入休眠（推荐，最省电）' `
    -ZeroMeaning '不修改现有电源按钮动作' `
    -Default 1
$lidAction = if ($lidHibernate) { 'Hibernate' } else { 'Keep' }
$buttonAction = if ($buttonHibernate) { 'Hibernate' } else { 'Keep' }

Write-Step '7. 空闲自动睡眠和休眠'
$sleepMinutes = 30
$hibernateMinutes = 60
$configureTimeouts = Read-BinaryDecision `
    -Question '是否采用推荐的空闲设置：30 分钟后自动睡眠，60 分钟后自动休眠？' `
    -OneMeaning '启用 30 分钟睡眠、60 分钟休眠（推荐）' `
    -ZeroMeaning '不修改现有空闲睡眠/休眠时间' `
    -Default 1

$horizonYears = 10
$maintenanceTime = '12:00'

Write-Step '8. 确认配置'
Write-Host '系统休眠:       启用'
Write-Host ('目标时间:       ' + $targetAt.ToString('HH:mm'))
Write-Host ('电脑唤醒:       ' + $openAt.AddMinutes(-1 * $networkLeadMinutes).ToString('HH:mm') + '（提前 1 分钟）')
Write-Host ('启动软件:       ' + $openAt.ToString('HH:mm') + '（目标前 2 分钟）')
Write-Host ('关闭软件:       ' + $closeAt.ToString('HH:mm') + '（目标后 2 分钟）')
Write-Host ('交易程序:       ' + $launchSteps[0].name)
Write-Host ('快捷方式目标:   ' + $launchSteps[0].fallbackExecutablePath)
Write-Host ('充电和未充电唤醒: ' + $(if ($enableWake) { '允许自动唤醒' } else { '不修改' }))
Write-Host ('闲置锁屏和密码:   ' + $(if ($preventIdleLock) { '关闭保护，便于无人值守' } else { '保留现有保护' }))
Write-Host ('合盖动作:       ' + $(if ($lidHibernate) { '休眠' } else { '保持原设置' }))
Write-Host ('电源按钮动作:   ' + $(if ($buttonHibernate) { '休眠' } else { '保持原设置' }))
Write-Host ('空闲超时:       ' + $(if ($configureTimeouts) { '30 分钟睡眠 / 60 分钟休眠' } else { '保持原设置' }))
Write-Host '自动排程:       周一至周五、跳过固定休市日、10 年滚动并自动续期'
Write-Host ''
$confirmed = Read-BinaryDecision `
    -Question '以上信息是否正确并开始安装？' `
    -OneMeaning '确认写入配置并开始安装' `
    -ZeroMeaning '取消，不修改系统' `
    -Default 1
if (-not $confirmed) {
    Write-Host '已取消，未写入配置，也未修改系统。' -ForegroundColor Yellow
    exit 2
}

$ledger = [ordered]@{
    schemaVersion = 2
    timeZoneId = [TimeZoneInfo]::Local.Id
    launchSteps = @($launchSteps | ForEach-Object { $_ })
    precheckTime = $precheckAt.ToString('HH:mm')
    openTime = $openAt.ToString('HH:mm')
    closeTime = $closeAt.ToString('HH:mm')
    wakeLeadSeconds = $networkLeadMinutes * 60
    maxOpenDelaySeconds = 90
    forceCloseAfterSeconds = 5
    enableHibernation = $enableHibernation
    enableWakeTimersOnBattery = $enableWake
    preventAutomaticIdleLock = $preventIdleLock
    lidCloseAction = $lidAction
    powerButtonAction = $buttonAction
    configureIdleTimeouts = $configureTimeouts
    autoSleepAfterSeconds = $sleepMinutes * 60
    autoHibernateAfterSeconds = $hibernateMinutes * 60
    scheduleHorizonYears = $horizonYears
    maintenanceTime = $maintenanceTime
    taskFolder = 'RepoAuto-BondRepo'
}
[IO.File]::WriteAllText(
    $configPath,
    ($ledger | ConvertTo-Json -Depth 8),
    (New-Object System.Text.UTF8Encoding($false))
)
Write-Host ('已写入: ' + $configPath) -ForegroundColor Green

Write-Step '9. 安装 Windows 任务与电源设置'
$powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
& $powerShell -NoLogo -NoProfile -ExecutionPolicy Bypass -File $enginePath -Action Install -ConfigPath $configPath
if ($LASTEXITCODE -ne 0) {
    throw "安装失败，退出码 $LASTEXITCODE。请查看上方错误信息。"
}
Write-Host ''
Write-Host '安装完成。建议立即运行 status.cmd 和 DryRun 检查。' -ForegroundColor Green
