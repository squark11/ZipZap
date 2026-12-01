using System.Diagnostics;
using System.Security.Claims;
using System.Text;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi.Models;
using ZipZap.Api.Configuration;
using ZipZap.Api.Middleware;
using ZipZap.Api.Operations;
using ZipZap.Api.Security;
using ZipZap.BuildingBlocks.DependencyInjection;
using ZipZap.BuildingBlocks.Domain;
using ZipZap.BuildingBlocks.Inbox;
using ZipZap.BuildingBlocks.MultiTenancy;
using ZipZap.BuildingBlocks.Persistence;
using ZipZap.BuildingBlocks.Security;
using ZipZap.Modules.Catalog.Application;
using ZipZap.Modules.Identity.Application;
using ZipZap.Modules.Ordering.Application;
using ZipZap.Modules.Identity;
using ZipZap.Modules.Identity.Api;
using ZipZap.Modules.Catalog;
using ZipZap.Modules.Catalog.Api;
using ZipZap.Modules.Ordering;
using ZipZap.Modules.Ordering.Api;
using ZipZap.Modules.Payments;
using ZipZap.Modules.Payments.Api;
using ZipZap.Modules.Payments.Infrastructure;
using ZipZap.Modules.Delivery;
using ZipZap.Modules.Delivery.Api;
using ZipZap.Modules.Notifications;
using ZipZap.Modules.Notifications.Api;
using ZipZap.Modules.Integrations;
using ZipZap.Modules.Integrations.Api;
using ZipZap.Modules.Audit;
using ZipZap.Modules.Audit.Api;
using ZipZap.Modules.Feedback;
using ZipZap.Modules.Feedback.Api;

var builder = WebApplication.CreateBuilder(args);

// --- Twardy guard sekretów (fail-fast) ---
// Działa na produkcji ORAZ w trybie publicznego pilotażu (Pilot:Public=true) — także gdy
// ASPNETCORE_ENVIRONMENT=Development. Nie polegamy wyłącznie na IsProduction().
var guardProblems = HardeningGuard.Check(builder.Configuration, builder.Environment.IsProduction());
if (guardProblems.Count > 0)
    throw new InvalidOperationException(
        "Konfiguracja niebezpieczna/niekompletna dla środowiska publicznego:\n - " +
        string.Join("\n - ", guardProblems) +
        "\nUstaw powyższe zmienne środowiskowe (patrz PRODUCTION_SETUP.md).");

// --- Wspólny rdzeń (event bus in-process/RabbitMQ, outbox dispatcher, kontekst najemcy) ---
builder.Services.AddBuildingBlocks(builder.Configuration);

// --- Moduły ---
builder.Services.AddIdentityModule(builder.Configuration);
builder.Services.AddCatalogModule(builder.Configuration);
builder.Services.AddOrderingModule(builder.Configuration);
builder.Services.AddPaymentsModule(builder.Configuration);
builder.Services.AddDeliveryModule(builder.Configuration);
builder.Services.AddNotificationsModule(builder.Configuration);
builder.Services.AddIntegrationsModule();
builder.Services.AddAuditModule(builder.Configuration);
builder.Services.AddFeedbackModule(builder.Configuration);

// --- Uwierzytelnianie / autoryzacja (JWT) ---
var jwt = builder.Configuration.GetSection("Jwt");
var signingKey = new SymmetricSecurityKey(
    Encoding.UTF8.GetBytes(jwt["SigningKey"] ?? throw new InvalidOperationException("Brak Jwt:SigningKey.")));

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuer = jwt["Issuer"],
            ValidateAudience = true,
            ValidAudience = jwt["Audience"],
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = signingKey,
            ValidateLifetime = true,
            ClockSkew = TimeSpan.FromSeconds(30),
            RoleClaimType = ClaimTypes.Role,
            NameClaimType = "sub",
        };
    });

// Konfiguracja edytowana w panelu + klucze Data Protection — w Postgresie (schemat `platform`), nie w App_Data:
// hosting bez trwałego dysku (Render free) czyści App_Data przy każdym wdrożeniu.
builder.Services.AddDbContext<PlatformConfigDbContext>(o => o.UseNpgsql(
    builder.Configuration.GetConnectionString("Postgres") ?? throw new InvalidOperationException("Brak connection stringa 'Postgres'."),
    npg => npg.MigrationsHistoryTable("__ef_migrations_history", PlatformConfigDbContext.Schema)));
builder.Services.AddScoped<IModuleDbMigrator, EfCoreModuleMigrator<PlatformConfigDbContext>>();
builder.Services.AddSingleton<IConfigDocuments, PostgresConfigDocuments>();

builder.Services.AddSingleton<PlatformSettingsStore>();
builder.Services.AddSingleton<StartupReadiness>();

// Data Protection — szyfrowanie sekretów integracji at-rest; pierścień kluczy w bazie (wspólny dla instancji,
// przeżywa wdrożenia — inaczej po restarcie nie odszyfrujemy zapisanych tokenów).
builder.Services.AddDataProtection()
    .SetApplicationName("ZipZap")
    .PersistKeysToDbContext<PlatformConfigDbContext>();
builder.Services.AddSingleton<StoreIntegrationStore>();
// Nadpisz domyślny (null) resolver realnym adapterem nad magazynem integracji sklepów.
builder.Services.AddSingleton<ZipZap.Modules.Payments.Application.IStorePaymentGateway, StorePaymentGatewayAdapter>();
builder.Services.AddSingleton<StoreBillingStore>();
builder.Services.AddSingleton<StoreLegalStore>();
// Nadpisz domyślny (null) provider polityki prawnej sklepu adapterem nad magazynem dokumentów.
builder.Services.AddSingleton<ZipZap.Modules.Ordering.Application.IStoreLegalPolicyProvider, StoreLegalPolicyAdapter>();
// Moduł dostaw: kierowcy (stan z tożsamości) i dane dostawy zamówień — nadpisują domyślne „zamknięte" porty.
builder.Services.AddScoped<ZipZap.Modules.Delivery.Application.IDriverDirectory, DriverDirectoryAdapter>();
builder.Services.AddScoped<ZipZap.Modules.Delivery.Application.IOrderContactProvider, OrderContactAdapter>();
builder.Services.AddScoped<ZipZap.Modules.Delivery.Application.IPickupPointProvider, PickupPointAdapter>();
builder.Services.AddSingleton<PlatformIntegrationsStore>();
builder.Services.AddSingleton<CustomerAppUrlProvider>();
// Realny sender e-mail. Priorytet: HTTP API dostawcy (Resend/Brevo, port 443 — Render blokuje SMTP),
// z fallbackiem na SMTP/MailKit (lokalnie / hosting bez blokady portów). Nadpisuje mock LoggingEmailSender.
builder.Services.AddScoped<SmtpEmailSender>();
builder.Services.AddHttpClient<ZipZap.Modules.Identity.Application.IEmailSender, HttpEmailSender>();
// Który kanał poczty jest aktywny (albo „none" = atrapa) — dla aplikacji (ostrzeżenie) i panelu admina.
builder.Services.AddSingleton<ZipZap.Modules.Identity.Application.IEmailChannelInfo, PlatformEmailChannelInfo>();
// Integracje platformy edytowalne w panelu — nadpisz domyślne (env) źródło Google Client ID.
builder.Services.AddSingleton<ZipZap.Modules.Identity.Application.IGoogleClientIdProvider, PlatformGoogleClientIdProvider>();
// Captcha (Cloudflare Turnstile) — weryfikacja po stronie serwera; wyłączona, dopóki niekonfigurowana w panelu.
builder.Services.AddHttpClient<ZipZap.BuildingBlocks.Security.ICaptchaVerifier, TurnstileCaptchaVerifier>();

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("Admin", p => p.RequireRole("Admin"));
    // Obsługa sklepu: pracownik, administrator sklepu albo Admin platformy (zakres sklepu sprawdza ManagesStore).
    options.AddPolicy("StoreEmployee", p => p.RequireRole("StoreEmployee", "StoreAdmin", "Admin"));
    // Zarządzanie sklepem: administrator sklepu albo Admin platformy (zakres sprawdza AdministersStore).
    options.AddPolicy("StoreAdmin", p => p.RequireRole("StoreAdmin", "Admin"));
    options.AddPolicy("Driver", p => p.RequireRole("Driver", "Admin"));
});

builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<ICurrentUser, HttpContextCurrentUser>();

// Tryb „publiczny pilotaż": hartuje aplikację niezależnie od ASPNETCORE_ENVIRONMENT
// (można wdrożyć w Development, ale bez Swaggera, seeda z domyślnym hasłem i otwartego CORS).
// Owner ustawia Pilot__Public=true na środowisku pilotażu; lokalnie zostaje wygoda dev.
var publicPilot = builder.Configuration.GetValue<bool>("Pilot:Public", false);
var hardened = publicPilot || builder.Environment.IsProduction();

// CORS: panel/PWA wołają API cross-origin (JWT w nagłówku, bez ciasteczek).
// Allowlista z konfiguracji (Cors:AllowedOrigins) wygrywa wszędzie; bez niej — otwarte tylko w dev.
const string CorsPolicy = "app-cors";
var corsOrigins = CorsOrigins.WithPunycode(builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>()
    ?? Array.Empty<string>());
builder.Services.AddCors(o => o.AddPolicy(CorsPolicy, p =>
{
    if (corsOrigins.Length > 0)
        p.WithOrigins(corsOrigins).AllowAnyHeader().AllowAnyMethod();
    else if (!hardened)
        p.AllowAnyOrigin().AllowAnyHeader().AllowAnyMethod(); // dev/lokalnie
    // hartowane bez allowlisty → brak dozwolonych origins (zamknięte).
}));

// Limity nadużyć publicznych endpointów (logowanie, rejestracja, reset hasła, opinie).
// Globalny limiter po IP tylko dla wrażliwych ścieżek; reszta bez limitu.
// W trybie hartowanym (produkcja / publiczny pilotaż) limitera NIE da się wyłączyć konfiguracją;
// flaga RateLimiting:Enabled działa wyłącznie w czystym dev (guard dodatkowo odrzuca ją w pilotażu).
var rateLimitEnabled = hardened || builder.Configuration.GetValue<bool>("RateLimiting:Enabled", true);
var rateLimitPerMinute = builder.Configuration.GetValue<int>("RateLimiting:PermitPerMinute", 10);
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.GlobalLimiter = System.Threading.RateLimiting.PartitionedRateLimiter.Create<HttpContext, string>(ctx =>
    {
        var path = ctx.Request.Path.Value ?? string.Empty;
        var sensitive =
            path.StartsWith("/api/identity/login", StringComparison.OrdinalIgnoreCase) ||
            path.StartsWith("/api/identity/register", StringComparison.OrdinalIgnoreCase) ||
            path.StartsWith("/api/identity/password", StringComparison.OrdinalIgnoreCase) ||
            path.StartsWith("/api/identity/email", StringComparison.OrdinalIgnoreCase) || // potwierdzenie adresu (publiczne) i ponowna wysyłka linku
            path.StartsWith("/api/register", StringComparison.OrdinalIgnoreCase) ||
            path.StartsWith("/api/feedback", StringComparison.OrdinalIgnoreCase);
        var ip = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
        // Licznik wejść na kartę sklepu (np. z kodu QR) — publiczny, więc limitowany, ale OSOBNYM kubełkiem
        // (wejścia nie mogą zjadać limitu logowania tego samego IP; wiele osób za jednym NAT-em skanuje naraz).
        if (rateLimitEnabled && HttpMethods.IsPost(ctx.Request.Method)
            && path.StartsWith("/api/catalog/stores/", StringComparison.OrdinalIgnoreCase)
            && path.EndsWith("/entries", StringComparison.OrdinalIgnoreCase))
            return System.Threading.RateLimiting.RateLimitPartition.GetFixedWindowLimiter("entries|" + ip,
                _ => new System.Threading.RateLimiting.FixedWindowRateLimiterOptions
                {
                    PermitLimit = Math.Max(rateLimitPerMinute * 6, 30), Window = TimeSpan.FromMinutes(1), QueueLimit = 0,
                });
        if (!rateLimitEnabled || !sensitive || !HttpMethods.IsPost(ctx.Request.Method))
            return System.Threading.RateLimiting.RateLimitPartition.GetNoLimiter("none");
        return System.Threading.RateLimiting.RateLimitPartition.GetFixedWindowLimiter(ip,
            _ => new System.Threading.RateLimiting.FixedWindowRateLimiterOptions
            {
                PermitLimit = rateLimitPerMinute,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
            });
    });
});

// Jednolita koperta błędu (RFC7807 + code + traceId) dla wszystkich odpowiedzi
// błędnych, w tym nieobsłużonych wyjątków (żadnych stack trace do klienta).
builder.Services.AddExceptionHandler<ZipZap.Api.BadRequestExceptionHandler>();
builder.Services.AddProblemDetails(options =>
{
    options.CustomizeProblemDetails = ctx =>
    {
        var traceId = Activity.Current?.Id ?? ctx.HttpContext.TraceIdentifier;
        ctx.ProblemDetails.Extensions["traceId"] = traceId;
        ctx.ProblemDetails.Extensions["code"] =
            ctx.ProblemDetails.Title ?? (ctx.ProblemDetails.Status == 500 ? "internal_error" : "error");
    };
});

// --- Swagger (z obsługą Bearer) ---
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(options =>
{
    options.SwaggerDoc("v1", new OpenApiInfo { Title = "ZipZap API", Version = "v1" });

    var scheme = new OpenApiSecurityScheme
    {
        Name = "Authorization",
        Type = SecuritySchemeType.Http,
        Scheme = "bearer",
        BearerFormat = "JWT",
        In = ParameterLocation.Header,
        Reference = new OpenApiReference { Type = ReferenceType.SecurityScheme, Id = "Bearer" },
    };
    options.AddSecurityDefinition("Bearer", scheme);
    options.AddSecurityRequirement(new OpenApiSecurityRequirement { [scheme] = Array.Empty<string>() });
});

var app = builder.Build();

// Za odwrotnym proxy (Fly/hosting kończą TLS) — honoruj X-Forwarded-Proto/For,
// aby Request.Scheme = https. Bez tego absolutne URL-e (logo sklepu, obrazki, linki,
// redirecty płatności) generowałyby się jako http → mixed content na stronie https.
//
// Zaufanie do nagłówków (limiter liczy po IP klienta, więc to jest granica bezpieczeństwa):
//  - ForwardLimit = 1: bierzemy WYŁĄCZNIE ostatni (najbardziej prawy) wpis X-Forwarded-For —
//    ten, który dopisuje nasze proxy hostingu (Render). Wpisy dodane przez klienta po lewej
//    są ignorowane, więc podrobiony X-Forwarded-For nie daje nowego „kubełka" limitu.
//  - Znane proxy/sieci można podać w ForwardedHeaders:KnownProxies / KnownNetworks (CIDR).
//    Bez nich ufamy bezpośredniemu peerowi (PaaS z dynamicznymi IP proxy; kontener nie jest
//    osiągalny z pominięciem proxy).
var forwardedOptions = ForwardedHeadersConfig.Build(app.Configuration);
app.UseForwardedHeaders(forwardedOptions);

// --- Migracje modułów ---
// Błąd migracji nie zatrzymuje procesu (dev: Swagger nadal działa), ALE usługa nie zgłasza
// gotowości: /health/ready → 503 do czasu naprawy (warunek gotowości przed pilotażem).
var readiness = app.Services.GetRequiredService<StartupReadiness>();
await using (var scope = app.Services.CreateAsyncScope())
{
    foreach (var migrator in scope.ServiceProvider.GetServices<IModuleDbMigrator>())
    {
        try
        {
            await migrator.MigrateAsync();
        }
        catch (Exception ex)
        {
            app.Logger.LogError(ex, "Migracja modułu {Module} nie powiodła się.", migrator.ModuleName);
            readiness.Report($"migration:{migrator.ModuleName}");
        }
    }
}

