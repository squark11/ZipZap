using ZipZap.BuildingBlocks.Domain;

namespace ZipZap.Modules.Delivery.Domain;

public enum DeliveryStatus { AvailableForPickup, Assigned, InTransit, Delivered }

public sealed class DeliveryDomainException : Exception
{
    public DeliveryDomainException(string message) : base(message) { }
}

/// <summary>
/// Dostawa zamówienia. Przepływ: dostępna (nieprzypisana) → przypisana kierowcy → w drodze → dostarczona.
/// Przydział i kolejność przystanków ustala operator sklepu (S1c). Okno dostawy to migawka wyboru klienta —
/// NIE jest tu zmieniane. Dane osobowe (adres/telefon) NIE są przechowywane w module dostaw.
/// Każda zmiana podbija <see cref="Version"/> i zwraca wpis historii (kto, kiedy, co).
/// </summary>
public sealed class Delivery : Entity
{
    public Guid OrderId { get; private set; }
    public Guid StoreId { get; private set; }
    public Guid? DriverId { get; private set; }
    public DeliveryStatus Status { get; private set; }
    public DateTime CreatedAtUtc { get; private set; } = DateTime.UtcNow;
    public DateTime? AssignedAtUtc { get; private set; }
    public DateTime? PickedUpAtUtc { get; private set; }
    public DateTime? DeliveredAtUtc { get; private set; }

    /// <summary>Okno dostawy wybrane przez klienta (data + godziny lokalne sklepu); null dla starszych dostaw.</summary>
    public DateOnly? DeliveryDate { get; private set; }
    public TimeOnly? WindowStart { get; private set; }
    public TimeOnly? WindowEnd { get; private set; }

    /// <summary>Kolejność przystanku w trasie kierowcy dla danego okna (ustala operator).</summary>
    public int? StopSequence { get; private set; }
    public Guid? AssignedBy { get; private set; }

    /// <summary>Liczba toreb podana przez sklep przy pakowaniu (null = nie podano).</summary>
    public int? BagCount { get; private set; }

    /// <summary>Sklep potwierdził wydanie zakupów kurierowi (druga strona to „Odebrano” kuriera).</summary>
    public DateTime? HandedOverAtUtc { get; private set; }
    public Guid? HandedOverBy { get; private set; }

    /// <summary>Wersja widziana przez operatora/kierowcę — zapis ze starszą wersją jest odrzucany.</summary>
    public int Version { get; private set; }

    private Delivery() { } // EF

    public Delivery(Guid orderId, Guid storeId, DateOnly? deliveryDate = null, TimeOnly? windowStart = null, TimeOnly? windowEnd = null,
        int? bagCount = null)
    {
        BagCount = bagCount;
        OrderId = orderId;
        StoreId = storeId;
        Status = DeliveryStatus.AvailableForPickup;
        DeliveryDate = deliveryDate;
        WindowStart = windowStart;
        WindowEnd = windowEnd;
    }

    public bool IsOwnedBy(Guid driverId) => DriverId == driverId;

    /// <summary>Czy dostawa należy do tej samej trasy (kierowca + dzień + okno).</summary>
    public bool OnRoute(Guid driverId, DateOnly? date, TimeOnly? start, TimeOnly? end) =>
        DriverId == driverId && DeliveryDate == date && WindowStart == start && WindowEnd == end
        && Status is DeliveryStatus.Assigned or DeliveryStatus.InTransit;

    /// <summary>Operator przypisuje (lub przepina) dostawę kierowcy — tylko przed odbiorem.</summary>
    public DeliveryChange AssignTo(Guid driverId, int stopSequence, Guid by, string? byLabel, DateTime nowUtc)
    {
        if (Status is not (DeliveryStatus.AvailableForPickup or DeliveryStatus.Assigned))
            throw new DeliveryDomainException("Dostawę można przypisać tylko przed odbiorem przez kierowcę.");
        var previous = DriverId;
        var from = Status;
        if (previous != driverId) { HandedOverAtUtc = null; HandedOverBy = null; } // wydanie dotyczyło innego kuriera
        DriverId = driverId;
        Status = DeliveryStatus.Assigned;
        AssignedAtUtc = nowUtc;
        AssignedBy = by;
        StopSequence = stopSequence;
        return Changed(DeliveryChange.Assigned, from, previous, by, byLabel, nowUtc);
    }

    /// <summary>Operator zdejmuje przypisanie (przed odbiorem) — dostawa wraca do nieprzypisanych.</summary>
    public DeliveryChange Unassign(Guid by, string? byLabel, DateTime nowUtc)
    {
        if (Status != DeliveryStatus.Assigned)
            throw new DeliveryDomainException("Przypisanie można zdjąć tylko przed odbiorem przez kierowcę.");
        var previous = DriverId;
        DriverId = null;
        HandedOverAtUtc = null;
        HandedOverBy = null;
        Status = DeliveryStatus.AvailableForPickup;
        AssignedAtUtc = null;
        AssignedBy = null;
        StopSequence = null;
        return Changed(DeliveryChange.Unassigned, DeliveryStatus.Assigned, previous, by, byLabel, nowUtc);
    }

    /// <summary>Operator ustala pozycję przystanku w trasie.</summary>
    public DeliveryChange SetStop(int stopSequence, Guid by, string? byLabel, DateTime nowUtc)
    {
        if (Status is not (DeliveryStatus.Assigned or DeliveryStatus.InTransit) || DriverId is null)
            throw new DeliveryDomainException("Kolejność ustala się tylko dla przypisanych dostaw.");
        if (stopSequence < 1) throw new DeliveryDomainException("Numer przystanku musi być dodatni.");
        StopSequence = stopSequence;
        return Changed(DeliveryChange.Reordered, Status, DriverId, by, byLabel, nowUtc);
    }

