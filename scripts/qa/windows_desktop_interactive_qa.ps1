$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$evidenceRoot = $env:PLEAZYNG_QA_EVIDENCE
$profileRoot = $env:PLEAZYNG_QA_PROFILE
$architecture = $env:PLEAZYNG_ARCH
if ([string]::IsNullOrWhiteSpace($evidenceRoot) -or [string]::IsNullOrWhiteSpace($profileRoot)) {
  throw 'PLEAZYNG_QA_EVIDENCE and PLEAZYNG_QA_PROFILE must identify isolated task paths.'
}

New-Item -ItemType Directory -Force -Path $evidenceRoot, $profileRoot | Out-Null
$env:APPDATA = Join-Path $profileRoot 'Roaming'
$env:LOCALAPPDATA = Join-Path $profileRoot 'Local'
New-Item -ItemType Directory -Force -Path $env:APPDATA, $env:LOCALAPPDATA | Out-Null

$app = Join-Path (Get-Location) "build/windows/$architecture/runner/Debug/pleazyng.exe"
if (-not (Test-Path -LiteralPath $app -PathType Leaf)) { throw "Windows app is missing: $app" }

$events = [System.Collections.Generic.List[object]]::new()
$status = 'running'
$process = $null
$root = [System.Windows.Automation.AutomationElement]::RootElement
$window = $null

function Save-Events {
  $receipt = [ordered]@{
    source = $env:GITHUB_SHA
    architecture = $env:PLEAZYNG_ARCH
    status = $script:status
    events = @($script:events)
  }
  $path = Join-Path $script:evidenceRoot 'interaction-events.json'
  $receipt | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $path -Encoding utf8
}

function Add-Event([string]$action, [string]$control) {
  $script:events.Add([ordered]@{ action = $action; control = $control })
  Save-Events
}

function Find-AppWindow {
  $condition = [System.Windows.Automation.PropertyCondition]::new(
    [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
    [System.Windows.Automation.ControlType]::Window
  )
  foreach ($candidate in $script:root.FindAll([System.Windows.Automation.TreeScope]::Children, $condition)) {
    try {
      if ($candidate.Current.ProcessId -eq $script:process.Id) { return $candidate }
    } catch [System.Windows.Automation.ElementNotAvailableException] {
      continue
    }
  }
  return $null
}

function Find-NamedElement([string]$name) {
  if ($null -eq $script:window) { return $null }
  $condition = [System.Windows.Automation.PropertyCondition]::new(
    [System.Windows.Automation.AutomationElement]::NameProperty,
    $name
  )
  try {
    return $script:window.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
  } catch [System.Windows.Automation.ElementNotAvailableException] {
    return $null
  }
}

function Wait-ForWindow([int]$seconds = 30) {
  $deadline = [DateTime]::UtcNow.AddSeconds($seconds)
  while ([DateTime]::UtcNow -lt $deadline) {
    $script:window = Find-AppWindow
    if ($null -ne $script:window) { return }
    $script:process.Refresh()
    if ($script:process.HasExited) { throw "Pleazyng exited during startup with code $($script:process.ExitCode)." }
    Start-Sleep -Milliseconds 250
  }
  throw "Pleazyng did not expose a Windows UI Automation window within $seconds seconds."
}

function Wait-ForName([string[]]$names, [int]$seconds = 30) {
  $deadline = [DateTime]::UtcNow.AddSeconds($seconds)
  while ([DateTime]::UtcNow -lt $deadline) {
    foreach ($name in $names) {
      $element = Find-NamedElement $name
      if ($null -ne $element) { return $name }
    }
    Start-Sleep -Milliseconds 250
  }
  Save-UiaSnapshot 'timeout'
  throw "Pleazyng did not expose any expected control: $($names -join ', ')."
}

function Invoke-NamedControl([string]$name, [int]$seconds = 30) {
  $null = Wait-ForName @($name) $seconds
  $element = Find-NamedElement $name
  try {
    $invoke = $element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
    $invoke.Invoke()
  } catch {
    throw "Windows UI Automation could not invoke '$name': $($_.Exception.Message)"
  }
  Add-Event 'invoke' $name
  Start-Sleep -Milliseconds 450
}

function Save-UiaSnapshot([string]$stage) {
  if ($null -eq $script:window) { return }
  $items = [System.Collections.Generic.List[object]]::new()
  try {
    $condition = [System.Windows.Automation.Condition]::TrueCondition
    foreach ($element in $script:window.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)) {
      if ($items.Count -ge 2000) { break }
      try {
        $items.Add([ordered]@{
          name = $element.Current.Name
          control_type = $element.Current.ControlType.ProgrammaticName
          automation_id = $element.Current.AutomationId
          enabled = $element.Current.IsEnabled
          offscreen = $element.Current.IsOffscreen
        })
      } catch [System.Windows.Automation.ElementNotAvailableException] {
        continue
      }
    }
    $path = Join-Path $script:evidenceRoot "$stage-uia.json"
    @($items) | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding utf8
  } catch {
    $_.Exception.Message | Set-Content -LiteralPath (Join-Path $script:evidenceRoot "$stage-uia-error.txt") -Encoding utf8
  }
}

