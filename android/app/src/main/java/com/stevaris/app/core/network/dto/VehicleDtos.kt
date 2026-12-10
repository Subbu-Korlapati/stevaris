package com.stevaris.app.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** `GET /v1/vehicles` item. Mirrors `Vehicle` in `APIModels.swift`. */
@Serializable
data class Vehicle(
    val id: String,
    val nickname: String? = null,
    val make: String? = null,
    val model: String? = null,
    @SerialName("model_year") val modelYear: Int? = null,
    @SerialName("connector_type") val connectorType: String? = null,
    @SerialName("max_ac_kw") val maxAcKw: Double? = null,
    @SerialName("charge_port_location") val chargePortLocation: String? = null,
    @SerialName("is_default") val isDefault: Boolean = false,
)

@Serializable
data class VehiclesList(
    val vehicles: List<Vehicle> = emptyList(),
)

/** Create and update share one body. Unused fields stay null and are omitted. */
@Serializable
data class VehicleWriteRequest(
    val nickname: String? = null,
    val make: String? = null,
    val model: String? = null,
    @SerialName("model_year") val modelYear: Int? = null,
    @SerialName("connector_type") val connectorType: String? = null,
    @SerialName("max_ac_kw") val maxAcKw: Double? = null,
    @SerialName("charge_port_location") val chargePortLocation: String? = null,
    @SerialName("is_default") val isDefault: Boolean? = null,
)
