using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace ZipZap.Modules.Catalog.Infrastructure.Migrations
{
    /// <inheritdoc />
    public partial class Catalog_StoreChain : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "FulfillmentPriority",
                schema: "catalog",
                table: "stores",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<Guid>(
                name: "ParentStoreId",
                schema: "catalog",
                table: "stores",
                type: "uuid",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_stores_ParentStoreId",
                schema: "catalog",
                table: "stores",
                column: "ParentStoreId");

            migrationBuilder.AddCheckConstraint(
                name: "CK_stores_parent_not_self",
                schema: "catalog",
                table: "stores",
                sql: "\"ParentStoreId\" IS NULL OR \"ParentStoreId\" <> \"Id\"");

            migrationBuilder.AddForeignKey(
                name: "FK_stores_stores_ParentStoreId",
                schema: "catalog",
                table: "stores",
                column: "ParentStoreId",
                principalSchema: "catalog",
                principalTable: "stores",
                principalColumn: "Id",
                onDelete: ReferentialAction.Restrict);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_stores_stores_ParentStoreId",
                schema: "catalog",
                table: "stores");

            migrationBuilder.DropIndex(
                name: "IX_stores_ParentStoreId",
                schema: "catalog",
                table: "stores");

            migrationBuilder.DropCheckConstraint(
                name: "CK_stores_parent_not_self",
                schema: "catalog",
                table: "stores");

            migrationBuilder.DropColumn(
                name: "FulfillmentPriority",
                schema: "catalog",
                table: "stores");

            migrationBuilder.DropColumn(
                name: "ParentStoreId",
                schema: "catalog",
                table: "stores");
        }
    }
}
