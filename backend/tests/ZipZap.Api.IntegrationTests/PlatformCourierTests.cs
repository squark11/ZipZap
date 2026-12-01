using System.Net;
using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace ZipZap.Api.IntegrationTests;

/// <summary>
/// Panel czterech ról, etap 3: kurier Dowózka.pl (rola Driver BEZ sklepu) odbiera zakupy ze wszystkich sklepów.
/// Administrator, który sam jeździ, ma po prostu tę rolę — bez wyjątków w akcjach kierowcy.
/// </summary>
[Collection("api")]
public sealed class PlatformCourierTests
{
    private readonly ApiFactory _f;
    public PlatformCourierTests(ApiFactory f) => _f = f;

    private sealed record Pending(Guid id, string email);
    private sealed record BoardDriver(Guid id, string fullName, bool isPlatformCourier);
    private sealed record Board(List<BoardDriver> drivers);
    private sealed record Mine(Guid id, string status, string? address, Guid? storeId, string? pickupName, string? pickupCity, string? customerCode);

    /// <summary>Rejestracja dostawcy na stronie + zatwierdzenie BEZ sklepu = kurier platformy.</summary>
    private async Task<AuthDto> PlatformCourierAsync(string adminToken)
    {
        var email = $"kurier-{Guid.NewGuid():N}@test.pl";
        (await _f.Anon().PostAsJsonAsync("/api/register/driver", new { email, password = "Passw0rd!", fullName = "Kurier Dowózki" }))
            .EnsureSuccessStatusCode();
        var pending = await _f.Authed(adminToken).GetFromJsonAsync<List<Pending>>("/api/admin/drivers/pending");
        var me = pending!.Single(p => string.Equals(p.email, email, StringComparison.OrdinalIgnoreCase));
        (await _f.Authed(adminToken).PostAsJsonAsync($"/api/admin/drivers/{me.id}/approve", new { storeId = (Guid?)null }))
            .EnsureSuccessStatusCode();
        return await _f.LoginAsync(email, "Passw0rd!");
    }

    [Fact]
    public async Task Platform_courier_is_offered_in_every_store_and_delivers_orders_of_two_stores_with_pickup_info()
    {
        var a = await OrderScenario.StoreWithSlotAsync(_f);
        var b = await OrderScenario.StoreWithSlotAsync(_f);
        var courier = await PlatformCourierAsync(a.AdminToken);
        var courierId = Guid.Parse(courier.user.id);

        foreach (var s in new[] { a, b })
        {
            var board = await _f.Authed(s.AdminToken).GetFromJsonAsync<Board>($"/api/delivery/stores/{s.StoreId}/board");
            board!.drivers.Should().ContainSingle(d => d.id == courierId).Which.isPlatformCourier.Should().BeTrue();
        }

        var readyA = await DeliveryScenario.ReadyOrderAsync(_f, a);
        var readyB = await DeliveryScenario.ReadyOrderAsync(_f, b);
        (await DeliveryScenario.AssignAsync(_f, a.AdminToken, a.StoreId, readyA.DeliveryId, courierId)).EnsureSuccessStatusCode();
        (await DeliveryScenario.AssignAsync(_f, b.AdminToken, b.StoreId, readyB.DeliveryId, courierId)).EnsureSuccessStatusCode();

        var mine = await _f.Authed(courier.accessToken).GetFromJsonAsync<List<Mine>>("/api/delivery/mine");
        mine!.Select(m => m.storeId).Should().BeEquivalentTo(new Guid?[] { a.StoreId, b.StoreId });
        mine.Should().OnlyContain(m => !string.IsNullOrEmpty(m.pickupName) && m.pickupCity == "Testowo" && m.address != null
            && m.customerCode != null && m.customerCode.StartsWith("K-"),
            "kurier widzi, skąd odebrać zakupy, i adres klienta przypisanej dostawy");

        var cc = _f.Authed(courier.accessToken);
        foreach (var id in new[] { readyA.DeliveryId, readyB.DeliveryId })
        {
            (await cc.PostAsync($"/api/delivery/{id}/pick-up", null)).EnsureSuccessStatusCode();
            (await cc.PostAsync($"/api/delivery/{id}/delivered", null)).EnsureSuccessStatusCode();
        }
    }

    [Fact]
    public async Task Admin_who_drives_needs_the_courier_role_and_then_works_like_any_courier()
    {
        var s = await OrderScenario.StoreWithSlotAsync(_f);
        var ready = await DeliveryScenario.ReadyOrderAsync(_f, s);
        var admin = await _f.LoginAdminAsync();
        var adminId = Guid.Parse(admin.user.id);

        // Bez roli kuriera administrator nie jest kierowcą — nie da się mu przypisać dostawy.
        (await DeliveryScenario.AssignAsync(_f, admin.accessToken, s.StoreId, ready.DeliveryId, adminId))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);

