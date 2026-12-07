# Taskbar Tiles bundled kind "claude-usage": your Claude plan's 5-hour and weekly usage limits, from the usage endpoint
# Claude Code's /usage reads, signed in with Claude Code's login. Hooks (tile.json): interval, flyout, action:open,
# action:reload, action:signin.
# See docs/script-connectors.md.
# Replaced on every install: copy this folder under a new name before changing it.
# Settings: "credentials" (path to Claude Code's .credentials.json; default: %CLAUDE_CONFIG_DIR% or %USERPROFILE%\.claude).
# The token is only sent to api.anthropic.com and never written anywhere; Claude Code renews it.
# For tests: TILE_CLAUDE_USAGE_RESPONSE names a file read instead of calling the endpoint.
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$settings = if ($env:TILE_SETTINGS_JSON) { $env:TILE_SETTINGS_JSON | ConvertFrom-Json } else { $null }
$dot = [char]0x00B7 # middle dot; the file stays ASCII for Windows PowerShell 5.1

if ($env:TILE_HOOK -eq 'action' -and $env:TILE_ACTION -eq 'open') {
    Start-Process 'https://claude.ai/settings/usage'
    exit 0
}
# The popup's Refresh: read fresh numbers now, as interval does, and print the tile; the popup stays open and redraws.
if ($env:TILE_HOOK -eq 'action' -and $env:TILE_ACTION -eq 'reload') { $env:TILE_HOOK = 'interval' }

# The last answer, so the popup does not call the endpoint again and a failed call can still show recent numbers.
$cache = Join-Path ([IO.Path]::GetTempPath()) "TaskbarTiles-claude-usage-$env:TILE_ID.json"

# PowerShell 7 turns ISO dates into DateTime while parsing JSON; 5.1 keeps the string.
function ConvertTo-Offset($value) {
    if ($null -eq $value -or $value -eq '') { return $null }
    if ($value -is [datetime]) { return [DateTimeOffset]$value }
    return [DateTimeOffset]::Parse([string]$value, [Globalization.CultureInfo]::InvariantCulture)
}

function Read-Cache {
    if ($env:TILE_CLAUDE_USAGE_RESPONSE) { return $null } # tests never touch the real cache
    if (-not (Test-Path $cache)) { return $null }
    try { return Get-Content $cache -Raw | ConvertFrom-Json } catch { return $null }
}

function Find-Credentials {
    if ($settings -and $settings.credentials) { return [string]$settings.credentials }
    $dir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }
    return Join-Path $dir '.credentials.json'
}

# Claude Code's login token; null when Claude Code is signed out (no file, or no token in it).
function Get-Token {
    $path = Find-Credentials
    if (-not (Test-Path $path)) { return $null }
    return (Get-Content $path -Raw | ConvertFrom-Json).claudeAiOauth.accessToken
}

# Claude Code's command line, also when its folder is not on PATH; null when it is not installed.
function Find-Claude {
    $command = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    $path = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
    if (Test-Path $path) { return $path }
    return $null
}

# claude.png next to this script as base64 PNG, with a status dot in the bottom-right corner when $dotColor (#RRGGBB)
# is given. Null when the file is missing: the tile then keeps its glyph icon.
function Get-LogoImage([string]$dotColor) {
    $path = Join-Path $PSScriptRoot 'claude.png'
    if (-not (Test-Path $path)) { return $null }
    if (-not $dotColor) { return [Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) }
    Add-Type -AssemblyName System.Drawing
    $logo = [System.Drawing.Image]::FromFile($path)
    try {
        $size = $logo.Width
        $bitmap = New-Object System.Drawing.Bitmap $size, $size
        $g = [System.Drawing.Graphics]::FromImage($bitmap)
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.DrawImage($logo, 0, 0, $size, $size)
        $d = [int]($size * 0.42); $x = $size - $d; $ring = [Math]::Max(2, [int]($size / 16))
        $g.FillEllipse([System.Drawing.Brushes]::Black, $x - $ring, $x - $ring, $d + $ring, $d + $ring) # dark ring keeps the dot apart from the logo
        $brush = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml($dotColor))
        $g.FillEllipse($brush, $x, $x, $d - $ring, $d - $ring)
        $g.Dispose(); $brush.Dispose()
        $stream = New-Object System.IO.MemoryStream
        $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
        $bitmap.Dispose()
        return [Convert]::ToBase64String($stream.ToArray())
    } finally { $logo.Dispose() }
}

