package com.stevaris.app.core.network

import com.stevaris.app.BuildConfig
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import kotlinx.serialization.json.Json
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.logging.HttpLoggingInterceptor
import com.jakewharton.retrofit2.converter.kotlinx.serialization.asConverterFactory
import retrofit2.Retrofit
import retrofit2.create
import javax.inject.Qualifier
import javax.inject.Singleton

/** Marks the [OkHttpClient]/[Retrofit] pair used for normal, authenticated
 * app traffic (auth-interceptor + refresh-on-401 attached). */
@Qualifier
@Retention(AnnotationRetention.BINARY)
annotation class AuthenticatedClient

/** Marks the plain [OkHttpClient]/[Retrofit] pair used only for
 * [TokenRefreshApi] -- see that interface's doc comment for why it must
 * NOT share the authenticated client. */
@Qualifier
@Retention(AnnotationRetention.BINARY)
annotation class PlainClient

@Module
@InstallIn(SingletonComponent::class)
object NetworkModule {

    /**
     * Placeholder payment-API host, shared with iOS `AppConfig.apiBaseURL`.
     * Sourced from `BuildConfig` (set per build type in `app/build.gradle.kts`)
     * so a staging host is a Gradle change, not a code change.
     */
    private const val BASE_URL_SUFFIX = "/"

    @Provides
    @Singleton
    fun provideJson(): Json = Json {
        ignoreUnknownKeys = true
        coerceInputValues = true
        explicitNulls = false
    }

    private fun loggingInterceptor(): HttpLoggingInterceptor = HttpLoggingInterceptor().apply {
        // BODY logging is deliberately Debug-build-only in intent -- flip
        // this to a BuildConfig.DEBUG check before wiring a release
        // signing config, so no request/response body (which can include
        // a bearer token or PAN-adjacent data) is ever logged in a
        // production build. Never logs card data itself either way -- see
        // the workspace's "never log card data" rule -- since PANs never
        // transit this app's own network layer to begin with.
        level = if (BuildConfig.DEBUG) HttpLoggingInterceptor.Level.BASIC else HttpLoggingInterceptor.Level.NONE
    }

    @Provides
    @Singleton
    @PlainClient
    fun providePlainOkHttpClient(): OkHttpClient = OkHttpClient.Builder()
        .addInterceptor(loggingInterceptor())
        .build()

    @Provides
    @Singleton
    @AuthenticatedClient
    fun provideAuthenticatedOkHttpClient(
        authInterceptor: AuthInterceptor,
        tokenAuthenticator: TokenAuthenticator,
    ): OkHttpClient = OkHttpClient.Builder()
        .addInterceptor(authInterceptor)
        .authenticator(tokenAuthenticator)
        .addInterceptor(loggingInterceptor())
        .build()

    @Provides
    @Singleton
    @PlainClient
    fun providePlainRetrofit(@PlainClient okHttpClient: OkHttpClient, json: Json): Retrofit =
        Retrofit.Builder()
            .baseUrl(BuildConfig.API_BASE_URL + BASE_URL_SUFFIX)
            .client(okHttpClient)
            .addConverterFactory(json.asConverterFactory("application/json".toMediaType()))
            .build()

    @Provides
    @Singleton
    @AuthenticatedClient
    fun provideAuthenticatedRetrofit(@AuthenticatedClient okHttpClient: OkHttpClient, json: Json): Retrofit =
        Retrofit.Builder()
            .baseUrl(BuildConfig.API_BASE_URL + BASE_URL_SUFFIX)
            .client(okHttpClient)
            .addConverterFactory(json.asConverterFactory("application/json".toMediaType()))
            .build()

    @Provides
    @Singleton
    fun provideTokenRefreshApi(@PlainClient retrofit: Retrofit): TokenRefreshApi = retrofit.create()

    @Provides
    @Singleton
    fun provideApiService(@AuthenticatedClient retrofit: Retrofit): ApiService = retrofit.create()
}
