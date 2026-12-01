using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using ZipZap.BuildingBlocks.Messaging;
using ZipZap.BuildingBlocks.Outbox;
using ZipZap.BuildingBlocks.Persistence;
using ZipZap.Contracts.Ordering;
using ZipZap.Modules.Delivery.Application;
using ZipZap.Modules.Delivery.Infrastructure;

namespace ZipZap.Modules.Delivery;

public static class DeliveryModule
{
    public static IServiceCollection AddDeliveryModule(this IServiceCollection services, IConfiguration config)
    {
        var conn = config.GetConnectionString("Postgres")
            ?? throw new InvalidOperationException("Brak connection stringa 'Postgres'.");

        services.AddDbContext<DeliveryDbContext>(o =>
            o.UseNpgsql(conn, npg => npg.MigrationsHistoryTable("__ef_migrations_history", DeliveryDbContext.Schema)));

        services.AddModuleOutbox<DeliveryDbContext>(); // procesor + wgląd administratora
        services.AddScoped<IModuleDbMigrator, EfCoreModuleMigrator<DeliveryDbContext>>();
        services.AddScoped<DeliveryService>();
        // Porty do innych modułów — domyślnie „zamknięte" (brak kierowców, brak danych klienta); host podmienia adaptery.
        services.AddScoped<IDriverDirectory, NullDriverDirectory>();
        services.AddScoped<IOrderContactProvider, NullOrderContactProvider>();
        services.AddScoped<IPickupPointProvider, NullPickupPointProvider>();

        // Konsumuje: gotowość do odbioru → utworzenie dostawy w puli.
        services.AddScoped<DeliveryEventHandlers>();
        services.AddScoped<IIntegrationEventHandler<OrderReadyForPickup>>(sp => sp.GetRequiredService<DeliveryEventHandlers>());

        // Produkuje: odbiór i dostarczenie (Ordering je konsumuje, by przesunąć stan).
        services.RegisterIntegrationEventType<OrderPickedUp>();
        services.RegisterIntegrationEventType<OrderDelivered>();

        return services;
    }
}
