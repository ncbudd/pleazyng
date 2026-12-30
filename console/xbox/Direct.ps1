# Build the same pinned transports as the other native receivers.
$direct = "$PSScriptRoot\..\direct"
$gameBuild = "$base\direct-build"
$gameDeps = "$base\direct-deps"
Invoke-Checked python.exe @("$direct\prepare.py", $gameDeps)
Invoke-Checked cmake.exe @('-S',$direct,'-B',$gameBuild,'-G','Visual Studio 17 2022','-A','x64',
    '-DCMAKE_SYSTEM_NAME=WindowsStore','-DCMAKE_SYSTEM_VERSION=10.0',"-DDEPS:PATH=$gameDeps")
Invoke-Checked cmake.exe @('--build',$gameBuild,'--config','Release','--target','direct_test','--parallel','4')
$gameLibs = @(Get-ChildItem $gameBuild -Recurse -Filter '*.lib' |
    Where-Object { $_.Directory.Name -eq 'Release' } | ForEach-Object { $_.FullName })
if(!$gameLibs.Count) {throw "Missing direct game transports"}
$gameLibs += @('ws2_32.lib','iphlpapi.lib','bcrypt.lib','winmm.lib')
Copy-Item "$gameDeps\notices" "$layout\Game-licenses" -Recurse
Invoke-Checked "$gameBuild\Release\direct_test.exe" @()
