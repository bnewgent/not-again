# Runs the game for a test, minimized from the start so no window shows on any monitor
# (Windows ignores --position past the edge of the screens and puts it on top of both).
# Waits for it to finish and prints its output.
#   powershell -NoProfile -File tools/test.ps1 --floor=4 --boss=roach --bossrun --shot=out.png --end=600
param([Parameter(ValueFromRemainingArguments = $true)] [string[]] $GameArgs)
$root = Split-Path -Parent $PSScriptRoot
$out = [System.IO.Path]::GetTempFileName()
$err = "$out.err"
$quoted = $GameArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }
$argLine = "--audio-driver Dummy --fixed-fps 60 --path `"$root`" -- " + ($quoted -join ' ')
$p = Start-Process -FilePath (Join-Path $root "Godot_v4.7.2-stable_win64.exe") -ArgumentList $argLine `
	-WindowStyle Minimized -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -Wait
Get-Content $out
Get-Content $err | Where-Object { $_ -notmatch 'Unreferenced static string|at: unref|at: cleanup|at: clear|leaked at exit|still in use at exit|PagedAllocator' }
Remove-Item $out, $err -ErrorAction SilentlyContinue
exit $p.ExitCode
