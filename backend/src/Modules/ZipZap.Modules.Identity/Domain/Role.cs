namespace ZipZap.Modules.Identity.Domain;

/// <summary>Role RBAC platformy ZipZap.</summary>
public enum Role
{
    Customer,        // klient
    StoreEmployee,   // pracownik sklepu (scope: StoreId)
    Driver,          // kierowca (scope: StoreId)
    Admin,           // administrator platformy
    Tester,          // zaproszony tester pilotażu (W1): jedyny klient uprawniony do zamówień testowych bez opłaty
    StoreAdmin       // administrator sklepu / właściciel (scope: StoreId): oferta, strefy i terminy, płatności, dokumenty
}
