using Microsoft.AspNetCore.DataProtection;

namespace ZipZap.Api.Configuration;

/// <summary>Zapis integracji platformy (sekrety SZYFROWANE at-rest: captcha, hasło SMTP).</summary>
public sealed record PlatformIntegrations
{
    public string? GoogleClientId { get; init; }         // jawny (nie sekret)
    public string? CaptchaProvider { get; init; }        // "" | "turnstile"
    public string? CaptchaSiteKey { get; init; }         // jawny (renderowany u klienta)
    public string? CaptchaSecretEnc { get; init; }       // zaszyfrowany
    // ---- SMTP (poczta wychodząca) ----
    public string? SmtpHost { get; init; }               // jawny (np. mail-serwer325339.lh.pl)
    public int? SmtpPort { get; init; }                  // np. 465
    public bool SmtpUseSsl { get; init; } = true;        // 465 = SSL bezpośredni
    public string? SmtpUsername { get; init; }           // jawny (login/e-mail konta)
    public string? SmtpPasswordEnc { get; init; }        // zaszyfrowany
    public string? SmtpFromEmail { get; init; }          // adres nadawcy
    public string? SmtpFromName { get; init; }           // nazwa nadawcy (np. Dowózka.pl)
    // ---- Dostawca wysyłki przez HTTP API (Brevo / Resend) — port 443, działa tam, gdzie hosting blokuje SMTP ----
    public string? EmailApiProvider { get; init; }       // "brevo" | "resend" | null (wyłączone)
    public string? EmailApiKeyEnc { get; init; }         // zaszyfrowany klucz API dostawcy
    // ---- Aplikacja klienta (web) ----
    public string? CustomerAppUrl { get; init; }         // jawny, np. https://<host aplikacji> — baza linków i kodów QR
}

/// <summary>Status dla panelu — BEZ sekretów (tylko flaga „ustawiony").</summary>
public sealed record PlatformIntegrationsStatus(
    string? GoogleClientId, string? CaptchaProvider, string? CaptchaSiteKey, bool HasCaptchaSecret,
    string? SmtpHost, int? SmtpPort, bool SmtpUseSsl, string? SmtpUsername,
    string? SmtpFromEmail, string? SmtpFromName, bool HasSmtpPassword, string? CustomerAppUrl = null,
    string? EmailApiProvider = null, bool HasEmailApiKey = false);

/// <summary>Dane z panelu. Puste pole sekretu = zachowaj istniejący.</summary>
public sealed record PlatformIntegrationsUpdate(
    string? GoogleClientId, string? CaptchaProvider, string? CaptchaSiteKey, string? CaptchaSecret,
    string? SmtpHost = null, int? SmtpPort = null, bool? SmtpUseSsl = null, string? SmtpUsername = null,
    string? SmtpPassword = null, string? SmtpFromEmail = null, string? SmtpFromName = null,
    string? CustomerAppUrl = null, string? EmailApiProvider = null, string? EmailApiKey = null);

/// <summary>Dostawca wysyłki przez HTTP API (z odszyfrowanym kluczem) — po stronie serwera.</summary>
public sealed record EmailApiConfig(string? Provider, string? ApiKey)
{
    public static readonly string[] Providers = ["brevo", "resend"];
    public bool Enabled => !string.IsNullOrWhiteSpace(Provider) && !string.IsNullOrWhiteSpace(ApiKey);
}

/// <summary>
/// Adres aplikacji klienta (web/PWA) — baza stałych linków do sklepów i kodów QR (<c>{adres}/s/{slug}</c>).
/// Wymagany HTTPS (HTTP tylko dla localhost — testy lokalne), bez parametrów i fragmentu i BEZ ŚCIEŻKI: build aplikacji
/// jest przygotowany dla katalogu głównego domeny (<c>--base-href /</c>, service worker w zakresie „/"), więc kod QR
/// z adresem pod ścieżką (np. https://dowózka.pl/app) prowadziłby na trasę, której build nie obsługuje.
/// Domena IDN jest zapisywana w punycode (np. app.dowózka.pl → app.xn--dowzka-dxa.pl) — tak jak w kodzie QR i w
/// nagłówku Origin przeglądarki.
/// </summary>
public static class CustomerAppUrl
{
    public static (string? Value, string? Error) Normalize(string? raw)
    {
        var v = raw?.Trim();
        if (string.IsNullOrEmpty(v)) return (null, null);
        if (!Uri.TryCreate(v, UriKind.Absolute, out var uri))
            return (null, "Adres aplikacji klienta musi być pełnym adresem, np. https://app.example.pl");
        var local = uri.IsLoopback;
        if (uri.Scheme != Uri.UriSchemeHttps && !(local && uri.Scheme == Uri.UriSchemeHttp))
            return (null, "Adres aplikacji klienta musi używać HTTPS (HTTP tylko dla localhost).");
        if (!string.IsNullOrEmpty(uri.Query) || !string.IsNullOrEmpty(uri.Fragment) || !string.IsNullOrEmpty(uri.UserInfo))
            return (null, "Adres aplikacji klienta nie może zawierać parametrów (?), fragmentu (#) ani danych logowania.");
        if (uri.AbsolutePath != "/")
            return (null, "Adres aplikacji klienta musi być katalogiem głównym (sub)domeny, bez ścieżki — np. https://app.example.pl. "
                          + "Aplikacja jest budowana dla „/”; adres z podścieżką dałby kody QR na nieobsługiwaną trasę.");
        return (Origin(uri), null);
    }

