# Get object effective monitoring

Use `scom_get_object_effective_monitoring` with a monitored object's GUID to see
the applicable rules and monitors, pack defaults, effective `Enabled` values
and winning overrides. Pass `alert.source.id` when investigating an alert's
source. Ask separately for related hosted objects.

The default response includes 25 rows. Use `limit` from 1 to 200. Counts cover all
applicable workflows. Read `settingsEstablished` and each unknown row's reason
before deciding what is enabled. Monitoring levels remain unknown with their
raw values. Enabled configuration does not establish that a workflow ran.
The override counts and winning overrides in this response apply to Enabled.
An object can have zero Enabled overrides and still have a different effective
threshold or interval. Verify those parameters separately before quoting
their effective values.

[Rerun instructions](../specs/019-get-object-effective-monitoring/proof.md)

[Specification](../specs/019-get-object-effective-monitoring/spec.md)
