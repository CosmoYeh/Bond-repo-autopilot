[CmdletBinding()]
param(
    [ValidateSet('Run', 'Precheck', 'Maintain', 'Install', 'Uninstall', 'Status', 'DryRun', 'Probe', 'EnableWake', 'DisableIdleLock', 'SleepActions', 'SelfTest')]
    [string]$Action = 'Status',

    [ValidateSet('Auto', 'Awake', 'Asleep')]
    [string]$InitialState = 'Auto',

    [string]$ConfigPath
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $PSScriptRoot 'config.json'
}

$script:ConfigPath = [IO.Path]::GetFullPath($ConfigPath)
$script:ScriptPath = [IO.Path]::GetFullPath($PSCommandPath)
$script:ScriptDir = Split-Path -Parent $script:ScriptPath
$script:Config = $null
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:HolidayRuleEndYear = 2099
$script:FixedRestRangeCache = @{}

# The 2026 and 2027 exchange notices include additional weekdays around the
# statutory festival dates. Later years are calculated from the perpetual
# statutory-holiday rules in Get-FixedRestRangesForYear.
$script:OfficialClosureRanges = @(
    @('2026-01-01', '2026-01-03'),
    @('2026-02-15', '2026-02-23'),
    @('2026-04-04', '2026-04-06'),
    @('2026-05-01', '2026-05-05'),
    @('2026-06-19', '2026-06-21'),
    @('2026-09-25', '2026-09-27'),
    @('2026-10-01', '2026-10-07'),
    @('2027-01-01', '2027-01-03'),
    @('2027-02-05', '2027-02-13'),
    @('2027-04-03', '2027-04-05'),
    @('2027-05-01', '2027-05-05'),
    @('2027-06-09', '2027-06-09'),
    @('2027-09-15', '2027-09-15'),
    @('2027-10-01', '2027-10-07')
)

# Lunar year encoding, one value per lunar year from 1900 through 2099.
# Low 4 bits: leap month (0 means none); bits 4-15: length of months 12-1;
# bit 16: leap-month length. This standard table is used offline to calculate
# lunar festival dates without yearly maintenance.
$script:LunarYearInfo = @(
    0x04bd8, 0x04ae0, 0x0a570, 0x054d5, 0x0d260, 0x0d950, 0x16554, 0x056a0, 0x09ad0, 0x055d2,
    0x04ae0, 0x0a5b6, 0x0a4d0, 0x0d250, 0x1d255, 0x0b540, 0x0d6a0, 0x0ada2, 0x095b0, 0x14977,
    0x04970, 0x0a4b0, 0x0b4b5, 0x06a50, 0x06d40, 0x1ab54, 0x02b60, 0x09570, 0x052f2, 0x04970,
    0x06566, 0x0d4a0, 0x0ea50, 0x16a95, 0x05ad0, 0x02b60, 0x186e3, 0x092e0, 0x1c8d7, 0x0c950,
    0x0d4a0, 0x1d8a6, 0x0b550, 0x056a0, 0x1a5b4, 0x025d0, 0x092d0, 0x0d2b2, 0x0a950, 0x0b557,
    0x06ca0, 0x0b550, 0x15355, 0x04da0, 0x0a5b0, 0x14573, 0x052b0, 0x0a9a8, 0x0e950, 0x06aa0,
    0x0aea6, 0x0ab50, 0x04b60, 0x0aae4, 0x0a570, 0x05260, 0x0f263, 0x0d950, 0x05b57, 0x056a0,
    0x096d0, 0x04dd5, 0x04ad0, 0x0a4d0, 0x0d4d4, 0x0d250, 0x0d558, 0x0b540, 0x0b6a0, 0x195a6,
    0x095b0, 0x049b0, 0x0a974, 0x0a4b0, 0x0b27a, 0x06a50, 0x06d40, 0x0af46, 0x0ab60, 0x09570,
    0x04af5, 0x04970, 0x064b0, 0x074a3, 0x0ea50, 0x06b58, 0x05ac0, 0x0ab60, 0x096d5, 0x092e0,
    0x0c960, 0x0d954, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7, 0x025d0, 0x092d0, 0x0cab5,
    0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0, 0x15176, 0x052b0, 0x0a930,
    0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0, 0x0d260, 0x0ea65, 0x0d530,
    0x05aa0, 0x076a3, 0x096d0, 0x04afb, 0x04ad0, 0x0a4d0, 0x1d0b6, 0x0d250, 0x0d520, 0x0dd45,
    0x0b5a0, 0x056d0, 0x055b2, 0x049b0, 0x0a577, 0x0a4b0, 0x0aa50, 0x1b255, 0x06d20, 0x0ada0,
    0x14b63, 0x09370, 0x049f8, 0x04970, 0x064b0, 0x168a6, 0x0ea50, 0x06aa0, 0x1a6c4, 0x0aae0,
    0x092e0, 0x0d2e3, 0x0c960, 0x0d557, 0x0d4a0, 0x0da50, 0x05d55, 0x056a0, 0x0a6d0, 0x055d4,
    0x052d0, 0x0a9b8, 0x0a950, 0x0b4a0, 0x0b6a6, 0x0ad50, 0x055a0, 0x0aba4, 0x0a5b0, 0x052b0,
    0x0b273, 0x06930, 0x07337, 0x06aa0, 0x0ad50, 0x14b55, 0x04b60, 0x0a570, 0x054e4, 0x0d160,
    0x0e968, 0x0d520, 0x0daa0, 0x16aa6, 0x056d0, 0x04ae0, 0x0a9d4, 0x0a2d0, 0x0d150, 0x0f252
)

function Read-JsonFile {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "File not found: $Path"
    }

    $text = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($text)) {
        throw "JSON file is empty: $Path"
    }

    return ($text | ConvertFrom-Json)
}

function Write-JsonFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Value
    )

    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) {
        [void](New-Item -ItemType Directory -Path $parent -Force)
    }

    $json = $Value | ConvertTo-Json -Depth 8
    [IO.File]::WriteAllText($Path, $json, $script:Utf8NoBom)
}

function Get-DataPath {
    param([Parameter(Mandatory = $true)][string[]]$ChildPath)

    $parts = @($script:ScriptDir, 'data') + $ChildPath
    return [IO.Path]::Combine([string[]]$parts)
}

function Write-Log {
    param(
        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string]$Level = 'INFO',
        [Parameter(Mandatory = $true)][string]$Event,
        [hashtable]$Data = @{}
    )

    try {
        $now = Get-Date
        $logDir = Get-DataPath @('logs')
        if (-not (Test-Path -LiteralPath $logDir)) {
            [void](New-Item -ItemType Directory -Path $logDir -Force)
        }

        $record = [ordered]@{
            time   = $now.ToString('o')
            level  = $Level
            event  = $Event
        }
        foreach ($key in $Data.Keys) {
            $record[$key] = $Data[$key]
        }

        $line = ($record | ConvertTo-Json -Depth 8 -Compress) + [Environment]::NewLine
        $logPath = Join-Path $logDir ($now.ToString('yyyy-MM-dd') + '.jsonl')
        [IO.File]::AppendAllText($logPath, $line, $script:Utf8NoBom)
    }
    catch {
        # Logging must never be the reason a scheduled wake fails.
    }
}

function Get-RepoConfig {
    $cfg = Read-JsonFile -Path $script:ConfigPath
    $required = @(
        'timeZoneId', 'launchSteps', 'precheckTime',
        'openTime', 'closeTime', 'wakeLeadSeconds', 'maxOpenDelaySeconds', 'forceCloseAfterSeconds',
        'taskFolder', 'enableHibernation', 'enableWakeTimersOnBattery', 'preventAutomaticIdleLock',
        'lidCloseAction', 'powerButtonAction', 'configureIdleTimeouts',
        'autoSleepAfterSeconds', 'autoHibernateAfterSeconds',
        'scheduleHorizonYears', 'maintenanceTime'
    )
    foreach ($name in $required) {
        if ($null -eq $cfg.PSObject.Properties[$name]) {
            throw "Missing config property: $name"
        }
    }
    return $cfg
}

