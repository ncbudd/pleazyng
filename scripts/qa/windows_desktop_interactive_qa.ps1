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
$script:msaaRoot = $null
$script:msaaWindowHandle = [IntPtr]::Zero
$script:msaaVisited = 0
$script:msaaProbe = [System.Collections.Generic.List[object]]::new()
$script:launchStartedAt = $null

if (-not ('PleazyngMsaaNative' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class PleazyngMsaaNative {
  [DllImport("oleacc.dll", EntryPoint = "AccessibleObjectFromWindow", PreserveSig = true)]
  public static extern int AccessibleObjectFromWindow(
    IntPtr hwnd,
    int objectId,
    ref Guid interfaceId,
    [MarshalAs(UnmanagedType.Interface)] out object accessibleObject);
}
'@
}

if (-not ('PleazyngWindowNative' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class PleazyngWindowNative {
  public delegate bool ChildWindowCallback(IntPtr hwnd, IntPtr lParam);

  [DllImport("user32.dll")]
  public static extern bool EnumChildWindows(IntPtr parent, ChildWindowCallback callback, IntPtr lParam);

  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  private static extern int GetClassName(IntPtr hwnd, StringBuilder className, int maxCount);

  public static IntPtr[] EnumerateChildWindows(IntPtr parent) {
    var handles = new List<IntPtr>();
    ChildWindowCallback callback = (hwnd, _) => { handles.Add(hwnd); return true; };
    EnumChildWindows(parent, callback, IntPtr.Zero);
    GC.KeepAlive(callback);
    return handles.ToArray();
  }

  public static string WindowClassName(IntPtr hwnd) {
    var className = new StringBuilder(256);
    int length = GetClassName(hwnd, className, className.Capacity);
    return length > 0 ? className.ToString() : string.Empty;
  }

  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool ShowWindowAsync(IntPtr hwnd, int command);

  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool BringWindowToTop(IntPtr hwnd);

  [DllImport("user32.dll", SetLastError = true)]
  public static extern IntPtr SetActiveWindow(IntPtr hwnd);

  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool SetForegroundWindow(IntPtr hwnd);

  [DllImport("user32.dll", SetLastError = true)]
  public static extern IntPtr GetForegroundWindow();

  [DllImport("user32.dll", SetLastError = true)]
  public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out int processId);

  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool AttachThreadInput(uint currentThread, uint targetThread, bool attach);

  [DllImport("user32.dll", SetLastError = true)]
  private static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extraInfo);

  public static void DismissShellOverlay() {
    const byte escape = 0x1B;
    const uint keyUp = 0x0002;
    keybd_event(escape, 0, 0, UIntPtr.Zero);
    keybd_event(escape, 0, keyUp, UIntPtr.Zero);
  }

  public static bool ActivateWindow(IntPtr hwnd) {
    ShowWindowAsync(hwnd, 9);
    IntPtr foreground = GetForegroundWindow();
    if (foreground == hwnd) return true;

    int foregroundProcessId;
    int targetProcessId;
    uint foregroundThread = GetWindowThreadProcessId(foreground, out foregroundProcessId);
    uint targetThread = GetWindowThreadProcessId(hwnd, out targetProcessId);
    bool attached = foregroundThread != 0 && targetThread != 0 && foregroundThread != targetThread &&
        AttachThreadInput(foregroundThread, targetThread, true);
    try {
      BringWindowToTop(hwnd);
      SetActiveWindow(hwnd);
      SetForegroundWindow(hwnd);
    } finally {
      if (attached) AttachThreadInput(foregroundThread, targetThread, false);
    }
    return GetForegroundWindow() == hwnd;
  }
}
'@
}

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

function Add-MsaaWindowCandidate(
  [System.Collections.Generic.List[object]]$handles,
  [IntPtr]$handle,
  [string]$source
) {
  if ($handle -eq [IntPtr]::Zero) { return }
  foreach ($candidate in $handles) {
    if ($candidate.Handle -eq $handle) { return }
  }
  $handles.Add([pscustomobject]@{ Handle = $handle; Source = $source }) | Out-Null
}