# The signed-out popup's button: runs Claude Code's own sign-in in a window the user can see and answer.
if ($env:TILE_HOOK -eq 'action' -and $env:TILE_ACTION -eq 'signin') {
    $claude = Find-Claude
    if (-not $claude) { Start-Process 'https://code.claude.com/docs/en/setup'; exit 0 }
    $command = "Write-Host 'Sign in to Claude Code for the Taskbar Tiles Claude usage tile:'; & '$($claude.Replace("'", "''"))' auth login"
    # The login must land in the file the "credentials" setting names.
    if ($settings -and $settings.credentials) { $env:CLAUDE_CONFIG_DIR = Split-Path ([string]$settings.credentials) }
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    Start-Process powershell.exe -ArgumentList '-NoProfile', '-NoExit', '-EncodedCommand', $encoded
    exit 0
}

# Signed out is a normal state, not an error: the tile and its popup offer to sign in.
$token = if ($env:TILE_CLAUDE_USAGE_RESPONSE) { 'test' } else { Get-Token }
if (-not $token) {
    if ($env:TILE_HOOK -eq 'flyout') {
        $installed = Find-Claude
        $state = @{
            title    = 'Claude usage'
            subtitle = 'Claude Code is not signed in'
            tint     = '#D97757'
            rows     = @(if ($installed) { 'Sign in opens a window that runs claude auth login.' } else { 'This tile uses the sign-in of Claude Code, which is not installed.' })
            actions  = @(@{ id = 'reload'; label = 'Refresh now' }, @{ id = 'signin'; label = $(if ($installed) { 'Sign in' } else { 'Get Claude Code' }); primary = $true })
        }
    } else {
        $state = @{ title = 'Claude usage'; subtitle = 'Click to sign in'; tooltip = 'Claude Code is not signed in'; icon = @{ glyph = 'clock'; color = 'neutral' } }
    }
    $image = Get-LogoImage ''
    if ($image) { $state.image = $image }
    $state | ConvertTo-Json -Depth 5 -Compress
    exit 0
}

