using Microsoft.EntityFrameworkCore;
using ZipZap.Contracts.Ordering;
using ZipZap.Modules.Ordering.Domain;
using ZipZap.Modules.Ordering.Infrastructure;

namespace ZipZap.Modules.Ordering.Application;

/// <summary>
/// Liczniki zamówień do rozliczeń administratora (host, endpoint tylko dla Admina — uprawnienia sprawdza host).
/// Bez danych klientów: same liczby per sklep (witryna — w sieci zamówienia wszystkich lokalizacji).
/// </summary>
public sealed class OrderStatsQuery
{
    private readonly OrderingDbContext _db;
    public OrderStatsQuery(OrderingDbContext db) => _db = db;

    /// <summary>Zamówienia testowe (pilotaż W1, bez opłat) złożone w okresie — bez anulowanych.</summary>
    public async Task<IReadOnlyDictionary<Guid, int>> TestOrdersByStoreAsync(DateTime fromUtc, DateTime toUtc, CancellationToken ct)
        => await _db.Orders.AsNoTracking()
            .Where(o => o.PaymentMode == PaymentModes.Test && o.Status != OrderStatus.Cancelled
                && o.PlacedAtUtc >= fromUtc && o.PlacedAtUtc < toUtc)
            .GroupBy(o => o.StoreId)
            .Select(g => new { g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.Key, x => x.Count, ct);
}
