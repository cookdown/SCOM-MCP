using System;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;
using Cookdown.Scom.Mcp.Adapter.Connection;
using Cookdown.Scom.Mcp.Core.Configuration;
using Cookdown.Scom.Mcp.Host.Sdk;
using Cookdown.Scom.Mcp.Host.Tools;

namespace Cookdown.Scom.Mcp.Host;

/// <summary>Entry point for the Cookdown SCOM MCP server.</summary>
internal static class Program
{
    /// <summary>Generous: the tool set is fixed at build time.</summary>
    private static readonly TimeSpan ToolListTimeToLive = TimeSpan.FromMinutes(30);

    private static async Task<int> Main(string[] args)
    {
        // Must precede Run, which mentions the Adapter types that reference the SCOM SDK: the CLR
        // resolves an assembly while JIT-ing the method that mentions it. See ScomSdkResolver.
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
        // An MCP client launches the exe from its own folder, so the default content root
        // would miss appsettings.json beside the exe. Fully qualified: inside this namespace,
        // a bare "Host" binds to the Cookdown.Scom.Mcp.Host namespace, not the Hosting type.
        var builder = Microsoft.Extensions.Hosting.Host.CreateApplicationBuilder(new HostApplicationBuilderSettings
        {
            Args = args,
            ContentRootPath = AppContext.BaseDirectory,
        });

        builder.Configuration.AddEnvironmentVariables("SCOM_");

        // stdout is the protocol channel: a stray Console.WriteLine corrupts the session.
        builder.Logging.ClearProviders();
        builder.Logging.AddConsole(options => options.LogToStandardErrorThreshold = LogLevel.Trace);

        builder.Services.Configure<ScomConnectionOptions>(builder.Configuration.GetSection(ScomConnectionOptions.SectionName));

        // Singletons: one connection per process. The container disposes the connection when
        // the host stops.
        builder.Services.AddSingleton<IAuthorisedScomConnectionFactory, AuthorisedScomConnectionFactory>();
        builder.Services.AddSingleton<IAuthorisedScomConnection>(sp =>
            sp.GetRequiredService<IAuthorisedScomConnectionFactory>()
              .Create(sp.GetRequiredService<IOptions<ScomConnectionOptions>>().Value));

        builder.Services
            .AddMcpServer(options =>
            {
                options.ServerInfo = new Implementation
                {
                    Name = "cookdown-scom-mcp",
                    Title = "Cookdown SCOM",
                    Version = ThisAssembly.Version,
                };
            })
            .WithStdioServerTransport()
            .WithToolsFromAssembly()
            .WithRequestFilters(filters => filters
                .AddListToolsFilter(AddToolListCacheHints)
                .AddCallToolFilter(ToolArguments.RejectUnknown));

        var host = builder.Build();
        // Configure the registered schemas once, before discovery, help or any tool call.
        foreach (var tool in host.Services.GetServices<McpServerTool>())
        {
            ToolArguments.CloseInputSchema(tool);
        }

        WarnIfScomSdkMissing(host.Services.GetRequiredService<ILoggerFactory>());

        await host.RunAsync().ConfigureAwait(false);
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