# The endpoint's JSON as text; throws with a message for the tile.
function Get-Usage {
    if ($env:TILE_CLAUDE_USAGE_RESPONSE) { return Get-Content $env:TILE_CLAUDE_USAGE_RESPONSE -Raw }
    try {
        $response = Invoke-WebRequest -UseBasicParsing -TimeoutSec 8 -Uri 'https://api.anthropic.com/api/oauth/usage' `
            -Headers @{ Authorization = "Bearer $token"; 'anthropic-beta' = 'oauth-2025-04-20' }
        return $response.Content
    } catch {
        $status = $null
        if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
        if ($status -eq 401) { throw 'Claude login expired. Start Claude Code once to renew it.' }
        if ($status) { throw "The usage endpoint answered $status." }
        throw "The usage endpoint could not be reached: $($_.Exception.Message)"
    }
}

# Fresh numbers for interval; the popup takes the cache while it is under 2 minutes old.
$cached = Read-Cache
$fetchedAt = $null; $stale = $null
if ($env:TILE_HOOK -eq 'flyout' -and $cached -and ([DateTimeOffset]::UtcNow - (ConvertTo-Offset $cached.fetched_at)).TotalMinutes -lt 2) {
    $json = $cached.json; $fetchedAt = ConvertTo-Offset $cached.fetched_at
} else {
    try {
        $json = Get-Usage
        $fetchedAt = [DateTimeOffset]::UtcNow
        if (-not $env:TILE_CLAUDE_USAGE_RESPONSE) { try { @{ fetched_at = $fetchedAt.ToString('o'); json = $json } | ConvertTo-Json -Compress | Set-Content $cache -Encoding UTF8 } catch { } }
    } catch {
        # Numbers under an hour old beat the error look; the tooltip says why they are not newer.
        $age = if ($cached) { [DateTimeOffset]::UtcNow - (ConvertTo-Offset $cached.fetched_at) } else { $null }
        if (-not $age -or $age.TotalMinutes -ge 60) { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }
        $json = $cached.json; $fetchedAt = ConvertTo-Offset $cached.fetched_at; $stale = $_.Exception.Message
    }
}
try { $usage = $json | ConvertFrom-Json } catch { [Console]::Error.WriteLine("The usage endpoint answered something that is not JSON: $json"); exit 1 }
if (-not $usage.five_hour -and -not $usage.seven_day) {
    [Console]::Error.WriteLine('No usage limits in the answer: limits are shown for Claude Pro and Max plans.'); exit 1
}

function ConvertTo-Local($value) { $o = ConvertTo-Offset $value; if ($o) { $o.ToLocalTime() } else { $null } }
function Get-Percent($window) { if ($window) { [int][Math]::Round([double]$window.utilization) } else { $null } }
# Today: 18:20. Later: Sun 07:00 (or Sun when $dayOnly).
function Format-Reset($when, [switch]$dayOnly) {
    if (-not $when) { return '' }
    if ($when.Date -eq [DateTime]::Today) { return $when.ToString('HH:mm') }
    if ($dayOnly) { return $when.ToString('ddd') }
    return $when.ToString('ddd HH:mm')
}
function Get-Color($percent) { if ($percent -ge 95) { 'bad' } elseif ($percent -ge 80) { 'warn' } else { 'ok' } }

# How much of a limit an even pace would have used by now, in percent: the 5-hour window evenly from its start to its
# reset, the week one seventh per day begun. Null without a reset time.
function Get-Expected5h($reset) {
    if (-not $reset) { return $null }
    $elapsed = 5 - ($reset - [DateTimeOffset]::Now).TotalHours
    return [int][Math]::Round([Math]::Min(100, [Math]::Max(0, $elapsed / 5 * 100)))
}
function Get-ExpectedWeek($reset) {
    if (-not $reset) { return $null }
    $days = [Math]::Ceiling(([DateTimeOffset]::Now - $reset.AddDays(-7)).TotalDays)
    return [int][Math]::Round(100.0 / 7 * [Math]::Min(7, [Math]::Max(1, $days)))
}
# Where a limit ends up at its reset if use goes on at the rate so far: @{ Percent; RunsOut } with RunsOut the time it
# reaches 100% when that comes before the reset. Null early in the window (under a tenth of it gone), where a single
# burst would project far past 100%, and without a reset time.
function Get-Forecast($percent, $reset, [double]$hours) {
    if ($null -eq $percent -or -not $reset) { return $null }
    $now = [DateTimeOffset]::Now
    $elapsed = $hours - ($reset - $now).TotalHours
    if ($elapsed -lt $hours / 10) { return $null }
    $elapsed = [Math]::Min($hours, $elapsed)
    $projected = $percent * $hours / $elapsed
    $runsOut = $null
    if ($percent -ge 100) { $runsOut = $now }
    elseif ($projected -gt 100 -and $percent -gt 0) { $runsOut = $now.AddHours((100 - $percent) * $elapsed / $percent) }
    return @{ Percent = [int][Math]::Round($projected); RunsOut = $runsOut }
}
# "runs out 15:05" or "65% at reset".
function Format-Forecast($forecast) {
    if ($forecast.RunsOut) { return "runs out $(Format-Reset $forecast.RunsOut.LocalDateTime)" }
    return "$($forecast.Percent)% at reset"
}
# "42%/50%": used, then expected by now.
function Format-Pace($percent, $expected) { if ($null -ne $expected) { "$percent%/$expected%" } else { "$percent%" } }

$hour = Get-Percent $usage.five_hour; $hourReset = ConvertTo-Local $usage.five_hour.resets_at
$week = Get-Percent $usage.seven_day; $weekReset = ConvertTo-Local $usage.seven_day.resets_at
$hourPace = Get-Expected5h $hourReset; $weekPace = Get-ExpectedWeek $weekReset
$hourForecast = Get-Forecast $hour $hourReset 5; $weekForecast = Get-Forecast $week $weekReset (7 * 24)
$updated = "Updated $($fetchedAt.ToLocalTime().ToString('HH:mm'))"
if ($stale) { $updated += " ($stale)" }

if ($env:TILE_HOOK -eq 'flyout') {
    $rows = @()
    if ($null -ne $hour) { $rows += @{ text = '5 hours'; value = "$(Format-Pace $hour $hourPace) $dot resets $(Format-Reset $hourReset)"; icon = @{ glyph = 'info'; color = (Get-Color $hour) } } }
    if ($hourForecast) { $rows += @{ text = 'At this rate'; value = (Format-Forecast $hourForecast) } }
    if ($null -ne $week) { $rows += @{ text = 'Week'; value = "$(Format-Pace $week $weekPace) $dot resets $(Format-Reset $weekReset)"; icon = @{ glyph = 'info'; color = (Get-Color $week) } } }
    if ($weekForecast) { $rows += @{ text = 'At this rate'; value = (Format-Forecast $weekForecast) } }
    # Weekly limits of one model (e.g. Opus), when the plan has them.
    foreach ($limit in @($usage.limits | Where-Object { $_.kind -eq 'weekly_scoped' -and $_.scope.model.display_name })) {
        $p = [int]$limit.percent
        $rows += @{ text = "Week, $($limit.scope.model.display_name)"; value = "$p%"; icon = @{ glyph = 'info'; color = (Get-Color $p) } }
    }
    $popup = @{
        title    = 'Claude usage'
        subtitle = $updated
        tint     = '#D97757' # Claude's clay
        rows     = $rows
        stayOpen = $true # Refresh redraws in place
        actions  = @(@{ id = 'reload'; label = 'Refresh now' }, @{ id = 'open'; label = 'Open usage page'; primary = $true })
    }
    $image = Get-LogoImage ''
    if ($image) { $popup.image = $image }
    $popup | ConvertTo-Json -Depth 5 -Compress
    exit 0
}

# interval prints the tile.
$state = @{}
if ($null -ne $hour) {
    $state.title = "5h $(Format-Pace $hour $hourPace) $dot resets $(Format-Reset $hourReset)"
    $state.progress = [Math]::Min(1.0, [Math]::Max(0.0, $hour / 100.0))
    if ($null -ne $hourPace) { $state.progressMark = $hourPace / 100.0 }
    if ($hourForecast) { $state.progressForecast = [Math]::Min(1.0, $hourForecast.Percent / 100.0) }
    $state.icon = @{ glyph = 'clock'; color = (Get-Color $hour) }
} else {
    $state.title = '5h: no limit'
    $state.icon = @{ glyph = 'clock'; color = 'neutral' }
    # No 5-hour limit on this plan: the bar shows the week instead.
    if ($null -ne $week) {
        $state.progress = [Math]::Min(1.0, [Math]::Max(0.0, $week / 100.0))
        if ($null -ne $weekPace) { $state.progressMark = $weekPace / 100.0 }
        if ($weekForecast) { $state.progressForecast = [Math]::Min(1.0, $weekForecast.Percent / 100.0) }
        $state.icon.color = Get-Color $week
    }
}
if ($null -ne $week) {
    $state.subtitle = "Week $(Format-Pace $week $weekPace) $dot resets $(Format-Reset $weekReset -dayOnly)"
    if ((Get-Color $week) -ne 'ok' -and $state.icon.color -eq 'ok') { $state.icon.color = Get-Color $week }
}
# The Claude logo replaces the clock, with an orange or red dot once a limit nears.
$dotColor = switch ($state.icon.color) { 'warn' { '#F2A33A' } 'bad' { '#E5484D' } default { '' } }
$image = Get-LogoImage $dotColor
if ($image) { $state.image = $image }
$tip = @()
function Format-PaceTip($expected) { if ($null -ne $expected) { " ($expected% at an even pace)" } else { '' } }
if ($null -ne $hour) { $tip += "5 hours: $hour% used$(Format-PaceTip $hourPace), resets $(Format-Reset $hourReset)" }
if ($null -ne $week) { $tip += "Week: $week% used$(Format-PaceTip $weekPace), resets $(Format-Reset $weekReset)" }
$tip += $updated
$state.tooltip = $tip -join "`n"
$state | ConvertTo-Json -Depth 5 -Compress