function ConvertTo-DateTimeLocal {
    param(
        [Parameter(Mandatory = $true)][string]$Date,
        [Parameter(Mandatory = $true)][string]$Time
    )

    $text = "$Date $Time"
    $parsed = [datetime]::MinValue
    $ok = [datetime]::TryParseExact(
        $text,
        'yyyy-MM-dd HH:mm',
        [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None,
        [ref]$parsed
    )
    if (-not $ok) {
        throw "Invalid date/time: $text"
    }
    return $parsed
}

function Get-WakeDateTime {
    param([Parameter(Mandatory = $true)][datetime]$Date)

    $leadSeconds = [int]$script:Config.wakeLeadSeconds
    if ($leadSeconds -lt 0 -or $leadSeconds -gt 21600) {
        throw 'wakeLeadSeconds must be between 0 and 21600 seconds.'
    }
    $openAt = ConvertTo-DateTimeLocal `
        -Date $Date.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) `
        -Time $script:Config.openTime
    return $openAt.AddSeconds(-1 * $leadSeconds)
}

function Get-LunarLeapMonth {
    param([Parameter(Mandatory = $true)][int]$Year)
    return ($script:LunarYearInfo[$Year - 1900] -band 0x0f)
}

function Get-LunarLeapDays {
    param([Parameter(Mandatory = $true)][int]$Year)
    $info = $script:LunarYearInfo[$Year - 1900]
    if (($info -band 0x0f) -eq 0) {
        return 0
    }
    if (($info -band 0x10000) -ne 0) {
        return 30
    }
    return 29
}

function Get-LunarMonthDays {
    param(
        [Parameter(Mandatory = $true)][int]$Year,
        [Parameter(Mandatory = $true)][int]$Month
    )

    $info = $script:LunarYearInfo[$Year - 1900]
    if (($info -band (0x8000 -shr ($Month - 1))) -ne 0) {
        return 30
    }
    return 29
}

function Get-LunarYearDays {
    param([Parameter(Mandatory = $true)][int]$Year)

    $days = 348
    $info = $script:LunarYearInfo[$Year - 1900]
    for ($month = 1; $month -le 12; $month++) {
        if (($info -band (0x8000 -shr ($month - 1))) -ne 0) {
            $days++
        }
    }
    if ((Get-LunarLeapMonth -Year $Year) -ne 0) {
        $days += Get-LunarLeapDays -Year $Year
    }
    return $days
}

function ConvertFrom-LunarDate {
    param(
        [Parameter(Mandatory = $true)][int]$Year,
        [Parameter(Mandatory = $true)][int]$Month,
        [Parameter(Mandatory = $true)][int]$Day
    )

    if ($Year -lt 1900 -or $Year -gt 2099) {
        throw "Lunar year is outside the built-in table: $Year"
    }
    if ($Month -lt 1 -or $Month -gt 12 -or $Day -lt 1 -or $Day -gt (Get-LunarMonthDays -Year $Year -Month $Month)) {
        throw "Invalid lunar date: $Year-$Month-$Day"
    }

    $offset = 0
    for ($cursorYear = 1900; $cursorYear -lt $Year; $cursorYear++) {
        $offset += Get-LunarYearDays -Year $cursorYear
    }

    $leapMonth = Get-LunarLeapMonth -Year $Year
    for ($cursorMonth = 1; $cursorMonth -lt $Month; $cursorMonth++) {
        $offset += Get-LunarMonthDays -Year $Year -Month $cursorMonth
        if ($cursorMonth -eq $leapMonth) {
            $offset += Get-LunarLeapDays -Year $Year
        }
    }
    $offset += $Day - 1
    return ([datetime]'1900-01-31').AddDays($offset)
}

function Get-QingmingDate {
    param([Parameter(Mandatory = $true)][int]$Year)

    if ($Year -lt 2000 -or $Year -gt 2099) {
        throw "Qingming rule is outside the supported range: $Year"
    }
    $shortYear = $Year - 2000
    $day = [int]([Math]::Floor($shortYear * 0.2422 + 4.81) - [Math]::Floor($shortYear / 4))
    return [datetime]::new($Year, 4, $day)
}

function Get-FixedRestRangesForYear {
    param([Parameter(Mandatory = $true)][int]$Year)

    $cacheKey = [string]$Year
    if ($script:FixedRestRangeCache.ContainsKey($cacheKey)) {
        return $script:FixedRestRangeCache[$cacheKey]
    }

    $ranges = New-Object System.Collections.Generic.List[object]
    $format = [Globalization.CultureInfo]::InvariantCulture

    $newYear = [datetime]::new($Year, 1, 1)
    $ranges.Add(@($newYear.ToString('yyyy-MM-dd', $format), $newYear.ToString('yyyy-MM-dd', $format)))

    $lunarNewYear = ConvertFrom-LunarDate -Year $Year -Month 1 -Day 1
    $springStart = $lunarNewYear.AddDays(-1)
    $springEnd = $lunarNewYear.AddDays(2)
    $ranges.Add(@($springStart.ToString('yyyy-MM-dd', $format), $springEnd.ToString('yyyy-MM-dd', $format)))

    $qingming = Get-QingmingDate -Year $Year
    $ranges.Add(@($qingming.ToString('yyyy-MM-dd', $format), $qingming.ToString('yyyy-MM-dd', $format)))

    $mayStart = [datetime]::new($Year, 5, 1)
    $mayEnd = [datetime]::new($Year, 5, 2)
    $ranges.Add(@($mayStart.ToString('yyyy-MM-dd', $format), $mayEnd.ToString('yyyy-MM-dd', $format)))

    $dragonBoat = ConvertFrom-LunarDate -Year $Year -Month 5 -Day 5
    $ranges.Add(@($dragonBoat.ToString('yyyy-MM-dd', $format), $dragonBoat.ToString('yyyy-MM-dd', $format)))

    $midAutumn = ConvertFrom-LunarDate -Year $Year -Month 8 -Day 15
    $ranges.Add(@($midAutumn.ToString('yyyy-MM-dd', $format), $midAutumn.ToString('yyyy-MM-dd', $format)))

    $octoberStart = [datetime]::new($Year, 10, 1)
    $octoberEnd = [datetime]::new($Year, 10, 3)
    $ranges.Add(@($octoberStart.ToString('yyyy-MM-dd', $format), $octoberEnd.ToString('yyyy-MM-dd', $format)))

    $result = $ranges.ToArray()
    $script:FixedRestRangeCache[$cacheKey] = $result
    return $result
}

function Test-DateInRestRanges {
    param(
        [Parameter(Mandatory = $true)][string]$DateKey,
        [Parameter(Mandatory = $true)][object[]]$Ranges
    )
    foreach ($range in $Ranges) {
        if ($DateKey -ge $range[0] -and $DateKey -le $range[1]) {
            return $true
        }
    }
    return $false
}

function Test-GuaranteedRestDay {
    param([Parameter(Mandatory = $true)][datetime]$Date)

    $day = $Date.Date
    if ($day.DayOfWeek -eq [DayOfWeek]::Saturday -or $day.DayOfWeek -eq [DayOfWeek]::Sunday) {
        return $true
    }

    $key = $day.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    if ($day.Year -eq 2026 -or $day.Year -eq 2027) {
        return (Test-DateInRestRanges -DateKey $key -Ranges $script:OfficialClosureRanges)
    }
    if ($day.Year -gt $script:HolidayRuleEndYear) {
        $yearText = [string]$day.Year
        $gregorianOnly = @(
            @(($yearText + '-01-01'), ($yearText + '-01-01')),
            @(($yearText + '-05-01'), ($yearText + '-05-02')),
            @(($yearText + '-10-01'), ($yearText + '-10-03'))
        )
        return (Test-DateInRestRanges -DateKey $key -Ranges $gregorianOnly)
    }
    if ($day.Year -lt 2000) {
        return $false
    }

    $ranges = @(Get-FixedRestRangesForYear -Year $day.Year)
    return (Test-DateInRestRanges -DateKey $key -Ranges $ranges)
}

function Get-ScheduleHorizonEnd {
    param([datetime]$Now = (Get-Date))

    $years = [int]$script:Config.scheduleHorizonYears
    if ($years -lt 1) {
        throw 'scheduleHorizonYears must be at least 1.'
    }
    $endYear = $Now.Year + $years
    return [datetime]::new($endYear, 12, 31)
}

function Get-ScheduledWeekdays {
    param(
        [Parameter(Mandatory = $true)][datetime]$From,
        [Parameter(Mandatory = $true)][datetime]$Through
    )

    $results = New-Object System.Collections.Generic.List[datetime]
    $cursor = $From.Date
    while ($cursor -le $Through.Date) {
        if (-not (Test-GuaranteedRestDay -Date $cursor)) {
            $results.Add($cursor)
        }
        $cursor = $cursor.AddDays(1)
    }
    return $results.ToArray()
}

function Resolve-LaunchTarget {
    param(
        [Parameter(Mandatory = $true)]$Step,
        [Parameter(Mandatory = $true)][int]$Index
    )

    $name = [string]$Step.name
    if ([string]::IsNullOrWhiteSpace($name)) {
        throw "Launch step $Index has no name."
    }
    $shortcut = [Environment]::ExpandEnvironmentVariables([string]$Step.shortcutPath)
    if (-not [string]::IsNullOrWhiteSpace($shortcut) -and (Test-Path -LiteralPath $shortcut -PathType Leaf)) {
        $shell = $null
        try {
            $shell = New-Object -ComObject WScript.Shell
            $link = $shell.CreateShortcut($shortcut)
            $target = [Environment]::ExpandEnvironmentVariables([string]$link.TargetPath)
            if (-not [string]::IsNullOrWhiteSpace($target) -and (Test-Path -LiteralPath $target -PathType Leaf)) {
                return [pscustomobject]@{
                    Name             = $name
                    Index            = $Index
                    ExecutablePath = [IO.Path]::GetFullPath($target)
                    Source           = 'shortcut'
                    ShortcutPath     = $shortcut
                    WaitAfterSeconds = [double]$Step.waitAfterSeconds
                    CloseOnFinish    = [bool]$Step.closeOnFinish
                }
            }
        }
        finally {
            if ($null -ne $shell) {
                [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
            }
        }
    }

    $fallback = [Environment]::ExpandEnvironmentVariables([string]$Step.fallbackExecutablePath)
    if (-not [string]::IsNullOrWhiteSpace($fallback) -and (Test-Path -LiteralPath $fallback -PathType Leaf)) {
        return [pscustomobject]@{
            Name             = $name
            Index            = $Index
            ExecutablePath = [IO.Path]::GetFullPath($fallback)
            Source           = 'fallback'
            ShortcutPath     = $shortcut
            WaitAfterSeconds = [double]$Step.waitAfterSeconds
            CloseOnFinish    = [bool]$Step.closeOnFinish
        }
    }

    throw "Launch step '$name' executable was not found. Check its shortcutPath and fallbackExecutablePath."
}

function Resolve-LaunchTargets {
    param([Parameter(Mandatory = $true)]$Config)

    $steps = @($Config.launchSteps)
    if ($steps.Count -eq 0) {
        throw 'launchSteps must contain at least one step.'
    }
    $targets = New-Object System.Collections.Generic.List[object]
    $index = 0
    foreach ($step in $steps) {
        $index++
        if ([double]$step.waitAfterSeconds -lt 0) {
            throw "Launch step '$($step.name)' has a negative waitAfterSeconds."
        }
        $targets.Add((Resolve-LaunchTarget -Step $step -Index $index))
    }
    return $targets.ToArray()
}

function Get-TaskFolderPath {
    param([Parameter(Mandatory = $true)]$Config)

    $name = ([string]$Config.taskFolder).Trim('\')
    if ([string]::IsNullOrWhiteSpace($name)) {
        return '\'
    }
    return '\' + $name + '\'
}

function Ensure-TaskFolder {
    param([Parameter(Mandatory = $true)]$Config)

    $name = ([string]$Config.taskFolder).Trim('\')
    if ([string]::IsNullOrWhiteSpace($name)) {
        return
    }

    $service = $null
    try {
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        $root = $service.GetFolder('\')
        try {
            [void]$root.GetFolder('\' + $name)
        }
        catch {
            [void]$root.CreateFolder($name)
        }
    }
    catch {
        throw "Could not create Task Scheduler folder '$name': $($_.Exception.Message)"
    }
    finally {
        if ($null -ne $service) {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($service)
        }
    }
}

function Remove-TaskFolderIfEmpty {
    param([Parameter(Mandatory = $true)]$Config)

    $name = ([string]$Config.taskFolder).Trim('\')
    if ([string]::IsNullOrWhiteSpace($name)) {
        return
    }

    $service = $null
    try {
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        $root = $service.GetFolder('\')
        $folder = $root.GetFolder('\' + $name)
        if ($folder.GetTasks(1).Count -eq 0) {
            $root.DeleteFolder($name, 0)
        }
    }
    catch {
        # An absent or non-empty folder is not an error during uninstall.
    }
    finally {
        if ($null -ne $service) {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($service)
        }
    }
}

function Get-PowerShellExe {
    $path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Windows PowerShell was not found: $path"
    }
    return $path
}

function Invoke-PowerCfg {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)

    $output = @(& powercfg.exe @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) {
        $message = ($output | ForEach-Object { [string]$_ }) -join ' '
        throw "powercfg $($Arguments -join ' ') failed: $message"
    }
    return $output
}

function Get-PowerSchemeGuids {
    $output = @(Invoke-PowerCfg -Arguments @('/list'))
    $text = ($output | ForEach-Object { [string]$_ }) -join "`n"
    $matches = [regex]::Matches(
        $text,
        '(?i)\b([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b'
    )
    $schemes = New-Object System.Collections.Generic.List[string]
    foreach ($match in $matches) {
        $guid = $match.Groups[1].Value.ToLowerInvariant()
        if (-not $schemes.Contains($guid)) {
            $schemes.Add($guid)
        }
    }
    if ($schemes.Count -eq 0) {
        throw 'No Windows power schemes were found by powercfg.'
    }
    return $schemes.ToArray()
}

function Get-ActivePowerSchemeGuid {
    $output = @(Invoke-PowerCfg -Arguments @('/getactivescheme'))
    $text = ($output | ForEach-Object { [string]$_ }) -join "`n"
    $match = [regex]::Match(
        $text,
        '(?i)\b([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b'
    )
    if (-not $match.Success) {
        throw 'Could not determine the active Windows power scheme.'
    }
    return $match.Groups[1].Value.ToLowerInvariant()
}

function ConvertFrom-WakeTimerOutput {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Output
    )

    $text = ($Output | ForEach-Object { [string]$_ }) -join "`n"
    $hexValues = [regex]::Matches($text, '(?i)0x([0-9a-f]{8})')
    if ($hexValues.Count -lt 2) {
        throw 'Could not parse AC/DC wake-timer values from powercfg output.'
    }
    # powercfg prints the current AC value first and current DC value second.
    $acIndex = $hexValues.Count - 2
    $dcIndex = $hexValues.Count - 1
    return [pscustomobject]@{
        Ac = [Convert]::ToInt32($hexValues[$acIndex].Groups[1].Value, 16)
        Dc = [Convert]::ToInt32($hexValues[$dcIndex].Groups[1].Value, 16)
    }
}

function Get-WakeTimerPolicy {
    $activeGuid = Get-ActivePowerSchemeGuid
    $policies = New-Object System.Collections.Generic.List[object]
    foreach ($scheme in @(Get-PowerSchemeGuids)) {
        $output = @(
            Invoke-PowerCfg -Arguments @('/q', $scheme, 'SUB_SLEEP', 'RTCWAKE') |
                ForEach-Object { [string]$_ } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        )
        $values = ConvertFrom-WakeTimerOutput -Output $output
        $policies.Add([pscustomobject]@{
            SchemeGuid  = $scheme
            Active      = ($scheme -eq $activeGuid)
            Ac          = [int]$values.Ac
            Dc          = [int]$values.Dc
            BothEnabled = ($values.Ac -ne 0 -and $values.Dc -ne 0)
        })
    }
    return $policies.ToArray()
}

function Enable-WakeTimersOnAllPowerSchemes {
    $policies = @(Get-WakeTimerPolicy)
    $changed = $false
    foreach ($policy in @($policies | Where-Object { -not $_.BothEnabled })) {
        [void](Invoke-PowerCfg -Arguments @('/setacvalueindex', $policy.SchemeGuid, 'SUB_SLEEP', 'RTCWAKE', '1'))
        [void](Invoke-PowerCfg -Arguments @('/setdcvalueindex', $policy.SchemeGuid, 'SUB_SLEEP', 'RTCWAKE', '1'))
        $changed = $true
    }

    if ($changed) {
        $activeGuid = Get-ActivePowerSchemeGuid
        [void](Invoke-PowerCfg -Arguments @('/setactive', $activeGuid))
    }
    $policies = @(Get-WakeTimerPolicy)
    $disabled = @($policies | Where-Object { -not $_.BothEnabled })
    if ($disabled.Count -gt 0) {
        $names = ($disabled | ForEach-Object { $_.SchemeGuid }) -join ', '
        throw "Wake timers are still disabled on AC or DC for power scheme(s): $names"
    }
    return $policies
}

function Invoke-EnableWake {
    $policies = @(Enable-WakeTimersOnAllPowerSchemes)
    Write-Host ("Enabled scheduled wake timers on AC and battery for {0} power scheme(s)." -f $policies.Count)
    foreach ($policy in $policies) {
        $activeLabel = if ($policy.Active) { ' [active]' } else { '' }
        Write-Host ("  {0}{1}: AC={2}, DC={3}" -f $policy.SchemeGuid, $activeLabel, $policy.Ac, $policy.Dc)
    }
}

function Enable-SystemHibernation {
    [void](Invoke-PowerCfg -Arguments @('/hibernate', 'on'))
}

function Set-DwordRegistryValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][int]$Value
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        [void](New-Item -Path $Path -Force)
    }
    [void](New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force)
}

function Get-DwordRegistryValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name
    )

    try {
        $item = Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop
        return [int]$item.$Name
    }
    catch {
        return $null
    }
}

function Get-RegistryDwordSnapshot {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        [switch]$RemoveKeyIfEmpty
    )
    $exists = $false
    $value = $null
    if (Test-Path -LiteralPath $Path) {
        $item = Get-ItemProperty -LiteralPath $Path -ErrorAction SilentlyContinue
        $property = $item.PSObject.Properties[$Name]
        if ($null -ne $property) {
            $exists = $true
            $value = [int]$property.Value
        }
    }
    return [pscustomobject]@{
        Path             = $Path
        Name             = $Name
        Exists           = $exists
        Value            = $value
        RemoveKeyIfEmpty = [bool]$RemoveKeyIfEmpty
    }
}