// Dawne pliki App_Data → baza (jednorazowo; istniejące wpisy bez zmian). Przed pierwszym użyciem Data Protection.
if (readiness.IsReady && app.Configuration.GetValue(LegacyAppDataImport.EnabledKey, true))
{
    try
    {
        await LegacyAppDataImport.RunAsync(app.Services,
            Path.Combine(app.Environment.ContentRootPath, "App_Data"), app.Logger);
    }
    catch (Exception ex)
    {
        app.Logger.LogError(ex, "Import dawnych plików App_Data nie powiódł się.");
        readiness.Report("appdata-import");
    }
}

// Tryb publiczny: istniejący admin z domyślnym hasłem (seed jest pomijany, ale NIE zmienia haseł
// kont już istniejących) blokuje gotowość. Logujemy tylko liczbę kont — bez haseł i adresów.
if (hardened && readiness.IsReady)
{
    try
    {
        var weakAdmins = await IdentityModule.CountAdminsWithDefaultPasswordAsync(
            app.Services, HardeningGuard.KnownDefaultAdminPasswords);
        if (weakAdmins > 0)
        {
            app.Logger.LogWarning(
                "Wykryto {Count} kont(a) administratora z domyślnym hasłem — publiczny test zablokowany (/health/ready=503) do zmiany hasła.",
                weakAdmins);
            readiness.Report("admin-default-password");
        }
    }
    catch (Exception ex)
    {
        app.Logger.LogError(ex, "Nie udało się sprawdzić haseł administratorów.");
        readiness.Report("admin-check-failed");
    }
}

// Odzyskiwanie hasła w środowisku publicznym: głośne ostrzeżenia, gdy link resetu nie może zadziałać
// (poczta-atrapa albo Identity:PublicUrl bez HTTPS / na localhost). Nie blokujemy gotowości — logowanie działa dalej.
if (hardened)
{
    var publicUrlProblem = IdentityOptions.PublicUrlProblem(
        app.Configuration["Identity:PublicUrl"] ?? new IdentityOptions().PublicUrl, publicEnvironment: true);
    if (publicUrlProblem is not null)
        app.Logger.LogWarning("Reset hasła: {Problem}", publicUrlProblem);
    var channel = await app.Services.GetRequiredService<IEmailChannelInfo>().GetChannelAsync();
    if (channel == EmailChannel.None)
        app.Logger.LogWarning("Poczta: ATRAPA — brak Email:Http:ApiKey i SMTP; linki resetu hasła i weryfikacji NIE są wysyłane.");
}

// Globalny handler wyjątków → spójna koperta ProblemDetails (bez stack trace do klienta).
app.UseExceptionHandler();
app.UseStatusCodePages();

// Correlation id + logowanie żądań: id z nagłówka X-Correlation-Id lub generowany;
// wrzucany do zakresu logów (każda linia w żądaniu ma cid) i odsyłany w odpowiedzi.
var httpLogger = app.Services.GetRequiredService<ILoggerFactory>().CreateLogger("HttpRequest");
app.Use(async (context, next) =>
{
    var correlationId = context.Request.Headers.TryGetValue("X-Correlation-Id", out var incoming)
                        && !string.IsNullOrWhiteSpace(incoming)
        ? incoming.ToString()
        : Activity.Current?.Id ?? context.TraceIdentifier;
    context.Response.Headers["X-Correlation-Id"] = correlationId;

    using (httpLogger.BeginScope(new Dictionary<string, object> { ["CorrelationId"] = correlationId }))
    {
        var sw = Stopwatch.StartNew();
        try
        {
            await next();
        }
        finally
        {
            sw.Stop();
            var path = context.Request.Path.Value ?? string.Empty;
            // Health-checki są częste — logujemy je ciszej (Debug).
            var level = path.StartsWith("/health") ? LogLevel.Debug : LogLevel.Information;
            httpLogger.Log(level, "{Method} {Path} -> {StatusCode} ({ElapsedMs} ms) [cid={CorrelationId}]",
                context.Request.Method, path, context.Response.StatusCode, sw.ElapsedMilliseconds, correlationId);
        }
    }
});

// Swagger tylko poza trybem hartowanym (publiczny pilotaż go NIE wystawia).
if (app.Environment.IsDevelopment() && !publicPilot)
{
    app.UseSwagger();
    app.UseSwaggerUI();
}

// Bootstrap administratora startowego — NIGDY z domyślnym hasłem na środowisku publicznym.
// Seeduje tylko, gdy Seed:AdminPassword jest jawnie ustawione i nie jesteśmy w trybie hartowanym.
var seedPassword = app.Configuration["Seed:AdminPassword"];
if (!hardened)
{
    if (!string.IsNullOrWhiteSpace(seedPassword))
        await IdentityModule.SeedDevelopmentAdminAsync(app.Services,
            app.Configuration["Seed:AdminEmail"] ?? "admin@zipzap.local", seedPassword);
    else
        app.Logger.LogWarning("Seed admina pominięty: brak Seed:AdminPassword (nie zakładamy konta z domyślnym hasłem).");
}

app.UseCors(CorsPolicy);
app.UseRateLimiter();

// Serwuje statyczne zasoby (m.in. /mock/* — grafiki demo dla seeda pilotażu).
app.UseStaticFiles();

app.UseAuthentication();
app.UseMiddleware<TenantResolutionMiddleware>();
app.UseAuthorization();

// Liveness — proces żyje.
app.MapGet("/health", () => Results.Ok(new { status = "ok", service = "ZipZap.Api", timeUtc = DateTime.UtcNow }))
    .WithName("Health").WithTags("System");
app.MapGet("/health/live", () => Results.Ok(new { status = "live" })).WithTags("System");

// Readiness — zależności (baza) osiągalne.
app.MapGet("/health/ready", async (MessagingDbContext db, StartupReadiness startup, CancellationToken ct) =>
{
    var dbOk = await db.Database.CanConnectAsync(ct);
    // Warunki startowe (migracje, hasła adminów w trybie publicznym). Publicznie zwracamy tylko
    // ogólny status — szczegóły są w logach (nie ujawniamy np. istnienia konta z domyślnym hasłem).
    if (!dbOk || !startup.IsReady)
        return Results.Json(new { status = "not-ready", database = dbOk ? "up" : "down", startupChecks = startup.IsReady ? "ok" : "failed" },
            statusCode: StatusCodes.Status503ServiceUnavailable);
    return Results.Ok(new { status = "ready", database = "up", startupChecks = "ok" });
}).WithTags("System");

