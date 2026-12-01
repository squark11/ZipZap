using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace ZipZap.Api.IntegrationTests;

/// <summary>Panel czterech ról, etap 15: lista użytkowników administratora pokazuje zakres ról (sklep albo platforma).</summary>
[Collection("api")]
public sealed class AdminUsersScopeTests
{
    private readonly ApiFactory _f;
    public AdminUsersScopeTests(ApiFactory f) => _f = f;

    private sealed record Scope(string role, Guid? storeId);
    private sealed record User(Guid id, string roles, List<Scope>? scopes);

    [Fact]
    public async Task Users_list_carries_role_scopes()
    {
        var admin = await _f.LoginAdminAsync();
        var storeId = await _f.CreateStoreAsync(admin.accessToken);
        var staff = await _f.CreateStaffAsync(admin.accessToken, storeId, "StoreEmployee");

        var users = await _f.Authed(admin.accessToken).GetFromJsonAsync<List<User>>("/api/admin/users");
        var u = users!.Single(x => x.id == Guid.Parse(staff.user.id));
        u.scopes.Should().ContainSingle(s => s.role == "StoreEmployee" && s.storeId == Guid.Parse(storeId));
    }
}
