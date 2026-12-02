using System;
using System.Collections.Generic;
using System.IO;
using System.Web.Script.Serialization;

internal static class ClaudeCodeStub
{
    private static int Main(string[] args)
    {
        var testHome = Environment.GetEnvironmentVariable("SCOM_SETUP_TEST_CLIENT_HOME");
        if (string.IsNullOrEmpty(testHome) || args.Length < 5 || args[0] != "mcp" ||
            args[2] != "--scope" || args[3] != "user")
        {
            return 64;
        }

        var path = Path.Combine(testHome, ".claude.json");
        var serializer = new JavaScriptSerializer();
        var config = File.Exists(path)
            ? serializer.Deserialize<Dictionary<string, object>>(File.ReadAllText(path))
            : new Dictionary<string, object>();
        object existing;
        var servers = config.TryGetValue("mcpServers", out existing)
            ? (Dictionary<string, object>)existing
            : new Dictionary<string, object>();
        if (args[1] == "remove")
        {
            servers.Remove(args[4]);
        }
        else if (args[1] == "add" && args.Length >= 9 && args[4] == "--transport" && args[5] == "stdio")
        {
            var separator = Array.IndexOf(args, "--", 7);
            if (separator < 0 || separator + 1 >= args.Length)
            {
                return 64;
            }

            var environment = new Dictionary<string, string>();
            for (var index = 7; index < separator; index += 2)
            {
                if (args[index] != "-e" || index + 1 >= separator)
                {
                    return 64;
                }

                var setting = args[index + 1].Split(new[] { '=' }, 2);
                if (setting.Length != 2)
                {
                    return 64;
                }

                environment.Add(setting[0], setting[1]);
            }

            var command = args[separator + 1];
            if (string.Equals(command, Environment.GetEnvironmentVariable("SCOM_SETUP_TEST_FAIL_COMMAND"), StringComparison.OrdinalIgnoreCase))
            {
                Console.Error.WriteLine("Forced isolated registration failure.");
                return 42;
            }

            var arguments = new List<string>();
            for (var index = separator + 2; index < args.Length; index++)
            {
                arguments.Add(args[index]);
            }

            servers[args[6]] = new Dictionary<string, object>
            {
                { "type", "stdio" },
                { "command", command },
                { "args", arguments },
                { "env", environment }
            };
        }
        else
        {
            return 64;
        }

        config["mcpServers"] = servers;
        File.WriteAllText(path, serializer.Serialize(config));
        return 0;
    }
}
