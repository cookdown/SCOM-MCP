using System;
using System.Security;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Alerts;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

internal sealed class ActionSubmissionMutex : IDisposable
{
    private readonly Mutex _mutex;

    private ActionSubmissionMutex(Mutex mutex) => _mutex = mutex;

    internal static ActionSubmissionMutex? TryAcquire(Guid group, ExecuteActionRequest request, Guid? selectedEvent)
    {
        using var identity = WindowsIdentity.GetCurrent();
        var owner = identity.User;
        if (owner is null)
        {
            return null;
        }

        var security = new MutexSecurity();
        security.AddAccessRule(new MutexAccessRule(owner, MutexRights.FullControl, AccessControlType.Allow));
        var name = FormattableString.Invariant(
            $@"Global\Cookdown.Scom.Mcp.Action.{group:N}.{request.Kind}.{request.ActionId:N}.{request.ObjectId:N}.{selectedEvent:N}");
        Mutex? mutex = null;
        try
        {
            mutex = new Mutex(false, name, out _, security);
            if (mutex.WaitOne(0))
            {
                var acquired = new ActionSubmissionMutex(mutex);
                mutex = null;
                return acquired;
            }
        }
        catch (AbandonedMutexException)
        {
            mutex?.ReleaseMutex();
        }
        catch (Exception error) when (error is UnauthorizedAccessException or SecurityException or WaitHandleCannotBeOpenedException)
        {
        }
        finally
        {
            mutex?.Dispose();
        }

        return null;
    }

    public void Dispose()
    {
        _mutex.ReleaseMutex();
        _mutex.Dispose();
    }
}
