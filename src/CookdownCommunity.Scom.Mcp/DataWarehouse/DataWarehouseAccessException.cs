using System;
using System.Data.SqlClient;

namespace CookdownCommunity.Scom.Mcp.DataWarehouse;

/// <summary>
/// Thrown when the data warehouse is reachable but the current user cannot read it.
/// </summary>
/// <remarks>
/// The most likely first-run failure, and worth its own exception because the fix is
/// non-obvious: being a SCOM operator does not grant warehouse access, which is a separate SQL
/// permission (the <c>OpsMgrReader</c> role). Alerts work, performance queries do not.
/// </remarks>
public sealed class DataWarehouseAccessException : Exception
{
    private DataWarehouseAccessException(string message, Exception innerException)
        : base(message, innerException)
    {
    }

    /// <summary>
    /// Null when the exception is not a permission or connectivity problem, in which case the
    /// original should propagate.
    /// </summary>
    public static DataWarehouseAccessException? TryDescribe(SqlException exception, string server, string database)
    {
        // Each of these means "you cannot read this", stated differently and unhelpfully.
        var message = exception.Number switch
        {
            229 or 230 or 297 or 300 =>
                $"The account running this server can reach the SCOM data warehouse '{database}' on " +
                $"'{server}' but is not permitted to read from it.",

            4060 or 916 =>
                $"The account running this server cannot open the SCOM data warehouse database " +
                $"'{database}' on '{server}'.",

            18456 =>
                $"SQL Server on '{server}' rejected the login for the account running this server.",

            2 or 53 or 40615 =>
                $"The SCOM data warehouse server '{server}' could not be reached. Check the name is " +
                "correct and reachable, and that SQL Server is accepting connections.",

            -2 =>
                $"The query against the SCOM data warehouse '{database}' on '{server}' timed out. " +
                "Try a shorter time window, or a coarser resolution such as Hourly or Daily.",

            _ => null,
        };

        if (message is null)
        {
            return null;
        }

        // Harmless in the connectivity cases, and saves a round trip if the diagnosis is wrong.
        if (exception.Number is 229 or 230 or 297 or 300 or 4060 or 916 or 18456)
        {
            message +=
                " SCOM operator permissions do not grant this — warehouse access is a separate SQL " +
                "Server permission. Ask a DBA to add the account to the 'OpsMgrReader' database role " +
                $"on '{database}'. Alerts and other live SCOM data will keep working without it.";
        }

        return new DataWarehouseAccessException(message, exception);
    }
}