    /// <summary>„schemat://host[:port]" z hostem w punycode (bez końcowego „/").</summary>
    public static string Origin(Uri uri) => $"{uri.Scheme}://{uri.IdnHost}{(uri.IsDefaultPort ? "" : ":" + uri.Port)}";
}

/// <summary>Konfiguracja captchy po stronie serwera (z odszyfrowanym sekretem) — do weryfikacji.</summary>
public sealed record CaptchaConfig(string? Provider, string? SiteKey, string? Secret)
{
    public bool Enabled => !string.IsNullOrWhiteSpace(Provider) && !string.IsNullOrWhiteSpace(Secret);
}

/// <summary>Konfiguracja SMTP po stronie serwera (z odszyfrowanym hasłem) — do wysyłki.</summary>
public sealed record SmtpConfig(
    string? Host, int Port, bool UseSsl, string? Username, string? Password, string? FromEmail, string? FromName)
{
    public bool Enabled => !string.IsNullOrWhiteSpace(Host) && Port > 0 && !string.IsNullOrWhiteSpace(FromEmail);
}

/// <summary>
/// Magazyn integracji platformy — dokument konfiguracji w bazie (<see cref="IConfigDocuments"/>). Google Client ID jawny;
/// sekret captchy i hasło SMTP szyfrowane (IDataProtector), nigdy nie zwracane do klienta (write-only).
/// </summary>
public sealed class PlatformIntegrationsStore
{
    public const string Key = "platform-integrations";
    private readonly IConfigDocuments _docs;
    private readonly IDataProtector _dp;

    public PlatformIntegrationsStore(IConfigDocuments docs, IDataProtectionProvider dpp)
    {
        _docs = docs;
        _dp = dpp.CreateProtector("ZipZap.PlatformIntegrations.v1");
    }

    private async Task<PlatformIntegrations> ReadAsync(CancellationToken ct)
        => await _docs.GetAsync<PlatformIntegrations>(Key, ct) ?? new();

    /// <summary>Surowy zapis (dla providera Google Client ID). Nie zwracać sekretu do klienta.</summary>
    public Task<PlatformIntegrations> GetAsync(CancellationToken ct = default) => ReadAsync(ct);

    public async Task<PlatformIntegrationsStatus> GetStatusAsync(CancellationToken ct = default)
    {
        var i = await ReadAsync(ct);
        return new PlatformIntegrationsStatus(i.GoogleClientId, i.CaptchaProvider, i.CaptchaSiteKey,
            !string.IsNullOrEmpty(i.CaptchaSecretEnc),
            i.SmtpHost, i.SmtpPort, i.SmtpUseSsl, i.SmtpUsername, i.SmtpFromEmail, i.SmtpFromName,
            !string.IsNullOrEmpty(i.SmtpPasswordEnc), i.CustomerAppUrl,
            i.EmailApiProvider, !string.IsNullOrEmpty(i.EmailApiKeyEnc));
    }

    /// <summary>Dostawca HTTP API z odszyfrowanym kluczem (serwer). Klucz nie opuszcza backendu.</summary>
    public async Task<EmailApiConfig> GetEmailApiAsync(CancellationToken ct = default)
    {
        var i = await ReadAsync(ct);
        string? key = null;
        if (!string.IsNullOrEmpty(i.EmailApiKeyEnc))
        {
            try { key = _dp.Unprotect(i.EmailApiKeyEnc); } catch { key = null; }
        }
        return new EmailApiConfig(i.EmailApiProvider, key);
    }

    /// <summary>Konfiguracja SMTP z odszyfrowanym hasłem (serwer). Hasło nie opuszcza backendu.</summary>
    public async Task<SmtpConfig> GetSmtpAsync(CancellationToken ct = default)
    {
        var i = await ReadAsync(ct);
        string? pass = null;
        if (!string.IsNullOrEmpty(i.SmtpPasswordEnc))
        {
            try { pass = _dp.Unprotect(i.SmtpPasswordEnc); } catch { pass = null; }
        }
        return new SmtpConfig(i.SmtpHost, i.SmtpPort ?? 0, i.SmtpUseSsl, i.SmtpUsername, pass, i.SmtpFromEmail, i.SmtpFromName);
    }

    /// <summary>Konfiguracja captchy z odszyfrowanym sekretem (serwer). Sekret nie opuszcza backendu.</summary>
    public async Task<CaptchaConfig> GetCaptchaAsync(CancellationToken ct = default)
    {
        var i = await ReadAsync(ct);
        string? secret = null;
        if (!string.IsNullOrEmpty(i.CaptchaSecretEnc))
        {
            try { secret = _dp.Unprotect(i.CaptchaSecretEnc); } catch { secret = null; }
        }
        return new CaptchaConfig(i.CaptchaProvider, i.CaptchaSiteKey, secret);
    }