// Status konfiguracji (tylko admin) — SAME FLAGI, bez żadnych sekretów.
app.MapGet("/api/admin/config/status",
    async (IConfiguration cfg, IHostEnvironment env,
        ZipZap.Modules.Identity.Application.IGoogleClientIdProvider google, CustomerAppUrlProvider appUrl,
        ZipZap.Modules.Identity.Application.IEmailChannelInfo emailChannel,
        ZipZap.Modules.Identity.Infrastructure.EmailDeliveryStatus emailStatus,
        CancellationToken ct) =>
{
    bool set(string key) => !string.IsNullOrWhiteSpace(cfg[key]);
    var jwt = cfg["Jwt:SigningKey"] ?? string.Empty;
    var googleId = await google.GetClientIdAsync(ct); // panel → env (efektywna wartość)
    var app = await appUrl.GetAsync(ct);
    var channel = await emailChannel.GetChannelAsync(ct);
    return Results.Ok(new
    {
        environment = env.EnvironmentName,
        // Aplikacja klienta (web): efektywny adres + skąd pochodzi („panel" / „env") + wartość rezerwowa z env.
        customerAppUrl = app.Url,
        customerAppUrlSource = app.Source,
        customerAppUrlEnv = CustomerAppUrl.Normalize(cfg[CustomerAppUrlProvider.ConfigKey]).Value,
        payments = new
        {
            provider = cfg["Payments:Provider"],
            publicUrl = cfg["Payments:PublicUrl"],
            mockPayPage = set("Payments:Mock:PayPageUrl"),
        },
        googleSignIn = !string.IsNullOrWhiteSpace(googleId),
        // Kanał poczty z uwzględnieniem SMTP z panelu; „none" = atrapa (reset hasła i weryfikacja nie docierają).
        email = channel != ZipZap.Modules.Identity.Application.EmailChannel.None,
        emailChannel = channel,
        // E-maile z linkami (reset, potwierdzenie adresu) od startu procesu; zadania czekające na ponowienie → „Zdarzenia".
        emailQueue = new
        {
            sent = emailStatus.Sent, failed = emailStatus.Failed,
            lastSentAtUtc = emailStatus.LastSentAtUtc, lastFailureAtUtc = emailStatus.LastFailureAtUtc,
            lastFailureCategory = emailStatus.LastFailureCategory,
        },
        rabbitMq = set("RabbitMq:Host"),
        identityPublicUrl = cfg["Identity:PublicUrl"],
        // Link resetu = {Identity:PublicUrl}/reset-password — w środowisku publicznym musi być HTTPS i nie localhost.
        identityPublicUrlProblem = ZipZap.Modules.Identity.Application.IdentityOptions.PublicUrlProblem(
            cfg["Identity:PublicUrl"] ?? new ZipZap.Modules.Identity.Application.IdentityOptions().PublicUrl, hardened),
        adminSeedEmail = cfg["Seed:AdminEmail"],
        jwtUsingDevSecret = jwt.Contains("CHANGE_ME") || jwt.Contains("DEV_ONLY"),
    });
}).RequireAuthorization("Admin").WithTags("System");

// Integracje platformy edytowalne w panelu (Admin) — zamiast env. Sekret captchy write-only.
app.MapGet("/api/admin/config/integrations", async (PlatformIntegrationsStore store, CancellationToken ct) =>
    Results.Ok(await store.GetStatusAsync(ct))).RequireAuthorization("Admin").WithTags("System");

app.MapPut("/api/admin/config/integrations",
    async (PlatformIntegrationsUpdate body, PlatformIntegrationsStore store, CancellationToken ct) =>
{
    var err = PlatformIntegrationsStore.Validate(body);
    if (err is not null) return Results.Problem(detail: err, statusCode: 400, title: "validation");
    // Włączenie dostawcy wysyłki wymaga klucza API (podanego teraz lub już zapisanego).
    if (!string.IsNullOrWhiteSpace(body.EmailApiProvider) && string.IsNullOrWhiteSpace(body.EmailApiKey)
        && !(await store.GetStatusAsync(ct)).HasEmailApiKey)
        return Results.Problem(detail: "Włączenie dostawcy wysyłki wymaga klucza API.", statusCode: 400, title: "validation");
    // Włączenie captchy wymaga sekretu (podanego teraz lub już zapisanego).
    if (!string.IsNullOrWhiteSpace(body.CaptchaProvider) && string.IsNullOrWhiteSpace(body.CaptchaSecret)
        && !(await store.GetStatusAsync(ct)).HasCaptchaSecret)
        return Results.Problem(detail: "Włączenie captchy wymaga sekretu (secret key).", statusCode: 400, title: "validation");
    return Results.Ok(await store.SaveAsync(body, ct));
}).RequireAuthorization("Admin").WithTags("System");

// Test wysyłki e-mail — z panelu admina. Działa dla aktywnego kanału (HTTP API lub SMTP).
// `to` domyślnie = adres nadawcy.
app.MapPost("/api/admin/config/smtp/test",
    async (string? to, ZipZap.Modules.Identity.Application.IEmailSender email,
        ZipZap.Modules.Identity.Application.IEmailChannelInfo emailChannel,
        PlatformIntegrationsStore store, IConfiguration cfg, CancellationToken ct) =>
{
    var active = await emailChannel.GetChannelAsync(ct);
    var httpEnabled = active.StartsWith("http:", StringComparison.Ordinal);
    var smtp = await store.GetSmtpAsync(ct);
    if (!httpEnabled && !smtp.Enabled)
        return Results.Problem(detail: "Poczta nie jest skonfigurowana (ani HTTP API, ani SMTP).", statusCode: 400, title: "validation");

    var recipient = !string.IsNullOrWhiteSpace(to) ? to!.Trim()
        : (smtp.FromEmail ?? cfg["Email:Http:FromEmail"] ?? cfg["Email:Smtp:FromEmail"]);
    if (string.IsNullOrWhiteSpace(recipient))
        return Results.Problem(detail: "Podaj adres odbiorcy testu.", statusCode: 400, title: "validation");

    var channel = active;
    try
    {
        await email.SendAsync(new ZipZap.Modules.Identity.Application.EmailMessage(
            recipient, "Dowózka.pl — test poczty",
            "To testowa wiadomość z panelu Dowózka.pl. Jeśli ją widzisz — konfiguracja poczty działa."), ct);
        return Results.Ok(new { sent = true, to = recipient, channel });
    }
    catch (Exception ex)
    {
        return Results.Problem(detail: "Wysyłka nie powiodła się: " + ex.Message, statusCode: 400, title: "email_error");
    }
}).RequireAuthorization("Admin").WithTags("System");

// Publiczna konfiguracja dla aplikacji klienta — Google Client ID + captcha (provider + site key, jawne).
app.MapGet("/api/config/public",
    async (IGoogleClientIdProvider google, PlatformIntegrationsStore store, CustomerAppUrlProvider appUrl,
        Microsoft.Extensions.Options.IOptions<PilotOrderingOptions> pilot,
        ZipZap.Modules.Identity.Application.IEmailChannelInfo emailChannel, CancellationToken ct) =>
{
    var googleId = await google.GetClientIdAsync(ct);
    var email = await emailChannel.GetChannelAsync(ct);
    var status = await store.GetStatusAsync(ct);
    var app = await appUrl.GetAsync(ct);
    var captchaEnabled = !string.IsNullOrWhiteSpace(status.CaptchaProvider)
        && !string.IsNullOrWhiteSpace(status.CaptchaSiteKey) && status.HasCaptchaSecret;
    return Results.Ok(new
    {
        googleClientId = googleId,
        googleSignInEnabled = !string.IsNullOrWhiteSpace(googleId),
        captchaProvider = captchaEnabled ? status.CaptchaProvider : null,
        captchaSiteKey = captchaEnabled ? status.CaptchaSiteKey : null,
        // „online" albo „test" (pilotaż W1): aplikacja NIE pokazuje wtedy ekranu płatności.
        paymentMode = (pilot.Value.PaymentMode ?? "online").Trim().ToLowerInvariant(),
        // Adres aplikacji klienta (baza linków /s/{slug} i kodów QR); null = aplikacja web nie jest opublikowana.
        customerAppUrl = app.Url,
        // „live" albo „mock" (atrapa — e-maile, np. link resetu hasła, NIE są wysyłane); bez szczegółów konfiguracji.
        emailDelivery = ZipZap.Modules.Identity.Application.EmailChannel.PublicDelivery(email),
    });
}).WithTags("System");

