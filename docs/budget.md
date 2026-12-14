# Per-turn call budget

LaconIQ Corridor applies `perTurnCallBudget` only when a broker file is set.

The default is 32. The minimum is 1. A value below 1 is raised to 1.

`LACONIQ_MCP_BROKER_CONTEXT` names the broker file. The MCP launch starts with no broker file. On that launch the allowlist gate stays off, and this cap is unused. When the variable names a file, LaconIQ Corridor loads it at startup and reads the budget from its effective policy. A set path that does not load stops startup with `[LACONIQ_BROKER_FATAL]`.

The policy object is `effective_policy` or `effectivePolicy`. The field is `per_turn_call_budget` or `perTurnCallBudget`. A file with no policy object, or a policy that omits the field, uses 32.

The gate counts each allowed tool call in the process that loaded the file. When the count reaches the budget, the next call is refused with `CALL_BUDGET_EXHAUSTED`. The message is `Per-turn call budget exhausted (<calls made>/<budget> calls made).` The tool list uses the same cap and hides tools once the count has reached it.
