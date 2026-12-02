# Get management group status

Call `scom_get_management_group_status` with `{}` to get each visible management
server's health-service state, availability, reported version and open-alert
counts. Agent counts cover the whole group and report availability, stored
health and maintenance independently.

Read `unavailable` before interpreting absent fields. A reported zero is an
observed count. The tool excludes gateways and resource pools. Use the alert
tools for individual alert rows.

[Rerun instructions](../specs/020-get-management-group-status/proof.md)

The selective Agent failure check is blocked on optimized Release builds where the debugger cannot change the lookup name. Larger estates also remain unverified.

[Specification](../specs/020-get-management-group-status/spec.md)