function Restore-RegistryDwordSnapshots {
    param([object[]]$Snapshots = @())
    foreach ($snapshot in $Snapshots) {
        if ([bool]$snapshot.Exists) {
            Set-DwordRegistryValue -Path ([string]$snapshot.Path) -Name ([string]$snapshot.Name) -Value ([int]$snapshot.Value)
        }
        elseif (Test-Path -LiteralPath ([string]$snapshot.Path)) {
            Remove-ItemProperty -LiteralPath ([string]$snapshot.Path) -Name ([string]$snapshot.Name) -ErrorAction SilentlyContinue
            if ([bool]$snapshot.RemoveKeyIfEmpty) {
                $key = Get-Item -LiteralPath ([string]$snapshot.Path) -ErrorAction SilentlyContinue
                $children = @(Get-ChildItem -LiteralPath ([string]$snapshot.Path) -ErrorAction SilentlyContinue)
                if ($null -ne $key -and @($key.Property).Count -eq 0 -and $children.Count -eq 0) {
                    Remove-Item -LiteralPath ([string]$snapshot.Path) -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}

function Backup-SystemState {
    $backupPath = Get-DataPath @('install-backup.json')
    if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
        return
    }

    $powerUserRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes'
    $powerSettingsRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings'
    $consoleLockGuid = '0e796bdb-100d-47d6-a2d5-f7d2daa51f51'
    $buttonSubgroup = '4f971e89-eebd-4455-a8de-9e59040e7347'
    $lidGuid = '5ca83367-6e45-459f-a27b-476b1d01c936'
    $powerButtonGuid = '7648efa3-dd9c-4e3e-b566-50f929386280'
    $schemes = @(Get-PowerSchemeGuids)
    $activeScheme = Get-ActivePowerSchemeGuid
    $snapshots = New-Object System.Collections.Generic.List[object]

    foreach ($name in 'ScreenSaveActive', 'ScreenSaverIsSecure') {
        $snapshots.Add((Get-RegistryDwordSnapshot -Path 'HKCU:\Control Panel\Desktop' -Name $name))
    }
    $snapshots.Add((Get-RegistryDwordSnapshot `
        -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' `
        -Name 'NoLockScreen' `
        -RemoveKeyIfEmpty))

    $attributePaths = @(
        ($powerSettingsRoot + '\' + $consoleLockGuid),
        ($powerSettingsRoot + '\' + $buttonSubgroup + '\' + $lidGuid),
        ($powerSettingsRoot + '\' + $buttonSubgroup + '\' + $powerButtonGuid)
    )
    foreach ($path in $attributePaths) {
        $snapshots.Add((Get-RegistryDwordSnapshot -Path $path -Name 'Attributes'))
    }

    $relativeSettings = @(
        ('238c9fa8-0aad-41ed-83f4-97be242c8f20\' + 'bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d'),
        ('238c9fa8-0aad-41ed-83f4-97be242c8f20\' + '29f6c1db-86da-48c5-9fdb-f2b67b1f44da'),
        ('238c9fa8-0aad-41ed-83f4-97be242c8f20\' + '9d7815a6-7ee4-497e-8888-515a05f02364'),
        $consoleLockGuid,
        ($buttonSubgroup + '\' + $lidGuid),
        ($buttonSubgroup + '\' + $powerButtonGuid)
    )
    foreach ($scheme in $schemes) {
        foreach ($relative in $relativeSettings) {
            $path = $powerUserRoot + '\' + $scheme + '\' + $relative
            $snapshots.Add((Get-RegistryDwordSnapshot -Path $path -Name 'ACSettingIndex'))
            $snapshots.Add((Get-RegistryDwordSnapshot -Path $path -Name 'DCSettingIndex'))
        }
    }

    $powerRootPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power'
    foreach ($name in 'HibernateEnabled', 'HibernateEnabledDefault', 'HiberFileSizePercent') {
        $snapshots.Add((Get-RegistryDwordSnapshot -Path $powerRootPath -Name $name))
    }
    $powerRoot = Get-ItemProperty -LiteralPath $powerRootPath -ErrorAction SilentlyContinue
    $hibernateWasEnabled = $false
    if ($null -ne $powerRoot.PSObject.Properties['HibernateEnabled']) {
        $hibernateWasEnabled = ([int]$powerRoot.HibernateEnabled -ne 0)
    }
    elseif ($null -ne $powerRoot.PSObject.Properties['HibernateEnabledDefault']) {
        $hibernateWasEnabled = ([int]$powerRoot.HibernateEnabledDefault -ne 0)
    }

    $backup = [ordered]@{
        schemaVersion       = 1
        createdAt           = (Get-Date).ToString('o')
        user                = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        activePowerScheme   = $activeScheme
        powerSchemes        = @($schemes)
        hibernateWasEnabled = $hibernateWasEnabled
        registryValues      = @($snapshots)
    }
    Write-JsonFile -Path $backupPath -Value $backup
}

function Restore-SystemState {
    $backupPath = Get-DataPath @('install-backup.json')
    if (-not (Test-Path -LiteralPath $backupPath -PathType Leaf)) {
        throw "System-settings backup was not found: $backupPath"
    }
    $backup = Read-JsonFile -Path $backupPath
    if ([bool]$backup.hibernateWasEnabled) {
        [void](Invoke-PowerCfg -Arguments @('/hibernate', 'on'))
    } else {
        [void](Invoke-PowerCfg -Arguments @('/hibernate', 'off'))
    }

    Restore-RegistryDwordSnapshots -Snapshots @($backup.registryValues)

    $screenSaveActive = $false
    foreach ($snapshot in @($backup.registryValues)) {
        if ($snapshot.Path -eq 'HKCU:\Control Panel\Desktop' -and
            $snapshot.Name -eq 'ScreenSaveActive' -and
            [bool]$snapshot.Exists -and
            [int]$snapshot.Value -ne 0) {
            $screenSaveActive = $true
        }
    }
    try {
        [void][RepoAuto.NativePower]::SetScreenSaverActive($screenSaveActive)
    }
    catch {
        # Registry values are already restored and apply at next sign-in.
    }

    try {
        [void](Invoke-PowerCfg -Arguments @('/setactive', [string]$backup.activePowerScheme))
    }
    catch {
        # Keep current active scheme if the original scheme was removed by Windows.
    }
    return $backup
}

function Enable-NoIdleLockSettings {
    $screenSaveActive = 'HKCU:\Control Panel\Desktop'
    Set-DwordRegistryValue -Path $screenSaveActive -Name 'ScreenSaveActive' -Value 0
    Set-DwordRegistryValue -Path $screenSaveActive -Name 'ScreenSaverIsSecure' -Value 0
    try {
        [void][RepoAuto.NativePower]::DisableScreenSaver()
    }
    catch {
        # The HKCU values still disable the screen saver at the next sign-in.
    }

    # Disable the lock-screen page itself. Manual Win+L still locks the session.
    Set-DwordRegistryValue `
        -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' `
        -Name 'NoLockScreen' `
        -Value 1

    # Unhide and set "Require a password on wakeup" to No on every power plan.
    $consoleLockGuid = '0e796bdb-100d-47d6-a2d5-f7d2daa51f51'
    Set-DwordRegistryValue `
        -Path ('HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\' + $consoleLockGuid) `
        -Name 'Attributes' `
        -Value 2

    $schemes = @(Get-PowerSchemeGuids)
    $activeGuid = Get-ActivePowerSchemeGuid
    $values = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        foreach ($scheme in $schemes) {
            [void](Invoke-PowerCfg -Arguments @('/setacvalueindex', $scheme, 'SUB_NONE', $consoleLockGuid, '0'))
            [void](Invoke-PowerCfg -Arguments @('/setdcvalueindex', $scheme, 'SUB_NONE', $consoleLockGuid, '0'))
        }
        if ($attempt -eq 1) {
            # On modern-standby systems, the first powercfg write immediately
            # after unhiding CONSOLELOCK can report success without changing
            # the value. Write the user-scheme registry values directly when
            # the OS permits it; otherwise the retry below handles the cache.
            foreach ($scheme in $schemes) {
                $userSettingPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\' +
                    $scheme + '\' + $consoleLockGuid
                try {
                    Set-DwordRegistryValue -Path $userSettingPath -Name 'ACSettingIndex' -Value 0
                    Set-DwordRegistryValue -Path $userSettingPath -Name 'DCSettingIndex' -Value 0
                }
                catch {
                    # powercfg remains the primary supported write path.
                }
            }
        }

        [void](Invoke-PowerCfg -Arguments @('/setactive', $activeGuid))
        $output = @(
            Invoke-PowerCfg -Arguments @('/q', $activeGuid, 'SUB_NONE', $consoleLockGuid) |
                ForEach-Object { [string]$_ }
        )
        $values = ConvertFrom-WakeTimerOutput -Output $output
        if ($values.Ac -eq 0 -and $values.Dc -eq 0) {
            break
        }
        Start-Sleep -Milliseconds 700
    }
    if ($values.Ac -ne 0 -or $values.Dc -ne 0) {
        throw "Wake password setting was not cleared: AC=$($values.Ac), DC=$($values.Dc)"
    }

    return [pscustomobject]@{
        ScreenSaverActive  = 0
        ScreenSaverSecure  = 0
        NoLockScreenPolicy = 1
        WakePasswordAc     = [int]$values.Ac
        WakePasswordDc     = [int]$values.Dc
    }
}

function Invoke-DisableIdleLock {
    $result = Enable-NoIdleLockSettings
    Write-Host 'Automatic idle-lock prevention is configured.'
    Write-Host '  Screen saver:             disabled'
    Write-Host '  Secure screen saver:      disabled'
    Write-Host '  Lock-screen page policy:  disabled'
    Write-Host ('  Require password on wake: AC=' + $result.WakePasswordAc + ', battery=' + $result.WakePasswordDc)
    Write-Host ''
    Write-Host 'Also verify in Settings > Accounts > Sign-in options:'
    Write-Host '  - Dynamic lock: Off'
    Write-Host '  - If you have been away, require sign-in: Never'
}

function Get-NoIdleLockStatus {
    $screenSave = Get-DwordRegistryValue -Path 'HKCU:\Control Panel\Desktop' -Name 'ScreenSaveActive'
    $noLockScreen = Get-DwordRegistryValue `
        -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' `
        -Name 'NoLockScreen'
    $consoleLockAc = $null
    $consoleLockDc = $null
    try {
        $activeGuid = Get-ActivePowerSchemeGuid
        $output = @(
            Invoke-PowerCfg -Arguments @('/q', $activeGuid, 'SUB_NONE', '0e796bdb-100d-47d6-a2d5-f7d2daa51f51') |
                ForEach-Object { [string]$_ }
        )
        $values = ConvertFrom-WakeTimerOutput -Output $output
        $consoleLockAc = [int]$values.Ac
        $consoleLockDc = [int]$values.Dc
    }
    catch {
        # Hidden or unavailable on some Windows builds.
    }
    return [pscustomobject]@{
        ScreenSaveActive   = $screenSave
        NoLockScreenPolicy = $noLockScreen
        WakePasswordAc     = $consoleLockAc
        WakePasswordDc     = $consoleLockDc
    }
}

function ConvertTo-PowerActionIndex {
    param([Parameter(Mandatory = $true)][string]$Action)

    switch ($Action.Trim().ToLowerInvariant()) {
        'donothing' { return 0 }
        'sleep'     { return 1 }
        'hibernate' { return 2 }
        'shutdown'  { return 3 }
        default     { throw "Unsupported power action: $Action" }
    }
}

function Get-PowerActionLabel {
    param([AllowNull()]$Index)

    switch ($Index) {
        0 { return 'Do nothing' }
        1 { return 'Sleep' }
        2 { return 'Hibernate' }
        3 { return 'Shut down' }
        default { return 'Unknown' }
    }
}

function Get-SleepActionTargets {
    $targets = New-Object System.Collections.Generic.List[object]
    $lidAction = [string]$script:Config.lidCloseAction
    if ($lidAction -and $lidAction.Trim().ToLowerInvariant() -ne 'keep') {
        $targets.Add([pscustomobject]@{
            Name  = 'lid_close'
            Guid  = '5ca83367-6e45-459f-a27b-476b1d01c936'
            Index = ConvertTo-PowerActionIndex -Action $lidAction
        })
    }
    $powerAction = [string]$script:Config.powerButtonAction
    if ($powerAction -and $powerAction.Trim().ToLowerInvariant() -ne 'keep') {
        $targets.Add([pscustomobject]@{
            Name  = 'power_button'
            Guid  = '7648efa3-dd9c-4e3e-b566-50f929386280'
            Index = ConvertTo-PowerActionIndex -Action $powerAction
        })
    }
    return $targets.ToArray()
}

function Enable-SleepActions {
    $targets = @(Get-SleepActionTargets)
    if ($targets.Count -eq 0) {
        return @()
    }
    $buttonSubgroup = '4f971e89-eebd-4455-a8de-9e59040e7347'
    foreach ($target in $targets) {
        Set-DwordRegistryValue `
            -Path ('HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\' + $buttonSubgroup + '\' + $target.Guid) `
            -Name 'Attributes' `
            -Value 2
    }

    $schemes = @(Get-PowerSchemeGuids)
    $activeGuid = Get-ActivePowerSchemeGuid
    $results = @()
    $applied = $false
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        foreach ($scheme in $schemes) {
            foreach ($target in $targets) {
                [void](Invoke-PowerCfg -Arguments @('/setacvalueindex', $scheme, 'SUB_BUTTONS', $target.Guid, [string]$target.Index))
                [void](Invoke-PowerCfg -Arguments @('/setdcvalueindex', $scheme, 'SUB_BUTTONS', $target.Guid, [string]$target.Index))
            }
        }
        if ($attempt -eq 1) {
            foreach ($scheme in $schemes) {
                foreach ($target in $targets) {
                    $userSettingPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\' +
                        $scheme + '\' + $target.Guid
                    try {
                        Set-DwordRegistryValue -Path $userSettingPath -Name 'ACSettingIndex' -Value $target.Index
                        Set-DwordRegistryValue -Path $userSettingPath -Name 'DCSettingIndex' -Value $target.Index
                    }
                    catch {
                        # powercfg retry remains the supported fallback.
                    }
                }
            }
        }

        [void](Invoke-PowerCfg -Arguments @('/setactive', $activeGuid))
        $allApplied = $true
        $currentResults = New-Object System.Collections.Generic.List[object]
        foreach ($target in $targets) {
            $output = @(
                Invoke-PowerCfg -Arguments @('/q', $activeGuid, 'SUB_BUTTONS', $target.Guid) |
                    ForEach-Object { [string]$_ }
            )
            $values = ConvertFrom-WakeTimerOutput -Output $output
            $configured = ($values.Ac -eq $target.Index -and $values.Dc -eq $target.Index)
            $currentResults.Add([pscustomobject]@{
                Name       = $target.Name
                Guid       = $target.Guid
                Ac         = [int]$values.Ac
                Dc         = [int]$values.Dc
                Desired    = [int]$target.Index
                DesiredLabel = Get-PowerActionLabel -Index $target.Index
                IsConfigured = $configured
            })
            if (-not $configured) {
                $allApplied = $false
            }
        }
        $results = $currentResults.ToArray()
        if ($allApplied) {
            $applied = $true
            break
        }
        Start-Sleep -Milliseconds 700
    }

    if (-not $applied) {
        $description = ($results | ForEach-Object { "$($_.Name): AC=$($_.Ac), DC=$($_.Dc), desired=$($_.Desired)" }) -join '; '
        throw "Power button/lid actions were not applied: $description"
    }
    return $results
}

function Enable-IdleHibernateTimeouts {
    $sleepSeconds = [int]$script:Config.autoSleepAfterSeconds
    $hibernateSeconds = [int]$script:Config.autoHibernateAfterSeconds
    if ($sleepSeconds -lt 0 -or $hibernateSeconds -lt 0) {
        throw 'Automatic sleep/hibernate timeouts cannot be negative.'
    }
    if ($sleepSeconds -eq 0 -or $hibernateSeconds -eq 0 -or $hibernateSeconds -lt $sleepSeconds) {
        throw 'Use positive timeouts, with autoHibernateAfterSeconds greater than or equal to autoSleepAfterSeconds.'
    }

    $schemes = @(Get-PowerSchemeGuids)
    $activeGuid = Get-ActivePowerSchemeGuid
    foreach ($scheme in $schemes) {
        [void](Invoke-PowerCfg -Arguments @('/setacvalueindex', $scheme, 'SUB_SLEEP', 'STANDBYIDLE', [string]$sleepSeconds))
        [void](Invoke-PowerCfg -Arguments @('/setdcvalueindex', $scheme, 'SUB_SLEEP', 'STANDBYIDLE', [string]$sleepSeconds))
        [void](Invoke-PowerCfg -Arguments @('/setacvalueindex', $scheme, 'SUB_SLEEP', 'HIBERNATEIDLE', [string]$hibernateSeconds))
        [void](Invoke-PowerCfg -Arguments @('/setdcvalueindex', $scheme, 'SUB_SLEEP', 'HIBERNATEIDLE', [string]$hibernateSeconds))
    }
    [void](Invoke-PowerCfg -Arguments @('/setactive', $activeGuid))

    $sleepOutput = @(Invoke-PowerCfg -Arguments @('/q', $activeGuid, 'SUB_SLEEP', 'STANDBYIDLE') | ForEach-Object { [string]$_ })
    $hibernateOutput = @(Invoke-PowerCfg -Arguments @('/q', $activeGuid, 'SUB_SLEEP', 'HIBERNATEIDLE') | ForEach-Object { [string]$_ })
    $sleepValues = ConvertFrom-WakeTimerOutput -Output $sleepOutput
    $hibernateValues = ConvertFrom-WakeTimerOutput -Output $hibernateOutput
    if ($sleepValues.Ac -ne $sleepSeconds -or $sleepValues.Dc -ne $sleepSeconds -or
        $hibernateValues.Ac -ne $hibernateSeconds -or $hibernateValues.Dc -ne $hibernateSeconds) {
        throw 'Automatic sleep/hibernate timeouts were not applied correctly.'
    }
    return [pscustomobject]@{
        SleepSecondsAc = [int]$sleepValues.Ac
        SleepSecondsDc = [int]$sleepValues.Dc
        HibernateSecondsAc = [int]$hibernateValues.Ac
        HibernateSecondsDc = [int]$hibernateValues.Dc
    }
}

function Invoke-SleepActions {
    $results = @(Enable-SleepActions)
    if ($results.Count -gt 0) {
        Write-Host 'Lid-close and power-button actions are configured.'
        foreach ($result in $results) {
            Write-Host ('  ' + $result.Name + ': ' + $result.DesiredLabel + ' (AC=' + $result.Ac + ', battery=' + $result.Dc + ')')
        }
    } else {
        Write-Host 'Lid-close and power-button actions: left unchanged.'
    }
    if ([bool]$script:Config.configureIdleTimeouts) {
        $timeouts = Enable-IdleHibernateTimeouts
        Write-Host ('  Auto sleep:    ' + ([Math]::Round($timeouts.SleepSecondsAc / 60.0, 1)) + ' minutes')
        Write-Host ('  Auto hibernate: ' + ([Math]::Round($timeouts.HibernateSecondsAc / 60.0, 1)) + ' minutes')
    } else {
        Write-Host 'Automatic idle sleep/hibernate timeouts: left unchanged.'
    }
}

function Get-SleepActionStatus {
    $results = New-Object System.Collections.Generic.List[object]
    try {
        $activeGuid = Get-ActivePowerSchemeGuid
        foreach ($target in @(Get-SleepActionTargets)) {
            try {
                $output = @(
                    Invoke-PowerCfg -Arguments @('/q', $activeGuid, 'SUB_BUTTONS', $target.Guid) |
                        ForEach-Object { [string]$_ }
                )
                $values = ConvertFrom-WakeTimerOutput -Output $output
                $results.Add([pscustomobject]@{
                    Name         = $target.Name
                    Ac           = [int]$values.Ac
                    Dc           = [int]$values.Dc
                    Desired      = [int]$target.Index
                    DesiredLabel = Get-PowerActionLabel -Index $target.Index
                    ActualLabel  = Get-PowerActionLabel -Index ([int]$values.Ac)
                    IsConfigured = ($values.Ac -eq $target.Index -and $values.Dc -eq $target.Index)
                })
            }
            catch {
                $results.Add([pscustomobject]@{
                    Name         = $target.Name
                    Ac           = $null
                    Dc           = $null
                    Desired      = [int]$target.Index
                    DesiredLabel = Get-PowerActionLabel -Index $target.Index
                    ActualLabel  = 'Unknown'
                    IsConfigured = $false
                })
            }
        }
    }
    catch {
        # Status will display an incomplete warning.
    }
    return $results.ToArray()
}

function Get-IdlePowerTimeoutStatus {
    try {
        $activeGuid = Get-ActivePowerSchemeGuid
        $sleepOutput = @(Invoke-PowerCfg -Arguments @('/q', $activeGuid, 'SUB_SLEEP', 'STANDBYIDLE') | ForEach-Object { [string]$_ })
        $hibernateOutput = @(Invoke-PowerCfg -Arguments @('/q', $activeGuid, 'SUB_SLEEP', 'HIBERNATEIDLE') | ForEach-Object { [string]$_ })
        $sleepValues = ConvertFrom-WakeTimerOutput -Output $sleepOutput
        $hibernateValues = ConvertFrom-WakeTimerOutput -Output $hibernateOutput
        return [pscustomobject]@{
            SleepAc = [int]$sleepValues.Ac
            SleepDc = [int]$sleepValues.Dc
            HibernateAc = [int]$hibernateValues.Ac
            HibernateDc = [int]$hibernateValues.Dc
        }
    }
    catch {
        return $null
    }
}

function New-RepoTaskAction {
    param([Parameter(Mandatory = $true)][ValidateSet('Precheck', 'Run', 'Maintain')][string]$Kind)

    $powerShell = Get-PowerShellExe
    $argument = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' +
        $script:ScriptPath + '" -Action ' + $Kind + ' -ConfigPath "' + $script:ConfigPath + '"'
    return (New-ScheduledTaskAction -Execute $powerShell -Argument $argument -WorkingDirectory $script:ScriptDir)
}

function Get-RepoTaskPrincipal {
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    return (New-ScheduledTaskPrincipal -UserId $currentUser -LogonType Interactive -RunLevel Limited)
}

function Register-RepoWeekdayPrecheckTask {
    $now = Get-Date
    $preAt = ConvertTo-DateTimeLocal -Date $now.ToString('yyyy-MM-dd') -Time $script:Config.precheckTime
    $taskName = 'Precheck-Weekdays'
    $taskPath = Get-TaskFolderPath -Config $script:Config
    $action = New-RepoTaskAction -Kind Precheck
    $trigger = New-ScheduledTaskTrigger `
        -Weekly `
        -DaysOfWeek Monday, Tuesday, Wednesday, Thursday, Friday `
        -At $preAt
    $settingsParams = @{
        AllowStartIfOnBatteries     = $true
        DontStopIfGoingOnBatteries  = $true
        StartWhenAvailable          = $false
        WakeToRun                   = $false
        ExecutionTimeLimit          = (New-TimeSpan -Minutes 2)
        MultipleInstances           = 'IgnoreNew'
        Hidden                      = $true
        DisallowStartOnRemoteAppSession = $true
    }
    $settings = New-ScheduledTaskSettingsSet @settingsParams

    return (Register-ScheduledTask `
        -TaskName $taskName `
        -TaskPath $taskPath `
        -Action $action `
        -Trigger $trigger `
        -Settings $settings `
        -Principal (Get-RepoTaskPrincipal) `
        -Description 'Check at 14:59 every Monday through Friday. The script skips known fixed rest days. This task never wakes the PC.' `
        -Force)
}

function Register-RepoMaintenanceTask {
    $now = Get-Date
    $dailyAt = ConvertTo-DateTimeLocal -Date $now.ToString('yyyy-MM-dd') -Time $script:Config.maintenanceTime
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $taskName = 'Maintain-Schedule'
    $taskPath = Get-TaskFolderPath -Config $script:Config
    $action = New-RepoTaskAction -Kind Maintain
    $startupTrigger = New-ScheduledTaskTrigger -AtStartup
    $logonTrigger = New-ScheduledTaskTrigger -AtLogOn -User $currentUser
    $dailyTrigger = New-ScheduledTaskTrigger -Daily -At $dailyAt
    # S4U lets the schedule-maintenance task run at boot without an interactive
    # logon. Trading-client Run tasks remain interactive and still open on the
    # logged-on user's desktop.
    $maintenancePrincipal = New-ScheduledTaskPrincipal -UserId $currentUser -LogonType S4U -RunLevel Limited
    $settingsParams = @{
        AllowStartIfOnBatteries     = $true
        DontStopIfGoingOnBatteries  = $true
        StartWhenAvailable          = $true
        WakeToRun                   = $false
        ExecutionTimeLimit          = (New-TimeSpan -Minutes 10)
        MultipleInstances           = 'IgnoreNew'
        Hidden                      = $true
        DisallowStartOnRemoteAppSession = $true
    }
    $settings = New-ScheduledTaskSettingsSet @settingsParams

    return (Register-ScheduledTask `
        -TaskName $taskName `
        -TaskPath $taskPath `
        -Action $action `
        -Trigger @($startupTrigger, $logonTrigger, $dailyTrigger) `
        -Settings $settings `
        -Principal $maintenancePrincipal `
        -Description 'Refresh the rolling RepoAuto weekday schedule at Windows startup, logon, and daily when available. This task never wakes the PC.' `
        -Force)
}

function Get-RunTaskName {
    param([Parameter(Mandatory = $true)][datetime]$Date)

    return $Date.ToString('yyyy-MM', [Globalization.CultureInfo]::InvariantCulture).Insert(0, 'Run-')
}

function Register-RepoRunMonthTask {
    param([Parameter(Mandatory = $true)][datetime[]]$Dates)

    if (@($Dates).Count -eq 0) {
        throw 'No Run dates were supplied.'
    }
    if (@($Dates).Count -gt 48) {
        throw 'A Task Scheduler task can contain at most 48 triggers.'
    }

    $firstDate = @($Dates | Sort-Object)[0]
    $taskName = Get-RunTaskName -Date $firstDate
    $wakeTimeLabel = (Get-WakeDateTime -Date $firstDate).ToString('HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    $taskPath = Get-TaskFolderPath -Config $script:Config
    $action = New-RepoTaskAction -Kind Run
    $triggers = New-Object System.Collections.Generic.List[object]
    foreach ($date in $Dates) {
        $at = Get-WakeDateTime -Date $date
        $triggers.Add((New-ScheduledTaskTrigger -Once -At $at))
    }
    $settingsParams = @{
        AllowStartIfOnBatteries     = $true
        DontStopIfGoingOnBatteries  = $true
        StartWhenAvailable          = $false
        WakeToRun                   = $true
        ExecutionTimeLimit          = (New-TimeSpan -Minutes 20)
        MultipleInstances           = 'IgnoreNew'
        Hidden                      = $true
        DisallowStartOnRemoteAppSession = $true
    }
    $settings = New-ScheduledTaskSettingsSet @settingsParams

    return (Register-ScheduledTask `
        -TaskName $taskName `
        -TaskPath $taskPath `
        -Action $action `
        -Trigger $triggers.ToArray() `
        -Settings $settings `
        -Principal (Get-RepoTaskPrincipal) `
        -Description "Wake RepoAuto at $wakeTimeLabel for network recovery, then launch at $($script:Config.openTime), on scheduled weekdays in $($firstDate.ToString('yyyy-MM')). Works on AC and battery." `
        -Force)
}

function Get-RepoTasks {
    $taskPath = Get-TaskFolderPath -Config $script:Config
    try {
        return @(Get-ScheduledTask -TaskPath $taskPath -ErrorAction Stop)
    }
    catch {
        return @()
    }
}

function Update-RunSchedule {
    param(
        [Parameter(Mandatory = $true)][datetime]$FromDate,
        [Parameter(Mandatory = $true)][datetime]$ThroughDate,
        [datetime]$NotBefore = (Get-Date),
        [switch]$CleanupPast
    )

    $taskPath = Get-TaskFolderPath -Config $script:Config
    $existing = @(Get-RepoTasks)
    $existingRunNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($task in $existing) {
        if ($task.TaskName -like 'Run-*') {
            [void]$existingRunNames.Add([string]$task.TaskName)
        }
    }

    $plannedDates = @(Get-ScheduledWeekdays -From $FromDate -Through $ThroughDate)
    $futureDates = @(
        foreach ($date in $plannedDates) {
            $wakeAt = Get-WakeDateTime -Date $date
            if ($wakeAt -gt $NotBefore.AddSeconds(30)) {
                $date
            }
        }
    )

    $registeredNames = New-Object System.Collections.Generic.List[string]
    $skippedTasks = 0
    $triggersAdded = 0
    foreach ($yearGroup in @($futureDates | Group-Object Year | Sort-Object { [int]$_.Name })) {
        foreach ($monthGroup in @($yearGroup.Group | Group-Object Month | Sort-Object { [int]$_.Name })) {
            $dates = @($monthGroup.Group)
            $taskName = Get-RunTaskName -Date $dates[0]
            if ($existingRunNames.Contains($taskName)) {
                $skippedTasks++
                continue
            }
            $task = Register-RepoRunMonthTask -Dates $dates
            $registeredNames.Add($task.TaskName)
            $triggersAdded += $dates.Count
        }
    }

    $removedPastTasks = 0
    if ($CleanupPast) {
        $currentMonthKey = $NotBefore.ToString('yyyy-MM', [Globalization.CultureInfo]::InvariantCulture)
        foreach ($task in $existing) {
            if ($task.TaskName -match '^Run-(\d{4}-\d{2})$' -and $Matches[1] -lt $currentMonthKey) {
                Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $taskPath -Confirm:$false
                $removedPastTasks++
            }
        }
    }

    return [pscustomobject]@{
        RegisteredNames = @($registeredNames)
        RegisteredCount = $registeredNames.Count
        SkippedCount    = $skippedTasks
        TriggersAdded   = $triggersAdded
        RemovedPastCount = $removedPastTasks
        HorizonEnd      = $ThroughDate.Date
    }
}

function Invoke-Maintain {
    Ensure-TaskFolder -Config $script:Config
    $now = Get-Date
    $horizonEnd = Get-ScheduleHorizonEnd -Now $now
    if ($horizonEnd -lt $now.Date) {
        throw 'The holiday rule range has been exceeded.'
    }
    $result = Update-RunSchedule `
        -FromDate $now.Date `
        -ThroughDate $horizonEnd `
        -NotBefore $now `
        -CleanupPast
    Write-Log -Event 'schedule_refreshed' -Data @{
        registered = $result.RegisteredCount
        skipped    = $result.SkippedCount
        triggers   = $result.TriggersAdded
        removedOld = $result.RemovedPastCount
        horizon    = $result.HorizonEnd.ToString('yyyy-MM-dd')
    }
}

function Invoke-Install {
    $config = $script:Config
    $currentZone = [TimeZoneInfo]::Local.Id
    if ($currentZone -ne $config.timeZoneId) {
        throw "Current time zone '$currentZone' does not match config timeZoneId '$($config.timeZoneId)'. Change Windows time zone or config before installing."
    }

    $targets = @(Resolve-LaunchTargets -Config $config)
    [void](Get-PowerShellExe)
    [void](Get-Command Register-ScheduledTask -ErrorAction Stop)
    Backup-SystemState

    if ([bool]$config.enableHibernation) {
        try {
            Enable-SystemHibernation
        }
        catch {
            throw "Could not enable Windows hibernation. Run install.cmd as administrator from the signed-in administrator account. $($_.Exception.Message)"
        }
    }

    if ([bool]$config.enableWakeTimersOnBattery) {
        try {
            $wakePolicies = @(Enable-WakeTimersOnAllPowerSchemes)
        }
        catch {
            throw "Could not enable scheduled wake on battery. Run install.cmd as administrator. $($_.Exception.Message)"
        }
    } else {
        $wakePolicies = @()
    }

    if ([bool]$config.preventAutomaticIdleLock) {
        try {
            [void](Enable-NoIdleLockSettings)
        }
        catch {
            throw "Could not disable automatic idle lock. Run install.cmd as administrator from the desktop user account. $($_.Exception.Message)"
        }
    }

    try {
        $sleepActionResults = @(Enable-SleepActions)
        if ([bool]$config.configureIdleTimeouts) {
            $idleTimeoutResult = Enable-IdleHibernateTimeouts
        } else {
            $idleTimeoutResult = $null
        }
    }
    catch {
        throw "Could not configure power saving actions. $($_.Exception.Message)"
    }

    Ensure-TaskFolder -Config $config
    $taskPath = Get-TaskFolderPath -Config $config
    $existing = Get-RepoTasks
    foreach ($task in $existing) {
        Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $taskPath -Confirm:$false
    }

    $now = Get-Date
    $horizonEnd = Get-ScheduleHorizonEnd -Now $now
    if ($horizonEnd -lt $now.Date) {
        throw 'The holiday rule range has been exceeded.'
    }
    $precheckTask = Register-RepoWeekdayPrecheckTask
    $maintenanceTask = Register-RepoMaintenanceTask
    $runResult = Update-RunSchedule -FromDate $now.Date -ThroughDate $horizonEnd -NotBefore $now
    $registeredCount = 2 + $runResult.RegisteredCount

    Write-Host ''
    Write-Host 'Installation completed.'
    Write-Host ('  Task folder:       ' + $taskPath)
    Write-Host '  Launch sequence:'
    foreach ($target in $targets) {
        Write-Host ('    ' + $target.Index + '. ' + $target.Name + ': ' + $target.ExecutablePath + ' (' + $target.Source + '), wait=' + $target.WaitAfterSeconds + 's, close=' + $target.CloseOnFinish)
    }
    Write-Host ('  Rule:              Monday-Friday, excluding fixed rest days')
    Write-Host ('  Wake lead:         ' + $config.wakeLeadSeconds + 's (wake ' + (Get-WakeDateTime -Date $now.Date).ToString('HH:mm') + ', app launch ' + $config.openTime + ')')
    Write-Host ('  Pre-scheduled to:  ' + $horizonEnd.ToString('yyyy-MM-dd'))
    Write-Host ('  Auto-extension:   ' + $config.scheduleHorizonYears + ' rolling years (startup, logon, daily, and after wake)')
    Write-Host ('  Registered tasks:  ' + $registeredCount)
    Write-Host ('  Run triggers:      ' + $runResult.TriggersAdded)
    Write-Host ''
    if ($wakePolicies.Count -gt 0) {
        $activePolicy = $wakePolicies | Where-Object { $_.Active } | Select-Object -First 1
        if ($null -ne $activePolicy) {
            Write-Host ('  Active wake policy: AC=' + $activePolicy.Ac + ', battery=' + $activePolicy.Dc)
        }
    }
    if ($sleepActionResults.Count -gt 0) {
        Write-Host ('  Power actions:      ' + (($sleepActionResults | ForEach-Object { $_.Name + '=' + $_.DesiredLabel }) -join ', '))
    }
    if ($null -ne $idleTimeoutResult) {
        Write-Host ('  Auto sleep:         ' + ([Math]::Round($idleTimeoutResult.SleepSecondsAc / 60.0, 1)) + ' minutes')
        Write-Host ('  Auto hibernate:     ' + ([Math]::Round($idleTimeoutResult.HibernateSecondsAc / 60.0, 1)) + ' minutes')
    }
    Write-Host ''
    Write-Host 'Fixed holidays are excluded at the task-trigger level, so they do not wake the PC.'
    Write-Host 'The Maintain-Schedule task extends the rolling horizon automatically.'
    Write-Host 'Scheduled waking is enabled on both AC power and battery.'
    Write-Host ''
}

function Invoke-Uninstall {
    $backupPath = Get-DataPath @('install-backup.json')
    if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
        [void](Restore-SystemState)
        Write-Host 'Restored the original Windows power, button, screensaver, and lock settings.'
    } else {
        Write-Host 'WARNING: install-backup.json was not found. Original Windows settings cannot be restored automatically.' -ForegroundColor Yellow
    }

    $tasks = Get-RepoTasks
    $taskPath = Get-TaskFolderPath -Config $script:Config
    foreach ($task in $tasks) {
        Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $taskPath -Confirm:$false
    }
    Remove-TaskFolderIfEmpty -Config $script:Config
    Write-Host ("Removed {0} scheduled task(s) from {1}" -f $tasks.Count, $taskPath)

    $root = [IO.Path]::GetFullPath($script:ScriptDir).TrimEnd('\')
    $configFull = [IO.Path]::GetFullPath($script:ConfigPath)
    if ([string]::Equals($configFull, (Join-Path $root 'config.json'), [StringComparison]::OrdinalIgnoreCase) -and
        (Test-Path -LiteralPath $configFull -PathType Leaf)) {
        Remove-Item -LiteralPath $configFull -Force
        Write-Host 'Removed generated config.json.'
    }

    $dataDir = [IO.Path]::GetFullPath((Join-Path $root 'data'))
    if ($dataDir.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase) -and
        (Test-Path -LiteralPath $dataDir -PathType Container)) {
        Remove-Item -LiteralPath $dataDir -Recurse -Force
        Write-Host 'Removed generated data directory (logs, state, and install backup).'
    }

    Write-Host ''
    Write-Host 'Cleanup completed.'
    Write-Host 'Windows Event Log history is managed by Windows and is not deleted by this script.'
    Write-Host 'Source files remain in this folder; you may delete the folder manually.'
}

function Get-NextRuns {
    param([int]$Count = 10)

    $tasks = Get-RepoTasks |
        Where-Object { $_.TaskName -like 'Run-*' } |
        Sort-Object TaskName
    $items = foreach ($task in $tasks) {
        $info = Get-ScheduledTaskInfo -TaskName $task.TaskName -TaskPath $task.TaskPath -ErrorAction SilentlyContinue
        if ($null -ne $info -and $null -ne $info.NextRunTime -and $info.NextRunTime.Year -lt 9999) {
            [pscustomobject]@{
                NextRunTime = $info.NextRunTime
                TaskName    = $task.TaskName
                State       = $task.State
            }
        }
    }
    return @($items | Sort-Object NextRunTime | Select-Object -First $Count)
}

function Invoke-Status {
    $config = $script:Config
    $launchTargets = @(Resolve-LaunchTargets -Config $config)
    $taskPath = Get-TaskFolderPath -Config $config
    $tasks = Get-RepoTasks
    $now = Get-Date
    $horizonEnd = Get-ScheduleHorizonEnd -Now $now

    Write-Host ''
    Write-Host 'Bond reverse-repo auto wake status'
    Write-Host ('  Local time:        ' + $now.ToString('yyyy-MM-dd HH:mm:ss zzz'))
    Write-Host ('  Time zone:         ' + [TimeZoneInfo]::Local.Id)
    Write-Host ('  Configured zone:   ' + $config.timeZoneId)
    Write-Host '  Launch sequence:'
    foreach ($target in $launchTargets) {
        Write-Host ('    ' + $target.Index + '. ' + $target.Name + ': ' + $target.ExecutablePath + ' (wait ' + $target.WaitAfterSeconds + 's, close=' + $target.CloseOnFinish + ')')
    }
    Write-Host ('  Precheck/window:   ' + $config.precheckTime + ' / ' + $config.openTime + '-' + $config.closeTime)
    Write-Host ('  Wake lead:         ' + $config.wakeLeadSeconds + 's (task wake ' + (Get-WakeDateTime -Date $now.Date).ToString('HH:mm') + ', app launch ' + $config.openTime + ')')
    Write-Host '  Rule:              Monday-Friday, excluding fixed rest days'
    Write-Host ('  Rolling horizon:   ' + $config.scheduleHorizonYears + ' years, currently through ' + $horizonEnd.ToString('yyyy-MM-dd'))
    Write-Host ('  Task folder:       ' + $taskPath)
    Write-Host ('  Installed tasks:   ' + $tasks.Count)
    $maintenanceTask = $tasks | Where-Object { $_.TaskName -eq 'Maintain-Schedule' } | Select-Object -First 1
    if ($null -ne $maintenanceTask) {
        try {
            $triggerNames = @(
                foreach ($taskTrigger in @($maintenanceTask.Triggers)) {
                    $taskTrigger.CimClass.CimClassName.Replace('MSFT_Task', '').Replace('Trigger', '')
                }
            )
            Write-Host ('  Auto-recovery:     Maintain-Schedule triggers = ' + ($triggerNames -join ', '))
        }
        catch {
            Write-Host '  Auto-recovery:     Maintain-Schedule installed'
        }
    }
    Write-Host ''

    $nextRuns = Get-NextRuns -Count 8
    if ($nextRuns.Count -eq 0) {
        Write-Host 'No RepoAuto weekday tasks are installed.'
    } else {
        Write-Host 'Next scheduled weekday tasks:'
        foreach ($item in $nextRuns) {
            Write-Host ('  ' + $item.NextRunTime.ToString('yyyy-MM-dd HH:mm') + '  ' + $item.TaskName + ' [' + $item.State + ']')
        }
    }
    Write-Host ''
    Write-Host 'Automatic idle-lock prevention:'
    $lockStatus = Get-NoIdleLockStatus
    $screenSaverState = if ($null -eq $lockStatus.ScreenSaveActive -or $lockStatus.ScreenSaveActive -eq 0) { 'disabled' } else { 'enabled' }
    $lockPolicyState = if ($lockStatus.NoLockScreenPolicy -eq 1) { 'disabled' } else { 'not set' }
    $wakePasswordAc = if ($null -eq $lockStatus.WakePasswordAc) { 'unknown' } else { [string]$lockStatus.WakePasswordAc }
    $wakePasswordDc = if ($null -eq $lockStatus.WakePasswordDc) { 'unknown' } else { [string]$lockStatus.WakePasswordDc }
    Write-Host ('  Screen saver:       ' + $screenSaverState)
    Write-Host ('  Lock-screen page:   ' + $lockPolicyState)
    Write-Host ('  Wake password:      AC=' + $wakePasswordAc + ', battery=' + $wakePasswordDc)
    if ($lockStatus.NoLockScreenPolicy -ne 1 -or $lockStatus.WakePasswordAc -ne 0 -or $lockStatus.WakePasswordDc -ne 0) {
        Write-Host '  WARNING: run: .\RepoAuto.ps1 -Action DisableIdleLock'
    }
    Write-Host ''
    Write-Host 'Lid-close and power-button actions:'
    $sleepActions = @(Get-SleepActionStatus)
    foreach ($sleepAction in $sleepActions) {
        $label = $sleepAction.Name.Replace('_', ' ')
        $desiredText = if ($sleepAction.IsConfigured) { $sleepAction.ActualLabel } else { $sleepAction.ActualLabel + ', expected ' + $sleepAction.DesiredLabel }
        Write-Host ('  ' + $label + ': ' + $desiredText + ' (AC=' + $sleepAction.Ac + ', battery=' + $sleepAction.Dc + ')')
    }
    if (@($sleepActions | Where-Object { -not $_.IsConfigured }).Count -gt 0) {
        Write-Host '  WARNING: run: .\RepoAuto.ps1 -Action SleepActions'
    }
    $idleTimeouts = Get-IdlePowerTimeoutStatus
    if ($null -ne $idleTimeouts) {
        Write-Host ('  Auto sleep: ' + [Math]::Round($idleTimeouts.SleepAc / 60.0, 1) + ' min (AC=' + $idleTimeouts.SleepAc + 's, battery=' + $idleTimeouts.SleepDc + 's)')
        $hibAc = if ($idleTimeouts.HibernateAc -eq 0) { 'Never' } else { ([Math]::Round($idleTimeouts.HibernateAc / 60.0, 1)).ToString() + ' min' }
        $hibDc = if ($idleTimeouts.HibernateDc -eq 0) { 'Never' } else { ([Math]::Round($idleTimeouts.HibernateDc / 60.0, 1)).ToString() + ' min' }
        Write-Host ('  Auto hibernate: AC=' + $hibAc + ', battery=' + $hibDc)
    }
    Write-Host ''
    Write-Host 'Current wake-timer policy:'
    try {
        $policies = @(Get-WakeTimerPolicy)
        foreach ($policy in $policies) {
            $activeLabel = if ($policy.Active) { ' [active]' } else { '' }
            $batteryState = if ($policy.Dc -ne 0) { 'ENABLED' } else { 'DISABLED' }
            Write-Host ("  {0}{1}: AC={2}, battery={3} [{4}]" -f $policy.SchemeGuid, $activeLabel, $policy.Ac, $policy.Dc, $batteryState)
        }
        if (@($policies | Where-Object { $_.Dc -eq 0 }).Count -gt 0) {
            Write-Host '  WARNING: battery wake is disabled on at least one power scheme. Run: .\RepoAuto.ps1 -Action EnableWake'
        }
    }
    catch {
        Write-Host ('  Could not read wake-timer policy: ' + $_.Exception.Message)
    }
    Write-Host ''
}

function Invoke-DryRun {
    $config = $script:Config
    $targets = @(Resolve-LaunchTargets -Config $config)
    $now = Get-Date
    $horizonEnd = Get-ScheduleHorizonEnd -Now $now

    Write-Host 'Launch sequence:'
    foreach ($target in $targets) {
        Write-Host ('  ' + $target.Index + '. ' + $target.Name + ': ' + $target.ExecutablePath + ' (' + $target.Source + ')')
        if (-not [string]::IsNullOrWhiteSpace([string]$target.ShortcutPath)) {
            Write-Host ('     Shortcut: ' + $target.ShortcutPath)
        }
        Write-Host ('     Wait after launch: ' + $target.WaitAfterSeconds + 's; close on finish: ' + $target.CloseOnFinish)
    }
    Write-Host 'Rule:          Monday-Friday, excluding fixed rest days'
    Write-Host ('Horizon:       Rolling ' + $config.scheduleHorizonYears + ' years, currently through ' + $horizonEnd.ToString('yyyy-MM-dd'))
    Write-Host ('Wake task:     Monthly Run-yyyy-MM triggers at ' + (Get-WakeDateTime -Date $now.Date).ToString('HH:mm') + ' [WakeToRun]')
    Write-Host ('App launch:    ' + $config.openTime + '; close/hibernate: ' + $config.closeTime)
    Write-Host ''
    Write-Host 'Next scheduled weekday triggers:'
    $dates = @(Get-ScheduledWeekdays -From $now.Date -Through $horizonEnd | Select-Object -First 10)
    foreach ($date in $dates) {
        $key = $date.ToString('yyyy-MM-dd')
        $wakeAt = Get-WakeDateTime -Date $date
        Write-Host ('  ' + $key + ' ' + $wakeAt.ToString('HH:mm') + '  ' + (Get-RunTaskName -Date $date) + ' [WakeToRun]')
        Write-Host ('  ' + $key + ' ' + $config.precheckTime + '  Precheck-Weekdays')
        Write-Host ('  ' + $key + ' ' + $config.openTime + '  Launch configured app')
    }
}

function Get-AwakeMarkerPath {
    return Get-DataPath @('state', 'awake-marker.json')
}

function Get-AwakeMarker {
    $path = Get-AwakeMarkerPath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return $null
    }
    try {
        $marker = Read-JsonFile -Path $path
        $utc = [DateTimeOffset]::Parse(
            [string]$marker.utc,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind
        ).UtcDateTime
        return [pscustomobject]@{
            Utc        = $utc
            LocalTime  = [string]$marker.localTime
            Date       = [string]$marker.date
        }
    }
    catch {
        return $null
    }
}

function Invoke-Precheck {
    $now = Get-Date
    if (Test-GuaranteedRestDay -Date $now.Date) {
        Write-Log -Event 'precheck_skipped_fixed_rest_day' -Data @{
            date = $now.ToString('yyyy-MM-dd')
        }
        return
    }

    $marker = [ordered]@{
        date      = $now.ToString('yyyy-MM-dd')
        localTime = $now.ToString('o')
        utc       = $now.ToUniversalTime().ToString('o')
        source    = 'RepoAuto-Precheck'
    }
    Write-JsonFile -Path (Get-AwakeMarkerPath) -Value $marker
    Write-Log -Event 'precheck_awake_marker' -Data @{
        date = $marker.date
        time = $marker.localTime
    }
}

if (-not ('RepoAuto.NativePower' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace RepoAuto {
    public static class NativePower {
        [StructLayout(LayoutKind.Sequential)]
        private struct LASTINPUTINFO {
            public uint cbSize;
            public uint dwTime;
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);

        [DllImport("powrprof.dll", SetLastError = true)]
        private static extern bool SetSuspendState(bool hibernate, bool forceCritical, bool disableWakeEvent);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);

        public static long GetIdleMilliseconds() {
            LASTINPUTINFO info = new LASTINPUTINFO();
            info.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
            if (!GetLastInputInfo(ref info)) {
                return -1;
            }
            uint tick = unchecked((uint)Environment.TickCount);
            return (long)unchecked(tick - info.dwTime);
        }

        public static bool Suspend() {
            return SetSuspendState(false, true, false);
        }

        public static bool Hibernate() {
            return SetSuspendState(true, true, false);
        }

        public static bool DisableScreenSaver() {
            // SPI_SETSCREENSAVEACTIVE with SPIF_UPDATEINIFILE | SPIF_SENDCHANGE.
            return SystemParametersInfo(0x0011, 0, IntPtr.Zero, 3);
        }

        public static bool SetScreenSaverActive(bool active) {
            return SystemParametersInfo(0x0011, active ? 1u : 0u, IntPtr.Zero, 3);
        }
    }
}
'@
}

function Get-KernelPowerEvents {
    param([int]$LookbackHours = 24)

    try {
        $start = (Get-Date).AddHours(-1 * [Math]::Abs($LookbackHours))
        $events = Get-WinEvent -FilterHashtable @{
            LogName      = 'System'
            ProviderName = 'Microsoft-Windows-Kernel-Power'
            Id           = @(42, 107)
            StartTime    = $start
        } -MaxEvents 40 -ErrorAction Stop
        return @($events | Sort-Object TimeCreated)
    }
    catch {
        return @()
    }
}

function Get-PowerTroubleshooterResumes {
    param([int]$LookbackMinutes = 15)

    $results = New-Object System.Collections.Generic.List[object]
    try {
        $events = Get-WinEvent -FilterHashtable @{
            LogName      = 'System'
            ProviderName = 'Microsoft-Windows-Power-Troubleshooter'
            Id           = 1
            StartTime    = (Get-Date).AddMinutes(-1 * [Math]::Abs($LookbackMinutes))
        } -MaxEvents 10 -ErrorAction Stop

        foreach ($event in $events) {
            try {
                $xml = [xml]$event.ToXml()
                $sleepText = $null
                $wakeText = $null
                foreach ($node in $xml.Event.EventData.Data) {
                    if ($node.Name -eq 'SleepTime') { $sleepText = [string]$node.'#text' }
                    if ($node.Name -eq 'WakeTime') { $wakeText = [string]$node.'#text' }
                }
                if (-not [string]::IsNullOrWhiteSpace($wakeText)) {
                    $wakeUtc = [DateTimeOffset]::Parse(
                        $wakeText,
                        [Globalization.CultureInfo]::InvariantCulture,
                        [Globalization.DateTimeStyles]::RoundtripKind
                    ).UtcDateTime
                    $sleepUtc = $null
                    if (-not [string]::IsNullOrWhiteSpace($sleepText)) {
                        $sleepUtc = [DateTimeOffset]::Parse(
                            $sleepText,
                            [Globalization.CultureInfo]::InvariantCulture,
                            [Globalization.DateTimeStyles]::RoundtripKind
                        ).UtcDateTime
                    }
                    $results.Add([pscustomobject]@{
                        SleepTimeUtc = $sleepUtc
                        WakeTimeUtc  = $wakeUtc
                        EventTimeUtc = $event.TimeCreated.ToUniversalTime()
                    })
                }
            }
            catch {
                # Ignore one malformed event and keep inspecting the rest.
            }
        }
    }
    catch {
        return @()
    }
    return @($results | Sort-Object WakeTimeUtc)
}

function Resolve-InitialPowerState {
    param(
        [Parameter(Mandatory = $true)][bool]$MarkerFresh,
        [AllowNull()]$MarkerUtc,
        [object[]]$KernelEvents = @(),
        [object[]]$ResumeEvents = @(),
        [Parameter(Mandatory = $true)][long]$IdleMs,
        [Parameter(Mandatory = $true)][datetime]$NowUtc,
        [Parameter(Mandatory = $true)][datetime]$ScheduleUtc,
        [Parameter(Mandatory = $true)][datetime]$PrecheckUtc
    )

    $kernels = @($KernelEvents | Sort-Object TimeUtc)
    $resumes = @($ResumeEvents | Sort-Object WakeTimeUtc)
    $lastResume = if ($resumes.Count -gt 0) { $resumes[$resumes.Count - 1] } else { $null }
    $resumedAfterMarker = $false

    if ($MarkerFresh -and $null -ne $lastResume -and $null -ne $lastResume.SleepTimeUtc) {
        if ($lastResume.SleepTimeUtc -ge $MarkerUtc.AddSeconds(-2) -and
            $lastResume.WakeTimeUtc -ge $PrecheckUtc.AddSeconds(-30)) {
            $resumedAfterMarker = $true
        }
    }
    if ($MarkerFresh -and $kernels.Count -gt 0) {
        $lastKernel = $kernels[$kernels.Count - 1]
        if ($lastKernel.TimeUtc -ge $MarkerUtc.AddSeconds(-2) -and
            ($lastKernel.Id -eq 42 -or $lastKernel.Id -eq 107)) {
            $resumedAfterMarker = $true
        }
    }

    if ($MarkerFresh -and -not $resumedAfterMarker) {
        return [pscustomobject]@{
            WasAwake = $true
            Evidence = 'fresh_awake_marker'
            IdleMs   = $IdleMs
        }
    }

    if ($MarkerFresh -and $resumedAfterMarker) {
        # The 14:59 marker proves the PC was awake, then power events prove it
        # slept/hibernated and resumed in the wake window. Restore hibernate even if
        # the action click was recent enough to look like ordinary user input.
        return [pscustomobject]@{
            WasAwake = $false
            Evidence = 'slept_after_awake_marker_then_resumed'
            IdleMs   = $IdleMs
        }
    }

    $manualInputThresholdMs = 90000
    $recentResume = $null
    if ($null -ne $lastResume) {
        if ($lastResume.WakeTimeUtc -ge $ScheduleUtc.AddSeconds(-180) -and
            $lastResume.WakeTimeUtc -le $NowUtc.AddSeconds(60)) {
            $recentResume = $lastResume
        }
    }
    if ($null -ne $recentResume) {
        if ($IdleMs -ge 0 -and $IdleMs -lt $manualInputThresholdMs) {
            return [pscustomobject]@{
                WasAwake = $true
                Evidence = 'recent_resume_with_user_input'
                IdleMs   = $IdleMs
            }
        }
        return [pscustomobject]@{
            WasAwake = $false
            Evidence = 'recent_resume_without_user_input'
            IdleMs   = $IdleMs
        }
    }

    if ($kernels.Count -gt 0) {
        $lastKernel = $kernels[$kernels.Count - 1]
        if ($lastKernel.Id -eq 42) {
            return [pscustomobject]@{
                WasAwake = $false
                Evidence = 'last_kernel_power_event_was_sleep'
                IdleMs   = $IdleMs
            }
        }
        if ($lastKernel.Id -eq 107 -and $lastKernel.TimeUtc -ge $ScheduleUtc.AddSeconds(-180)) {
            return [pscustomobject]@{
                WasAwake = $false
                Evidence = 'recent_kernel_power_resume'
                IdleMs   = $IdleMs
            }
        }
        if ($lastKernel.Id -eq 107 -and $lastKernel.TimeUtc -lt $ScheduleUtc.AddSeconds(-180)) {
            return [pscustomobject]@{
                WasAwake = $true
                Evidence = 'older_kernel_power_resume'
                IdleMs   = $IdleMs
            }
        }
    }

    # With no usable event-log evidence, a missing 14:59 marker is the normal
    # signature of a sleeping PC. This fails safe toward restoring sleep.
    return [pscustomobject]@{
        WasAwake = $false
        Evidence = 'missing_awake_marker_fallback_asleep'
        IdleMs   = $IdleMs
    }
}

function Get-InitialPowerState {
    param([Parameter(Mandatory = $true)][datetime]$ScheduleLocal)

    $idleMs = [RepoAuto.NativePower]::GetIdleMilliseconds()
    if ($InitialState -ne 'Auto') {
        return [pscustomobject]@{
            WasAwake = ($InitialState -eq 'Awake')
            Evidence = 'manual_override'
            IdleMs   = $idleMs
        }
    }

    $nowUtc = [DateTime]::UtcNow
    $scheduleUtc = $ScheduleLocal.ToUniversalTime()
    $precheckLocal = ConvertTo-DateTimeLocal -Date $ScheduleLocal.ToString('yyyy-MM-dd') -Time $script:Config.precheckTime
    $precheckUtc = $precheckLocal.ToUniversalTime()
    $marker = Get-AwakeMarker
    $markerFresh = $false
    $markerUtc = $null
    if ($null -ne $marker) {
        $markerFresh = (
            $marker.Utc -ge $precheckUtc.AddSeconds(-30) -and
            $marker.Utc -le $nowUtc.AddSeconds(30) -and
            $marker.Date -eq $ScheduleLocal.ToString('yyyy-MM-dd')
        )
        $markerUtc = $marker.Utc
    }

    $kernelEvents = @()
    foreach ($event in @(Get-KernelPowerEvents -LookbackHours 24)) {
        $kernelEvents += [pscustomobject]@{
            TimeUtc = $event.TimeCreated.ToUniversalTime()
            Id      = [int]$event.Id
        }
    }
    $resumeEvents = @(Get-PowerTroubleshooterResumes -LookbackMinutes 15)

    return Resolve-InitialPowerState `
        -MarkerFresh $markerFresh `
        -MarkerUtc $markerUtc `
        -KernelEvents $kernelEvents `
        -ResumeEvents $resumeEvents `
        -IdleMs $idleMs `
        -NowUtc $nowUtc `
        -ScheduleUtc $scheduleUtc `
        -PrecheckUtc $precheckUtc
}

function Wait-UntilLocal {
    param([Parameter(Mandatory = $true)][datetime]$Target)

    while ([datetime]::Now -lt $Target) {
        $remaining = ($Target - [datetime]::Now).TotalMilliseconds
        $delay = [Math]::Min(1000, [Math]::Max(50, [int]$remaining))
        Start-Sleep -Milliseconds $delay
    }
}

function Get-ClientProcesses {
    param([Parameter(Mandatory = $true)][string]$ExecutablePath)

    $leaf = [IO.Path]::GetFileName($ExecutablePath)
    $escapedLeaf = $leaf.Replace("'", "''")
    $resolved = [IO.Path]::GetFullPath($ExecutablePath)
    try {
        $processes = @(Get-CimInstance Win32_Process -Filter "Name='$escapedLeaf'" -ErrorAction Stop)
    }
    catch {
        return @()
    }

    $matches = @()
    foreach ($process in $processes) {
        if ([string]::IsNullOrWhiteSpace([string]$process.ExecutablePath)) {
            continue
        }
        try {
            $candidate = [IO.Path]::GetFullPath([string]$process.ExecutablePath)
            if ([string]::Equals($candidate, $resolved, [StringComparison]::OrdinalIgnoreCase)) {
                $matches += $process
            }
        }
        catch {
            # Ignore an inaccessible or transient process path.
        }
    }
    return $matches
}

function ConvertTo-ProcessRecord {
    param([Parameter(Mandatory = $true)][int]$ProcessId)

    try {
        $process = Get-Process -Id $ProcessId -ErrorAction Stop
        return [pscustomobject]@{
            Pid          = $process.Id
            Name         = $process.ProcessName
            StartTimeUtc = $process.StartTime.ToUniversalTime()
        }
    }
    catch {
        return $null
    }
}

function Get-ProcessTreeRecords {
    param(
        [Parameter(Mandatory = $true)][int[]]$RootPids,
        [Parameter(Mandatory = $true)][datetime]$NotBeforeUtc
    )

    try {
        $all = @(Get-CimInstance Win32_Process -ErrorAction Stop | Select-Object ProcessId, ParentProcessId, CreationDate, Name)
    }
    catch {
        $all = @()
    }

    $found = New-Object 'System.Collections.Generic.HashSet[int]'
    $queue = New-Object 'System.Collections.Generic.Queue[int]'
    foreach ($rootPid in $RootPids) {
        if ($found.Add($rootPid)) {
            $queue.Enqueue($rootPid)
        }
    }

    while ($queue.Count -gt 0) {
        $parent = $queue.Dequeue()
        foreach ($process in $all) {
            if ([int]$process.ParentProcessId -ne $parent) {
                continue
            }
            $createdUtc = $null
            if ($process.CreationDate -is [datetime]) {
                $createdUtc = $process.CreationDate.ToUniversalTime()
            }
            if ($null -ne $createdUtc -and $createdUtc -lt $NotBeforeUtc.AddSeconds(-3)) {
                continue
            }
            if ($found.Add([int]$process.ProcessId)) {
                $queue.Enqueue([int]$process.ProcessId)
            }
        }
    }

    $records = New-Object System.Collections.Generic.List[object]
    foreach ($pidValue in $found) {
        $record = ConvertTo-ProcessRecord -ProcessId $pidValue
        if ($null -ne $record) {
            $records.Add($record)
        }
    }
    return @($records | Sort-Object StartTimeUtc)
}

function Start-TradingClientIfNeeded {
    param(
        [Parameter(Mandatory = $true)][string]$ExecutablePath,
        [double]$WaitAfterSeconds = 0,
        [int]$StepIndex = 0,
        [string]$StepName = ''
    )

    $existing = @(Get-ClientProcesses -ExecutablePath $ExecutablePath)
    if ($existing.Count -gt 0) {
        if ($WaitAfterSeconds -gt 0) {
            Start-Sleep -Milliseconds ([int]($WaitAfterSeconds * 1000))
        }
        return [pscustomobject]@{
            Launched = $false
            Reason   = 'already_running'
            ExistingPids = @($existing | ForEach-Object { [int]$_.ProcessId })
            Processes = @()
            StepIndex = $StepIndex
            StepName = $StepName
            WaitedSeconds = $WaitAfterSeconds
        }
    }

    $launchUtc = [DateTime]::UtcNow
    $started = Start-Process `
        -FilePath $ExecutablePath `
        -WorkingDirectory (Split-Path -Parent $ExecutablePath) `
        -PassThru

    $rootPids = New-Object 'System.Collections.Generic.HashSet[int]'
    [void]$rootPids.Add([int]$started.Id)
    $deadline = [datetime]::UtcNow.AddSeconds(8)
    $newClientPids = @()
    while ([datetime]::UtcNow -lt $deadline) {
        Start-Sleep -Milliseconds 400
        $newClientPids = @(Get-ClientProcesses -ExecutablePath $ExecutablePath)
        foreach ($process in $newClientPids) {
            [void]$rootPids.Add([int]$process.ProcessId)
        }
        if ($rootPids.Count -gt 0) {
            $aliveRoots = @()
            foreach ($pidValue in $rootPids) {
                if (Get-Process -Id $pidValue -ErrorAction SilentlyContinue) {
                    $aliveRoots += $pidValue
                }
            }
            if ($aliveRoots.Count -gt 0) {
                break
            }
        }
    }

    if ($newClientPids.Count -eq 0 -and -not ($rootPids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })) {
        return [pscustomobject]@{
            Launched     = $true
            Reason       = 'started_but_no_live_process_detected'
            ExistingPids = @()
            Processes    = @()
            RootPid      = [int]$started.Id
            LaunchUtc    = $launchUtc
            StepIndex    = $StepIndex
            StepName     = $StepName
            WaitedSeconds = $WaitAfterSeconds
        }
    }

    $settleMilliseconds = [Math]::Max(1200, [int]($WaitAfterSeconds * 1000))
    Start-Sleep -Milliseconds $settleMilliseconds
    $tree = @(Get-ProcessTreeRecords -RootPids @($rootPids) -NotBeforeUtc $launchUtc)
    return [pscustomobject]@{
        Launched     = $true
        Reason       = 'launched'
        ExistingPids = @()
        Processes    = $tree
        RootPid      = [int]$started.Id
        LaunchUtc    = $launchUtc
        StepIndex    = $StepIndex
        StepName     = $StepName
        WaitedSeconds = $WaitAfterSeconds
    }
}

function Test-SameProcess {
    param(
        [Parameter(Mandatory = $true)]$Tracked,
        [Parameter(Mandatory = $true)]$Current
    )

    $delta = [Math]::Abs(($Current.StartTime.ToUniversalTime() - $Tracked.StartTimeUtc).TotalSeconds)
    return ($delta -lt 2)
}

function Close-TrackedProcesses {
    param(
        [Parameter(Mandatory = $true)][object[]]$Tracked,
        [int]$ForceAfterSeconds = 5
    )

    $graceful = New-Object System.Collections.Generic.List[object]
    $closedPids = New-Object System.Collections.Generic.List[int]
    $forcedPids = New-Object System.Collections.Generic.List[int]

    foreach ($item in $Tracked) {
        try {
            $current = Get-Process -Id $item.Pid -ErrorAction Stop
            if (-not (Test-SameProcess -Tracked $item -Current $current)) {
                continue
            }
            $graceful.Add($item)
            if ($current.MainWindowHandle -ne [IntPtr]::Zero) {
                [void]$current.CloseMainWindow()
            }
        }
        catch {
            # The process already exited.
        }
    }

    $deadline = [datetime]::UtcNow.AddSeconds([Math]::Max(0, $ForceAfterSeconds))
    do {
        $anyAlive = $false
        foreach ($item in $graceful) {
            try {
                $current = Get-Process -Id $item.Pid -ErrorAction Stop
                if (Test-SameProcess -Tracked $item -Current $current) {
                    $anyAlive = $true
                }
            }
            catch {
                # Gone.
            }
        }
        if (-not $anyAlive) {
            break
        }
        Start-Sleep -Milliseconds 300
    } while ([datetime]::UtcNow -lt $deadline)

    foreach ($item in $graceful) {
        try {
            $current = Get-Process -Id $item.Pid -ErrorAction Stop
            if (Test-SameProcess -Tracked $item -Current $current) {
                Stop-Process -Id $item.Pid -Force -ErrorAction Stop
                $forcedPids.Add([int]$item.Pid)
            }
        }
        catch {
            # A process that exited before force-stop is graceful in effect.
        }
    }

    foreach ($item in $Tracked) {
        if (-not (Get-Process -Id $item.Pid -ErrorAction SilentlyContinue)) {
            $closedPids.Add([int]$item.Pid)
        }
    }

    return [pscustomobject]@{
        ClosedPids = @($closedPids)
        ForcedPids = @($forcedPids)
    }
}

function Invoke-Hibernate {
    Write-Log -Event 'hibernate_requested' -Data @{
        method = 'SetSuspendState(Hibernate)'
    }
    $ok = [RepoAuto.NativePower]::Hibernate()
    if (-not $ok) {
        $code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "SetSuspendState(Hibernate) failed with Win32 error $code"
    }
    Write-Log -Event 'hibernate_call_returned'
}

function Invoke-Run {
    $config = $script:Config
    $now = Get-Date
    if (Test-GuaranteedRestDay -Date $now.Date) {
        Write-Log -Event 'run_skipped_fixed_rest_day' -Data @{
            date = $now.ToString('yyyy-MM-dd')
        }
        return
    }

    $currentZone = [TimeZoneInfo]::Local.Id
    if ($currentZone -ne $config.timeZoneId) {
        throw "Time zone mismatch: current='$currentZone', configured='$($config.timeZoneId)'."
    }

    $dateKey = $now.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $wakeAt = Get-WakeDateTime -Date $now.Date
    $openAt = ConvertTo-DateTimeLocal -Date $dateKey -Time $config.openTime
    $closeAt = ConvertTo-DateTimeLocal -Date $dateKey -Time $config.closeTime
    if ($closeAt -le $openAt) {
        throw 'closeTime must be later than openTime.'
    }
    if ($wakeAt -gt $openAt) {
        throw 'wakeLeadSeconds produced a wake time after openTime.'
    }

    $taskStartedAt = Get-Date
    $taskDelaySeconds = ($taskStartedAt - $openAt).TotalSeconds
    if ($taskDelaySeconds -gt [double]$config.maxOpenDelaySeconds) {
        Write-Log -Level 'WARN' -Event 'run_skipped_late' -Data @{
            delaySeconds = [Math]::Round($taskDelaySeconds, 1)
            maxDelay     = $config.maxOpenDelaySeconds
        }
        return
    }

    $targets = @(Resolve-LaunchTargets -Config $config)
    # Capture this immediately, before the early-wake window lets the 14:59
    # Precheck task write a marker. Otherwise a task-woken PC would look awake.
    $initial = Get-InitialPowerState -ScheduleLocal $openAt
    Write-Log -Event 'wake_window_started' -Data @{
        taskStartedAt  = $taskStartedAt.ToString('o')
        wakeAt         = $wakeAt.ToString('o')
        openAt         = $openAt.ToString('o')
        leadSeconds    = [int]$config.wakeLeadSeconds
        wasAwake       = [bool]$initial.WasAwake
        initialEvidence = [string]$initial.Evidence
        idleMs         = [long]$initial.IdleMs
    }

    if ([datetime]::Now -lt $openAt) {
        Wait-UntilLocal -Target $openAt
    }

    $startedAt = Get-Date
    $delaySeconds = ($startedAt - $openAt).TotalSeconds
    if ($delaySeconds -gt [double]$config.maxOpenDelaySeconds) {
        Write-Log -Level 'WARN' -Event 'run_skipped_late' -Data @{
            delaySeconds = [Math]::Round($delaySeconds, 1)
            maxDelay     = $config.maxOpenDelaySeconds
        }
        return
    }

    $sequenceForLog = @()
    foreach ($target in $targets) {
        $sequenceForLog += [ordered]@{
            index              = [int]$target.Index
            name               = [string]$target.Name
            executable         = [string]$target.ExecutablePath
            source             = [string]$target.Source
            waitAfterSeconds   = [double]$target.WaitAfterSeconds
            closeOnFinish      = [bool]$target.CloseOnFinish
        }
    }
    Write-Log -Event 'run_started' -Data @{
        date           = $dateKey
        wakeAt         = $wakeAt.ToString('o')
        openAt         = $openAt.ToString('o')
        closeAt        = $closeAt.ToString('o')
        taskStartedAt  = $taskStartedAt.ToString('o')
        leadSeconds    = [int]$config.wakeLeadSeconds
        wasAwake       = [bool]$initial.WasAwake
        initialEvidence = [string]$initial.Evidence
        idleMs         = [long]$initial.IdleMs
        launchSequence = $sequenceForLog
    }

    $launches = New-Object System.Collections.Generic.List[object]
    foreach ($target in $targets) {
        $launch = Start-TradingClientIfNeeded `
            -ExecutablePath $target.ExecutablePath `
            -WaitAfterSeconds ([double]$target.WaitAfterSeconds) `
            -StepIndex ([int]$target.Index) `
            -StepName ([string]$target.Name)
        $launches.Add($launch)

        if (-not $launch.Launched -and $launch.Reason -eq 'already_running') {
            Write-Log -Level 'WARN' -Event 'launch_step_already_running' -Data @{
                stepIndex       = [int]$target.Index
                stepName        = [string]$target.Name
                executable      = [string]$target.ExecutablePath
                existingPids    = @($launch.ExistingPids)
                waitedSeconds   = [double]$target.WaitAfterSeconds
                action          = 'left_running_without_launching_another_instance'
            }
        } elseif ($launch.Launched -and $launch.Reason -eq 'launched') {
            $trackedForLog = @()
            foreach ($process in @($launch.Processes)) {
                $trackedForLog += [ordered]@{
                    pid          = [int]$process.Pid
                    name         = [string]$process.Name
                    startTimeUtc = $process.StartTimeUtc.ToString('o')
                }
            }
            Write-Log -Event 'launch_step_started' -Data @{
                stepIndex       = [int]$target.Index
                stepName        = [string]$target.Name
                executable      = [string]$target.ExecutablePath
                rootPid         = [int]$launch.RootPid
                processCount    = @($launch.Processes).Count
                waitedSeconds   = [double]$target.WaitAfterSeconds
                processes       = $trackedForLog
            }
        } else {
            Write-Log -Level 'WARN' -Event 'launch_step_not_detected' -Data @{
                stepIndex     = [int]$target.Index
                stepName      = [string]$target.Name
                executable    = [string]$target.ExecutablePath
                rootPid       = [int]$launch.RootPid
                reason        = [string]$launch.Reason
                waitedSeconds = [double]$target.WaitAfterSeconds
            }
        }
    }

    Wait-UntilLocal -Target $closeAt
    Write-Log -Event 'close_window_reached' -Data @{
        time = (Get-Date).ToString('o')
    }

    $trackedForClose = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $targets.Count; $i++) {
        $target = $targets[$i]
        $launch = $launches[$i]
        if ([bool]$target.CloseOnFinish -and $launch.Launched -and @($launch.Processes).Count -gt 0) {
            foreach ($process in @($launch.Processes)) {
                $trackedForClose.Add($process)
            }
        }
    }
    if ($trackedForClose.Count -gt 0) {
        $closeResult = Close-TrackedProcesses `
            -Tracked $trackedForClose.ToArray() `
            -ForceAfterSeconds ([int]$config.forceCloseAfterSeconds)
        Write-Log -Event 'client_closed' -Data @{
            processCount = $trackedForClose.Count
            closedPids   = @($closeResult.ClosedPids)
            forcedPids   = @($closeResult.ForcedPids)
        }
    } else {
        Write-Log -Level 'WARN' -Event 'client_not_found_at_close' -Data @{
            reason = 'No process launched by this run was selected for closing.'
        }
    }

    if ([bool]$initial.WasAwake) {
        Write-Log -Event 'hibernate_skipped_was_awake' -Data @{
            evidence = [string]$initial.Evidence
        }
        return
    }

    if (@($launches | Where-Object { $_.Launched }).Count -eq 0) {
        Write-Log -Event 'hibernate_restored_despite_existing_apps' -Data @{
            stepCount = $launches.Count
        }
    }

    Invoke-Hibernate
}

function Assert-True {
    param(
        [Parameter(Mandatory = $true)][bool]$Condition,
        [Parameter(Mandatory = $true)][string]$Message
    )
    if (-not $Condition) {
        throw "SELF-TEST FAILED: $Message"
    }
}

function Invoke-SelfTest {
    $config = $script:Config
    $launchTargets = @(Resolve-LaunchTargets -Config $config)
    Assert-True ($launchTargets.Count -ge 1) 'launch sequence should contain at least one step'
    foreach ($launchTarget in $launchTargets) {
        Assert-True (Test-Path -LiteralPath $launchTarget.ExecutablePath) "launch target should exist: $($launchTarget.Name)"
    }
    Assert-True ((Get-TaskFolderPath -Config $config).StartsWith('\')) 'task folder should be absolute'
    Assert-True ($config.enableHibernation -is [bool]) 'hibernation enable setting should be boolean'
    Assert-True ($config.enableWakeTimersOnBattery -is [bool]) 'battery wake-timer setting should be boolean'
    Assert-True ($config.preventAutomaticIdleLock -is [bool]) 'automatic idle-lock setting should be boolean'
    Assert-True ($config.configureIdleTimeouts -is [bool]) 'idle timeout setting should be boolean'
    Assert-True ((ConvertTo-PowerActionIndex -Action 'Hibernate') -eq 2) 'Hibernate should map to power index 2'
    if ([bool]$config.configureIdleTimeouts) {
        Assert-True ([int]$config.autoHibernateAfterSeconds -ge [int]$config.autoSleepAfterSeconds) 'auto-hibernate timeout should not precede auto-sleep'
    }
    Assert-True ($null -eq $config.PSObject.Properties['calendarFile']) 'calendar configuration should not be required'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2027-01-01')) 'New Year fixed rest day should be excluded'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2027-05-01')) 'Labour Day fixed rest day should be excluded'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2027-10-01')) 'National Day fixed rest day should be excluded'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2027-02-09')) '2027 official Spring Festival closure should be excluded'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2027-02-14')) 'Weekend should be excluded even if it is a national make-up workday'
    Assert-True (-not (Test-GuaranteedRestDay -Date ([datetime]'2026-12-30'))) 'Normal weekday should be scheduled'
    Assert-True (-not (Test-GuaranteedRestDay -Date ([datetime]'2027-01-04'))) 'First trading weekday after New Year should be scheduled'
    Assert-True ((Get-RunTaskName -Date ([datetime]'2027-02-09')) -eq 'Run-2027-02') 'monthly Run task naming should work'

    Assert-True ((ConvertFrom-LunarDate -Year 2031 -Month 1 -Day 1).ToString('yyyy-MM-dd') -eq '2031-01-23') '2031 lunar New Year calculation should be correct'
    Assert-True ((ConvertFrom-LunarDate -Year 2032 -Month 1 -Day 1).ToString('yyyy-MM-dd') -eq '2032-02-11') '2032 lunar New Year calculation should be correct'
    Assert-True ((Get-QingmingDate -Year 2031).ToString('yyyy-MM-dd') -eq '2031-04-05') '2031 Qingming calculation should be correct'
    Assert-True ((Get-QingmingDate -Year 2032).ToString('yyyy-MM-dd') -eq '2032-04-04') '2032 Qingming calculation should be correct'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2031-05-01')) '2031 Labour Day should be excluded'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2031-10-01')) '2031 National Day should be excluded'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2032-02-11')) '2032 lunar New Year should be excluded'
    Assert-True (-not (Test-GuaranteedRestDay -Date ([datetime]'2031-01-02'))) 'Ordinary 2031 weekday should be scheduled'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2100-01-01')) 'Gregorian fixed rest rules should continue after 2099'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2100-05-01')) 'Labour Day should continue after 2099'
    Assert-True (Test-GuaranteedRestDay -Date ([datetime]'2100-10-01')) 'National Day should continue after 2099'

    $horizonFrom2026 = Get-ScheduleHorizonEnd -Now ([datetime]'2026-12-29')
    $horizonFrom2032 = Get-ScheduleHorizonEnd -Now ([datetime]'2032-01-01')
    $horizonFrom2099 = Get-ScheduleHorizonEnd -Now ([datetime]'2099-01-01')
    Assert-True ($horizonFrom2026.ToString('yyyy-MM-dd') -eq '2036-12-31') 'rolling horizon from 2026 should reach 2036'
    Assert-True ($horizonFrom2032.ToString('yyyy-MM-dd') -eq '2042-12-31') 'rolling horizon should continue advancing in 2032'
    Assert-True ($horizonFrom2099.ToString('yyyy-MM-dd') -eq '2109-12-31') 'rolling horizon should not stop at 2099'

    $allScheduled = @(Get-ScheduledWeekdays -From ([datetime]'2026-01-01') -Through $horizonFrom2026)
    Assert-True ($allScheduled.Count -gt 2500) 'rolling ten-year horizon should contain a full weekday schedule'
    $monthCounts = @{}
    foreach ($date in $allScheduled) {
        $monthKey = $date.ToString('yyyy-MM', [Globalization.CultureInfo]::InvariantCulture)
        if (-not $monthCounts.ContainsKey($monthKey)) {
            $monthCounts[$monthKey] = 0
        }
        $monthCounts[$monthKey]++
    }
    $maxMonthlyTriggers = ($monthCounts.Values | Measure-Object -Maximum).Maximum
    Assert-True ($maxMonthlyTriggers -le 48) 'no monthly Run task may exceed the 48-trigger Task Scheduler limit'

    $parsedWake = ConvertFrom-WakeTimerOutput -Output @(
        'Current AC Power Setting Index: 0x00000001',
        'Current DC Power Setting Index: 0x00000001'
    )
    Assert-True ($parsedWake.Ac -eq 1 -and $parsedWake.Dc -eq 1) 'wake-timer output parser should read AC and battery values'

    $precheckAt = ConvertTo-DateTimeLocal -Date '2026-12-30' -Time $config.precheckTime
    $openAt = ConvertTo-DateTimeLocal -Date '2026-12-30' -Time $config.openTime
    $closeAt = ConvertTo-DateTimeLocal -Date '2026-12-30' -Time $config.closeTime
    $wakeAt = Get-WakeDateTime -Date ([datetime]'2026-12-30')
    Assert-True ($wakeAt -eq $openAt.AddSeconds(-1 * [int]$config.wakeLeadSeconds)) 'task wake time should be open time minus wakeLeadSeconds'
    Assert-True ($precheckAt -lt $wakeAt) 'precheck should run before the early wake trigger so a sleeping PC cannot be misclassified'
    Assert-True ($precheckAt -lt $openAt) 'precheck should be before open'
    Assert-True ($openAt -lt $closeAt) 'open should be before close'

    $scheduleUtc = [datetime]::SpecifyKind([datetime]'2026-12-30T07:00:00', [DateTimeKind]::Utc)
    $precheckUtc = $scheduleUtc.AddMinutes(-1)
    $caseMarkerAwake = Resolve-InitialPowerState `
        -MarkerFresh $true `
        -MarkerUtc $precheckUtc `
        -KernelEvents @() `
        -ResumeEvents @() `
        -IdleMs 600000 `
        -NowUtc $scheduleUtc.AddSeconds(2) `
        -ScheduleUtc $scheduleUtc `
        -PrecheckUtc $precheckUtc
    Assert-True ($caseMarkerAwake.WasAwake -and $caseMarkerAwake.Evidence -eq 'fresh_awake_marker') 'fresh marker should mean originally awake'

    $recentResume = [pscustomobject]@{
        SleepTimeUtc = $scheduleUtc.AddSeconds(-20)
        WakeTimeUtc  = $scheduleUtc.AddSeconds(1)
    }
    $caseWoken = Resolve-InitialPowerState `
        -MarkerFresh $false `
        -MarkerUtc $null `
        -KernelEvents @([pscustomobject]@{ TimeUtc = $scheduleUtc.AddSeconds(-15); Id = 42 }) `
        -ResumeEvents @($recentResume) `
        -IdleMs 300000 `
        -NowUtc $scheduleUtc.AddSeconds(3) `
        -ScheduleUtc $scheduleUtc `
        -PrecheckUtc $precheckUtc
    Assert-True (-not $caseWoken.WasAwake -and $caseWoken.Evidence -eq 'recent_resume_without_user_input') 'scheduled wake without input should mean originally asleep'

    $caseMarkerThenSleep = Resolve-InitialPowerState `
        -MarkerFresh $true `
        -MarkerUtc $precheckUtc `
        -KernelEvents @([pscustomobject]@{ TimeUtc = $scheduleUtc.AddSeconds(-10); Id = 42 }) `
        -ResumeEvents @($recentResume) `
        -IdleMs 30000 `
        -NowUtc $scheduleUtc.AddSeconds(3) `
        -ScheduleUtc $scheduleUtc `
        -PrecheckUtc $precheckUtc
    Assert-True (-not $caseMarkerThenSleep.WasAwake -and $caseMarkerThenSleep.Evidence -eq 'slept_after_awake_marker_then_resumed') 'sleep after the marker should invalidate the marker'

    $caseManualWake = Resolve-InitialPowerState `
        -MarkerFresh $false `
        -MarkerUtc $null `
        -KernelEvents @() `
        -ResumeEvents @($recentResume) `
        -IdleMs 5000 `
        -NowUtc $scheduleUtc.AddSeconds(3) `
        -ScheduleUtc $scheduleUtc `
        -PrecheckUtc $precheckUtc
    Assert-True ($caseManualWake.WasAwake -and $caseManualWake.Evidence -eq 'recent_resume_with_user_input') 'recent resume with user input should mean already awake'

    $caseOldResume = Resolve-InitialPowerState `
        -MarkerFresh $false `
        -MarkerUtc $null `
        -KernelEvents @([pscustomobject]@{ TimeUtc = $scheduleUtc.AddHours(-3); Id = 107 }) `
        -ResumeEvents @() `
        -IdleMs 600000 `
        -NowUtc $scheduleUtc.AddSeconds(3) `
        -ScheduleUtc $scheduleUtc `
        -PrecheckUtc $precheckUtc
    Assert-True ($caseOldResume.WasAwake -and $caseOldResume.Evidence -eq 'older_kernel_power_resume') 'an old resume should mean the PC stayed awake'

    $caseNoEvidence = Resolve-InitialPowerState `
        -MarkerFresh $false `
        -MarkerUtc $null `
        -KernelEvents @() `
        -ResumeEvents @() `
        -IdleMs 600000 `
        -NowUtc $scheduleUtc.AddSeconds(3) `
        -ScheduleUtc $scheduleUtc `
        -PrecheckUtc $precheckUtc
    Assert-True (-not $caseNoEvidence.WasAwake -and $caseNoEvidence.Evidence -eq 'missing_awake_marker_fallback_asleep') 'missing evidence should fail safely toward restoring sleep'

    $dummy = [pscustomobject]@{
        Pid          = [int]$PID
        Name         = [string](Get-Process -Id $PID).ProcessName
        StartTimeUtc = (Get-Process -Id $PID).StartTime.ToUniversalTime()
    }
    $current = Get-Process -Id $PID
    Assert-True (Test-SameProcess -Tracked $dummy -Current $current) 'process identity test should match itself'
    $dummy.StartTimeUtc = $dummy.StartTimeUtc.AddMinutes(-1)
    Assert-True (-not (Test-SameProcess -Tracked $dummy -Current $current)) 'process identity test should reject a different start time'

    Write-Host 'All self-tests passed.'
}

function Invoke-Probe {
    $now = Get-Date
    Write-Host ('Local time: ' + $now.ToString('yyyy-MM-dd HH:mm:ss zzz'))
    Write-Host 'Schedule:   Monday-Friday, excluding fixed rest days; rolling schedule auto-extends.'

    $openAt = ConvertTo-DateTimeLocal -Date $now.ToString('yyyy-MM-dd') -Time $script:Config.openTime
    $initial = Get-InitialPowerState -ScheduleLocal $openAt
    Write-Host ('Would classify the initial state as: ' + $(if ($initial.WasAwake) { 'AWAKE (do not sleep at close)' } else { 'ASLEEP (restore sleep at close)' }))
    Write-Host ('Evidence: ' + $initial.Evidence)
    Write-Host ('Last-input idle: ' + [Math]::Round(([double]$initial.IdleMs / 1000), 1) + ' seconds')

    $marker = Get-AwakeMarker
    if ($null -eq $marker) {
        Write-Host '14:59 marker: none'
    } else {
        Write-Host ('14:59 marker: ' + $marker.Utc.ToString('o'))
    }

    Write-Host 'Recent Kernel-Power events (42=sleep, 107=resume):'
    $events = @(Get-KernelPowerEvents -LookbackHours 6)
    if ($events.Count -eq 0) {
        Write-Host '  none readable'
    } else {
        foreach ($event in ($events | Select-Object -Last 8)) {
            Write-Host ('  ' + $event.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + '  id=' + $event.Id)
        }
    }

    Write-Host 'Recent resume records:'
    $resumes = @(Get-PowerTroubleshooterResumes -LookbackMinutes 15)
    if ($resumes.Count -eq 0) {
        Write-Host '  none readable in the last 15 minutes'
    } else {
        foreach ($resume in ($resumes | Select-Object -Last 5)) {
            Write-Host ('  wake=' + $resume.WakeTimeUtc.ToString('o') + '  sleep=' + $(if ($null -eq $resume.SleepTimeUtc) { 'unknown' } else { $resume.SleepTimeUtc.ToString('o') }))
        }
    }
}

function Invoke-Main {
    $script:Config = Get-RepoConfig

    switch ($Action) {
        'Precheck' { Invoke-Precheck }
        'Run'      { Invoke-Run }
        'Maintain' { Invoke-Maintain }
        'Install'  { Invoke-Install }
        'Uninstall' { Invoke-Uninstall }
        'Status'   { Invoke-Status }
        'DryRun'   { Invoke-DryRun }
        'Probe'    { Invoke-Probe }
        'EnableWake' { Invoke-EnableWake }
        'DisableIdleLock' { Invoke-DisableIdleLock }
        'SleepActions' { Invoke-SleepActions }
        'SelfTest' { Invoke-SelfTest }
    }
}

try {
    Invoke-Main
    exit 0
}
catch {
    $message = $_.Exception.Message
    Write-Log -Level 'ERROR' -Event ('action_failed:' + $Action) -Data @{
        message = $message
        command = [string]$_.InvocationInfo.MyCommand
        line    = [string]$_.InvocationInfo.ScriptLineNumber
    }
    [Console]::Error.WriteLine('RepoAuto failed: ' + $message)
    exit 1
}
