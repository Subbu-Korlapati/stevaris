package com.stevaris.app.features.discover

import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.stevaris.app.features.history.ReceiptScreen
import com.stevaris.app.features.history.SessionProofScreen
import com.stevaris.app.features.scan.ScanChargerScreen
import com.stevaris.app.features.session.SessionScreen

private const val ARG_CHARGE_POINT_IDENTIFIER = "chargePointIdentifier"
private const val ARG_CONNECTOR_ID = "connectorId"
private const val ARG_RESUME_INTENT_ID = "resumeIntentId"
private const val ARG_INTENT_ID = "intentId"
private const val ROUTE_MAP = "discover_map"
private const val ROUTE_SCAN = "discover_scan"
private const val ROUTE_STATION_DETAIL = "station_detail/{$ARG_CHARGE_POINT_IDENTIFIER}"
private const val ROUTE_ARRIVAL_MODE = "arrival_mode/{$ARG_CHARGE_POINT_IDENTIFIER}"
private const val ROUTE_SESSION =
    "session/{$ARG_CHARGE_POINT_IDENTIFIER}?$ARG_CONNECTOR_ID={$ARG_CONNECTOR_ID}&$ARG_RESUME_INTENT_ID={$ARG_RESUME_INTENT_ID}"

/**
 * Nested nav graph for the Discover tab. Map, scan, station detail, arrival
 * info, the live session, and the receipt or proof that session ends on.
 */
@Composable
fun DiscoverNavHost(onOpenWallet: () -> Unit = {}) {
    val navController = rememberNavController()
    NavHost(navController = navController, startDestination = ROUTE_MAP) {
        composable(ROUTE_MAP) {
            DiscoverMapScreen(
                onStationClick = { chargePointIdentifier ->
                    navController.navigate("station_detail/${Uri.encode(chargePointIdentifier)}")
                },
                onScanClick = { navController.navigate(ROUTE_SCAN) },
                onResumeSession = { ref ->
                    navController.navigate(sessionRoute(ref.chargePointIdentifier, ref.connectorId, ref.intentId))
                },
            )
        }
        composable(ROUTE_SCAN) {
            ScanChargerScreen(
                onBack = navController::popBackStack,
                onResolved = { chargePointIdentifier ->
                    navController.navigate("station_detail/${Uri.encode(chargePointIdentifier)}") {
                        popUpTo(ROUTE_SCAN) { inclusive = true }
                    }
                },
            )
        }
        composable(
            route = ROUTE_STATION_DETAIL,
            arguments = listOf(navArgument(ARG_CHARGE_POINT_IDENTIFIER) { type = NavType.StringType }),
        ) {
            StationDetailScreen(
                onArrivalModeClick = { chargePointIdentifier ->
                    navController.navigate("arrival_mode/${Uri.encode(chargePointIdentifier)}")
                },
                onStartSession = { chargePointIdentifier, connectorId, resumeIntentId ->
                    navController.navigate(sessionRoute(chargePointIdentifier, connectorId, resumeIntentId))
                },
                onBack = { navController.popBackStack() },
            )
        }
        composable(
            route = ROUTE_ARRIVAL_MODE,
            arguments = listOf(navArgument(ARG_CHARGE_POINT_IDENTIFIER) { type = NavType.StringType }),
        ) {
            ArrivalModeScreen(onBack = { navController.popBackStack() })
        }
        composable(
            route = ROUTE_SESSION,
            arguments = listOf(
                navArgument(ARG_CHARGE_POINT_IDENTIFIER) { type = NavType.StringType },
                navArgument(ARG_CONNECTOR_ID) { type = NavType.StringType; nullable = true; defaultValue = null },
                navArgument(ARG_RESUME_INTENT_ID) { type = NavType.StringType; nullable = true; defaultValue = null },
            ),
        ) {
            SessionScreen(
                onBack = { navController.popBackStack() },
                onOpenReceipt = { navController.navigate("receipt/${Uri.encode(it)}") },
                onOpenProof = { navController.navigate("proof/${Uri.encode(it)}") },
                onOpenWallet = onOpenWallet,
            )
        }
        composable(
            route = "receipt/{$ARG_INTENT_ID}",
            arguments = listOf(navArgument(ARG_INTENT_ID) { type = NavType.StringType }),
        ) { entry ->
            val intentId = entry.arguments?.getString(ARG_INTENT_ID).orEmpty()
            ReceiptScreen(
                onBack = navController::popBackStack,
                onOpenProof = { navController.navigate("proof/${Uri.encode(intentId)}") },
            )
        }
        composable(
            route = "proof/{$ARG_INTENT_ID}",
            arguments = listOf(navArgument(ARG_INTENT_ID) { type = NavType.StringType }),
        ) {
            SessionProofScreen(onBack = navController::popBackStack)
        }
    }
}

private fun sessionRoute(chargePointIdentifier: String, connectorId: Int?, resumeIntentId: String?): String {
    val query = buildString {
        val params = mutableListOf<String>()
        if (connectorId != null) params += "$ARG_CONNECTOR_ID=$connectorId"
        if (resumeIntentId != null) params += "$ARG_RESUME_INTENT_ID=${Uri.encode(resumeIntentId)}"
        if (params.isNotEmpty()) append("?").append(params.joinToString("&"))
    }
    return "session/${Uri.encode(chargePointIdentifier)}$query"
}
