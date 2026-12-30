param([Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$OutDir)
$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid package version' }
$base = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$layout = "$base\layout"
$packages = "$base\packages"
$deps = "$base\dependencies"
$null = New-Item -ItemType Directory -Path "$layout\Assets",$packages,$deps,$OutDir -Force
$pf = [Environment]::GetFolderPath('ProgramFilesX86')
$vs = & "$pf\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'Visual Studio C++ tools are missing' }
$envLines = & cmd.exe /d /c "call `"$vs\VC\Auxiliary\Build\vcvarsall.bat`" amd64 store && set"
if ($LASTEXITCODE) { throw 'vcvarsall failed' }
foreach ($line in $envLines) {
    if ($line -match '^([^=]+)=(.*)$') {
        [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
    }
}
function Invoke-Checked {
    param([string]$Tool, [string[]]$Arguments)
    & $Tool @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Tool failed ($LASTEXITCODE)" }
}
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression.FileSystem
$icon = [Drawing.Image]::FromFile((Resolve-Path "$PSScriptRoot\..\..\assets\branding\pleazyng-approved.png").Path)
$compact = [Drawing.Image]::FromFile((Resolve-Path "$PSScriptRoot\..\..\assets\branding\pleazyng-compact.png").Path)
foreach ($item in @(@('StoreLogo',50,50),@('Tile',150,150),@('Small',44,44),@('Splash',620,300))) {
    $w = [int]$item[1]
    $h = [int]$item[2]
    $bitmap = [Drawing.Bitmap]::new($w,$h)
    $g = [Drawing.Graphics]::FromImage($bitmap)
    $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $mark = if ($h -lt 48) { $compact } else { $icon }
    $g.DrawImage($mark,[int](($w-$h)/2),0,$h,$h)
    $bitmap.Save("$layout\Assets\$($item[0]).png", [Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose()
    $bitmap.Dispose()
}
$icon.Dispose()
$compact.Dispose()
$runtimeName = 'Microsoft.VCLibs.x64.14.00.appx'
$crt = Get-ChildItem -Path "$pf\Microsoft SDKs\Windows Kits\10\ExtensionSDKs\Microsoft.VCLibs","$vs\VC\Redist" -Recurse -Filter $runtimeName -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\Retail\\' } | Select-Object -First 1
if (!$crt) { throw 'Retail x64 UWP VCLibs not found' }
Copy-Item $crt.FullName $deps
$zip = [IO.Compression.ZipFile]::OpenRead($crt.FullName)
$reader = [IO.StreamReader]::new($zip.GetEntry('AppxManifest.xml').Open())
$framework = [xml]$reader.ReadToEnd()
$reader.Dispose()
$zip.Dispose()
if ($framework.Package.Identity.Name -ne 'Microsoft.VCLibs.140.00') { throw 'Wrong runtime' }
(Get-Content -Raw "$PSScriptRoot\AppxManifest.xml").Replace('@VERSION@',"$Version.0").Replace('@CRT@',$framework.Package.Identity.Version) |
    Set-Content -Encoding utf8 "$layout\AppxManifest.xml"
Copy-Item "$PSScriptRoot\..\..\LICENSE" "$layout\LICENSE.txt"
$stb = "$PSScriptRoot\..\..\shared\visualization\third_party\stb"
Copy-Item "$stb\LICENSE" "$layout\stb-LICENSE.txt"
Copy-Item "$PSScriptRoot\README.md" $deps
Push-Location $base
try {
    . "$PSScriptRoot\Embedded.ps1"
    . "$PSScriptRoot\Direct.ps1"
    $flags = @('/nologo','/std:c++20','/O2','/EHsc','/bigobj','/utf-8','/permissive-','/MD','/DUNICODE','/D_UNICODE','/DNOMINMAX')
    Invoke-Checked cl.exe ($flags + @("$PSScriptRoot\test.cpp",'/c'))
    Invoke-Checked cl.exe ($flags + $ffincludes + @('/DWINAPI_FAMILY=WINAPI_FAMILY_APP','/D_WIN32_WINNT=0x0A00',"/I$PSScriptRoot\..\common","/I$stb","/I$PSScriptRoot\..\..\ps5\native","$PSScriptRoot\App.cpp","$PSScriptRoot\..\common\console_caps.cpp","/Fe:$layout\Pleazyng.exe",'/link','/APPCONTAINER','/SUBSYSTEM:WINDOWS','windowsapp.lib','d3d11.lib','dxguid.lib','xaudio2.lib','mfuuid.lib') + $fflibs + $gameLibs)
    Test-EmbeddedRuntime
    Invoke-Checked MakeAppx.exe @('pack','/d',$layout,'/p',"$packages\Pleazyng.msix",'/o')
    $bundle = "$OutDir\pleazyng-xbox-x64.msixbundle"
    Invoke-Checked MakeAppx.exe @('bundle','/d',$packages,'/p',$bundle,'/bv',"$Version.0",'/o')
    # Dev Mode only. Keep the private key local to this ephemeral account.
    $cert = New-SelfSignedCertificate -Type Custom -Subject 'CN=Snape Technologies' -KeyUsage DigitalSignature -KeyExportPolicy NonExportable -CertStoreLocation 'Cert:\CurrentUser\My' -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3','2.5.29.19={text}')
    try {
        Invoke-Checked SignTool.exe @('sign','/fd','SHA256','/s','My','/sha1',$cert.Thumbprint,$bundle)
        Export-Certificate -Cert $cert -FilePath "$deps\Pleazyng.cer" | Out-Null
        $signed = [IO.Compression.ZipFile]::OpenRead($bundle)
        $stream = $signed.GetEntry('AppxSignature.p7x').Open()
        $bytes = [IO.MemoryStream]::new()
        $stream.CopyTo($bytes)
        $stream.Dispose()
        $signed.Dispose()
        $content = $bytes.ToArray()
        $bytes.Dispose()
        if ([Text.Encoding]::ASCII.GetString($content,0,4) -ne 'PKCX') { throw 'Not an AppX signature' }
        $signature = [System.Security.Cryptography.Pkcs.SignedCms]::new()
        $signature.Decode([byte[]]$content[4..($content.Length-1)])
        $signature.CheckSignature($true)
        if ($signature.SignerInfos[0].Certificate.Thumbprint -ne $cert.Thumbprint) { throw 'Signer mismatch' }
    } finally {
        Remove-Item -Path "Cert:\CurrentUser\My\$($cert.Thumbprint)" -DeleteKey
    }
    Compress-Archive -Path "$deps\*" -DestinationPath "$OutDir\pleazyng-xbox-dependencies.zip" -Force
} finally {
    Pop-Location
    Remove-Item -Recurse -Force $base
}
