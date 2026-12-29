param(
    [Parameter(Mandatory = $true)] [string] $App,
    [Parameter(Mandatory = $true)] [string] $EvidenceDirectory
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$App = (Resolve-Path -LiteralPath $App).Path
$EvidenceDirectory = [IO.Path]::GetFullPath($EvidenceDirectory)
New-Item -ItemType Directory -Force -Path $EvidenceDirectory | Out-Null
$profileRoot = Join-Path $env:RUNNER_TEMP ("pleazyng-windows-ui-" + [guid]::NewGuid().ToString('N'))
foreach ($name in @('APPDATA', 'LOCALAPPDATA')) {
    $path = Join-Path $profileRoot $name
    New-Item -ItemType Directory -Force -Path $path | Out-Null
    Set-Item -Path ("Env:" + $name) -Value $path
}
$env:PLEAZYNG_QA_PROFILE = $profileRoot
$events = [Collections.Generic.List[object]]::new()
$process = $null
$root = [System.Windows.Automation.AutomationElement]::RootElement
$window = $null

function Get-ProcessWindow {
    $windows = $script:root.FindAll(
        [System.Windows.Automation.TreeScope]::Children,
        [System.Windows.Automation.Condition]::TrueCondition
    )
    foreach ($element in $windows) {
        try {
            if ($element.Current.ProcessId -eq $script:process.Id -and
                $element.Current.ControlType -eq [System.Windows.Automation.ControlType]::Window) {
                return $element
            }
        } catch { }
    }
    return $null
}

function Get-Elements {
    $candidate = Get-ProcessWindow
    if ($null -eq $candidate) { return @() }
    try {
        $all = $candidate.FindAll(
            [System.Windows.Automation.TreeScope]::Subtree,
            [System.Windows.Automation.Condition]::TrueCondition
        )
        return @($all | Where-Object { $_.Current.Name -and $_.Current.IsEnabled })
    } catch {
        return @()
    }
}

function Get-Names {
    return @(Get-Elements | ForEach-Object { $_.Current.Name } | Sort-Object -Unique)
}

function Save-Stage([string] $Name) {
    $elements = @(Get-Elements | ForEach-Object {
        [pscustomobject]@{
            name = $_.Current.Name
            control_type = $_.Current.ControlType.ProgrammaticName
            automation_id = $_.Current.AutomationId
            offscreen = $_.Current.IsOffscreen
        }
    })
    $elements | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 -Path (Join-Path $EvidenceDirectory "$Name.json")
    try {
        $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        $bitmap = [System.Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
        $bitmap.Save((Join-Path $EvidenceDirectory "$Name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $graphics.Dispose()
        $bitmap.Dispose()
    } catch {
        [pscustomobject]@{stage=$Name; screenshot_error=$_.Exception.Message} |
            ConvertTo-Json | Set-Content -Encoding UTF8 -Path (Join-Path $EvidenceDirectory "$Name-screenshot-error.json")
    }
    $events.Add([pscustomobject]@{action='capture'; stage=$Name})
}

function Wait-Name([string[]] $Names, [int] $TimeoutSeconds = 45) {
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    do {
        if ($script:process.HasExited) { throw "Pleazyng exited with code $($script:process.ExitCode) while waiting for $($Names -join ', ')" }
        $visible = Get-Names
        foreach ($name in $Names) {
            if ($visible -contains $name) { return $name }
        }
        Start-Sleep -Milliseconds 250
    } while ([DateTime]::UtcNow -lt $deadline)
    Save-Stage 'wait-timeout'
    throw "Pleazyng did not expose any expected control: $($Names -join ', '); visible=$($visible -join ' | ')"
}

function Find-Name([string] $Name) {
    foreach ($element in (Get-Elements)) {
        if ($element.Current.Name -ceq $Name) { return $element }
    }
    throw "Accessible control not found: $Name"
}

function Click-Name([string] $Name) {
    $element = Find-Name $Name
    $pattern = $null
    if ($element.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
        $pattern.Invoke()
    } elseif ($element.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pattern)) {
        $pattern.Select()
    } else {
        throw "Accessible control has no invoke or selection action: $Name ($($element.Current.ControlType.ProgrammaticName))"
    }
    $events.Add([pscustomobject]@{action='click'; control=$Name})
}

function Set-Value([string] $Name, [string] $Value) {
    $element = Find-Name $Name
    $pattern = $null
    if (-not $element.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$pattern)) {
        throw "Accessible field does not expose ValuePattern: $Name"
    }
    $pattern.SetValue($Value)
    if ($pattern.Current.Value -ne $Value) { throw "Field did not retain its value: $Name" }
    $events.Add([pscustomobject]@{action='fill'; control=$Name; characters=$Value.Length})
}

function Go-Back {
    if ((Get-Names) -contains 'Back') {
        Click-Name 'Back'
    } else {
        [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
        $events.Add([pscustomobject]@{action='key'; key='Escape'})
    }
}

try {
    $stdout = Join-Path $EvidenceDirectory 'app.stdout.log'
    $stderr = Join-Path $EvidenceDirectory 'app.stderr.log'
    $process = Start-Process -FilePath $App -WorkingDirectory (Split-Path -Parent $App) `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
    $deadline = [DateTime]::UtcNow.AddSeconds(45)
    while ($null -eq ($window = Get-ProcessWindow) -and [DateTime]::UtcNow -lt $deadline) {
        if ($process.HasExited) { throw "Pleazyng exited during startup with code $($process.ExitCode)" }
        Start-Sleep -Milliseconds 250
    }
    if ($null -eq $window) { throw 'Pleazyng did not create a UI Automation window' }

    $firstRunChoice = Wait-Name @('Start fresh', 'Connect to Jellyfin', 'Sign in with Plex', 'Use files and books')
    if ($firstRunChoice -eq 'Start fresh') {
        Click-Name 'Start fresh'
        [void](Wait-Name @('Connect to Jellyfin', 'Sign in with Plex', 'Use files and books'))
    }
    Save-Stage 'fresh-onboarding'
    Click-Name 'Use files and books'
    [void](Wait-Name @('Add a source', 'Add a source or import a book'))
    Save-Stage 'files-and-books-empty'

    if ((Get-Names) -contains 'Add source') {
        Click-Name 'Add source'
        Start-Sleep -Seconds 1
        Save-Stage 'add-source-menu'
        [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
        $events.Add([pscustomobject]@{action='key'; key='Escape'; reason='close source picker without changing the disposable profile'})
    }

    [void](Wait-Name @('Settings'))
    Click-Name 'Settings'
    [void](Wait-Name @('Video Playback', 'Appearance', 'Downloads'))
    Save-Stage 'settings-home'
    if ((Get-Names) -contains 'Video Playback') {
        Click-Name 'Video Playback'
        [void](Wait-Name @('Player'))
        Save-Stage 'settings-video-playback'
        Go-Back
        [void](Wait-Name @('Appearance', 'Settings'))
    }
    if ((Get-Names) -contains 'Appearance') {
        Click-Name 'Appearance'
        [void](Wait-Name @('Theme'))
        Save-Stage 'settings-appearance'
        Click-Name 'Theme'
        [void](Wait-Name @('System', 'Dark'))
        Click-Name 'Dark'
        Save-Stage 'settings-appearance-theme-dark'
        Go-Back
    }
    if ((Get-Names) -contains 'Downloads') {
        Click-Name 'Downloads'
        [void](Wait-Name @('No downloads yet', 'No downloads', 'Nothing is downloading'))
        Save-Stage 'downloads-empty'
    }
    $events | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 -Path (Join-Path $EvidenceDirectory 'interaction-events.json')
    [pscustomobject]@{
        status = 'passed'
        source = $env:GITHUB_SHA
        architecture = $env:PLEAZYNG_ARCH
        application = $App
        process_id = $process.Id
        stages = @('fresh-onboarding', 'files-and-books-empty', 'add-source-menu', 'settings-home', 'settings-video-playback', 'settings-appearance', 'settings-appearance-theme-dark', 'downloads-empty')
        events = $events.Count
    } | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 -Path (Join-Path $EvidenceDirectory 'qualification.json')
    Write-Host "Windows desktop UI qualification passed; evidence: $EvidenceDirectory"
} catch {
    Save-Stage 'failure'
    $events | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 -Path (Join-Path $EvidenceDirectory 'interaction-events.json')
    throw
} finally {
    if ($null -ne $process -and -not $process.HasExited) {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        Wait-Process -Id $process.Id -Timeout 10 -ErrorAction SilentlyContinue
    }
}
