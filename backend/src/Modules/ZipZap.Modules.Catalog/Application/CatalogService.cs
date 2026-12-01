using System.Globalization;
using System.Text;
using Microsoft.EntityFrameworkCore;
using ZipZap.BuildingBlocks.Domain;
using ZipZap.BuildingBlocks.Messaging;
using ZipZap.BuildingBlocks.MultiTenancy;
using ZipZap.BuildingBlocks.Outbox;
using ZipZap.Contracts.Catalog;
using ZipZap.Modules.Catalog.Domain;
using ZipZap.Modules.Catalog.Infrastructure;

namespace ZipZap.Modules.Catalog.Application;

/// <summary>Wynik jednego wiersza importu: „nowy" / „aktualizacja" / „błąd".</summary>
public sealed record ImportRowResult(int Row, string Name, string Action, string? Error);

/// <summary>Raport importu asortymentu (dry-run lub po zatwierdzeniu).</summary>
public sealed record ImportReport(bool Committed, int Total, int Created, int Updated, int Failed,
    IReadOnlyList<ImportRowResult> Rows);

/// <summary>Wejścia na kartę sklepu wg źródła (np. „qr", „qr-kasa") — same liczby, bez danych osobowych.</summary>
public sealed record StoreEntrySourceDto(string Source, int Count);
public sealed record StoreEntryStatsDto(Guid StoreId, int Days, int Total, IReadOnlyList<StoreEntrySourceDto> BySource,
    IReadOnlyList<string> RegisteredQrSources);

/// <summary>
/// Przypadki użycia Catalog. Odczyty publiczne (przeglądanie bez logowania),
/// zapisy chronione RBAC + kontrolą przynależności do sklepu.
/// </summary>
public sealed class CatalogService
{
    private readonly CatalogDbContext _db;
    private readonly ICurrentUser _currentUser;
    private readonly IIntegrationEventTypeRegistry _events;

    public CatalogService(CatalogDbContext db, ICurrentUser currentUser, IIntegrationEventTypeRegistry events)
    {
        _db = db;
        _currentUser = currentUser;
        _events = events;
    }

    // ---------- Odczyty (publiczne) ----------

    public async Task<IReadOnlyList<StoreDto>> ListStoresAsync(bool onlyActive, CancellationToken ct)
        => await ListStoresAsync(onlyActive, null, null, ct);

    /// <summary>
    /// Lista sklepów. Gdy podano współrzędne klienta (lat/lng), liczy odległość (Haversine)
    /// i sortuje od najbliższego — sklepy bez współrzędnych trafiają na koniec.
    /// </summary>
    public async Task<IReadOnlyList<StoreDto>> ListStoresAsync(bool onlyActive, double? lat, double? lng, CancellationToken ct,
        bool includeLocations = false)
    {
        var query = _db.Stores.AsNoTracking().IgnoreQueryFilters();
        if (onlyActive) query = query.Where(s => s.IsActive);
        // Sieć sklepów: lokalizacje są niewidoczne dla klienta — lista pokazuje witryny i sklepy pojedyncze.
        if (!includeLocations) query = query.Where(s => s.ParentStoreId == null);

        if (lat is not (>= -90 and <= 90) || lng is not (>= -180 and <= 180))
        {
            // Brak/nieprawidłowe współrzędne → sortowanie alfabetyczne (zachowanie domyślne).
            var sorted = await query.OrderBy(s => s.Name).ToListAsync(ct);
            return await WithPlatformCategoriesAsync(sorted.Select(s => (s, (double?)null)).ToList(), ct);
        }
        double refLat = lat.Value, refLng = lng.Value;

        var stores = await query.ToListAsync(ct);
        var ordered = stores
            .Select(s => (store: s, dist: s.Latitude.HasValue && s.Longitude.HasValue
                ? Math.Round(Haversine(refLat, refLng, s.Latitude.Value, s.Longitude.Value), 1)
                : (double?)null))
            .OrderBy(x => x.dist ?? double.MaxValue).ThenBy(x => x.store.Name)
            .ToList();
        return await WithPlatformCategoriesAsync(ordered, ct);
    }

    /// <summary>
    /// Dokleja do sklepów klucze kategorii platformy (F-6), w których sklep ma co najmniej jeden dostępny produkt —
    /// jedno zapytanie na całą listę, kolejność kluczy wg kolejności kategorii platformy; tylko aktywne kategorie.
    /// </summary>
    private async Task<IReadOnlyList<StoreDto>> WithPlatformCategoriesAsync(
        IReadOnlyList<(Store store, double? dist)> stores, CancellationToken ct)
    {
        var ids = stores.Select(x => x.store.Id).ToList();
        var pairs = await (
                from c in _db.Categories.IgnoreQueryFilters()
                where c.PlatformCategoryKey != null && ids.Contains(c.StoreId)
                join p in _db.Products.IgnoreQueryFilters() on c.Id equals p.CategoryId
                where p.IsAvailable
                select new { c.StoreId, Key = c.PlatformCategoryKey! })
            .Distinct()
            .ToListAsync(ct);
        var active = await _db.PlatformCategories.AsNoTracking().Where(c => c.IsActive)
            .OrderBy(c => c.SortOrder).Select(c => c.Key).ToListAsync(ct);
        var byStore = pairs.GroupBy(x => x.StoreId).ToDictionary(
            g => g.Key, g => (IReadOnlyList<string>)active.Where(k => g.Any(x => x.Key == k)).ToList());
        return stores.Select(x => StoreDto.From(x.store, x.dist,
            byStore.TryGetValue(x.store.Id, out var keys) ? keys : Array.Empty<string>())).ToList();
    }

