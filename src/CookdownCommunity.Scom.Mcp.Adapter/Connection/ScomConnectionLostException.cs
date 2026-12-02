using System;

namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>
/// Story 028: the connection's own error when a lost SCOM connection could not be restored
/// (FR-004), was restored and lost again (FR-009), or came back under another identity (FR-011).
/// Its message is written for the caller and never holds a secret, so a tool that hides other
/// exceptions behind generic text returns this one as it is.
/// </summary>
public sealed class ScomConnectionLostException : InvalidOperationException
{
    internal ScomConnectionLostException(string message)
        : base(message)
    {
    }

    internal ScomConnectionLostException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
