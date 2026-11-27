using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using ZipZap.BuildingBlocks.MultiTenancy;
using ZipZap.BuildingBlocks.Outbox;
using ZipZap.Modules.Catalog.Domain;

namespace ZipZap.Modules.Catalog.Infrastructure;

/// <summary>DbContext modułu Catalog — własny schemat `catalog`.</summary>
public sealed class CatalogDbContext : DbContext, IOutboxDbContext
{
    public const string Schema = "catalog";
    public const string StoreEntryStatsTable = "store_entry_stats";

    private readonly ICurrentTenant _tenant;

    public CatalogDbContext(DbContextOptions<CatalogDbContext> options, ICurrentTenant tenant)
        : base(options)
        => _tenant = tenant;

    public DbSet<Store> Stores => Set<Store>();
    public DbSet<Category> Categories => Set<Category>();
    public DbSet<PlatformCategory> PlatformCategories => Set<PlatformCategory>();
    public DbSet<Product> Products => Set<Product>();
    public DbSet<OutboxMessage> OutboxMessages => Set<OutboxMessage>();
    public DbSet<StoreEntryStat> StoreEntryStats => Set<StoreEntryStat>();
    public DbSet<StoreEntryMonthlyStat> StoreEntryMonthlyStats => Set<StoreEntryMonthlyStat>();
    public DbSet<StoreQrSource> StoreQrSources => Set<StoreQrSource>();

