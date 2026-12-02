using System;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using CookdownCommunity.Scom.Mcp.Core.Alerts;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

internal sealed class ActionPreviewProtection
{
    private readonly byte[] _purpose;

    internal ActionPreviewProtection(string endpoint, string account)
    {
        using var identity = new MemoryStream();
        using var writer = new BinaryWriter(identity, Encoding.UTF8, leaveOpen: true);
        writer.Write("Cookdown.Scom.Mcp/scom_execute_action/v1");
        writer.Write(endpoint);
        writer.Write(account);
        using var hash = SHA256.Create();
        _purpose = hash.ComputeHash(identity.ToArray());
    }

    internal ActionPreviewToken Issue(ExecuteActionRequest request, Guid? selectedEvent, DateTime nowUtc)
    {
        var binding = Binding(request, selectedEvent);
        var plaintext = new byte[sizeof(long) + binding.Length];
        Buffer.BlockCopy(BitConverter.GetBytes(nowUtc.Ticks), 0, plaintext, 0, sizeof(long));
        Buffer.BlockCopy(binding, 0, plaintext, sizeof(long), binding.Length);
        try
        {
            return new ActionPreviewToken(
                Convert.ToBase64String(ProtectedData.Protect(plaintext, _purpose, DataProtectionScope.CurrentUser)),
                nowUtc.AddMinutes(ActionExecutionLimits.PreviewMinutes));
        }
        finally
        {
            Array.Clear(plaintext, 0, plaintext.Length);
        }
    }

    internal DateTime? ReadBoundIssueTime(string token, ExecuteActionRequest request)
    {
        byte[] plaintext;
        try
        {
            var protectedBytes = Convert.FromBase64String(token);
            if (!string.Equals(Convert.ToBase64String(protectedBytes), token, StringComparison.Ordinal))
            {
                return null;
            }

            plaintext = ProtectedData.Unprotect(protectedBytes, _purpose, DataProtectionScope.CurrentUser);
        }
        catch (Exception error) when (error is FormatException or CryptographicException or ArgumentException)
        {
            return null;
        }

        try
        {
            var binding = Binding(request, request.EventId);
            if (plaintext.Length != sizeof(long) + binding.Length ||
                !plaintext.Skip(sizeof(long)).SequenceEqual(binding))
            {
                return null;
            }

            var ticks = BitConverter.ToInt64(plaintext, 0);
            if (ticks < 0 || ticks > DateTime.MaxValue.Ticks)
            {
                return null;
            }

            return new DateTime(ticks, DateTimeKind.Utc);
        }
        finally
        {
            Array.Clear(plaintext, 0, plaintext.Length);
        }
    }

    private static byte[] Binding(ExecuteActionRequest request, Guid? selectedEvent)
    {
        using var stream = new MemoryStream();
        using var writer = new BinaryWriter(stream, Encoding.UTF8, leaveOpen: true);
        writer.Write(request.Kind);
        writer.Write(request.ActionId.ToByteArray());
        writer.Write(request.ObjectId.ToByteArray());
        writer.Write(selectedEvent.HasValue);
        if (selectedEvent.HasValue)
        {
            writer.Write(selectedEvent.Value.ToByteArray());
        }

        writer.Write(request.Parameters?.Count ?? 0);
        if (request.Parameters is not null)
        {
            foreach (var parameter in request.Parameters.OrderBy(item => item.Key, StringComparer.Ordinal))
            {
                writer.Write(parameter.Key);
                writer.Write(parameter.Value);
            }
        }

        return stream.ToArray();
    }
}
