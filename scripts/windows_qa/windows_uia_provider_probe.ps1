$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$evidence = $env:PLEAZYNG_UIA_EVIDENCE
$app = $env:PLEAZYNG_UIA_PROBE_APP
if ([string]::IsNullOrWhiteSpace($evidence) -or [string]::IsNullOrWhiteSpace($app)) {
  throw 'PLEAZYNG_UIA_EVIDENCE and PLEAZYNG_UIA_PROBE_APP are required.'
}
if (-not (Test-Path -LiteralPath $app -PathType Leaf)) { throw "Probe app is missing: $app" }
New-Item -ItemType Directory -Force -Path $evidence | Out-Null

$root = [System.Windows.Automation.AutomationElement]::RootElement
$process = $null
$status = 'failed'
$failure = $null
$events = [System.Collections.Generic.List[object]]::new()

function Get-AppWindow {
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

function Find-NamedControl([string]$name) {
  $window = Get-AppWindow
  if ($null -eq $window) { return $null }
  $condition = [System.Windows.Automation.PropertyCondition]::new(
    [System.Windows.Automation.AutomationElement]::NameProperty,
    $name
  )
  try {
    return $window.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
  } catch [System.Windows.Automation.ElementNotAvailableException] {
    return $null
  }
}

function Wait-NamedControl([string]$name, [int]$seconds = 30) {
  $deadline = [DateTime]::UtcNow.AddSeconds($seconds)
  while ([DateTime]::UtcNow -lt $deadline) {
    if ($null -ne (Find-NamedControl $name)) { return }
    if ($script:process.HasExited) { throw "Probe app exited with code $($script:process.ExitCode)." }
    Start-Sleep -Milliseconds 250
  }
  throw "Stock Flutter UI Automation did not expose '$name'."
}

function Save-Snapshot([string]$path) {
  $items = [System.Collections.Generic.List[object]]::new()
  $window = Get-AppWindow
  if ($null -ne $window) {
    try {
      foreach ($element in $window.FindAll(
        [System.Windows.Automation.TreeScope]::Descendants,
        [System.Windows.Automation.Condition]::TrueCondition
      )) {
        if ($items.Count -ge 1000) { break }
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
    } catch {
      $items.Add([ordered]@{ error = $_.Exception.Message })
    }
  }
  ConvertTo-Json -InputObject @($items) -Depth 6 | Set-Content -LiteralPath $path -Encoding utf8
}

function Save-Screenshot([string]$path) {
  $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bitmap = [System.Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
  $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
  try {
    $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $bitmap.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  } finally {
    $graphics.Dispose()
    $bitmap.Dispose()
  }
}

try {
  $process = Start-Process -FilePath $app -WorkingDirectory (Split-Path -Parent $app) -PassThru
  Wait-NamedControl 'Probe button'
  Save-Snapshot (Join-Path $evidence 'before-uia.json')
  Save-Screenshot (Join-Path $evidence 'before.png')

  $button = Find-NamedControl 'Probe button'
  if ($button.Current.ControlType -ne [System.Windows.Automation.ControlType]::Button) {
    throw "Probe button has unexpected UIA type $($button.Current.ControlType.ProgrammaticName)."
  }
  $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  $events.Add([ordered]@{ action = 'invoke'; control = 'Probe button' })
  Wait-NamedControl 'Probe clicked'
  Save-Snapshot (Join-Path $evidence 'after-uia.json')
  Save-Screenshot (Join-Path $evidence 'after.png')
  $events.Add([ordered]@{ action = 'assert-visible'; control = 'Probe clicked' })
  $status = 'passed'
} catch {
  $failure = $_.Exception.ToString()
  Save-Snapshot (Join-Path $evidence 'failure-uia.json')
  try { Save-Screenshot (Join-Path $evidence 'failure.png') } catch { }
  throw
} finally {
  $receipt = [ordered]@{
    source = $env:GITHUB_SHA
    flutter_version = $env:FLUTTER_VERSION
    architecture = 'x64'
    app = $app
    status = $status
    failure = $failure
    events = @($events)
  }
  $receipt | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $evidence 'probe-receipt.json') -Encoding utf8
  if ($null -ne $process) {
    $process.Refresh()
    if (-not $process.HasExited) {
      Stop-Process -Id $process.Id -Force
      $process.WaitForExit(5000) | Out-Null
    }
  }
}
