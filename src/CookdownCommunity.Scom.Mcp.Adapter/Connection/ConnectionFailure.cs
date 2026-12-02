using System;
using System.Diagnostics;

namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>
/// Decides whether an exception means the connection to the SDK service is gone (story 028,
/// FR-002, research R1). Types are compared by full name, so the check never loads the SDK and can
/// run inside the first-chance exception handler. It never throws.
/// </summary>
internal static class ConnectionFailure
{
    private const string ServerDisconnected = "Microsoft.EnterpriseManagement.Common.ServerDisconnectedException";
    private const string ServiceNotRunning = "Microsoft.EnterpriseManagement.Common.ServiceNotRunningException";
    private const string Container = "Microsoft.EnterpriseManagement.ContainerException";
    private const string SdkAssemblyPrefix = "Microsoft.EnterpriseManagement";

    /// <summary>
    /// True when <paramref name="error"/> or one of its inner exceptions says the connection is
    /// lost: <c>ServiceNotRunningException</c>; <c>ServerDisconnectedException</c>, unless its
    /// innermost exception is exactly an <see cref="InvalidOperationException"/> (a SCOM refusal on a
    /// live connection; a subclass such as <see cref="ObjectDisposedException"/> is still lost); the SDK's <c>ContainerException</c> on a disposed group; and an
    /// <see cref="ObjectDisposedException"/> or WCF communication fault raised in an SDK frame.
    /// Anything else, cancellation and a tool's own deadline included, is not lost.
    /// </summary>
    internal static bool IsLost(Exception? error)
    {
        try
        {
            for (var current = error; current is not null; current = current.InnerException)
            {
                if (current is OperationCanceledException or TimeoutException)
                {
                    return false;
                }

                var name = current.GetType().FullName;
                switch (name)
                {
                    case ServiceNotRunning:
                    case Container:
                        return true;
                    case ServerDisconnected:
                        return Innermost(current).GetType() != typeof(InvalidOperationException);
                }

                if (IsCommunicationFault(current) || current is ObjectDisposedException)
                {
                    if (RaisedInSdk(current))
                    {
                        return true;
                    }
                }
            }
        }
        catch
        {
            // Never let classification fail a call or re-enter the first-chance handler.
        }

        return false;
    }

    /// <summary>
    /// True when the lost connection is a disposed SDK group (<c>ContainerException</c>, or an
    /// <see cref="ObjectDisposedException"/> raised in an SDK frame). <c>Reconnect()</c> on a disposed
    /// group returns and its identity still reads, but its service areas stay empty (Fast Lab,
    /// 2026-11-23), so recovery goes straight to a full reconnect.
    /// </summary>
    internal static bool IsDisposal(Exception? error)
    {
        try
        {
            for (var current = error; current is not null; current = current.InnerException)
            {
                if (current.GetType().FullName == Container || (current is ObjectDisposedException && RaisedInSdk(current)))
                {
                    return true;
                }
            }
        }
        catch
        {
            // Never let classification fail a call.
        }

        return false;
    }

    /// <summary>A short label for stderr: the outermost type name and, when different, the one that decided.</summary>
    internal static string Describe(Exception error)
    {
        var decided = error;
        for (var current = error; current is not null; current = current.InnerException)
        {
            if (IsLost(current) && (current.InnerException is null || !IsLost(current.InnerException)))
            {
                decided = current;
                break;
            }
        }

        return ReferenceEquals(decided, error) ? error.GetType().Name : error.GetType().Name + " (" + decided.GetType().Name + ")";
    }

    private static Exception Innermost(Exception error)
    {
        var current = error;
        while (current.InnerException is not null)
        {
            current = current.InnerException;
        }

        return current;
    }

    private static bool IsCommunicationFault(Exception error)
    {
        for (var type = error.GetType(); type is not null; type = type.BaseType)
        {
            if (type.FullName == "System.ServiceModel.CommunicationException")
            {
                return true;
            }
        }

        return false;
    }

    /// <summary>
    /// True when the exception was thrown in an SDK method, or has passed through one. At first
    /// chance only the throwing frame is known, so the observer sees an SDK throw but not a WCF fault
    /// thrown below the SDK; the catch filter, which sees the frames the exception passed through,
    /// sees both (research R2).
    /// </summary>
    private static bool RaisedInSdk(Exception error)
    {
        if (IsSdkMethod(error.TargetSite))
        {
            return true;
        }

        var frames = new StackTrace(error, false).GetFrames();
        if (frames is null)
        {
            return false;
        }

        foreach (var frame in frames)
        {
            if (IsSdkMethod(frame.GetMethod()))
            {
                return true;
            }
        }

        return false;
    }

    private static bool IsSdkMethod(System.Reflection.MethodBase? method)
    {
        var assembly = method?.DeclaringType?.Assembly.GetName().Name;
        return assembly is not null && assembly.StartsWith(SdkAssemblyPrefix, StringComparison.Ordinal);
    }
}
