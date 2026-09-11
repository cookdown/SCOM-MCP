# Publishing

Releases are automated. Tagging a version builds the artifacts, publishes a GitHub release, and
registers the version with the official MCP registry:

```bash
git tag v0.1.0 && git push origin v0.1.0
```

Two one-time setup steps are needed before the first release works.

## 1. Prove we own cookdown.com (once, ever)

The server is published under the `com.cookdown/*` namespace. The registry grants that
namespace to whoever can prove control of `cookdown.com`, via a DNS TXT record signed by a key
we hold. The alternative — `io.github.cookdown/*` — needs no DNS setup but reads as a GitHub
username rather than our brand.

Generate a key pair:

```bash
# Needs OpenSSL 3.0+. macOS's built-in openssl is LibreSSL and cannot do Ed25519 —
# use Homebrew's: brew install openssl@3, then /opt/homebrew/opt/openssl@3/bin/openssl
openssl genpkey -algorithm Ed25519 -out cookdown-mcp-registry.key

# The public half, formatted as the DNS record to publish
PUBLIC_KEY="$(openssl pkey -in cookdown-mcp-registry.key -pubout -outform DER | tail -c 32 | base64)"
echo "cookdown.com. IN TXT \"v=MCPv1; k=ed25519; p=${PUBLIC_KEY}\""
```

Add that TXT record to DNS **on the apex** — `cookdown.com`, not `_mcp-auth.cookdown.com`.
Placement under a selector is the most common way this fails, and it surfaces as an unhelpful
generic signature error rather than "record not found".

Then extract the private half and store it as the `MCP_REGISTRY_DNS_KEY` GitHub Actions secret:

```bash
openssl pkey -in cookdown-mcp-registry.key -noout -text \
  | grep -A3 "priv:" | tail -n +2 | tr -d ' :\n'
```

Keep `cookdown-mcp-registry.key` somewhere safe and out of the repository — it is the only
thing proving we own the namespace. If it is ever rotated, remove the old TXT record from the
apex as well: a stale record is tried first and breaks verification.

## 2. Seed the SCOM SDK assemblies into Azure Storage

