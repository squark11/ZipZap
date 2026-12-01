using System.Net;
using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace ZipZap.Api.IntegrationTests;

/// <summary>
/// Panel czterech ról, etap 4: pracownik sklepu pakuje zamówienie (liczba toreb) i potwierdza wydanie kurierowi.
/// Odbiór nadal potwierdza kurier („Odebrano”) — wydanie przez sklep nie zmienia statusu dostawy.
/// </summary>
[Collection("api")]
public sealed class HandoverTests
{
    private readonly ApiFactory _f;
    public HandoverTests(ApiFactory f) => _f = f;

    private sealed record IdDto(Guid id);
    private sealed record Row(Guid id, string status, Guid? driverId, int version, int? bagCount, DateTime? handedOverAtUtc);
    private sealed record Board(List<Row> deliveries);
    private sealed record Mine(Guid id, int? bagCount, DateTime? handedOverAtUtc);
    private sealed record Change(string action, string? actor);

    /// <summary>Zamówienie przechodzi do „Spakowane — gotowe do odbioru” z liczbą toreb (przez pracownika sklepu).</summary>
    private async Task<(OrderScenario.Setup s, AuthDto staff, Guid orderId, Guid deliveryId)> PackedAsync(int? bags)
    {
        var s = await OrderScenario.StoreWithSlotAsync(_f);
        var staff = await _f.CreateStaffAsync(s.AdminToken, s.StoreId.ToString(), "StoreEmployee");
        var customer = await _f.RegisterCustomerAsync();
        var resp = await OrderScenario.CheckoutAsync(_f, s, customer.accessToken);
        resp.EnsureSuccessStatusCode();
        var orderId = (await resp.Content.ReadFromJsonAsync<IdDto>())!.id;
        var sc = _f.Authed(staff.accessToken);
        foreach (var step in new[] { "confirm", "start-picking" })
            (await sc.PostAsync($"/api/ordering/orders/{orderId}/{step}", null)).EnsureSuccessStatusCode();
        (await sc.PostAsJsonAsync($"/api/ordering/orders/{orderId}/ready", new { bagCount = bags })).EnsureSuccessStatusCode();
        return (s, staff, orderId, await DeliveryScenario.WaitForDeliveryAsync(_f, orderId));
    }

    private async Task<Row> RowAsync(string token, Guid storeId, Guid deliveryId)
        => (await _f.Authed(token).GetFromJsonAsync<Board>($"/api/delivery/stores/{storeId}/board"))!
            .deliveries.Single(d => d.id == deliveryId);

    [Fact]
    public async Task Bag_count_from_packing_reaches_store_board_and_the_courier()
    {
        var (s, staff, _, deliveryId) = await PackedAsync(3);
        (await RowAsync(staff.accessToken, s.StoreId, deliveryId)).bagCount.Should().Be(3);

        var driver = await _f.CreateStaffAsync(s.AdminToken, s.StoreId.ToString(), "Driver");
        (await DeliveryScenario.AssignAsync(_f, staff.accessToken, s.StoreId, deliveryId, Guid.Parse(driver.user.id)))
            .EnsureSuccessStatusCode();
        var mine = await _f.Authed(driver.accessToken).GetFromJsonAsync<List<Mine>>("/api/delivery/mine");
        mine!.Single(m => m.id == deliveryId).bagCount.Should().Be(3, "kurier sprawdza liczbę toreb przy odbiorze");
    }

