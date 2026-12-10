package com.stevaris.app.features.session

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.dto.EstimateResponse
import com.stevaris.app.core.network.dto.SessionStatus
import com.stevaris.app.core.payments.PaymentPreferenceStore
import com.stevaris.app.core.session.ActiveSessionRef
import com.stevaris.app.core.session.ActiveSessionStore
import com.stevaris.app.core.session.SessionEntry
import com.stevaris.app.core.session.SessionEntryResolver
import com.stevaris.app.core.session.SessionRepository
import com.stevaris.app.core.session.SessionStateMachine
import com.stevaris.app.core.session.SessionUiState
import com.stevaris.app.core.session.isBenignCancellation
import com.stevaris.app.core.session.isTransientConnection
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import javax.inject.Inject

/** Top-level screen-routing state for the estimate -> authorize -> active
 * -> stop flow -- direct port of `SessionPhase` (`SessionViewModel.swift`).
 * [SessionStateMachine] owns the finer-grained mapping of every
 * `payment_intents.status` value to a dedicated UI state/copy *within*
 * [Active]/[Stopping]/[Finished], since all three carry a [SessionStatus]
 * and are rendered by the same composable. */
sealed class SessionPhase {
    data object Estimating : SessionPhase()
    data class Reviewing(val estimate: EstimateResponse) : SessionPhase()
    data object Authorizing : SessionPhase()
    data class RequiresPaymentConfirmation(val clientSecret: String, val intentId: String) : SessionPhase()

    /** Attaching to a session that already exists. Not the quote spinner —
     * that one is [Estimating], and showing it here was the Pay & charge flash. */
    data object Resuming : SessionPhase()
    data class Active(val status: SessionStatus) : SessionPhase()

    /** Carries the last known [SessionStatus] (rather than being
     * payload-less) so the screen keeps showing the rich "stopping/
     * finalizing" state instead of a context-free spinner while the stop
     * is in flight. */
    data class Stopping(val status: SessionStatus) : SessionPhase()
    data class Finished(val status: SessionStatus) : SessionPhase()
    data class Failed(val message: String) : SessionPhase()
}

/**
 * Direct port of `SessionViewModel.swift`. Backs [SessionScreen] --
 * `StationDetailScreen`'s primary CTA is the only entry point, either into
 * a fresh estimate (new session) or straight into [resume] (reattaching
 * to this app's own still-open session on this connector, per
 * `StationStartCTA.ViewActiveSession`).
 *
 * The WebSocket live-meter stream (`LiveSessionSocket`/
 * `LiveMetricsViewModel` on iOS) is intentionally NOT wired up in this
 * slice -- see [SessionStateMachine]'s doc comment; [Active]/[Stopping]
 * render whatever the 3s REST poll below already carries (hold/captured
 * amount), same as iOS's own "Connecting to live meter..." fallback
 * branch when no WS snapshot has arrived yet.
 */
