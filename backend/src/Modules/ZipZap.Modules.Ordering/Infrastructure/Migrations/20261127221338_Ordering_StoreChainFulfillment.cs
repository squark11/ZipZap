using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace ZipZap.Modules.Ordering.Infrastructure.Migrations
{
    /// <inheritdoc />
    public partial class Ordering_StoreChainFulfillment : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "DeliveryPostalCode",
                schema: "ordering",
                table: "orders",
                type: "character varying(6)",
                maxLength: 6,
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "FulfillmentStoreId",
                schema: "ordering",
                table: "orders",
                type: "uuid",
                nullable: false,
                defaultValue: new Guid("00000000-0000-0000-0000-000000000000"));

            // Sieć sklepów: istniejące zamówienia realizował ich sklep — lokalizacja realizująca = StoreId (backfill
            // przed użyciem kolumny; kolumna jest NOT NULL od początku, wartość domyślna zastąpiona tutaj).
            migrationBuilder.Sql("UPDATE ordering.orders SET \"FulfillmentStoreId\" = \"StoreId\" WHERE \"FulfillmentStoreId\" = '00000000-0000-0000-0000-000000000000';");

            migrationBuilder.AddColumn<int>(
                name: "FulfillmentPriority",
                schema: "ordering",
                table: "catalog_stores",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<double>(
                name: "Latitude",
                schema: "ordering",
                table: "catalog_stores",
                type: "double precision",
                nullable: true);

            migrationBuilder.AddColumn<double>(
                name: "Longitude",
                schema: "ordering",
                table: "catalog_stores",
                type: "double precision",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "ParentStoreId",
                schema: "ordering",
                table: "catalog_stores",
                type: "uuid",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_orders_FulfillmentStoreId",
                schema: "ordering",
                table: "orders",
                column: "FulfillmentStoreId");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_orders_FulfillmentStoreId",
                schema: "ordering",
                table: "orders");

            migrationBuilder.DropColumn(
                name: "DeliveryPostalCode",
                schema: "ordering",
                table: "orders");

            migrationBuilder.DropColumn(
                name: "FulfillmentStoreId",
                schema: "ordering",
                table: "orders");

            migrationBuilder.DropColumn(
                name: "FulfillmentPriority",
                schema: "ordering",
                table: "catalog_stores");

            migrationBuilder.DropColumn(
                name: "Latitude",
                schema: "ordering",
                table: "catalog_stores");

            migrationBuilder.DropColumn(
                name: "Longitude",
                schema: "ordering",
                table: "catalog_stores");

            migrationBuilder.DropColumn(
                name: "ParentStoreId",
                schema: "ordering",
                table: "catalog_stores");
        }
    }
}