// Multi-lokalizacja: administrator sklepu (właściciel) lub Admin dodaje kolejną LOKALIZACJĘ
// (nowy sklep) przypisaną DO SIEBIE. Po sukcesie aplikacja/panel odświeża token (nowy store_id).
app.MapPost("/api/merchant/stores",
    async (CreateStoreRequest req, ICurrentUser user, CatalogService catalog, IdentityService identity, CancellationToken ct) =>
{
    IResult Problem(Error e) => Results.Problem(detail: e.Message, statusCode: e.ToStatusCode(), title: e.Code);

    if (user.UserId is not Guid uid)
        return Results.Problem(detail: "Brak tożsamości.", statusCode: 401, title: "unauthorized");
    if (!(user.Roles.Contains("Admin") || user.AdminStoreIds.Count > 0))
        return Results.Problem(detail: "Tylko właściciel sklepu może dodać lokalizację.", statusCode: 403, title: "forbidden");
    // Sieć sklepów: lokalizacja podrzędna tylko w witrynie, którą wywołujący zarządza.
    if (req.ParentStoreId is Guid parentId && !user.AdministersStore(parentId))
        return Results.Problem(detail: "Brak dostępu do tej sieci sklepów.", statusCode: 403, title: "forbidden");

    var created = await catalog.CreateStoreAsync(req.Name, req.Slug, req.Description, req.City, req.Address, req.Phone,
        req.CommissionRate, req.MinimumOrderValue, ct, req.LogoUrl, req.Latitude, req.Longitude,
        parentStoreId: req.ParentStoreId, fulfillmentPriority: req.FulfillmentPriority);
    if (created.IsFailure) return Problem(created.Error);

    var assign = await identity.AssignStoreAdminAsync(uid, created.Value.Id, ct);
    if (assign.IsFailure) return Problem(assign.Error);

    return Results.Ok(created.Value);
}).RequireAuthorization().WithTags("Catalog");

// --- Zespół sklepu prowadzony przez jego administratora (panel czterech ról, etap 2) ---
// Administrator sklepu (właściciel; także właściciel sieci dla lokalizacji i Admin) dodaje pracowników
// i administratorów TEGO sklepu. Kierowców weryfikuje i przypisuje platforma — tu ich tylko widać.
app.MapGet("/api/stores/{storeId:guid}/team",
    async (Guid storeId, ICurrentUser user, IStoreHierarchy hierarchy, IdentityService identity, CancellationToken ct) =>
{
    if (!await user.AdministersStoreOrChainAsync(hierarchy, storeId, ct))
        return Results.Problem(detail: "Zespołem sklepu zarządza jego administrator.", statusCode: 403, title: "forbidden");
    return Results.Ok(await identity.ListStoreTeamAsync(storeId, ct));
}).RequireAuthorization("StoreAdmin").WithTags("Stores");

app.MapPost("/api/stores/{storeId:guid}/team",
    async (Guid storeId, StoreTeamMemberRequest req, ICurrentUser user, IStoreHierarchy hierarchy, IdentityService identity,
        ZipZap.BuildingBlocks.Auditing.IAuditLogger audit, CancellationToken ct) =>
{
    if (!await user.AdministersStoreOrChainAsync(hierarchy, storeId, ct))
        return Results.Problem(detail: "Zespołem sklepu zarządza jego administrator.", statusCode: 403, title: "forbidden");
    if (!Enum.TryParse<ZipZap.Modules.Identity.Domain.Role>(req.Role, ignoreCase: true, out var role))
        return Results.Problem(detail: "Nieznana rola.", statusCode: 400, title: "validation");
    var res = await identity.AddStoreMemberAsync(storeId, req.Email ?? "", req.FullName ?? "", req.Phone, req.Password, role, ct);
    if (res.IsFailure) return Results.Problem(detail: res.Error.Message, statusCode: res.Error.ToStatusCode(), title: res.Error.Code);
    await audit.LogAsync("store.team.member_added", "user", res.Value.Id.ToString(), storeId, new { role = role.ToString() }, ct);
    return Results.Ok(res.Value);
}).RequireAuthorization("StoreAdmin").WithTags("Stores");

app.MapDelete("/api/stores/{storeId:guid}/team/{userId:guid}",
    async (Guid storeId, Guid userId, string? role, ICurrentUser user, IStoreHierarchy hierarchy, IdentityService identity,
        ZipZap.BuildingBlocks.Auditing.IAuditLogger audit, CancellationToken ct) =>
{
    if (!await user.AdministersStoreOrChainAsync(hierarchy, storeId, ct))
        return Results.Problem(detail: "Zespołem sklepu zarządza jego administrator.", statusCode: 403, title: "forbidden");
    if (!Enum.TryParse<ZipZap.Modules.Identity.Domain.Role>(role ?? "", ignoreCase: true, out var r))
        return Results.Problem(detail: "Podaj rolę do zdjęcia (StoreEmployee albo StoreAdmin).", statusCode: 400, title: "validation");
    var res = await identity.RemoveStoreMemberAsync(storeId, userId, r, ct);
    if (res.IsFailure) return Results.Problem(detail: res.Error.Message, statusCode: res.Error.ToStatusCode(), title: res.Error.Code);
    await audit.LogAsync("store.team.member_removed", "user", userId.ToString(), storeId, new { role = r.ToString() }, ct);
    return Results.NoContent();
}).RequireAuthorization("StoreAdmin").WithTags("Stores");

// --- Rejestracja per-kanał (P-Role2) ---
// Sklepy i dostawcy rejestrują się przez WEB (panel). Klienci — tylko z aplikacji mobilnej.

// Publiczny „Załóż sklep": tworzy sklep + konto właściciela (StoreAdmin) i loguje.
app.MapPost("/api/register/store",
    async (RegisterStoreRequest req, ICaptchaVerifier captcha, CatalogService catalog, IdentityService identity,
        ZipZap.BuildingBlocks.Outbox.OutboxSignal outbox, CancellationToken ct) =>
{
    IResult Problem(Error e) => Results.Problem(detail: e.Message, statusCode: e.ToStatusCode(), title: e.Code);

    if (!await captcha.VerifyAsync(req.CaptchaToken, ct))
        return Results.Problem(detail: "Weryfikacja captcha nie powiodła się.", statusCode: 400, title: "captcha");
    if (!NipValidator.IsValid(req.Nip))
        return Results.Problem(detail: "Podaj poprawny NIP (10 cyfr).", statusCode: 400, title: "validation");
    // Sprawdź e-mail PRZED utworzeniem sklepu, by nie zostawić osieroconego sklepu.
    if (!await identity.IsEmailAvailableAsync(req.Email, ct))
        return Results.Problem(detail: "Użytkownik z tym adresem e-mail już istnieje.", statusCode: 409, title: "conflict");

    var store = await catalog.CreateStoreAsync(req.StoreName, null, null, req.City, null, req.Phone,
        0.10m, 0m, ct, null, null, null, req.Nip);
    if (store.IsFailure) return Problem(store.Error);

    var auth = await identity.RegisterStoreOwnerAsync(req.Email, req.Password, req.FullName, req.Phone, store.Value.Id, ct);
    if (auth.IsFailure) return Problem(auth.Error);
    outbox.Notify(); // e-mail potwierdzający od razu, nie przy kolejnym odpytaniu outboxa
    return Results.Ok(auth.Value);
}).WithTags("Registration");

// Publiczny „Zostań dostawcą": konto Driver, nieaktywne (do weryfikacji przez administratora).
app.MapPost("/api/register/driver",
    async (RegisterDriverRequest req, ICaptchaVerifier captcha, IdentityService identity, CancellationToken ct) =>
{
    if (!await captcha.VerifyAsync(req.CaptchaToken, ct))
        return Results.Problem(detail: "Weryfikacja captcha nie powiodła się.", statusCode: 400, title: "captcha");

    var res = await identity.RegisterDriverAsync(req.Email, req.Password, req.FullName, req.Phone, ct);
    if (res.IsFailure) return Results.Problem(detail: res.Error.Message, statusCode: res.Error.ToStatusCode(), title: res.Error.Code);
    return Results.Ok(new { status = "pending", message = "Dziękujemy! Zgłoszenie czeka na weryfikację — damy znać po aktywacji konta." });
}).WithTags("Registration");

// Administrator serwisu: oczekujący dostawcy + zatwierdzenie (aktywacja + przypisanie do sklepu).
app.MapGet("/api/admin/drivers/pending", async (IdentityService identity, CancellationToken ct) =>
    Results.Ok(await identity.ListPendingDriversAsync(ct))).RequireAuthorization("Admin").WithTags("Registration");

