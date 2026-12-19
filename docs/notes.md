# Performance and Stability Notes

## OMAPI Channel Management (2026-03-28)

To resolve 'Proactive Refresh' (6881) error loops and improve overall reliability, the OMAPI channel management was refactored with the following strategies:

- **Channel Reuse for Identification AIDs**:
  - When opening a logical channel, the adapter now checks if a channel for the same AID is already open.
  - If a match is found, the current channel is reused and its reference count is incremented.
  - This avoids unnecessary card reset triggers caused by redundant channel open/select operations.

- **Delayed Channel Closure**:
  - Closing a channel now uses a reference-counting mechanism.
  - When the count reaches zero, instead of an immediate closure, a **3-second delay** is introduced.
  - If a new request for the same AID arrives during this grace period, the closure is cancelled, and the existing channel is revived.
  - This significantly improves stability when multiple background services (e.g., NotificationService) and user actions (e.g., Profile Manager) access the card sequentially.

- **Error Recovery (6881)**:
  - If a 6881 (Proactive Refresh) is received during transmission, the adapter now aggressively cleans up all logical channels and resets state to ensure recovery.
  - A **250ms throttling delay** is added before retrying to prevent tight loops and excessive CPU usage.

- **Parallel Reader Probing**:
  - The native OMAPI plugin now uses coroutines to probe multiple SIM slots in parallel.
  - This significantly reduces the time for the "Reader List" to populate on startup or after a SIM change.

- **Selective Data Caching**:
  - `ProfilesScreen` now caches EID and EUICCInfo2 per reader.
  - Subsequent refreshes or reader switches for the same card reuse this immutable data, reducing card I/O and latency.
