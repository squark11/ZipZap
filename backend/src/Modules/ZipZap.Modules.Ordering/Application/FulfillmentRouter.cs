using Microsoft.EntityFrameworkCore;
using ZipZap.Modules.Ordering.Domain.ReadModel;
using ZipZap.Modules.Ordering.Infrastructure;

namespace ZipZap.Modules.Ordering.Application;

/// <summary>
/// Sieć sklepów — wybór lokalizacji realizującej (decyzja właściciela 2026-11-27): lokalizacja, której aktywna strefa
/// obejmuje kod pocztowy; przy kilku — najbliższa wg współrzędnych klienta (gdy podane), bez nich — najniższy
/// <c>FulfillmentPriority</c>, potem Id (deterministycznie). Witryna bez lokalizacji = sama witryna.
/// </summary>
public sealed class FulfillmentRouter
{
    private readonly OrderingDbContext _db;
    public FulfillmentRouter(OrderingDbContext db) => _db = db;

    public Task<bool> IsChainAsync(Guid storefrontId, CancellationToken ct)
        => _db.CatalogStores.AsNoTracking().AnyAsync(s => s.ParentStoreId == storefrontId, ct);

    public Task<bool> IsLocationAsync(Guid storeId, CancellationToken ct)
        => _db.CatalogStores.AsNoTracking().AnyAsync(s => s.Id == storeId && s.ParentStoreId != null, ct);

    /// <returns>Id lokalizacji albo null (nie obsługujemy kodu).</returns>
    public async Task<Guid?> ResolveAsync(Guid storefrontId, string postalCode, double? lat, double? lng, CancellationToken ct)
    {
        var children = await _db.CatalogStores.AsNoTracking().Where(s => s.ParentStoreId == storefrontId).ToListAsync(ct);
        List<CatalogStoreView> candidates;
        if (children.Count == 0)
        {
            var self = await _db.CatalogStores.AsNoTracking().FirstOrDefaultAsync(s => s.Id == storefrontId, ct);
            candidates = self is null ? new() : new() { self };
        }
        else candidates = children;

        candidates = candidates.Where(c => c.IsAcceptingOrders).ToList();
        if (candidates.Count == 0) return null;
        var ids = candidates.Select(c => c.Id).ToList();
        var zones = await _db.DeliveryZones.AsNoTracking().Where(z => ids.Contains(z.StoreId) && z.IsActive).ToListAsync(ct);
        var serving = candidates.Where(c => zones.Any(z => z.StoreId == c.Id && z.Covers(postalCode))).ToList();
        if (serving.Count == 0) return null;
        if (serving.Count == 1) return serving[0].Id;

        if (lat is >= -90 and <= 90 && lng is >= -180 and <= 180)
        {
            var located = serving.Where(c => c.Latitude.HasValue && c.Longitude.HasValue).ToList();
            if (located.Count > 0)
                return located.OrderBy(c => Haversine(lat.Value, lng.Value, c.Latitude!.Value, c.Longitude!.Value)).ThenBy(c => c.Id).First().Id;
        }
        return serving.OrderBy(c => c.FulfillmentPriority).ThenBy(c => c.Id).First().Id;
    }

    /// <summary>Kod pocztowy w formacie 00-000 (po normalizacji); null = nieprawidłowy.</summary>
    public static string? NormalizePostal(string? raw)
    {
        var d = new string((raw ?? "").Where(char.IsDigit).ToArray());
        return d.Length == 5 ? $"{d[..2]}-{d[2..]}" : null;
    }

    private static double Haversine(double lat1, double lon1, double lat2, double lon2)
    {
        static double Rad(double d) => d * Math.PI / 180.0;
        var dLat = Rad(lat2 - lat1); var dLon = Rad(lon2 - lon1);
        var a = Math.Sin(dLat / 2) * Math.Sin(dLat / 2) + Math.Cos(Rad(lat1)) * Math.Cos(Rad(lat2)) * Math.Sin(dLon / 2) * Math.Sin(dLon / 2);
        return 6371.0 * 2 * Math.Atan2(Math.Sqrt(a), Math.Sqrt(1 - a));
    }
}
