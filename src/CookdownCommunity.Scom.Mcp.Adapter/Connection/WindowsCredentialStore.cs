using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security;

namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>
/// Reads one generic credential from the Windows Credential Manager vault of the account the
/// server runs as.
/// </summary>
/// <remarks>
/// The password is copied straight from the unmanaged blob into a <see cref="SecureString"/>,
/// so it never exists as a managed <see cref="string"/>.
/// </remarks>
internal static class WindowsCredentialStore
{
    private const int CredentialTypeGeneric = 1;
    private const int ErrorNotFound = 1168;
    private const int ErrorNoSuchLogonSession = 1312;

    /// <summary>
    /// Returns the stored username and password, or null when no entry has this target name.
    /// Any other failure throws, naming the target but never the entry's contents.
    /// </summary>
    /// <param name="target">The Windows Credential Manager entry name.</param>
    /// <param name="noVaultMeansAbsent">
    /// A network or S4U logon (WinRM, some scheduled tasks) has no credential vault, and Windows
    /// reports that as error 1312. True treats it like a missing entry; false throws.
    /// </param>
    public static StoredCredential? Read(string target, bool noVaultMeansAbsent)
    {
        if (!NativeMethods.CredRead(target, CredentialTypeGeneric, 0, out var pointer))
        {
            var error = Marshal.GetLastWin32Error();

            if (error == ErrorNotFound || (error == ErrorNoSuchLogonSession && noVaultMeansAbsent))
            {
                return null;
            }

            if (error == ErrorNoSuchLogonSession)
            {
                throw new InvalidOperationException(
                    $"The Windows Credential Manager entry '{target}' cannot be read because this logon session has no credential vault " +
                    "(for example under WinRM or a scheduled task that does not store a password).");
            }

            throw new InvalidOperationException(
                $"The Windows Credential Manager entry '{target}' could not be read: {new Win32Exception(error).Message} (error {error}).");
        }

        try
        {
            var credential = Marshal.PtrToStructure<NativeMethods.Credential>(pointer);

            if (credential.CredentialBlobSize <= 0 || credential.CredentialBlob == IntPtr.Zero)
            {
                throw new InvalidOperationException(
                    $"The Windows Credential Manager entry '{target}' has no password. Save it again with a password.");
            }

            if (credential.CredentialBlobSize % 2 != 0)
            {
                throw new InvalidOperationException(
                    $"The Windows Credential Manager entry '{target}' does not hold a text password. Save it again with cmdkey or the setup script.");
            }

            var password = new SecureString();

            try
            {
                for (var offset = 0; offset < credential.CredentialBlobSize; offset += 2)
                {
                    password.AppendChar((char)Marshal.ReadInt16(credential.CredentialBlob, offset));
                }

                password.MakeReadOnly();
            }
            catch
            {
                password.Dispose();
                throw;
            }

            return new StoredCredential(credential.UserName ?? string.Empty, password);
        }
        finally
        {
            ZeroBlob(pointer);
            NativeMethods.CredFree(pointer);
        }
    }

    /// <summary>Clears the password bytes before the buffer goes back to the heap.</summary>
    private static void ZeroBlob(IntPtr pointer)
    {
        var credential = Marshal.PtrToStructure<NativeMethods.Credential>(pointer);

        for (var offset = 0; credential.CredentialBlob != IntPtr.Zero && offset < credential.CredentialBlobSize; offset++)
        {
            Marshal.WriteByte(credential.CredentialBlob, offset, 0);
        }
    }

    internal sealed class StoredCredential
    {
        public StoredCredential(string userName, SecureString password)
        {
            UserName = userName;
            Password = password;
        }

        public string UserName { get; }

        public SecureString Password { get; }
    }

    private static class NativeMethods
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        internal struct Credential
        {
            public int Flags;
            public int Type;
            public string TargetName;
            public string Comment;
            public long LastWritten;
            public int CredentialBlobSize;
            public IntPtr CredentialBlob;
            public int Persist;
            public int AttributeCount;
            public IntPtr Attributes;
            public string TargetAlias;
            public string UserName;
        }

        [DllImport("advapi32.dll", EntryPoint = "CredReadW", CharSet = CharSet.Unicode, SetLastError = true)]
        internal static extern bool CredRead(string target, int type, int flags, out IntPtr credential);

        [DllImport("advapi32.dll", EntryPoint = "CredFree")]
        internal static extern void CredFree(IntPtr buffer);
    }
}