function Get-MsaaRoot {
  if ($null -ne $script:msaaRoot) { return $script:msaaRoot }

  $handles = [System.Collections.Generic.List[object]]::new()
  try {
    $handle = [IntPtr]$script:window.Current.NativeWindowHandle
    Add-MsaaWindowCandidate $handles $handle 'UI Automation window'
  } catch [System.Windows.Automation.ElementNotAvailableException] {
    # The Flutter view can be recreated while its top-level window stays open.
  }

  $viewCondition = [System.Windows.Automation.PropertyCondition]::new(
    [System.Windows.Automation.AutomationElement]::NameProperty,
    'FLUTTERVIEW'
  )
  try {
    foreach ($candidate in $script:window.FindAll([System.Windows.Automation.TreeScope]::Descendants, $viewCondition)) {
      $handle = [IntPtr]$candidate.Current.NativeWindowHandle
      Add-MsaaWindowCandidate $handles $handle 'FLUTTERVIEW accessibility element'
    }
  } catch [System.Windows.Automation.ElementNotAvailableException] {
    # Retry on the next lookup if Flutter is still replacing its view.
  }

  $script:process.Refresh()
  $mainHandle = $script:process.MainWindowHandle
  Add-MsaaWindowCandidate $handles $mainHandle 'process main window'
  if ($mainHandle -ne [IntPtr]::Zero) {
    foreach ($childHandle in [PleazyngWindowNative]::EnumerateChildWindows($mainHandle)) {
      $className = [PleazyngWindowNative]::WindowClassName($childHandle)
      Add-MsaaWindowCandidate $handles $childHandle "native child window class $className"
    }
  }
  if ($handles.Count -eq 0 -and $script:msaaProbe.Count -lt 20) {
    $script:msaaProbe.Add([ordered]@{ source = 'no candidate HWND'; process_main_window = $mainHandle.ToInt64() })
  }

  $interfaceId = [Guid]'618736E0-3C3D-11CF-810C-00AA00389B71'
  $bestAccessible = $null
  $bestHandle = [IntPtr]::Zero
  $bestScore = -1
  foreach ($candidate in $handles) {
    $handle = $candidate.Handle
    $accessible = $null
    $probe = [ordered]@{
      source = $candidate.Source
      hwnd = $handle.ToInt64()
      hresult = $null
      root_type = $null
      root_name = $null
      child_count = $null
      first_child = $null
      error = $null
    }
    try {
      # OBJID_CLIENT asks Flutter's Windows embedder for its MSAA tree. That
      # request also enables Flutter semantics before the first control lookup.
      $result = [PleazyngMsaaNative]::AccessibleObjectFromWindow(
        $handle,
        -4,
        [ref]$interfaceId,
        [ref]$accessible
      )
      $probe.hresult = ('0x{0:X8}' -f ($result -band 0xffffffffL))
      if ($result -eq 0 -and $null -ne $accessible) {
        $probe.root_type = $accessible.GetType().FullName
        try { $probe.root_name = [string]$accessible.get_accName([object]0) } catch { }
        try { $probe.child_count = [int]$accessible.accChildCount } catch { }
        $namedChildren = 0
        if ($probe.child_count -gt 0) {
          $child = [ordered]@{ name = $null; role = $null; state = $null; default_action = $null; type = $null }
          $childLimit = [Math]::Min($probe.child_count, 20)
          for ($childId = 1; $childId -le $childLimit; $childId++) {
            try {
              $childName = [string]$accessible.get_accName([object]$childId)
              if (-not [string]::IsNullOrWhiteSpace($childName)) { $namedChildren++ }
              if ($childId -eq 1) { $child.name = $childName }
            } catch { }
          }
          try { $child.role = $accessible.get_accRole([object]1) } catch { }
          try { $child.state = $accessible.get_accState([object]1) } catch { }
          try { $child.default_action = [string]$accessible.get_accDefaultAction([object]1) } catch { }
          try {
            $nativeChild = $accessible.get_accChild([object]1)
            if ($null -ne $nativeChild) { $child.type = $nativeChild.GetType().FullName }
          } catch { }
          $probe.first_child = $child
        }
        $score = $probe.child_count + ($namedChildren * 1000)
        if (-not [string]::IsNullOrWhiteSpace($probe.root_name)) { $score += 100000 }
        $probe.named_child_count = $namedChildren
        $probe.score = $score
        if ($script:msaaProbe.Count -lt 20) { $script:msaaProbe.Add($probe) }
        if ($score -gt $bestScore) {
          $bestAccessible = $accessible
          $bestHandle = $handle
          $bestScore = $score
        }
      }
    } catch {
      $probe.error = $_.Exception.ToString()
    }
    if ($script:msaaProbe.Count -lt 20) { $script:msaaProbe.Add($probe) }
  }
  $script:msaaRoot = $bestAccessible
  $script:msaaWindowHandle = $bestHandle
  return $script:msaaRoot
}