    /// <summary>Odległość po wielkim okręgu (km) między dwoma punktami.</summary>
    private static double Haversine(double lat1, double lon1, double lat2, double lon2)
    {
        const double r = 6371.0; // promień Ziemi w km
        static double Rad(double d) => d * Math.PI / 180.0;
        var dLat = Rad(lat2 - lat1);
        var dLon = Rad(lon2 - lon1);
        var a = Math.Sin(dLat / 2) * Math.Sin(dLat / 2)
                + Math.Cos(Rad(lat1)) * Math.Cos(Rad(lat2)) * Math.Sin(dLon / 2) * Math.Sin(dLon / 2);
        return r * 2 * Math.Atan2(Math.Sqrt(a), Math.Sqrt(1 - a));
    }

    /// <param name="resolveLocationToStorefront">Publicznie true: lokalizacja sieci zwraca swoją witrynę (adres
    /// lokalizacji nie wycieka, stare QR lokalizacji otwierają witrynę). Wewnętrznie (gotowość, seed) false.</param>
    public async Task<Result<StoreDto>> GetStoreAsync(string idOrSlug, CancellationToken ct, bool resolveLocationToStorefront = true)
    {
        var query = _db.Stores.AsNoTracking().IgnoreQueryFilters();
        Store? store = Guid.TryParse(idOrSlug, out var id)
            ? await query.FirstOrDefaultAsync(s => s.Id == id, ct)
            : await query.FirstOrDefaultAsync(s => s.Slug == idOrSlug, ct);

        if (store is null) return Error.NotFound("Sklep nie istnieje.");
        if (resolveLocationToStorefront && store.ParentStoreId is Guid parentId)
        {
            store = await query.FirstOrDefaultAsync(s => s.Id == parentId, ct);
            if (store is null) return Error.NotFound("Sklep nie istnieje.");
        }
        return (await WithPlatformCategoriesAsync(new[] { (store, (double?)null) }, ct))[0];
    }

    // ---------- Wejścia na kartę sklepu (pomiar źródeł, np. kodów QR) ----------

    /// <summary>
    /// Zlicza jedno wejście na kartę sklepu z danego źródła (publiczne, bez logowania). Zapisuje WYŁĄCZNIE dzienny
    /// agregat (sklep, dzień UTC, źródło) — bez IP, użytkownika i urządzenia. Źródło to tylko etykieta pomiaru:
    /// niczego nie odblokowuje. Anonimowy klient nie tworzy nowych źródeł: liczone osobno są tylko stałe źródła
    /// (<see cref="StoreEntrySource.Fixed"/>) i etykiety QR zarejestrowane przez obsługę sklepu; nieznana etykieta QR
    /// trafia do „qr-other", każde inne źródło do „other" — maks. 6 + 20 wierszy na sklep i dzień.
    /// </summary>
    public async Task<Result> RecordEntryAsync(string idOrSlug, string? source, CancellationToken ct)
    {
        var query = _db.Stores.AsNoTracking().IgnoreQueryFilters();
        var storeId = Guid.TryParse(idOrSlug, out var id)
            ? await query.Where(s => s.Id == id).Select(s => (Guid?)s.Id).FirstOrDefaultAsync(ct)
            : await query.Where(s => s.Slug == idOrSlug).Select(s => (Guid?)s.Id).FirstOrDefaultAsync(ct);
        if (storeId is not Guid sid) return Result.Failure(Error.NotFound("Sklep nie istnieje."));

        var label = StoreEntrySource.Normalize(source);
        var bucket = StoreEntrySource.Fixed.Contains(label) ? label
            : !label.StartsWith(StoreEntrySource.QrPrefix, StringComparison.Ordinal) ? StoreEntrySource.Other
            : await _db.StoreQrSources.AnyAsync(q => q.StoreId == sid && q.Source == label, ct) ? label
            : StoreEntrySource.QrOther;

        var day = DateOnly.FromDateTime(DateTime.UtcNow);
        // Atomowy „upsert" na skończonej liście kluczy — równoległe wejścia nie gubią się, nie dublują wierszy
        // i nie mogą utworzyć źródła spoza listy (klucz wybiera serwer, nie klient).
        await _db.Database.ExecuteSqlInterpolatedAsync($"""
            INSERT INTO catalog.store_entry_stats ("StoreId", "Day", "Source", "Count")
            VALUES ({sid}, {day}, {bucket}, 1)
            ON CONFLICT ("StoreId", "Day", "Source") DO UPDATE SET "Count" = store_entry_stats."Count" + 1
            """, ct);
        return Result.Success();
    }

    /// <summary>
    /// Rejestruje etykietę miejsca kodu QR (np. „qr-kasa") — obsługa sklepu / admin, zanim kod trafi do druku.
    /// Limit <see cref="StoreEntrySource.MaxRegisteredQrSources"/> na sklep; blokada wiersza sklepu serializuje równoległe
    /// rejestracje, więc limitu nie da się przekroczyć wyścigiem. Ponowna rejestracja tej samej etykiety — bez zmian.
    /// </summary>
    public async Task<Result<IReadOnlyList<string>>> RegisterQrSourceAsync(Guid storeId, string? source, CancellationToken ct)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;
        var label = (source ?? string.Empty).Trim().ToLowerInvariant();
        if (!StoreEntrySource.IsRegistrable(label))
            return Error.Validation("Etykieta kodu QR musi mieć postać „qr-miejsce” (małe litery, cyfry, myślniki, maks. 40 znaków).");

        await using var tx = await _db.Database.BeginTransactionAsync(ct);
        var locked = await _db.Database.SqlQuery<Guid>(
            $"""SELECT "Id" AS "Value" FROM catalog.stores WHERE "Id" = {storeId} FOR UPDATE""").ToListAsync(ct);
        if (locked.Count == 0) return Error.NotFound("Sklep nie istnieje.");

