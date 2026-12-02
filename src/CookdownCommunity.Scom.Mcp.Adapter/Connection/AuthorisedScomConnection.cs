using System;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.CompilerServices;
using System.Runtime.ExceptionServices;
using System.Security;
using System.Threading;
using System.Threading.Tasks;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Configuration;
using Microsoft.EnterpriseManagement;

namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>
/// Holds one authorised connection to a SCOM management group. Validation and connect both
/// happen on the first <see cref="UseManagementGroup{T}(Func{ManagementGroupConnection, T})"/>
/// call, never in the constructor, so that every failure surfaces inside the calling tool's <c>try</c>.
/// </summary>
/// <remarks>
/// Story 028: every call checks the held connection lazily and recovers a lost one, first in place
/// on the same SDK group and then with one full reconnect, under the same identity. Each restored
/// connection is a new <see cref="ManagementGroupConnection"/>, so every area's cache and saved
/// cursor goes with the old one. Recovery holds <see cref="_connectLock"/>, so concurrent callers
/// share one recovery.
/// </remarks>
internal sealed class AuthorisedScomConnection : IAuthorisedScomConnection
{
    private const string UserNameVariable = "SCOM_USERNAME";
    private const string PasswordVariable = "SCOM_PASSWORD";
    private const string CredentialTargetVariable = "SCOM_CREDENTIAL_TARGET";
    private const string LogPrefix = "cookdown-scom-mcp: ";

    /// <summary>
    /// The Windows Credential Manager entry read when <c>SCOM_CREDENTIAL_TARGET</c> is unset.
    /// </summary>
    internal const string DefaultCredentialTarget = "cookdown-scom-mcp";

    private static readonly TimeSpan AttemptDeadline = TimeSpan.FromSeconds(ConnectionLimits.ReconnectAttemptSeconds);
    private static readonly TimeSpan RetryPause = TimeSpan.FromSeconds(ConnectionLimits.InPlaceRetrySeconds);

    /// <summary>The wrapper the current call started with, for the first-chance observer (research R2).</summary>
    private static readonly AsyncLocal<ManagementGroupConnection?> Scope = new();

    [ThreadStatic]
    private static bool t_observing;

    private static int s_observerRegistered;

    private readonly ScomConnectionOptions _options;
    private readonly object _connectLock = new object();

    private volatile ManagementGroupConnection? _connection;
    private volatile bool _disposed;

    // Guarded by _connectLock.
    private SecureString? _heldPassword;
    private string? _pinnedIdentity;
    private string? _failedMessage;
    private string? _credentialSource;

    // Moves on every publish and every failed connect or recovery, so a caller that waited on the
    // lock can tell that an outcome arrived after it looked (FR-010).
    private int _generation;

    private int _reconnects;
    private volatile ReconnectRecord? _lastReconnect;

    /// <summary>Stores the options only. Nothing here throws or connects.</summary>
    public AuthorisedScomConnection(ScomConnectionOptions options)
    {
        _options = options;
        RegisterObserver();
    }

    public int Reconnects => Volatile.Read(ref _reconnects);

    public ReconnectRecord? LastReconnect => _lastReconnect;

    public T UseManagementGroup<T>(Func<ManagementGroupConnection, T> callback) => Run(callback, write: false);

    public T UseManagementGroupForWrite<T>(Func<ManagementGroupConnection, T> callback) => Run(callback, write: true);

    public T? UseManagementGroup<T>(Func<ManagementGroupConnection, T> callback, bool existingOnly) where T : class
    {
        if (!existingOnly)
        {
            return UseManagementGroup(callback);
        }

        var held = _connection;
        if (held is null || _disposed)
        {
            return null;
        }

        // A cursor resume: recover a failed connection first, so the resume meets the restored
        // wrapper and its unavailable-cursor error (FR-006). Never run twice.
        return InScope(CheckAtStart(held), callback);
    }

