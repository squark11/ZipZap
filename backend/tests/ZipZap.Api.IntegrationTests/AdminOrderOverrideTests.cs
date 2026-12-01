using System.Net;
using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace ZipZap.Api.IntegrationTests;

/// <summary>
/// Panel czterech ról, etap 7: administrator Dowózka.pl widzi zamówienia wszystkich sklepów (z terminem i rundą)
/// i może awaryjnie zmienić status za sklep — tylko z powodem, który trafia do dziennika zdarzeń.
/// </summary>
[Collection("api")]
public sealed class AdminOrderOverrideTests
{
    private readonly ApiFactory _f;
    public AdminOrderOverrideTests(ApiFactory f) => _f = f;

    private sealed record IdDto(Guid id);
    private sealed record OrderView(Guid id, string status, DateOnly? deliveryDate, TimeOnly? deliveryStartTime);
    private sealed record StoreOrder(OrderView order);
    private sealed record AuditRow(string action, string? entityId, string? details);

    private async Task<(OrderScenario.Setup s, Guid orderId)> PlacedAsync()
    {
        var s = await OrderScenario.StoreWithSlotAsync(_f);
        var customer = await _f.RegisterCustomerAsync();
        var resp = await OrderScenario.CheckoutAsync(_f, s, customer.accessToken);
        resp.EnsureSuccessStatusCode();
        return (s, (await resp.Content.ReadFromJsonAsync<IdDto>())!.id);
    }

    [Fact]
    public async Task Store_orders_list_carries_delivery_window()
    {
        var (s, orderId) = await PlacedAsync();
        var list = await _f.Authed(s.AdminToken).GetFromJsonAsync<List<StoreOrder>>($"/api/ordering/stores/{s.StoreId}/orders");
        var o = list!.Single(x => x.order.id == orderId).order;
        o.deliveryDate.Should().NotBeNull();
        o.deliveryStartTime.Should().Be(new TimeOnly(18, 0));
    }

    [Fact]
    public async Task Admin_override_requires_reason_and_is_audited()
    {
        var (s, orderId) = await PlacedAsync();
        var ac = _f.Authed(s.AdminToken);

        (await ac.PostAsJsonAsync($"/api/ordering/admin/orders/{orderId}/override", new { action = "confirm", reason = "krótko" }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest, "powód musi mieć co najmniej 10 znaków");
        (await ac.PostAsJsonAsync($"/api/ordering/admin/orders/{orderId}/override", new { action = "pick-up", reason = "Sklep nie odbiera telefonu" }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest, "odbiór potwierdza kurier w module dostaw");

        (await ac.PostAsJsonAsync($"/api/ordering/admin/orders/{orderId}/override", new { action = "confirm", reason = "Sklep potwierdził telefonicznie" }))
            .EnsureSuccessStatusCode();
        var list = await ac.GetFromJsonAsync<List<StoreOrder>>($"/api/ordering/stores/{s.StoreId}/orders");
        list!.Single(x => x.order.id == orderId).order.status.Should().Be("Confirmed");

        var audit = await ac.GetFromJsonAsync<List<AuditRow>>($"/api/audit?action=order.admin_override&storeId={s.StoreId}");
        audit!.Should().Contain(a => a.entityId == orderId.ToString() && a.details!.Contains("telefonicznie"), "powód jest w dzienniku");
    }

    [Fact]
    public async Task Store_admin_cannot_use_admin_override()
    {
        var (s, orderId) = await PlacedAsync();
        var owner = await _f.CreateStaffAsync(s.AdminToken, s.StoreId.ToString(), "StoreAdmin");
        (await _f.Authed(owner.accessToken).PostAsJsonAsync($"/api/ordering/admin/orders/{orderId}/override",
            new { action = "cancel", reason = "Próba bez uprawnień administratora" }))
            .StatusCode.Should().Be(HttpStatusCode.Forbidden);
    }
}
