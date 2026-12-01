using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace ZipZap.Modules.Identity.Infrastructure.Migrations
{
    /// <inheritdoc />
    public partial class Identity_DriverPendingRoleCleanup : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Rejestracja dostawcy nadaje rolę Driver BEZ sklepu (konto nieaktywne do weryfikacji). Dotąd zatwierdzenie
            // dopisywało sklep, zostawiając tę rolę. Od etapu 3 Driver bez sklepu = kurier Dowózka.pl (wszystkie sklepy),
            // więc pozostałość po rejestracji u kierowców sklepów jest usuwana — zostają kierowcami tylko swojego sklepu.
            migrationBuilder.Sql(@"
DELETE FROM identity.user_roles p
WHERE p.""Role"" = 'Driver' AND p.""StoreId"" IS NULL
  AND EXISTS (SELECT 1 FROM identity.user_roles s
              WHERE s.""UserId"" = p.""UserId"" AND s.""Role"" = 'Driver' AND s.""StoreId"" IS NOT NULL);");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            // Cofnięcie: przywraca rolę Driver bez sklepu kierowcom sklepów (stan sprzed migracji).
            migrationBuilder.Sql(@"
INSERT INTO identity.user_roles (""Id"", ""UserId"", ""Role"", ""StoreId"")
SELECT gen_random_uuid(), s.""UserId"", 'Driver', NULL
FROM (SELECT DISTINCT ""UserId"" FROM identity.user_roles WHERE ""Role"" = 'Driver' AND ""StoreId"" IS NOT NULL) s
WHERE NOT EXISTS (SELECT 1 FROM identity.user_roles p
                  WHERE p.""UserId"" = s.""UserId"" AND p.""Role"" = 'Driver' AND p.""StoreId"" IS NULL);");
        }
    }
}
