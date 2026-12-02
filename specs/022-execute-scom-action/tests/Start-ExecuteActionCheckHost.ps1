#Requires -Version 7.5
[CmdletBinding()]
param([Parameter(Mandatory)][string] $Scratch)
$ErrorActionPreference = 'Stop'
try {
    $server = Get-Content -LiteralPath "$Scratch/server.json" -Raw | ConvertFrom-Json -AsHashtable
    $protected = Import-Clixml -LiteralPath "$Scratch/expected.xml"
    $expected = [Net.NetworkCredential]::new('', $protected).Password | ConvertFrom-Json -AsHashtable
    $start = [Diagnostics.ProcessStartInfo]::new($server.command)
    $start.WorkingDirectory = Split-Path -Parent $server.command
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
    foreach ($argument in $server.args) { $start.ArgumentList.Add([string]$argument) }
    foreach ($name in 'SCOM_Scom__ManagementServer','SCOM_USERNAME','SCOM_PASSWORD') { [void]$start.Environment.Remove($name) }
    foreach ($setting in $server.env.GetEnumerator()) { $start.Environment[$setting.Key] = [string]$setting.Value }
    $process = [Diagnostics.Process]::Start($start)
    try {
        $output = $process.StandardOutput.BaseStream.CopyToAsync([Console]::OpenStandardOutput())
        $hostExit = $process.WaitForExitAsync()
        $clientInput = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false))
        $sent = $false
        $read = $clientInput.ReadLineAsync()
        $nextError = $process.StandardError.ReadLineAsync()
        while ($read -or $nextError) {
            $pending = [Threading.Tasks.Task[]]@(@($nextError, $read, $hostExit) | Where-Object { $null -ne $_ })
            $ready = [Threading.Tasks.Task]::WhenAny($pending).GetAwaiter().GetResult()
            if ($nextError -and $ready -eq $nextError) {
                $line = $nextError.GetAwaiter().GetResult()
                if ($null -eq $line) { $nextError = $null; continue }
                $match = [regex]::Match($line,
                    'SCOM action timings in ms: checks (?<checks>[0-9.]+), event (?<event>[0-9.]+|\(null\)), submit (?<submit>[0-9.]+), first poll (?<poll>[0-9.]+|\(null\)), tool call (?<total>[0-9.]+)')
                if ($match.Success) {
                    $values = [ordered]@{ }
                    foreach ($name in 'checks','event','submit','poll','total') {
                        if ($match.Groups[$name].Value -ne '(null)') {
                            $values[$name] = [double]::Parse($match.Groups[$name].Value,[Globalization.CultureInfo]::InvariantCulture)
                        }
                    }
                    $values | ConvertTo-Json -Compress | Set-Content -LiteralPath "$Scratch/timing.json" -Encoding utf8
                }
                $nextError = $process.StandardError.ReadLineAsync()
                continue
            }
            if ($ready -eq $hostExit) { break }
            $line = $read.GetAwaiter().GetResult()
            if ($null -eq $line) { $process.StandardInput.Close(); break }
            $request = ConvertFrom-Json -InputObject $line -AsHashtable
            if ($request -isnot [System.Collections.IDictionary]) { throw }
            if ($request.method -ceq 'tools/call') {
                $actual = $request.params.arguments
                if ($sent -or $request.params.name -cne $server.expectedTool -or
                    $actual -isnot [System.Collections.IDictionary] -or $actual.Count -ne $expected.Count) { throw }
                foreach ($key in $expected.Keys) {
                    if (!$actual.Contains($key) -or $null -eq $actual[$key] -or
                        $actual[$key].GetType() -ne $expected[$key].GetType() -or $actual[$key] -cne $expected[$key]) { throw }
                }
                $sent = $true
                $line = ConvertTo-Json -InputObject $request -Depth 25 -Compress
            }
            $process.StandardInput.WriteLine($line)
            $read = $clientInput.ReadLineAsync()
        }
        if (!$process.WaitForExit(4000)) { $process.Kill(); [void]$process.WaitForExit(4000) }
        [void]$output.Wait(4000)
        exit $process.ExitCode
    } finally {
        if (!$process.HasExited) { $process.Kill() }
        $process.Dispose()
    }
} catch {
    [Console]::Error.WriteLine('Story 022 launcher refused or could not relay the permitted fixture call.')
    exit 1
}
