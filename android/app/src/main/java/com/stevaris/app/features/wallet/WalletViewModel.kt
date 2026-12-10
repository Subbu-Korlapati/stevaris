package com.stevaris.app.features.wallet

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.dto.PaymentMethodDTO
import com.stevaris.app.core.payments.PaymentPreferenceStore
import com.stevaris.app.core.payments.StripeSetupIntentResolver
import com.stevaris.app.core.payments.WalletRepository
import com.stevaris.app.features.onboarding.userMessage
import com.stripe.android.paymentsheet.PaymentSheetResult
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

/** Which card action a confirmed SetupIntent should complete as -- one
 * shared PaymentSheet call site for both "Add card" and "Replace", but the
 * two need different backend follow-ups (`POST /v1/methods` vs.
 * `POST /v1/methods/{id}/replace`). Direct port of `PendingCardFlow.swift`. */
sealed class PendingCardFlow {
    abstract val clientSecret: String

    data class Add(override val clientSecret: String) : PendingCardFlow()
    data class Replace(override val clientSecret: String, val oldMethod: PaymentMethodDTO) : PendingCardFlow()
}

data class WalletUiState(
    val methods: List<PaymentMethodDTO> = emptyList(),
    val isLoading: Boolean = false,
    val errorMessage: String? = null,
    /** Local-only routing hint for `SessionScreen`'s "Pay & charge" --
     * mirrors `PaymentPreferenceStore` so this screen and the checkout
     * screen never read it out of sync mid-session. */
    val preferWallet: Boolean = false,
    /** Non-null while the "Add card"/"Replace" PaymentSheet is (about to
     * be) presented -- `WalletScreen` reacts to this becoming non-null by
     * presenting the PaymentSheet. */
    val pendingCardFlow: PendingCardFlow? = null,
    val isPreparingCardSheet: Boolean = false,
)

/**
 * Payment method management -- direct port of `WalletViewModel.swift`.
 * Backs [WalletScreen]. See [WalletRepository] for the underlying
 * `/v1/methods*` calls and [StripeSetupIntentResolver] for how a completed
 * SetupIntent's `pm_...` id is recovered.
 */
@HiltViewModel
class WalletViewModel @Inject constructor(
    private val walletRepository: WalletRepository,
    private val setupIntentResolver: StripeSetupIntentResolver,
    private val paymentPreferenceStore: PaymentPreferenceStore,
) : ViewModel() {

    private val _uiState = MutableStateFlow(WalletUiState())
    val uiState: StateFlow<WalletUiState> = _uiState.asStateFlow()

    init {
        load()
    }

    fun load() {
        _uiState.update { it.copy(isLoading = it.methods.isEmpty(), errorMessage = null) }
        viewModelScope.launch {
            val preferWallet = paymentPreferenceStore.preferWallet()
            try {
                val methods = walletRepository.paymentMethods()
                _uiState.update { it.copy(methods = methods, isLoading = false, preferWallet = preferWallet) }
            } catch (e: ApiError) {
                _uiState.update { it.copy(isLoading = false, errorMessage = e.userMessage(), preferWallet = preferWallet) }
            }
        }
    }

    /** Creates a fresh SetupIntent and stages the "Add card" flow --
     * [WalletScreen] reacts to [WalletUiState.pendingCardFlow] becoming
     * non-null by presenting the PaymentSheet. */
    fun startAddCard() {
        if (_uiState.value.isPreparingCardSheet) return
        _uiState.update { it.copy(isPreparingCardSheet = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                val intent = walletRepository.createSetupIntent()
                _uiState.update {
                    it.copy(isPreparingCardSheet = false, pendingCardFlow = PendingCardFlow.Add(intent.clientSecret))
                }
            } catch (e: ApiError) {
                _uiState.update { it.copy(isPreparingCardSheet = false, errorMessage = e.userMessage()) }
            }
        }
    }

    /** Same as [startAddCard], but for swapping out an existing card (e.g.
     * expired/reissued) via `POST /v1/methods/{id}/replace` instead of a
     * plain add. */
    fun startReplace(method: PaymentMethodDTO) {
        if (_uiState.value.isPreparingCardSheet) return
        _uiState.update { it.copy(isPreparingCardSheet = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                val intent = walletRepository.createSetupIntent()
                _uiState.update {
                    it.copy(
                        isPreparingCardSheet = false,
                        pendingCardFlow = PendingCardFlow.Replace(intent.clientSecret, method),
                    )
                }
            } catch (e: ApiError) {
                _uiState.update { it.copy(isPreparingCardSheet = false, errorMessage = e.userMessage()) }
            }
        }
    }

    /** Called once the PaymentSheet staged by [startAddCard]/[startReplace]
     * resolves. Cancellation is silent; an actual failure surfaces via
     * [WalletUiState.errorMessage]. */
    fun handleCardSheetResult(result: PaymentSheetResult, flow: PendingCardFlow) {
        _uiState.update { it.copy(pendingCardFlow = null) }
        when (result) {
            is PaymentSheetResult.Canceled -> return
            is PaymentSheetResult.Failed -> {
                _uiState.update { it.copy(errorMessage = result.error.message ?: "The card couldn't be saved.") }
            }
            is PaymentSheetResult.Completed -> {
                viewModelScope.launch {
                    try {
                        val paymentMethodId = setupIntentResolver.paymentMethodId(flow.clientSecret)
                        when (flow) {
                            is PendingCardFlow.Add ->
                                walletRepository.savePaymentMethod(paymentMethodId, setDefault = _uiState.value.methods.isEmpty())
                            is PendingCardFlow.Replace ->
                                walletRepository.replacePaymentMethod(flow.oldMethod.id, paymentMethodId)
                        }
                        load()
                    } catch (e: ApiError) {
                        _uiState.update { it.copy(errorMessage = e.userMessage()) }
                    } catch (e: Exception) {
                        _uiState.update { it.copy(errorMessage = e.message ?: "The card couldn't be saved.") }
                    }
                }
            }
        }
    }

    fun delete(method: PaymentMethodDTO) {
        viewModelScope.launch {
            try {
                walletRepository.deletePaymentMethod(method.id)
                _uiState.update { it.copy(methods = it.methods.filterNot { m -> m.id == method.id }) }
            } catch (e: ApiError) {
                _uiState.update { it.copy(errorMessage = e.userMessage()) }
            }
        }
    }

    /** Wires up `POST /v1/methods/{id}/default`. Also flips the local
     * wallet preference back to "saved card" -- picking a specific card as
     * default is an unambiguous signal the driver wants THIS card charged
     * next, not Google Pay. */
    fun setDefault(method: PaymentMethodDTO) {
        if (method.isDefault) return
        viewModelScope.launch {
            try {
                walletRepository.setDefaultPaymentMethod(method.id)
                setPreferWallet(false)
                load()
            } catch (e: ApiError) {
                _uiState.update { it.copy(errorMessage = e.userMessage()) }
            }
        }
    }

    fun setPreferWallet(prefer: Boolean) {
        _uiState.update { it.copy(preferWallet = prefer) }
        viewModelScope.launch { paymentPreferenceStore.setPreferWallet(prefer) }
    }
}
