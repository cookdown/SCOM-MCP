using System;
using System.Collections.Generic;
using Microsoft.Extensions.Configuration;

namespace CookdownCommunity.Scom.Mcp.Host;

internal sealed class HostLaunchOptions
{
    private const string ManagementServerKey = "Scom:ManagementServer";
    private const string ManagementServerSwitch = "--" + ManagementServerKey;
    private const string EnableWritesSwitch = "--enable-writes";
    private const string DisableWarehouseSwitch = "--disable-data-warehouse";
    private const string DisableWarehouseVariable = "SCOM_DISABLE_DATA_WAREHOUSE";

    private HostLaunchOptions(HostCapabilities capabilities, string? managementServer)
    {
        Capabilities = capabilities;
        ManagementServer = managementServer;
    }

    public HostCapabilities Capabilities { get; }

    private string? ManagementServer { get; }

    public static HostLaunchOptions Parse(string[] args)
    {
        var enableWrites = false;
        var disableDataWarehouse = false;
        string? managementServer = null;
        for (var i = 0; i < args.Length; i++)
        {
            var arg = args[i];
            switch (arg)
            {
                case EnableWritesSwitch:
                    enableWrites = true;
                    break;
                case DisableWarehouseSwitch:
                    disableDataWarehouse = true;
                    break;
                case var _ when arg.StartsWith(EnableWritesSwitch + "=", StringComparison.Ordinal):
                    if (!bool.TryParse(arg.Substring(EnableWritesSwitch.Length + 1), out enableWrites))
                    {
                        throw new ArgumentException(EnableWritesSwitch + " must be true or false when a value is provided.");
                    }
                    break;
                case var _ when arg.StartsWith(DisableWarehouseSwitch + "=", StringComparison.Ordinal):
                    if (!bool.TryParse(arg.Substring(DisableWarehouseSwitch.Length + 1), out var disableWarehouseArgument))
                    {
                        throw new ArgumentException(DisableWarehouseSwitch + " must be true or false when a value is provided.");
                    }
                    disableDataWarehouse |= disableWarehouseArgument;
                    break;
                default:
                    if (arg.StartsWith(ManagementServerSwitch + "=", StringComparison.OrdinalIgnoreCase))
                    {
                        managementServer = arg.Substring(ManagementServerSwitch.Length + 1);
                    }
                    else if (arg.Equals(ManagementServerSwitch, StringComparison.OrdinalIgnoreCase) &&
                        i + 1 < args.Length && !args[i + 1].StartsWith("-", StringComparison.Ordinal))
                    {
                        managementServer = args[++i];
                    }
                    else
                    {
                        throw new ArgumentException("Expected --enable-writes, --disable-data-warehouse, or --Scom:ManagementServer=<name>.");
                    }

                    if (string.IsNullOrWhiteSpace(managementServer))
                    {
                        throw new ArgumentException("Supply a non-empty name with --Scom:ManagementServer.");
                    }
                    break;
            }
        }

        var capabilities = new HostCapabilities(enableWrites, !(disableDataWarehouse || ReadWarehouseDefault()));
        return new HostLaunchOptions(capabilities, managementServer);
    }

    public void Configure(IConfigurationBuilder configuration)
    {
        AddManagementServer(configuration, Environment.GetEnvironmentVariable("SCOM_SERVER"));
        configuration.AddEnvironmentVariables("SCOM_");
        AddManagementServer(configuration, ManagementServer);
    }

    private static void AddManagementServer(IConfigurationBuilder configuration, string? managementServer)
    {
        if (!string.IsNullOrWhiteSpace(managementServer))
        {
            configuration.AddInMemoryCollection(new Dictionary<string, string?> { [ManagementServerKey] = managementServer });
        }
    }

    private static bool ReadWarehouseDefault()
    {
        var value = Environment.GetEnvironmentVariable(DisableWarehouseVariable);
        if (string.IsNullOrWhiteSpace(value))
        {
            return false;
        }

        return bool.TryParse(value, out var disabled)
            ? disabled
            : throw new ArgumentException(DisableWarehouseVariable + " must be true or false.");
    }
}
