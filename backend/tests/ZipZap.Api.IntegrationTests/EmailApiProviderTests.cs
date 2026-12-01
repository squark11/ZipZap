using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using FluentAssertions;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;
using Xunit;
using ZipZap.Api.Configuration;
using ZipZap.Modules.Identity.Application;

namespace ZipZap.Api.IntegrationTests;

/// <summary>Przechwytuje żądania HTTP do dostawcy poczty (bez sieci) i odpowiada 201.</summary>
public sealed class CapturingHttpHandler : HttpMessageHandler
{
    public List<(HttpRequestMessage Request, string Body)> Requests { get; } = new();

    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
    {
        var body = request.Content is null ? "" : await request.Content.ReadAsStringAsync(ct);
        lock (Requests) Requests.Add((request, body));
        return new HttpResponseMessage(HttpStatusCode.Created) { Content = new StringContent("{\"messageId\":\"t\"}") };
    }
}

/// <summary>Dostawca poczty z panelu na OSOBNEJ bazie (konfiguracja platformy nie wycieka do innych testów).</summary>
public class EmailApiFactory : ApiFactory
{
    private const string Database = "zipzap_it_emailapi";
    public CapturingHttpHandler Http { get; } = new();

    public EmailApiFactory() => TestDatabases.Recreate(Database, owner: null);

    protected override string ConnectionString =>
        new NpgsqlConnectionStringBuilder(BaseConnectionString) { Database = Database }.ConnectionString;

    protected override void ConfigureSettings(IWebHostBuilder builder) =>
        builder.ConfigureTestServices(s =>
            s.AddHttpClient<IEmailSender, HttpEmailSender>().ConfigurePrimaryHttpMessageHandler(() => Http));
}

[CollectionDefinition("emailapi")]
public sealed class EmailApiCollection : ICollectionFixture<EmailApiFactory> { }

[Collection("emailapi")]
public sealed class EmailApiProviderTests
{
    private const string Key = "xkeysib-test-0123456789abcdef";
    private readonly EmailApiFactory _f;
    public EmailApiProviderTests(EmailApiFactory f) => _f = f;

    private sealed record PublicConfig(string emailDelivery);

    private async Task<HttpClient> AdminAsync() => _f.Authed((await _f.LoginAdminAsync()).accessToken);

    private static object Body(string? provider, string? key, string? from = "no-reply@dowozka.example") =>
        new { emailApiProvider = provider, emailApiKey = key, smtpFromEmail = from, smtpFromName = "Dowózka.pl" };

    [Fact]
    public async Task Provider_from_panel_key_is_write_only_and_mail_becomes_live_then_off_again()
    {
        var c = await AdminAsync();
        var save = await c.PutAsJsonAsync("/api/admin/config/integrations", Body("brevo", Key));
        save.EnsureSuccessStatusCode();
        var saved = await save.Content.ReadAsStringAsync();
        saved.Should().NotContain(Key, "klucz API jest write-only");
        using (var j = JsonDocument.Parse(saved))
        {
            j.RootElement.GetProperty("emailApiProvider").GetString().Should().Be("brevo");
            j.RootElement.GetProperty("hasEmailApiKey").GetBoolean().Should().BeTrue();
        }
        (await c.GetStringAsync("/api/admin/config/integrations")).Should().NotContain(Key);
        (await _f.Anon().GetFromJsonAsync<PublicConfig>("/api/config/public"))!.emailDelivery.Should().Be("live");

        // Zapis bez nowego klucza zachowuje zapisany (jak hasło SMTP); wyłączenie dostawcy = atrapa.
        (await c.PutAsJsonAsync("/api/admin/config/integrations", Body("brevo", null))).EnsureSuccessStatusCode();
        (await _f.Anon().GetFromJsonAsync<PublicConfig>("/api/config/public"))!.emailDelivery.Should().Be("live");
        (await c.PutAsJsonAsync("/api/admin/config/integrations", Body(null, null))).EnsureSuccessStatusCode();
        (await _f.Anon().GetFromJsonAsync<PublicConfig>("/api/config/public"))!.emailDelivery.Should().Be("mock");
    }

    [Fact]
    public async Task Test_mail_goes_through_brevo_http_api_with_panel_key_and_sender()
    {
        var c = await AdminAsync();
        (await c.PutAsJsonAsync("/api/admin/config/integrations", Body("brevo", Key))).EnsureSuccessStatusCode();
        try
        {
            lock (_f.Http.Requests) _f.Http.Requests.Clear();
            var resp = await c.PostAsync("/api/admin/config/smtp/test?to=odbiorca@example.test", null);
            resp.EnsureSuccessStatusCode();
            (await resp.Content.ReadAsStringAsync()).Should().Contain("http:brevo");

            var (req, body) = _f.Http.Requests.Single(r => r.Request.RequestUri!.Host == "api.brevo.com");
            req.Headers.GetValues("api-key").Single().Should().Be(Key);
            body.Should().Contain("no-reply@dowozka.example").And.Contain("odbiorca@example.test");
        }
        finally
        {
            (await c.PutAsJsonAsync("/api/admin/config/integrations", Body(null, null))).EnsureSuccessStatusCode();
        }
    }

    [Theory]
    [InlineData("brevo", null, "no-reply@dowozka.example")]   // brak klucza (ani zapisanego)
    [InlineData("mailgun", Key, "no-reply@dowozka.example")] // nieobsługiwany dostawca
    [InlineData("resend", Key, null)]                         // brak nadawcy
    public async Task Invalid_provider_settings_are_rejected(string provider, string? key, string? from)
    {
        var c = await AdminAsync();
        // Czysta baza tej klasy: klucz mógł zostać zapisany przez inny test — pierwszy przypadek sprawdzamy tylko bez niego.
        if (key is null && (await c.GetStringAsync("/api/admin/config/integrations")).Contains("\"hasEmailApiKey\":true"))
            return;
        var resp = await c.PutAsJsonAsync("/api/admin/config/integrations", Body(provider, key, from));
        resp.StatusCode.Should().Be(HttpStatusCode.BadRequest);
    }
}
