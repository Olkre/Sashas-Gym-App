package space.sgym.core.convex.di

import dagger.Binds
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import dev.convex.android.ConvexClientWithAuth
import javax.inject.Qualifier
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.serialization.json.Json
import space.sgym.core.convex.AuthSession
import space.sgym.core.convex.ConvexAuthProvider
import space.sgym.core.convex.ConvexConfig
import space.sgym.core.convex.KeystoreTokenStore
import space.sgym.core.convex.TokenStore

@Qualifier
@Retention(AnnotationRetention.BINARY)
annotation class ApplicationScope

@Module
@InstallIn(SingletonComponent::class)
internal interface ConvexBindings {
    @Binds
    fun bindTokenStore(impl: KeystoreTokenStore): TokenStore
}

@Module
@InstallIn(SingletonComponent::class)
internal object ConvexModule {

    @Provides
    @Singleton
    fun provideJson(): Json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
        coerceInputValues = true
    }

    @Provides
    @Singleton
    @ApplicationScope
    fun provideApplicationScope(): CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    /** One WebSocket client for the whole app; it is cheap to keep and reconnects itself. */
    @Provides
    @Singleton
    fun provideConvexClient(
        config: ConvexConfig,
        authProvider: ConvexAuthProvider,
        @ApplicationScope scope: CoroutineScope,
    ): ConvexClientWithAuth<AuthSession> = ConvexClientWithAuth(config.deploymentUrl, authProvider, scope)
}