    private T Run<T>(Func<ManagementGroupConnection, T> callback, bool write)
    {
        if (_disposed)
        {
            throw new ObjectDisposedException(nameof(AuthorisedScomConnection));
        }

        var generation = Volatile.Read(ref _generation);
        var held = _connection;
        var connection = held is null ? ConnectWhenNoneHeld(generation) : CheckAtStart(held);

        T result;
        try
        {
            result = InScope(connection, callback);
        }
        catch (Exception error) when (ConnectionFailure.IsLost(error) || connection.Suspect is not null)
        {
            var cause = connection.Suspect ?? error;
            if (write)
            {
                // FR-008: never sent again. Recover for the next call and return this failure. A raw
                // lost-connection error becomes the connection's own error. A write's own outcome
                // error passes through: an alert update's "may or may not have been stored" or
                // "nothing was stored". Both hold the lost error inside, so test their types first.
                RecoverQuietly(connection, cause);
                if (error is not (WriteOutcomeUnknownException or ScomConnectionLostException) && ConnectionFailure.IsLost(error))
                {
                    throw new ScomConnectionLostException(
                        "The SCOM connection was lost during the call, which is not run again: " + Sentence(error.Message) +
                        " The next call will try again.", error);
                }

                throw;
            }

            // FR-009: a read runs once more on the restored connection.
            return RunAgain(Recover(connection, cause, "during the call", Stopwatch.StartNew()), callback);
        }

        if (connection.Suspect is Exception seen)
        {
            if (write)
            {
                RecoverQuietly(connection, seen);
                return result;
            }

            // An area turned the lost connection into a partial result: discard it and read again.
            return RunAgain(Recover(connection, seen, "during the call", Stopwatch.StartNew()), callback);
        }

        return result;
    }

    /// <summary>
    /// FR-009's one further run. If it meets a lost connection too, the call returns an error and no
    /// partial result; the suspect mark stays, so the next call recovers.
    /// </summary>
    private static T RunAgain<T>(ManagementGroupConnection restored, Func<ManagementGroupConnection, T> callback)
    {
        T again;
        try
        {
            again = InScope(restored, callback);
        }
        catch (Exception error) when (ConnectionFailure.IsLost(error) || restored.Suspect is not null)
        {
            throw LostAgain(restored.Suspect ?? error);
        }

        if (restored.Suspect is Exception seen)
        {
            throw LostAgain(seen);
        }

        return again;
    }

    private static ScomConnectionLostException LostAgain(Exception cause)
    {
        Log("SCOM connection lost again while a read ran a second time: " + ConnectionFailure.Describe(cause) + Origin(cause) + ".");
        return new ScomConnectionLostException(
            "The SCOM connection was restored, then lost again while the call ran a second time. The next call will try again.", cause);
    }

    private static T InScope<T>(ManagementGroupConnection connection, Func<ManagementGroupConnection, T> callback)
    {
        var prior = Scope.Value;
        Scope.Value = connection;
        try
        {
            return callback(connection);
        }
        finally
        {
            Scope.Value = prior;
        }
    }

    /// <summary>
    /// FR-001: the call-start check. A suspect mark left by an earlier call, or the held connection
    /// reporting not connected, starts recovery. The check shares the in-place window (research R4).
    /// </summary>
    private ManagementGroupConnection CheckAtStart(ManagementGroupConnection held)
    {
        var window = Stopwatch.StartNew();
        if (held.Suspect is Exception suspect)
        {
            return Recover(held, suspect, "by an earlier call", window);
        }

        var check = Task.Run(() => held.IsConnected);
        if (!Finished(check, AttemptDeadline))
        {
            // The check still runs on the held group, so the group is disposed only once it finishes.
            return Recover(held, null, "at call start: the connection check did not answer within " + Seconds(ConnectionLimits.ReconnectAttemptSeconds), window,
                abandoned: check.ContinueWith(late => late.Exception, TaskScheduler.Default));
        }

        if (check.IsFaulted)
        {
            var error = Unwrap(check.Exception!);
            return Recover(held, error, "at call start: the connection check failed", window);
        }

        return check.Result ? held : Recover(held, null, "at call start: the connection reported not connected", window);
    }