app.MapPost("/api/admin/drivers/{userId:guid}/approve",
    async (Guid userId, ApproveDriverRequest req, IdentityService identity, CancellationToken ct) =>
{
    var res = await identity.ApproveDriverAsync(userId, req.StoreId, ct);
    return res.IsFailure
        ? Results.Problem(detail: res.Error.Message, statusCode: res.Error.ToStatusCode(), title: res.Error.Code)
        : Results.Ok();
}).RequireAuthorization("Admin").WithTags("Registration");

// Administrator serwisu: tabela użytkowników + aktywacja/dezaktywacja konta.
app.MapGet("/api/admin/users", async (IdentityService identity, CancellationToken ct) =>
    Results.Ok(await identity.ListUsersAsync(ct))).RequireAuthorization("Admin").WithTags("Admin");

app.MapPost("/api/admin/users/{userId:guid}/active",
    async (Guid userId, bool value, IdentityService identity, CancellationToken ct) =>
{
    var res = await identity.SetUserActiveAsync(userId, value, ct);
    return res.IsFailure
        ? Results.Problem(detail: res.Error.Message, statusCode: res.Error.ToStatusCode(), title: res.Error.Code)
        : Results.Ok();
}).RequireAuthorization("Admin").WithTags("Admin");

// Administrator serwisu: statystyki platformy (przegląd na pulpicie admina).
app.MapGet("/api/admin/stats",
    async (IdentityService identity, CatalogService catalog, OrderingService ordering, CancellationToken ct) =>
{
    var stores = await catalog.ListStoresAsync(false, null, null, ct);
    var users = await identity.UserCountsAsync(ct);
    var pending = await identity.ListPendingDriversAsync(ct);
    var (orderCount, gmv) = await ordering.PlatformOrderStatsAsync(ct);
    return Results.Ok(new
    {
        stores = new { total = stores.Count, active = stores.Count(s => s.IsActive) },
        users = new { total = users.Total, customers = users.Customers, stores = users.Stores, drivers = users.Drivers, inactive = users.Inactive },
        pendingDrivers = pending.Count,
        orders = new { count = orderCount, gmv },
    });
}).RequireAuthorization("Admin").WithTags("Admin");

// Sklepy dowożące pod kod pocztowy klienta. Bez kodu → wszystkie (posortowane wg odległości gdy lat/lng).
// Zasięg = aktywna strefa sklepu, która obejmuje kod (pusta lista kodów strefy = obsługuje wszędzie).
app.MapGet("/api/stores/serving",
    async (string? postalCode, double? lat, double? lng, CatalogService catalog, OrderingService ordering, CancellationToken ct) =>
{
    var stores = await catalog.ListStoresAsync(true, lat, lng, ct);
    var digits = new string((postalCode ?? "").Where(char.IsDigit).ToArray());
    if (digits.Length != 5) return Results.Ok(stores);
    var serving = await ordering.StoresServingPostalCodeAsync(postalCode!, ct);
    return Results.Ok(stores.Where(s => serving.Contains(s.Id)).ToList());
}).WithTags("Catalog");

// Onboarding: status gotowości sklepu do sprzedaży (checklista). Agreguje Catalog + Ordering + dokumenty/integracje.
app.MapGet("/api/stores/{storeId:guid}/readiness",
    async (Guid storeId, ICurrentUser user, CatalogService catalog, OrderingService ordering,
           StoreLegalStore legalStore, StoreIntegrationStore integrationStore, IStoreHierarchy hierarchy, CancellationToken ct) =>
{
    // Sieć sklepów: właściciel witryny widzi gotowość swoich lokalizacji.
    if (!await user.ManagesStoreOrChainAsync(hierarchy, storeId, ct))
        return Results.Problem(detail: "Brak dostępu do tego sklepu.", statusCode: 403, title: "forbidden");

    var storeRes = await catalog.GetStoreAsync(storeId.ToString(), ct, resolveLocationToStorefront: false);
    if (storeRes.IsFailure)
        return Results.Problem(detail: storeRes.Error.Message, statusCode: storeRes.Error.ToStatusCode(), title: storeRes.Error.Code);
    var store = storeRes.Value;

    // Lokalizacja sieci nie ma własnej oferty — liczy się oferta witryny.
    var offerStoreId = await catalog.GetParentStoreIdAsync(storeId, ct) ?? storeId;
    var hasProduct = (await catalog.ListProductsAsync(offerStoreId, null, ct)).Any(p => p.IsAvailable);
    var hasZone = (await ordering.ListZonesAsync(storeId, ct)).Any(z => z.IsActive);
    var hasSlot = (await ordering.ListAvailableSlotsAsync(storeId, null, null, ct)).Count > 0;
    var legal = await legalStore.GetAsync(storeId, ct);
    var legalOk = !legal.RequiresAcceptance
        || (!string.IsNullOrWhiteSpace(legal.TermsUrl) && !string.IsNullOrWhiteSpace(legal.PrivacyUrl));
    var paymentOk = !string.IsNullOrWhiteSpace((await integrationStore.GetStatusAsync(storeId, ct)).Provider);
    var published = store.IsActive && store.Status == "Open";

    var steps = new[]
    {
        new { key = "logo",     label = "Logo sklepu",        done = !string.IsNullOrWhiteSpace(store.LogoUrl),          required = false, hint = "Dodaj logo w sekcji 'Profil sklepu' poniżej." },
        new { key = "location", label = "Lokalizacja (mapa)", done = store.Latitude.HasValue && store.Longitude.HasValue, required = false, hint = "Podaj współrzędne, by klienci widzieli sklep wg odległości." },
        new { key = "products", label = "Oferta (produkty)",  done = hasProduct,                                          required = true,  hint = "Dodaj co najmniej jeden dostępny produkt (zakładka Oferta)." },
        new { key = "legal",    label = "Dokumenty prawne",   done = legalOk,                                             required = true,  hint = "Podaj regulamin i politykę prywatności (zakładka Integracje)." },
        new { key = "payment",  label = "Bramka płatnicza",   done = paymentOk,                                           required = false, hint = "Podłącz swoją bramkę (zakładka Integracje). Na pilotaż działa tryb mock." },
        new { key = "zone",     label = "Strefa dostawy",     done = hasZone,                                             required = true,  hint = "Dodaj strefę dostawy w sekcji 'Dostawa' poniżej." },
        new { key = "slot",     label = "Termin dostawy",     done = hasSlot,                                             required = true,  hint = "Dodaj przyszły termin dostawy w sekcji 'Dostawa' poniżej." },
        new { key = "published",label = "Sklep opublikowany", done = published,                                           required = true,  hint = "Ustaw status 'Otwarty', gdy wszystko gotowe." },
    };
    return Results.Ok(new { storeId, readyToSell = steps.Where(s => s.required).All(s => s.done), steps });
}).RequireAuthorization("StoreEmployee").WithTags("Catalog");