        if (!await _db.StoreQrSources.AnyAsync(q => q.StoreId == storeId && q.Source == label, ct))
        {
            var count = await _db.StoreQrSources.CountAsync(q => q.StoreId == storeId, ct);
            if (count >= StoreEntrySource.MaxRegisteredQrSources)
                return Error.Conflict($"Sklep ma już {StoreEntrySource.MaxRegisteredQrSources} etykiet kodów QR — użyj istniejącej.");
            _db.StoreQrSources.Add(new StoreQrSource(storeId, label, _currentUser.UserId));
            await _db.SaveChangesAsync(ct);
        }
        await tx.CommitAsync(ct);
        return Result.Success(await ListQrSourcesAsync(storeId, ct));
    }

    private async Task<IReadOnlyList<string>> ListQrSourcesAsync(Guid storeId, CancellationToken ct)
        => await _db.StoreQrSources.AsNoTracking().Where(q => q.StoreId == storeId)
            .OrderBy(q => q.Source).Select(q => q.Source).ToListAsync(ct);

    /// <summary>
    /// Wejścia na kartę sklepu z ostatnich <paramref name="days"/> dni wg źródła (obsługa sklepu / admin) + zarejestrowane
    /// etykiety QR. Maks. <see cref="StoreEntrySource.DailyRetentionDays"/> dni (tyle trzymamy liczniki dzienne).
    /// </summary>
    public async Task<Result<StoreEntryStatsDto>> GetEntryStatsAsync(Guid storeId, int days, CancellationToken ct)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;
        days = Math.Clamp(days, 1, StoreEntrySource.DailyRetentionDays);
        var since = DateOnly.FromDateTime(DateTime.UtcNow).AddDays(-(days - 1));
        var bySource = await _db.StoreEntryStats.AsNoTracking()
            .Where(s => s.StoreId == storeId && s.Day >= since)
            .GroupBy(s => s.Source)
            .Select(g => new StoreEntrySourceDto(g.Key, g.Sum(x => x.Count)))
            .ToListAsync(ct);
        bySource = bySource.OrderByDescending(s => s.Count).ThenBy(s => s.Source).ToList();
        return new StoreEntryStatsDto(storeId, days, bySource.Sum(s => s.Count), bySource,
            await ListQrSourcesAsync(storeId, ct));
    }

    /// <summary>
    /// Retencja: liczniki dzienne starsze niż <paramref name="keepFrom"/> są dodawane do sum miesięcznych i usuwane —
    /// jedną instrukcją (DELETE … RETURNING → INSERT … ON CONFLICT), więc równoległe uruchomienie (kilka instancji)
    /// nie liczy niczego dwa razy. Zwraca liczbę dodanych/zaktualizowanych sum miesięcznych.
    /// </summary>
    public Task<int> CompactEntryStatsAsync(DateOnly keepFrom, CancellationToken ct)
        => _db.Database.ExecuteSqlInterpolatedAsync($"""
            WITH old AS (
                DELETE FROM catalog.store_entry_stats WHERE "Day" < {keepFrom}
                RETURNING "StoreId", "Day", "Source", "Count")
            INSERT INTO catalog.store_entry_monthly ("StoreId", "Month", "Source", "Count")
            SELECT "StoreId", date_trunc('month', "Day")::date, "Source", SUM("Count")::int FROM old
            GROUP BY "StoreId", date_trunc('month', "Day")::date, "Source"
            ON CONFLICT ("StoreId", "Month", "Source") DO UPDATE SET "Count" = store_entry_monthly."Count" + EXCLUDED."Count"
            """, ct);

    /// <summary>Kod wsparcia sklepu (właściciel/Admin); generuje unikalny przy pierwszym pobraniu.</summary>
    public async Task<Result<string>> GetOrCreateSupportCodeAsync(Guid storeId, CancellationToken ct)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;
        var store = await _db.Stores.IgnoreQueryFilters().FirstOrDefaultAsync(s => s.Id == storeId, ct);
        if (store is null) return Error.NotFound("Sklep nie istnieje.");
        if (string.IsNullOrEmpty(store.SupportCode))
        {
            string code;
            do { code = GenerateSupportCode(); }
            while (await _db.Stores.IgnoreQueryFilters().AnyAsync(s => s.SupportCode == code, ct));
            store.SetSupportCode(code);
            var saved = await SaveVersionedAsync(ct);
            if (saved.IsFailure) return saved.Error;
        }
        return store.SupportCode!;
    }

    /// <summary>Administrator serwisu: znajduje sklep po kodzie wsparcia (wgląd tylko z kodem).</summary>
    public async Task<Result<StoreDto>> FindBySupportCodeAsync(string code, CancellationToken ct)
    {
        var norm = (code ?? string.Empty).Trim().ToUpperInvariant();
        if (norm.Length < 4) return Error.Validation("Podaj kod wsparcia.");
        var store = await _db.Stores.AsNoTracking().IgnoreQueryFilters().FirstOrDefaultAsync(s => s.SupportCode == norm, ct);
        return store is null ? Error.NotFound("Nie znaleziono sklepu dla tego kodu.") : StoreDto.From(store);
    }

    private static string GenerateSupportCode()
    {
        const string alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // bez mylących 0/O/1/I
        var bytes = System.Security.Cryptography.RandomNumberGenerator.GetBytes(6);
        return new string(bytes.Select(b => alphabet[b % alphabet.Length]).ToArray());
    }

    /// <summary>Czy sklep jest lokalizacją sieci (nie ma własnego katalogu — oferta jest w witrynie).</summary>
    public Task<bool> IsLocationAsync(Guid storeId, CancellationToken ct)
        => _db.Stores.AsNoTracking().IgnoreQueryFilters().AnyAsync(s => s.Id == storeId && s.ParentStoreId != null, ct);

    /// <summary>Witryna lokalizacji albo null (autorytatywne źródło dla <see cref="IStoreHierarchy"/>).</summary>
    public Task<Guid?> GetParentStoreIdAsync(Guid storeId, CancellationToken ct)
        => _db.Stores.AsNoTracking().IgnoreQueryFilters().Where(s => s.Id == storeId).Select(s => s.ParentStoreId).FirstOrDefaultAsync(ct);

    public async Task<Result<IReadOnlyList<CategoryDto>>> ListCategoriesAsync(Guid storeId, CancellationToken ct)
    {
        if (await IsLocationAsync(storeId, ct)) return Error.NotFound("Sklep nie istnieje.");
        return await _db.Categories.AsNoTracking().IgnoreQueryFilters()
            .Where(c => c.StoreId == storeId)
            .OrderBy(c => c.SortOrder).ThenBy(c => c.Name)
            .Select(c => CategoryDto.From(c)).ToListAsync(ct);
    }

    public async Task<Result<IReadOnlyList<ProductDto>>> ListProductsPublicAsync(Guid storeId, Guid? categoryId, CancellationToken ct)
    {
        if (await IsLocationAsync(storeId, ct)) return Error.NotFound("Sklep nie istnieje.");
        return Result.Success(await ListProductsAsync(storeId, categoryId, ct));
    }

    public async Task<IReadOnlyList<ProductDto>> ListProductsAsync(Guid storeId, Guid? categoryId, CancellationToken ct)
    {
        var query = _db.Products.AsNoTracking().IgnoreQueryFilters().Where(p => p.StoreId == storeId);
        if (categoryId.HasValue) query = query.Where(p => p.CategoryId == categoryId.Value);
        return await query.OrderBy(p => p.Name).Select(p => ProductDto.From(p)).ToListAsync(ct);
    }

    public async Task<Result<ProductDto>> GetProductAsync(Guid id, CancellationToken ct)
    {
        var product = await _db.Products.AsNoTracking().IgnoreQueryFilters()
            .FirstOrDefaultAsync(p => p.Id == id, ct);
        // Produkt lokalizacji (sprzed przepięcia do sieci) — publicznie nie istnieje; oferta jest w witrynie.
        if (product is null || await IsLocationAsync(product.StoreId, ct)) return Error.NotFound("Produkt nie istnieje.");
        return ProductDto.From(product);
    }

    /// <summary>
    /// Drzewo sklepów dla panelu: Admin — wszystko; pracownik witryny — witryna + jej lokalizacje; pracownik lokalizacji —
    /// tylko jego lokalizacje (+ witryna jako kontekst tylko do odczytu, CanManage = false).
    /// </summary>
    public async Task<IReadOnlyList<StoreTreeNodeDto>> GetStoreTreeAsync(CancellationToken ct)
    {
        var all = _db.Stores.AsNoTracking().IgnoreQueryFilters();
        if (_currentUser.Roles.Contains("Admin"))
            return (await all.OrderBy(s => s.ParentStoreId).ThenBy(s => s.FulfillmentPriority).ThenBy(s => s.Name).ToListAsync(ct))
                .Select(s => StoreTreeNodeDto.From(s, true)).ToList();
        var mine = _currentUser.StoreIds.ToList();
        var stores = await all.Where(s => mine.Contains(s.Id) || (s.ParentStoreId != null && mine.Contains(s.ParentStoreId.Value)))
            .ToListAsync(ct);
        var parentIds = stores.Where(s => s.ParentStoreId != null).Select(s => s.ParentStoreId!.Value)
            .Where(p => stores.All(s => s.Id != p)).Distinct().ToList();
        var contextParents = await all.Where(s => parentIds.Contains(s.Id)).ToListAsync(ct);
        return stores.Select(s => StoreTreeNodeDto.From(s, true))
            .Concat(contextParents.Select(s => StoreTreeNodeDto.From(s, false)))
            .OrderBy(n => n.ParentStoreId).ThenBy(n => n.FulfillmentPriority).ThenBy(n => n.Name).ToList();
    }

    // ---------- Zapisy ----------

    public async Task<Result<StoreDto>> CreateStoreAsync(
        string name, string? slug, string? description, string city, string? address, string? phone,
        decimal commissionRate, decimal minimumOrderValue, CancellationToken ct,
        string? logoUrl = null, double? latitude = null, double? longitude = null, string? nip = null,
        Guid? parentStoreId = null, int fulfillmentPriority = 0)
    {
        if (string.IsNullOrWhiteSpace(name)) return Error.Validation("Nazwa sklepu jest wymagana.");
        if (parentStoreId is Guid pid)
        {
            // Sieć: jeden poziom — rodzic musi istnieć i sam nie być lokalizacją; uprawnienie sprawdza wywołujący endpoint.
            var parent = await _db.Stores.IgnoreQueryFilters().AsNoTracking().FirstOrDefaultAsync(s => s.Id == pid, ct);
            if (parent is null) return Error.Validation("Witryna sieci nie istnieje.");
            if (parent.ParentStoreId is not null) return Error.Validation("Lokalizacja nie może mieć własnych lokalizacji.");
        }
        if (commissionRate is < 0 or > 1) return Error.Validation("Prowizja musi być w zakresie 0–1 (np. 0.10).");
        if (minimumOrderValue < 0) return Error.Validation("Minimalna wartość zamówienia nie może być ujemna.");

        var finalSlug = Slugify(string.IsNullOrWhiteSpace(slug) ? name : slug!);
        if (await _db.Stores.IgnoreQueryFilters().AnyAsync(s => s.Slug == finalSlug, ct))
            return Error.Conflict($"Sklep o slug '{finalSlug}' już istnieje.");

        var store = Store.Create(name, finalSlug, description, city, address, phone, commissionRate, minimumOrderValue, nip);
        if (parentStoreId is Guid parentId) store.AttachToParent(parentId);
        store.SetFulfillmentPriority(fulfillmentPriority);
        store.SetLogoUrl(logoUrl);
        if (latitude.HasValue && longitude.HasValue)
        {
            var loc = TrySetLocation(store, latitude, longitude);
            if (loc.IsFailure) return loc.Error;
        }
        _db.Stores.Add(store);
        PublishStoreState(store, isRegistration: true);

        await _db.SaveChangesAsync(ct);
        return StoreDto.From(store);
    }

    private static Result TrySetLocation(Store store, double? latitude, double? longitude)
    {
        try { store.SetLocation(latitude, longitude); return Result.Success(); }
        catch (ArgumentOutOfRangeException ex) { return Result.Failure(Error.Validation(ex.Message)); }
    }

    public async Task<Result<StoreDto>> UpdateStoreAsync(
        Guid storeId, decimal? commissionRate, bool? isActive, string? status, decimal? minimumOrderValue, CancellationToken ct,
        string? logoUrl = null, double? latitude = null, double? longitude = null,
        string? coverUrl = null, string? deliveryNote = null, int? fulfillmentPriority = null)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;

        var store = await _db.Stores.IgnoreQueryFilters().FirstOrDefaultAsync(s => s.Id == storeId, ct);
        if (store is null) return Error.NotFound("Sklep nie istnieje.");

        if (commissionRate.HasValue)
        {
            if (commissionRate is < 0 or > 1) return Error.Validation("Prowizja musi być w zakresie 0–1.");
            store.UpdateCommissionRate(commissionRate.Value);
        }
        if (minimumOrderValue.HasValue)
        {
            if (minimumOrderValue < 0) return Error.Validation("Minimalna wartość zamówienia nie może być ujemna.");
            store.UpdateMinimumOrderValue(minimumOrderValue.Value);
        }
        if (isActive.HasValue)
        {
            if (isActive.Value) store.Activate(); else store.Deactivate();
        }
        if (!string.IsNullOrWhiteSpace(status))
        {
            if (!Enum.TryParse<StoreStatus>(status, ignoreCase: true, out var parsed))
                return Error.Validation($"Nieznany status '{status}' (Open/Closed/TemporarilyUnavailable).");
            store.SetStatus(parsed);
        }
        // logoUrl != null => ustaw (pusty łańcuch = wyczyść); współrzędne ustawiamy parami.
        if (logoUrl is not null) store.SetLogoUrl(logoUrl);
        if (fulfillmentPriority.HasValue) store.SetFulfillmentPriority(fulfillmentPriority.Value);
        // Okładka i opis dostawy (F-5): null = bez zmian, pusty łańcuch = wyczyść.
        if (coverUrl is not null)
        {
            if (coverUrl.Trim().Length > 0 && !IsHttpUrl(coverUrl))
                return Error.Validation("Okładka musi być adresem https:// (lub http://) do zdjęcia.");
            store.SetCoverUrl(coverUrl);
        }
        if (deliveryNote is not null)
        {
            if (deliveryNote.Trim().Length > Store.DeliveryNoteMaxLength)
                return Error.Validation($"Opis dostawy może mieć najwyżej {Store.DeliveryNoteMaxLength} znaków.");
            store.SetDeliveryNote(deliveryNote);
        }
        if (latitude.HasValue && longitude.HasValue)
        {
            var loc = TrySetLocation(store, latitude, longitude);
            if (loc.IsFailure) return loc.Error;
        }

        PublishStoreState(store, isRegistration: false);
        var saved = await SaveVersionedAsync(ct);
        if (saved.IsFailure) return saved.Error;
        return StoreDto.From(store);
    }

    /// <summary>
    /// Re-emituje StoreUpdated dla wszystkich sklepów, odświeżając read-modele
    /// konsumentów (np. Ordering). Naprawia rekordy sprzed rozszerzenia zdarzeń
    /// o Status/MinimumOrderValue (stary sklep z pustym Status = nie przyjmuje
    /// zamówień). Tylko admin. Idempotentne.
    /// </summary>
    public async Task<Result<int>> ResyncStoreProjectionsAsync(CancellationToken ct)
    {
        // Śledzone (nie AsNoTracking): każde re-emitowane zdarzenie niesie NOWĄ wersję sklepu, więc konsument
        // je zastosuje (starsza lub równa wersja byłaby pominięta jako przeterminowana).
        var stores = await _db.Stores.IgnoreQueryFilters().ToListAsync(ct);
        foreach (var store in stores)
            PublishStoreState(store, isRegistration: false);
        var saved = await SaveVersionedAsync(ct);
        if (saved.IsFailure) return saved.Error;
        return stores.Count;
    }

    /// <summary>Publikuje stan sklepu z nową wersją agregatu (konsumenci stosują tylko wersje nowsze od znanej).</summary>
    private void PublishStoreState(Store store, bool isRegistration)
    {
        var version = store.NextVersion();
        if (isRegistration)
            _db.AddOutboxMessage(new StoreRegistered(store.Id, store.Name, store.Slug, store.CommissionRate,
                store.City, store.IsActive, store.Status.ToString(), store.MinimumOrderValue, version,
                store.ParentStoreId, store.Latitude, store.Longitude, store.FulfillmentPriority), _events);
        else
            _db.AddOutboxMessage(new StoreUpdated(store.Id, store.CommissionRate, store.IsActive,
                store.Status.ToString(), store.MinimumOrderValue, version,
                store.ParentStoreId, store.Latitude, store.Longitude, store.FulfillmentPriority), _events);
    }

    /// <summary>
    /// Zapis z ochroną wersji sklepu/produktu: równoległa zmiana tych samych danych (inna osoba, druga karta) kończy
    /// się konfliktem 409 i niczego nie zapisuje (także zdarzeń) — zamiast cichego nadpisania albo błędu 500.
    /// </summary>
    private async Task<Result> SaveVersionedAsync(CancellationToken ct)
    {
        try
        {
            await _db.SaveChangesAsync(ct);
            return Result.Success();
        }
        catch (DbUpdateConcurrencyException)
        {
            _db.ChangeTracker.Clear();
            return Result.Failure(Error.Conflict("Te dane zmieniły się w międzyczasie — odśwież i spróbuj ponownie."));
        }
    }

    private static bool IsHttpUrl(string value)
        => Uri.TryCreate(value.Trim(), UriKind.Absolute, out var u)
           && (u.Scheme == Uri.UriSchemeHttps || u.Scheme == Uri.UriSchemeHttp);

    // ---------- Kategorie platformy (F-6) ----------

    /// <summary>Lista kategorii platformy; dla klienta tylko aktywne, dla administratora wszystkie.</summary>
    public async Task<IReadOnlyList<PlatformCategoryDto>> ListPlatformCategoriesAsync(bool includeInactive, CancellationToken ct)
    {
        var q = _db.PlatformCategories.AsNoTracking();
        if (!includeInactive) q = q.Where(c => c.IsActive);
        var list = await q.OrderBy(c => c.SortOrder).ThenBy(c => c.Key).ToListAsync(ct);
        return list.Select(PlatformCategoryDto.From).ToList();
    }

    /// <summary>Administrator: nazwa, kolejność, widoczność. Klucza (= ikony w aplikacji) nie zmienia się.</summary>
    public async Task<Result<PlatformCategoryDto>> UpdatePlatformCategoryAsync(
        string key, string? name, int? sortOrder, bool? isActive, CancellationToken ct)
    {
        var c = await _db.PlatformCategories.FirstOrDefaultAsync(x => x.Key == key, ct);
        if (c is null) return Error.NotFound("Kategoria platformy nie istnieje.");
        if (name is not null)
        {
            var n = name.Trim();
            if (n.Length == 0 || n.Length > PlatformCategory.NameMaxLength)
                return Error.Validation($"Nazwa jest wymagana (najwyżej {PlatformCategory.NameMaxLength} znaków).");
            c.Rename(n);
        }
        if (sortOrder.HasValue) c.Reorder(sortOrder.Value);
        if (isActive.HasValue) c.SetActive(isActive.Value);
        await _db.SaveChangesAsync(ct);
        return PlatformCategoryDto.From(c);
    }

    /// <summary>Sklep przypina swoją kategorię do kategorii platformy (pusty klucz = odepnij).</summary>
    public async Task<Result<CategoryDto>> SetCategoryPlatformAsync(Guid categoryId, string? key, CancellationToken ct)
    {
        var category = await _db.Categories.IgnoreQueryFilters().FirstOrDefaultAsync(c => c.Id == categoryId, ct);
        if (category is null) return Error.NotFound("Kategoria nie istnieje.");
        var guard = await EnsureCanManageStoreAsync(category.StoreId, ct);
        if (guard.IsFailure) return guard.Error;
        var (ok, resolved, error) = await ResolvePlatformKeyAsync(key, ct);
        if (!ok) return error!;
        category.SetPlatformCategory(resolved);
        await _db.SaveChangesAsync(ct);
        return CategoryDto.From(category);
    }

    /// <summary>Pusty → null; inaczej klucz musi istnieć i być aktywny.</summary>
    private async Task<(bool Ok, string? Key, Error? Error)> ResolvePlatformKeyAsync(string? key, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(key)) return (true, null, null);
        var k = key.Trim().ToLowerInvariant();
        if (!await _db.PlatformCategories.AnyAsync(c => c.Key == k && c.IsActive, ct))
            return (false, null, Error.Validation($"Nieznana kategoria platformy „{key}”."));
        return (true, k, null);
    }

    public async Task<Result<CategoryDto>> CreateCategoryAsync(
        Guid storeId, string name, int sortOrder, Guid? parentId, CancellationToken ct, string? platformCategoryKey = null)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;
        if (await IsLocationAsync(storeId, ct)) return Error.Validation(LocationCatalogMessage);
        if (string.IsNullOrWhiteSpace(name)) return Error.Validation("Nazwa kategorii jest wymagana.");
        if (!await StoreExists(storeId, ct)) return Error.NotFound("Sklep nie istnieje.");
        var (ok, platformKey, error) = await ResolvePlatformKeyAsync(platformCategoryKey, ct);
        if (!ok) return error!;

        var category = new Category(storeId, name, sortOrder, parentId);
        category.SetPlatformCategory(platformKey);
        _db.Categories.Add(category);
        await _db.SaveChangesAsync(ct);
        return CategoryDto.From(category);
    }

    public async Task<Result<ProductDto>> CreateProductAsync(
        Guid storeId, Guid? categoryId, string name, string? description,
        decimal price, string? currency, string? unit, int? stockQty, string? imageUrl,
        IReadOnlyList<ProductUnitOption>? unitOptions, CancellationToken ct)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;
        if (await IsLocationAsync(storeId, ct)) return Error.Validation(LocationCatalogMessage);
        if (string.IsNullOrWhiteSpace(name)) return Error.Validation("Nazwa produktu jest wymagana.");
        if (price < 0) return Error.Validation("Cena nie może być ujemna.");
        if (!await StoreExists(storeId, ct)) return Error.NotFound("Sklep nie istnieje.");

        var fallbackUnit = string.IsNullOrWhiteSpace(unit) ? "szt" : unit!;
        var (effUnit, effPrice, optsJson) = ResolveUnitOptions(unitOptions, fallbackUnit, price);

        var product = Product.Create(storeId, categoryId, name, description, effPrice,
            string.IsNullOrWhiteSpace(currency) ? "PLN" : currency!.ToUpperInvariant(),
            effUnit, stockQty, imageUrl, optsJson);

        _db.Products.Add(product);
        _db.AddOutboxMessage(
            new ProductPublished(product.Id, product.StoreId, product.Name, product.Price,
                product.Currency, product.Unit, product.IsAvailable, product.UnitOptionsJson, product.NextVersion()),
            _events);

        await _db.SaveChangesAsync(ct);
        return ProductDto.From(product);
    }

    public async Task<Result<ProductDto>> UpdateProductAsync(
        Guid productId, string? name, decimal? price, bool? isAvailable,
        Guid? categoryId, int? stockQty, string? description, string? imageUrl,
        IReadOnlyList<ProductUnitOption>? unitOptions, CancellationToken ct)
    {
        var product = await _db.Products.IgnoreQueryFilters().FirstOrDefaultAsync(p => p.Id == productId, ct);
        if (product is null) return Error.NotFound("Produkt nie istnieje.");

        var guard = await EnsureCanManageStoreAsync(product.StoreId, ct);
        if (guard.IsFailure) return guard.Error;
        if (price is < 0) return Error.Validation("Cena nie może być ujemna.");

        product.Update(name, price, isAvailable, categoryId, stockQty, description, imageUrl);
        // Jednostki podane w update nadpisują komplet (pierwsza = domyślna).
        if (unitOptions is { Count: > 0 })
        {
            var (effUnit, effPrice, optsJson) = ResolveUnitOptions(unitOptions, product.Unit, product.Price);
            product.SetUnitOptions(effUnit, effPrice, optsJson);
        }
        _db.AddOutboxMessage(
            new ProductUpdated(product.Id, product.StoreId, product.Name, product.Price,
                product.Currency, product.Unit, product.IsAvailable, product.UnitOptionsJson, product.NextVersion()),
            _events);

        var saved = await SaveVersionedAsync(ct);
        if (saved.IsFailure) return saved.Error;
        return ProductDto.From(product);
    }

    /// <summary>Normalizuje opcje jednostek: pierwsza = domyślna (Unit/Price); JSON tylko gdy &gt;1 opcja.</summary>
    private static (string unit, decimal price, string? json) ResolveUnitOptions(
        IReadOnlyList<ProductUnitOption>? options, string fallbackUnit, decimal fallbackPrice)
    {
        if (options is { Count: > 0 })
        {
            var norm = options
                .Where(o => !string.IsNullOrWhiteSpace(o.Unit) && o.Price >= 0)
                .Select(o => new ProductUnitOption(o.Unit.Trim(), o.Price))
                .ToList();
            if (norm.Count == 1) return (norm[0].Unit, norm[0].Price, null);
            if (norm.Count > 1) return (norm[0].Unit, norm[0].Price, System.Text.Json.JsonSerializer.Serialize(norm));
        }
        return (fallbackUnit, fallbackPrice, null);
    }

    /// <summary>
    /// Import asortymentu z CSV (separator „;", nagłówek: nazwa;kategoria;cena;jednostka;dostepny).
    /// Upsert po nazwie w obrębie sklepu; kategorie dopasowane po nazwie (tworzone gdy brak).
    /// `commit=false` = tylko walidacja/podgląd (bez zapisu).
    /// </summary>
    public async Task<Result<ImportReport>> ImportProductsAsync(Guid storeId, string content, bool commit, CancellationToken ct)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;
        if (await IsLocationAsync(storeId, ct)) return Error.Validation(LocationCatalogMessage);
        if (!await StoreExists(storeId, ct)) return Error.NotFound("Sklep nie istnieje.");
        if (string.IsNullOrWhiteSpace(content)) return Error.Validation("Pusty plik.");

        var lines = content.TrimStart('﻿').Replace("\r\n", "\n").Replace("\r", "\n")
            .Split('\n').Where(l => l.Trim().Length > 0).ToList();
        if (lines.Count < 2) return Error.Validation("Brak wierszy danych (nagłówek + min. 1 wiersz).");

        var header = lines[0].Split(';').Select(h => h.Trim().ToLowerInvariant()).ToList();
        int iName = header.IndexOf("nazwa"), iCat = header.IndexOf("kategoria"),
            iPrice = header.IndexOf("cena"), iUnit = header.IndexOf("jednostka"), iAvail = header.IndexOf("dostepny");
        if (iName < 0 || iPrice < 0 || iUnit < 0)
            return Error.Validation("Nagłówek musi zawierać kolumny: nazwa;kategoria;cena;jednostka;dostepny.");

        var existingCats = await _db.Categories.IgnoreQueryFilters().Where(c => c.StoreId == storeId).ToListAsync(ct);
        var catByName = existingCats.ToDictionary(c => c.Name.Trim().ToLowerInvariant(), c => c);
        var newCats = new Dictionary<string, Category>();
        var existingProducts = await _db.Products.IgnoreQueryFilters().Where(p => p.StoreId == storeId).ToListAsync(ct);
        var prodByName = existingProducts
            .GroupBy(p => p.Name.Trim().ToLowerInvariant())
            .ToDictionary(g => g.Key, g => g.First());

        var results = new List<ImportRowResult>();
        var seen = new HashSet<string>();
        int created = 0, updated = 0, failed = 0;

        for (var r = 1; r < lines.Count; r++)
        {
            var cols = lines[r].Split(';');
            string cell(int i) => i >= 0 && i < cols.Length ? cols[i].Trim() : "";
            var name = cell(iName);
            var rowNo = r + 1;

            if (string.IsNullOrWhiteSpace(name))
            { results.Add(new(rowNo, name, "błąd", "brak nazwy")); failed++; continue; }

            var key = name.ToLowerInvariant();
            if (!seen.Add(key))
            { results.Add(new(rowNo, name, "błąd", "duplikat nazwy w pliku")); failed++; continue; }

            var priceStr = cell(iPrice).Replace(" ", "").Replace(",", ".");
            if (!decimal.TryParse(priceStr, NumberStyles.Number, CultureInfo.InvariantCulture, out var price) || price < 0)
            { results.Add(new(rowNo, name, "błąd", $"nieprawidłowa cena '{cell(iPrice)}'")); failed++; continue; }

            var unit = cell(iUnit);
            if (string.IsNullOrWhiteSpace(unit)) unit = "szt";
            var availCell = (iAvail >= 0 ? cell(iAvail) : "tak").ToLowerInvariant();
            var isAvailable = availCell is "" or "tak" or "true" or "1" or "yes" or "y";

            Category? category = null;
            var catName = iCat >= 0 ? cell(iCat) : "";
            if (!string.IsNullOrWhiteSpace(catName))
            {
                var ckey = catName.ToLowerInvariant();
                if (catByName.TryGetValue(ckey, out var ec)) category = ec;
                else if (newCats.TryGetValue(ckey, out var nc)) category = nc;
                else
                {
                    category = new Category(storeId, catName, existingCats.Count + newCats.Count, null);
                    newCats[ckey] = category;
                    if (commit) _db.Categories.Add(category);
                }
            }

            if (prodByName.TryGetValue(key, out var existing))
            {
                if (commit)
                {
                    existing.Update(name, price, isAvailable, category?.Id, null, null, null);
                    // Pełny stan produktu (także jednostki) — zdarzenie z wersją jest migawką, nie różnicą.
                    _db.AddOutboxMessage(new ProductUpdated(existing.Id, existing.StoreId, existing.Name,
                        existing.Price, existing.Currency, existing.Unit, existing.IsAvailable,
                        existing.UnitOptionsJson, existing.NextVersion()), _events);
                }
                results.Add(new(rowNo, name, "aktualizacja", null)); updated++;
            }
            else
            {
                if (commit)
                {
                    var product = Product.Create(storeId, category?.Id, name, null, price, "PLN", unit, null, null);
                    if (!isAvailable) product.Update(null, null, false, null, null, null, null);
                    _db.Products.Add(product);
                    _db.AddOutboxMessage(new ProductPublished(product.Id, product.StoreId, product.Name,
                        product.Price, product.Currency, product.Unit, product.IsAvailable,
                        product.UnitOptionsJson, product.NextVersion()), _events);
                }
                results.Add(new(rowNo, name, "nowy", null)); created++;
            }
        }

        if (commit)
        {
            var saved = await SaveVersionedAsync(ct);
            if (saved.IsFailure) return saved.Error;
        }
        return new ImportReport(commit, results.Count, created, updated, failed, results);
    }

    /// <summary>
    /// Eksport asortymentu do CSV w formacie zgodnym z importem
    /// (nazwa;kategoria;cena;jednostka;dostepny) — do edycji offline i ponownego wgrania.
    /// Wiersze z separatorem/cudzysłowem są cytowane (RFC 4180).
    /// </summary>
    public async Task<Result<string>> ExportProductsAsync(Guid storeId, CancellationToken ct)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;
        if (!await StoreExists(storeId, ct)) return Error.NotFound("Sklep nie istnieje.");

        var cats = await _db.Categories.AsNoTracking().IgnoreQueryFilters()
            .Where(c => c.StoreId == storeId).ToDictionaryAsync(c => c.Id, c => c.Name, ct);
        var products = await _db.Products.AsNoTracking().IgnoreQueryFilters()
            .Where(p => p.StoreId == storeId).ToListAsync(ct);

        string CatName(Guid? id) => id.HasValue && cats.TryGetValue(id.Value, out var n) ? n : "";

        var ordered = products
            .OrderBy(p => CatName(p.CategoryId), StringComparer.OrdinalIgnoreCase)
            .ThenBy(p => p.Name, StringComparer.OrdinalIgnoreCase);

        var sb = new StringBuilder();
        sb.Append("nazwa;kategoria;cena;jednostka;dostepny\r\n");
        foreach (var p in ordered)
        {
            var price = p.Price.ToString("0.00", CultureInfo.InvariantCulture).Replace('.', ',');
            sb.Append(Csv(p.Name)).Append(';')
              .Append(Csv(CatName(p.CategoryId))).Append(';')
              .Append(price).Append(';')
              .Append(Csv(p.Unit)).Append(';')
              .Append(p.IsAvailable ? "tak" : "nie").Append("\r\n");
        }
        return sb.ToString();

        static string Csv(string? field)
        {
            field ??= "";
            return field.IndexOfAny(new[] { ';', '"', '\n', '\r' }) >= 0
                ? "\"" + field.Replace("\"", "\"\"") + "\""
                : field;
        }
    }

    // ---------- Pomocnicze ----------

    private Task<bool> StoreExists(Guid storeId, CancellationToken ct)
        => _db.Stores.IgnoreQueryFilters().AnyAsync(s => s.Id == storeId, ct);

    private const string LocationCatalogMessage = "Oferta jest wspólna dla sieci — edytuj ją w witrynie sieci.";

    /// <summary>
    /// Admin / ADMINISTRATOR sklepu albo właściciel sieci (administruje witryną-rodzicem lokalizacji). Pracownik sklepu
    /// nie zmienia oferty, profilu, kategorii ani kodów QR.
    /// </summary>
    private async Task<Result> EnsureCanManageStoreAsync(Guid storeId, CancellationToken ct)
    {
        if (_currentUser.AdministersStore(storeId)) return Result.Success();
        return _currentUser.IsAuthenticated && await GetParentStoreIdAsync(storeId, ct) is Guid parent && _currentUser.AdministersStore(parent)
            ? Result.Success()
            : Result.Failure(Error.Forbidden("Brak uprawnień do zarządzania tym sklepem."));
    }

    private static string Slugify(string input)
    {
        var sb = new StringBuilder(input.Length);
        foreach (var ch in input.Trim().ToLowerInvariant())
        {
            if (char.IsLetterOrDigit(ch)) sb.Append(ch);
            else if (ch is ' ' or '-' or '_' && sb.Length > 0 && sb[^1] != '-') sb.Append('-');
        }
        return sb.ToString().Trim('-') is { Length: > 0 } s ? s : Guid.NewGuid().ToString("n")[..8];
    }
}
