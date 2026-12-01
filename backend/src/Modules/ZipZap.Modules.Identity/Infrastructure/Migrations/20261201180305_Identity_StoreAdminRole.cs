using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace ZipZap.Modules.Identity.Infrastructure.Migrations
{
    /// <inheritdoc />
    public partial class Identity_StoreAdminRole : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Podział ról sklepu: dotąd każde konto StoreEmployee prowadziło sklep (oferta, strefy, płatności).
            // Żeby nikt nie stracił uprawnień, każde takie przypisanie dostaje też StoreAdmin dla tego samego sklepu.
            // Nowi pracownicy (bez StoreAdmin) obsługują tylko zamówienia, kompletację i dostawy.
            migrationBuilder.Sql(@"
INSERT INTO identity.user_roles (""Id"", ""UserId"", ""Role"", ""StoreId"")
SELECT gen_random_uuid(), r.""UserId"", 'StoreAdmin', r.""StoreId""
FROM identity.user_roles r
WHERE r.""Role"" = 'StoreEmployee' AND r.""StoreId"" IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM identity.user_roles a
                  WHERE a.""UserId"" = r.""UserId"" AND a.""StoreId"" = r.""StoreId"" AND a.""Role"" = 'StoreAdmin');");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            // Cofnięcie: zdejmuje StoreAdmin tam, gdzie konto ma też StoreEmployee dla tego sklepu (stan sprzed migracji).
            migrationBuilder.Sql(@"
DELETE FROM identity.user_roles a
WHERE a.""Role"" = 'StoreAdmin' AND EXISTS (SELECT 1 FROM identity.user_roles r
    WHERE r.""UserId"" = a.""UserId"" AND r.""StoreId"" = a.""StoreId"" AND r.""Role"" = 'StoreEmployee');");
        }
    }
}
