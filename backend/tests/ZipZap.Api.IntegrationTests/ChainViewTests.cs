using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace ZipZap.Api.IntegrationTests;

/// <summary>Panel czterech ról, etap 8: widok sieci pokazuje kody pocztowe stref każdej lokalizacji.</summary>
[Collection("api")]
public sealed class ChainViewTests
{
    private readonly ApiFactory _f;
    public ChainViewTests(ApiFactory f) => _f = f;

    private sealed record IdDto(Guid id);
    private sealed record Zone(Guid id, string name, decimal deliveryFee, List<string>? postalCodes);

    [Fact]
    public async Task Zones_list_carries_postal_codes()
    {
        var admin = await _f.LoginAdminAsync();
        var ac = _f.Authed(admin.accessToken);
        var storeId = Guid.Parse(await _f.CreateStoreAsync(admin.accessToken));
        var zone = (await (await ac.PostAsJsonAsync($"/api/ordering/stores/{storeId}/zones",
            new { name = "Raba Wyżna", deliveryFee = 9.90m, postalCodes = new[] { "34-721", "34723" } })).Content.ReadFromJsonAsync<IdDto>())!;

        var zones = await ac.GetFromJsonAsync<List<Zone>>($"/api/ordering/stores/{storeId}/zones");
        zones!.Single(z => z.id == zone.id).postalCodes.Should().BeEquivalentTo(new[] { "34-721", "34-723" });
    }
}
