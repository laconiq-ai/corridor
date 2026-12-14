# Broker file

LaconIQ Corridor starts `laconiq-corridor mcp` with no broker file and no account. `LACONIQ_MCP_BROKER_CONTEXT` is optional. Leave that variable unset, or set it to an empty string, and this launch does not open a broker file.

When `LACONIQ_MCP_BROKER_CONTEXT` names a path and that file is invalid, LaconIQ Corridor writes `[LACONIQ_BROKER_FATAL]` and the load error to standard error. An invalid file still exits `1`.

The same check runs for `laconiq-corridor --mcp`. It does not run for the other commands.

A file is invalid when LaconIQ Corridor cannot load it. That includes a missing path, a symbolic link, a path that is not a regular file, a file this user does not own, a mode other than `0600`, an empty file, JSON that is not an object, a missing fencing token, or missing identity fields. `conversation_id`, `turn_id`, `run_id`, and `correlation_id` have to be canonical UUIDs. `capability_id` has to be one too when it is set. Fix the file, or unset `LACONIQ_MCP_BROKER_CONTEXT`, then start again. LaconIQ Corridor starts without a broker file.

The same standard-error line is listed in [Blocked launch](troubleshooting.md).
