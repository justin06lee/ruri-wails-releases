# What a Windows user gets from a release, on real Windows: the zip checked
# against its checksum and unpacked, ruri.exe started, its window and its
# agent seen to come up, a phone's pairing done against its door, and an
# update put in place while it runs. Screenshots and logs go to -OutDir.
param(
  [Parameter(Mandatory)] [string] $Zip,
  [Parameter(Mandatory)] [string] $Sums,
  [Parameter(Mandatory)] [string] $OutDir,
  # A newer build's zip, to update to (optional).
  [string] $NextZip = '',
  [string] $NextVersion = ''
)
$ErrorActionPreference = 'Continue'
$fails = New-Object System.Collections.Generic.List[string]
function Check($ok, $what) { if ($ok) { "  ok    $what" } else { "  FAIL  $what"; $fails.Add($what) } }
New-Item -ItemType Directory -Force $OutDir | Out-Null

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function Shot($name) {
  $path = Join-Path $OutDir $name
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $bmp.Size)
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  "screenshot $name ($($b.Width)x$($b.Height))"
}

"== the download"
$name = Split-Path $Zip -Leaf
$want = (Get-Content $Sums | Where-Object { $_ -match ([regex]::Escape($name) + '$') }) -split '\s+' | Select-Object -First 1
$got = (Get-FileHash $Zip -Algorithm SHA256).Hash.ToLower()
Check ($want -and $want -eq $got) "the zip matches checksums.txt ($got)"
$app = Join-Path $env:RUNNER_TEMP 'ruri-app'
Remove-Item -Recurse -Force $app -ErrorAction SilentlyContinue
Expand-Archive $Zip -DestinationPath $app
$dir = Join-Path $app 'ruri'
$exe = Join-Path $dir 'ruri.exe'
Check (Test-Path $exe) 'the zip holds ruri\ruri.exe'
Check (Test-Path (Join-Path $dir 'ruri-agent.exe')) 'and ruri\ruri-agent.exe beside it'
$version = (& $exe --version | Out-String).Trim()
"ruri.exe --version: $version"
Check ($version -match '^v\d+\.\d+\.\d+') 'ruri.exe says its version'

"== a home of its own"
$home2 = Join-Path $env:RUNNER_TEMP 'ruri-home'
Remove-Item -Recurse -Force $home2 -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $home2 | Out-Null
$realProfile = $env:USERPROFILE
$env:USERPROFILE = $home2; $env:HOME = $home2
$pairFile = Join-Path $home2 'pair-link.txt'
$env:RURI_WAILS_PAIR_FILE = $pairFile
$env:RURI_WAILS_DOOR_LOG = '1'
$feed = $null
if ($NextZip) {
  # a stand-in for the releases feed, on this machine
  $feedDir = Join-Path $env:RUNNER_TEMP 'ruri-feed'
  Remove-Item -Recurse -Force $feedDir -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force $feedDir | Out-Null
  Copy-Item $NextZip (Join-Path $feedDir 'ruri-wails_windows_amd64.zip')
  $sum = (Get-FileHash (Join-Path $feedDir 'ruri-wails_windows_amd64.zip') -Algorithm SHA256).Hash.ToLower()
  "$sum  ruri-wails_windows_amd64.zip" | Out-File -Encoding ascii (Join-Path $feedDir 'checksums.txt')
  @{ tag_name = $NextVersion; assets = @(
      @{ name = 'ruri-wails_windows_amd64.zip'; browser_download_url = 'http://127.0.0.1:8765/ruri-wails_windows_amd64.zip' },
      @{ name = 'checksums.txt'; browser_download_url = 'http://127.0.0.1:8765/checksums.txt' }) } |
    ConvertTo-Json -Depth 4 | Out-File -Encoding ascii (Join-Path $feedDir 'latest.json')
  $feed = Start-Process python -ArgumentList '-m', 'http.server', '8765', '--bind', '127.0.0.1', '--directory', $feedDir -PassThru -WindowStyle Hidden
  $env:RURI_WAILS_RELEASES_URL = 'http://127.0.0.1:8765/latest.json'
}