    /// <summary>
    /// FR-003 and FR-010: one recovery at a time. A caller whose connection was already replaced
    /// uses the replacement, or returns the failed recovery's error.
    /// </summary>
    private ManagementGroupConnection Recover(ManagementGroupConnection seen, Exception? cause, string where, Stopwatch window, Task? abandoned = null)
    {
        // Read before waiting: only an outcome that arrives while this caller waits is shared.
        var generation = Volatile.Read(ref _generation);
        lock (_connectLock)
        {
            if (_disposed)
            {
                throw new ObjectDisposedException(nameof(AuthorisedScomConnection));
            }

            var current = _connection;
            if (!ReferenceEquals(current, seen))
            {
                if (current is not null)
                {
                    return current;
                }

                // The recovery this caller waited for failed: share its outcome (FR-010). A failure
                // from before this caller looked is not shared: the next call tries again (FR-004).
                if (generation != Volatile.Read(ref _generation) && _failedMessage is not null)
                {
                    throw new ScomConnectionLostException(_failedMessage);
                }

                return ConnectLocked();
            }

            var clock = Stopwatch.StartNew();
            Log("SCOM connection failure found " + where + (cause is null ? string.Empty : ": " + ConnectionFailure.Describe(cause) + Origin(cause)) + ".");

            Task? inPlace = null;
            ManagementGroupConnection? restored = null;
            if (ConnectionFailure.IsDisposal(cause))
            {
                Log("SCOM in-place reconnect skipped: the SDK group was disposed.");
            }
            else
            {
                restored = TryInPlace(seen, window, out inPlace);
            }

            var pending = abandoned is null ? inPlace : inPlace is null ? abandoned : Task.WhenAll(abandoned, inPlace);

            if (restored is not null)
            {
                restored.TakeOwnership();
                seen.Retire();
                Publish(restored, ReconnectRecord.InPlaceKind);
                Log("SCOM connection restored in place after " + Milliseconds(clock) + "; every area's cache and saved cursor was dropped.");
                return restored;
            }

            // The full reconnect: discard the old connection and its group, then connect as the first connect does.
            _connection = null;
            if (pending is null)
            {
                seen.Dispose();
                DisposeHeldPassword();
            }
            else
            {
                // A connection check or Reconnect() abandoned at its deadline is still running on the old group:
                // the group and its password are disposed only once it finishes, and a channel it opens late goes with them.
                var group = seen.Group;
                var password = _heldPassword;
                _heldPassword = null;
                seen.Retire();
                pending.ContinueWith(_ =>
                {
                    try
                    {
                        group.Dispose();
                    }
                    catch (Exception)
                    {
                        // Disposing a broken connection commonly throws.
                    }

                    password?.Dispose();
                }, TaskScheduler.Default);
            }

            Log("SCOM connection discarded for a full reconnect; every area's cache and saved cursor was dropped.");

            try
            {
                var full = ConnectBounded();
                RequirePinnedIdentity(full);
                Publish(full, ReconnectRecord.FullKind);
                Log("SCOM connection restored by a full reconnect after " + Milliseconds(clock) + ".");
                return full;
            }
            catch (Exception error)
            {
                throw Unrestored(error, clock);
            }
        }
    }

    /// <summary>
    /// FR-004's error for a full reconnect that failed. An identity refusal (FR-011) is returned on
    /// its own: the next call tries again, but it needs the credential put right first.
    /// </summary>
    private ScomConnectionLostException Unrestored(Exception error, Stopwatch clock)
    {
        var message = error is IdentityRefusedException ? error.Message : LostMessage(error.Message);
        RecordFailure(message);
        Log("SCOM connection could not be restored after " + Milliseconds(clock) + ": " + error.GetType().Name + ". The next call will try again.");
        return new ScomConnectionLostException(message, error);
    }