function Find-MsaaChild([object]$accessible, [string]$name, [int]$depth = 0) {
  if ($null -eq $accessible -or $depth -gt 48 -or $script:msaaVisited -ge 2500) { return $null }
  $childCount = 0
  try { $childCount = [int]$accessible.accChildCount } catch { return $null }

  for ($childId = 1; $childId -le $childCount -and $script:msaaVisited -lt 2500; $childId++) {
    $script:msaaVisited++
    $childName = $null
    try { $childName = [string]$accessible.get_accName([object]$childId) } catch { }
    if ([string]::Equals($childName, $name, [StringComparison]::OrdinalIgnoreCase)) {
      return [pscustomobject]@{
        Accessible = $accessible
        ChildId = $childId
        Name = $childName
      }
    }

    $child = $null
    try { $child = $accessible.get_accChild([object]$childId) } catch { }
    if ($null -ne $child -and [System.Runtime.InteropServices.Marshal]::IsComObject($child)) {
      $match = Find-MsaaChild $child $name ($depth + 1)
      if ($null -ne $match) { return $match }
    }
  }
  return $null
}

function Find-NamedControl([string]$name) {
  $uiaElement = Find-NamedElement $name
  if ($null -ne $uiaElement) {
    return [pscustomobject]@{ Backend = 'UIA'; Element = $uiaElement }
  }

  $accessible = Get-MsaaRoot
  if ($null -eq $accessible) { return $null }
  $script:msaaVisited = 0
  $msaaElement = Find-MsaaChild $accessible $name
  if ($null -eq $msaaElement) { return $null }
  return [pscustomobject]@{
    Backend = 'MSAA'
    Accessible = $msaaElement.Accessible
    ChildId = $msaaElement.ChildId
  }
}

function Wait-ForWindow([int]$seconds = 30) {
  $deadline = [DateTime]::UtcNow.AddSeconds($seconds)
  while ([DateTime]::UtcNow -lt $deadline) {
    $script:window = Find-AppWindow
    if ($null -ne $script:window) {
      $handle = [IntPtr]$script:window.Current.NativeWindowHandle
      if ($handle -eq [IntPtr]::Zero) {
        $script:process.Refresh()
        $handle = [IntPtr]$script:process.MainWindowHandle
      }
      if ($handle -eq [IntPtr]::Zero) {
        throw 'Pleazyng UI Automation window has no native HWND to activate.'
      }
      # Hosted Windows runners can leave Start open over the app. Clear that
      # shell overlay, then retry activation while Windows hands foreground
      # input to the process that owns the app window.
      [PleazyngWindowNative]::DismissShellOverlay()
      $activated = $false
      for ($attempt = 0; $attempt -lt 8; $attempt++) {
        if ([PleazyngWindowNative]::ActivateWindow($handle)) {
          $activated = $true
          break
        }
        Start-Sleep -Milliseconds 150
      }
      if (-not $activated) {
        $foreground = [PleazyngWindowNative]::GetForegroundWindow()
        throw "Windows could not activate Pleazyng HWND 0x$($handle.ToInt64().ToString('X')); foreground HWND is 0x$($foreground.ToInt64().ToString('X'))."
      }
      Add-Event 'focus' 'Pleazyng native window'
      Start-Sleep -Milliseconds 350
      return
    }
    $script:process.Refresh()
    if ($script:process.HasExited) {
      Save-StartupFailureEvents
      throw "Pleazyng exited during startup with code $($script:process.ExitCode)."
    }
    Start-Sleep -Milliseconds 250
  }
  throw "Pleazyng did not expose a Windows UI Automation window within $seconds seconds."
}

function Save-StartupFailureEvents {
  $path = Join-Path $script:evidenceRoot 'startup-application-events.json'
  try {
    Start-Sleep -Milliseconds 350
    $events = @(Get-WinEvent -FilterHashtable @{
      LogName = 'Application'
      StartTime = $script:launchStartedAt.AddSeconds(-2)
      Id = @(1000, 1001)
    } -MaxEvents 50 -ErrorAction SilentlyContinue |
      Where-Object { $_.Message -match 'pleazyng(\.exe)?' } |
      Select-Object TimeCreated, Id, ProviderName, Message)
    ConvertTo-Json -InputObject @($events) -Depth 5 |
      Set-Content -LiteralPath $path -Encoding utf8
  } catch {
    $_.Exception.Message |
      Set-Content -LiteralPath (Join-Path $script:evidenceRoot 'startup-application-events-error.txt') -Encoding utf8
  }
}

