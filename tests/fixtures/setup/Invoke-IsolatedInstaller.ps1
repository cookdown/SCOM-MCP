#Requires -Version 7.4
$ErrorActionPreference = 'Stop'
if (-not $env:SCOM_SETUP_TEST_CLIENT_HOME -or $HOME -cne $env:SCOM_SETUP_TEST_CLIENT_HOME -or
    (Get-Command claude -CommandType Application | Select-Object -First 1).Source -ine $env:SCOM_SETUP_TEST_STUB) {
    throw 'Installer isolation is unavailable. The test has not run.'
}

# The installer resolves this preloaded type instead of importing the Windows vault API.
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Security;

namespace CookdownSetup
{
    public static class CredentialVault
    {
        private static string Filename(string target)
        {
            if (target != Environment.GetEnvironmentVariable("SCOM_SETUP_TEST_TARGET"))
            {
                throw new InvalidOperationException("Unexpected isolated credential target.");
            }

            return Path.Combine(Environment.GetEnvironmentVariable("SCOM_SETUP_TEST_CLIENT_HOME"), "mock-vault-user.txt");
        }

        public static string ReadUserName(string target)
        {
            if (target == "cookdown-scom-mcp") return null;
            var path = Filename(target);
            return File.Exists(path) ? File.ReadAllText(path) : null;
        }

        public static void Write(string target, string username, SecureString password)
        {
            if (password.Length == 0) throw new InvalidOperationException("Missing synthetic password.");
            File.WriteAllText(Filename(target), username);
        }

        public static bool Delete(string target)
        {
            var path = Filename(target);
            var exists = File.Exists(path);
            File.Delete(path);
            return exists;
        }
    }
}
'@

$target = $env:SCOM_SETUP_TEST_TARGET
$parameters = @{ Client = @('Code', 'Desktop'); Name = $target; CredentialTarget = $target; Confirm = $false }
if ($env:SCOM_SETUP_TEST_REMOVE -eq 'true') {
    $parameters.Remove = $true
} else {
    $parameters.ManagementServer = '127.0.0.1'
    $parameters.SdkPath = $env:SCOM_SETUP_TEST_SDK
    $parameters.SkipCheck = $true
    $parameters.EnableWrites = $env:SCOM_SETUP_TEST_WRITES -eq 'true'
    $parameters.DisableDataWarehouse = $env:SCOM_SETUP_TEST_WAREHOUSE_OFF -eq 'true'
    $synthetic = ConvertTo-SecureString 'isolated-setup-test-placeholder' -AsPlainText -Force
    $parameters.Credential = [pscredential]::new($env:SCOM_SETUP_TEST_USERNAME, $synthetic)
}
& $env:SCOM_SETUP_TEST_INSTALLER @parameters
exit $LASTEXITCODE
