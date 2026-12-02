using System;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Configuration;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using CookdownCommunity.Scom.Mcp.Host.Tools;

namespace CookdownCommunity.Scom.Mcp.Host;

/// <summary>Entry point for the Cookdown SCOM MCP server.</summary>
internal static class Program
{
    private static readonly TimeSpan ToolListTimeToLive = TimeSpan.FromMinutes(30);

    private static async Task<int> Main(string[] args)
    {
        // Must precede Run, which mentions the Adapter types that reference the SCOM SDK: the CLR
        // resolves an assembly while JIT-ing the method that mentions it. See ScomSdkResolver.
        ScomSdkResolver.Install();

        try
        {
            await Run(HostLaunchOptions.Parse(args)).ConfigureAwait(false);
            return 0;
        }
        catch (Exception ex)
        {
            await Console.Error.WriteLineAsync("cookdown-scom-mcp failed to start: " + ex).ConfigureAwait(false);
            return 1;
        }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    private static async Task Run(HostLaunchOptions launch)
    {
        // An MCP client launches the exe from its own folder, so the default content root
        // would miss appsettings.json beside the exe. Fully qualified: inside this namespace,
        // a bare "Host" binds to the CookdownCommunity.Scom.Mcp.Host namespace, not the Hosting type.
        var builder = Microsoft.Extensions.Hosting.Host.CreateApplicationBuilder(new HostApplicationBuilderSettings
        {
            ContentRootPath = AppContext.BaseDirectory,
        });

        launch.Configure(builder.Configuration);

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
        if (launch.Capabilities.DataWarehouse)
        {
            WarehousePerformanceTools.RegisterServices(builder.Services, builder.Configuration);
        }

        RegisterTools(builder.Services, launch.Capabilities);

        builder.Services
            .AddMcpServer(options =>
            {
                options.ServerInfo = new Implementation
                {
                    Name = "cookdown-scom-mcp",
                    Title = "Cookdown SCOM MCP",
                    Version = launch.Capabilities.ServerVersion,
                };
                options.ServerInstructions = launch.Capabilities.ServerInstructions;
            })
            .WithStdioServerTransport()
            .WithRequestFilters(filters => filters
                .AddListToolsFilter(AddToolListCacheHints)
                .AddCallToolFilter(ToolArguments.RejectUnknown));

        var host = builder.Build();
        WarnIfScomSdkMissing(host.Services.GetRequiredService<ILoggerFactory>());

        await host.RunAsync().ConfigureAwait(false);
    }

    private static void RegisterTools(IServiceCollection services, HostCapabilities capabilities)
    {
        foreach (var type in typeof(Program).Assembly.GetTypes())
        {
            if (!type.IsDefined(typeof(McpServerToolTypeAttribute), inherit: false))
            {
                continue;
            }

            foreach (var method in type.GetMethods(BindingFlags.Public | BindingFlags.Instance | BindingFlags.Static | BindingFlags.DeclaredOnly))
            {
                var attribute = method.GetCustomAttribute<McpServerToolAttribute>();
                if (attribute is null || !capabilities.Includes(attribute))
                {
                    continue;
                }

                services.AddSingleton<McpServerTool>(provider =>
                {
                    var options = new McpServerToolCreateOptions { Services = provider };
                    var tool = method.IsStatic
                        ? McpServerTool.Create(method, target: null, options)
                        : McpServerTool.Create(method, request => ActivatorUtilities.CreateInstance(request.Services ?? provider, type), options);
                    ToolArguments.CloseInputSchema(tool);
                    return tool;
                });
            }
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
    /// Launch capabilities are immutable within a stdio process. Only its tool schemas are cacheable.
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
    public static string Version { get; } = ReadVersion();

    private static string ReadVersion()
    {
        var assembly = typeof(Program).Assembly;
        var informational = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        if (string.IsNullOrWhiteSpace(informational))
        {
            return assembly.GetName().Version?.ToString(3) ?? "0.0.0";
        }

        var metadataStart = informational!.IndexOf('+');
        return metadataStart < 0 ? informational : informational.Substring(0, metadataStart);
    }
}