    private void RecoverQuietly(ManagementGroupConnection connection, Exception cause)
    {
        try
        {
            Recover(connection, cause, "during a write", Stopwatch.StartNew());
        }
        catch (Exception)
        {
            // The write's own failure is what the caller gets; the next call tries again.
        }
    }

    /// <summary>
    /// The in-place step (FR-003, research R3 and R4): <c>Reconnect()</c> on the held group, tried
    /// again while SCOM reports the connection lost, until it succeeds or the window ends. A
    /// candidate wrapper over the same group never owns it until it is published, so a candidate that
    /// times out or fails the identity check is dropped without disposing the group.
    /// </summary>
    private ManagementGroupConnection? TryInPlace(ManagementGroupConnection seen, Stopwatch window, out Task? pending)
    {
        pending = null;
        var group = seen.Group;
        var server = seen.ManagementServer;

        for (var tries = 1; ; tries++)
        {
            var remaining = AttemptDeadline - window.Elapsed;
            // A retry that can't finish inside the window is not started.
            if (remaining <= (tries == 1 ? TimeSpan.Zero : RetryPause))
            {
                Log("SCOM in-place reconnect did not succeed within " + Seconds(ConnectionLimits.ReconnectAttemptSeconds) + " (" + (tries - 1).ToString(CultureInfo.InvariantCulture) + " tries).");
                return null;
            }

            var attempt = Task.Run<ManagementGroupConnection?>(() =>
            {
                group.Reconnect();
                // FR-003: the reconnect succeeds only when the group then reports connected. A disposed
                // group reads connected too, which is why a disposal skips this step (research R1).
                if (!group.IsConnected)
                {
                    return null;
                }

                // The constructor reads the group name and GetUserName() again (FR-011).
                return new ManagementGroupConnection(group, server, ownsGroup: false);
            });

            if (!Finished(attempt, remaining))
            {
                pending = attempt.ContinueWith(late => late.Exception, TaskScheduler.Default);
                Log("SCOM in-place reconnect did not answer within " + Seconds(ConnectionLimits.ReconnectAttemptSeconds) + ".");
                return null;
            }

            if (attempt.IsFaulted && !IsRetryable(Unwrap(attempt.Exception!)))
            {
                Log("SCOM in-place reconnect failed: " + Unwrap(attempt.Exception!).GetType().Name + ".");
                return null;
            }

            if (attempt.IsFaulted || attempt.Result is null)
            {
                // SCOM still reports the connection lost: pause, then try again inside the window.
                var pause = AttemptDeadline - window.Elapsed;
                if (pause > RetryPause)
                {
                    pause = RetryPause;
                }

                if (pause > TimeSpan.Zero)
                {
                    Thread.Sleep(pause);
                }

                continue;
            }

            var candidate = attempt.Result;
            if (!IdentityMatches(candidate))
            {
                Log("SCOM in-place reconnect refused: SCOM reported identity '" + candidate.Identity + "', not '" + _pinnedIdentity + "'.");
                return null;
            }

            Log("SCOM in-place reconnect succeeded on try " + tries.ToString(CultureInfo.InvariantCulture) + ".");
            return candidate;
        }
    }

    private ManagementGroupConnection ConnectWhenNoneHeld(int generation)
    {
        lock (_connectLock)
        {
            if (_disposed)
            {
                throw new ObjectDisposedException(nameof(AuthorisedScomConnection));
            }

            if (_connection is ManagementGroupConnection current)
            {
                return current;
            }

            // A connect or recovery failed while this caller waited: share that outcome (FR-010).
            if (generation != Volatile.Read(ref _generation) && _failedMessage is not null)
            {
                throw new ScomConnectionLostException(_failedMessage);
            }

            return ConnectLocked();
        }
    }

