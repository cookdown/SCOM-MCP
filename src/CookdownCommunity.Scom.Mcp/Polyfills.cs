namespace System.Runtime.CompilerServices
{
    /// <summary>
    /// The standard shim: net48's class library does not declare it, and the compiler needs
    /// it for <c>init</c> accessors and records.
    /// </summary>
    [System.ComponentModel.EditorBrowsable(System.ComponentModel.EditorBrowsableState.Never)]
    internal static class IsExternalInit
    {
    }
}