The release build needs Microsoft's `Microsoft.EnterpriseManagement.*` assemblies, which cannot
be committed here because they are not redistributable (see
[SCOM SDK assemblies](../README.md#scom-sdk-assemblies)). A private Azure Storage container
holds them, seeded once from a licensed SCOM install.

From a machine with the SCOM operations console installed:

```powershell
az login
./packaging/upload-scom-sdk.ps1 -StorageAccount <account> -SdkVersion 2016
```

The script uploads four assemblies under a `2016/` prefix along with a manifest recording
their file versions, SHA-256 hashes, and where they came from — worth having, because the
assemblies themselves carry no obvious marker of which SCOM generation they belong to.

Run it again per generation (`-SdkVersion 2019`, `2022`, `2025`) to be able to build against
any of them by changing one variable. The container must not allow anonymous access; the script
creates it with public access off.

### Access

Authentication is **OIDC workload identity federation**: GitHub exchanges its own job token for
an Azure one. There is no secret in this repository to leak or rotate.

Create an app registration (or user-assigned managed identity) with a federated credential
scoped to this repository's `release` environment — subject
`repo:cookdown/SCOM-MCP:environment:release`. Scoping to the environment rather than
the repository matters: it means no other branch, workflow, or pull request can assume the
identity.

Grant it:

| Scope | Role | Why |
| --- | --- | --- |
| The `scom-sdk` container | Storage Blob Data **Reader** | Download the assemblies. Read-only — the release must not be able to alter what it compiles against. |
| The code signing Key Vault | Key Vault Crypto User (or `get` on certificates and `sign` on keys) | Sign the binary. Notably *not* export. |

Then configure the `release` GitHub environment:

| Kind | Name | Value |
| --- | --- | --- |
| Variable | `AZURE_CLIENT_ID` | App registration client ID |
| Variable | `AZURE_TENANT_ID` | Azure tenant ID |
| Variable | `AZURE_SUBSCRIPTION_ID` | Subscription holding the storage account |
| Variable | `SCOM_SDK_STORAGE_ACCOUNT` | Storage account name |
| Variable | `SCOM_SDK_CONTAINER` | Optional, defaults to `scom-sdk` |
| Variable | `SCOM_SDK_VERSION` | Optional, defaults to `2016` |
| Secret | `MCP_REGISTRY_DNS_KEY` | From step 1 |

`MCP_REGISTRY_DNS_KEY` is the only secret in the whole pipeline.

Everything privileged lives on this one environment, and both jobs that touch a release
credential — `build` (Azure OIDC, signing) and `registry` (the DNS key) — declare
`environment: release`. Nothing privileged is reachable from an ungated workflow, which matters
on a public repository where anyone can propose a workflow change. The `release` job is
deliberately outside it: it creates the GitHub release using only the automatic `GITHUB_TOKEN`,
already scoped by `permissions:`.

Protect the environment while you are configuring it: restrict deployments to tags matching
`v*`, so a push to a branch cannot reach these credentials. Required reviewers are worth adding
too — the prompt then arrives once before the build and once before anything becomes publicly
discoverable in the registry.

### Why this rather than the Dashboard Server repository

Those assemblies are also in `squaredup/squaredup` at `v3/ThirdParty/Scom2016Sdk/`, and a
sparse checkout would work. Azure Storage is preferred because:

- **Access is narrow.** A token for the product repository would grant read over the entire
  Dashboard Server codebase to get at four files. The container holds nothing else.
- **No coupling to someone else's layout.** A reorganisation of that repository cannot break
  our releases.
- **No secret at all**, because storage supports OIDC where a cross-repository checkout needs a
  long-lived token.
- **Multiple SDK generations** can sit side by side, selected by one variable.
- **It survives a change of ownership.** If this project is ever maintained from outside the
  company, a container is a far easier thing to grant access to than the product repository.

### We compile against SCOM 2016, and ship nothing

Those assemblies are version 7.0.5000.0. They are used **only to compile**: the `Reference`
items carry `<Private>false</Private>`, so nothing Microsoft owns reaches the release artifact,
and `build-bundle.ps1` fails the build if one ever does. At runtime `ScomSdkResolver` loads the
machine's own licensed copy, which is usually a different generation — an `AssemblyResolve` hook
is not bound by assembly version, and the SDK is wire-compatible across generations.

2016 is the right thing to compile against precisely because it is old: it is the widest
compatibility surface, and it is what Dashboard Server depends on today. `SCOM_SDK_VERSION`
exists if a newer generation is ever needed, but bumping it would raise the minimum SCOM version
we support.

The container itself is not redistribution: it holds our own licensed copy, is private, and is
readable only by the release identity. Nothing in it is published.

## 3. Code signing (strongly recommended before any public release)

The release signs the executable with the existing Authenticode certificate in Azure Key
Vault, using AzureSignTool — the same mechanism and certificate as the Dashboard Server
pipeline (`Build/templates/steps/azuresigntool.yml` in the `squaredup` repo). No new
certificate is needed, and the private key never leaves Key Vault.

The certificate determines the publisher name Windows displays. That is deliberate here: the
product is Cookdown-branded, but the publishing entity — and the only code signing certificate
in the estate — is **Squared Up Ltd**. The same certificate signs Dashboard Server and the
Cloud relay agent, which vary only the description string, and this follows that pattern with
`-d "Cookdown SCOM MCP"`. The timestamp authority matches the certificate's issuing CA.

Signing uses the **same federated identity** as the SDK download — AzureSignTool's `-kvm`
option resolves credentials through `DefaultAzureCredential`, which picks up the Azure CLI
session that `azure/login` establishes. So there is no client secret to store here, and
nothing to rotate.

Do not reuse the Dashboard Server service principal: it authenticates with a long-lived client
secret and has broader reach. A federated identity scoped to this repository's `release`
environment is both narrower and secretless.

Note that Azure Trusted Signing (now Azure Artifact Signing) is *not* the route here: it is
currently limited to organisations based in the USA and Canada, and requires three or more
years of verifiable tax history.

Configure on the `release` environment:

| Kind | Name | Value |
| --- | --- | --- |
| Variable | `SIGNING_ENABLED` | `true` |
| Variable | `SIGNING_KEYVAULT_URL` | Key Vault URL |
| Variable | `SIGNING_KEYVAULT_CERT` | Certificate name in Key Vault |

The identity needs only *get* on the certificate and *sign* on its key — not export. That is
the whole point: a compromised CI run could request signatures while the run is live, but
cannot walk away with the key.

### Protecting the signature

The signature is an assertion that **Cookdown** built a given file, so the ability to produce
one must stay narrower than the ability to contribute code:

- The release workflow triggers only on tag pushes and manual dispatch. A pull request — from
  a fork or otherwise — cannot trigger it, so it cannot reach the signing credentials.
- It runs in the `release` GitHub environment. Configure that environment with required
  reviewers and a tag/branch restriction so a release is a deliberate act by a maintainer.
- Contributors and forks build unsigned binaries. That is correct and expected: anyone may
  build the source, but only we can claim to be us.

## Building artifacts by hand

On a Windows machine with the SCOM console installed:

```powershell
./packaging/build-bundle.ps1 -Version 0.1.0
```

This produces `artifacts/cookdown-scom-mcp.mcpb`, `artifacts/cookdown-scom-mcp.zip` and
`artifacts/SHA256SUMS.txt`. The script refuses to finish if any Microsoft SCOM assembly ends up
in the output — that check is the last line of defence for the licensing position, so do not
relax it.