    protected override void OnModelCreating(ModelBuilder b)
    {
        b.HasDefaultSchema(Schema);

        b.Entity<Store>(e =>
        {
            e.ToTable("stores");
            e.HasKey(s => s.Id);
            e.Property(s => s.Name).IsRequired().HasMaxLength(200);
            e.Property(s => s.Slug).IsRequired().HasMaxLength(200);
            e.HasIndex(s => s.Slug).IsUnique();
            e.Property(s => s.Description);
            e.Property(s => s.City).IsRequired().HasMaxLength(120);
            e.Property(s => s.Address).HasMaxLength(300);
            e.Property(s => s.Phone).HasMaxLength(32);
            e.Property(s => s.Nip).HasMaxLength(15);
            e.Property(s => s.SupportCode).HasMaxLength(12);
            e.HasIndex(s => s.SupportCode).IsUnique().HasFilter("\"SupportCode\" IS NOT NULL");
            e.Property(s => s.LogoUrl).HasMaxLength(500);
            e.Property(s => s.CoverUrl).HasMaxLength(500);
            // Sieć sklepów: lokalizacja → witryna (jeden poziom, bez kaskady; rodzic ≠ sam sklep).
            e.HasOne<Store>().WithMany().HasForeignKey(s => s.ParentStoreId).OnDelete(DeleteBehavior.Restrict);
            e.HasIndex(s => s.ParentStoreId);
            e.ToTable(t => t.HasCheckConstraint("CK_stores_parent_not_self", "\"ParentStoreId\" IS NULL OR \"ParentStoreId\" <> \"Id\""));
            e.Ignore(s => s.IsLocation);
            e.Property(s => s.DeliveryNote).HasMaxLength(Store.DeliveryNoteMaxLength);
            e.Property(s => s.Latitude);
            e.Property(s => s.Longitude);
            e.Property(s => s.CommissionRate).HasColumnType("numeric(5,4)");
            e.Property(s => s.MinimumOrderValue).HasColumnType("numeric(12,2)");
            e.Property(s => s.Status).HasConversion<string>().HasMaxLength(24);
            e.Property(s => s.IsActive);
            e.Property(s => s.CreatedAtUtc);
            // Wersja agregatu (kolejność zdarzeń dla projekcji w innych modułach) + ochrona przed równoległą edycją.
            e.Property(s => s.Version).IsConcurrencyToken();
            e.Ignore(s => s.DomainEvents);
            e.Ignore(s => s.IsAcceptingOrders);
        });

        b.Entity<Category>(e =>
        {
            e.ToTable("categories");
            e.HasKey(c => c.Id);
            e.Property(c => c.Name).IsRequired().HasMaxLength(150);
            e.Property(c => c.SortOrder);
            e.HasIndex(c => new { c.StoreId, c.ParentId, c.SortOrder });
            e.Property(c => c.PlatformCategoryKey).HasMaxLength(PlatformCategory.KeyMaxLength);
            // Multi-tenancy: filtr po najemcy (pominięty gdy brak kontekstu sklepu).
            e.HasQueryFilter(c => _tenant.StoreId == null || c.StoreId == _tenant.StoreId);
        });

        // Wspólne kategorie platformy (F-6) — bez filtra najemcy; lista startowa w migracji.
        b.Entity<PlatformCategory>(e =>
        {
            e.ToTable("platform_categories");
            e.HasKey(c => c.Key);
            e.Property(c => c.Key).HasMaxLength(PlatformCategory.KeyMaxLength);
            e.Property(c => c.Name).IsRequired().HasMaxLength(PlatformCategory.NameMaxLength);
            e.HasData(PlatformCategory.Seed.Select(c => new { c.Key, c.Name, c.SortOrder, c.IsActive }));
        });

        b.Entity<Product>(e =>
        {
            e.ToTable("products");
            e.HasKey(p => p.Id);
            e.Property(p => p.Name).IsRequired().HasMaxLength(200);
            e.Property(p => p.Description);
            e.Property(p => p.Price).HasColumnType("numeric(12,2)");
            e.Property(p => p.Currency).IsRequired().HasMaxLength(3);
            e.Property(p => p.Unit).IsRequired().HasMaxLength(16);
            e.Property(p => p.ImageUrl).HasMaxLength(500);
            e.Property(p => p.IsAvailable);
            e.Property(p => p.CreatedAtUtc);
            e.Property(p => p.Version).IsConcurrencyToken();
            e.HasIndex(p => new { p.StoreId, p.CategoryId });
            e.Ignore(p => p.DomainEvents);
            e.HasQueryFilter(p => _tenant.StoreId == null || p.StoreId == _tenant.StoreId);
        });

        // Dzienne liczniki wejść na kartę sklepu wg źródła (np. kod QR) — agregat bez danych osobowych.
        b.Entity<StoreEntryStat>(e =>
        {
            e.ToTable(StoreEntryStatsTable);
            e.HasKey(s => new { s.StoreId, s.Day, s.Source });
            e.Property(s => s.Source).IsRequired().HasMaxLength(StoreEntrySource.MaxLength);
        });

        // Sumy miesięczne po zwinięciu liczników dziennych starszych niż okres retencji.
        b.Entity<StoreEntryMonthlyStat>(e =>
        {
            e.ToTable("store_entry_monthly");
            e.HasKey(s => new { s.StoreId, s.Month, s.Source });
            e.Property(s => s.Source).IsRequired().HasMaxLength(StoreEntrySource.MaxLength);
        });

        // Etykiety miejsc kodów QR zarejestrowane przez obsługę sklepu (tylko one są liczone osobno).
        b.Entity<StoreQrSource>(e =>
        {
            e.ToTable("store_qr_sources");
            e.HasKey(s => new { s.StoreId, s.Source });
            e.Property(s => s.Source).IsRequired().HasMaxLength(StoreEntrySource.MaxLength);
        });

        b.Entity<OutboxMessage>(e =>
        {
            e.ToTable("outbox_messages");
            e.HasKey(m => m.Id);
            e.Property(m => m.Type).IsRequired();
            e.Property(m => m.Payload).IsRequired();
            e.HasIndex(m => m.ProcessedAtUtc);
        });

        // Klucze Guid generujemy po stronie klienta (klasa Entity) — wyłączamy ValueGeneratedOnAdd.
        foreach (var key in b.Model.GetEntityTypes().SelectMany(t => t.GetDeclaredKeys()))
            foreach (var prop in key.Properties)
                if (prop.ClrType == typeof(Guid))
                    prop.ValueGenerated = ValueGenerated.Never;
    }
}
