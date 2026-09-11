@{
    # Both scripts here are operator-facing CLI tools, not modules.
    ExcludeRules = @(
        # Write-Host is the point: these scripts report progress to a human at a terminal, and
        # their return values are not consumed by anything.
        'PSAvoidUsingWriteHost',

        # Wants a BOM on files containing non-ASCII. .editorconfig sets charset = utf-8 without
        # one, and a BOM breaks shebang handling and diffs for no benefit here.
        'PSUseBOMForUnicodeEncodedFile'
    )
}