// Seed pilotażu (Admin): tworzy sklepy demo (Rapacz/Lewiatan) z logo, produktami (zdjęcia),
// strefą i terminem dostawy — gotowe do sprzedaży i widoczne wg odległości. Idempotentne (po slug).
app.MapPost("/api/admin/seed/pilot",
    async (HttpContext http, CatalogService catalog, OrderingService ordering, CancellationToken ct) =>
{
    var baseUrl = $"{http.Request.Scheme}://{http.Request.Host}";
    var tomorrow = DateOnly.FromDateTime(DateTime.UtcNow.Date.AddDays(1));
    var demoDesc = "Sklep demonstracyjny — dane przykładowe do podmiany przez sklep.";

    var stores = new[]
    {
        new { slug = "demo-rapacz-rynek", name = "Rapacz — Rynek", city = "Kraków", address = "Rynek Główny 5",
              phone = "12 555 10 10", lat = 50.0616, lng = 19.9366, logo = "stores/rapacz.png", min = 20m },
        new { slug = "demo-lewiatan-podwawelskie", name = "Lewiatan — Podwawelskie", city = "Kraków", address = "ul. Komandosów 12",
              phone = "12 555 20 20", lat = 50.0455, lng = 19.9295, logo = "stores/lewiatan.png", min = 15m },
    };
    var products = new[]
    {
        new { name = "Jabłka", price = 4.99m, unit = "kg", img = "food/jablka.jpg",
              options = (ZipZap.Contracts.Catalog.ProductUnitOption[]?)new[] {
                  new ZipZap.Contracts.Catalog.ProductUnitOption("kg", 4.99m),
                  new ZipZap.Contracts.Catalog.ProductUnitOption("szt", 1.20m) } },
        new { name = "Mleko 2%", price = 3.49m, unit = "szt", img = "food/mleko.jpg", options = (ZipZap.Contracts.Catalog.ProductUnitOption[]?)null },
        new { name = "Parmezan", price = 12.90m, unit = "100g", img = "food/parmezan.jpg", options = (ZipZap.Contracts.Catalog.ProductUnitOption[]?)null },
        new { name = "Szynka", price = 8.99m, unit = "100g", img = "food/szynka.jpg", options = (ZipZap.Contracts.Catalog.ProductUnitOption[]?)null },
    };

    var created = new List<string>();
    var refreshed = new List<string>();

    foreach (var s in stores)
    {
        // Istnieje już — odśwież tylko URL-e logo/zdjęć do bieżącego (https za proxy) baseUrl.
        var existing = await catalog.GetStoreAsync(s.slug, ct, resolveLocationToStorefront: false);
        if (existing.IsSuccess)
        {
            var sid = existing.Value.Id;
            await catalog.UpdateStoreAsync(sid, null, null, null, null, ct, logoUrl: $"{baseUrl}/mock/{s.logo}");
            var existingProducts = await catalog.ListProductsAsync(sid, null, ct);
            foreach (var p in products)
            {
                var match = existingProducts.FirstOrDefault(x => x.Name == p.name);
                if (match is not null)
                    await catalog.UpdateProductAsync(match.Id, null, null, null, null, null, null, $"{baseUrl}/mock/{p.img}", p.options, ct);
            }
            refreshed.Add(s.slug);
            continue;
        }

        var storeRes = await catalog.CreateStoreAsync(s.name, s.slug, demoDesc, s.city, s.address, s.phone,
            0.10m, s.min, ct, $"{baseUrl}/mock/{s.logo}", s.lat, s.lng);
        if (storeRes.IsFailure) return Results.Problem(detail: storeRes.Error.Message, statusCode: storeRes.Error.ToStatusCode(), title: storeRes.Error.Code);
        var storeId = storeRes.Value.Id;

        var cat = await catalog.CreateCategoryAsync(storeId, "Spożywcze", 0, null, ct);
        var catId = cat.IsSuccess ? cat.Value.Id : (Guid?)null;
        foreach (var p in products)
            await catalog.CreateProductAsync(storeId, catId, p.name, null, p.price, "PLN", p.unit, null, $"{baseUrl}/mock/{p.img}", p.options, ct);

        // Terminy dostaw PO rundach zakupowych 12:00/16:00 (+60 min na zakupy) — wcześniejsze byłyby odrzucane.
        var zone = await ordering.CreateZoneAsync(storeId, "Centrum", 8.00m, null, ct);
        if (zone.IsSuccess)
        {
            await ordering.CreateSlotAsync(storeId, zone.Value.Id, tomorrow, new TimeOnly(13, 0), new TimeOnly(15, 0), 20, ct);
            await ordering.CreateSlotAsync(storeId, zone.Value.Id, tomorrow, new TimeOnly(17, 0), new TimeOnly(19, 0), 20, ct);
        }

        created.Add(s.slug);
    }

    return Results.Ok(new { created, refreshed, note = "Sklepy demo gotowe (URL-e logo/zdjęć odświeżone). Zaloguj się jako sklep, by je edytować lub usunąć." });
}).RequireAuthorization("Admin").WithTags("System");

// Ustawienia platformy (edytowalne, nie‑sekretne) — odczyt i zapis (admin).
app.MapGet("/api/admin/config/platform", async (PlatformSettingsStore store, CancellationToken ct) =>
    Results.Ok(await store.GetAsync(ct))).RequireAuthorization("Admin").WithTags("System");

app.MapPut("/api/admin/config/platform", async (PlatformSettings body, PlatformSettingsStore store, CancellationToken ct) =>
    Results.Ok(await store.SaveAsync(body, ct))).RequireAuthorization("Admin").WithTags("System");

// Integracja płatności per-sklep (każdy sklep podpina swoje konto). Sekrety write-only,
// szyfrowane; zwracamy TYLKO status. Dostęp: admin lub pracownik TEGO sklepu.
app.MapGet("/api/payments/stores/{storeId:guid}/integration",
    async (Guid storeId, ICurrentUser user, StoreIntegrationStore store, CancellationToken ct) =>
{
    var ok = user.AdministersStore(storeId);
    if (!ok) return Results.Problem(detail: "Brak dostępu do integracji tego sklepu.", statusCode: 403, title: "forbidden");
    return Results.Ok(await store.GetStatusAsync(storeId, ct));
}).RequireAuthorization("StoreAdmin").WithTags("Payments");

app.MapPut("/api/payments/stores/{storeId:guid}/integration",
    async (Guid storeId, StoreIntegrationUpdate body, ICurrentUser user, StoreIntegrationStore store, CancellationToken ct) =>
{
    var ok = user.AdministersStore(storeId);
    if (!ok) return Results.Problem(detail: "Brak dostępu do integracji tego sklepu.", statusCode: 403, title: "forbidden");
    return Results.Ok(await store.SaveAsync(storeId, body, ct));
}).RequireAuthorization("StoreAdmin").WithTags("Payments");

// Dokumenty prawne sklepu (regulamin / polityka prywatności / RODO) + wymóg akceptacji.
// Odczyt PUBLICZNY — checkout pokazuje linki i wymóg akceptacji jeszcze przed zalogowaniem.
// Lokalizacja sieci → dokumenty witryny (spójnie ze szczegółami sklepu; lokalizacja nie ma własnych dokumentów).
app.MapGet("/api/stores/{storeId:guid}/legal", async (Guid storeId, StoreLegalStore store, IStoreHierarchy hierarchy, CancellationToken ct) =>
    Results.Ok(await store.GetAsync(await hierarchy.GetParentAsync(storeId, ct) ?? storeId, ct))).WithTags("Legal");

app.MapPut("/api/stores/{storeId:guid}/legal",
    async (Guid storeId, StoreLegal body, ICurrentUser user, StoreLegalStore store, IStoreHierarchy hierarchy, CancellationToken ct) =>
{
    var ok = user.AdministersStore(storeId);
    if (!ok) return Results.Problem(detail: "Brak dostępu do dokumentów tego sklepu.", statusCode: 403, title: "forbidden");
    // Lokalizacja sieci nie ma własnych dokumentów (odczyt i zgoda w checkoucie biorą dokumenty witryny).
    if (await hierarchy.GetParentAsync(storeId, ct) is not null)
        return Results.Problem(detail: "Dokumenty prawne są wspólne dla sieci — ustaw je w witrynie sieci.", statusCode: 400, title: "validation");
    var err = StoreLegalStore.Validate(body);
    if (err is not null) return Results.Problem(detail: err, statusCode: 400, title: "validation");
    return Results.Ok(await store.SaveAsync(storeId, body, ct));
}).RequireAuthorization("StoreAdmin").WithTags("Legal");