    public async Task<PlatformIntegrationsStatus> SaveAsync(PlatformIntegrationsUpdate u, CancellationToken ct = default)
    {
        var clean = await _docs.UpdateAsync<PlatformIntegrations>(Key, stored =>
        {
            var existing = stored ?? new PlatformIntegrations();
            return new PlatformIntegrations
            {
                GoogleClientId = Norm(u.GoogleClientId),
                CaptchaProvider = string.IsNullOrWhiteSpace(u.CaptchaProvider) ? null : u.CaptchaProvider.Trim().ToLowerInvariant(),
                CaptchaSiteKey = Norm(u.CaptchaSiteKey),
                CaptchaSecretEnc = string.IsNullOrWhiteSpace(u.CaptchaSecret)
                    ? existing.CaptchaSecretEnc
                    : _dp.Protect(u.CaptchaSecret.Trim()),
                SmtpHost = Norm(u.SmtpHost),
                SmtpPort = u.SmtpPort ?? existing.SmtpPort,
                SmtpUseSsl = u.SmtpUseSsl ?? existing.SmtpUseSsl,
                SmtpUsername = Norm(u.SmtpUsername),
                SmtpPasswordEnc = string.IsNullOrWhiteSpace(u.SmtpPassword)
                    ? existing.SmtpPasswordEnc
                    : _dp.Protect(u.SmtpPassword.Trim()),
                SmtpFromEmail = Norm(u.SmtpFromEmail),
                SmtpFromName = Norm(u.SmtpFromName),
                CustomerAppUrl = CustomerAppUrl.Normalize(u.CustomerAppUrl).Value,
                EmailApiProvider = string.IsNullOrWhiteSpace(u.EmailApiProvider) ? null : u.EmailApiProvider.Trim().ToLowerInvariant(),
                EmailApiKeyEnc = string.IsNullOrWhiteSpace(u.EmailApiKey)
                    ? existing.EmailApiKeyEnc
                    : _dp.Protect(u.EmailApiKey.Trim()),
            };
        }, ct);
        return new PlatformIntegrationsStatus(clean.GoogleClientId, clean.CaptchaProvider, clean.CaptchaSiteKey,
            !string.IsNullOrEmpty(clean.CaptchaSecretEnc),
            clean.SmtpHost, clean.SmtpPort, clean.SmtpUseSsl, clean.SmtpUsername,
            clean.SmtpFromEmail, clean.SmtpFromName, !string.IsNullOrEmpty(clean.SmtpPasswordEnc),
            clean.CustomerAppUrl, clean.EmailApiProvider, !string.IsNullOrEmpty(clean.EmailApiKeyEnc));
    }

    private static string? Norm(string? v) => string.IsNullOrWhiteSpace(v) ? null : v.Trim();

    /// <summary>Zwraca komunikat błędu lub null. Waliduje Google Client ID i spójność konfiguracji captchy.</summary>
    public static string? Validate(PlatformIntegrationsUpdate i)
    {
        var gid = i.GoogleClientId?.Trim();
        if (!string.IsNullOrEmpty(gid) && !gid.EndsWith(".apps.googleusercontent.com", StringComparison.OrdinalIgnoreCase))
            return "Google Client ID powinien kończyć się na '.apps.googleusercontent.com' (identyfikator klienta typu Web).";

        var provider = i.CaptchaProvider?.Trim().ToLowerInvariant();
        if (!string.IsNullOrEmpty(provider))
        {
            if (provider != "turnstile")
                return "Obsługiwany dostawca captchy: 'turnstile'.";
            if (string.IsNullOrWhiteSpace(i.CaptchaSiteKey))
                return "Włączenie captchy wymaga klucza witryny (site key).";
        }

        // SMTP: gdy podano host — port i adres nadawcy są wymagane.
        var smtpHost = i.SmtpHost?.Trim();
        if (!string.IsNullOrEmpty(smtpHost))
        {
            if ((i.SmtpPort ?? 0) <= 0)
                return "Konfiguracja SMTP wymaga portu (np. 465).";
            var from = i.SmtpFromEmail?.Trim();
            if (string.IsNullOrEmpty(from) || !from.Contains('@'))
                return "Konfiguracja SMTP wymaga poprawnego adresu nadawcy.";
        }
        // Dostawca HTTP API: znany dostawca i adres nadawcy (wspólne pole „Nadawca — e-mail").
        var api = i.EmailApiProvider?.Trim().ToLowerInvariant();
        if (!string.IsNullOrEmpty(api))
        {
            if (!EmailApiConfig.Providers.Contains(api))
                return "Obsługiwani dostawcy wysyłki: Brevo (brevo) i Resend (resend).";
            var sender = i.SmtpFromEmail?.Trim();
            if (string.IsNullOrEmpty(sender) || !sender.Contains('@'))
                return "Wysyłka przez dostawcę wymaga adresu nadawcy (Nadawca — e-mail).";
        }
        return CustomerAppUrl.Normalize(i.CustomerAppUrl).Error;
    }
}
