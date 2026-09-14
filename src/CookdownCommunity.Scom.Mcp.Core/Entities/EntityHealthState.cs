namespace CookdownCommunity.Scom.Mcp.Core.Entities;

/// <summary>
/// Matches the SDK's numeric values.
/// </summary>
/// <remarks>
/// SCOM's own names, not the console's colours, so that a value round-trips unchanged.
/// <see cref="Success"/> is the green tick, <see cref="Warning"/> the yellow triangle and
/// <see cref="Error"/> the red cross — the console calls that last one "Critical".
/// <see cref="Uninitialized"/> means no monitor has yet reported, which is the normal state
/// for a freshly discovered object and a common cause of "why is this not alerting".
/// </remarks>
public enum EntityHealthState
{
    Uninitialized = 0,
    Success = 1,
    Warning = 2,
    Error = 3,
}