    /// <summary>
    /// Connects when no connection is held. The process's first connect pins the identity, as
    /// before story 028. A connect after a failed recovery is a full reconnect: bounded, counted and
    /// checked against the pinned identity (research R5).
    /// </summary>
    private ManagementGroupConnection ConnectLocked()
    {
        if (_pinnedIdentity is null)
        {
            var server = Validate(_options, out var credential);
            // stdout is the protocol channel. Names the source, never its contents.
            Log("SCOM credential from " + credential.Source);
            ManagementGroupConnection first;
            try
            {
                first = Connect(server, credential);
            }
            catch
            {
                // A failed attempt keeps nothing; the next call resolves the source again.
                credential.Password?.Dispose();
                throw;
            }

            _heldPassword = credential.Password;
            _pinnedIdentity = first.Identity;
            _connection = first;
            return first;
        }

        var clock = Stopwatch.StartNew();
        try
        {
            var full = ConnectBounded();
            RequirePinnedIdentity(full);
            Publish(full, ReconnectRecord.FullKind);
            Log("SCOM connection restored by a full reconnect after " + Milliseconds(clock) + ".");
            return full;
        }
        catch (Exception error)
        {
            throw Unrestored(error, clock);
        }
    }

    private void RecordFailure(string message)
    {
        _failedMessage = message;
        Interlocked.Increment(ref _generation);
    }

    /// <summary>
    /// Validate and Connect exactly as the first connect does, on a pool thread, waited for at most
    /// the attempt deadline. A group that connects after its deadline is disposed and never used.
    /// </summary>
    private ManagementGroupConnection ConnectBounded()
    {
        _credentialSource = null;
        var server = Validate(_options, out var credential);
        _credentialSource = credential.Source;
        Log("SCOM credential from " + credential.Source);

        var attempt = Task.Run(() => Connect(server, credential));
        if (!Finished(attempt, AttemptDeadline))
        {
            attempt.ContinueWith(late =>
            {
                if (late.Status == TaskStatus.RanToCompletion)
                {
                    late.Result.Dispose();
                }

                credential.Password?.Dispose();
            }, TaskScheduler.Default);
            Log("SCOM full reconnect did not answer within " + Seconds(ConnectionLimits.ReconnectAttemptSeconds) + "; a late connection will be discarded.");
            throw new TimeoutException("the reconnect did not finish within " + Seconds(ConnectionLimits.ReconnectAttemptSeconds));
        }

        if (attempt.IsFaulted)
        {
            credential.Password?.Dispose();
            ExceptionDispatchInfo.Capture(Unwrap(attempt.Exception!)).Throw();
        }

        _heldPassword = credential.Password;
        return attempt.Result;
    }

    private void Publish(ManagementGroupConnection connection, string kind)
    {
        _connection = connection;
        _failedMessage = null;
        Interlocked.Increment(ref _generation);
        Interlocked.Increment(ref _reconnects);
        _lastReconnect = new ReconnectRecord(DateTime.UtcNow, kind);
    }

    private bool IdentityMatches(ManagementGroupConnection connection) =>
        string.Equals(connection.Identity, _pinnedIdentity, StringComparison.OrdinalIgnoreCase);

    /// <summary>FR-011: a full reconnect under another identity is discarded.</summary>
    private void RequirePinnedIdentity(ManagementGroupConnection connection)
    {
        if (IdentityMatches(connection))
        {
            return;
        }

        Log("SCOM reconnect refused: SCOM reported identity '" + connection.Identity + "', not '" + _pinnedIdentity + "'.");
        _connection = null;
        connection.Dispose();
        DisposeHeldPassword();
        throw new IdentityRefusedException(
            "SCOM reported the identity '" + connection.Identity + "' after reconnecting, not '" + _pinnedIdentity +
            "', the identity this server first connected as, so the connection was discarded. Point the credential back at '" +
            _pinnedIdentity + "' before the next call, or restart the server to connect as another account.");
    }

    private string LostMessage(string? reason) =>
        "The SCOM connection was lost and could not be restored: " + Sentence(reason) +
        (_credentialSource is null ? string.Empty : " It used the credential from " + _credentialSource + ".") +
        " The next call will try again.";

