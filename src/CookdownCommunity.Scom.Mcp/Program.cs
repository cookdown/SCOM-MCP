using System;
using System.Collections;
using System.Collections.Generic;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;
using CookdownCommunity.Scom.Mcp.DataWarehouse;
using CookdownCommunity.Scom.Mcp.Options;
using CookdownCommunity.Scom.Mcp.Scom;

namespace CookdownCommunity.Scom.Mcp;

/// <summary>Entry point for the Cookdown SCOM MCP server.</summary>
internal static class Program
{
    /// <summary>Generous: the tool set is fixed at build time.</summary>
    private static readonly TimeSpan ToolListTimeToLive = TimeSpan.FromMinutes(30);

    private static async Task<int> Main(string[] args)
    {
        // Must precede Run, which mentions ScomConnection: the CLR resolves an assembly
        // while JIT-ing the method that mentions it. See ScomSdkResolver.
        ScomSdkResolver.Install();

        try
        {
            await Run(args).ConfigureAwait(false);
            return 0;
        }
        catch (Exception ex)
        {
            await Console.Error.WriteLineAsync("cookdown-scom-mcp failed to start: " + ex).ConfigureAwait(false);
            return 1;
        }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    private static async Task Run(string[] args)
    {
        var builder = Host.CreateApplicationBuilder(args);

        // Environment variables are SCOM_SCREAMING_SNAKE_CASE, the OS convention. The options
        // binder matches property names case-insensitively but not punctuation-insensitively,
        // so SCOM_CHECK_INTERVAL will not bind to CheckInterval on its own — the words are
        // joined here first. SCOM_SDK_PATH is deliberately not part of this: ScomSdkResolver
        // reads it directly, before this configuration exists.
        builder.Configuration.AddInMemoryCollection(ScomEnvironmentVariables());

        // stdout is the protocol channel: a stray Console.WriteLine corrupts the session.
        builder.Logging.ClearProviders();
        builder.Logging.AddConsole(options => options.LogToStandardErrorThreshold = LogLevel.Trace);

        // Bound at the root, not to a "Scom" section: there is no appsettings.json —
        // environment variables are how an MCP client configures a stdio server, so the keys
        // it sets are the whole public surface.
        builder.Services.Configure<ScomOptions>(builder.Configuration);

        // Singletons: connecting is expensive and the warehouse never moves. Nothing here is
        // per-request — the protocol is stateless and session state would be a bug.
        builder.Services.AddSingleton<ScomConnection>();
        builder.Services.AddSingleton<IScomConnection>(sp => sp.GetRequiredService<ScomConnection>());
        builder.Services.AddSingleton<IDataWarehouseLocator, DataWarehouseLocator>();
        builder.Services.AddSingleton<IPerformanceRepository, PerformanceRepository>();
        builder.Services.AddSingleton<EntityResolver>();
        builder.Services.AddSingleton<KnowledgeLookup>();

        builder.Services
            .AddMcpServer(options =>
            {
                options.ServerInfo = new Implementation
                {
                    Name = "cookdown-scom-mcp",
                    Title = "Cookdown SCOM",
                    Version = ThisAssembly.Version,
                };

                options.ServerInstructions =
                    "Tools for reading a System Center Operations Manager (SCOM) management group.\n\n" +
                    "Pick a source by the question being asked. Live state — what is broken now, which " +
                    "alerts are open, what a monitor currently says — comes from the management group. " +
                    "History and trends come from the data warehouse via scom_get_performance_series, " +
                    "which lags live state by an aggregation cycle but reaches back months.\n\n" +
                    "Triage normally runs in this order: scom_query_alerts to find the alert, " +
                    "scom_get_alert for its detail and the management pack's own guidance on what to do, " +
                    "scom_find_objects to identify the affected object, then scom_get_health for which " +
                    "monitor is actually failing and scom_get_state_changes for how long it has been " +
                    "failing. Check scom_get_maintenance_mode before reading silence as health.\n\n" +
                    "Objects are identified by id. One name usually belongs to several objects — a " +
                    "computer, its operating system and its health service all answer to the computer's " +
                    "name — so a tool given an ambiguous name reports the candidates rather than guessing. " +
                    "Call it again with one of the ids it lists.\n\n" +
                    "All results are scoped to the SCOM permissions of the user running this server, so an " +
                    "empty result may mean 'not visible to you' rather than 'does not exist'. Results are " +
                    "capped; when a result reports truncated, narrow the filter instead of assuming it is " +
                    "complete.\n\n" +
                    "Nothing here writes. No tool can acknowledge an alert, change a resolution state, or " +
                    "put anything into or out of maintenance mode.";
            })
            .WithStdioServerTransport()
            .WithToolsFromAssembly()
            .WithRequestFilters(filters => filters.AddListToolsFilter(AddToolListCacheHints));

        var host = builder.Build();

        WarnIfScomSdkMissing(host.Services.GetRequiredService<ILoggerFactory>());

        await host.RunAsync().ConfigureAwait(false);
    }

    /// <summary>
    /// Translates <c>SCOM_SCREAMING_SNAKE_CASE</c> environment variables into the plain,
    /// underscore-free keys <see cref="ScomOptions"/>' binder expects — see
    /// <see cref="ScomOptions"/> for why the words need joining before binding.
    /// </summary>
    private static IEnumerable<KeyValuePair<string, string?>> ScomEnvironmentVariables()
    {
        const string Prefix = "SCOM_";

        foreach (DictionaryEntry entry in Environment.GetEnvironmentVariables())
        {
            var name = (string)entry.Key;

            if (!name.StartsWith(Prefix, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            var key = name.Substring(Prefix.Length).Replace("_", string.Empty);
            yield return new KeyValuePair<string, string?>(key, (string?)entry.Value);
        }
    }

    /// <summary>
    /// A warning, not a refusal to start: the GAC cannot be probed, so absence from every
    /// candidate folder would wrongly block installations that work.
    /// </summary>
    private static void WarnIfScomSdkMissing(ILoggerFactory loggerFactory)
    {
        if (ScomSdkResolver.FindSdkDirectory() is not null)
        {
            return;
        }

        loggerFactory
            .CreateLogger(typeof(ScomSdkResolver).FullName!)
            .LogWarning("{Message}", ScomSdkResolver.NotFoundMessage);
    }

    /// <summary>
    /// The 2026-07-28 revision expects cacheable results to carry <c>ttlMs</c> and
    /// <c>cacheScope</c>, and clients warn when they are missing. Private scope because a
    /// shared cache buys nothing for a single user's subprocess.
    /// </summary>
    private static McpRequestHandler<ListToolsRequestParams, ListToolsResult> AddToolListCacheHints(
        McpRequestHandler<ListToolsRequestParams, ListToolsResult> next) =>
        async (request, cancellationToken) =>
        {
            var result = await next(request, cancellationToken).ConfigureAwait(false);
            result.TimeToLive = ToolListTimeToLive;
            result.CacheScope = CacheScope.Private;
            return result;
        };
}

internal static class ThisAssembly
{
    public static string Version =>
        typeof(Program).Assembly.GetName().Version?.ToString(3) ?? "0.0.0";
}
