package com.stevaris.app.navigation

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.CreditCard
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Map
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.navigation.NavDestination.Companion.hierarchy
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import com.stevaris.app.features.discover.DiscoverNavHost
import com.stevaris.app.features.history.HistoryNavHost
import com.stevaris.app.features.settings.SettingsNavHost
import com.stevaris.app.features.wallet.WalletScreen

private data class Tab(val route: String, val label: String, val icon: androidx.compose.ui.graphics.vector.ImageVector)

private val tabs = listOf(
    Tab(Routes.DISCOVER, "Discover", Icons.Filled.Map),
    Tab(Routes.HISTORY, "Activity", Icons.Filled.History),
    Tab(Routes.WALLET, "Wallet", Icons.Filled.CreditCard),
    Tab(Routes.SETTINGS, "Settings", Icons.Filled.AccountCircle),
)

/**
 * Direct analogue of `MainTabView.swift`'s 4-tab `TabView`
 * (Discover/Activity/Wallet/Settings). Discover hosts the map, scan, station,
 * and session stack. Activity hosts history, receipts, and session proof.
 * Arrival geofencing stays off: it needs a foreground-service decision, and
 * the backend push path is APNs only.
 */
@Composable
fun MainTabScaffold() {
    val navController = rememberNavController()

    Scaffold(
        // Same fix as `AppNavHost`'s root `Scaffold` -- no `topBar` here
        // (each tab's own nested screen owns its own `TopAppBar`/status-bar
        // inset), and `NavigationBar` below already pads itself above the
        // gesture/3-button nav bar via its own `NavigationBarDefaults
        // .windowInsets`. Leaving the default `contentWindowInsets` would
        // reserve a SECOND copy of the status-bar height on top of
        // `AppNavHost`'s (now zeroed) own, which is exactly the "map screen
        // isn't full screen, big blank gap above the title" bug.
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        bottomBar = {
            val backStackEntry by navController.currentBackStackEntryAsState()
            val currentDestination = backStackEntry?.destination
            NavigationBar {
                tabs.forEach { tab ->
                    val selected = currentDestination?.hierarchy?.any { it.route == tab.route } == true
                    NavigationBarItem(
                        selected = selected,
                        onClick = {
                            navController.navigate(tab.route) {
                                popUpTo(navController.graph.findStartDestination().id) { saveState = true }
                                launchSingleTop = true
                                restoreState = true
                            }
                        },
                        icon = { Icon(tab.icon, contentDescription = tab.label) },
                        label = { Text(tab.label) },
                    )
                }
            }
        },
    ) { padding ->
        NavHost(
            navController = navController,
            startDestination = Routes.DISCOVER,
            modifier = Modifier.padding(padding),
        ) {
            composable(Routes.DISCOVER) {
                DiscoverNavHost(
                    onOpenWallet = {
                        navController.navigate(Routes.WALLET) {
                            popUpTo(navController.graph.findStartDestination().id) { saveState = true }
                            launchSingleTop = true
                            restoreState = true
                        }
                    },
                )
            }
            composable(Routes.HISTORY) { HistoryNavHost() }
            composable(Routes.WALLET) { WalletScreen() }
            composable(Routes.SETTINGS) { SettingsNavHost() }
        }
    }
}