    private static string Sentence(string? reason)
    {
        var text = string.IsNullOrWhiteSpace(reason) ? "no reason was given" : reason!.Trim();
        return text.EndsWith(".", StringComparison.Ordinal) ? text : text + ".";
    }

    private void DisposeHeldPassword()
    {
        _heldPassword?.Dispose();
        _heldPassword = null;
    }

    private static void RegisterObserver()
    {
        if (Interlocked.Exchange(ref s_observerRegistered, 1) == 0)
        {
            AppDomain.CurrentDomain.FirstChanceException += OnFirstChanceException;
        }
    }

    /// <summary>
    /// Research R2: many Adapter catch sites turn SDK exceptions into partial results, so a lost
    /// connection thrown on a thread inside a call's scope marks that call's wrapper suspect.
    /// </summary>
    private static void OnFirstChanceException(object? sender, FirstChanceExceptionEventArgs e)
    {
        if (t_observing)
        {
            return;
        }

        var scope = Scope.Value;
        if (scope is null || scope.Suspect is not null)
        {
            return;
        }

        t_observing = true;
        try
        {
            if (ConnectionFailure.IsLost(e.Exception))
            {
                scope.MarkSuspect(e.Exception);
            }
        }
        finally
        {
            t_observing = false;
        }
    }

    /// <summary>SCOM still reports the connection lost, and the group was not disposed.</summary>
    private static bool IsRetryable(Exception error) => ConnectionFailure.IsLost(error) && !ConnectionFailure.IsDisposal(error);

    private static bool Finished(Task task, TimeSpan timeout)
    {
        try
        {
            return task.Wait(timeout);
        }
        catch (AggregateException)
        {
            return true;
        }
    }

    private static Exception Unwrap(AggregateException error) => error.InnerExceptions.Count == 1 ? error.InnerExceptions[0] : error;

    private static string Origin(Exception error)
    {
        var site = error.TargetSite;
        return site?.DeclaringType is null ? string.Empty : " in " + site.DeclaringType.Name + "." + site.Name;
    }

    private static string Seconds(int value) => value.ToString(CultureInfo.InvariantCulture) + " seconds";

    private static string Milliseconds(Stopwatch clock) => clock.ElapsedMilliseconds.ToString(CultureInfo.InvariantCulture) + " ms";

    /// <summary>stdout is the protocol channel, so every line goes to stderr. Never a secret.</summary>
    private static void Log(string line) => Console.Error.WriteLine(LogPrefix + line);

