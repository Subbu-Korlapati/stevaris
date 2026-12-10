package com.stevaris.app.features.vehicles

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.dto.Vehicle
import com.stevaris.app.core.network.dto.VehicleWriteRequest
import com.stevaris.app.core.vehicles.VehicleRepository
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

data class VehiclesUiState(
    val vehicles: List<Vehicle> = emptyList(),
    val isLoading: Boolean = true,
    val errorMessage: String? = null,
)

@HiltViewModel
class VehiclesViewModel @Inject constructor(
    private val vehicleRepository: VehicleRepository,
) : ViewModel() {
    private val _uiState = MutableStateFlow(VehiclesUiState())
    val uiState: StateFlow<VehiclesUiState> = _uiState.asStateFlow()

    init {
        load()
    }

    fun load() {
        viewModelScope.launch {
            _uiState.update { it.copy(isLoading = true, errorMessage = null) }
            try {
                _uiState.value = VehiclesUiState(vehicles = vehicleRepository.list(), isLoading = false)
            } catch (e: ApiError) {
                _uiState.update { it.copy(isLoading = false, errorMessage = e.userMessage()) }
            }
        }
    }

    fun delete(vehicle: Vehicle) {
        viewModelScope.launch {
            try {
                vehicleRepository.delete(vehicle.id)
                load()
            } catch (e: ApiError) {
                _uiState.update { it.copy(errorMessage = e.userMessage()) }
            }
        }
    }

    fun setDefault(vehicle: Vehicle) {
        if (vehicle.isDefault) return
        viewModelScope.launch {
            try {
                vehicleRepository.update(vehicle.id, VehicleWriteRequest(isDefault = true))
                load()
            } catch (e: ApiError) {
                _uiState.update { it.copy(errorMessage = e.userMessage()) }
            }
        }
    }
}

data class VehicleFormUiState(
    val nickname: String = "",
    val make: String = "",
    val model: String = "",
    val modelYear: String = "",
    val connectorType: String = "Type2",
    val maxAcKw: String = "",
    val chargePortLocation: String? = null,
    val isDefault: Boolean = false,
    val isEditing: Boolean = false,
    val isSubmitting: Boolean = false,
    val errorMessage: String? = null,
    val saved: Boolean = false,
)

@HiltViewModel
class VehicleFormViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val vehicleRepository: VehicleRepository,
) : ViewModel() {
    private val vehicleId: String? = savedStateHandle.get<String>("vehicleId")?.takeIf { it.isNotBlank() }
    private val _uiState = MutableStateFlow(VehicleFormUiState())
    val uiState: StateFlow<VehicleFormUiState> = _uiState.asStateFlow()

    init {
        val id = vehicleId
        if (id != null) {
            _uiState.update { it.copy(isEditing = true) }
            viewModelScope.launch {
            try {
                val vehicle = vehicleRepository.list().firstOrNull { it.id == id } ?: return@launch
                _uiState.value = VehicleFormUiState(
                    isEditing = true,
                    nickname = vehicle.nickname.orEmpty(),
                    make = vehicle.make.orEmpty(),
                    model = vehicle.model.orEmpty(),
                    modelYear = vehicle.modelYear?.toString().orEmpty(),
                    connectorType = vehicle.connectorType ?: "Type2",
                    maxAcKw = vehicle.maxAcKw?.toString().orEmpty(),
                    chargePortLocation = vehicle.chargePortLocation,
                    isDefault = vehicle.isDefault,
                )
            } catch (e: ApiError) {
                _uiState.update { it.copy(errorMessage = e.userMessage()) }
            }
            }
        }
    }

    fun update(transform: (VehicleFormUiState) -> VehicleFormUiState) {
        _uiState.update(transform)
    }

    fun save() {
        val current = _uiState.value
        viewModelScope.launch {
            _uiState.update { it.copy(isSubmitting = true, errorMessage = null) }
            val body = VehicleWriteRequest(
                nickname = current.nickname.ifBlank { null },
                make = current.make.ifBlank { null },
                model = current.model.ifBlank { null },
                modelYear = current.modelYear.toIntOrNull(),
                connectorType = current.connectorType,
                maxAcKw = current.maxAcKw.toDoubleOrNull(),
                chargePortLocation = current.chargePortLocation,
                isDefault = current.isDefault,
            )
            try {
                val id = vehicleId
                if (id == null) vehicleRepository.add(body) else vehicleRepository.update(id, body)
                _uiState.update { it.copy(isSubmitting = false, saved = true) }
            } catch (e: ApiError) {
                _uiState.update { it.copy(isSubmitting = false, errorMessage = e.userMessage()) }
            }
        }
    }
}
