namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>
/// The shipped connection-recovery limits (story 028, FR-003 and FR-012). Each value is defined
/// only here; the recovery code, its error text and its stderr lines read it. There is no per-call
/// override; a deployment setting waits for the persistent-configuration story.
/// </summary>
internal static class ConnectionLimits
{
    /// <summary>
    /// The deadline for each reconnect attempt: the call-start check and the in-place reconnect
    /// share one window, and the full reconnect gets one more, so a recovery takes at most twice this.
    /// The SDK call itself can't be cancelled; the deadline stops the wait.
    /// </summary>
    internal const int ReconnectAttemptSeconds = 30;

    /// <summary>
    /// The pause between in-place <c>Reconnect()</c> tries while SCOM still reports the connection
    /// lost, for example while the Data Access service is starting.
    /// </summary>
    internal const int InPlaceRetrySeconds = 2;
}