@HiltViewModel
class SessionViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val sessionRepository: SessionRepository,
    private val activeSessionStore: ActiveSessionStore,
    private val paymentPreferenceStore: PaymentPreferenceStore,
) : ViewModel() {

    val chargePointIdentifier: String = checkNotNull(savedStateHandle["chargePointIdentifier"])
    val connectorId: Int? = (savedStateHandle.get<String>("connectorId"))?.toIntOrNull()
    private val resumeIntentId: String? = savedStateHandle.get<String>("resumeIntentId")

    private val _phase = MutableStateFlow(initialPhase())
    val phase: StateFlow<SessionPhase> = _phase.asStateFlow()

    private val _preferWallet = MutableStateFlow(false)
    val preferWallet: StateFlow<Boolean> = _preferWallet.asStateFlow()

    /** Set by [stop] so a still-in-flight poll tick doesn't overwrite the
     * "Stopping..." UI back to [SessionPhase.Active] before the backend
     * has actually finalized the stop. */
    var stopRequested: Boolean = false
        private set

    private var pollJob: Job? = null
    private var pollGeneration = 0
    private var pollLoopRunning = false

    /** Set for the whole time this screen is about a specific session, including
     * after the poll has stopped on an error, so Try again does not open a
     * second quote. */
    private var attachedIntentId: String? = resumeIntentId

    init {
        viewModelScope.launch { _preferWallet.value = paymentPreferenceStore.preferWallet() }
        val explicit = resumeIntentId
        if (explicit != null) {
            resume(explicit)
        } else {
            viewModelScope.launch { attachFromStoreOrEstimate() }
        }
    }

    private fun initialPhase(): SessionPhase {
        if (resumeIntentId != null) return SessionPhase.Resuming
        val peeked = activeSessionStore.peek()
        val decision = SessionEntryResolver.resolve(
            phase = SessionEntryResolver.PhaseKind.Estimating,
            chargePointIdentifier = chargePointIdentifier,
            connectorId = connectorId,
            stored = peeked,
            pollingIntentId = null,
            pollLoopRunning = false,
        )
        return if (decision == SessionEntry.Resume) SessionPhase.Resuming else SessionPhase.Estimating
    }

    private suspend fun attachFromStoreOrEstimate() {
        val stored = activeSessionStore.current()
        when (
            SessionEntryResolver.resolve(
                phase = phaseKind(_phase.value),
                chargePointIdentifier = chargePointIdentifier,
                connectorId = connectorId,
                stored = stored,
                pollingIntentId = attachedIntentId,
                pollLoopRunning = pollLoopRunning,
            )
        ) {
            SessionEntry.Resume -> resume(checkNotNull(stored).intentId)
            SessionEntry.LoadEstimate -> loadEstimate()
            SessionEntry.Keep -> Unit
        }
    }

    fun loadEstimate(estKwh: Double = 20.0) {
        when (_phase.value) {
            is SessionPhase.Active,
            is SessionPhase.Stopping,
            SessionPhase.Authorizing,
            is SessionPhase.RequiresPaymentConfirmation,
            -> return
            else -> Unit
        }
        attachedIntentId = null
        _phase.value = SessionPhase.Estimating
        viewModelScope.launch {
            try {
                val estimate = sessionRepository.estimate(chargePointIdentifier, connectorId, estKwh)
                _phase.value = SessionPhase.Reviewing(estimate)
            } catch (e: ApiError) {
                if (!e.isBenignCancellation()) _phase.value = SessionPhase.Failed(e.userMessage())
            }
        }
    }

    fun setPreferWallet(prefer: Boolean) {
        _preferWallet.value = prefer
        viewModelScope.launch { paymentPreferenceStore.setPreferWallet(prefer) }
    }

    /** [paymentMethodId] null -> the backend resolves the caller's default
     * saved card server-side; [preferWallet] forces a hosted PaymentSheet
     * (Google Pay/new card) confirmation instead, even when a default
     * saved card exists. */
    fun authorize(estKwh: Double, paymentMethodId: String? = null, preferWallet: Boolean = false) {
        _phase.value = SessionPhase.Authorizing
        viewModelScope.launch {
            try {
                val result = sessionRepository.authorize(
                    chargePointIdentifier = chargePointIdentifier,
                    connectorId = connectorId,
                    estKwh = estKwh,
                    paymentMethodId = paymentMethodId,
                    preferWallet = preferWallet,
                )
                if (result.requiresAction == true && result.clientSecret != null) {
                    _phase.value = SessionPhase.RequiresPaymentConfirmation(result.clientSecret, result.paymentIntentId)
                } else {
                    beginPolling(result.paymentIntentId)
                }
            } catch (e: ApiError) {
                if (!e.isBenignCancellation()) _phase.value = SessionPhase.Failed(e.userMessage())
            }
        }
    }

    /** Call after PaymentSheet reports the hosted element was confirmed --
     * the session itself starts asynchronously off the backend's webhook,
     * so this just starts polling for the resulting status. */
    fun paymentConfirmed(intentId: String) {
        beginPolling(intentId)
    }

    /** Re-attaches to an already-authorized session after the app was
     * relaunched mid-charge / reopened from `StationDetailScreen`'s "View
     * active session" CTA. Deliberately re-fetches fresh status rather
     * than trusting anything cached. */
    fun resume(intentId: String) {
        if (pollLoopRunning && attachedIntentId == intentId) return
        val live = _phase.value is SessionPhase.Active || _phase.value is SessionPhase.Stopping
        if (!live) _phase.value = SessionPhase.Resuming
        beginPolling(intentId)
    }

    /** Failed-phase Try again. An attached session is resumed; a failed quote
     * is fetched again. Resuming must not fall through to Pay & charge. */
    fun retry() {
        val id = attachedIntentId ?: resumeIntentId
        if (id != null) resume(id) else loadEstimate()
    }

    /** Surfaces a client-side failure that never touched the API (e.g. the
     * Stripe PaymentSheet itself reporting `.Failed`) through the same
     * [SessionPhase.Failed] phase API errors use. */
    fun markFailed(message: String) {
        _phase.value = SessionPhase.Failed(message)
    }

    fun stop(intentId: String) {
        stopRequested = true
        (_phase.value as? SessionPhase.Active)?.let { _phase.value = SessionPhase.Stopping(it.status) }
        viewModelScope.launch {
            try {
                sessionRepository.stopSession(intentId)
            } catch (e: ApiError) {
                if (e.isBenignCancellation()) return@launch
                stopRequested = false
                if (e.isTransientConnection()) {
                    (_phase.value as? SessionPhase.Stopping)?.let {
                        _phase.value = SessionPhase.Active(it.status)
                    }
                    return@launch
                }
                _phase.value = SessionPhase.Failed(e.userMessage())
            }
        }
    }

    private fun beginPolling(intentId: String) {
        if (pollLoopRunning && attachedIntentId == intentId) return
        val generation = ++pollGeneration
        attachedIntentId = intentId
        pollLoopRunning = true
        pollJob?.cancel()
        viewModelScope.launch {
            activeSessionStore.save(ActiveSessionRef(intentId, chargePointIdentifier, connectorId))
        }
        pollJob = viewModelScope.launch {
            try {
                while (isActive && generation == pollGeneration) {
                    try {
                        val status = sessionRepository.sessionStatus(intentId)
                        if (generation != pollGeneration) return@launch
                        val resolved = SessionStateMachine.resolve(
                            intentStatus = status.status,
                            transactionId = status.transactionId,
                            liveState = null,
                            stopRequested = false,
                        )
                        if (resolved.isTerminal) {
                            activeSessionStore.clear()
                            attachedIntentId = null
                            _phase.value = SessionPhase.Finished(status)
                            return@launch
                        }
                        _phase.value = if (stopRequested) SessionPhase.Stopping(status) else SessionPhase.Active(status)
                    } catch (e: ApiError) {
                        if (generation != pollGeneration) return@launch
                        if (e.isBenignCancellation()) {
                            // The call was aborted (a newer poll, or the tab
                            // going away). That is not a failed session, and
                            // stopping the loop here left the screen on
                            // "Reconnecting…" or the word "Canceled".
                            delay(1_000)
                            continue
                        }
                        // A dropped phone request is not a failed charge.
                        // Keep the charging card and ask for status again.
                        if (e.isTransientConnection()) {
                            delay(3_000)
                            continue
                        }
                        _phase.value = SessionPhase.Failed(e.userMessage())
                        return@launch
                    }
                    delay(3_000)
                    ensureActive()
                }
            } finally {
                if (generation == pollGeneration) pollLoopRunning = false
            }
        }
    }

    private fun phaseKind(phase: SessionPhase): SessionEntryResolver.PhaseKind = when (phase) {
        SessionPhase.Estimating -> SessionEntryResolver.PhaseKind.Estimating
        is SessionPhase.Reviewing -> SessionEntryResolver.PhaseKind.Reviewing
        SessionPhase.Authorizing -> SessionEntryResolver.PhaseKind.Authorizing
        is SessionPhase.RequiresPaymentConfirmation -> SessionEntryResolver.PhaseKind.ConfirmingPayment
        SessionPhase.Resuming -> SessionEntryResolver.PhaseKind.Resuming
        is SessionPhase.Active -> SessionEntryResolver.PhaseKind.Active
        is SessionPhase.Stopping -> SessionEntryResolver.PhaseKind.Stopping
        is SessionPhase.Finished -> SessionEntryResolver.PhaseKind.Finished
        is SessionPhase.Failed -> SessionEntryResolver.PhaseKind.Failed
    }

    fun resolvedState(status: SessionStatus, liveState: String? = null): SessionUiState = SessionStateMachine.resolve(
        intentStatus = status.status,
        transactionId = status.transactionId,
        liveState = liveState,
        stopRequested = stopRequested,
    )

    override fun onCleared() {
        pollJob?.cancel()
    }
}