function Save-Screenshot([string]$stage) {
  $bitmap = $null
  $graphics = $null
  try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bitmap = [System.Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $bitmap.Save((Join-Path $script:evidenceRoot "$stage.png"), [System.Drawing.Imaging.ImageFormat]::Png)
  } catch {
    $_.Exception.Message | Set-Content -LiteralPath (Join-Path $script:evidenceRoot "$stage-screenshot-error.txt") -Encoding utf8
  } finally {
    if ($null -ne $graphics) { $graphics.Dispose() }
    if ($null -ne $bitmap) { $bitmap.Dispose() }
  }
  Save-UiaSnapshot $stage
}

function Go-Back {
  if ($null -ne (Find-NamedElement 'Back')) {
    Invoke-NamedControl 'Back'
    return
  }
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
  Add-Event 'key' 'Escape'
  Start-Sleep -Milliseconds 450
}

try {
  $process = Start-Process -FilePath $app -WorkingDirectory (Split-Path -Parent $app) -PassThru `
    -RedirectStandardOutput (Join-Path $evidenceRoot 'startup-stdout.log') `
    -RedirectStandardError (Join-Path $evidenceRoot 'startup-stderr.log')
  Wait-ForWindow

  $firstRun = @('Import an existing media library?', 'Start fresh', 'Use files and books')
  $visibleFirstRun = Wait-ForName $firstRun
  Save-Screenshot 'first-run'
  if ($visibleFirstRun -eq 'Import an existing media library?') {
    Invoke-NamedControl 'Start fresh'
  }

  Invoke-NamedControl 'Use files and books'
  $null = Wait-ForName @('Add source', 'Add a source or import a book')
  Save-Screenshot 'local-library'
  if ($null -ne (Find-NamedElement 'Add source')) {
    Invoke-NamedControl 'Add source'
    $null = Wait-ForName @('Source')
    Save-Screenshot 'add-source-form'
    Go-Back
    Add-Event 'dismiss' 'Add source form'
  }

  Invoke-NamedControl 'Settings'
  $null = Wait-ForName @('Appearance', 'Video Playback')
  Save-Screenshot 'settings'
  Invoke-NamedControl 'Video Playback'
  $null = Wait-ForName @('Player')
  Save-Screenshot 'settings-video-playback'
  Go-Back

  Invoke-NamedControl 'Appearance'
  Invoke-NamedControl 'Theme'
  $null = Wait-ForName @('Dark')
  Invoke-NamedControl 'Dark'
  Save-Screenshot 'settings-appearance-dark'
  Go-Back
  Go-Back

  Invoke-NamedControl 'Downloads'
  $emptyState = Wait-ForName @('No downloads yet', 'No downloads', 'Nothing is downloading')
  Add-Event 'assert-visible' $emptyState
  Save-Screenshot 'downloads-empty'
  $status = 'passed'
  Save-Events
} catch {
  $status = 'failed'
  Save-Events
  if ($null -ne $window) { Save-Screenshot 'failure' }
  throw
} finally {
  if ($null -ne $process) {
    $process.Refresh()
    if (-not $process.HasExited) {
      Stop-Process -Id $process.Id -Force
      $process.WaitForExit(5000) | Out-Null
    }
  }
}
