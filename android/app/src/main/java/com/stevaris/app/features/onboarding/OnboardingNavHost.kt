package com.stevaris.app.features.onboarding

import androidx.compose.runtime.Composable
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.stevaris.app.navigation.Routes
import java.net.URLEncoder

private const val FORGOT_PASSWORD_ROUTE = "${Routes.FORGOT_PASSWORD}?email={email}"

/**
 * Nested nav graph for the signed-out flow. iOS presents Login/Register as
 * SHEETS over one `WelcomeView` (`OnboardingRootView.swift`) rather than a
 * push stack -- this uses Navigation Compose's normal push transitions
 * instead, since a bottom-sheet-style presentation isn't the idiomatic
 * Android pattern for a full-screen form; the underlying screen content
 * and field-for-field layout (Google button, "OR" divider, email+password
 * fallback) is preserved exactly.
 */
@Composable
fun OnboardingNavHost() {
    val navController = rememberNavController()
    NavHost(navController = navController, startDestination = Routes.WELCOME) {
        composable(Routes.WELCOME) {
            WelcomeScreen(
                onSignUp = { navController.navigate(Routes.REGISTER) },
                onLogIn = { navController.navigate(Routes.LOGIN) },
            )
        }
        composable(Routes.LOGIN) {
            LoginScreen(
                onBack = navController::popBackStack,
                onForgotPassword = { email ->
                    val encoded = URLEncoder.encode(email, "UTF-8")
                    navController.navigate("${Routes.FORGOT_PASSWORD}?email=$encoded")
                },
            )
        }
        composable(Routes.REGISTER) {
            RegisterScreen(onBack = navController::popBackStack)
        }
        composable(
            route = FORGOT_PASSWORD_ROUTE,
            arguments = listOf(navArgument("email") { type = NavType.StringType; defaultValue = "" }),
        ) {
            ForgotPasswordScreen(onBack = navController::popBackStack)
        }
    }
}
