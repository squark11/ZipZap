using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Routing;
using ZipZap.BuildingBlocks.Auditing;
using ZipZap.BuildingBlocks.Domain;
using ZipZap.Modules.Catalog.Application;

namespace ZipZap.Modules.Catalog.Api;

public static class CatalogEndpoints
{
    public static IEndpointRouteBuilder MapCatalogEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/catalog").WithTags("Catalog");

        // ---------- Publiczne (przeglądanie bez logowania) ----------

        group.MapGet("/stores", async (bool? onlyActive, double? lat, double? lng, CatalogService svc, CancellationToken ct) =>
            Results.Ok(await svc.ListStoresAsync(onlyActive ?? true, lat, lng, ct)));

        group.MapGet("/stores/{idOrSlug}", async (string idOrSlug, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.GetStoreAsync(idOrSlug, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        });

        // Wejście na kartę sklepu (np. z kodu QR `?src=qr`) — tylko pomiar źródła: bez logowania, bez danych
        // osobowych, niczego nie odblokowuje. Aplikacja wysyła raz na sesję.
        group.MapPost("/stores/{idOrSlug}/entries", async (string idOrSlug, StoreEntryRequest? req, CatalogService svc,
            CancellationToken ct) =>
        {
            var result = await svc.RecordEntryAsync(idOrSlug, req?.Source, ct);
            return result.IsSuccess ? Results.NoContent() : Problem(result.Error);
        });

        // Rejestracja etykiety miejsca kodu QR (np. „qr-kasa") — obsługa sklepu / admin, zanim kod trafi do druku.
        // Tylko zarejestrowane etykiety są liczone osobno (limit 20 na sklep); anonimowy klient nie tworzy źródeł.
        group.MapPost("/stores/{storeId:guid}/qr-sources", async (Guid storeId, StoreEntryRequest req, CatalogService svc,
            CancellationToken ct) =>
        {
            var result = await svc.RegisterQrSourceAsync(storeId, req.Source, ct);
            return result.IsSuccess ? Results.Ok(new { registeredQrSources = result.Value }) : Problem(result.Error);
        }).RequireAuthorization();

        // Wejścia z ostatnich dni wg źródła — obsługa tego sklepu albo administrator.
        group.MapGet("/stores/{storeId:guid}/entries", async (Guid storeId, int? days, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.GetEntryStatsAsync(storeId, days ?? 30, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization();

        group.MapGet("/stores/{storeId:guid}/categories", async (Guid storeId, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.ListCategoriesAsync(storeId, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        });

        // Wspólne kategorie platformy (F-6) — chipy na Starcie aplikacji; tylko aktywne.
        group.MapGet("/platform-categories", async (CatalogService svc, CancellationToken ct) =>
            Results.Ok(await svc.ListPlatformCategoriesAsync(false, ct)));

        group.MapGet("/stores/{storeId:guid}/products", async (Guid storeId, Guid? categoryId, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.ListProductsPublicAsync(storeId, categoryId, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        });

        // Drzewo sklepów (witryny i lokalizacje z adresami) — tylko zalogowani pracownicy; zakres wg roli (panel).
        group.MapGet("/admin/store-tree", async (CatalogService svc, CancellationToken ct) =>
            Results.Ok(await svc.GetStoreTreeAsync(ct))).RequireAuthorization("StoreEmployee");

        group.MapGet("/products/{id:guid}", async (Guid id, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.GetProductAsync(id, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        });

        // ---------- Zarządzanie sklepem (ADMIN) ----------

        // Re-emisja StoreUpdated dla wszystkich sklepów — odświeża read-modele
        // konsumentów (naprawa rekordów sprzed rozszerzenia zdarzeń o Status).
        group.MapPost("/admin/resync-projections", async (CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.ResyncStoreProjectionsAsync(ct);
            return result.IsSuccess
                ? Results.Ok(new { resynced = result.Value })
                : Problem(result.Error);
        }).RequireAuthorization("Admin");

        // Kategorie platformy: pełna lista (także ukryte) i zmiana nazwy/kolejności/widoczności — tylko administrator.
        group.MapGet("/admin/platform-categories", async (CatalogService svc, CancellationToken ct) =>
            Results.Ok(await svc.ListPlatformCategoriesAsync(true, ct))).RequireAuthorization("Admin");

        group.MapPatch("/admin/platform-categories/{key}", async (string key, UpdatePlatformCategoryRequest req,
            CatalogService svc, IAuditLogger audit, CancellationToken ct) =>
        {
            var result = await svc.UpdatePlatformCategoryAsync(key, req.Name, req.SortOrder, req.IsActive, ct);
            if (result.IsSuccess)
                await audit.LogAsync("catalog.platform_category.updated", "platform_category", key, null,
                    new { req.Name, req.SortOrder, req.IsActive }, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization("Admin");

        group.MapPost("/stores", async (CreateStoreRequest req, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.CreateStoreAsync(
                req.Name, req.Slug, req.Description, req.City, req.Address, req.Phone,
                req.CommissionRate, req.MinimumOrderValue, ct, req.LogoUrl, req.Latitude, req.Longitude,
                parentStoreId: req.ParentStoreId, fulfillmentPriority: req.FulfillmentPriority);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization("Admin");

        group.MapPatch("/stores/{storeId:guid}", async (Guid storeId, UpdateStoreRequest req, CatalogService svc, IAuditLogger audit, CancellationToken ct) =>
        {
            // Witryna lokalizacji jest niezmienna (od niej zależy zakres uprawnień właściciela sieci).
            if (req.ParentStoreId is not null)
                return Results.Problem(detail: "Witryny lokalizacji nie można zmienić.", statusCode: 400, title: "validation");
            var result = await svc.UpdateStoreAsync(storeId, req.CommissionRate, req.IsActive, req.Status, req.MinimumOrderValue, ct,
                req.LogoUrl, req.Latitude, req.Longitude, req.CoverUrl, req.DeliveryNote, req.FulfillmentPriority);
            if (result.IsSuccess)
                await audit.LogAsync("store.updated", "store", storeId.ToString(), storeId,
                    new { req.CommissionRate, req.IsActive, req.Status, req.MinimumOrderValue, req.LogoUrl, req.Latitude, req.Longitude,
                        req.CoverUrl, req.DeliveryNote }, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization("StoreEmployee");

        // ---------- Oferta sklepu (STORE_EMPLOYEE / ADMIN) ----------

        group.MapPost("/stores/{storeId:guid}/categories", async (Guid storeId, CreateCategoryRequest req, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.CreateCategoryAsync(storeId, req.Name, req.SortOrder, req.ParentId, ct, req.PlatformCategoryKey);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization("StoreEmployee");

        // Przypięcie kategorii sklepu do kategorii platformy (F-6) — obsługa tego sklepu albo administrator.
        group.MapPut("/categories/{categoryId:guid}/platform-category", async (Guid categoryId, SetCategoryPlatformRequest req,
            CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.SetCategoryPlatformAsync(categoryId, req.Key, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization("StoreEmployee");

        group.MapPost("/stores/{storeId:guid}/products", async (Guid storeId, CreateProductRequest req, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.CreateProductAsync(
                storeId, req.CategoryId, req.Name, req.Description, req.Price,
                req.Currency, req.Unit, req.StockQty, req.ImageUrl, req.UnitOptions, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization("StoreEmployee");

        group.MapPatch("/products/{id:guid}", async (Guid id, UpdateProductRequest req, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.UpdateProductAsync(
                id, req.Name, req.Price, req.IsAvailable, req.CategoryId,
                req.StockQty, req.Description, req.ImageUrl, req.UnitOptions, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization("StoreEmployee");

        // Import asortymentu z CSV. `commit=false` (domyślnie) = podgląd/walidacja bez zapisu;
        // `commit=true` = upsert produktów i kategorii po nazwie.
        group.MapPost("/stores/{storeId:guid}/products/import",
            async (Guid storeId, bool? commit, ImportProductsRequest req, CatalogService svc, IAuditLogger audit, CancellationToken ct) =>
        {
            var doCommit = commit ?? false;
            var result = await svc.ImportProductsAsync(storeId, req.Content, doCommit, ct);
            if (result.IsSuccess && doCommit)
                await audit.LogAsync("catalog.import", "store", storeId.ToString(), storeId,
                    new { result.Value.Total, result.Value.Created, result.Value.Updated, result.Value.Failed }, ct);
            return result.IsSuccess ? Results.Ok(result.Value) : Problem(result.Error);
        }).RequireAuthorization("StoreEmployee");

        // Eksport asortymentu do CSV (format zgodny z importem — round-trip: pobierz, edytuj, wgraj).
        group.MapGet("/stores/{storeId:guid}/products/export",
            async (Guid storeId, CatalogService svc, CancellationToken ct) =>
        {
            var result = await svc.ExportProductsAsync(storeId, ct);
            if (result.IsFailure) return Problem(result.Error);
            // Prefiks ﻿ = BOM UTF‑8 (poprawne polskie znaki w Excelu).
            var bytes = System.Text.Encoding.UTF8.GetBytes("﻿" + result.Value);
            var fileName = $"asortyment-{storeId:N}-{DateTime.UtcNow:yyyyMMdd}.csv";
            return Results.File(bytes, "text/csv; charset=utf-8", fileName);
        }).RequireAuthorization("StoreEmployee");

        return app;
    }

    private static IResult Problem(Error error)
        => Results.Problem(detail: error.Message, statusCode: error.ToStatusCode(), title: error.Code);
}