    /// <summary>
    /// Sklep potwierdza wydanie zakupów przypisanemu kurierowi. Status się nie zmienia — odbiór potwierdza kurier
    /// („Odebrano”); obie strony zostają w historii, sklep widzi godzinę wydania.
    /// </summary>
    public DeliveryChange HandOver(Guid by, string? byLabel, DateTime nowUtc)
    {
        if (Status is not (DeliveryStatus.Assigned or DeliveryStatus.InTransit) || DriverId is null)
            throw new DeliveryDomainException("Wydać można tylko zamówienie przypisane kurierowi (przed dostarczeniem).");
        if (HandedOverAtUtc is not null)
            throw new DeliveryDomainException("Wydanie tego zamówienia jest już potwierdzone.");
        HandedOverAtUtc = nowUtc;
        HandedOverBy = by;
        return Changed(DeliveryChange.HandedOver, Status, DriverId, by, byLabel, nowUtc);
    }

    public DeliveryChange MarkPickedUp(Guid by, string? byLabel, DateTime nowUtc)
        => PickUp(DeliveryChange.PickedUp, by, byLabel, nowUtc, reason: null);

    public DeliveryChange MarkDelivered(Guid by, string? byLabel, DateTime nowUtc)
        => Deliver(DeliveryChange.Delivered, by, byLabel, nowUtc, reason: null);

    /// <summary>
    /// Awaryjne potwierdzenie przez administratora (np. telefon kierowcy nie działa) — te same reguły przejść
    /// (bez przeskakiwania przypisania), osobna akcja w historii z obowiązkowym powodem.
    /// </summary>
    public DeliveryChange OverridePickedUp(Guid by, string? byLabel, string reason, DateTime nowUtc)
        => PickUp(DeliveryChange.OverridePickedUp, by, byLabel, nowUtc, RequireReason(reason));

    public DeliveryChange OverrideDelivered(Guid by, string? byLabel, string reason, DateTime nowUtc)
        => Deliver(DeliveryChange.OverrideDelivered, by, byLabel, nowUtc, RequireReason(reason));

    private DeliveryChange PickUp(string action, Guid by, string? byLabel, DateTime nowUtc, string? reason)
    {
        if (Status != DeliveryStatus.Assigned)
            throw new DeliveryDomainException("Dostawę można odebrać dopiero po przypisaniu.");
        Status = DeliveryStatus.InTransit;
        PickedUpAtUtc = nowUtc;
        return Changed(action, DeliveryStatus.Assigned, DriverId, by, byLabel, nowUtc, reason);
    }

    private DeliveryChange Deliver(string action, Guid by, string? byLabel, DateTime nowUtc, string? reason)
    {
        if (Status != DeliveryStatus.InTransit)
            throw new DeliveryDomainException("Dostawę można oznaczyć jako dostarczoną dopiero w trakcie dostawy.");
        Status = DeliveryStatus.Delivered;
        DeliveredAtUtc = nowUtc;
        return Changed(action, DeliveryStatus.InTransit, DriverId, by, byLabel, nowUtc, reason);
    }

    private static string RequireReason(string? reason)
    {
        var r = (reason ?? "").Trim();
        if (r.Length is < 10 or > DeliveryChange.MaxReasonLength)
            throw new DeliveryDomainException($"Podaj powód awaryjnej zmiany (10–{DeliveryChange.MaxReasonLength} znaków, bez danych klienta).");
        return r;
    }

    private DeliveryChange Changed(string action, DeliveryStatus from, Guid? previousDriver, Guid by, string? byLabel,
        DateTime nowUtc, string? reason = null)
    {
        Version++;
        return new DeliveryChange(Id, action, from, Status, DriverId, previousDriver, StopSequence, Version, by, byLabel, nowUtc, reason);
    }
}

/// <summary>Wpis historii dostawy (append-only, bez danych osobowych klienta): kto, kiedy, co zmienił.</summary>
public sealed class DeliveryChange : Entity
{
    public const string Assigned = "assigned";
    public const string Unassigned = "unassigned";
    public const string Reordered = "reordered";
    public const string HandedOver = "handed_over";
    public const string PickedUp = "picked_up";
    public const string Delivered = "delivered";
    public const string OverridePickedUp = "override_picked_up";
    public const string OverrideDelivered = "override_delivered";
    public const int MaxReasonLength = 300;

    public Guid DeliveryId { get; private set; }
    public string Action { get; private set; } = default!;
    public DeliveryStatus FromStatus { get; private set; }
    public DeliveryStatus ToStatus { get; private set; }
    public Guid? DriverId { get; private set; }
    public Guid? PreviousDriverId { get; private set; }
    public int? StopSequence { get; private set; }
    public int Version { get; private set; }
    public Guid ActorId { get; private set; }
    public string? ActorLabel { get; private set; }
    public DateTime AtUtc { get; private set; }
    /// <summary>Powód — wymagany wyłącznie przy awaryjnych akcjach administratora.</summary>
    public string? Reason { get; private set; }

    private DeliveryChange() { } // EF

    internal DeliveryChange(Guid deliveryId, string action, DeliveryStatus from, DeliveryStatus to, Guid? driverId,
        Guid? previousDriverId, int? stopSequence, int version, Guid actorId, string? actorLabel, DateTime atUtc,
        string? reason = null)
    {
        Reason = reason;
        DeliveryId = deliveryId;
        Action = action;
        FromStatus = from;
        ToStatus = to;
        DriverId = driverId;
        PreviousDriverId = previousDriverId;
        StopSequence = stopSequence;
        Version = version;
        ActorId = actorId;
        ActorLabel = actorLabel;
        AtUtc = atUtc;
    }
}