"WebView2 runtime: " + (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}' -ErrorAction SilentlyContinue).pv

"== the app"
$p = Start-Process -FilePath $exe -PassThru
"started pid $($p.Id)"
$alive = $true
for ($i = 1; $i -le 15; $i++) {
  Start-Sleep -Seconds 2
  if ($p.HasExited) { $alive = $false; "EXITED after $($i*2)s with code $($p.ExitCode)"; break }
  if ($i -eq 6) { $p.Refresh(); "after 12s: title='$($p.MainWindowTitle)' handle=$($p.MainWindowHandle) responding=$($p.Responding)"; Shot 'app-12s.png' }
}
Check $alive 'ruri.exe was still running after 30 seconds'
if ($alive) {
  $p.Refresh()
  Check ($p.MainWindowHandle -ne 0) "it has a window (title '$($p.MainWindowTitle)')"
  Check ($p.MainWindowTitle -eq 'ruri wails') 'the window is titled ruri wails'
  Check $p.Responding 'the window is responding'
  Shot 'app-30s.png'
  $wv = @(Get-Process msedgewebview2 -ErrorAction SilentlyContinue)
  Check ($wv.Count -gt 0) "WebView2 processes are running ($($wv.Count))"
  $agent = @(Get-Process ruri-agent -ErrorAction SilentlyContinue)
  Check ($agent.Count -gt 0) 'ruri-agent.exe is running'
  $consoles = @(Get-Process conhost -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })
  "console windows on screen: $($consoles.Count)"
}

"== the door, as a phone"
$log = Join-Path $home2 '.config\ruri.wails\ruri.log'
$paired = $false
if (Test-Path $pairFile) {
  $link = (Get-Content $pairFile -Raw).Trim()
  $q = [System.Web.HttpUtility]::ParseQueryString(([uri]$link.Replace('ruri://pair', 'http://pair/')).Query)
  $port = $q['port']; $ticket = $q['ticket']
  "the link: port $port, name $($q['name']), addresses $($q.GetValues('addr') -join ', ')"
  try {
    $hello = Invoke-RestMethod "https://127.0.0.1:$port/remote/hello" -SkipCertificateCheck
    Check ($hello.service -eq 'ruri') 'the door answers its hello over TLS'
    $answer = Invoke-RestMethod "https://127.0.0.1:$port/pair/ticket" -Method Post -SkipCertificateCheck -ContentType 'application/json' -Body (@{ ticket = $ticket; name = 'smoke' } | ConvertTo-Json)
    $key = if ($answer.token) { $answer.token } else { $answer.key }
    Check ([bool]$key) 'the ticket was taken for a key'
    $paired = [bool]$key
    $h = @{ 'x-ruri-token' = $key }
    $status = Invoke-RestMethod "https://127.0.0.1:$port/status?ids=1" -Headers $h -SkipCertificateCheck
    Check ([bool]$status.computer) "the status names this computer ($($status.computer))"
    "projects: $(@($status.projects).Count); models offered: $(@($status.models).Count); accounts: $(@($status.accounts).Count)"
    "harnesses among the models: " + ((@($status.models) | ForEach-Object { $_.harness } | Sort-Object -Unique) -join ', ')
    $screens = Invoke-RestMethod "https://127.0.0.1:$port/desk/screens" -Headers $h -SkipCertificateCheck
    "screens: screen=$($screens.screen) desks=$(@($screens.desks).Count)"
    # a prompt, as a phone sends one, to the Home chat: nobody is signed in on
    # a runner, so what proves the agent CLI was found and started is its own
    # answer coming back ("Not logged in"), not a failure to start it
    $sent = Invoke-RestMethod "https://127.0.0.1:$port/chat/send" -Method Post -Headers $h -SkipCertificateCheck -ContentType 'application/json' -Body (@{ id = 'home'; text = 'Say hi in one word.'; clientId = 'smoke1' } | ConvertTo-Json)
    Check ($sent.as -and $sent.as -ne 'failed') "a prompt was taken ($($sent.as))"
    $said = $null
    for ($i = 0; $i -lt 45 -and -not $said; $i++) {
      Start-Sleep -Seconds 2
      $frame = Invoke-RestMethod "https://127.0.0.1:$port/chat?id=home" -Headers $h -SkipCertificateCheck
      $said = @($frame.items) | Where-Object { $_.kind -in 'note', 'assistant' -and -not $_.pending -and $_.text } | Select-Object -Last 1
      if ($frame.state -eq 'working') { $said = $null }
    }
    if ($said) {
      "the chat answered ($($said.kind)): $($said.text)"
      Check ($said.text -notmatch 'ENOENT|EINVAL|EFTYPE|spawn|not installed|isn.t installed|cannot find|not recognized') 'the agent CLI was started (no failure to start it)'
      Check ($said.kind -eq 'assistant' -or $said.text -match 'log ?in|logged|sign|auth') 'and what came back is its own answer (a reply, or its not signed in)'
    } else { "the chat: state $($frame.state), items $(@($frame.items).Count)"; Check $false 'the chat answered a prompt within 90 seconds' }
    $refused = 0
    try { Invoke-RestMethod "https://127.0.0.1:$port/status" -SkipCertificateCheck | Out-Null } catch { $refused = $_.Exception.Response.StatusCode.value__ }
    Check ($refused -eq 401) "without a key the door answers 401 ($refused)"
  } catch { "the door: $($_.Exception.Message)"; Check $false 'the door could be talked to' }
} else { Check $false 'the app left a pairing link (RURI_WAILS_PAIR_FILE)' }

