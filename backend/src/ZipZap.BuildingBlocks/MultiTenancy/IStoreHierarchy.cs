namespace ZipZap.BuildingBlocks.MultiTenancy;

/// <summary>
/// Sieć sklepów (plan „sieć sklepów"): lokalizacja ma witrynę-rodzica (<c>ParentStoreId</c>, niezmienne po utworzeniu).
/// Autorytatywne źródło = moduł Catalog. Inne moduły używają portu do zakresu uprawnień właściciela sieci.
/// </summary>
public interface IStoreHierarchy
{
    /// <summary>Witryna-rodzic lokalizacji albo null (sklep pojedynczy / witryna / nieznany sklep).</summary>
    Task<Guid?> GetParentAsync(Guid storeId, CancellationToken ct = default);
}

public static class StoreScopeExtensions
{
    /// <summary>
    /// Zarządza sklepem bezpośrednio (Admin / przypisany pracownik) albo jako właściciel sieci (zarządza witryną-rodzicem
    /// lokalizacji). Rodzic jest niezmienny, więc wynik nie zależy od opóźnionej projekcji.
    /// </summary>
    public static async Task<bool> ManagesStoreOrChainAsync(this ICurrentUser user, IStoreHierarchy hierarchy, Guid storeId,
        CancellationToken ct = default)
    {
        if (user.ManagesStore(storeId)) return true;
        if (!user.IsAuthenticated) return false;
        var parent = await hierarchy.GetParentAsync(storeId, ct);
        return parent is Guid p && user.ManagesStore(p);
    }

    /// <summary>Jak <see cref="ManagesStoreOrChainAsync"/>, ale dla operacji administratora sklepu (właściciel sieci).</summary>
    public static async Task<bool> AdministersStoreOrChainAsync(this ICurrentUser user, IStoreHierarchy hierarchy, Guid storeId,
        CancellationToken ct = default)
    {
        if (user.AdministersStore(storeId)) return true;
        if (!user.IsAuthenticated) return false;
        var parent = await hierarchy.GetParentAsync(storeId, ct);
        return parent is Guid p && user.AdministersStore(p);
    }
}
