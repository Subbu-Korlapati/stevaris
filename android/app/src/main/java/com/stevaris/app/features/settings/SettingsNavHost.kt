package com.stevaris.app.features.settings

import androidx.compose.runtime.Composable
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.stevaris.app.features.vehicles.VehicleFormScreen
import com.stevaris.app.features.vehicles.VehiclesScreen

private const val ROUTE_HOME = "settings_home"
private const val ROUTE_CHANGE_PASSWORD = "settings_change_password"
private const val ROUTE_UPDATE_EMAIL = "settings_update_email"
private const val ROUTE_UPDATE_MOBILE = "settings_update_mobile"
private const val ROUTE_VEHICLES = "settings_vehicles"
private const val ROUTE_VEHICLE_FORM = "settings_vehicle_form?vehicleId={vehicleId}"

/**
 * Nested nav graph for the Settings tab, the same shape as
 * [com.stevaris.app.features.discover.DiscoverNavHost] -- a single push
 * stack scoped to this tab (home -> change password / update email),
 * independent of the other tabs' own back stacks. Previously the Settings
 * tab had no nested graph at all since it was profile+sign-out only; see
 * `SettingsScreen`'s doc comment for what moved here.
 */
@Composable
fun SettingsNavHost() {
    val navController = rememberNavController()
    NavHost(navController = navController, startDestination = ROUTE_HOME) {
        composable(ROUTE_HOME) {
            SettingsScreen(
                onChangePassword = { navController.navigate(ROUTE_CHANGE_PASSWORD) },
                onUpdateEmail = { navController.navigate(ROUTE_UPDATE_EMAIL) },
                onUpdateMobile = { navController.navigate(ROUTE_UPDATE_MOBILE) },
                onVehicles = { navController.navigate(ROUTE_VEHICLES) },
            )
        }
        composable(ROUTE_VEHICLES) {
            VehiclesScreen(
                onBack = navController::popBackStack,
                onAdd = { navController.navigate("settings_vehicle_form") },
                onEdit = { id -> navController.navigate("settings_vehicle_form?vehicleId=$id") },
            )
        }
        composable(
            route = ROUTE_VEHICLE_FORM,
            arguments = listOf(
                navArgument("vehicleId") {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
            ),
        ) {
            VehicleFormScreen(onBack = navController::popBackStack)
        }
        composable(ROUTE_CHANGE_PASSWORD) {
            ChangePasswordScreen(onBack = navController::popBackStack)
        }
        composable(ROUTE_UPDATE_EMAIL) {
            UpdateEmailScreen(onBack = navController::popBackStack)
        }
        composable(ROUTE_UPDATE_MOBILE) {
            UpdateMobileNumberScreen(onBack = navController::popBackStack)
        }
    }
}