// Plan rozliczeniowy sklepu (A = dostawa ZipZap / B = kurier sklepu) — odczyt i zapis.
app.MapGet("/api/payments/stores/{storeId:guid}/billing",
    async (Guid storeId, ICurrentUser user, StoreBillingStore billing, CancellationToken ct) =>
{
    var ok = user.AdministersStore(storeId);
    if (!ok) return Results.Problem(detail: "Brak dostępu do rozliczeń tego sklepu.", statusCode: 403, title: "forbidden");
    return Results.Ok(await billing.GetAsync(storeId, ct));
}).RequireAuthorization("StoreAdmin").WithTags("Payments");

app.MapPut("/api/payments/stores/{storeId:guid}/billing",
    async (Guid storeId, StoreBilling body, ICurrentUser user, StoreBillingStore billing, CancellationToken ct) =>
{
    var ok = user.AdministersStore(storeId);
    if (!ok) return Results.Problem(detail: "Brak dostępu do rozliczeń tego sklepu.", statusCode: 403, title: "forbidden");
    return Results.Ok(await billing.SaveAsync(storeId, body, ct));
}).RequireAuthorization("StoreAdmin").WithTags("Payments");

// Faktura miesięczna ZipZap → sklep. Plan A: liczba dostaw × stała opłata; Plan B: suma prowizji.
app.MapGet("/api/payments/stores/{storeId:guid}/invoice",
    async (Guid storeId, string? month, ICurrentUser user, PaymentsDbContext db,
           StoreBillingStore billing, PlatformSettingsStore platform, CancellationToken ct) =>
{
    var ok = user.AdministersStore(storeId);
    if (!ok) return Results.Problem(detail: "Brak dostępu do rozliczeń tego sklepu.", statusCode: 403, title: "forbidden");

    var now = DateTime.UtcNow;
    DateTime start;
    if (!string.IsNullOrWhiteSpace(month) && DateTime.TryParse($"{month}-01", out var m))
        start = new DateTime(m.Year, m.Month, 1, 0, 0, 0, DateTimeKind.Utc);
    else
        start = new DateTime(now.Year, now.Month, 1, 0, 0, 0, DateTimeKind.Utc);
    var end = start.AddMonths(1);

    var entries = await db.CommissionLedger.AsNoTracking()
        .Where(l => l.StoreId == storeId && l.CreatedAtUtc >= start && l.CreatedAtUtc < end)
        .OrderBy(l => l.CreatedAtUtc)
        .Select(l => new { l.OrderId, l.Amount, l.CreatedAtUtc })
        .ToListAsync(ct);

    var plan = (await billing.GetAsync(storeId, ct)).Plan;
    var settings = await platform.GetAsync(ct);
    var deliveryFee = settings.ZipZapDeliveryFee;
    var isPlanA = plan == "A";

    var lines = entries.Select(e => new
    {
        e.OrderId,
        e.CreatedAtUtc,
        amount = isPlanA ? deliveryFee : e.Amount,
    }).ToList();
    var total = isPlanA ? entries.Count * deliveryFee : entries.Sum(e => e.Amount);

    return Results.Ok(new
    {
        storeId,
        period = start.ToString("yyyy-MM"),
        plan,
        basis = isPlanA ? "delivery" : "commission",
        unitFee = isPlanA ? deliveryFee : (decimal?)null,
        orderCount = entries.Count,
        total,
        currency = settings.Currency,
        lines,
    });
}).RequireAuthorization("StoreAdmin").WithTags("Payments");

// Administrator serwisu: faktury wszystkich sklepów za miesiąc (nadzór rozliczeń ZipZap→sklep).
app.MapGet("/api/admin/invoices",
    async (string? month, CatalogService catalog, PaymentsDbContext db,
           StoreBillingStore billing, PlatformSettingsStore platform,
           ZipZap.Modules.Ordering.Application.OrderStatsQuery orderStats, CancellationToken ct) =>
{
    var now = DateTime.UtcNow;
    DateTime start = (!string.IsNullOrWhiteSpace(month) && DateTime.TryParse($"{month}-01", out var m))
        ? new DateTime(m.Year, m.Month, 1, 0, 0, 0, DateTimeKind.Utc)
        : new DateTime(now.Year, now.Month, 1, 0, 0, 0, DateTimeKind.Utc);
    var end = start.AddMonths(1);

    var settings = await platform.GetAsync(ct);
    var fee = settings.ZipZapDeliveryFee;
    var stores = await catalog.ListStoresAsync(false, null, null, ct);

    var ledger = await db.CommissionLedger.AsNoTracking()
        .Where(l => l.CreatedAtUtc >= start && l.CreatedAtUtc < end)
        .GroupBy(l => l.StoreId)
        .Select(g => new { StoreId = g.Key, Count = g.Count(), Sum = g.Sum(x => x.Amount) })
        .ToListAsync(ct);
    var byStore = ledger.ToDictionary(x => x.StoreId, x => (x.Count, x.Sum));
    // Rozliczenia A08: zamówienia testowe pilotażu (bez opłat) i liczba lokalizacji sieci obok kwot do faktury.
    var tests = await orderStats.TestOrdersByStoreAsync(start, end, ct);
    var locationCounts = (await catalog.GetStoreTreeAsync(ct)).Where(n => n.ParentStoreId != null)
        .GroupBy(n => n.ParentStoreId!.Value).ToDictionary(g => g.Key, g => g.Count());

    var rows = new List<object>();
    decimal grand = 0;
    foreach (var s in stores)
    {
        var plan = (await billing.GetAsync(s.Id, ct)).Plan;
        var isA = plan == "A";
        byStore.TryGetValue(s.Id, out var agg);
        var total = isA ? agg.Count * fee : agg.Sum;
        grand += total;
        rows.Add(new { storeId = s.Id, storeName = s.Name, city = s.City, isActive = s.IsActive,
            plan, basis = isA ? "delivery" : "commission", orderCount = agg.Count, total,
            testOrders = tests.GetValueOrDefault(s.Id), locations = locationCounts.GetValueOrDefault(s.Id),
            commissionRate = s.CommissionRate });
    }
    return Results.Ok(new { period = start.ToString("yyyy-MM"), currency = settings.Currency,
        unitFee = fee, grandTotal = grand, stores = rows });
}).RequireAuthorization("Admin").WithTags("Admin");

// Kod wsparcia sklepu — właściciel/Admin (sklep podaje go administratorowi przy prośbie o pomoc).
app.MapGet("/api/stores/{storeId:guid}/support-code",
    async (Guid storeId, CatalogService catalog, CancellationToken ct) =>
{
    var res = await catalog.GetOrCreateSupportCodeAsync(storeId, ct);
    return res.IsSuccess
        ? Results.Ok(new { supportCode = res.Value })
        : Results.Problem(detail: res.Error.Message, statusCode: res.Error.ToStatusCode(), title: res.Error.Code);
}).RequireAuthorization("StoreEmployee").WithTags("Stores");

// Administrator serwisu: wgląd w sklep po kodzie wsparcia (bez kodu — brak wglądu w dane sklepu).
app.MapGet("/api/admin/support",
    async (string? code, CatalogService catalog, CancellationToken ct) =>
{
    var res = await catalog.FindBySupportCodeAsync(code ?? string.Empty, ct);
    return res.IsSuccess
        ? Results.Ok(res.Value)
        : Results.Problem(detail: res.Error.Message, statusCode: res.Error.ToStatusCode(), title: res.Error.Code);
}).RequireAuthorization("Admin").WithTags("Admin");

// --- Endpointy modułów ---
app.MapIdentityEndpoints();
app.MapCatalogEndpoints();
app.MapOrderingEndpoints();
app.MapPaymentsEndpoints();
app.MapDeliveryEndpoints();
app.MapNotificationsEndpoints();
app.MapIntegrationsEndpoints();
app.MapAuditEndpoints();
app.MapFeedbackEndpoints();
app.MapOutboxAdminEndpoints();

app.Run();

// Udostępnia klasę Program dla testów integracyjnych (WebApplicationFactory<Program>).
public partial class Program { }

// Umożliwia testy integracyjne (WebApplicationFactory) w przyszłości.
public partial class Program { }