    /// <summary>
    /// Checks configuration before any connect and picks exactly one credential source, at
    /// connect time: <c>SCOM_USERNAME</c> and <c>SCOM_PASSWORD</c> when either is set (the test
    /// path), otherwise the Credential Manager entry, otherwise this Windows account. The
    /// source is never switched in response to a failed connect: each attempt resolves the configuration as it stands. Its contents are never echoed.
    /// </summary>
    private static string Validate(ScomConnectionOptions options, out ScomCredential credential)
    {
        var server = options?.ManagementServer;

        if (string.IsNullOrWhiteSpace(server))
        {
            throw new InvalidOperationException(
                "The SCOM management server is not set. Set Scom:ManagementServer in appsettings.json beside the exe, " +
                "the SCOM_SERVER or SCOM_Scom__ManagementServer environment variable, or the --Scom:ManagementServer=<name> launch argument.");
        }

        var userName = Environment.GetEnvironmentVariable(UserNameVariable);
        var password = Environment.GetEnvironmentVariable(PasswordVariable);

        var hasUserName = !string.IsNullOrEmpty(userName);
        var hasPassword = !string.IsNullOrEmpty(password);

        if (hasUserName && !hasPassword)
        {
            throw new InvalidOperationException(
                "SCOM_USERNAME is set but SCOM_PASSWORD is not. Set both, or neither to use Credential Manager or this Windows account.");
        }

        if (hasPassword && !hasUserName)
        {
            throw new InvalidOperationException(
                "SCOM_PASSWORD is set but SCOM_USERNAME is not. Set both, or neither to use Credential Manager or this Windows account.");
        }

        if (hasUserName)
        {
            if (userName!.IndexOf('\\') < 0)
            {
                throw new InvalidOperationException("SCOM_USERNAME must be in DOMAIN\\user form.");
            }

            var securePassword = new SecureString();
            foreach (var c in password!)
            {
                securePassword.AppendChar(c);
            }

            securePassword.MakeReadOnly();
            credential = new ScomCredential("SCOM_USERNAME and SCOM_PASSWORD", userName, securePassword);
            return server!;
        }

        var configuredTarget = Environment.GetEnvironmentVariable(CredentialTargetVariable);
        var explicitTarget = !string.IsNullOrWhiteSpace(configuredTarget);
        var target = explicitTarget ? configuredTarget!.Trim() : DefaultCredentialTarget;
        // Only the unconfigured default may treat a missing vault as "no entry": a named target
        // must exist, so the server never silently runs as a different identity.
        var stored = WindowsCredentialStore.Read(target, noVaultMeansAbsent: !explicitTarget);

        if (stored is null)
        {
            if (explicitTarget)
            {
                throw new InvalidOperationException(
                    $"No Windows Credential Manager entry named '{target}' was found for this Windows account. " +
                    $"Save the SCOM account with: cmdkey /generic:{target} /user:DOMAIN\\user /pass " +
                    "(it prompts for the password), or unset SCOM_CREDENTIAL_TARGET to connect as this Windows account.");
            }

            credential = new ScomCredential("this Windows account", null, null);
            return server!;
        }

        if (stored.UserName.IndexOf('\\') <= 0 || stored.UserName.IndexOf('\\') == stored.UserName.Length - 1)
        {
            stored.Password.Dispose();
            throw new InvalidOperationException(
                $"The Windows Credential Manager entry '{target}' must hold a username in DOMAIN\\user form.");
        }

        credential = new ScomCredential($"Credential Manager entry '{target}'", stored.UserName, stored.Password);
        return server!;
    }

    /// <summary>
    /// Not inlined: the SCOM SDK assembly loads when this method is JIT-compiled, and a missing
    /// SDK must fail here, inside the caller's <c>try</c>.
    /// </summary>
    [MethodImpl(MethodImplOptions.NoInlining)]
    private static ManagementGroupConnection Connect(string server, ScomCredential credential)
    {
        var settings = new ManagementGroupConnectionSettings(server);

        if (credential.UserName is not null && credential.Password is not null)
        {
            var separator = credential.UserName.IndexOf('\\');
            settings.Domain = credential.UserName.Substring(0, separator);
            settings.UserName = credential.UserName.Substring(separator + 1);
            settings.Password = credential.Password;
        }

        // The constructor connects.
        var group = new ManagementGroup(settings);

        try
        {
            return new ManagementGroupConnection(group, server, ownsGroup: true);
        }
        catch
        {
            group.Dispose();
            throw;
        }
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;

        ManagementGroupConnection? connected;

        // Under the lock, or an attempt in flight publishes a live connection after shutdown.
        lock (_connectLock)
        {
            connected = _connection;
            _connection = null;
            connected?.Dispose();
            DisposeHeldPassword();
        }
    }

    /// <summary>FR-011: a reconnect that came back under another identity. Its message names both.</summary>
    private sealed class IdentityRefusedException : InvalidOperationException
    {
        public IdentityRefusedException(string message)
            : base(message)
        {
        }
    }

    /// <summary>
    /// The one identity a connect attempt uses. A null username means this Windows account.
    /// </summary>
    private sealed class ScomCredential
    {
        public ScomCredential(string source, string? userName, SecureString? password)
        {
            Source = source;
            UserName = userName;
            Password = password;
        }

        /// <summary>Where the credential came from, for the stderr line. Never its contents.</summary>
        public string Source { get; }

        public string? UserName { get; }

        public SecureString? Password { get; }
    }
}
