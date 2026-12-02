# SCOM SDK assemblies

The `Microsoft.EnterpriseManagement.*` assemblies are Microsoft's, and no public licence grants
a right to redistribute them, so this project **ships none of them** — not in this repository,
and not in any release artifact. Compiling against them is a separate matter, and needs only a
licensed copy on the build machine.

The Adapter's SDK references use `<Private>false</Private>`. The Host build and release bundler
both fail if `Microsoft.EnterpriseManagement.*.dll` appears in their output. The repository also
ignores `*.dll` files.

Every third-party SCOM integration works this way, which is why the machine running the server
needs its own copy.

## At runtime

Usually there is nothing to do: a machine with the operations console has these assemblies in
the GAC and normal binding finds them. Otherwise `ScomSdkResolver` looks in `%SCOM_SDK_PATH%`,
then beside `cookdown-scom-mcp.exe`, then the `Server` and `Console` `SDK Binaries` folders of
any SCOM install under `Program Files`.

So a machine without SCOM can still run the server: copy `SDK Binaries` from your management
server — your own licensed copy — and point `SCOM_SDK_PATH` at it, or drop the contents beside
the executable. The server logs which copy it loaded, and warns at startup if it finds none.

## At build time

1. `-p:ScomSdkPath=...`
2. `$SCOM_SDK_PATH`
3. `%ProgramFiles%\Microsoft System Center\Operations Manager\Server\SDK Binaries`
4. `%ProgramFiles%\Microsoft System Center\Operations Manager\Console\SDK Binaries`
5. The matching `Server` and `Console` folders under `%ProgramFiles%\Microsoft System Center 2016`

The build validates `Microsoft.EnterpriseManagement.Core.dll`,
`Microsoft.EnterpriseManagement.OperationsManager.dll` and `Microsoft.EnterpriseManagement.Runtime.dll`.
Core tests run without the SDK. Windows server builds and packaging use a licensed SDK provided
to the runner. [Building the host](../CONTRIBUTING.md#build-against-the-scom-2016-sdk)

## SCOM versions

We compile against the SCOM 2016 SDK (7.0.5000.0), deliberately old: an older SDK reaches more
management servers than a newer one. Three things can mismatch, handled differently:

| Mismatch                                                                  | How it is handled                                                                                                                                                                                                                |
| ------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Installed SDK is a **different generation** from the one we built against | The strong-named reference will not bind, so `ScomSdkResolver` loads the installed copy explicitly. An `AssemblyResolve` hook is not version-checked, which is exactly why it is the mechanism.                                  |
| Installed SDK is a **different version** from the **management server**   | The SDK's wire protocol is compatible across generations, and an older client talking to a newer management server is the supported direction, and the one commercial SCOM integrations rely on.                             |
| The install lives in an **unexpected folder**                             | The folder name carries the generation only sometimes — 2019+ use `Microsoft System Center`, 2016 used `Microsoft System Center 2016` — so the resolver enumerates rather than guessing. Anything stranger: set `SCOM_SDK_PATH`. |

So **SCOM 2016 is the practical minimum** and newer is fine; older may be missing SDK members
this server calls, surfacing as a `MissingMethodException`. The startup log names the version
loaded, which is the first thing to check on any version problem.
