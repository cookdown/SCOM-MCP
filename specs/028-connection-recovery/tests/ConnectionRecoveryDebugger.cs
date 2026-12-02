using System;
using EnvDTE;
using EnvDTE80;

public static class ConnectionRecoveryDebugger
{
    public static void Arm(object automation, int ownedPid, string executable, string function)
    {
        var debugger = (Debugger2)((DTE2)automation).Debugger;
        Engine managed = null;
        foreach (Engine engine in debugger.Transports.Item("default").Engines)
        {
            if (engine.Name.StartsWith("Managed", StringComparison.OrdinalIgnoreCase) &&
                engine.Name.IndexOf(".NET Framework 4", StringComparison.OrdinalIgnoreCase) >= 0)
            {
                managed = engine;
                break;
            }
        }
        if (managed == null)
        {
            throw new InvalidOperationException("The managed .NET Framework debugging engine is unavailable.");
        }

        foreach (Process2 process in debugger.LocalProcesses)
        {
            if (process.ProcessID != ownedPid || !string.Equals(process.Name, executable, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            process.Attach2(managed);
            if (!process.IsBeingDebugged || debugger.DebuggedProcesses.Count != 1)
            {
                throw new InvalidOperationException("The debugger did not attach exclusively to the fixture host.");
            }
            var breakpoint = debugger.Breakpoints.Add(
                Function: function,
                HitCount: 1, HitCountType: dbgHitCountType.dbgHitCountTypeEqual);
            if (breakpoint.Count != 1)
            {
                throw new InvalidOperationException("The breakpoint at " + function + " did not register.");
            }
            return;
        }
        throw new InvalidOperationException("The owned fixture host is absent from the debugger.");
    }
}
