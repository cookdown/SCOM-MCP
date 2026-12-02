#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ScomMcpLabProfile.ps1"

# Forward MCP stdio explicitly because the host is a Windows grandchild process.
$start = New-ScomMcpLabProcessStartInfo $Profile $HostExecutable $ExpectedSha256 `
    -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse
$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$encoding = [System.Text.UTF8Encoding]::new($false)
$start.StandardInputEncoding = $encoding
$clientInput = [System.IO.StreamReader]::new([Console]::OpenStandardInput(), $encoding)
$process = [System.Diagnostics.Process]::Start($start)
try {
    $toClient = [System.Threading.Tasks.Task[]]@(
        $process.StandardOutput.BaseStream.CopyToAsync([Console]::OpenStandardOutput()),
        $process.StandardError.BaseStream.CopyToAsync([Console]::OpenStandardError())
    )
    $hostExit = $process.WaitForExitAsync()
    while (-not $hostExit.IsCompleted) {
        $read = $clientInput.ReadLineAsync()
        $ready = [System.Threading.Tasks.Task]::WhenAny(
            [System.Threading.Tasks.Task[]] @($read, $hostExit)
        ).GetAwaiter().GetResult()
        if ($ready -eq $hostExit) { break }

        $line = $read.GetAwaiter().GetResult()
        if ($null -eq $line) {
            $process.StandardInput.Close()
            break
        }
        $process.StandardInput.WriteLine($line)
    }
    $process.WaitForExit()
    [System.Threading.Tasks.Task]::WaitAll($toClient)
    exit $process.ExitCode
} finally {
    if (-not $process.HasExited) { $process.Kill() }
    $process.Dispose()
}