    [Theory]
    [InlineData(0)]
    [InlineData(31)]
    public async Task Bag_count_out_of_range_is_rejected_and_order_stays_in_picking(int bags)
    {
        var s = await OrderScenario.StoreWithSlotAsync(_f);
        var customer = await _f.RegisterCustomerAsync();
        var orderId = (await (await OrderScenario.CheckoutAsync(_f, s, customer.accessToken)).Content.ReadFromJsonAsync<IdDto>())!.id;
        var ac = _f.Authed(s.AdminToken);
        foreach (var step in new[] { "confirm", "start-picking" })
            (await ac.PostAsync($"/api/ordering/orders/{orderId}/{step}", null)).EnsureSuccessStatusCode();
        (await ac.PostAsJsonAsync($"/api/ordering/orders/{orderId}/ready", new { bagCount = bags }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);
        (await ac.PostAsync($"/api/ordering/orders/{orderId}/ready", null)).EnsureSuccessStatusCode(); // bez toreb — jak dotąd
    }

    [Fact]
    public async Task Staff_confirms_handover_once_status_stays_until_courier_picks_up_and_history_shows_both()
    {
        var (s, staff, _, deliveryId) = await PackedAsync(2);
        var driver = await _f.CreateStaffAsync(s.AdminToken, s.StoreId.ToString(), "Driver");
        var driverId = Guid.Parse(driver.user.id);
        (await DeliveryScenario.AssignAsync(_f, staff.accessToken, s.StoreId, deliveryId, driverId)).EnsureSuccessStatusCode();
        var row = await RowAsync(staff.accessToken, s.StoreId, deliveryId);

        var sc = _f.Authed(staff.accessToken);
        var body = new { driverId, items = new[] { new { deliveryId, expectedVersion = row.version } } };
        (await sc.PostAsJsonAsync($"/api/delivery/stores/{s.StoreId}/handover", body)).EnsureSuccessStatusCode();

        var after = await RowAsync(staff.accessToken, s.StoreId, deliveryId);
        after.handedOverAtUtc.Should().NotBeNull();
        after.status.Should().Be("Assigned", "odbiór potwierdza kurier, nie sklep");

        // Drugie wydanie (np. podwójne kliknięcie ze starą wersją) — konflikt, bez zapisu.
        (await sc.PostAsJsonAsync($"/api/delivery/stores/{s.StoreId}/handover",
            new { driverId, items = new[] { new { deliveryId, expectedVersion = after.version } } }))
            .StatusCode.Should().Be(HttpStatusCode.Conflict);

        (await _f.Authed(driver.accessToken).PostAsync($"/api/delivery/{deliveryId}/pick-up", null)).EnsureSuccessStatusCode();
        var history = await sc.GetFromJsonAsync<List<Change>>($"/api/delivery/stores/{s.StoreId}/deliveries/{deliveryId}/history");
        history!.Select(h => h.action).Should().ContainInOrder("assigned", "handed_over", "picked_up");
    }

    [Fact]
    public async Task Handover_to_a_different_courier_or_unassigned_delivery_is_rejected_and_reassign_clears_it()
    {
        var (s, staff, _, deliveryId) = await PackedAsync(1);
        var sc = _f.Authed(staff.accessToken);
        var a = Guid.Parse((await _f.CreateStaffAsync(s.AdminToken, s.StoreId.ToString(), "Driver")).user.id);
        var b = Guid.Parse((await _f.CreateStaffAsync(s.AdminToken, s.StoreId.ToString(), "Driver")).user.id);

        var unassigned = await RowAsync(staff.accessToken, s.StoreId, deliveryId);
        (await sc.PostAsJsonAsync($"/api/delivery/stores/{s.StoreId}/handover",
            new { driverId = a, items = new[] { new { deliveryId, expectedVersion = unassigned.version } } }))
            .StatusCode.Should().Be(HttpStatusCode.Conflict, "nieprzypisanego zamówienia nie da się wydać");

        (await DeliveryScenario.AssignAsync(_f, staff.accessToken, s.StoreId, deliveryId, a, unassigned.version)).EnsureSuccessStatusCode();
        var assigned = await RowAsync(staff.accessToken, s.StoreId, deliveryId);
        (await sc.PostAsJsonAsync($"/api/delivery/stores/{s.StoreId}/handover",
            new { driverId = b, items = new[] { new { deliveryId, expectedVersion = assigned.version } } }))
            .StatusCode.Should().Be(HttpStatusCode.Conflict, "zamówienie jest przypisane innemu kurierowi");

        (await sc.PostAsJsonAsync($"/api/delivery/stores/{s.StoreId}/handover",
            new { driverId = a, items = new[] { new { deliveryId, expectedVersion = assigned.version } } })).EnsureSuccessStatusCode();
        var handed = await RowAsync(staff.accessToken, s.StoreId, deliveryId);
        (await DeliveryScenario.AssignAsync(_f, staff.accessToken, s.StoreId, deliveryId, b, handed.version)).EnsureSuccessStatusCode();
        (await RowAsync(staff.accessToken, s.StoreId, deliveryId)).handedOverAtUtc.Should().BeNull("wydanie dotyczyło poprzedniego kuriera");
    }

    [Fact]
    public async Task Other_store_staff_cannot_hand_over()
    {
        var (s, staff, _, deliveryId) = await PackedAsync(1);
        var driver = Guid.Parse((await _f.CreateStaffAsync(s.AdminToken, s.StoreId.ToString(), "Driver")).user.id);
        (await DeliveryScenario.AssignAsync(_f, staff.accessToken, s.StoreId, deliveryId, driver)).EnsureSuccessStatusCode();
        var row = await RowAsync(staff.accessToken, s.StoreId, deliveryId);

        var other = await OrderScenario.StoreWithSlotAsync(_f);
        var stranger = await _f.CreateStaffAsync(other.AdminToken, other.StoreId.ToString(), "StoreEmployee");
        (await _f.Authed(stranger.accessToken).PostAsJsonAsync($"/api/delivery/stores/{s.StoreId}/handover",
            new { driverId = driver, items = new[] { new { deliveryId, expectedVersion = row.version } } }))
            .StatusCode.Should().Be(HttpStatusCode.Forbidden);
    }
}
