package com.esmairo.vpnclient

/** Pure retry/handshake policy kept free of Android APIs for host JVM tests. */
object WireGuardReconnectPolicy {
    const val MAX_RESTART_ATTEMPTS = 3
    const val RECOVERY_TIMEOUT_MS = 45_000L

    fun shouldRestart(attempt: Int): Boolean = attempt in 1..MAX_RESTART_ATTEMPTS

    fun restartDelayMillis(attempt: Int): Long {
        require(shouldRestart(attempt)) { "Restart attempt is outside the retry budget." }
        return when (attempt) {
            1 -> 1_000L
            2 -> 2_000L
            else -> 4_000L
        }
    }

    fun handshakeBelongsToAttempt(
        latestHandshakeEpochMillis: Long,
        attemptStartedEpochMillis: Long,
    ): Boolean = attemptStartedEpochMillis > 0L &&
        latestHandshakeEpochMillis >= attemptStartedEpochMillis
}
