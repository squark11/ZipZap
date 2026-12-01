using System.Net;
using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace ZipZap.Api.IntegrationTests;

/// <summary>Panel czterech ról, etap 2: zespołem sklepu zarządza jego administrator (właściciel).</summary>
[Collection("api")]
public sealed class StoreTeamTests
{
    private readonly ApiFactory _f;
    public StoreTeamTests(ApiFactory f) => _f = f;

    private sealed record Member(Guid id, string email, string role, Guid storeId);

    private async Task<(string AdminToken, string StoreId, HttpClient Owner, string OwnerId)> StoreWithOwnerAsync()
    {
        var admin = await _f.LoginAdminAsync();
        var storeId = await _f.CreateStoreAsync(admin.accessToken);
        var owner = await _f.CreateEmployeeAsync(admin.accessToken, storeId);
        return (admin.accessToken, storeId, _f.Authed(owner.accessToken), owner.user.id);
    }

    private static string NewEmail(string p) => $"{p}-{Guid.NewGuid():N}@test.pl";

    [Fact]
    public async Task Owner_adds_new_employee_who_logs_in_with_store_scope_but_without_admin_rights()
    {
        var (_, storeId, owner, _) = await StoreWithOwnerAsync();
        var email = NewEmail("anna");
        var add = await owner.PostAsJsonAsync($"/api/stores/{storeId}/team",
            new { email, fullName = "Anna W.", password = "Haslo123!", role = "StoreEmployee" });
        add.EnsureSuccessStatusCode();

        var team = await owner.GetFromJsonAsync<List<Member>>($"/api/stores/{storeId}/team");
        team!.Should().Contain(m => m.email == email && m.role == "StoreEmployee");

        var anna = await _f.LoginAsync(email, "Haslo123!");
        anna.user.storeIds.Select(x => x.ToString()).Should().Contain(storeId);
        var ac = _f.Authed(anna.accessToken);
        (await ac.GetAsync($"/api/ordering/stores/{storeId}/orders")).EnsureSuccessStatusCode();
        (await ac.PostAsJsonAsync($"/api/catalog/stores/{storeId}/products", new { name = "X", price = 1m }))
            .StatusCode.Should().Be(HttpStatusCode.Forbidden);
        (await ac.GetAsync($"/api/stores/{storeId}/team")).StatusCode.Should().Be(HttpStatusCode.Forbidden,
            "pracownik nie zarządza zespołem");
    }

    [Fact]
    public async Task Existing_account_joins_by_email_without_password_and_can_become_admin()
    {
        var (_, storeId, owner, _) = await StoreWithOwnerAsync();
        var customer = await _f.RegisterCustomerAsync();
        (await owner.PostAsJsonAsync($"/api/stores/{storeId}/team",
            new { email = customer.user.email, fullName = "ignorowane", role = "StoreAdmin" })).EnsureSuccessStatusCode();

        var relogged = await _f.LoginAsync(customer.user.email, "Passw0rd!");
        (await _f.Authed(relogged.accessToken).PostAsJsonAsync($"/api/catalog/stores/{storeId}/products", new { name = "Chleb", price = 5m }))
            .EnsureSuccessStatusCode();
    }

    [Fact]
    public async Task Owner_cannot_grant_driver_or_admin_create_account_without_password_or_touch_another_store()
    {
        var (adminToken, storeId, owner, _) = await StoreWithOwnerAsync();
        var other = await _f.CreateStoreAsync(adminToken);

        (await owner.PostAsJsonAsync($"/api/stores/{storeId}/team", new { email = NewEmail("d"), fullName = "D", password = "Haslo123!", role = "Driver" }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);
        (await owner.PostAsJsonAsync($"/api/stores/{storeId}/team", new { email = NewEmail("a"), fullName = "A", password = "Haslo123!", role = "Admin" }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);
        (await owner.PostAsJsonAsync($"/api/stores/{storeId}/team", new { email = NewEmail("n"), fullName = "N", role = "StoreEmployee" }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest, "nowe konto wymaga hasła początkowego");
        (await owner.GetAsync($"/api/stores/{other}/team")).StatusCode.Should().Be(HttpStatusCode.Forbidden);
        (await owner.PostAsJsonAsync($"/api/stores/{other}/team", new { email = NewEmail("x"), fullName = "X", password = "Haslo123!", role = "StoreEmployee" }))
            .StatusCode.Should().Be(HttpStatusCode.Forbidden);
    }

    [Fact]
    public async Task Remove_member_and_never_the_last_admin()
    {
        var (_, storeId, owner, ownerId) = await StoreWithOwnerAsync();
        var email = NewEmail("tomasz");
        var added = await (await owner.PostAsJsonAsync($"/api/stores/{storeId}/team",
            new { email, fullName = "Tomasz B.", password = "Haslo123!", role = "StoreEmployee" })).Content.ReadFromJsonAsync<Member>();

        (await owner.DeleteAsync($"/api/stores/{storeId}/team/{added!.id}?role=StoreEmployee")).StatusCode.Should().Be(HttpStatusCode.NoContent);
        (await owner.GetFromJsonAsync<List<Member>>($"/api/stores/{storeId}/team"))!.Should().NotContain(m => m.email == email);

        (await owner.DeleteAsync($"/api/stores/{storeId}/team/{ownerId}?role=StoreAdmin")).StatusCode.Should().Be(HttpStatusCode.Conflict,
            "sklep zawsze ma administratora");

        var second = await (await owner.PostAsJsonAsync($"/api/stores/{storeId}/team",
            new { email = NewEmail("kinga"), fullName = "Druga osoba", password = "Haslo123!", role = "StoreAdmin" })).Content.ReadFromJsonAsync<Member>();
        (await owner.DeleteAsync($"/api/stores/{storeId}/team/{second!.id}?role=StoreAdmin")).StatusCode.Should().Be(HttpStatusCode.NoContent);
    }
}
