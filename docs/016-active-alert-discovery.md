# Find alerts by resolution state

Call scom_find_alerts with {} to start with all visible active alerts, regardless of when they were raised. Use a configured integer resolutionState for one exact state, such as 255 for Closed.

For more rows, pass nextCursor unchanged and keep the same resolutionState until complete is true. Each page defaults to 25 rows and accepts a limit from 1 through 200. The saved results preserve the capture's rows and values for five minutes from the first query's start. Restart without a cursor for fresh data or after a continuation error.

Before reporting that there are no visible active alerts, check completion, the configured identity's visibility and the capture interval. SCOM may change while the capture runs or afterward. Use scom_get_alert with a returned ID for current detail, or scom_list_recent_alerts for a raised-time search.

[Specification and contract](../specs/016-active-alert-discovery/spec.md) · [Rerun instructions](../specs/016-active-alert-discovery/proof.md)
