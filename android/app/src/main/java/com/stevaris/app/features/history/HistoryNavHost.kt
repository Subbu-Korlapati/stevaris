package com.stevaris.app.features.history

import androidx.compose.runtime.Composable
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument

private const val ROUTE_HOME = "history_home"
private const val ARG_INTENT_ID = "intentId"

@Composable
fun HistoryNavHost() {
    val navController = rememberNavController()
    NavHost(navController = navController, startDestination = ROUTE_HOME) {
        composable(ROUTE_HOME) {
            HistoryScreen(
                onOpenReceipt = { navController.navigate("receipt/$it") },
                onOpenProof = { navController.navigate("proof/$it") },
            )
        }
        composable(
            route = "receipt/{$ARG_INTENT_ID}",
            arguments = listOf(navArgument(ARG_INTENT_ID) { type = NavType.StringType }),
        ) { entry ->
            val intentId = entry.arguments?.getString(ARG_INTENT_ID).orEmpty()
            ReceiptScreen(
                onBack = navController::popBackStack,
                onOpenProof = { navController.navigate("proof/$intentId") },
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
