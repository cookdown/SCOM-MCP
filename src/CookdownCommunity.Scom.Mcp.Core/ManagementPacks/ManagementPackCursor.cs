using System;

namespace CookdownCommunity.Scom.Mcp.Core.ManagementPacks;

/// <summary>Wire format for opaque management pack continuation positions.</summary>
public static class ManagementPackCursor
{
    private const string Prefix = "mp1_";
    private const int TokenLength = 32;

    public static string Encode(Guid token) => Prefix + token.ToString("N");

    public static bool TryDecode(string cursor, out Guid token)
    {
        token = Guid.Empty;
        return cursor.Length == Prefix.Length + TokenLength &&
            cursor.StartsWith(Prefix, StringComparison.Ordinal) &&
            Guid.TryParseExact(cursor.Substring(Prefix.Length), "N", out token);
    }
}
