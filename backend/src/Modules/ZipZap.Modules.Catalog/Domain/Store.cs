using System.Linq;
using ZipZap.BuildingBlocks.Domain;

namespace ZipZap.Modules.Catalog.Domain;

/// <summary>Status operacyjny sklepu (czy przyjmuje zamówienia).</summary>
public enum StoreStatus { Open, Closed, TemporarilyUnavailable }

/// <summary>Sklep — korzeń najemcy (StoreId = <see cref="Entity.Id"/>).</summary>
public sealed class Store : AggregateRoot
{
    public string Name { get; private set; } = default!;
    public string Slug { get; private set; } = default!;
    public string? Description { get; private set; }
    public string City { get; private set; } = default!;
    public string? Address { get; private set; }
    public string? Phone { get; private set; }

    /// <summary>NIP sprzedawcy (10 cyfr) — wymagany do faktur/rozliczeń. Przechowywany bez separatorów.</summary>
    public string? Nip { get; private set; }

    /// <summary>Logo sklepu (URL) — branding widoczny dla klienta. Puste = brak.</summary>
    public string? LogoUrl { get; private set; }

    /// <summary>
    /// Sieć sklepów: witryna-rodzic tej lokalizacji (null = witryna albo sklep pojedynczy). Ustawiane tylko przy
    /// utworzeniu lokalizacji — niezmienne (od tego zależy zakres uprawnień właściciela sieci).
    /// </summary>
    public Guid? ParentStoreId { get; private set; }

    /// <summary>Kolejność przydziału zamówień między lokalizacjami sieci, gdy nie znamy położenia klienta (mniejsza = pierwsza).</summary>
    public int FulfillmentPriority { get; private set; }

    public bool IsLocation => ParentStoreId.HasValue;

    /// <summary>Okładka sklepu (URL, zdjęcie 16:9) na karcie w aplikacji klienta (F-5). Puste = karta z logo.</summary>
    public string? CoverUrl { get; private set; }

    /// <summary>Krótki opis sposobu dostawy na karcie (F-5), np. „Dostawa autem sklepu". Termin wynika z rund.</summary>
    public string? DeliveryNote { get; private set; }

    public const int DeliveryNoteMaxLength = 80;

    /// <summary>Współrzędne sklepu — do proponowania sklepów wg odległości. Null = nieustalone.</summary>
    public double? Latitude { get; private set; }
    public double? Longitude { get; private set; }

    /// <summary>Prowizja ZipZap od wartości koszyka (0.10 = 10%).</summary>
    public decimal CommissionRate { get; private set; }

    /// <summary>Minimalna wartość koszyka (produktów), by złożyć zamówienie.</summary>
    public decimal MinimumOrderValue { get; private set; }

    /// <summary>Administracyjne włączenie sklepu (widoczność na platformie).</summary>
    public bool IsActive { get; private set; }

    /// <summary>Status operacyjny (przyjmowanie zamówień).</summary>
    public StoreStatus Status { get; private set; }

    /// <summary>Kod wsparcia — sklep podaje go administratorowi serwisu przy prośbie o pomoc (wgląd tylko z kodem).</summary>
    public string? SupportCode { get; private set; }

    public DateTime CreatedAtUtc { get; private set; }

    /// <summary>
    /// Wersja agregatu: rośnie przy każdej zmianie publikowanej innym modułom (StoreRegistered/StoreUpdated niosą ją
    /// jako AggregateVersion). Token współbieżności — równoległa edycja tego samego sklepu kończy się konfliktem,
    /// a nie cichym nadpisaniem, więc kolejność wersji = kolejność zatwierdzonych zmian.
    /// </summary>
    public int Version { get; private set; }

    /// <summary>Podbija wersję przed publikacją stanu; zwraca nową wersję.</summary>
    public int NextVersion() => ++Version;

    /// <summary>Sklep przyjmuje zamówienia tylko gdy aktywny i otwarty.</summary>
    public bool IsAcceptingOrders => IsActive && Status == StoreStatus.Open;

    private Store() { } // EF

    private Store(Guid id, string name, string slug, string? description,
        string city, string? address, string? phone, decimal commissionRate, decimal minimumOrderValue, string? nip)
    {
        Id = id;
        Name = name;
        Slug = slug;
        Description = description;
        City = city;
        Address = address;
        Phone = phone;
        Nip = nip;
        CommissionRate = commissionRate;
        MinimumOrderValue = minimumOrderValue;
        IsActive = true;
        Status = StoreStatus.Open;
        CreatedAtUtc = DateTime.UtcNow;
    }

    public static Store Create(string name, string slug, string? description,
        string city, string? address, string? phone, decimal commissionRate, decimal minimumOrderValue, string? nip = null)
        => new(Guid.NewGuid(), name.Trim(), slug, description, city.Trim(), address, phone, commissionRate, minimumOrderValue, NormalizeNip(nip));

    /// <summary>NIP bez separatorów (spacje/myślniki usuwane); puste → null.</summary>
    public static string? NormalizeNip(string? nip)
    {
        if (string.IsNullOrWhiteSpace(nip)) return null;
        var digits = new string(nip.Where(char.IsDigit).ToArray());
        return digits.Length == 0 ? null : digits;
    }

    public void SetNip(string? nip) => Nip = NormalizeNip(nip);

    public void SetSupportCode(string code) => SupportCode = code;

    public void UpdateCommissionRate(decimal rate) => CommissionRate = rate;
    public void UpdateMinimumOrderValue(decimal value) => MinimumOrderValue = value;
    public void SetStatus(StoreStatus status) => Status = status;
    public void Activate() => IsActive = true;
    public void Deactivate() => IsActive = false;

    public void SetLogoUrl(string? logoUrl)
        => LogoUrl = string.IsNullOrWhiteSpace(logoUrl) ? null : logoUrl.Trim();

    /// <summary>Jednorazowe przypięcie lokalizacji do witryny — tylko przy tworzeniu (patrz CatalogService).</summary>
    internal void AttachToParent(Guid parentStoreId)
    {
        if (ParentStoreId.HasValue) throw new InvalidOperationException("Lokalizacja ma już witrynę — nie można jej zmienić.");
        if (parentStoreId == Id) throw new InvalidOperationException("Sklep nie może być swoją witryną.");
        ParentStoreId = parentStoreId;
    }

    public void SetFulfillmentPriority(int priority) => FulfillmentPriority = priority;

    public void SetCoverUrl(string? coverUrl)
        => CoverUrl = string.IsNullOrWhiteSpace(coverUrl) ? null : coverUrl.Trim();

    public void SetDeliveryNote(string? note)
    {
        var v = string.IsNullOrWhiteSpace(note) ? null : note.Trim();
        if (v is { Length: > DeliveryNoteMaxLength })
            throw new ArgumentOutOfRangeException(nameof(note), $"Opis dostawy może mieć najwyżej {DeliveryNoteMaxLength} znaków.");
        DeliveryNote = v;
    }

    /// <summary>Ustawia współrzędne; przekazanie null czyści (np. po zmianie adresu do ponownego geokodowania).</summary>
    public void SetLocation(double? latitude, double? longitude)
    {
        if (latitude is < -90 or > 90) throw new ArgumentOutOfRangeException(nameof(latitude), "Szerokość musi być w zakresie -90..90.");
        if (longitude is < -180 or > 180) throw new ArgumentOutOfRangeException(nameof(longitude), "Długość musi być w zakresie -180..180.");
        Latitude = latitude;
        Longitude = longitude;
    }
}
