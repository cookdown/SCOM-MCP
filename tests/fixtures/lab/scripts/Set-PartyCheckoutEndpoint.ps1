<#
.SYNOPSIS
    Controls the Cookdown.Lab.Party.Checkout endpoint on THIS agent computer. A local write with -AllowLabWrite.
.DESCRIPTION
    Run it on an agent computer (AGENT01 in the current lab), in an elevated Windows PowerShell,
    after Cookdown.Lab.Party.Checkout is imported. It drives the pack's workflows through the
    local registry and Application event log only; it does not connect to SCOM.

      -Register A|B   Writes HKLM\SOFTWARE\Cookdown.Lab.Party.Checkout\Registration = A or B and
                      creates the event source Cookdown.Lab.Party.Checkout.<key>. The endpoint
                      discovery (every 120 s) then finds a "Checkout API" endpoint on this computer.
      -Unregister     Removes the registration and every failure marker, so discovery removes
                      the endpoint and a later -Register starts healthy.
      -RaiseEvent     Writes event 9710 from the endpoint's source. The rule
                      Cookdown.Lab.Party.Checkout.Rule.Event raises an alert whose description fills
                      its {n} placeholders: story 005's rule alert. -EventKey is the event's text.
      -Fail           Sets the Failure.<key> marker for the registered key. The availability
                      monitor (every 30 s) goes to Error and alerts.
      -Clear          Removes every Failure.* marker, registered or not. The monitor goes back
                      to Healthy and its alert auto-resolves.

    Without -AllowLabWrite it prints the current state and what it would change.
.EXAMPLE
    .\Set-PartyCheckoutEndpoint.ps1 -Register A -AllowLabWrite
    # wait for discovery (about 2 minutes), then:
    .\Set-PartyCheckoutEndpoint.ps1 -RaiseEvent -EventKey 'checkout-test-1' -AllowLabWrite
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(DefaultParameterSetName = 'Show')]
param(
    [Parameter(ParameterSetName = 'Register', Mandatory)] [ValidateSet('A', 'B')] [string] $Register,
    [Parameter(ParameterSetName = 'Unregister', Mandatory)] [switch] $Unregister,
    [Parameter(ParameterSetName = 'Event', Mandatory)] [switch] $RaiseEvent,
    [Parameter(ParameterSetName = 'Event')] [string] $EventKey = 'checkout-test',
    [Parameter(ParameterSetName = 'Fail', Mandatory)] [switch] $Fail,
    [Parameter(ParameterSetName = 'Clear', Mandatory)] [switch] $Clear,
    [switch] $AllowLabWrite
)

$ErrorActionPreference = 'Stop'
# ValidateSet ignores case, but the pack compares the key case-sensitively, so 'a' must become 'A'.
if ($Register) { $Register = $Register.ToUpperInvariant() }
$KeyPath = 'HKLM:\SOFTWARE\Cookdown.Lab.Party.Checkout'
$EventId = 9710

function Stop-Setup([string] $Reason) {
    "FAIL $Reason"
    exit 1
}

if (-not [Environment]::Is64BitProcess) { Stop-Setup 'guard: run in 64-bit Windows PowerShell; the pack reads the 64-bit registry view.' }

$current = $null
if (Test-Path -LiteralPath $KeyPath) { $current = (Get-ItemProperty -LiteralPath $KeyPath -Name Registration -ErrorAction SilentlyContinue).Registration }
$failures = @()
if (Test-Path -LiteralPath $KeyPath) {
    $failures = @((Get-Item -LiteralPath $KeyPath).GetValueNames() | Where-Object { $_ -like 'Failure.*' })
}
"STATE registration=$(if ($current) { $current } else { '(none)' }) failures=$(if ($failures) { $failures -join ',' } else { '(none)' })"

switch ($PSCmdlet.ParameterSetName) {
    'Show' { exit 0 }
    'Register' { "REGISTER $Register; event source Cookdown.Lab.Party.Checkout.$Register" }
    'Unregister' { "UNREGISTER$(if ($failures) { "; remove $($failures -join ', ')" })" }
    'Event' {
        if ($current -cnotin @('A', 'B')) { Stop-Setup 'guard: no endpoint is registered here. Run with -Register A first, and wait for discovery.' }
        "RAISE event $EventId from Cookdown.Lab.Party.Checkout.$current with text '$EventKey'"
    }
    'Fail' {
        if ($current -cnotin @('A', 'B')) { Stop-Setup 'guard: no endpoint is registered here.' }
        "FAIL-MARKER Failure.$current"
    }
    'Clear' {
        if ($failures.Count -eq 0) { 'CLEAR nothing: no failure marker is set'; exit 0 }
        "CLEAR $($failures -join ', ')"
    }
}

if (-not $AllowLabWrite) {
    'PLAN only: nothing was changed. Run again with -AllowLabWrite to apply.'
    exit 0
}

switch ($PSCmdlet.ParameterSetName) {
    'Register' {
        if (-not (Test-Path -LiteralPath $KeyPath)) { [void](New-Item -Path $KeyPath) }
        Set-ItemProperty -LiteralPath $KeyPath -Name Registration -Value $Register -Type String
        $source = "Cookdown.Lab.Party.Checkout.$Register"
        if (-not [Diagnostics.EventLog]::SourceExists($source)) { [Diagnostics.EventLog]::CreateEventSource($source, 'Application') }
        "PASS registered $Register. Discovery finds the endpoint within about 2 minutes."
    }
    'Unregister' {
        if (Test-Path -LiteralPath $KeyPath) {
            Remove-ItemProperty -LiteralPath $KeyPath -Name Registration -ErrorAction SilentlyContinue
            foreach ($name in $failures) { Remove-ItemProperty -LiteralPath $KeyPath -Name $name }
        }
        'PASS unregistered, with no failure marker left. Discovery removes the endpoint within about 2 minutes.'
    }
    'Event' {
        Write-EventLog -LogName Application -Source "Cookdown.Lab.Party.Checkout.$current" -EventId $EventId -EntryType Warning -Message $EventKey
        "PASS event $EventId written at $([DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))."
    }
    'Fail' {
        Set-ItemProperty -LiteralPath $KeyPath -Name "Failure.$current" -Value 1 -Type DWord
        'PASS failure marker set. The availability monitor turns Error within about 30 seconds.'
    }
    'Clear' {
        foreach ($name in $failures) { Remove-ItemProperty -LiteralPath $KeyPath -Name $name }
        "PASS cleared $($failures -join ', ')."
    }
}
exit 0
