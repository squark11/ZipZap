using Microsoft.EntityFrameworkCore;
using ZipZap.BuildingBlocks.MultiTenancy;
using ZipZap.Modules.Catalog.Infrastructure;

namespace ZipZap.Modules.Catalog.Application;

/// <summary>Port <see cref="IStoreHierarchy"/> z autorytatywnego źródła (tabela sklepów Catalog). Rodzic jest niezmienny.</summary>
public sealed class CatalogStoreHierarchy : IStoreHierarchy
{
    private readonly CatalogDbContext _db;
    public CatalogStoreHierarchy(CatalogDbContext db) => _db = db;

    public Task<Guid?> GetParentAsync(Guid storeId, CancellationToken ct = default)
        => _db.Stores.AsNoTracking().IgnoreQueryFilters().Where(s => s.Id == storeId).Select(s => s.ParentStoreId).FirstOrDefaultAsync(ct);
}
