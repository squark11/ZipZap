using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace ZipZap.Api.IntegrationTests;

/// <summary>Panel czterech ról, etap 9: rozliczenia administratora pokazują zamówienia testowe pilotażu i lokalizacje sieci.</summary>
[Collection("w1")]
public sealed class SettlementsTests
{
    private readonly TestModeApiFactory _f;
    public SettlementsTests(TestModeApiFactory f) => _f = f;

    private sealed record Row(Guid storeId, string plan, int orderCount, decimal total, int testOrders, int locations);
    private sealed record Resp(string period, List<Row> stores);

    [Fact]
    public async Task Test_orders_are_counted_without_charge_and_chain_locations_are_counted()
    {
        var s = await OrderScenario.StoreWithSlotAsync(_f);
        var tester = await OrderScenario.CustomerWithRoleAsync(_f, s.AdminToken, "Tester");
        (await OrderScenario.CheckoutAsync(_f, s, tester.accessToken)).EnsureSuccessStatusCode();
        (await _f.Authed(s.AdminToken).PostAsJsonAsync("/api/catalog/stores",
            new { name = "Lokalizacja IT", city = "Testowo", commissionRate = 0m, minimumOrderValue = 0m, parentStoreId = s.StoreId }))
            .EnsureSuccessStatusCode();

        var month = DateTime.UtcNow.ToString("yyyy-MM");
        var resp = await _f.Authed(s.AdminToken).GetFromJsonAsync<Resp>($"/api/admin/invoices?month={month}");
        var row = resp!.stores.Single(r => r.storeId == s.StoreId);
        row.testOrders.Should().Be(1);
        row.locations.Should().Be(1);
        row.total.Should().Be(0m, "zamówienia testowe pilotażu nie są rozliczane");
    }
}