function Wait-ForName([string[]]$names, [int]$seconds = 30) {
  $deadline = [DateTime]::UtcNow.AddSeconds($seconds)
  while ([DateTime]::UtcNow -lt $deadline) {
    foreach ($name in $names) {
      $control = Find-NamedControl $name
      if ($null -ne $control) { return $name }
    }
    Start-Sleep -Milliseconds 250
  }
  Save-UiaSnapshot 'timeout'
  throw "Pleazyng did not expose any expected control: $($names -join ', ')."
}

function Invoke-NamedControl([string]$name, [int]$seconds = 30) {
  $null = Wait-ForName @($name) $seconds
  $control = Find-NamedControl $name
  if ($null -eq $control) { throw "Pleazyng no longer exposes '$name' after it was found." }
  try {
    if ($control.Backend -eq 'UIA') {
      $invoke = $control.Element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
      $invoke.Invoke()
    } else {
      $control.Accessible.accDoDefaultAction([object]$control.ChildId)
    }
  } catch {
    throw "Windows accessibility could not invoke '$name': $($_.Exception.Message)"
  }
  Add-Event "invoke-$($control.Backend.ToLowerInvariant())" $name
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
  Save-MsaaSnapshot $stage
}

function Add-MsaaSnapshot([object]$accessible, [int]$depth, [System.Collections.Generic.List[object]]$items) {
  if ($null -eq $accessible -or $depth -gt 48 -or $items.Count -ge 2000) { return }
  $childCount = 0
  try { $childCount = [int]$accessible.accChildCount } catch { return }

  for ($childId = 1; $childId -le $childCount -and $items.Count -lt 2000; $childId++) {
    $name = $null
    $role = $null
    $state = $null
    $defaultAction = $null
    try { $name = [string]$accessible.get_accName([object]$childId) } catch { }
    try { $role = $accessible.get_accRole([object]$childId) } catch { }
    try { $state = $accessible.get_accState([object]$childId) } catch { }
    try { $defaultAction = [string]$accessible.get_accDefaultAction([object]$childId) } catch { }
    $items.Add([ordered]@{
      name = $name
      role = $role
      state = $state
      default_action = $defaultAction
      child_id = $childId
    }) | Out-Null

    $child = $null
    try { $child = $accessible.get_accChild([object]$childId) } catch { }
    if ($null -ne $child -and [System.Runtime.InteropServices.Marshal]::IsComObject($child)) {
      Add-MsaaSnapshot $child ($depth + 1) $items
    }
  }
}

function Save-MsaaSnapshot([string]$stage) {
  $path = Join-Path $script:evidenceRoot "$stage-msaa.json"
  try {
    $accessible = Get-MsaaRoot
    $items = [System.Collections.Generic.List[object]]::new()
    Add-MsaaSnapshot $accessible 0 $items
    $snapshot = ConvertTo-Json -InputObject @($items) -Depth 8
    if ([string]::IsNullOrWhiteSpace($snapshot)) { $snapshot = '[]' }
    Set-Content -LiteralPath $path -Value $snapshot -Encoding utf8
    $probePath = Join-Path $script:evidenceRoot 'msaa-probe.json'
    $probe = ConvertTo-Json -InputObject @($script:msaaProbe) -Depth 8
    if ([string]::IsNullOrWhiteSpace($probe)) { $probe = '[]' }
    Set-Content -LiteralPath $probePath -Value $probe -Encoding utf8
  } catch {
    $_.Exception.Message | Set-Content -LiteralPath (Join-Path $script:evidenceRoot "$stage-msaa-error.txt") -Encoding utf8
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
  if ($null -ne (Find-NamedControl 'Back')) {
    Invoke-NamedControl 'Back'
    return
  }
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
  Add-Event 'key' 'Escape'
  Start-Sleep -Milliseconds 450
}

try {
  $script:launchStartedAt = Get-Date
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
  $null = Wait-ForName @('Appearance', 'Video Playback')
  Go-Back
  $null = Wait-ForName @('Add a source or import a book')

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
