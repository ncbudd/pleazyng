# UWP build only. Desktop FFmpeg imports are not valid on Xbox.
$ffversion = "8.1.2"
$ffroot = "$base\ffmpeg"
Invoke-Checked nuget.exe @('install','FFmpegInteropX.UWP.FFmpeg','-Version',$ffversion,
    '-OutputDirectory',$base,'-Source','https://api.nuget.org/v3/index.json','-ExcludeVersion',
    '-NonInteractive','-DirectDownload','-NoCache')
Move-Item "$base\FFmpegInteropX.UWP.FFmpeg" $ffroot
$native = "$ffroot\runtimes\win-x64\native"
$ffincludes = @("/I$ffroot\include","/I$base","/I$PSScriptRoot\..\video","/I$PSScriptRoot\..\..\ps5\native")
$fflibs = @()
foreach ($part in 'avcodec','avformat','avutil','swresample') {
    $lib = @(Get-ChildItem "$native\$part*.lib")
    if($lib.Count -ne 1) { throw "Missing UWP import library for $part" }
    $fflibs += $lib[0].FullName
}
Copy-Item "$native\*.dll" $layout
Copy-Item "$ffroot\licenses" "$layout\FFmpeg-licenses" -Recurse
"FFmpegInteropX.UWP.FFmpeg $ffversion • https://github.com/ffmpeginteropx/FFmpegInteropX" |
    Set-Content -Encoding utf8 "$layout\FFmpeg-version.txt"
Invoke-Checked python.exe @("$PSScriptRoot\..\video\extract.py","$base\portable_fel.h")
# Execute the same reference pixel, frame lifetime, and PTS tests with the shipped DLLs.
[IO.Compression.ZipFile]::ExtractToDirectory($crt.FullName,"$base\vclibs")
$env:PATH = "$native;$base\vclibs;$env:PATH"
Invoke-Checked cl.exe (@('/nologo','/std:c11','/O2','/MD','/D_CRT_SECURE_NO_WARNINGS') + $ffincludes +
    @("$PSScriptRoot\..\video\test.c","/Fe:$base\test-fel.exe",'/link','windowsapp.lib') + $fflibs)
function Test-EmbeddedRuntime {
    Get-ChildItem "$native\*.dll","$base\test-fel.exe" | ForEach-Object {
        Write-Host $_.Name
        & dumpbin.exe /dependents $_.FullName | Select-String '\.dll$'
    }
    Invoke-Checked "$base\test-fel.exe" @()
}