        // Osobne konto „jeżdżącego administratora" (nie zmieniamy wspólnego konta admina innych testów).
        var driving = await _f.CreateStaffAsync(admin.accessToken, s.StoreId.ToString(), "StoreEmployee");
        (await _f.Authed(admin.accessToken).PostAsJsonAsync($"/api/identity/admin/users/{driving.user.id}/role", new { role = "Driver" }))
            .EnsureSuccessStatusCode();
        var relog = await _f.LoginAsync(driving.user.email, "Passw0rd!");
        (await DeliveryScenario.AssignAsync(_f, admin.accessToken, s.StoreId, ready.DeliveryId, Guid.Parse(driving.user.id)))
            .EnsureSuccessStatusCode();
        (await _f.Authed(relog.accessToken).PostAsync($"/api/delivery/{ready.DeliveryId}/pick-up", null)).EnsureSuccessStatusCode();
    }

    [Fact]
    public async Task Only_platform_admin_dispatches_platform_couriers_store_owner_does_not_see_them()
    {
        var s = await OrderScenario.StoreWithSlotAsync(_f);
        var courier = await PlatformCourierAsync(s.AdminToken);
        var courierId = Guid.Parse(courier.user.id);
        var owner = await _f.CreateStaffAsync(s.AdminToken, s.StoreId.ToString(), "StoreAdmin");

        var board = await _f.Authed(owner.accessToken).GetFromJsonAsync<Board>($"/api/delivery/stores/{s.StoreId}/board");
        board!.drivers.Should().NotContain(d => d.id == courierId, "kurierów platformy przydziela administrator Dowózka.pl");

        var ready = await DeliveryScenario.ReadyOrderAsync(_f, s);
        (await DeliveryScenario.AssignAsync(_f, owner.accessToken, s.StoreId, ready.DeliveryId, courierId))
            .StatusCode.Should().Be(HttpStatusCode.Forbidden);
        (await DeliveryScenario.AssignAsync(_f, s.AdminToken, s.StoreId, ready.DeliveryId, courierId)).EnsureSuccessStatusCode();
    }

    [Fact]
    public async Task Driver_registered_on_web_and_approved_for_a_store_is_not_a_platform_courier()
    {
        var a = await OrderScenario.StoreWithSlotAsync(_f);
        var b = await OrderScenario.StoreWithSlotAsync(_f);
        var email = $"kierowca-{Guid.NewGuid():N}@test.pl";
        (await _f.Anon().PostAsJsonAsync("/api/register/driver", new { email, password = "Passw0rd!", fullName = "Kierowca Sklepu" }))
            .EnsureSuccessStatusCode();
        var pending = await _f.Authed(a.AdminToken).GetFromJsonAsync<List<Pending>>("/api/admin/drivers/pending");
        var me = pending!.Single(p => string.Equals(p.email, email, StringComparison.OrdinalIgnoreCase));
        (await _f.Authed(a.AdminToken).PostAsJsonAsync($"/api/admin/drivers/{me.id}/approve", new { storeId = a.StoreId }))
            .EnsureSuccessStatusCode();

        var own = await _f.Authed(a.AdminToken).GetFromJsonAsync<Board>($"/api/delivery/stores/{a.StoreId}/board");
        own!.drivers.Should().ContainSingle(d => d.id == me.id).Which.isPlatformCourier.Should().BeFalse();
        var other = await _f.Authed(b.AdminToken).GetFromJsonAsync<Board>($"/api/delivery/stores/{b.StoreId}/board");
        other!.drivers.Should().NotContain(d => d.id == me.id, "kierowca sklepu A nie obsługuje sklepu B");
    }

    [Fact]
    public async Task Store_driver_stays_limited_to_own_store()
    {
        var a = await OrderScenario.StoreWithSlotAsync(_f);
        var b = await OrderScenario.StoreWithSlotAsync(_f);
        var driverA = await _f.CreateStaffAsync(a.AdminToken, a.StoreId.ToString(), "Driver");
        var readyB = await DeliveryScenario.ReadyOrderAsync(_f, b);
        (await DeliveryScenario.AssignAsync(_f, b.AdminToken, b.StoreId, readyB.DeliveryId, Guid.Parse(driverA.user.id)))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest, "kierowca sklepu A nie jest kurierem platformy");
    }
}
