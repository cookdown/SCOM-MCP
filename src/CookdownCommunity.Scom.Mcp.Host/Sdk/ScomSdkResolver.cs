using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;

namespace CookdownCommunity.Scom.Mcp.Host.Sdk;

/// <summary>
/// Loads Microsoft's SCOM SDK assemblies from the machine's own SCOM install.
/// </summary>
/// <remarks>
/// We ship none of them — they are not redistributable — so the reference cannot be satisfied
/// from our own folder. The installed generation rarely matches the one we compiled against,
/// which is why this is an <c>AssemblyResolve</c> hook: what a handler returns is not identity
/// checked. Where the console is installed the GAC usually resolves first and this never runs.
/// </remarks>
internal static class ScomSdkResolver
{
    public const string PathVariable = "SCOM_SDK_PATH";

    /// <summary>Matches the whole family: the SDK's own dependencies must resolve too.</summary>
    private const string AssemblyNamePrefix = "Microsoft.EnterpriseManagement";

    private static readonly object Sync = new object();

    private static IReadOnlyList<string>? _candidates;
    private static bool _reportedResolution;

    /// <summary>
    /// Must run before any SCOM type is mentioned: the CLR resolves an assembly while JIT-ing
    /// the method that mentions it, so a hook installed in that method is already too late.
    /// </summary>
    public static void Install()
    {
        AppDomain.CurrentDomain.AssemblyResolve += Resolve;
    }

    /// <summary>
    /// Diagnostic only. A null is not proof the SDK is missing — the GAC cannot be probed.
    /// </summary>
    public static string? FindSdkDirectory()
    {
        foreach (var candidate in Candidates())
        {
            if (File.Exists(Path.Combine(candidate, "Microsoft.EnterpriseManagement.Core.dll")))
            {
                return candidate;
            }
        }

        return null;
    }

    /// <summary>Spelled out, because the alternative is FileNotFoundException on an assembly name.</summary>
    public static string NotFoundMessage =>
        "Microsoft's SCOM SDK assemblies (Microsoft.EnterpriseManagement.*) were not found on this " +
        "machine. They are Microsoft's and are not redistributable, so this server does not ship " +
        "them. Either install the SCOM operations console, or copy the 'SDK Binaries' folder from " +
        "your management server and point " + PathVariable + " at it (or copy its contents next to " +
        "cookdown-scom-mcp.exe). Searched: " + string.Join("; ", Candidates()) + ".";

    /// <summary>
    /// True when <paramref name="ex"/>, or an inner exception, reports that a SCOM SDK assembly
    /// could not be loaded. Every tool uses it so a missing SDK gives the same error text.
    /// </summary>
    internal static bool IsMissingSdk(Exception ex)
    {
        for (Exception? current = ex; current is not null; current = current.InnerException)
        {
            string? fileName = current switch
            {
                FileNotFoundException fnf => fnf.FileName,
                FileLoadException fl => fl.FileName,
                _ => null,
            };

            if (fileName is not null
                && fileName.StartsWith("Microsoft.EnterpriseManagement", StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }

        return false;
    }

    private static Assembly? Resolve(object sender, ResolveEventArgs args)
    {
        var requested = new AssemblyName(args.Name).Name;

        if (requested is null ||
            !requested.StartsWith(AssemblyNamePrefix, StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }

        // Satellite assemblies are asked for per culture and never present.
        if (requested.EndsWith(".resources", StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }

        foreach (var candidate in Candidates())
        {
            var path = Path.Combine(candidate, requested + ".dll");

            if (!File.Exists(path))
            {
                continue;
            }

            try
            {
                var assembly = Assembly.LoadFrom(path);
                ReportOnce(candidate, assembly);
                return assembly;
            }
            catch (BadImageFormatException)
            {
                // 32-bit copy from an old console install. Keep looking.
            }
            catch (FileLoadException)
            {
                // Locked, or blocked by a zone identifier. Keep looking.
            }
        }

        return null;
    }

    private static IReadOnlyList<string> Candidates()
    {
        if (_candidates is not null)
        {
            return _candidates;
        }

        lock (Sync)
        {
            return _candidates ??= BuildCandidates();
        }
    }

    private static IReadOnlyList<string> BuildCandidates()
    {
        var candidates = new List<string>();

        Add(candidates, Environment.GetEnvironmentVariable(PathVariable));

        // Normal binding already looked here, so a copy present means a generation mismatch.
        Add(candidates, AppDomain.CurrentDomain.BaseDirectory);

        var programFiles = Environment.GetEnvironmentVariable("ProgramFiles");
        var programFilesX86 = Environment.GetEnvironmentVariable("ProgramFiles(x86)");

        foreach (var root in new[] { programFiles, programFilesX86 })
        {
            if (string.IsNullOrWhiteSpace(root))
            {
                continue;
            }

            foreach (var installRoot in SystemCenterRoots(root!))
            {
                // Management server before console: its SDK matches the management group.
                Add(candidates, Path.Combine(installRoot, "Server", "SDK Binaries"));
                Add(candidates, Path.Combine(installRoot, "Console", "SDK Binaries"));
            }
        }

        return candidates;
    }

    /// <summary>
    /// Enumerated, not hard-coded: SCOM 2019+ install under "Microsoft System Center", 2016
    /// under "Microsoft System Center 2016". Newest first.
    /// </summary>
    private static IEnumerable<string> SystemCenterRoots(string programFiles)
    {
        var current = Path.Combine(programFiles, "Microsoft System Center", "Operations Manager");

        if (Directory.Exists(current))
        {
            yield return current;
        }

        string[] versioned;

        try
        {
            versioned = Directory.GetDirectories(programFiles, "*System Center 20*");
            Array.Sort(versioned, StringComparer.OrdinalIgnoreCase);
            Array.Reverse(versioned);
        }
        catch (IOException)
        {
            yield break;
        }
        catch (UnauthorizedAccessException)
        {
            yield break;
        }

        foreach (var root in versioned)
        {
            var operationsManager = Path.Combine(root, "Operations Manager");

            if (Directory.Exists(operationsManager))
            {
                yield return operationsManager;
            }
        }
    }

    private static void Add(List<string> candidates, string? path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            return;
        }

        string full;

        try
        {
            full = Path.GetFullPath(path!);
        }
        catch (ArgumentException)
        {
            return;
        }
        catch (NotSupportedException)
        {
            return;
        }
        catch (PathTooLongException)
        {
            return;
        }

        if (!candidates.Contains(full, StringComparer.OrdinalIgnoreCase))
        {
            candidates.Add(full);
        }
    }

    /// <summary>
    /// Which SDK bound is the first question in any support case, and resolution happens too
    /// late for startup logging to answer it.
    /// </summary>
    private static void ReportOnce(string directory, Assembly assembly)
    {
        if (_reportedResolution)
        {
            return;
        }

        lock (Sync)
        {
            if (_reportedResolution)
            {
                return;
            }

            _reportedResolution = true;
        }

        // stdout is the protocol channel.
        Console.Error.WriteLine(string.Format(
            CultureInfo.InvariantCulture,
            "cookdown-scom-mcp: loaded the SCOM SDK (version {0}) from {1}",
            assembly.GetName().Version,
            directory));
    }
}
