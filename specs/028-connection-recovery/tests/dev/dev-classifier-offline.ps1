param([string] $Adapter, [string] $Work)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.ServiceModel
foreach ($f in 'Microsoft.EnterpriseManagement.Core.dll', 'Microsoft.EnterpriseManagement.OperationsManager.dll') { [void][Reflection.Assembly]::LoadFrom((Join-Path $env:SCOM_SDK_PATH $f)) }
$a = [Reflection.Assembly]::LoadFrom($Adapter)
$t = $a.GetType('CookdownCommunity.Scom.Mcp.Adapter.Connection.ConnectionFailure')
$isLost = $t.GetMethod('IsLost', [Reflection.BindingFlags]'Static,NonPublic')
$isDisposal = $t.GetMethod('IsDisposal', [Reflection.BindingFlags]'Static,NonPublic')
# A probe assembly whose name starts with the SDK prefix, standing in for an SDK frame.
$probeDll = Join-Path $Work 'Microsoft.EnterpriseManagement.Probe.dll'
if (-not (Test-Path $probeDll)) {
Add-Type -OutputAssembly $probeDll -ReferencedAssemblies System.ServiceModel -TypeDefinition @'
namespace Probe {
  public static class Sdk {
    public static void ThrowDisposed() { throw new System.ObjectDisposedException("ManagementGroup"); }
    public static void ThrowFault() { throw new System.ServiceModel.CommunicationObjectFaultedException("faulted"); }
    public static int Calls; public static void CallThrough(System.Action inner) { inner(); Calls++; }
  }
}
'@
}
$probe = [Reflection.Assembly]::LoadFrom($probeDll).GetType('Probe.Sdk')
Add-Type -ReferencedAssemblies System.ServiceModel -TypeDefinition @'
using System; using System.Reflection;
public static class FirstChance {
  public static string Site; public static object Lost; public static MethodInfo IsLost;
  public static void Hook(MethodInfo isLost) { IsLost = isLost; AppDomain.CurrentDomain.FirstChanceException += (s, e) => {
    if (!(e.Exception is ObjectDisposedException || e.Exception is System.ServiceModel.CommunicationException)) return;
    var m = e.Exception.TargetSite; Site = m == null ? "(null)" : m.DeclaringType.Assembly.GetName().Name + ":" + m.Name;
    Lost = IsLost.Invoke(null, new object[] { e.Exception }); }; }
  public static void ThrowOwnFault() { throw new System.ServiceModel.CommunicationObjectFaultedException("own"); }
}
'@
[FirstChance]::Hook($isLost)
function Caught([scriptblock] $b) { try { & $b } catch { $e = $_.Exception; while ($e -is [Management.Automation.MethodInvocationException] -and $e.InnerException) { $e = $e.InnerException }; return $e } }
$disc = 'Microsoft.EnterpriseManagement.Common.ServerDisconnectedException'
$snr = 'Microsoft.EnterpriseManagement.Common.ServiceNotRunningException'
function New-Sdk($name, $msg, $inner) {
    $type = [AppDomain]::CurrentDomain.GetAssemblies() | ForEach-Object { $_.GetType($name) } | Where-Object { $_ } | Select-Object -First 1
    if ($inner) { [Activator]::CreateInstance($type, [object[]]@($msg, $inner)) } else { [Activator]::CreateInstance($type, [object[]]@($msg)) }
}
$fc = [ordered]@{}
$sdkOde = Caught { $probe.GetMethod('ThrowDisposed').Invoke($null, @()) }; $fc['ODE thrown in SDK frame'] = "$([FirstChance]::Site) lost=$([FirstChance]::Lost)"
$sdkFault = Caught { $probe.GetMethod('ThrowFault').Invoke($null, @()) }; $fc['WCF fault thrown in SDK frame'] = "$([FirstChance]::Site) lost=$([FirstChance]::Lost)"
$through = Caught { $probe.GetMethod('CallThrough').Invoke($null, @([Delegate]::CreateDelegate([Action], [FirstChance].GetMethod('ThrowOwnFault')))) }; $fc['WCF fault below an SDK frame'] = "$([FirstChance]::Site) lost=$([FirstChance]::Lost)"
'--- first chance (observer path): TargetSite and IsLost'
foreach ($k in $fc.Keys) { '{0,-45} {1}' -f $k, $fc[$k] }
$cases = [ordered]@{
    'disconnect over faulted channel' = (New-Sdk $disc 'The client has been disconnected' ([System.ServiceModel.CommunicationObjectFaultedException]::new('faulted')))
    'refusal: disconnect over InvalidOperation' = (New-Sdk $disc 'The client has been disconnected' ([InvalidOperationException]::new('The monitoring object is already in maintenance mode.')))
    'disconnect over ObjectDisposed' = (New-Sdk $disc 'The client has been disconnected' ([ObjectDisposedException]::new('channel')))
    'service not running' = (New-Sdk $snr 'The Data Access service is either not running' $null)
    'container (disposed group)' = (New-Sdk 'Microsoft.EnterpriseManagement.ContainerException' 'disposed' $null)
    'wrapped in InvalidOperation' = ([InvalidOperationException]::new('outer', (New-Sdk $snr 'not running' $null)))
    'ODE thrown in SDK frame' = $sdkOde
    'WCF fault thrown in SDK frame' = $sdkFault
    'WCF fault below an SDK frame (caught)' = $through
    'operation canceled' = ([OperationCanceledException]::new('cancelled'))
    'timeout' = ([TimeoutException]::new('t'))
    'plain InvalidOperation' = ([InvalidOperationException]::new('nope'))
    'ArgumentNull (020 fault)' = ([ArgumentNullException]::new('agentClass'))
    'ObjectDisposed not from SDK' = ([ObjectDisposedException]::new('x'))
    'WCF fault not from SDK' = (Caught { [FirstChance]::ThrowOwnFault() })
}
'--- caught exceptions (catch-filter path)'
foreach ($k in $cases.Keys) { $e = $cases[$k]; '{0,-45} {1,-34} lost={2,-5} disposal={3}' -f $k, $e.GetType().Name, $isLost.Invoke($null, @($e)), $isDisposal.Invoke($null, @($e)) }
'--- trace of the below-SDK case'
$through.GetType().FullName; $through.StackTrace
