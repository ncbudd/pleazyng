# Build the same pinned transports as the other native receivers.
$direct = "$PSScriptRoot\..\direct"
$gameBuild = "$base\direct-build"
$gameDeps = "$base\direct-deps"
Invoke-Checked python.exe @("$direct\prepare.py", $gameDeps)
Invoke-Checked cmake.exe @('-S',$direct,'-B',$gameBuild,'-G','Ninja','-DCMAKE_BUILD_TYPE=Release',
    '-DCMAKE_POLICY_VERSION_MINIMUM=3.5','-DCMAKE_EXE_LINKER_FLAGS=windowsapp.lib',"-DDEPS:PATH=$gameDeps")
Invoke-Checked cmake.exe @('--build',$gameBuild,'--config','Release','--target','direct_test','--parallel','4','--','-k','20')
$gameLibs = @(Get-ChildItem $gameBuild -Recurse -Filter '*.lib' |
    ForEach-Object { $_.FullName })
if(!$gameLibs.Count) {throw "Missing direct game transports"}
$gameLibs += @('ws2_32.lib','iphlpapi.lib','bcrypt.lib','winmm.lib')
Copy-Item "$gameDeps\notices" "$layout\Game-licenses" -Recurse
Invoke-Checked "$gameBuild\direct_test.exe" @()