if ($NextZip -and $alive) {
  "== an update, while it runs"
  $done = $false
  for ($i = 1; $i -le 45; $i++) {
    if (Test-Path (Join-Path $dir 'ruri.exe.old')) { $done = $true; break }
    Start-Sleep -Seconds 2
  }
  Check $done 'the running ruri.exe was set aside as ruri.exe.old'
  if ($done) {
    Start-Sleep -Seconds 3
    $now = (& $exe --version | Out-String).Trim()
    Check ($now -eq $NextVersion) "the ruri.exe in place says $now"
    Check (Test-Path (Join-Path $dir 'ruri-agent.exe.old')) 'and its agent was replaced too'
    Check (-not $p.HasExited) 'the old version kept running through it'
  }
  Shot 'app-updated.png'
}

Check (Test-Path $log) 'the app wrote ruri.log'
if (Test-Path $log) {
  Copy-Item $log (Join-Path $OutDir 'ruri.log')
  "--- ruri.log"; Get-Content $log | Select-Object -First 200
  $text = Get-Content $log -Raw
  Check ($text -match 'ruri-agent ready') 'the agent said it was ready'
  Check ($text -notmatch 'panic|fatal error') 'no panic in the log'
}

if ($alive) {
  [void]$p.CloseMainWindow()
  $quit = $p.WaitForExit(15000)
  Check $quit 'closing the window quits the app'
  if (-not $quit) { Stop-Process -Id $p.Id -Force }
  Start-Sleep -Seconds 2
  Check (@(Get-Process ruri-agent -ErrorAction SilentlyContinue).Count -eq 0) 'and its agent went with it'
}
if ($feed) { Stop-Process -Id $feed.Id -Force -ErrorAction SilentlyContinue }
Get-Process ruri-agent -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
$env:USERPROFILE = $realProfile
if ($fails.Count) { Write-Host "::error::smoke: $($fails.Count) failed: $($fails -join '; ')"; exit 1 }
'smoke: all checks passed'
