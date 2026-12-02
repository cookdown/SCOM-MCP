using System;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using EnvDTE;
using EnvDTE80;

public static class EffectiveMonitoringDebugger
{
    [DllImport("ole32.dll")]
    private static extern int CreateBindCtx(uint reserved, out IBindCtx context);

    public static object FindDte(int ownedIdePid, int version)
    {
        var exactName = "VisualStudio.DTE." + version + ".0:" + ownedIdePid;
        IBindCtx context;
        Marshal.ThrowExceptionForHR(CreateBindCtx(0, out context));
        IRunningObjectTable table;
        context.GetRunningObjectTable(out table);
        IEnumMoniker entries;
        table.EnumRunning(out entries);
        var moniker = new IMoniker[1];
        while (entries.Next(1, moniker, IntPtr.Zero) == 0)
        {
            string name;
            try { moniker[0].GetDisplayName(context, null, out name); }
            catch (UnauthorizedAccessException) { continue; }
            if (name.TrimStart('!') != exactName) continue;
            object target;
            table.GetObject(moniker[0], out target);
            return target;
        }
        return null;
    }

    public static void Attach(object automation, int ownedPid, string ownedExecutable, int hitCount)
    {
        var debugger = (Debugger2)((DTE2)automation).Debugger;
        var transport = debugger.Transports.Item("default");
        Engine desktop = null;
        foreach (Engine engine in transport.Engines)
        {
            if (engine.Name.StartsWith("Managed", StringComparison.OrdinalIgnoreCase) &&
                engine.Name.IndexOf(".NET Framework 4", StringComparison.OrdinalIgnoreCase) >= 0)
                desktop = engine;
        }
        if (desktop == null) throw new InvalidOperationException("The managed .NET Framework 4.x debugging engine is unavailable.");

        foreach (Process2 target in debugger.LocalProcesses)
        {
            if (target.ProcessID != ownedPid || !string.Equals(target.Name, ownedExecutable, StringComparison.OrdinalIgnoreCase)) continue;
            target.Attach2(desktop);
            if (!target.IsBeingDebugged || debugger.DebuggedProcesses.Count != 1)
                throw new InvalidOperationException("The debugger did not attach exclusively to the owned host.");
            var breakpoint = debugger.Breakpoints.Add(
                Function: "CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects.ObjectOperations.ProjectResultantEnabled",
                HitCount: hitCount, HitCountType: dbgHitCountType.dbgHitCountTypeEqual);
            if (breakpoint.Count != 1 || breakpoint.Item(1).HitCountTarget != hitCount)
                throw new InvalidOperationException("The expected resultant-projection breakpoint did not register.");
            return;
        }
        throw new InvalidOperationException("The owned host is absent from the local process list.");
    }
}
