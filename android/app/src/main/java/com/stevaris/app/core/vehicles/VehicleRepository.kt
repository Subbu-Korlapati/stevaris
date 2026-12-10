package com.stevaris.app.core.vehicles

import com.stevaris.app.core.network.ApiService
import com.stevaris.app.core.network.apiCall
import com.stevaris.app.core.network.dto.Vehicle
import com.stevaris.app.core.network.dto.VehicleWriteRequest
import kotlinx.serialization.json.Json
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class VehicleRepository @Inject constructor(
    private val apiService: ApiService,
    private val json: Json,
) {
    suspend fun list(): List<Vehicle> = apiCall(json) { apiService.vehicles() }.vehicles

    suspend fun add(body: VehicleWriteRequest): Vehicle = apiCall(json) { apiService.addVehicle(body) }

    suspend fun update(id: String, body: VehicleWriteRequest): Vehicle =
        apiCall(json) { apiService.updateVehicle(id, body) }

    suspend fun delete(id: String) {
        apiCall(json) { apiService.deleteVehicle(id) }
    }
}
